# USB Cartridge Gaming System - Task List

## Iteration Plan

This document breaks down the implementation into manageable iterations, prioritized for incremental delivery and testing.

---

## Iteration 0: Project Setup & Research

**Goal**: Set up development environment and validate technical approach

- [ ] **T0.1**: Research Bazzite OS specific requirements and constraints
  - Verify systemd and udev availability
  - Check default Python version and available packages
  - Test USB auto-mounting behavior
  - Document Bazzite-specific paths and configurations

- [ ] **T0.2**: Set up project repository structure
  ```
  /
  ├── src/
  │   ├── scanner/
  │   ├── launcher/
  │   ├── platforms/
  │   └── validators/
  ├── tests/
  ├── configs/
  ├── docs/
  └── scripts/
  ```

- [ ] **T0.3**: Create development environment
  - Set up Python virtual environment
  - Install dependencies (PyYAML, pytest, etc.)
  - Create requirements.txt

- [ ] **T0.4**: Research and document existing game launchers
  - Document Steam launch commands on Bazzite
  - Test RetroArch CLI on Bazzite
  - Test MAME CLI on Bazzite
  - Test standalone emulator (Dolphin) on Bazzite

---

## Iteration 1: Core USB Detection & Scanning

**Goal**: Detect USB insertion and locate cartridge.yaml files

### Phase 1.1: Manual USB Scanning (No auto-detection)

- [x] **T1.1**: Create cartridge-scanner script (Python)
  - Accept USB mount path as argument
  - Search for cartridge.yaml in root
  - Print found file path or error message
  - Exit with appropriate status codes

- [x] **T1.2**: Create YAML validator module
  - Parse YAML safely using PyYAML
  - Validate required fields (version, name, platform)
  - Validate schema structure
  - Return validation errors with helpful messages

- [x] **T1.3**: Test manual scanning
  - Create test USB with valid cartridge.yaml
  - Create test USB with invalid cartridge.yaml
  - Create test USB without cartridge.yaml
  - Verify error messages are clear

### Phase 1.2: Automatic USB Detection

- [x] **T1.4**: Create udev rule for USB detection
  - Write `/etc/udev/rules.d/99-cartridge-detector.rules`
  - Trigger on USB storage device insertion
  - Call cartridge-scanner with mount point
  - Handle multiple partition USBs

- [x] **T1.5**: Create systemd service for cartridge detection
  - Create cartridge-detector.service
  - Configure service to run as user (not root)
  - Set up proper environment variables
  - Enable service on boot

- [x] **T1.6**: Test automatic detection
  - Insert USB, verify udev rule triggers
  - Check systemd journal for logs
  - Test with multiple USB drives
  - Test rapid insert/remove scenarios

- [x] **T1.7**: Add logging infrastructure
  - Create `/var/log/cartridge-launcher/` directory
  - Implement rotating log files
  - Log USB detection events
  - Log validation successes/failures

---

## Iteration 2: Bazzite OS Integration (udev/systemd/mount)

**Goal**: Solidify OS-level detection and mounting on Bazzite

- [ ] **T2.1**: Create udev rules for USB detection
  - Author `/etc/udev/rules.d/99-cartridge-detector.rules` for Bazzite specifics
  - Trigger on USB storage insertion; hand off device info to the scanner entrypoint
  - Handle multiple partitions and device reinsertions

- [ ] **T2.2**: Create systemd service for scanner
  - Define `cartridge-detector.service` with appropriate user/session context
  - Ensure environment (PATH, display/session vars) is set for downstream launcher
  - Enable service on boot and document install/uninstall steps

- [ ] **T2.3**: Test on actual Bazzite OS system
  - Validate udev trigger, systemd activation, and log output on hardware
  - Exercise multiple USB brands/partitions and rapid insert/remove
  - Capture any SELinux/AppArmor denials and document mitigations

- [ ] **T2.4**: Implement USB mounting logic
  - Discover existing mount points reliably (udisks/systemd-mount fallback)
  - Mount unsupported auto-mount cases (exFAT/NTFS) with sane defaults and timeouts
  - Fail safely with clear errors when mount fails or path is ambiguous

- [ ] **T2.5**: Add user notifications
  - Install/configure notification system (notify-send or custom)
  - Show "Cartridge detected: [Game Name]" notification
  - Show "Launching [Game Name]..." notification
  - Show error notifications with actionable messages

---

## Iteration 3: RetroArch Emulator Support

**Goal**: Launch RetroArch games from cartridge.yaml

