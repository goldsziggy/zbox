use std::path::{Path, PathBuf};

pub struct PathResolver {
    usb_root: PathBuf,
}

impl PathResolver {
    pub fn new(usb_root: PathBuf) -> Self {
        Self { usb_root }
    }

    /// Resolve a relative path to an absolute path within the USB root
    pub fn resolve(&self, path: &Path) -> PathBuf {
        if path.is_absolute() {
            path.to_path_buf()
        } else {
            self.usb_root.join(path)
        }
    }

    /// Substitute variables in a string (e.g., ${ROM}, ${USB_ROOT}, ${CART})
    pub fn substitute_vars(&self, input: &str, rom_path: Option<&Path>) -> String {
        let mut result = input.to_string();

        // Replace ${USB_ROOT} / ${CART}
        result = result.replace("${USB_ROOT}", self.usb_root.to_str().unwrap_or(""));
        result = result.replace("${CART}", self.usb_root.to_str().unwrap_or(""));

        // Replace ${ROM} if provided
        if let Some(rom) = rom_path {
            result = result.replace("${ROM}", rom.to_str().unwrap_or(""));
        }

        result
    }

    pub fn usb_root(&self) -> &Path {
        &self.usb_root
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_resolve_relative_path() {
        let resolver = PathResolver::new(PathBuf::from("/mnt/usb"));
        let resolved = resolver.resolve(Path::new("roms/game.rom"));
        assert_eq!(resolved, PathBuf::from("/mnt/usb/roms/game.rom"));
    }

    #[test]
    fn test_substitute_vars() {
        let resolver = PathResolver::new(PathBuf::from("/mnt/usb"));
        let rom = PathBuf::from("/mnt/usb/roms/game.rom");

        let result = resolver.substitute_vars("${USB_ROOT}/saves", None);
        assert_eq!(result, "/mnt/usb/saves");

        let result = resolver.substitute_vars("load ${ROM}", Some(&rom));
        assert_eq!(result, "load /mnt/usb/roms/game.rom");
    }
}
