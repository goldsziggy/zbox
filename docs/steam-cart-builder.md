# Steam Cartridge Generator - Implementation Plan

## Overview
Build a tool to scan the local Steam library and automatically generate cartridge files (both `cartridge.yaml` and `chimera-remote.url`) for all installed games, organized ready for USB drives.

## Architecture Decision
**Create new standalone binary: `steam-cartridge-generator`**

Rationale:
- Separate concern from interactive `cartridge-creator`
- Batch-oriented vs interactive workflow
- Follows existing pattern (project has 4 binaries already)
- Can leverage existing `CartridgeConfig` from lib.rs

## Implementation Steps

### 1. Add New Binary to Project

**File: `Cargo.toml`**
```toml
[[bin]]
name = "steam-cartridge-generator"
path = "src/steam_generator/main.rs"

[dependencies]
keyvalues-parser = "0.2"  # For VDF parsing
```

### 2. Create Steam Generator Module

**New directory structure:**
```
src/steam_generator/
├── main.rs              # CLI entry point with clap Args
├── steam_library.rs     # Steam installation discovery
├── manifest_parser.rs   # Parse appmanifest_*.acf files
└── generator.rs         # Core generation logic
```

### 3. Steam Library Discovery

**Locations to check (Linux/Bazzite):**
- `~/.steam/steam/steamapps/libraryfolders.vdf`
- `~/.local/share/Steam/steamapps/libraryfolders.vdf`

**Steps:**
1. Find Steam installation using `dirs` crate (already a dependency)
2. Parse `libraryfolders.vdf` to get all library paths
3. For each library, scan `appmanifest_*.acf` files

### 4. VDF Parsing

**Use `keyvalues-parser` crate:**
- Robust handling of VDF format
- Well-maintained (8,808 downloads/month)
- Handles edge cases better than regex

**Extract from appmanifest_*.acf:**
- `appid` - Required for Steam launch
- `name` - Game name
- `StateFlags` - To filter installed vs not-installed
- `installdir` - For validation

### 5. File Generation

**For each game, create directory: `{sanitized_game_name}/`**

**Generate two files:**

1. **cartridge.yaml** - Use existing `CartridgeConfig` struct:
```rust
let config = CartridgeConfig {
    version: CARTRIDGE_VERSION.to_string(),
    name: game.name.clone(),
    platform: "steam".to_string(),
    platform_config: PlatformConfig::Steam {
        steam: SteamConfig {
            appid: game.appid,
            launch_options: None,
        },
    },
    // ... all other fields None
};

let yaml = serde_yaml::to_string(&config)?;
fs::write(dir.join("cartridge.yaml"), yaml)?;
```

2. **chimera-remote.url** - Simple text file:
```rust
fs::write(dir.join("chimera-remote.url"), game.appid.to_string())?;
```

### 6. Filename Sanitization

**Sanitize game names for directory names:**
- Replace spaces with underscores
- Remove special chars: `/ \ : * ? " < > |`
- Keep: alphanumeric, `_`, `-`, `.`
- Handle duplicates by appending app ID or counter

### 7. CLI Interface (using clap)

```bash
steam-cartridge-generator [OPTIONS]

Options:
  -o, --output <DIR>           Output directory [default: steam-cartridges]
      --steam-dir <PATH>       Custom Steam installation directory
      --app-ids <IDS>          Only generate for specific app IDs (comma-separated)
      --name-filter <PATTERN>  Filter games by name (case-insensitive)
      --installed-only         Skip games that are not fully installed [default: true]
      --dry-run                Show what would be generated without creating files
  -v, --verbose                Enable verbose output
      --force                  Overwrite existing directories
  -h, --help                   Print help
  -V, --version                Print version
```

**Example usage:**
```bash
# Generate all installed games
steam-cartridge-generator

# Custom output directory
steam-cartridge-generator -o /mnt/usb/cartridges

# Only Portal games
steam-cartridge-generator --name-filter "Portal"

# Specific games by app ID
steam-cartridge-generator --app-ids 620,440,730

# Dry run to preview
steam-cartridge-generator --dry-run -v
```

### 8. Output Organization

```
steam-cartridges/
├── Portal_2/
│   ├── cartridge.yaml
│   └── chimera-remote.url
├── Team_Fortress_2/
│   ├── cartridge.yaml
│   └── chimera-remote.url
└── Counter_Strike_Global_Offensive/
    ├── cartridge.yaml
    └── chimera-remote.url
```

Each directory is ready to copy to a USB drive.

### 9. Error Handling

**Graceful degradation:**
- If Steam not found: Clear error message with expected paths
- If library parse fails: Skip that library, continue with others
- If appmanifest parse fails: Skip that game, log error, continue
- If file write fails: Report error, continue with next game

**Error messages with guidance:**
- "Steam not found at ~/.steam/steam. Use --steam-dir to specify location."
- "Failed to parse appmanifest_620.acf: {error}. Skipping Portal 2."
- "No installed games found. Make sure you have games installed in Steam."

### 10. Progress Reporting

```
✓ Found 2 Steam libraries
→ Scanning 150 games...
[1/150] ✓ Portal 2
[2/150] ✓ Team Fortress 2
...
✓ Generated 150 cartridges in steam-cartridges/
```

Use `colored` crate (already a dependency) for colored output.

## Implementation Phases

**Phase 1: MVP (Core Functionality)**
1. CLI structure with basic args
2. Steam library discovery
3. Parse libraryfolders.vdf
4. Parse appmanifest files
5. Generate cartridge.yaml using CartridgeConfig
6. Generate chimera-remote.url
7. Basic error handling

**Phase 2: Filtering & Polish**
1. Add filtering options (app IDs, name filter, installed-only)
2. Add dry-run mode
3. Add force/overwrite option
4. Progress reporting with colors
5. Better error messages

**Phase 3: Testing**
1. Unit tests for parsing and sanitization
2. Integration tests with mock Steam directory
3. Validate generated YAML files using existing YamlValidator

## Critical Files

**Files to create:**
- `src/steam_generator/main.rs` - New binary entry point
- `src/steam_generator/steam_library.rs` - Library discovery
- `src/steam_generator/manifest_parser.rs` - VDF parsing
- `src/steam_generator/generator.rs` - Core generation logic

**Files to modify:**
- `Cargo.toml` - Add binary entry and keyvalues-parser dependency

**Files to reference (existing code):**
- `src/lib.rs` - CartridgeConfig struct (lines 64-91)
- `src/creator/main.rs` - Pattern for CLI and colored output
- `src/validators/yaml.rs` - YamlValidator for validation
- `src/platforms/steam.rs` - Steam platform reference

## Key Design Decisions

1. **Standalone binary** - Separate from cartridge-creator due to different use case
2. **keyvalues-parser crate** - Robust VDF parsing over regex
3. **Graceful errors** - Skip failed games, continue with rest
4. **Filter by StateFlags** - Only installed games by default
5. **Sanitized directory names** - Ready to copy to USB without issues
6. **Both file formats** - Maximum flexibility for users

## Success Criteria

Tool successfully:
- ✅ Discovers Steam installation on Linux/Bazzite
- ✅ Parses all Steam library folders
- ✅ Extracts game names and app IDs from manifests
- ✅ Generates valid cartridge.yaml files
- ✅ Generates chimera-remote.url files
- ✅ Organizes output as one directory per game
- ✅ Handles errors gracefully
- ✅ Provides clear progress feedback
- ✅ Supports filtering and dry-run mode
