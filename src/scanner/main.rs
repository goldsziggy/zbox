mod dbus_service;

use cartridge_launcher::utils::{init_logger, Notifier};
use cartridge_launcher::validators::YamlValidator;
use cartridge_launcher::CartridgeConfig;
use clap::Parser;
use colored::*;
use log::{debug, error, info, warn};
use std::fs::{create_dir_all, write};
use std::io::{self, IsTerminal, Write};
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Parser)]
#[command(name = "cartridge-scanner")]
#[command(about = "Scans USB drives for cartridge.yaml files")]
struct Args {
    /// USB mount point to scan
    #[arg(value_name = "MOUNT_POINT")]
    mount_point: PathBuf,

    /// Enable debug logging
    #[arg(short, long)]
    debug: bool,

    /// Disable notifications
    #[arg(long)]
    no_notify: bool,

    /// Don't launch, just validate
    #[arg(long)]
    validate_only: bool,
}

#[derive(Debug, Clone)]
struct CartridgeCandidate {
    path: PathBuf,
    config: CartridgeConfig,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum SelectionMode {
    Auto,
    Prompt,
    First,
}

impl SelectionMode {
    fn from_env() -> Self {
        match std::env::var("SELECTION_MODE")
            .unwrap_or_else(|_| "auto".to_string())
            .to_lowercase()
            .as_str()
        {
            "prompt" => SelectionMode::Prompt,
            "first" => SelectionMode::First,
            _ => SelectionMode::Auto,
        }
    }
}

#[tokio::main]
async fn main() {
    let args = Args::parse();

    init_logger(args.debug);

    info!("Cartridge scanner started");
    debug!("Mount point: {:?}", args.mount_point);

    let notifier = Notifier::new(!args.no_notify);

    // Start DBus service
    let dbus_connection = match dbus_service::start_dbus_service().await {
        Ok(conn) => {
            info!("DBus service started: org.opengamepadui.Cartridge");
            Some(conn)
        }
        Err(e) => {
            warn!(
                "Failed to start DBus service: {}. Continuing without DBus.",
                e
            );
            None
        }
    };

    // Verify mount point exists
    if !args.mount_point.exists() {
        error!("Mount point does not exist: {:?}", args.mount_point);
        eprintln!(
            "{} Mount point does not exist: {}",
            "Error:".red().bold(),
            args.mount_point.display()
        );
        std::process::exit(1);
    }

    // Find cartridge.yaml
    let validator = YamlValidator::new();
    let selection_mode = SelectionMode::from_env();

    let cartridge_paths = validator.find_cartridges(&args.mount_point);
    if cartridge_paths.is_empty() {
        debug!("No cartridge.yaml files found");
        println!("{} No cartridge.yaml found", "✗".yellow());
        std::process::exit(0);
    }

    let mut candidates: Vec<CartridgeCandidate> = Vec::new();
    for path in cartridge_paths {
        match CartridgeConfig::from_file(&path) {
            Ok(cfg) => {
                info!("Loaded cartridge: {} ({})", cfg.name, path.display());
                if let Err(e) = validator.validate(&cfg) {
                    warn_invalid(&path, &format!("validation failed: {}", e));
                    continue;
                }
                candidates.push(CartridgeCandidate { path, config: cfg });
            }
            Err(e) => {
                warn_invalid(&path, &format!("parse failed: {}", e));
            }
        }
    }

    if candidates.is_empty() {
        println!("{} No valid cartridge.yaml found", "✗".yellow());
        std::process::exit(0);
    }

    candidates.sort_by(|a, b| {
        a.config
            .name
            .to_lowercase()
            .cmp(&b.config.name.to_lowercase())
    });

    let selected = select_cartridge(&candidates, selection_mode);
    let selected = match selected {
        Some(c) => c,
        None => {
            println!("{} No cartridge selected", "✗".yellow());
            std::process::exit(0);
        }
    };

    println!(
        "{} Selected cartridge: {}",
        "✓".green().bold(),
        selected.config.name
    );

    // Parse and validate cartridge
    let config = selected.config.clone();

    println!(
        "{} Cartridge validated: {} ({})",
        "✓".green().bold(),
        config.name.bold(),
        config.platform
    );

    cache_cartridge_files(&args.mount_point, &selected.path, &config);

    notifier.notify_cartridge_detected(&config.name);

    // Add cartridge to DBus state and emit signal
    if let Some(ref connection) = dbus_connection {
        let yaml_path = selected.path.to_string_lossy().to_string();
        let mount_point = args.mount_point.to_string_lossy().to_string();

        // Add to service state
        if let Err(e) =
            dbus_service::add_cartridge_to_state(connection, yaml_path.clone(), mount_point.clone())
                .await
        {
            warn!("Failed to add cartridge to DBus state: {}", e);
        }

        // Emit CartridgeInserted signal
        if let Err(e) =
            dbus_service::emit_cartridge_inserted(connection, yaml_path, mount_point).await
        {
            warn!("Failed to emit CartridgeInserted signal: {}", e);
        }
    }

    // If validate-only mode, stop here
    if args.validate_only {
        info!("Validate-only mode, exiting");
        std::process::exit(0);
    }

    // Launch the cartridge-launcher
    info!("Spawning cartridge-launcher");
    println!("{} Launching game...", "→".cyan().bold());

    // Determine launcher binary path - prefer same directory as scanner
    let launcher_bin = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.join("cartridge-launcher")))
        .filter(|p| p.exists())
        .unwrap_or_else(|| PathBuf::from("cartridge-launcher"));

    debug!("Using launcher binary: {:?}", launcher_bin);

    let launcher_result = Command::new(&launcher_bin)
        .arg(&selected.path)
        .arg("--mount-point")
        .arg(&args.mount_point)
        .status();

    match launcher_result {
        Ok(status) => {
            if status.success() {
                info!("Launcher exited successfully");
                println!("{} Game exited", "✓".green().bold());
            } else {
                error!("Launcher exited with error: {:?}", status);
                eprintln!("{} Launch failed", "Error:".red().bold());
                std::process::exit(1);
            }
        }
        Err(e) => {
            error!("Failed to spawn launcher: {}", e);
            eprintln!("{} Failed to launch: {}", "Error:".red().bold(), e);
            notifier.notify_error(&format!("Failed to launch: {}", e));
            std::process::exit(1);
        }
    }
}