- [ ] **T3.1**: Implement RetroArch platform adapter
  - Parse RetroArch config (core, rom, config)
  - Resolve ROM path relative to USB mount point
  - Construct RetroArch CLI command: `retroarch -L <core> <rom>`
  - Verify core exists before launch
  - Handle optional config file parameter

- [ ] **T3.2**: Add ROM path resolution utility
  - Create helper to resolve relative paths from USB root
  - Validate paths don't escape USB mount point (security)
  - Handle symbolic links safely
  - Return absolute paths for launcher use

- [ ] **T3.3**: Create test cartridges for RetroArch
  - Test with Game Boy game (mgba core)
  - Test with NES game (nestopia core)
  - Test with PlayStation game (pcsx_rearmed core)
  - Test with non-existent ROM (error handling)
  - Test with missing core (error handling)

- [ ] **T3.4**: Test end-to-end RetroArch launching
  - Insert USB with RetroArch cartridge
  - Verify game launches automatically
  - Test gameplay controls
  - Test exit behavior (USB can be safely removed)

---

## Iteration 4: Standalone Emulator Support

**Goal**: Launch standalone emulators (Dolphin, PCSX2, etc.)

- [ ] **T4.1**: Implement generic emulator platform adapter
  - Parse emulator config (binary, rom, args, working_dir)
  - Validate binary exists and is executable
  - Support argument templates (${ROM}, ${USB_ROOT})
  - Set working directory if specified
  - Execute emulator with subprocess

- [ ] **T4.2**: Create emulator binary whitelist
  - Maintain list of allowed emulator binaries
  - Implement whitelist checking in validator
  - Allow system-wide config to extend whitelist
  - Reject unknown binaries with helpful error

- [ ] **T4.3**: Implement variable substitution
  - Replace ${ROM} with absolute ROM path
  - Replace ${USB_ROOT} with USB mount point
  - Support ${CARTRIDGE_DIR} for cartridge directory
  - Add more variables as needed

- [ ] **T4.4**: Create test cartridges for standalone emulators
  - Test Dolphin with Wii/GameCube ISO
  - Test PCSX2 with PS2 ISO
  - Test PPSSPP with PSP ISO
  - Document working configurations

- [ ] **T4.5**: Test multi-platform cartridge collection
  - Create USB with multiple cartridge.yaml files (different games)
  - Verify each launches correctly
  - Test swapping USBs during gameplay

---

## Iteration 5: MAME Support

**Goal**: Launch MAME games from cartridge.yaml

- [ ] **T5.1**: Implement MAME platform adapter
  - Parse MAME config (rom, bios, args)
  - Verify ROM exists in MAME rompath
  - Construct MAME command: `mame <romname> <args>`
  - Handle BIOS requirements
  - Support CHD files

- [ ] **T5.2**: Add MAME ROM validation
  - Check if ROM exists in MAME's configured ROM paths
  - Optionally verify ROM integrity with MAME's `-verifyroms`
  - Provide helpful errors for missing ROMs
  - Document MAME setup requirements

- [ ] **T5.3**: Create test cartridges for MAME
  - Test with classic arcade game (Pac-Man)
  - Test with Neo Geo game (requires BIOS)
  - Test with game using CHD
  - Test with non-existent ROM

- [ ] **T5.4**: Document MAME setup for Bazzite
  - Document MAME installation on Bazzite
  - Document ROM path configuration
  - Document BIOS setup
  - Create example cartridge.yaml files

---

## Iteration 6: Advanced Features

**Goal**: Add polish and advanced functionality

### Phase 6.1: Pre/Post Launch Hooks

- [ ] **T6.1**: Implement pre_launch command execution
  - Parse pre_launch array from YAML
  - Execute commands sequentially
  - Abort launch if pre_launch fails
  - Log command outputs

- [ ] **T6.2**: Implement post_exit command execution
  - Register cleanup handlers
  - Execute post_exit commands after game exits
  - Handle cleanup even if game crashes
  - Log cleanup results

- [ ] **T6.3**: Test launch hooks
  - Test display mode switching
  - Test controller configuration
  - Test audio device switching
  - Verify cleanup on normal exit and crashes

### Phase 6.2: Error Handling & Recovery

- [ ] **T6.4**: Improve error messages
  - Create error code system with descriptions
  - Map technical errors to user-friendly messages
  - Provide troubleshooting steps for common errors
  - Display errors on-screen (fullscreen notification)

- [ ] **T6.5**: Add dependency checking
  - Verify Steam client availability
  - Verify RetroArch installation and cores
  - Verify emulator binaries exist
  - Verify MAME installation
  - Show helpful installation instructions on errors

