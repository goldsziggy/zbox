use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DetectedPlatform {
    pub name: String,
    pub binary_name: String,
    pub binary_path: Option<PathBuf>,
    pub installed: bool,
    pub platform_type: PlatformType,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum PlatformType {
    Steam,
    RetroArch,
    Mame,
    Emulator,
}

pub struct PlatformDetector {
    common_paths: Vec<PathBuf>,
}

impl PlatformDetector {
    pub fn new() -> Self {
        let mut common_paths = vec![
            PathBuf::from("/usr/bin"),
            PathBuf::from("/usr/local/bin"),
            PathBuf::from("/opt"),
            PathBuf::from("/usr/games"),
        ];

        // Add platform-specific paths
        #[cfg(target_os = "linux")]
        {
            common_paths.push(PathBuf::from("/usr/share/applications"));
            common_paths.push(PathBuf::from("/var/lib/flatpak/exports/bin"));
            common_paths.push(PathBuf::from(format!(
                "{}/.local/share/flatpak/exports/bin",
                std::env::var("HOME").unwrap_or_default()
            )));
            common_paths.push(PathBuf::from(format!(
                "{}/.local/bin",
                std::env::var("HOME").unwrap_or_default()
            )));
        }

        #[cfg(target_os = "macos")]
        {
            common_paths.push(PathBuf::from("/Applications"));
            common_paths.push(PathBuf::from(format!(
                "{}/Applications",
                std::env::var("HOME").unwrap_or_default()
            )));
            common_paths.push(PathBuf::from("/opt/homebrew/bin"));
            common_paths.push(PathBuf::from("/usr/local/Cellar"));
        }

        #[cfg(target_os = "windows")]
        {
            common_paths.push(PathBuf::from("C:\\Program Files"));
            common_paths.push(PathBuf::from("C:\\Program Files (x86)"));
            if let Ok(appdata) = std::env::var("LOCALAPPDATA") {
                common_paths.push(PathBuf::from(appdata));
            }
        }

        Self { common_paths }
    }

    /// Get list of known platforms to check for
    fn get_known_platforms() -> Vec<(String, String, PlatformType)> {
        vec![
            // Steam
            (
                "Steam".to_string(),
                "steam".to_string(),
                PlatformType::Steam,
            ),
            // RetroArch
            (
                "RetroArch".to_string(),
                "retroarch".to_string(),
                PlatformType::RetroArch,
            ),
            // MAME
            ("MAME".to_string(), "mame".to_string(), PlatformType::Mame),
            // Nintendo emulators
            (
                "Dolphin (GameCube/Wii)".to_string(),
                "dolphin-emu".to_string(),
                PlatformType::Emulator,
            ),
            (
                "Cemu (Wii U)".to_string(),
                "cemu".to_string(),
                PlatformType::Emulator,
            ),
            (
                "Yuzu (Switch)".to_string(),
                "yuzu".to_string(),
                PlatformType::Emulator,
            ),
            (
                "Ryujinx (Switch)".to_string(),
                "ryujinx".to_string(),
                PlatformType::Emulator,
            ),
            // Sony emulators
            (
                "PCSX2 (PlayStation 2)".to_string(),
                "pcsx2".to_string(),
                PlatformType::Emulator,
            ),
            (
                "PCSX2-Qt".to_string(),
                "pcsx2-qt".to_string(),
                PlatformType::Emulator,
            ),
            (
                "PPSSPP (PSP)".to_string(),
                "ppsspp".to_string(),
                PlatformType::Emulator,
            ),
            (
                "PPSSPP-Qt".to_string(),
                "PPSSPP".to_string(),
                PlatformType::Emulator,
            ),
            (
                "DuckStation (PlayStation 1)".to_string(),
                "duckstation".to_string(),
                PlatformType::Emulator,
            ),
            (
                "RPCS3 (PlayStation 3)".to_string(),
                "rpcs3".to_string(),
                PlatformType::Emulator,
            ),
            // Other emulators
            (
                "mGBA (Game Boy Advance)".to_string(),
                "mgba".to_string(),
                PlatformType::Emulator,
            ),
            (
                "VisualBoyAdvance".to_string(),
                "vba".to_string(),
                PlatformType::Emulator,
            ),
            (
                "Snes9x".to_string(),
                "snes9x".to_string(),
                PlatformType::Emulator,
            ),
            (
                "ZSNES".to_string(),
                "zsnes".to_string(),
                PlatformType::Emulator,
            ),
            (
                "Project64 (N64)".to_string(),
                "project64".to_string(),
                PlatformType::Emulator,
            ),
            (
                "Mupen64Plus".to_string(),
                "mupen64plus".to_string(),
                PlatformType::Emulator,
            ),
        ]
    }

    /// Detect all installed platforms
    pub fn detect_platforms(&self) -> Vec<DetectedPlatform> {
        let mut detected = Vec::new();
        let known_platforms = Self::get_known_platforms();

        for (name, binary_name, platform_type) in known_platforms {
            let (installed, path) = self.find_binary(&binary_name);

            detected.push(DetectedPlatform {
                name,
                binary_name,
                binary_path: path,
                installed,
                platform_type,
            });
        }

        detected
    }

    /// Find a binary in PATH or common locations
    fn find_binary(&self, binary_name: &str) -> (bool, Option<PathBuf>) {
        // First, try using 'which' to find in PATH
        if let Ok(path) = which::which(binary_name) {
            return (true, Some(path));
        }

        // Search common installation directories
        for base_path in &self.common_paths {
            if !base_path.exists() {
                continue;
            }

            // Direct binary in bin directory
            let bin_path = base_path.join(binary_name);
            if bin_path.exists() && bin_path.is_file() {
                return (true, Some(bin_path));
            }

            // Check for executable without extension (Linux/Mac)
            #[cfg(not(target_os = "windows"))]
            {
                if self.is_executable(&bin_path) {
                    return (true, Some(bin_path));
                }
            }

            // Check with .exe extension (Windows)
            #[cfg(target_os = "windows")]
            {
                let exe_path = base_path.join(format!("{}.exe", binary_name));
                if exe_path.exists() && exe_path.is_file() {
                    return (true, Some(exe_path));
                }
            }

            // Check in subdirectories (for apps like /Applications/Dolphin.app on macOS)
            if let Ok(entries) = std::fs::read_dir(base_path) {
                for entry in entries.flatten() {
                    let path = entry.path();

                    // macOS .app bundles
                    #[cfg(target_os = "macos")]
                    {
                        if path.extension().and_then(|s| s.to_str()) == Some("app") {
                            let app_name = path.file_stem().and_then(|s| s.to_str()).unwrap_or("");
                            if app_name
                                .to_lowercase()
                                .contains(&binary_name.to_lowercase())
                            {
                                let executable = path.join("Contents/MacOS").join(app_name);
                                if executable.exists() {
                                    return (true, Some(executable));
                                }
                            }
                        }
                    }
                }
            }
        }

        (false, None)
    }

    #[cfg(not(target_os = "windows"))]
    fn is_executable(&self, path: &Path) -> bool {
        use std::os::unix::fs::PermissionsExt;
        path.metadata()
            .map(|m| m.permissions().mode() & 0o111 != 0)
            .unwrap_or(false)
    }

    /// Get only installed platforms
    pub fn get_installed_platforms(&self) -> Vec<DetectedPlatform> {
        self.detect_platforms()
            .into_iter()
            .filter(|p| p.installed)
            .collect()
    }

    /// Get platforms grouped by type
    pub fn get_platforms_by_type(&self) -> HashMap<PlatformType, Vec<DetectedPlatform>> {
        let mut grouped = HashMap::new();

        for platform in self.detect_platforms() {
            grouped
                .entry(platform.platform_type.clone())
                .or_insert_with(Vec::new)
                .push(platform);
        }

        grouped
    }
}

impl Default for PlatformDetector {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_detector_creation() {
        let detector = PlatformDetector::new();
        assert!(!detector.common_paths.is_empty());
    }

    #[test]
    fn test_detect_platforms() {
        let detector = PlatformDetector::new();
        let platforms = detector.detect_platforms();
        assert!(!platforms.is_empty());

        // Should have at least Steam, RetroArch, and MAME in the list
        let names: Vec<_> = platforms.iter().map(|p| p.name.as_str()).collect();
        assert!(names.contains(&"Steam"));
        assert!(names.contains(&"RetroArch"));
        assert!(names.contains(&"MAME"));
    }

    #[test]
    fn test_get_installed_platforms() {
        let detector = PlatformDetector::new();
        let installed = detector.get_installed_platforms();

        // Should only return installed platforms
        for platform in installed {
            assert!(platform.installed);
            assert!(platform.binary_path.is_some());
        }
    }
}
