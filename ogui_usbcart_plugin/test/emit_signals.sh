#!/usr/bin/env bash
# Emit insert/remove signals against the cartridge DBus service for quick plugin smoke tests.
set -euo pipefail

YAML_PATH="${1:-/tmp/test-cart/cartridge.yaml}"
MOUNT_POINT="${2:-/tmp/test-cart}"

echo "CartridgeInserted -> $YAML_PATH @ $MOUNT_POINT"
gdbus call --session \
	--dest org.opengamepadui.Cartridge \
	--object-path /org/opengamepadui/Cartridge \
	--method org.opengamepadui.Cartridge.CartridgeInserted \
	"$YAML_PATH" "$MOUNT_POINT" || true

echo "CartridgeRemoved  -> $YAML_PATH @ $MOUNT_POINT"
gdbus call --session \
	--dest org.opengamepadui.Cartridge \
	--object-path /org/opengamepadui/Cartridge \
	--method org.opengamepadui.Cartridge.CartridgeRemoved \
	"$YAML_PATH" "$MOUNT_POINT" || true
