use cartridge_launcher::utils::paths::PathResolver;
use std::path::PathBuf;

#[test]
fn substitutes_usb_root_aliases() {
    let resolver = PathResolver::new(PathBuf::from("/mnt/usb"));
    let rom = PathBuf::from("/mnt/usb/roms/game.iso");

    let s = resolver.substitute_vars("root ${USB_ROOT} alias ${CART} rom ${ROM}", Some(&rom));
    assert_eq!(s, "root /mnt/usb alias /mnt/usb rom /mnt/usb/roms/game.iso");
}

#[test]
fn resolves_relative_paths_under_root() {
    let resolver = PathResolver::new(PathBuf::from("/mnt/usb"));
    assert_eq!(
        resolver.resolve(&PathBuf::from("roms/game.iso")),
        PathBuf::from("/mnt/usb/roms/game.iso")
    );
}