fn warn_invalid(path: &Path, msg: &str) {
    error!("Skipping {} ({})", path.display(), msg);
    println!(
        "{} Skipping {} ({})",
        "⚠".yellow().bold(),
        path.display(),
        msg
    );
}

fn select_cartridge<'a>(
    candidates: &'a [CartridgeCandidate],
    mode: SelectionMode,
) -> Option<&'a CartridgeCandidate> {
    if candidates.len() == 1 {
        return candidates.first();
    }

    let mut defaults: Vec<&CartridgeCandidate> = candidates
        .iter()
        .filter(|c| c.config.default.unwrap_or(false))
        .collect();

    if let Some(default) = defaults.first() {
        return Some(default);
    }

    match mode {
        SelectionMode::First => candidates.first(),
        SelectionMode::Auto => {
            if is_interactive() {
                prompt_user(candidates)
            } else {
                candidates.first()
            }
        }
        SelectionMode::Prompt => {
            if is_interactive() {
                prompt_user(candidates)
            } else {
                candidates.first()
            }
        }
    }
}

fn is_interactive() -> bool {
    io::stdin().is_terminal() && io::stdout().is_terminal()
}

fn prompt_user<'a>(candidates: &'a [CartridgeCandidate]) -> Option<&'a CartridgeCandidate> {
    print!("\x1B[2J\x1B[H"); // clear screen
    println!("{}", "Multiple cartridges detected".bold());
    for (idx, c) in candidates.iter().enumerate() {
        println!("  [{}] {}", idx + 1, c.config.name);
    }
    print!("Select a cartridge [1-{}] (default 1): ", candidates.len());
    let _ = io::stdout().flush();

    let mut input = String::new();
    if io::stdin().read_line(&mut input).is_err() {
        return candidates.first();
    }

    let trimmed = input.trim();
    if trimmed.is_empty() {
        return candidates.first();
    }

    if let Ok(choice) = trimmed.parse::<usize>() {
        if choice >= 1 && choice <= candidates.len() {
            return candidates.get(choice - 1);
        }
    }

    candidates.first()
}

fn sanitize_mount_point(mount_point: &Path) -> String {
    mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect()
}

fn cache_dirs() -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    let current_uid = std::env::var("UID")
        .or_else(|_| std::env::var("SUDO_UID"))
        .ok()
        .or_else(|| {
            Command::new("id")
                .arg("-u")
                .output()
                .ok()
                .and_then(|o| String::from_utf8(o.stdout).ok())
                .map(|s| s.trim().to_string())
        });

    if let Ok(runtime_dir) = std::env::var("XDG_RUNTIME_DIR") {
        dirs.push(PathBuf::from(runtime_dir).join("cartridge-launcher"));
    } else {
        // Try common runtime base for current uid
        if let Some(uid) = &current_uid {
            dirs.push(PathBuf::from(format!("/run/user/{uid}/cartridge-launcher")));
        }
    }
    dirs.push(PathBuf::from("/tmp/cartridge-launcher"));
    dirs.push(PathBuf::from("/run/cartridge-launcher"));
    dirs
}

fn cache_cartridge_files(mount_point: &Path, yaml_path: &Path, config: &CartridgeConfig) {
    let sanitized = sanitize_mount_point(mount_point);
    let mut cached_any = false;

    for dir in cache_dirs() {
        let yaml_cache = dir.join(format!("{sanitized}.yaml"));
        let meta_cache = dir.join(format!("{sanitized}.path"));
        let kill_cache = dir.join(format!("{sanitized}.kill"));
        let cmd_cache = dir.join(format!("{sanitized}.rmcmd"));

        if let Some(parent) = yaml_cache.parent() {
            let _ = create_dir_all(parent);
        }

        if let Ok(contents) = std::fs::read_to_string(yaml_path) {
            let _ = write(&yaml_cache, contents);
            let _ = write(&meta_cache, yaml_path.to_string_lossy().as_ref());
            cached_any = true;
            debug!("Cached cartridge.yaml to {:?}", yaml_cache);
        }

        if let Some(on_remove) = &config.on_remove {
            if !on_remove.kill_processes.is_empty() {
                let body = on_remove.kill_processes.join("\n");
                let _ = write(&kill_cache, body);
                cached_any = true;
                debug!("Cached on-remove kill patterns to {:?}", kill_cache);
            }
            if !on_remove.commands.is_empty() {
                let body = on_remove.commands.join("\n");
                let _ = write(&cmd_cache, body);
                cached_any = true;
                debug!("Cached on-remove commands to {:?}", cmd_cache);
            }
        }
    }

    if cached_any {
        info!(
            "Cached cartridge removal data for mount {:?} (sanitized: {})",
            mount_point, sanitized
        );
    } else {
        debug!(
            "Did not cache cartridge removal data (could not read yaml or no on_remove actions)"
        );
    }
}
