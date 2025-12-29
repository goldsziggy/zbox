pub mod platforms;
pub mod utils;
pub mod validators;

use serde::{Deserialize, Serialize};
use std::path::PathBuf;
use thiserror::Error;

/// Current cartridge schema version
pub const CARTRIDGE_VERSION: &str = "1.0";

/// Errors that can occur during cartridge processing
#[derive(Debug, Error)]
pub enum CartridgeError {
    #[error("Cartridge file not found: {0}")]
    NotFound(String),

    #[error("Invalid YAML: {0}")]
    InvalidYaml(#[from] serde_yaml::Error),

    #[error("Invalid cartridge version: expected {expected}, got {actual}")]
    InvalidVersion { expected: String, actual: String },

    #[error("Security violation: {0}")]
    SecurityViolation(String),

    #[error("Platform not available: {0}")]
    PlatformUnavailable(String),

    #[error("Missing required field: {0}")]
    MissingField(String),

    #[error("Invalid configuration: {0}")]
    InvalidConfig(String),

    #[error("Launch failed: {0}")]
    LaunchFailed(String),

    #[error("IO error: {0}")]
    Io(#[from] std::io::Error),

    #[error("Path error: {0}")]
    PathError(String),
}

pub type Result<T> = std::result::Result<T, CartridgeError>;

/// Default exit session for ChimeraOS
fn default_exit_session() -> String {
    "steam".to_string()
}

/// ChimeraOS session management configuration
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct ChimeraSession {
    /// Session to switch to before launch (e.g., "desktop", "desktop-xorg")
    pub launch_session: String,

    /// Session to return to after exit (defaults to "steam")
    #[serde(default = "default_exit_session")]
    pub exit_session: String,
}

/// Main cartridge configuration structure
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct CartridgeConfig {
    pub version: String,
    pub name: String,
    pub platform: String,

    #[serde(flatten)]
    pub platform_config: PlatformConfig,

    #[serde(default)]
    pub default: Option<bool>,

    #[serde(default)]
    pub metadata: Option<Metadata>,

    #[serde(default)]
    pub pre_launch: Option<Vec<String>>,

    #[serde(default)]
    pub post_exit: Option<Vec<String>>,

    #[serde(default)]
    pub chimera_session: Option<ChimeraSession>,

    #[serde(default)]
    pub on_remove: Option<OnRemove>,
}

/// Platform-specific configurations
#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(untagged)]
pub enum PlatformConfig {
    Steam { steam: SteamConfig },
    RetroArch { retroarch: RetroArchConfig },
    Emulator { emulator: EmulatorConfig },
    Mame { mame: MameConfig },
}

/// Steam platform configuration
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct SteamConfig {
    pub appid: u64,
    #[serde(default)]
    pub launch_options: Option<String>,
}

/// RetroArch configuration
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct RetroArchConfig {
    pub core: String,
    pub rom: PathBuf,
    #[serde(default)]
    pub config: Option<PathBuf>,
}

/// Generic emulator configuration
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct EmulatorConfig {
    pub binary: String,
    pub rom: PathBuf,
    #[serde(default)]
    pub args: Vec<String>,
    #[serde(default)]
    pub working_dir: Option<PathBuf>,
}

/// MAME configuration
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct MameConfig {
    pub rom: String,
    #[serde(default)]
    pub bios: Option<String>,
    #[serde(default)]
    pub args: Vec<String>,
}

/// Actions to perform when a cartridge is removed
#[derive(Debug, Clone, Deserialize, Serialize, Default)]
pub struct OnRemove {
    /// Process name/command-line matchers to terminate on removal (pkill -f)
    #[serde(default)]
    pub kill_processes: Vec<String>,
    /// Shell commands to run on removal
    #[serde(default)]
    pub commands: Vec<String>,
}

/// Optional metadata
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct Metadata {
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub publisher: Option<String>,
    #[serde(default)]
    pub year: Option<u16>,
    #[serde(default)]
    pub artwork: Option<PathBuf>,
}

impl CartridgeConfig {
    /// Load cartridge configuration from a YAML file
    pub fn from_file(path: &PathBuf) -> Result<Self> {
        let contents = std::fs::read_to_string(path)
            .map_err(|_| CartridgeError::NotFound(path.to_string_lossy().to_string()))?;

        let config: CartridgeConfig = serde_yaml::from_str(&contents)?;

        // Validate version
        if config.version != CARTRIDGE_VERSION {
            return Err(CartridgeError::InvalidVersion {
                expected: CARTRIDGE_VERSION.to_string(),
                actual: config.version,
            });
        }

        Ok(config)
    }

    /// Get the platform name
    pub fn platform_name(&self) -> &str {
        &self.platform
    }

    /// Validate the configuration
    pub fn validate(&self) -> Result<()> {
        if self.name.is_empty() {
            return Err(CartridgeError::MissingField("name".to_string()));
        }

        if self.platform.is_empty() {
            return Err(CartridgeError::MissingField("platform".to_string()));
        }

        Ok(())
    }

    /// Get effective pre-launch commands (chimera_session + explicit pre_launch)
    pub fn effective_pre_launch(&self) -> Vec<String> {
        let mut commands = Vec::new();

        // Add chimera session switch if configured
        if let Some(session) = &self.chimera_session {
            commands.push(format!("chimera-session {}", session.launch_session));
        }

        // Add explicit pre_launch commands (they extend the session switch)
        if let Some(pre_launch) = &self.pre_launch {
            commands.extend_from_slice(pre_launch);
        }

        commands
    }

    /// Get effective post-exit commands (explicit post_exit + chimera_session)
    pub fn effective_post_exit(&self) -> Vec<String> {
        let mut commands = Vec::new();

        // Add explicit post_exit commands first
        if let Some(post_exit) = &self.post_exit {
            commands.extend_from_slice(post_exit);
        }

        // Add chimera session restore if configured
        if let Some(session) = &self.chimera_session {
            commands.push(format!("chimera-session {}", session.exit_session));
        }

        commands
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_deserialize_steam_config() {
        let yaml = r#"
version: "1.0"
name: "Portal 2"
platform: "steam"
steam:
  appid: 620
  launch_options: "-fullscreen"
"#;

        let config: CartridgeConfig = serde_yaml::from_str(yaml).unwrap();
        assert_eq!(config.name, "Portal 2");
        assert_eq!(config.platform, "steam");

        match config.platform_config {
            PlatformConfig::Steam { steam } => {
                assert_eq!(steam.appid, 620);
                assert_eq!(steam.launch_options, Some("-fullscreen".to_string()));
            }
            _ => panic!("Expected Steam config"),
        }
    }

    #[test]
    fn test_deserialize_retroarch_config() {
        let yaml = r#"
version: "1.0"
name: "Pokemon Emerald"
platform: "retroarch"
retroarch:
  core: "mgba_libretro"
  rom: "roms/pokemon.gba"
"#;

        let config: CartridgeConfig = serde_yaml::from_str(yaml).unwrap();
        assert_eq!(config.name, "Pokemon Emerald");

        match config.platform_config {
            PlatformConfig::RetroArch { retroarch } => {
                assert_eq!(retroarch.core, "mgba_libretro");
                assert_eq!(retroarch.rom, PathBuf::from("roms/pokemon.gba"));
            }
            _ => panic!("Expected RetroArch config"),
        }
    }
}
