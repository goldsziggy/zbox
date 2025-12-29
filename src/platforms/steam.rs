use crate::{CartridgeConfig, CartridgeError, PlatformConfig, Result};
use log::{debug, info};
use std::path::Path;
use std::process::{Child, Command};

use super::PlatformLauncher;

pub struct SteamLauncher;

impl SteamLauncher {
    pub fn new() -> Self {
        Self
    }

    fn check_steam_available(&self) -> Result<()> {
        // Check if steam is in PATH
        which::which("steam").map_err(|_| {
            CartridgeError::PlatformUnavailable(
                "Steam client not found. Please install Steam.".to_string(),
            )
        })?;

        Ok(())
    }
}

impl PlatformLauncher for SteamLauncher {
    fn validate(&self, config: &CartridgeConfig, _mount_point: &Path) -> Result<()> {
        // Check Steam is installed
        self.check_steam_available()?;

        // Validate config has Steam section
        match &config.platform_config {
            PlatformConfig::Steam { steam } => {
                if steam.appid == 0 {
                    return Err(CartridgeError::InvalidConfig(
                        "Steam appid cannot be 0".to_string(),
                    ));
                }
                Ok(())
            }
            _ => Err(CartridgeError::InvalidConfig(
                "Expected Steam configuration".to_string(),
            )),
        }
    }

    fn launch(&self, config: &CartridgeConfig, _mount_point: &Path) -> Result<Child> {
        let steam_config = match &config.platform_config {
            PlatformConfig::Steam { steam } => steam,
            _ => {
                return Err(CartridgeError::InvalidConfig(
                    "Not a Steam cartridge".to_string(),
                ))
            }
        };

        info!(
            "Launching Steam game: {} (appid: {})",
            config.name, steam_config.appid
        );

        // Build Steam URL: steam://rungameid/<appid>
        let steam_url = if let Some(launch_opts) = &steam_config.launch_options {
            format!("steam://rungameid/{}?{}", steam_config.appid, launch_opts)
        } else {
            format!("steam://rungameid/{}", steam_config.appid)
        };

        debug!("Steam URL: {}", steam_url);

        // Launch via xdg-open or steam directly
        let child = Command::new("xdg-open")
            .arg(&steam_url)
            .spawn()
            .or_else(|_| {
                // Fallback to steam command directly
                Command::new("steam")
                    .arg(format!("steam://rungameid/{}", steam_config.appid))
                    .spawn()
            })
            .map_err(|e| CartridgeError::LaunchFailed(format!("Failed to launch Steam: {}", e)))?;

        Ok(child)
    }
}

impl Default for SteamLauncher {
    fn default() -> Self {
        Self::new()
    }
}
