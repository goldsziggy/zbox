# Phase 3: DBus Client & Monitoring - COMPLETE ✓

## Summary
Phase 3 implemented the in-plugin DBus client and monitoring to communicate with the cartridge-scanner service. The plugin now queries active cartridges, listens for insert/remove signals, and updates in-memory state plus overlay UI accordingly.

## What Was Implemented
- **DBus CLI Wrapper** (`scripts/dbus_client.gd`)
  - `get_cartridges` and `get_cartridge` via `gdbus call`
  - Service availability check via `gdbus introspect`
  - Regex parsing of tuple/array output into dictionaries/arrays
  - Output joining helper to normalize `OS.execute` results
- **DBus Signal Monitor** (`autoload/dbus_monitor.gd`)
  - Spawns `gdbus monitor --session --dest org.opengamepadui.Cartridge` in a background thread
  - Polls a temp log file, parses CartridgeInserted/CartridgeRemoved, and emits GDScript signals
  - Cleans up the monitor process and log on shutdown
- **Cartridge Loading & Launch** (`scripts/cartridge.gd`)
  - Loads `cartridge.yaml`, extracts metadata (name, platform, default, description, artwork)
  - Provides platform icon fallback and launches via `cartridge-launcher <yaml> --mount-point <mount>`
- **Manager Wiring** (`autoload/cartridge_manager.gd`)
  - Starts DBus monitor, refreshes cartridges from DBus, tracks insert/remove without duplicates
  - Loads basic settings (auto_launch_mode, show_notifications) from `SettingsManager`
  - Auto-launch logic (always/single/default/never) and notification hook
  - Emits launch success/failure signals
- **Overlay Hookup** (`ui/cartridge_overlay.gd`, `ui/cartridge_card.gd`)
  - Renders cards for active cartridges, focuses first card, handles launch requests and cancel
  - Cards now display name/platform/artwork or fallback icons

## How to Test (manual smoke)
1. Ensure `cartridge-scanner` with DBus is running (or mock the DBus service).
2. Start OpenGamepadUI with the plugin enabled.
3. Insert/remove a test cartridge (or emit signals via `gdbus call`):
   - `gdbus call --session --dest org.opengamepadui.Cartridge --object-path /org/opengamepadui/Cartridge --method org.opengamepadui.Cartridge.CartridgeInserted "/tmp/test-cart/cartridge.yaml" "/tmp/test-cart"`
   - `gdbus call --session --dest org.opengamepadui.Cartridge --object-path /org/opengamepadui/Cartridge --method org.opengamepadui.Cartridge.CartridgeRemoved "/tmp/test-cart/cartridge.yaml" "/tmp/test-cart"`
4. Open the cartridge overlay; cards should appear/disappear and launch should invoke `cartridge-launcher`.

## Next Steps
- Phase 4: refine settings persistence UI and launch error handling
- Phase 5/6: polish overlay/card visuals and add a settings panel
- Phase 7: add mock DBus service and automated smoke scripts in `test/`
