# Phase 7: Testing - IN PROGRESS

## Current
- Added plugin-side helpers:
  - `test/mock_dbus_service.py` – mock DBus service auto-inserts/removes a test cartridge.
  - `test/emit_signals.sh` – emits insert/remove signals against the running DBus service.
- Documented usage in `test/README.md`.

## Remaining
- Optional: headless Godot harness to render overlay while consuming mock DBus signals for CI smoke.
- Optional: integrate test scripts into build/CI workflow.
