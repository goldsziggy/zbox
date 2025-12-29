use crate::{CartridgeConfig, CartridgeError, PlatformConfig, Result};
use log::{debug, info};
use std::path::Path;
use std::process::{Child, Command};

use super::PlatformLauncher;

pub struct MameLauncher;

impl MameLauncher {
    pub fn new() -> Self {
        Self
    }

    fn check_mame_available(&self) -> Result<()> {
        which::which("mame").map_err(|_| {
            CartridgeError::PlatformUnavailable("MAME not found. Please install MAME.".to_string())
        })?;

        Ok(())
    }
}

impl PlatformLauncher for MameLauncher {
    fn validate(&self, config: &CartridgeConfig, _mount_point: &Path) -> Result<()> {
        self.check_mame_available()?;

        match &config.platform_config {
            PlatformConfig::Mame { mame } => {
                if mame.rom.is_empty() {
                    return Err(CartridgeError::MissingField("mame.rom".to_string()));
                }
                Ok(())
            }
            _ => Err(CartridgeError::InvalidConfig(
                "Expected MAME configuration".to_string(),
            )),
        }
    }

    fn launch(&self, config: &CartridgeConfig, _mount_point: &Path) -> Result<Child> {
        let mame_config = match &config.platform_config {
            PlatformConfig::Mame { mame } => mame,
            _ => {
                return Err(CartridgeError::InvalidConfig(
                    "Not a MAME cartridge".to_string(),
                ))
            }
        };

        info!(
            "Launching MAME game: {} (rom: {})",
            config.name, mame_config.rom
        );

        let mut cmd = Command::new("mame");
        cmd.arg(&mame_config.rom);

        // Add custom arguments
        for arg in &mame_config.args {
            cmd.arg(arg);
        }

        debug!("MAME command: {:?}", cmd);

        let child = cmd
            .spawn()
            .map_err(|e| CartridgeError::LaunchFailed(format!("Failed to launch MAME: {}", e)))?;

        Ok(child)
    }
}

impl Default for MameLauncher {
    fn default() -> Self {
        Self::new()
    }
}
