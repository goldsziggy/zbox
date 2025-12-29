# Product Requirements Document: USB Cartridge Gaming System

## Overview

A plug-and-play couch gaming experience for Bazzite OS that enables users to launch games by simply inserting USB drives containing cartridge configuration files. The system bridges the gap between physical game cartridges and modern gaming platforms (Steam, emulators, MAME).

## Vision

Transform USB drives into physical game cartridges, providing a tactile, console-like gaming experience on Bazzite OS. Users can collect, share, and swap "cartridges" with friends, bringing back the simplicity of retro gaming to modern platforms.

## Goals

1. **Zero-friction gaming**: Insert USB, game launches automatically
2. **Multi-platform support**: Work with Steam, emulators (RetroArch, Dolphin, etc.), and MAME
3. **Simple configuration**: Single YAML file defines everything needed to launch a game
4. **Couch-friendly**: No keyboard/mouse required after initial setup
5. **Reliable detection**: Fast, accurate USB detection and mounting

## User Stories

### Primary User Stories

**US-1**: As a gamer, I want to insert a USB drive and have my game launch automatically, so I don't need to navigate menus.

**US-2**: As a retro gaming enthusiast, I want to organize my ROM collection across multiple USB drives, so I can easily swap between games.

**US-3**: As a Steam user, I want to launch specific Steam games from USB drives, so I can share game shortcuts with friends.

**US-4**: As a collector, I want to label my USB drives like game cartridges, so I can build a physical game library.

### Secondary User Stories

**US-5**: As a user, I want the system to handle errors gracefully, so I understand what went wrong if a cartridge fails to load.

**US-6**: As a power user, I want to customize launch parameters, so I can optimize each game's settings.

**US-7**: As a parent, I want to create USB cartridges for my kids, so they can play games without accessing the full system.

## Technical Requirements

### Functional Requirements

#### FR-1: USB Detection
- Monitor USB device insertion events using udev rules
- Trigger cartridge scan within 2 seconds of USB insertion
- Support multiple USB drives connected simultaneously
- Handle hot-plug and hot-unplug scenarios

#### FR-2: Cartridge Discovery
- Scan mounted USB drive for `cartridge.yaml` file in root directory
- Validate YAML syntax and required fields
- Log discovery events for debugging
- Support fallback locations (e.g., `/cartridge/cartridge.yaml`)

#### FR-3: Game Launch
- Parse cartridge.yaml configuration
- Validate game platform availability (Steam client, emulator binaries, MAME)
- Execute appropriate launcher with specified parameters
- Handle pre-launch setup (controller configuration, display settings)
- Support post-launch cleanup

#### FR-4: Platform Support

**Steam Games**:
- Launch via `steam://rungameid/<appid>`
- Support launch options and compatibility tools (Proton)
- Validate game installation before launch

**Emulator Games**:
- Support RetroArch cores
- Support standalone emulators (Dolphin, PCSX2, PPSSPP, etc.)
- Pass ROM path and emulator-specific arguments
- Support BIOS file validation

**MAME Games**:
- Launch MAME with ROM name
- Support MAME configuration files
- Handle CHD files and dependencies

#### FR-5: Error Handling
- Display user-friendly error messages on TV/monitor
- Handle missing dependencies gracefully
- Provide troubleshooting guidance
- Log errors for debugging

### Non-Functional Requirements

#### NFR-1: Performance
- USB detection to game launch: < 5 seconds
- Minimal resource usage when idle
- No interference with gaming performance

#### NFR-2: Reliability
- 99% successful launch rate for valid cartridges
- Graceful degradation if platform unavailable
- No system crashes from malformed YAML

#### NFR-3: Usability
- Zero configuration for basic use cases
- Clear visual feedback during launch process
- Recovery from ejected USB during gameplay

#### NFR-4: Security
- Validate YAML to prevent code injection
- Sandboxed execution where possible
- No automatic execution of arbitrary scripts
- User confirmation for unknown cartridges (optional setting)

## cartridge.yaml Specification

### Schema v1.0

```yaml
# Required fields
version: "1.0"
name: "Super Mario Galaxy 2"
platform: "dolphin"  # Options: steam, retroarch, mame, dolphin, pcsx2, ppsspp, etc.

# Platform-specific configurations

# For Steam games
steam:
  appid: 570  # Steam App ID
  launch_options: "-fullscreen -vulkan"  # Optional

# For emulator games (RetroArch)
retroarch:
  core: "mgba_libretro"  # Core name
  rom: "roms/pokemon_emerald.gba"  # Relative path from USB root
  config: "configs/mgba.cfg"  # Optional: custom RetroArch config

# For standalone emulators
emulator:
  binary: "dolphin-emu"  # Executable name or full path
  rom: "roms/super_mario_galaxy_2.iso"  # Relative path from USB root
  args: ["-b", "-e", "${ROM}"]  # Launch arguments, ${ROM} replaced with full path
  working_dir: "${USB_ROOT}"  # Optional: working directory

# For MAME
mame:
  rom: "pacman"  # ROM name (without .zip)
  bios: "neogeo"  # Optional: BIOS requirement
  args: ["-skip_gameinfo"]  # Optional: additional MAME args

# Optional metadata
metadata:
  description: "Wii platformer adventure"
  publisher: "Nintendo"
  year: 2010
  artwork: "cover.jpg"  # Relative path for future UI

# Optional pre-launch commands (advanced)
pre_launch:
  - "xrandr --output HDMI-1 --mode 1920x1080"  # Example: set display mode

# Optional post-exit commands (advanced)
post_exit:
  - "xrandr --auto"  # Example: restore display
```

