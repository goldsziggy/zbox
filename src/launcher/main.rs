use cartridge_launcher::platforms::create_launcher;
use cartridge_launcher::utils::{init_logger, Notifier};
use cartridge_launcher::validators::SecurityValidator;
use cartridge_launcher::{CartridgeConfig, PlatformConfig};
use clap::Parser;
use colored::*;
use log::{debug, error, info, warn};
use std::env;
use std::fs::{create_dir_all, read_to_string, write, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Parser)]
#[command(name = "cartridge-launcher")]
#[command(about = "Launches games from cartridge configurations")]
struct Args {
    /// Path to cartridge.yaml file
    #[arg(value_name = "CARTRIDGE_FILE")]
    cartridge_file: PathBuf,

    /// USB mount point
    #[arg(long, value_name = "PATH")]
    mount_point: PathBuf,

    /// Enable debug logging
    #[arg(short, long)]
    debug: bool,

    /// Disable notifications
    #[arg(long)]
    no_notify: bool,
}

fn main() {
    let args = Args::parse();

    init_logger(args.debug);

    info!("Cartridge launcher started");
    debug!("Cartridge file: {:?}", args.cartridge_file);
    debug!("Mount point: {:?}", args.mount_point);

    let notifier = Notifier::new(!args.no_notify);

    // Load cartridge configuration
    let config = match CartridgeConfig::from_file(&args.cartridge_file) {
        Ok(cfg) => {
            info!("Loaded cartridge: {}", cfg.name);
            cfg
        }
        Err(e) => {
            error!("Failed to load cartridge: {}", e);
            eprintln!("{} Failed to load cartridge: {}", "Error:".red().bold(), e);
            std::process::exit(1);
        }
    };

    // Create security validator
    let _security = SecurityValidator::new(args.mount_point.clone());

    // Execute pre-launch commands if specified
    let pre_launch_commands = config.effective_pre_launch();
    if !pre_launch_commands.is_empty() {
        info!("Executing pre-launch commands");
        for cmd in &pre_launch_commands {
            debug!("Running: {}", cmd);
            match execute_command(cmd) {
                Ok(_) => info!("Pre-launch command succeeded: {}", cmd),
                Err(e) => {
                    warn!("Pre-launch command failed: {} - {}", cmd, e);
                    // Continue anyway, don't fail on pre-launch errors
                }
            }
        }
    }

    // Create platform launcher
    let launcher = match create_launcher(&config.platform) {
        Ok(l) => l,
        Err(e) => {
            error!("Failed to create launcher: {}", e);
            eprintln!("{} {}", "Error:".red().bold(), e);
            notifier.notify_error(&e.to_string());
            std::process::exit(1);
        }
    };

    // Validate
    if let Err(e) = launcher.validate(&config, &args.mount_point) {
        error!("Platform validation failed: {}", e);
        eprintln!("{} {}", "Error:".red().bold(), e);
        notifier.notify_error(&e.to_string());
        std::process::exit(1);
    }

    // Notify user
    println!("{} Launching: {}", "→".cyan().bold(), config.name.bold());
    notifier.notify_launching(&config.name);

    // Launch the game
    let mut child = match launcher.launch(&config, &args.mount_point) {
        Ok(c) => c,
        Err(e) => {
            error!("Launch failed: {}", e);
            eprintln!("{} Launch failed: {}", "Error:".red().bold(), e);
            notifier.notify_error(&format!("Launch failed: {}", e));
            std::process::exit(1);
        }
    };

    info!("Game process started");
    track_pid(&args.mount_point, child.id());
    cache_device_id(&args.mount_point);
    cache_cartridge_yaml(&args.mount_point, &args.cartridge_file);
    cache_on_remove_actions(&args.mount_point, &config);

    // Track Steam app ID if this is a Steam cartridge
    track_steam_appid(&args.mount_point, &config);

    // Wait for game to exit
    match child.wait() {
        Ok(status) => {
            info!("Game exited with status: {:?}", status);
            println!("{} Game exited", "✓".green().bold());
        }
        Err(e) => {
            error!("Error waiting for game: {}", e);
            eprintln!("{} Error: {}", "Warning:".yellow().bold(), e);
        }
    }
    cleanup_pid(&args.mount_point, child.id());
    cleanup_steam_appid(&args.mount_point);

    // Execute post-exit commands if specified
    let post_exit_commands = config.effective_post_exit();
    if !post_exit_commands.is_empty() {
        info!("Executing post-exit commands");
        for cmd in &post_exit_commands {
            debug!("Running: {}", cmd);
            match execute_command(cmd) {
                Ok(_) => info!("Post-exit command succeeded: {}", cmd),
                Err(e) => warn!("Post-exit command failed: {} - {}", cmd, e),
            }
        }
    }

    // Cleanup
    if let Err(e) = launcher.cleanup() {
        warn!("Cleanup failed: {}", e);
    }

    info!("Launcher exiting");
}

