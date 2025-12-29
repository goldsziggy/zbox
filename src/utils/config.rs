use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::PathBuf;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserConfig {
    pub custom_platforms: Vec<CustomPlatform>,
    pub platform_overrides: HashMap<String, String>, // binary_name -> custom_path
    pub last_output_directory: Option<PathBuf>,
    pub show_only_installed: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CustomPlatform {
    pub name: String,
    pub binary_name: String,
    pub binary_path: PathBuf,
    pub default_args: Vec<String>,
    pub supports_rom_variable: bool,
}

impl Default for UserConfig {
    fn default() -> Self {
        Self {
            custom_platforms: Vec::new(),
            platform_overrides: HashMap::new(),
            last_output_directory: None,
            show_only_installed: true,
        }
    }
}

impl UserConfig {
    /// Get the config file path
    pub fn config_path() -> PathBuf {
        if let Some(config_dir) = dirs::config_dir() {
            config_dir.join("cartridge-launcher").join("config.yaml")
        } else {
            PathBuf::from(".cartridge-launcher-config.yaml")
        }
    }

    /// Load configuration from disk
    pub fn load() -> Self {
        let path = Self::config_path();

        if !path.exists() {
            return Self::default();
        }

        match std::fs::read_to_string(&path) {
            Ok(content) => match serde_yaml::from_str(&content) {
                Ok(config) => config,
                Err(e) => {
                    eprintln!("Failed to parse config: {}", e);
                    Self::default()
                }
            },
            Err(e) => {
                eprintln!("Failed to read config: {}", e);
                Self::default()
            }
        }
    }

    /// Save configuration to disk
    pub fn save(&self) -> Result<(), String> {
        let path = Self::config_path();

        // Create parent directory if it doesn't exist
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create config directory: {}", e))?;
        }

        let yaml = serde_yaml::to_string(self)
            .map_err(|e| format!("Failed to serialize config: {}", e))?;

        std::fs::write(&path, yaml).map_err(|e| format!("Failed to write config: {}", e))?;

        Ok(())
    }

    /// Add a custom platform
    pub fn add_custom_platform(&mut self, platform: CustomPlatform) {
        // Remove existing platform with same name
        self.custom_platforms.retain(|p| p.name != platform.name);
        self.custom_platforms.push(platform);
    }

    /// Remove a custom platform
    pub fn remove_custom_platform(&mut self, name: &str) {
        self.custom_platforms.retain(|p| p.name != name);
    }

    /// Set a binary path override
    pub fn set_platform_override(&mut self, binary_name: String, path: String) {
        self.platform_overrides.insert(binary_name, path);
    }

    /// Get the binary path for a platform (checking overrides first)
    pub fn get_binary_path(&self, binary_name: &str) -> Option<String> {
        self.platform_overrides.get(binary_name).cloned()
    }
}

// Add dirs crate for cross-platform config directories
// This will need to be added to Cargo.toml