### Validation Rules

1. `version`, `name`, and `platform` are required
2. Platform-specific section must match `platform` value
3. ROM paths must be relative to USB root
4. No absolute paths allowed (security)
5. Binary names validated against whitelist

## System Architecture

### Components

#### 1. USB Monitor Service (udev-triggered)
- **Technology**: systemd service + udev rules
- **Responsibility**: Detect USB insertion, trigger cartridge scanner
- **Files**: `/etc/udev/rules.d/99-cartridge-detector.rules`

#### 2. Cartridge Scanner
- **Technology**: Python/Bash script
- **Responsibility**: Find and validate cartridge.yaml
- **Location**: `/usr/local/bin/cartridge-scanner`

#### 3. Cartridge Launcher
- **Technology**: Python with YAML parsing
- **Responsibility**: Parse YAML, execute game launcher
- **Location**: `/usr/local/bin/cartridge-launcher`

#### 4. Platform Adapters
- **Technology**: Pluggable launcher modules
- **Responsibility**: Handle platform-specific launch logic
- **Location**: `/usr/local/lib/cartridge-launcher/platforms/`

#### 5. UI Notifications (optional)
- **Technology**: notify-send or custom overlay
- **Responsibility**: Show loading progress, errors
- **Location**: `/usr/local/bin/cartridge-notify`

### Data Flow

```
USB Inserted → udev rule triggers → cartridge-scanner
                                           ↓
                                    Finds cartridge.yaml
                                           ↓
                                    Validates YAML
                                           ↓
                                    cartridge-launcher
                                           ↓
                                    Selects platform adapter
                                           ↓
                                    Launches game
```

### File System Structure

```
/etc/udev/rules.d/
  └── 99-cartridge-detector.rules

/usr/local/bin/
  ├── cartridge-scanner
  ├── cartridge-launcher
  └── cartridge-notify

/usr/local/lib/cartridge-launcher/
  ├── platforms/
  │   ├── steam.py
  │   ├── retroarch.py
  │   ├── dolphin.py
  │   ├── mame.py
  │   └── generic.py
  └── validators/
      └── yaml_validator.py

/var/log/cartridge-launcher/
  └── cartridge.log

/etc/cartridge-launcher/
  └── config.yaml  # System-wide configuration
```

## Security Considerations

1. **YAML Injection**: Use safe YAML parser, validate all fields
2. **Path Traversal**: Restrict all paths to USB mount point
3. **Command Injection**: Whitelist allowed binaries and arguments
4. **Privilege Escalation**: Run launcher as user, not root
5. **Malicious USBs**: Optional confirmation dialog for unknown cartridges

## Success Metrics

1. **Launch success rate**: >99% for valid cartridges
2. **Detection speed**: <2 seconds from USB insert to detection
3. **Launch speed**: <5 seconds from detection to game start
4. **User satisfaction**: Positive feedback from 90% of testers
5. **Error clarity**: Users can resolve 80% of errors without documentation

## Out of Scope (v1.0)

- Graphical cartridge library/browser UI
- Automatic game installation from cartridge
- Multi-game menus on single cartridge
- Wireless/network-based cartridges
- Cartridge encryption/DRM
- Save game synchronization to cartridge

## Future Enhancements (v2.0+)

1. **Cartridge Creator GUI**: Tool to generate cartridge.yaml files
2. **Library Mode**: Browse all connected cartridges before launching
3. **Save State Management**: Optionally save game progress to USB
4. **Artwork Display**: Show game artwork during launch
5. **Multi-game Support**: Launch menu if multiple games on one cartridge
6. **Auto-update**: Check for ROM/game updates on cartridge
7. **Cloud Integration**: Sync cartridge configs from cloud storage

## Dependencies

- Bazzite OS (Fedora-based gaming Linux distro)
- systemd and udev
- Python 3.11+
- PyYAML library
- Steam client (for Steam games)
- RetroArch (for RetroArch cores)
- Various emulator packages (Dolphin, PCSX2, etc.)
- MAME

## Risks and Mitigations

| Risk | Impact | Probability | Mitigation |
|------|--------|-------------|------------|
| USB not auto-mounting | High | Medium | Implement custom mount logic in scanner |
| Game files too large for USB | Medium | High | Document recommended USB sizes, support external HDD |
| Steam offline mode issues | Medium | Medium | Document Steam offline setup, validate before launch |
| Emulator version incompatibility | Medium | Low | Whitelist emulator versions, provide compatibility docs |
| USB wear from frequent plugging | Low | High | Encourage users to use quality USB drives |

## References

- Bazzite OS Documentation: https://bazzite.gg/
- Steam URL Protocol: https://developer.valvesoftware.com/wiki/Steam_browser_protocol
- RetroArch Documentation: https://docs.libretro.com/
- MAME Documentation: https://docs.mamedev.org/
- udev Rules Guide: https://wiki.archlinux.org/title/Udev