fn execute_command(cmd: &str) -> Result<(), String> {
    let output = Command::new("sh")
        .arg("-c")
        .arg(cmd)
        .output()
        .map_err(|e| format!("Failed to execute: {}", e))?;

    if output.status.success() {
        Ok(())
    } else {
        Err(format!("Command failed with status: {}", output.status))
    }
}

fn pid_base_dir() -> PathBuf {
    if let Ok(runtime_dir) = env::var("XDG_RUNTIME_DIR") {
        PathBuf::from(runtime_dir).join("cartridge-launcher")
    } else {
        PathBuf::from("/tmp/cartridge-launcher")
    }
}

fn pid_file_path(mount_point: &Path) -> PathBuf {
    let sanitized: String = mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    pid_base_dir().join(format!("{sanitized}.pid"))
}

fn track_pid(mount_point: &Path, pid: u32) {
    let pid_file = pid_file_path(mount_point);
    if let Some(dir) = pid_file.parent() {
        let _ = create_dir_all(dir);
    }

    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(&pid_file) {
        let _ = writeln!(file, "{pid}");
    } else {
        warn!("Failed to record PID to {:?}", pid_file);
    }
}

fn cleanup_pid(mount_point: &Path, pid: u32) {
    let pid_file = pid_file_path(mount_point);
    let Ok(contents) = read_to_string(&pid_file) else {
        return;
    };

    let remaining: Vec<String> = contents
        .lines()
        .filter_map(|line| line.trim().parse::<u32>().ok())
        .filter(|p| *p != pid)
        .map(|p| p.to_string())
        .collect();

    if remaining.is_empty() {
        let _ = std::fs::remove_file(&pid_file);
    } else if let Ok(mut file) = OpenOptions::new()
        .write(true)
        .truncate(true)
        .open(&pid_file)
    {
        for p in remaining {
            let _ = writeln!(file, "{p}");
        }
    }
}

fn appid_file_path(mount_point: &Path) -> PathBuf {
    let sanitized: String = mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    pid_base_dir().join(format!("{sanitized}.appid"))
}

fn cached_yaml_path(mount_point: &Path) -> PathBuf {
    let sanitized: String = mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    pid_base_dir().join(format!("{sanitized}.yaml"))
}

fn cached_yaml_meta_path(mount_point: &Path) -> PathBuf {
    let sanitized: String = mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    pid_base_dir().join(format!("{sanitized}.path"))
}

fn cached_kill_patterns_path(mount_point: &Path) -> PathBuf {
    let sanitized: String = mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    pid_base_dir().join(format!("{sanitized}.kill"))
}

fn cached_remove_commands_path(mount_point: &Path) -> PathBuf {
    let sanitized: String = mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    pid_base_dir().join(format!("{sanitized}.rmcmd"))
}

fn cached_device_id_path(mount_point: &Path) -> PathBuf {
    let sanitized: String = mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    pid_base_dir().join(format!("{sanitized}.device-id"))
}

fn get_device_uuid_for_mount(mount_point: &Path) -> Option<String> {
    // Find the device that's mounted at this mount point
    let output = Command::new("findmnt")
        .args(&["-nr", "-o", "SOURCE", "--target"])
        .arg(mount_point)
        .output()
        .ok()?;

    if !output.status.success() {
        return None;
    }

    let dev_path = String::from_utf8_lossy(&output.stdout).trim().to_string();
    if dev_path.is_empty() {
        return None;
    }

    // Try UUID first
    let mut uuid = String::new();
    let uuid_output = Command::new("blkid")
        .args(&["-s", "UUID", "-o", "value", &dev_path])
        .output()
        .ok()?;

    if uuid_output.status.success() {
        let temp_uuid = String::from_utf8_lossy(&uuid_output.stdout).trim().to_string();
        if !temp_uuid.is_empty() {
            uuid = temp_uuid;
        }
    }

    // Try PARTUUID if UUID not found
    if uuid.is_empty() {
        let partuuid_output = Command::new("blkid")
            .args(&["-s", "PARTUUID", "-o", "value", &dev_path])
            .output()
            .ok()?;

        if partuuid_output.status.success() {
            let partuuid = String::from_utf8_lossy(&partuuid_output.stdout).trim().to_string();
            if !partuuid.is_empty() {
                uuid = partuuid;
            }
        }
    }

    // Fallback: use device path itself if no UUID found
    if uuid.is_empty() {
        uuid = dev_path.clone();
    }

    // Get device serial number for unique identification
    let serial = Command::new("udevadm")
        .args(&["info", "--query=property", "--name", &dev_path])
        .output()
        .ok()
        .and_then(|output| {
            if output.status.success() {
                String::from_utf8_lossy(&output.stdout)
                    .lines()
                    .find(|line| line.starts_with("ID_SERIAL="))
                    .and_then(|line| line.split('=').nth(1))
                    .map(|s| s.trim().to_string())
            } else {
                None
            }
        })
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "UNKNOWN".to_string());

    // Validate that we have a non-empty UUID before combining
    if uuid.trim().is_empty() {
        warn!("Empty UUID after extraction for {:?}", mount_point);
        return None;
    }

    // Combine UUID and serial number for unique device identifier
    Some(format!("{}::{}", uuid, serial))
}

