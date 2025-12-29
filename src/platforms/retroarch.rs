use crate::utils::paths::PathResolver;
use crate::{CartridgeConfig, CartridgeError, PlatformConfig, Result};
use log::{debug, info};
use std::path::Path;
use std::process::{Child, Command};

use super::PlatformLauncher;

pub struct RetroArchLauncher;

impl RetroArchLauncher {
    pub fn new() -> Self {
        Self
    }

    fn check_retroarch_available(&self) -> Result<()> {
        which::which("retroarch").map_err(|_| {
            CartridgeError::PlatformUnavailable(
                "RetroArch not found. Please install RetroArch.".to_string(),
            )
        })?;

        Ok(())
    }
}

impl PlatformLauncher for RetroArchLauncher {
    fn validate(&self, config: &CartridgeConfig, _mount_point: &Path) -> Result<()> {
        self.check_retroarch_available()?;

        match &config.platform_config {
            PlatformConfig::RetroArch { retroarch } => {
                if retroarch.core.is_empty() {
                    return Err(CartridgeError::MissingField("retroarch.core".to_string()));
                }
                if retroarch.rom.as_os_str().is_empty() {
                    return Err(CartridgeError::MissingField("retroarch.rom".to_string()));
                }
                Ok(())
            }
            _ => Err(CartridgeError::InvalidConfig(
                "Expected RetroArch configuration".to_string(),
            )),
        }
    }

    fn launch(&self, config: &CartridgeConfig, mount_point: &Path) -> Result<Child> {
        let retroarch_config = match &config.platform_config {
            PlatformConfig::RetroArch { retroarch } => retroarch,
            _ => {
                return Err(CartridgeError::InvalidConfig(
                    "Not a RetroArch cartridge".to_string(),
                ))
            }
        };

        let resolver = PathResolver::new(mount_point.to_path_buf());

        info!(
            "Launching RetroArch game: {} (core: {})",
            config.name, retroarch_config.core
        );

        let rom_path = resolver.resolve(&retroarch_config.rom);

        debug!("ROM path: {:?}", rom_path);
        debug!("Core: {}", retroarch_config.core);

        // Build RetroArch command
        let mut cmd = Command::new("retroarch");
        cmd.arg("-L").arg(&retroarch_config.core);
        cmd.arg(&rom_path);

        // Add custom config if specified
        if let Some(config_path) = &retroarch_config.config {
            cmd.arg("--config").arg(resolver.resolve(config_path));
        }

        // Launch in fullscreen
        cmd.arg("--fullscreen");

        // Explicitly pass display-related environment variables to ensure GUI apps work
        let mut env_vars = Vec::new();

        // Set DISPLAY for X11 support
        if let Ok(display) = std::env::var("DISPLAY") {
            debug!("Setting DISPLAY={}", display);
            env_vars.push(format!("DISPLAY={}", display));
            cmd.env("DISPLAY", display);
        }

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

        if let Ok(xdg_runtime_dir) = std::env::var("XDG_RUNTIME_DIR") {
            debug!("Setting XDG_RUNTIME_DIR={}", xdg_runtime_dir);
            env_vars.push(format!("XDG_RUNTIME_DIR={}", xdg_runtime_dir));
            cmd.env("XDG_RUNTIME_DIR", xdg_runtime_dir);
        }

        if let Ok(dbus_session) = std::env::var("DBUS_SESSION_BUS_ADDRESS") {
            debug!("Setting DBUS_SESSION_BUS_ADDRESS={}", dbus_session);
            env_vars.push(format!("DBUS_SESSION_BUS_ADDRESS={}", dbus_session));
            cmd.env("DBUS_SESSION_BUS_ADDRESS", dbus_session);
        }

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

        // Log the full command for debugging
        info!(
            "Executing: {} retroarch -L {} {} --fullscreen",
            env_vars.join(" "),
            retroarch_config.core,
            rom_path.display()
        );
        debug!("Full command structure: {:?}", cmd);

        let child = cmd.spawn().map_err(|e| {
            CartridgeError::LaunchFailed(format!("Failed to launch RetroArch: {}", e))
        })?;

        Ok(child)
    }
}

impl Default for RetroArchLauncher {
    fn default() -> Self {
        Self::new()
    }
}
