# Cartridge Creator GUI

A lightweight, user-friendly graphical interface for creating cartridge YAML files.

## Overview

The Cartridge Creator GUI is a native application built with egui that provides an intuitive way to create cartridge configuration files without manually writing YAML.

## Features

- **Platform Selection**: Dropdown to choose from Steam, RetroArch, MAME, Dolphin, PCSX2, and PPSSPP
- **Dynamic Forms**: Context-aware form fields that change based on selected platform
- **File Pickers**: Native file dialogs for selecting ROMs and configuration files
- **Live Preview**: Real-time YAML preview as you type
- **Validation**: Instant feedback on configuration errors
- **Native Performance**: Fast, lightweight, <4MB binary

## Usage

### Running the GUI

```bash
# From build directory
./target/release/cartridge-creator-gui

# Or if installed system-wide
cartridge-creator-gui
```

### Creating a Cartridge

1. **Enter Game Name**
   - Type the name of your game in the "Game Name" field

2. **Select Platform**
   - Choose the appropriate platform from the dropdown
   - Steam
   - RetroArch (for emulated games)
   - MAME (for arcade games)
   - Dolphin (GameCube/Wii)
   - PCSX2 (PlayStation 2)
   - PPSSPP (PSP)

3. **Fill Platform-Specific Fields**

   **For Steam:**
   - Steam App ID (find on SteamDB.info)
   - Launch Options (optional)

   **For RetroArch:**
   - Core name (e.g., `mgba_libretro`)
   - ROM path (use 📁 button to browse)
   - Config path (optional)

   **For MAME:**
   - ROM name (without .zip extension)
   - BIOS (optional, for Neo Geo games)
   - Arguments (optional)

   **For Emulators (Dolphin, PCSX2, PPSSPP):**
   - Emulator binary name
   - ROM/ISO path (use 📁 button to browse)
   - Launch arguments (optional, use `${ROM}` as placeholder)

4. **Add Metadata (Optional)**
   - Description
   - Publisher
   - Year

5. **Review Preview**
   - Check the YAML preview on the right side
   - Validation status shows ✓ or ✗

6. **Save Cartridge**
   - Click "💾 Save Cartridge" button
   - Choose save location
   - File is saved as `cartridge.yaml`

## Interface Layout

```
┌─────────────────────────────────────────────────────────┐
│ 🎮 Cartridge Creator                                    │
├──────────────────────────────┬──────────────────────────┤
│ Basic Information            │ YAML Preview             │
│ ┌─────────────────────────┐  │ ┌──────────────────────┐ │
│ │ Game Name:              │  │ │ ✓ Valid              │ │
│ │ [________________]      │  │ │                      │ │
│ │                         │  │ │ version: "1.0"       │ │
│ │ Platform:               │  │ │ name: "Portal 2"     │ │
│ │ [Steam        ▼]        │  │ │ platform: "steam"    │ │
│ └─────────────────────────┘  │ │ ...                  │ │
│                              │ │                      │ │
│ Steam Configuration          │ │                      │ │
│ ┌─────────────────────────┐  │ │                      │ │
│ │ Steam App ID:           │  │ │                      │ │
│ │ [620___________]        │  │ │                      │ │
│ │                         │  │ └──────────────────────┘ │
│ │ Launch Options:         │  │                          │
│ │ [-fullscreen___]        │  │ ┌──────────────────────┐ │
│ └─────────────────────────┘  │ │ 💾 Save Cartridge    │ │
│                              │ └──────────────────────┘ │
│ Metadata (Optional)          │                          │
│ ┌─────────────────────────┐  │                          │
│ │ Description:            │  │                          │
│ │ [________________]      │  │                          │
│ └─────────────────────────┘  │                          │
└──────────────────────────────┴──────────────────────────┘
```

## Platform-Specific Examples

### Steam Game

1. Name: "Portal 2"
2. Platform: Steam
3. Steam App ID: 620
4. Launch Options: -fullscreen (optional)

### RetroArch Game

1. Name: "Pokemon Emerald"
2. Platform: RetroArch
3. Core: mgba_libretro
4. ROM Path: roms/pokemon_emerald.gba (use file picker)

### MAME Game

1. Name: "Pac-Man"
2. Platform: MAME
3. ROM Name: pacman

### Dolphin Game

1. Name: "Super Mario Galaxy 2"
2. Platform: Dolphin
3. Emulator Binary: dolphin-emu
4. ROM Path: roms/mario_galaxy_2.iso (use file picker)
5. Launch Arguments: -b -e ${ROM}

## Tips

- **Use File Pickers**: Click the 📁 button next to path fields to browse for files
- **Relative Paths**: Use relative paths (e.g., `roms/game.rom`) for portability
- **Variable Substitution**: Use `${ROM}` in arguments to reference the ROM path
- **Live Validation**: Watch the preview panel for instant feedback
- **App IDs**: Find Steam App IDs at https://steamdb.info/

## Keyboard Shortcuts

- **Tab**: Navigate between fields
- **Enter**: (in text fields) Move to next field
- **Ctrl/Cmd + S**: Save (when validation passes)
- **Ctrl/Cmd + Q**: Quit

## Technical Details

- **Framework**: egui (immediate mode GUI)
- **File Dialogs**: rfd (native file dialogs)
- **Binary Size**: ~3.7MB (release build)
- **Startup Time**: <100ms
- **Memory Usage**: ~15-20MB

## Troubleshooting

### File Picker Not Working

- On Linux, ensure you have a file manager installed (Nautilus, Dolphin, etc.)
- The app uses native system file dialogs

### Validation Errors

- Check that all required fields are filled
- Verify App IDs are numbers
- Ensure ROM paths are valid
- Year must be a 4-digit number

### Save Button Disabled

- Fix all validation errors first
- Ensure game name is not empty
- Check platform-specific required fields

## Building from Source

```bash
# Build debug version
cargo build --bin cartridge-creator-gui

# Build release version (optimized, smaller)
cargo build --release --bin cartridge-creator-gui

# Run directly
cargo run --bin cartridge-creator-gui
```

## Comparison: CLI vs GUI

| Feature | CLI Creator | GUI Creator |
|---------|-------------|-------------|
| Interface | Text prompts | Visual forms |
| File Selection | Manual typing | File picker buttons |
| Validation | After completion | Live, as you type |
| Preview | None | Real-time YAML preview |
| Binary Size | 620KB | 3.7MB |
| Best For | Scripting, SSH | Desktop use, beginners |

## Future Enhancements

- [ ] Drag-and-drop ROM files
- [ ] Template system for common configurations
- [ ] Artwork preview and selection
- [ ] Pre/post launch command editor
- [ ] Batch cartridge creation
- [ ] Cloud templates library
- [ ] Dark mode toggle
- [ ] Import existing YAML for editing
- [ ] Export to USB directly
