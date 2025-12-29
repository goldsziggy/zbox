# USB Cartridge Gaming System

Transform USB drives into physical game cartridges for Bazzite OS.

## Overview

The USB Cartridge Gaming System enables plug-and-play couch gaming on Bazzite OS. Simply insert a USB drive containing a `cartridge.yaml` file, and your game launches automatically - no keyboard or mouse required.

## Features

- **Automatic USB Detection**: Detects USB insertion and scans for game cartridges
- **Multi-Platform Support**:
  - Steam games
  - RetroArch (emulated games)
  - Standalone emulators (Dolphin, PCSX2, PPSSPP)
  - MAME arcade games
- **Simple Configuration**: Single YAML file per cartridge
- **Couch-Friendly**: Zero configuration required after setup
- **Secure**: Validates all inputs to prevent malicious execution

## Quick Start

### Installation

```bash
# Clone the repository
git clone <repository-url>
cd zbox

# Build release binaries (requires Rust/Cargo)
cargo build --release

# Binaries will be in target/release/
# - cartridge-scanner
# - cartridge-launcher
# - cartridge-creator

# Optional: Install system-wide (Linux only)
sudo cp target/release/cartridge-* /usr/local/bin/
```

### Install the OpenGamepadUI Plugin

Manual (per-user):
```bash
cd ogui_usbcart_plugin
./build.sh
mkdir -p ~/.local/share/OpenGamepadUI/plugins
cp org.opengamepadui.usbcart.zip ~/.local/share/OpenGamepadUI/plugins/
```

Installer (system-wide plugin dir):
```bash
sudo ./scripts/install.sh --install-plugin
# optionally override plugin dir:
# sudo ./scripts/install.sh --install-plugin --plugin-dir=/usr/local/share/OpenGamepadUI/plugins
```

### Requirements

- Rust 1.70+ and Cargo (for building)
- Bazzite OS or compatible Linux distribution
- systemd and udev (for USB detection)
- Platform-specific requirements:
  - Steam client (for Steam games)
  - RetroArch (for emulated games)
  - Emulator binaries (Dolphin, PCSX2, MAME, etc.)
```

### Creating Your First Cartridge

1. Format a USB drive (FAT32 or exFAT recommended)
2. Create a `cartridge.yaml` file in the root:

```yaml
version: "1.0"
name: "Portal 2"
platform: "steam"

steam:
  appid: 620
```

3. Insert the USB drive
4. The game launches automatically!

## Example Cartridges

### Steam Game

```yaml
version: "1.0"
name: "Team Fortress 2"
platform: "steam"

steam:
  appid: 440
  launch_options: "-fullscreen"
```

### RetroArch Game

```yaml
version: "1.0"
name: "Pokemon Emerald"
platform: "retroarch"

retroarch:
  core: "mgba_libretro"
  rom: "roms/pokemon_emerald.gba"
```

### Dolphin Emulator

```yaml
version: "1.0"
name: "Super Mario Galaxy 2"
platform: "dolphin"

emulator:
  binary: "dolphin-emu"
  rom: "roms/super_mario_galaxy_2.iso"
  args: ["-b", "-e", "${ROM}"]
```

### MAME Arcade

```yaml
version: "1.0"
name: "Pac-Man"
platform: "mame"

mame:
  rom: "pacman"
