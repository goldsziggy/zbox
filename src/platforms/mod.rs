pub mod generic;
pub mod mame;
pub mod retroarch;
pub mod steam;

use crate::{CartridgeConfig, Result};
use std::path::Path;
use std::process::Child;

/// Trait for platform-specific game launchers
pub trait PlatformLauncher {
    /// Validate that the platform is available and configuration is valid
    fn validate(&self, config: &CartridgeConfig, mount_point: &Path) -> Result<()>;

    /// Launch the game and return the process handle
    fn launch(&self, config: &CartridgeConfig, mount_point: &Path) -> Result<Child>;

    /// Optional cleanup after game exits
    fn cleanup(&self) -> Result<()> {
        Ok(())
    }
}

/// Factory function to create the appropriate launcher for a platform
pub fn create_launcher(platform: &str) -> Result<Box<dyn PlatformLauncher>> {
    match platform.to_lowercase().as_str() {
        "steam" => Ok(Box::new(steam::SteamLauncher::new())),
        "retroarch" => Ok(Box::new(retroarch::RetroArchLauncher::new())),
        "mame" => Ok(Box::new(mame::MameLauncher::new())),
        "dolphin" | "pcsx2" | "ppsspp" | "emulator" => {
            Ok(Box::new(generic::GenericEmulatorLauncher::new()))
        }
        _ => Err(crate::CartridgeError::PlatformUnavailable(format!(
            "Unknown platform: {}",
            platform
        ))),
    }
}
