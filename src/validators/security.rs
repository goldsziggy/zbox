use crate::{CartridgeError, Result};
use std::collections::HashSet;
use std::path::{Path, PathBuf};

pub struct SecurityValidator {
    allowed_binaries: HashSet<String>,
    usb_mount_root: PathBuf,
}

impl SecurityValidator {
    pub fn new(usb_mount_root: PathBuf) -> Self {
        let mut allowed_binaries = HashSet::new();

        // Common emulator binaries
        allowed_binaries.insert("retroarch".to_string());
        allowed_binaries.insert("dolphin-emu".to_string());
        allowed_binaries.insert("pcsx2".to_string());
        allowed_binaries.insert("PCSX2".to_string());
        allowed_binaries.insert("ppsspp".to_string());
        allowed_binaries.insert("mame".to_string());
        allowed_binaries.insert("duckstation".to_string());
        allowed_binaries.insert("rpcs3".to_string());
        allowed_binaries.insert("cemu".to_string());
        allowed_binaries.insert("yuzu".to_string());
        allowed_binaries.insert("ryujinx".to_string());
        allowed_binaries.insert("mgba".to_string());
        allowed_binaries.insert("mgba-qt".to_string());
        allowed_binaries.insert("mgba-sdl".to_string());
        allowed_binaries.insert("flatpak".to_string());

        Self {
            allowed_binaries,
            usb_mount_root,
        }
    }

    /// Validate that a path is within the USB mount point
    pub fn validate_path(&self, path: &Path) -> Result<PathBuf> {
        // Convert to absolute path
        let abs_path = if path.is_absolute() {
            path.to_path_buf()
        } else {
            self.usb_mount_root.join(path)
        };

        // Canonicalize to resolve any .. or symlinks
        let canonical = abs_path.canonicalize().map_err(|e| {
            CartridgeError::PathError(format!("Cannot resolve path {}: {}", path.display(), e))
        })?;

        // Ensure the path is within the USB mount
        if !canonical.starts_with(&self.usb_mount_root) {
            return Err(CartridgeError::SecurityViolation(format!(
                "Path {} escapes USB mount point",
                path.display()
            )));
        }

        Ok(canonical)
    }

    /// Validate that a binary is allowed to be executed
    pub fn validate_binary(&self, binary: &str) -> Result<()> {
        // Check if it's a simple binary name (no path)
        if binary.contains('/') || binary.contains('\\') {
            return Err(CartridgeError::SecurityViolation(format!(
                "Binary paths not allowed, use binary name only: {}",
                binary
            )));
        }

        // Check against whitelist
        if !self.allowed_binaries.contains(binary) {
            return Err(CartridgeError::SecurityViolation(format!(
                "Binary '{}' not in allowed list",
                binary
            )));
        }

        Ok(())
    }

    /// Validate command arguments don't contain injection attempts
    pub fn validate_args(&self, args: &[String]) -> Result<()> {
        for arg in args {
            // Block obvious shell injection attempts
            if arg.contains(';') || arg.contains('|') || arg.contains('&') {
                return Err(CartridgeError::SecurityViolation(format!(
                    "Argument contains shell metacharacters: {}",
                    arg
                )));
            }

            // Block command substitution
            if arg.contains("$(") || arg.contains("`") {
                return Err(CartridgeError::SecurityViolation(format!(
                    "Argument contains command substitution: {}",
                    arg
                )));
            }
        }

        Ok(())
    }

    /// Add a custom allowed binary
    pub fn allow_binary(&mut self, binary: String) {
        self.allowed_binaries.insert(binary);
    }

    /// Get the USB mount root
    pub fn mount_root(&self) -> &Path {
        &self.usb_mount_root
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use tempfile::TempDir;

    #[test]
    fn test_validate_binary_allowed() {
        let temp = TempDir::new().unwrap();
        let validator = SecurityValidator::new(temp.path().to_path_buf());

        assert!(validator.validate_binary("retroarch").is_ok());
        assert!(validator.validate_binary("dolphin-emu").is_ok());
    }

    #[test]
    fn test_validate_binary_not_allowed() {
        let temp = TempDir::new().unwrap();
        let validator = SecurityValidator::new(temp.path().to_path_buf());

        assert!(validator.validate_binary("rm").is_err());
        assert!(validator.validate_binary("bash").is_err());
    }

    #[test]
    fn test_validate_binary_with_path() {
        let temp = TempDir::new().unwrap();
        let validator = SecurityValidator::new(temp.path().to_path_buf());

        assert!(validator.validate_binary("/usr/bin/retroarch").is_err());
        assert!(validator.validate_binary("../bin/retroarch").is_err());
    }

    #[test]
    fn test_validate_args_injection() {
        let temp = TempDir::new().unwrap();
        let validator = SecurityValidator::new(temp.path().to_path_buf());

        let bad_args = vec![
            "arg1; rm -rf /".to_string(),
            "arg1 | cat /etc/passwd".to_string(),
            "$(whoami)".to_string(),
            "`ls`".to_string(),
        ];

        assert!(validator.validate_args(&bad_args).is_err());

        let good_args = vec!["-fullscreen".to_string(), "--config=test.cfg".to_string()];

        assert!(validator.validate_args(&good_args).is_ok());
    }

    #[test]
    fn test_validate_path_within_mount() {
        let temp = TempDir::new().unwrap();
        let validator = SecurityValidator::new(temp.path().to_path_buf());

        // Create a test file
        let test_file = temp.path().join("test.txt");
        fs::write(&test_file, "test").unwrap();

        let result = validator.validate_path(Path::new("test.txt"));
        assert!(result.is_ok());
    }
}
