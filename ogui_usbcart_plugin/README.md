# USB Cartridge Support Plugin for OpenGamepadUI

Adds support for USB game cartridges with automatic detection and launching via DBus.

## Features

- Automatic USB cartridge detection via DBus
- Controller-friendly overlay interface
- Support for multiple platforms (Steam, RetroArch, Dolphin, PCSX2, RPCS3, etc.)
- Configurable auto-launch behavior
- Platform-specific icons

## Installation

### From Plugin Store (Coming Soon)
Install directly from the OpenGamepadUI plugin store.

### Manual Installation
```bash
# Build the plugin
./build.sh

# Copy to OpenGamepadUI plugins directory
cp org.opengamepadui.usbcart.zip ~/.local/share/OpenGamepadUI/plugins/

# Restart OpenGamepadUI
```

### Via system installer (optional)
From repo root:
```bash
sudo ./scripts/install.sh --install-plugin
# Override plugin target:
# sudo ./scripts/install.sh --install-plugin --plugin-dir=/usr/local/share/OpenGamepadUI/plugins
```

## Requirements

- OpenGamepadUI (API version 0.0.0+)
- cartridge-scanner with DBus support
- gdbus (part of GLib, standard on Linux)

## Development Status

- [x] Phase 1: DBus Service Integration
- [x] Phase 2: Plugin Scaffold
- [x] Phase 3: DBus Client (GDScript)
- [x] Phase 4: Cartridge Manager
- [x] Phase 5: UI Components
- [x] Phase 6: Settings Menu
- [ ] Phase 7: Testing
- [ ] Phase 8: Build & Package

## Testing (Plugin Side)

- Quick signal emit: `./test/emit_signals.sh /tmp/test-cart/cartridge.yaml /tmp/test-cart` to exercise insert/remove handlers.
- Mock DBus service: `python3 test/mock_dbus_service.py` to simulate insert at 1s and remove at 5s (requires `python-dbus` and `gi`).

## Project Structure

```
ogui_usbcart_plugin/
├── plugin.json              # Plugin metadata
├── plugin.gd                # Main entry point
├── autoload/                # Global singletons
│   ├── cartridge_manager.gd
│   └── dbus_monitor.gd
├── ui/                      # User interface
│   ├── cartridge_overlay.tscn
│   ├── cartridge_overlay.gd
│   ├── cartridge_card.tscn
│   ├── cartridge_card.gd
│   └── settings_panel.tscn/.gd
├── scripts/                 # Data classes & utilities
│   ├── cartridge.gd
│   └── dbus_client.gd
├── test/                    # Plugin-side test helpers
│   ├── mock_dbus_service.py
│   └── emit_signals.sh
└── assets/                  # Icons and resources
    └── icons/
        ├── steam.svg
        ├── retroarch.svg
        └── ...
```

## License

MIT License - See LICENSE file for details

## Credits

Built for the OpenGamepadUI community
