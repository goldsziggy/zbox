use crate::{CartridgeConfig, CartridgeError, Result, CARTRIDGE_VERSION};
use std::collections::BTreeSet;
use std::path::PathBuf;
use walkdir::WalkDir;

pub struct YamlValidator;

impl YamlValidator {
    pub fn new() -> Self {
        Self
    }

    /// Validate a cartridge configuration
    pub fn validate(&self, config: &CartridgeConfig) -> Result<()> {
        // Version check
        if config.version != CARTRIDGE_VERSION {
            return Err(CartridgeError::InvalidVersion {
                expected: CARTRIDGE_VERSION.to_string(),
                actual: config.version.clone(),
            });
        }

        // Required fields
        if config.name.trim().is_empty() {
            return Err(CartridgeError::MissingField("name".to_string()));
        }

        if config.platform.trim().is_empty() {
            return Err(CartridgeError::MissingField("platform".to_string()));
        }

        // Validate platform-specific config
        self.validate_platform_config(config)?;

        Ok(())
    }

    fn validate_platform_config(&self, config: &CartridgeConfig) -> Result<()> {
        use crate::PlatformConfig;

        match &config.platform_config {
            PlatformConfig::Steam { steam } => {
                if steam.appid == 0 {
                    return Err(CartridgeError::InvalidConfig(
                        "Steam appid cannot be 0".to_string(),
                    ));
                }
            }
            PlatformConfig::RetroArch { retroarch } => {
                if retroarch.core.trim().is_empty() {
                    return Err(CartridgeError::MissingField("retroarch.core".to_string()));
                }
                if retroarch.rom.as_os_str().is_empty() {
                    return Err(CartridgeError::MissingField("retroarch.rom".to_string()));
                }
            }
            PlatformConfig::Emulator { emulator } => {
                if emulator.binary.trim().is_empty() {
                    return Err(CartridgeError::MissingField("emulator.binary".to_string()));
                }
                if emulator.rom.as_os_str().is_empty() {
                    return Err(CartridgeError::MissingField("emulator.rom".to_string()));
                }
            }
            PlatformConfig::Mame { mame } => {
                if mame.rom.trim().is_empty() {
                    return Err(CartridgeError::MissingField("mame.rom".to_string()));
                }
            }
        }

        Ok(())
    }

    /// Find cartridge.yaml on a USB drive
    pub fn find_cartridge(&self, mount_point: &PathBuf) -> Result<PathBuf> {
        let mut all = self.find_cartridges(mount_point);
        all.pop().ok_or_else(|| {
            CartridgeError::NotFound(format!(
                "No cartridge.yaml found in {}",
                mount_point.display()
            ))
        })
    }

    /// Find all cartridge.yaml files on a USB drive (depth-limited for safety)
    pub fn find_cartridges(&self, mount_point: &PathBuf) -> Vec<PathBuf> {
        let mut found: BTreeSet<PathBuf> = BTreeSet::new();

        // deterministic, shallow search to avoid slow scans or traversal attacks
        for entry in WalkDir::new(mount_point)
            .max_depth(2)
            .follow_links(false)
            .into_iter()
            .filter_map(|e| e.ok())
        {
            if entry.file_type().is_file() && entry.file_name() == "cartridge.yaml" {
                found.insert(entry.path().to_path_buf());
            }
        }

        found.into_iter().collect()
    }
}

impl Default for YamlValidator {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{PlatformConfig, SteamConfig};

    #[test]
    fn test_validate_valid_config() {
        let config = CartridgeConfig {
            version: CARTRIDGE_VERSION.to_string(),
            name: "Test Game".to_string(),
            platform: "steam".to_string(),
            platform_config: PlatformConfig::Steam {
                steam: SteamConfig {
                    appid: 123,
                    launch_options: None,
                },
            },
            default: None,
            metadata: None,
            pre_launch: None,
            post_exit: None,
            chimera_session: None,
            on_remove: None,
        };

        let validator = YamlValidator::new();
        assert!(validator.validate(&config).is_ok());
    }

    #[test]
    fn test_validate_invalid_version() {
        let config = CartridgeConfig {
            version: "2.0".to_string(),
            name: "Test Game".to_string(),
            platform: "steam".to_string(),
            platform_config: PlatformConfig::Steam {
                steam: SteamConfig {
                    appid: 123,
                    launch_options: None,
                },
            },
            default: None,
            metadata: None,
            pre_launch: None,
            post_exit: None,
            chimera_session: None,
            on_remove: None,
        };

        let validator = YamlValidator::new();
        assert!(validator.validate(&config).is_err());
    }
}
