# Plugin Smoke Testing

This folder contains helpers for exercising the plugin against a mock DBus service without hardware.

## Quick Signal Emit
```
./test/emit_signals.sh /tmp/test-cart/cartridge.yaml /tmp/test-cart
```
Sends `CartridgeInserted` + `CartridgeRemoved` to the running DBus service to verify the plugin updates its UI list.

## Mock DBus Service
```
python3 test/mock_dbus_service.py
```
Starts a SessionBus service that auto-inserts a cartridge after 1s and auto-removes after 5s (requires `python-dbus` + `gi`). Useful for leaving the plugin open and watching cards appear/disappear.

## Godot Headless Smoke (concept)
To automate a UI-render smoke, you can run Godot headless with a minimal harness scene that mirrors the expected node tree:
- Root `Main` node with children:
  - `PluginManager/org.opengamepadui.usbcart/CartridgeManager` (instance of cartridge_manager.gd)
  - `HomeState/OverlayContainer` (Control) where you add `cartridge_overlay.tscn`
- Start `mock_dbus_service.py` in the background, then launch Godot with `--headless` and a script that runs the scene for ~6 seconds.

Example command once the harness scene exists:
```
godot4 --headless --path ogui_usbcart_plugin/test/harness --main-pack ../org.opengamepadui.usbcart.pck
```
This repo does not ship the harness scene yet; the above outlines how to wire it if you want a CI smoke that renders the overlay while consuming mock DBus signals.
