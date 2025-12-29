# Phase 6: Settings Menu - COMPLETE ✓

## Summary
Settings panel added and exposed via `plugin.get_settings_menu()`. Users can control auto-launch behavior and notifications from OpenGamepadUI settings.

## Implemented
- `ui/settings_panel.tscn/.gd` with OptionButton for auto-launch modes (always/single/default/never) and CheckBox for notifications.
- Loads current values from `CartridgeManager` and persists changes via `/root/SettingsManager`.
- Controls disable gracefully if the manager is unavailable.

## Next Steps
- Consider adding per-platform or per-cartridge overrides if needed.
