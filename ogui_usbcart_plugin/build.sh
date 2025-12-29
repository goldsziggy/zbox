#!/usr/bin/env bash
set -euo pipefail

# Build script for USB Cartridge Plugin

PLUGIN_ID="org.opengamepadui.usbcart"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"
PLUGIN_DIR="$BUILD_DIR/plugins/$PLUGIN_ID"

echo "=== Building USB Cartridge Plugin ==="
echo ""

# Clean build directory
echo "[1/4] Cleaning build directory..."
rm -rf "$BUILD_DIR"
mkdir -p "$PLUGIN_DIR"

# Copy plugin files
echo "[2/4] Copying plugin files..."
cp -r \
    "$SCRIPT_DIR/plugin.json" \
    "$SCRIPT_DIR/plugin.gd" \
    "$SCRIPT_DIR/autoload" \
    "$SCRIPT_DIR/scripts" \
    "$SCRIPT_DIR/ui" \
    "$SCRIPT_DIR/assets" \
    "$PLUGIN_DIR/"

# Copy documentation
if [ -f "$SCRIPT_DIR/README.md" ]; then
    cp "$SCRIPT_DIR/README.md" "$PLUGIN_DIR/"
fi

if [ -f "$SCRIPT_DIR/LICENSE" ]; then
    cp "$SCRIPT_DIR/LICENSE" "$PLUGIN_DIR/"
fi

if [ -d "$SCRIPT_DIR/test" ]; then
    cp -r "$SCRIPT_DIR/test" "$PLUGIN_DIR/"
fi

# Create archive
echo "[3/4] Creating plugin archive..."
cd "$BUILD_DIR"
zip -q -r "../${PLUGIN_ID}.zip" "plugins/"
cd "$SCRIPT_DIR"

echo "[4/4] Build complete."
echo ""
echo "✓ Plugin built successfully: ${PLUGIN_ID}.zip"
echo ""
echo "Installation:"
echo "  mkdir -p ~/.local/share/OpenGamepadUI/plugins"
echo "  cp ${PLUGIN_ID}.zip ~/.local/share/OpenGamepadUI/plugins/"
echo "  # Restart OpenGamepadUI"
echo ""