```

## Project Structure

```
zbox/
├── src/
│   ├── lib.rs            # Core types and models
│   ├── scanner/          # USB detection binary
│   │   └── main.rs
│   ├── launcher/         # Game launcher binary
│   │   └── main.rs
│   ├── creator/          # Interactive creator binary
│   │   └── main.rs
│   ├── platforms/        # Platform-specific adapters (trait-based)
│   │   ├── steam.rs
│   │   ├── retroarch.rs
│   │   ├── mame.rs
│   │   └── generic.rs
│   ├── validators/       # YAML validation and security
│   │   ├── yaml.rs
│   │   └── security.rs
│   └── utils/           # Shared utilities
│       ├── logger.rs
│       ├── notify.rs
│       └── paths.rs
├── docs/
│   ├── PRD.md           # Product Requirements Document
│   ├── TASK_LIST.md     # Implementation task list
│   └── examples/        # Example cartridge files
├── configs/             # systemd/udev configuration files
└── Cargo.toml          # Rust dependencies
```

## Development Status

**Current Version**: 0.1.0-alpha

**Iteration**: 0 - Project Setup ✓

See [docs/TASK_LIST.md](docs/TASK_LIST.md) for detailed implementation plan.

## Why Rust?

This project is built in Rust for several key advantages:

- **Fast startup**: Binaries launch in <50ms vs >500ms for Python
- **Low memory**: Scanner uses ~3-5MB RAM vs ~30-50MB for Python
- **Single binary**: No interpreter or runtime dependencies
- **Memory safety**: No segfaults or buffer overflows
- **Native performance**: Critical for real-time USB detection
- **Static linking**: All dependencies compiled into the binary
- **Cross-compilation**: Easy to build for different architectures

## Requirements

- Bazzite OS (Fedora-based gaming Linux distribution)
- Python 3.11+
- systemd and udev
- Platform-specific requirements:
  - Steam client (for Steam games)
  - RetroArch (for emulated games)
  - Emulator binaries (Dolphin, PCSX2, etc.)
  - MAME

## Documentation

- [Product Requirements Document](docs/PRD.md)
- [Task List](docs/TASK_LIST.md)
- [Cartridge Schema Documentation](docs/CARTRIDGE_SCHEMA.md) (coming soon)
- [Platform Guide](docs/PLATFORMS.md) (coming soon)

## Contributing

This project is in early development. Contributions welcome!

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests
5. Submit a pull request

## Testing

```bash
# Run all tests
cargo test

# Run with output
cargo test -- --nocapture

# Run specific test
cargo test test_validate_binary

# Build and test in one command
cargo build && cargo test
```

## Creating Cartridges

### GUI Creator (Recommended)

The easiest way to create cartridges:

```bash
# Run the GUI creator
./target/release/cartridge-creator-gui
```

**Features:**
- **Smart Platform Detection**: Automatically finds installed emulators
- Visual form-based interface
- Dropdown selection of detected emulators
- File picker buttons for easy ROM selection
- Live YAML preview and validation
- Platform-specific fields that adapt as you select
- Custom platform support for any emulator
- Settings panel with configuration persistence
- Native performance (~3.9MB binary)

See [docs/GUI_CREATOR.md](docs/GUI_CREATOR.md) and [docs/PLATFORM_DETECTION.md](docs/PLATFORM_DETECTION.md) for detailed guides.

### CLI Creator

For terminal users and scripting:

```bash
# Run the interactive CLI creator
./target/release/cartridge-creator

# Or specify output path
./target/release/cartridge-creator -o /mnt/usb/cartridge.yaml
```

### Manual Creation

See `docs/examples/` for example cartridge files for each platform.

## Multiple Cartridges on One USB

- You can include multiple `cartridge.yaml` files on a single USB (root or a subdirectory within depth 2).
- Mark one cartridge as default with `default: true` to auto-launch it when multiple are present.
- Selection behavior is controlled by `SELECTION_MODE` in `/etc/cartridge-launcher/env`:
  - `auto` (default): use `default: true` if present; otherwise prompt when interactive, else pick the first.
  - `prompt`: always prompt when interactive.
  - `first`: pick the first valid cartridge deterministically.

## License

MIT License - See LICENSE file for details

## Roadmap

- [x] Iteration 0: Project setup
- [ ] Iteration 1: USB detection and scanning
- [ ] Iteration 2: Steam game support
- [ ] Iteration 3: RetroArch support
- [ ] Iteration 4: Standalone emulator support
- [ ] Iteration 5: MAME support
- [ ] Iteration 6: Advanced features
- [ ] Iteration 7: Testing & QA
- [ ] Iteration 8: Documentation & distribution

## Support

For issues and feature requests, please open an issue on GitHub.

## Acknowledgments

Built for the Bazzite OS community to bring back the joy of physical game cartridges to modern gaming.
