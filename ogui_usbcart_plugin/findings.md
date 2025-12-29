# OpenGamepadUI Plugin Findings (USB Cartridge Integration)

## Plugin Architecture
- Godot 4 project with built-in plugin loader (`core/global/plugin_loader.gd`) that discovers plugin zips under `user://plugins`, extracts them to `res://plugins`, validates `plugin.json`, and instantiates the entrypoint script.
- Base class `Plugin` (`core/systems/plugin/plugin.gd`) exposes helpers to add libraries/stores/overlays/settings UIs to the scene tree. Plugins must extend this class.
- Plugin metadata (`plugin.json`) requires fields like `plugin.id`, `plugin.name`, `plugin.version`, `plugin.min-api-version`, `entrypoint`, author info, and optional store metadata. Current `plugin_api` version is `0.0.0` (unstable).
- Loader emits signals (`plugin_loaded`, `plugin_initialized`, `plugins_reloaded`, etc.) and supports enable/disable/install/uninstall via UI and a GitHub-hosted plugin store JSON.
- UI includes a plugin store/settings screen; plugin settings can be provided via `get_settings_menu()` in the plugin class.

## Opportunities for USB Cartridge Support
- Ship a plugin that listens for cartridge detection events (from our daemon over DBus/Unix socket/HTTP) and renders a “Cartridges” library/overlay with controller-friendly selection.
- Each detected cartridge entry can launch via `cartridge-launcher <path> --mount-point <mount>`, keeping Steam/RetroArch/etc. logic in our backend.
- Use plugin overlay or quick bar to present the list; optionally auto-launch when only one/default cartridge exists (using the `default: true` flag from YAML).
- Cache or refresh entries on insert/remove; plugin can manage its own state without needing a global hot-reload.

## Constraints/Risks
- Plugin API is early (`0.0.0`), so breaking changes are possible.
- Need a reliable IPC channel from the udev/systemd side into the Godot plugin; DBus or a local HTTP/socket listener inside the plugin are viable.
- Packaging requires a zip with `plugin.json` and the entrypoint; installation via UI or by dropping into `user://plugins`.
