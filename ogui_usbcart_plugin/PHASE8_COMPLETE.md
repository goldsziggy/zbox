# Phase 8: Build & Package - COMPLETE ✓

## Summary
Packaging flow finalized. `build.sh` now bundles plugin code, assets, documentation, and test helpers into `org.opengamepadui.usbcart.zip` under a `plugins/` folder structure.

## What Was Done
- Updated `build.sh` to:
  - Clean `build/` directory
  - Copy plugin files (`plugin.json`, `plugin.gd`, autoload, scripts, ui, assets)
  - Include README/LICENSE and `test/` helpers
  - Produce `org.opengamepadui.usbcart.zip` (plugins/org.opengamepadui.usbcart/…)

## How to Build
```
cd ogui_usbcart_plugin
./build.sh
```
Outputs `org.opengamepadui.usbcart.zip` in `ogui_usbcart_plugin/`.

## Install
```
mkdir -p ~/.local/share/OpenGamepadUI/plugins
cp org.opengamepadui.usbcart.zip ~/.local/share/OpenGamepadUI/plugins/
# Restart OpenGamepadUI
```

## Notes
- Test helpers are included in the zip for convenience; remove them in production if desired.
