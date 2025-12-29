# Platform Detection System

The Cartridge Creator GUI features intelligent platform detection that automatically finds installed emulators and gaming platforms on your system.

## Overview

The platform detection system scans common installation directories and system paths to identify installed gaming platforms and emulators. This makes creating cartridges easier by eliminating manual path entry for supported platforms.

## How It Works

### Detection Process

1. **Startup Scan**: When the GUI launches, it scans for installed platforms
2. **Path Search**: Checks common installation directories based on your OS
3. **Binary Verification**: Confirms binaries exist and are executable
4. **Status Display**: Shows detection results in the GUI

### Supported Platforms

The detector searches for these platforms:

**Game Launchers:**
- Steam
- RetroArch (multi-emulator frontend)

**Nintendo Emulators:**
- Dolphin (GameCube/Wii)
- Cemu (Wii U)
- Yuzu (Switch)
- Ryujinx (Switch)

**Sony Emulators:**
- PCSX2 / PCSX2-Qt (PlayStation 2)
- PPSSPP (PSP)
- DuckStation (PlayStation 1)
- RPCS3 (PlayStation 3)

**Other Emulators:**
- MAME (Arcade)
- mGBA (Game Boy Advance)
- Snes9x (Super Nintendo)
- Mupen64Plus (Nintendo 64)

## Search Locations

The detector checks platform-specific directories:

### Linux
- `/usr/bin`
- `/usr/local/bin`
- `/usr/games`
- `/opt`
- `~/.local/bin`
- `/var/lib/flatpak/exports/bin`
- `~/.local/share/flatpak/exports/bin`

### macOS
- `/Applications`
- `~/Applications`
- `/usr/bin`
- `/usr/local/bin`
- `/opt/homebrew/bin`
- `/usr/local/Cellar`

### Windows
- `C:\Program Files`
- `C:\Program Files (x86)`
- `%LOCALAPPDATA%`

## Using the Settings Panel

Access the settings panel by clicking the **⚙ Settings** button in the top right.

### Platform Status

View which platforms are detected:

- **✓ Green**: Platform found and ready to use
- **✗ Gray**: Platform not installed

### Filter Options

- **Show only installed platforms**: Hide platforms that aren't detected (recommended)
- **Show all platforms**: Display all known platforms regardless of install status

### Platform Information

Each detected platform shows:
- Platform name
- Installation status (✓ or ✗)
- Binary path (if found)

Example:
```
✓ Dolphin (GameCube/Wii) (/usr/bin/dolphin-emu)
✗ Cemu (Wii U) (not found)
```

## Custom Platforms

Add emulators not automatically detected:

### Adding a Custom Platform

1. Open Settings (⚙ button)
2. Scroll to "Custom Platforms" section
3. Click "Add New Custom Platform"
4. Fill in the details:
   - **Name**: Display name (e.g., "My Custom Emulator")
   - **Binary**: Executable name (e.g., "my-emu")
   - **Path**: Full path to binary (use 📁 button to browse)
5. Click "➕ Add Platform"
6. Click "💾 Save Settings"

### Example: Adding a Custom Emulator

```
Name: Xemu (Original Xbox)
Binary: xemu
Path: /home/user/emulators/xemu/xemu
```

### Managing Custom Platforms

- **Remove**: Click the 🗑 button next to a custom platform
- **Edit**: Remove and re-add with new details

## Using Detected Platforms

When creating cartridges, the GUI will:

### Emulator Dropdown

For emulator-based platforms (Dolphin, PCSX2, etc.), you'll see:

1. **Dropdown menu** with detected emulators marked with ✓
2. **Manual entry field** for typing binary names
3. **Warning message** if no emulators detected

Example workflow:
```
[Emulator Binary: ✓ Dolphin (GameCube/Wii) ▼] or [dolphin-emu]
```

Select from the dropdown, or type manually if your emulator isn't detected.

### Auto-Fill Binary Path

When you select an emulator from the dropdown:
- Binary name is automatically filled
- Path validation happens automatically
- You can proceed directly to ROM selection

## Configuration Persistence

Settings are saved to:
- **Linux**: `~/.config/cartridge-launcher/config.yaml`
- **macOS**: `~/Library/Application Support/cartridge-launcher/config.yaml`
- **Windows**: `%APPDATA%\cartridge-launcher\config.yaml`

### Configuration File Format

```yaml
custom_platforms:
  - name: "Xemu (Original Xbox)"
    binary_name: "xemu"
    binary_path: "/home/user/emulators/xemu/xemu"
    default_args: []
    supports_rom_variable: true

platform_overrides:
  dolphin-emu: "/opt/custom/dolphin"

show_only_installed: true
last_output_directory: "/media/usb"
```

## Troubleshooting

### Platform Not Detected

**Problem**: Installed emulator not showing as detected

**Solutions**:
1. Ensure the emulator is in your system PATH
2. Check if it's in a non-standard location
3. Add it as a custom platform
4. Verify the binary name matches expected names

### Wrong Binary Path

**Problem**: Detector finds the wrong version/installation

**Solutions**:
1. Use custom platforms to specify exact path
2. Adjust system PATH order
3. Use platform overrides in settings

### Flatpak/Snap Applications

**Problem**: Flatpak/Snap apps not detected

**Solutions**:
- The detector checks common Flatpak directories
- Add custom platform with full flatpak/snap path
- Use the wrapper command (e.g., `flatpak run org.DolphinEmu.dolphin-emu`)

### macOS .app Bundles

**Problem**: macOS applications in .app bundles

**Solutions**:
- Detector automatically checks .app bundles
- For missing apps, add custom platform pointing to:
  `/Applications/AppName.app/Contents/MacOS/executable`

## Performance

- **Startup Impact**: ~100-300ms for full platform scan
- **Memory**: Minimal (<1MB for detection data)
- **Caching**: Results cached until app restart
- **Manual Refresh**: Close and reopen app to re-scan

## Future Enhancements

Planned improvements:
- [ ] Refresh button to re-scan without restarting
- [ ] Platform verification (check if binary actually works)
- [ ] Version detection for installed platforms
- [ ] Recommended settings per platform
- [ ] Community platform database
- [ ] Cloud sync for custom platforms
- [ ] Auto-update notifications for emulators

## API Usage (for Developers)

The platform detection system can be used programmatically:

```rust
use cartridge_launcher::utils::PlatformDetector;

// Create detector
let detector = PlatformDetector::new();

// Detect all platforms
let all_platforms = detector.detect_platforms();

// Get only installed platforms
let installed = detector.get_installed_platforms();

// Group by type
let by_type = detector.get_platforms_by_type();

// Check specific platform
for platform in all_platforms {
    if platform.installed {
        println!("{}: {}", platform.name,
                 platform.binary_path.unwrap().display());
    }
}
```

See `src/utils/platform_detector.rs` for full API documentation.