fn cache_device_id(mount_point: &Path) {
    if let Some(device_id) = get_device_uuid_for_mount(mount_point) {
        let device_id_path = cached_device_id_path(mount_point);
        if let Some(dir) = device_id_path.parent() {
            let _ = create_dir_all(dir);
        }
        if let Err(e) = write(&device_id_path, &device_id) {
            warn!("Failed to cache device ID to {:?}: {}", device_id_path, e);
        } else {
            info!("Cached device identifier (UUID::Serial) {} for mount {:?}", device_id, mount_point);
        }
    } else {
        warn!("Failed to determine device identifier for mount {:?}", mount_point);
    }
}

fn cache_cartridge_yaml(mount_point: &Path, cartridge_path: &Path) {
    let cache_path = cached_yaml_path(mount_point);
    if let Some(dir) = cache_path.parent() {
        let _ = create_dir_all(dir);
    }

    match std::fs::read_to_string(cartridge_path) {
        Ok(contents) => {
            if let Err(e) = write(&cache_path, contents) {
                warn!("Failed to cache cartridge.yaml to {:?}: {}", cache_path, e);
            } else {
                debug!("Cached cartridge.yaml to {:?}", cache_path);
            }
        }
        Err(e) => {
            warn!(
                "Failed to read cartridge.yaml from {:?} for caching: {}",
                cartridge_path, e
            );
            return;
        }
    }

    // Also store the original path for reference on removal
    let meta_path = cached_yaml_meta_path(mount_point);
    if let Some(dir) = meta_path.parent() {
        let _ = create_dir_all(dir);
    }
    if let Err(e) = write(&meta_path, cartridge_path.to_string_lossy().as_ref()) {
        warn!(
            "Failed to write cached cartridge metadata to {:?}: {}",
            meta_path, e
        );
    } else {
        debug!("Cached cartridge metadata to {:?}", meta_path);
    }
}

fn cache_on_remove_actions(mount_point: &Path, config: &CartridgeConfig) {
    let Some(on_remove) = &config.on_remove else {
        return;
    };

    // Cache kill patterns
    if !on_remove.kill_processes.is_empty() {
        let kill_path = cached_kill_patterns_path(mount_point);
        if let Some(dir) = kill_path.parent() {
            let _ = create_dir_all(dir);
        }
        let body = on_remove.kill_processes.join("\n");
        if let Err(e) = write(&kill_path, body) {
            warn!(
                "Failed to write cached kill patterns to {:?}: {}",
                kill_path, e
            );
        } else {
            info!("Cached on-remove kill patterns to {:?}", kill_path);
        }
    }

    // Cache removal commands
    if !on_remove.commands.is_empty() {
        let cmd_path = cached_remove_commands_path(mount_point);
        if let Some(dir) = cmd_path.parent() {
            let _ = create_dir_all(dir);
        }
        let body = on_remove.commands.join("\n");
        if let Err(e) = write(&cmd_path, body) {
            warn!(
                "Failed to write cached remove commands to {:?}: {}",
                cmd_path, e
            );
        } else {
            info!("Cached on-remove commands to {:?}", cmd_path);
        }
    }
}

fn track_steam_appid(mount_point: &Path, config: &CartridgeConfig) {
    // Only track if this is a Steam cartridge
    if let PlatformConfig::Steam { steam } = &config.platform_config {
        let appid_file = appid_file_path(mount_point);
        if let Some(dir) = appid_file.parent() {
            let _ = create_dir_all(dir);
        }

        let appid_str = steam.appid.to_string();
        if let Err(e) = write(&appid_file, &appid_str) {
            warn!("Failed to write app ID to {:?}: {}", appid_file, e);
        } else {
            info!(
                "Tracked Steam app ID {} for mount point {:?}",
                appid_str, mount_point
            );
        }
    }
}

fn cleanup_steam_appid(mount_point: &Path) {
    let appid_file = appid_file_path(mount_point);
    if appid_file.exists() {
        if let Err(e) = std::fs::remove_file(&appid_file) {
            warn!("Failed to remove app ID file {:?}: {}", appid_file, e);
        } else {
            debug!("Cleaned up app ID tracking for {:?}", mount_point);
        }
    }
}
