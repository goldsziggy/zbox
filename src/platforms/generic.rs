use crate::utils::paths::PathResolver;
use crate::validators::SecurityValidator;
use crate::{CartridgeConfig, CartridgeError, PlatformConfig, Result};
use log::{debug, info};
use std::path::{Path, PathBuf};
use std::process::{Child, Command};

use super::PlatformLauncher;

pub struct GenericEmulatorLauncher;

impl GenericEmulatorLauncher {
    pub fn new() -> Self {
        Self
    }
}

impl PlatformLauncher for GenericEmulatorLauncher {
    fn validate(&self, config: &CartridgeConfig, _mount_point: &Path) -> Result<()> {
        let emulator_config = match &config.platform_config {
            PlatformConfig::Emulator { emulator } => emulator,
            _ => {
                return Err(CartridgeError::InvalidConfig(
                    "Expected emulator configuration".to_string(),
                ))
            }
        };

        // Check if binary exists
        which::which(&emulator_config.binary).map_err(|_| {
            CartridgeError::PlatformUnavailable(format!(
                "Emulator '{}' not found. Please install it.",
                emulator_config.binary
            ))
        })?;

        // Validate binary is allowed (security)
        let validator = SecurityValidator::new(PathBuf::from("/tmp")); // Placeholder
        validator.validate_binary(&emulator_config.binary)?;

        Ok(())
    }

    fn launch(&self, config: &CartridgeConfig, mount_point: &Path) -> Result<Child> {
        let emulator_config = match &config.platform_config {
            PlatformConfig::Emulator { emulator } => emulator,
            _ => {
                return Err(CartridgeError::InvalidConfig(
                    "Not an emulator cartridge".to_string(),
                ))
            }
        };

        info!(
            "Launching emulator: {} - {}",
            emulator_config.binary, config.name
        );

        let mut cmd = Command::new(&emulator_config.binary);

        let resolver = PathResolver::new(mount_point.to_path_buf());

        // Resolve ROM path
        let rom_path = resolver.resolve(&emulator_config.rom);

        // Process arguments with variable substitution
        for arg in &emulator_config.args {
            let processed = resolver.substitute_vars(arg, Some(&rom_path));

            cmd.arg(processed);
        }

        // Set working directory if specified
        if let Some(working_dir) = &emulator_config.working_dir {
            cmd.current_dir(resolver.resolve(working_dir));
        } else {
            cmd.current_dir(resolver.usb_root());
        }

        // Explicitly pass display-related environment variables to ensure GUI apps work
        // These are typically set by the wrapper script and need to be inherited
        let mut env_vars = Vec::new();

        // Set DISPLAY for X11 support
        let display = std::env::var("DISPLAY").unwrap_or_else(|_| ":0".to_string());
        debug!("Setting DISPLAY={}", display);
        env_vars.push(format!("DISPLAY={}", display));
        cmd.env("DISPLAY", display);

        // Set WAYLAND_DISPLAY for Wayland support
        if let Ok(wayland_display) = std::env::var("WAYLAND_DISPLAY") {
            debug!("Setting WAYLAND_DISPLAY={}", wayland_display);
            env_vars.push(format!("WAYLAND_DISPLAY={}", wayland_display));
            cmd.env("WAYLAND_DISPLAY", wayland_display);
        } else {
            // Fallback to common Wayland display name
            let default_wayland = "wayland-0";
            debug!("Setting WAYLAND_DISPLAY={} (default)", default_wayland);
            env_vars.push(format!("WAYLAND_DISPLAY={}", default_wayland));
            cmd.env("WAYLAND_DISPLAY", default_wayland);
        }

        // Set XDG_RUNTIME_DIR with sensible default
        let xdg_runtime_dir = std::env::var("XDG_RUNTIME_DIR")
            .unwrap_or_else(|_| "/run/user/1000".to_string());
        debug!("Setting XDG_RUNTIME_DIR={}", xdg_runtime_dir);
        env_vars.push(format!("XDG_RUNTIME_DIR={}", xdg_runtime_dir));
        cmd.env("XDG_RUNTIME_DIR", xdg_runtime_dir.clone());

        // Set DBUS_SESSION_BUS_ADDRESS with sensible default
        let dbus_session = std::env::var("DBUS_SESSION_BUS_ADDRESS")
            .unwrap_or_else(|_| format!("unix:path={}/bus", xdg_runtime_dir));
        debug!("Setting DBUS_SESSION_BUS_ADDRESS={}", dbus_session);
        env_vars.push(format!("DBUS_SESSION_BUS_ADDRESS={}", dbus_session));
        cmd.env("DBUS_SESSION_BUS_ADDRESS", dbus_session);

        // Only set XAUTHORITY if the file actually exists
        if let Ok(xauthority) = std::env::var("XAUTHORITY") {
            if Path::new(&xauthority).exists() {
                debug!("Setting XAUTHORITY={}", xauthority);
                env_vars.push(format!("XAUTHORITY={}", xauthority));
                cmd.env("XAUTHORITY", xauthority);
            } else {
                debug!("XAUTHORITY env var set but file doesn't exist: {}", xauthority);
            }
        } else {
            // Check if default Xauthority exists
            let home = std::env::var("HOME").unwrap_or_else(|_| "/home/gamer".to_string());
            let default_xauth = format!("{}/.Xauthority", home);
            if Path::new(&default_xauth).exists() {
                debug!("Setting XAUTHORITY={} (default)", default_xauth);
                env_vars.push(format!("XAUTHORITY={}", default_xauth));
                cmd.env("XAUTHORITY", &default_xauth);
            } else {
                debug!("No XAUTHORITY file found (Wayland session?)");
            }
        }

        // Allow Qt to use Wayland
        cmd.env("QT_QPA_PLATFORM", "wayland;xcb");

        // Log the full command for debugging
        info!(
            "Executing: {} {} {}",
            env_vars.join(" "),
            emulator_config.binary,
            emulator_config.args.iter()
                .map(|a| resolver.substitute_vars(a, Some(&rom_path)))
                .collect::<Vec<_>>()
                .join(" ")
        );
        debug!("Working directory: {:?}", cmd.get_current_dir());
        debug!("Full command structure: {:?}", cmd);

        let child = cmd.spawn().map_err(|e| {
            CartridgeError::LaunchFailed(format!("Failed to launch emulator: {}", e))
        })?;

        Ok(child)
    }
}

impl Default for GenericEmulatorLauncher {
    fn default() -> Self {
        Self::new()
    }
}