- [ ] **T6.6**: Implement crash recovery
  - Detect if game process crashes
  - Clean up zombie processes
  - Still execute post_exit hooks
  - Log crash information for debugging

### Phase 6.3: Configuration & Customization

- [ ] **T6.7**: Create system-wide configuration file
  - Define `/etc/cartridge-launcher/config.yaml`
  - Support emulator binary paths
  - Support ROM paths for MAME
  - Support notification preferences
  - Support security settings (auto-launch, whitelist)

- [ ] **T6.8**: Add user confirmation option
  - Optional setting to show confirmation dialog
  - Display game name and platform before launching
  - Allow user to approve or reject
  - Remember trusted cartridges (optional)

- [ ] **T6.9**: Create cartridge creation tool
  - CLI tool to generate cartridge.yaml interactively
  - Prompt for platform, game name, ROM path
  - Validate inputs in real-time
  - Save to USB drive automatically

---

## Iteration 7: Testing & Quality Assurance

**Goal**: Comprehensive testing and bug fixes

- [ ] **T7.1**: Create automated test suite
  - Unit tests for YAML validator
  - Unit tests for path resolution
  - Integration tests for each platform adapter
  - End-to-end tests with mock USB drives

- [ ] **T7.2**: Perform security audit
  - Test YAML injection attempts
  - Test path traversal attempts
  - Test command injection via arguments
  - Verify privilege separation

- [ ] **T7.3**: Performance testing
  - Measure detection time (target: <2s)
  - Measure launch time per platform (target: <5s)
  - Test with slow USB drives
  - Optimize bottlenecks

- [ ] **T7.4**: User acceptance testing
  - Test with real users on Bazzite
  - Gather feedback on UX
  - Test with various USB drives and brands
  - Test with various games across all platforms

- [ ] **T7.5**: Bug fixing and polish
  - Fix issues found in testing
  - Improve error messages based on feedback
  - Optimize launch speeds
  - Add missing features from testing feedback

---

## Iteration 8: Documentation & Distribution

**Goal**: Prepare for public release

- [ ] **T8.1**: Write user documentation
  - Getting Started guide
  - How to create cartridges
  - Supported platforms and emulators
  - Troubleshooting guide
  - FAQ

- [ ] **T8.2**: Write developer documentation
  - Architecture overview
  - How to add new platform adapters
  - API documentation
  - Contributing guidelines

- [ ] **T8.3**: Create example cartridge collection
  - Provide template cartridge.yaml files
  - Create example for each platform
  - Document best practices
  - Share on GitHub

- [ ] **T8.4**: Package for Bazzite distribution
  - Create installation script
  - Create RPM package (Fedora/Bazzite)
  - Set up automatic updates
  - Submit to Bazzite community repos (if applicable)

- [ ] **T8.5**: Create promotional materials
  - Record demo video
  - Create README with screenshots
  - Write blog post / announcement
  - Share on gaming communities

---

## Technical Debt & Future Work

Items to address in future iterations:

- **TD-1**: Implement cartridge library browser UI (PyQt/GTK)
- **TD-2**: Support save game sync to USB cartridge
- **TD-3**: Implement multi-game menu on single cartridge
- **TD-4**: Add artwork display during launch
- **TD-5**: Support network-based cartridges (NFS/SMB)
- **TD-6**: Implement cartridge update mechanism
- **TD-7**: Create web-based cartridge creator
- **TD-8**: Add telemetry for launch success rates (opt-in)
- **TD-9**: Support Windows/macOS for cross-platform testing
- **TD-10**: Implement cartridge encryption for DRM-protected content

---

## Dependencies & Blockers

### Critical Dependencies
- Bazzite OS installation and access
- USB drives for testing
- Games/ROMs for testing (legally obtained)
- RetroArch cores installation
- Emulator installations (Dolphin, PCSX2, MAME, etc.)

### Potential Blockers
- Bazzite OS restrictions on systemd services
- Steam client authentication issues
- Emulator compatibility on Bazzite
- USB auto-mount configuration on Bazzite
- Permissions for udev rules

---

## Success Criteria

Each iteration should meet these criteria before moving to the next:

✓ All tasks completed and tested
✓ No critical bugs
✓ Documentation updated
✓ Code reviewed (if working in team)
✓ User feedback positive (for user-facing iterations)
✓ Performance targets met

---

## Notes

- Prioritize working software over perfect code in early iterations
- Test on real hardware (Bazzite machine) as early as possible
- Gather user feedback after Iterations 2, 4, and 6
- Keep PRD updated as requirements evolve
- Maintain changelog for each iteration
