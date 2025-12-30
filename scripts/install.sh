#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Installer for cartridge launcher components.

Options:
  --prefix=PATH          Installation prefix (default: /usr/local)
  --systemd-dir=PATH     systemd unit dir (default: /etc/systemd/system)
  --udev-dir=PATH        udev rules dir (default: /etc/udev/rules.d)
  --config-dir=PATH      Config dir (default: /etc/cartridge-launcher)
  --log-dir=PATH         Log dir (default: /var/log/cartridge-launcher)
  --plugin-dir=PATH      OpenGamepadUI plugin dir (default: /usr/local/share/OpenGamepadUI/plugins)
  --install-type=TYPE    Install target type (default: chimeraos)
  --install-plugin       Build and install the OGUI plugin zip
  --skip-build           Do not run cargo build --release
  --non-interactive      Do not prompt; use defaults
  --dry-run              Show actions without executing
  --help                 Show this message
EOF
}

PREFIX="/usr/local"
SYSTEMD_DIR="/etc/systemd/system"
UDEV_DIR="/etc/udev/rules.d"
CONFIG_DIR="/etc/cartridge-launcher"
LOG_DIR="/var/log/cartridge-launcher"
PLUGIN_DIR="/usr/local/share/OpenGamepadUI/plugins"
SKIP_BUILD=0
NON_INTERACTIVE=0
DRY_RUN=0
INSTALL_PLUGIN=0
INSTALL_TYPE="chimeraos"

for arg in "$@"; do
  case "$arg" in
    --prefix=*) PREFIX="${arg#*=}" ;;
    --systemd-dir=*) SYSTEMD_DIR="${arg#*=}" ;;
    --udev-dir=*) UDEV_DIR="${arg#*=}" ;;
    --config-dir=*) CONFIG_DIR="${arg#*=}" ;;
    --log-dir=*) LOG_DIR="${arg#*=}" ;;
    --plugin-dir=*) PLUGIN_DIR="${arg#*=}" ;;
    --install-type=*) INSTALL_TYPE="${arg#*=}" ;;
    --install-plugin) INSTALL_PLUGIN=1 ;;
    --skip-build) SKIP_BUILD=1 ;;
    --non-interactive) NON_INTERACTIVE=1 ;;
    --dry-run) DRY_RUN=1 ;;
    --help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage; exit 1 ;;
  esac
done

if [ "$(id -u)" -ne 0 ]; then
  echo "This installer must run as root."
  exit 1
fi
INSTALL_TYPE="${INSTALL_TYPE,,}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN_DIR="$PREFIX/bin"
LIBEXEC_DIR="$PREFIX/libexec/cartridge-launcher"
ENV_FILE="$CONFIG_DIR/env"
HANDLER_ENV_FILE="/etc/chimera-usb-media-handler.env"
PLUGIN_SRC_DIR="$ROOT/ogui_usbcart_plugin"
PLUGIN_ARCHIVE="$PLUGIN_SRC_DIR/org.opengamepadui.usbcart.zip"

run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] $*"
  else
    echo "[run] $*"
    "$@"
  fi
}

require_file() {
  local path="$1"
  if [ ! -f "$path" ]; then
    echo "Missing file: $path"
    exit 1
  fi
}

if [ "$SKIP_BUILD" -eq 0 ]; then
  if ! command -v cargo >/dev/null 2>&1; then
    echo "cargo not found; install Rust toolchain or use --skip-build with prebuilt binaries."
    exit 1
  fi
  run cargo build --release
else
  echo "Skipping build; using existing binaries."
fi

install -d "$BIN_DIR" "$SYSTEMD_DIR" "$UDEV_DIR" "$CONFIG_DIR" "$LIBEXEC_DIR" "$LOG_DIR" "$(dirname "$HANDLER_ENV_FILE")"
if [ "$INSTALL_PLUGIN" -eq 1 ]; then
  install -d "$PLUGIN_DIR"
fi

if [ "$NON_INTERACTIVE" -eq 0 ]; then
  read -r -p "Install type (chimeraos/bazzite/other) [chimeraos]: " ANSWER_TYPE
  if [ -n "$ANSWER_TYPE" ]; then
    INSTALL_TYPE="${ANSWER_TYPE,,}"
  fi
fi
INSTALL_TYPE="${INSTALL_TYPE,,}"

# Stop any running cartridge services to prevent file locks
if command -v systemctl >/dev/null 2>&1; then
  echo "Stopping any running cartridge services..."
  if systemctl list-units 'cartridge-scan@*' --all --no-legend 2>/dev/null | grep -q 'cartridge-scan@'; then
    run systemctl stop 'cartridge-scan@*' 2>/dev/null || true
    echo "Stopped running services."
  else
    echo "No running services found."
  fi
fi

echo "Installing binaries to $BIN_DIR..."
for bin in cartridge-scanner cartridge-launcher cartridge-creator; do
  src="$ROOT/target/release/$bin"
  require_file "$src"
  dest="$BIN_DIR/$bin"

  # Show if we're overwriting
  if [ -f "$dest" ]; then
    echo "  Overwriting existing: $dest"
  else
    echo "  Installing new: $dest"
  fi

  # Use install command which atomically replaces the file
  run install -m 0755 "$src" "$dest"

  # Verify installation
  if [ "$DRY_RUN" -eq 0 ] && [ -f "$dest" ] && [ -x "$dest" ]; then
    echo "  ✓ Verified: $dest"
  elif [ "$DRY_RUN" -eq 0 ]; then
    echo "  ✗ Warning: Installation may have failed for $dest"
  fi
done
echo "Binary installation complete."

require_file "$ROOT/scripts/cartridge-scan-wrapper.sh"
run install -m 0755 "$ROOT/scripts/cartridge-scan-wrapper.sh" "$LIBEXEC_DIR/cartridge-scan-wrapper.sh"

require_file "$ROOT/scripts/cartridge-removed.sh"
echo "Installing cartridge-removed.sh to $LIBEXEC_DIR/cartridge-removed.sh"
run install -m 0755 "$ROOT/scripts/cartridge-removed.sh" "$LIBEXEC_DIR/cartridge-removed.sh"
# Verify installation
if [ "$DRY_RUN" -eq 0 ]; then
  if [ -f "$LIBEXEC_DIR/cartridge-removed.sh" ] && [ -x "$LIBEXEC_DIR/cartridge-removed.sh" ]; then
    echo "  ✓ Verified: $LIBEXEC_DIR/cartridge-removed.sh"
    ls -lh "$LIBEXEC_DIR/cartridge-removed.sh"
  else
    echo "  ✗ ERROR: Installation failed for $LIBEXEC_DIR/cartridge-removed.sh"
    echo "    Directory exists: $([ -d "$LIBEXEC_DIR" ] && echo "yes" || echo "no")"
    echo "    File exists: $([ -f "$LIBEXEC_DIR/cartridge-removed.sh" ] && echo "yes" || echo "no")"
    echo "    File executable: $([ -x "$LIBEXEC_DIR/cartridge-removed.sh" ] && echo "yes" || echo "no")"
  fi
fi

require_file "$ROOT/configs/99-cartridge-detector.rules"
tmp_udev="$(mktemp)"
sed "s|/usr/local/libexec/cartridge-launcher|$LIBEXEC_DIR|g" "$ROOT/configs/99-cartridge-detector.rules" > "$tmp_udev"
run install -m 0644 "$tmp_udev" "$UDEV_DIR/99-cartridge-detector.rules"
# Verify udev rule has correct path
if [ "$DRY_RUN" -eq 0 ] && [ -f "$UDEV_DIR/99-cartridge-detector.rules" ]; then
  if grep -q "$LIBEXEC_DIR/cartridge-removed.sh" "$UDEV_DIR/99-cartridge-detector.rules"; then
    echo "  ✓ Verified: udev rule uses correct path: $LIBEXEC_DIR/cartridge-removed.sh"
  else
    echo "  ✗ Warning: udev rule may not have correct path"
    echo "    Expected: $LIBEXEC_DIR/cartridge-removed.sh"
    echo "    Rule content:"
    grep "cartridge-removed.sh" "$UDEV_DIR/99-cartridge-detector.rules" || echo "    (not found in rule)"
  fi
fi
rm -f "$tmp_udev"

require_file "$ROOT/configs/cartridge-scan@.service"
tmp_unit="$(mktemp)"
sed "s|/usr/local/libexec/cartridge-launcher/cartridge-scan-wrapper.sh|$LIBEXEC_DIR/cartridge-scan-wrapper.sh|" "$ROOT/configs/cartridge-scan@.service" > "$tmp_unit"
run install -m 0644 "$tmp_unit" "$SYSTEMD_DIR/cartridge-scan@.service"
rm -f "$tmp_unit"

require_file "$ROOT/scripts/chimera-usb-media-handler.sh"
run install -m 0755 "$ROOT/scripts/chimera-usb-media-handler.sh" "$LIBEXEC_DIR/chimera-usb-media-handler.sh"

handler_host_default="chimeraos.local"
case "$INSTALL_TYPE" in
  chimeraos) handler_host_default="chimeraos.local" ;;
  bazzite|other|*) handler_host_default="localhost" ;;
esac

# Keep track of defaults so we can reuse them for the handler env.
SELECTED_USER="${SUDO_USER:-$(id -un)}"
SELECTED_AUTO_MOUNT=1
SELECTED_MOUNT_BASE="/run/media/${SELECTED_USER}"

if [ -f "$ENV_FILE" ]; then
  echo "Config env file exists; leaving in place."
else
  require_file "$ROOT/configs/cartridge-launcher.env"
  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    run install -m 0644 "$ROOT/configs/cartridge-launcher.env" "$ENV_FILE"
  else
    DEFAULT_USER="${SUDO_USER:-$(id -un)}"
    echo "Configure runtime defaults (press Enter for defaults):"
    read -r -p "  User that runs launches [${DEFAULT_USER}]: " ANSWER_USER
    CARTRIDGE_USER="${ANSWER_USER:-$DEFAULT_USER}"
    SELECTED_USER="$CARTRIDGE_USER"

    read -r -p "  Auto-mount USB devices? [Y/n]: " ANSWER_AUTO
    case "${ANSWER_AUTO,,}" in
      n|no) AUTO_MOUNT=0 ;;
      *) AUTO_MOUNT=1 ;;
    esac
    SELECTED_AUTO_MOUNT=$AUTO_MOUNT

    DEFAULT_MOUNT_BASE="/run/media/${CARTRIDGE_USER}"
    read -r -p "  Mount base path [${DEFAULT_MOUNT_BASE}]: " ANSWER_BASE
    MOUNT_BASE="${ANSWER_BASE:-$DEFAULT_MOUNT_BASE}"
    SELECTED_MOUNT_BASE="$MOUNT_BASE"

    read -r -p "  Selector mode (auto/prompt/first) [auto]: " ANSWER_SEL
    case "${ANSWER_SEL,,}" in
      prompt) SELECTION_MODE="prompt" ;;
      first) SELECTION_MODE="first" ;;
      *) SELECTION_MODE="auto" ;;
    esac

    tmp_env="$(mktemp)"
    sed "s/^#CARTRIDGE_USER=.*/CARTRIDGE_USER=${CARTRIDGE_USER}/" "$ROOT/configs/cartridge-launcher.env" > "$tmp_env"
    sed -i "s/^#AUTO_MOUNT=.*/AUTO_MOUNT=${AUTO_MOUNT}/" "$tmp_env"
    sed -i "s|^#MOUNT_BASE=.*|MOUNT_BASE=${MOUNT_BASE}|" "$tmp_env"
    sed -i "s|^#SELECTION_MODE=.*|SELECTION_MODE=${SELECTION_MODE}|" "$tmp_env"
    run install -m 0644 "$tmp_env" "$ENV_FILE"
    rm -f "$tmp_env"
    echo "Wrote config to $ENV_FILE"
  fi
fi

if [ ! -f "$HANDLER_ENV_FILE" ]; then
  require_file "$ROOT/configs/chimera-usb-media-handler.env"
  tmp_handler_env="$(mktemp)"
  cp "$ROOT/configs/chimera-usb-media-handler.env" "$tmp_handler_env"
  sed -i "s|^#CHIMERA_REMOTE_HOST=.*|CHIMERA_REMOTE_HOST=${handler_host_default}|" "$tmp_handler_env"
  sed -i "s|^#CHIMERA_REMOTE_PORT=.*|CHIMERA_REMOTE_PORT=8844|" "$tmp_handler_env"
  sed -i "s|^#CHIMERA_REMOTE_SCHEME=.*|CHIMERA_REMOTE_SCHEME=http|" "$tmp_handler_env"
  sed -i "s|^#CHIMERA_REMOTE_TIMEOUT=.*|CHIMERA_REMOTE_TIMEOUT=3|" "$tmp_handler_env"
  sed -i "s|^#AUTO_MOUNT=.*|AUTO_MOUNT=${SELECTED_AUTO_MOUNT}|" "$tmp_handler_env"
  sed -i "s|^#CARTRIDGE_USER=.*|CARTRIDGE_USER=${SELECTED_USER}|" "$tmp_handler_env"
  sed -i "s|^#MOUNT_BASE=.*|MOUNT_BASE=${SELECTED_MOUNT_BASE}|" "$tmp_handler_env"
  run install -m 0644 "$tmp_handler_env" "$HANDLER_ENV_FILE"
  rm -f "$tmp_handler_env"
  echo "Wrote handler config to $HANDLER_ENV_FILE"
else
  echo "Handler env file exists; leaving in place."
fi

if command -v systemctl >/dev/null 2>&1; then
  run systemctl daemon-reload
else
  echo "systemctl not found; reload units manually."
fi

if command -v udevadm >/dev/null 2>&1; then
  run udevadm control --reload-rules
  run udevadm trigger --subsystem-match=block --action=add
else
  echo "udevadm not found; reload udev rules manually."
fi

if [ "$INSTALL_PLUGIN" -eq 1 ]; then
  echo "Installing OpenGamepadUI plugin to $PLUGIN_DIR"
  if [ ! -f "$PLUGIN_ARCHIVE" ]; then
    echo "Plugin archive not found, building..."
    run bash -c "cd \"$PLUGIN_SRC_DIR\" && ./build.sh"
  fi
  require_file "$PLUGIN_ARCHIVE"
  run install -m 0644 "$PLUGIN_ARCHIVE" "$PLUGIN_DIR/"
  echo "Plugin installed: $PLUGIN_DIR/$(basename "$PLUGIN_ARCHIVE")"
fi

cat <<EOF

Installation complete.

Binaries installed to:   $BIN_DIR
Libexec scripts:         $LIBEXEC_DIR
Config dir:              $CONFIG_DIR
systemd units:           $SYSTEMD_DIR/cartridge-scan@.service
udev rules:              $UDEV_DIR/99-cartridge-detector.rules
Logs:                    $LOG_DIR
Plugin dir:              ${PLUGIN_DIR:-"(not installed)"}
Plugin installed:        $( [ "$INSTALL_PLUGIN" -eq 1 ] && echo "yes" || echo "no" )
Install type:            ${INSTALL_TYPE:-chimeraos}

Next steps:
- Ensure cartridge-scan@.service triggers via udev (already reloaded); plug a USB cartridge to test.
- To force start for a specific device manually: sudo systemctl start "cartridge-scan@<devname>.service"
- Verify DBus: gdbus introspect --session --dest org.opengamepadui.Cartridge --object-path /org/opengamepadui/Cartridge
- If plugin installed, enable it in OpenGamepadUI and insert a cartridge.

Sample cartridge.yaml (standalone emulator):

version: "1.0"
name: "Super Mario Galaxy 2"
platform: "dolphin"

emulator:
  binary: "dolphin-emu"
  rom: "roms/super_mario_galaxy_2.iso"
  args: ["-b", "-e", "\${ROM}"]
  working_dir: "\${CART}"

Notes:
- Place cartridge.yaml in the USB root. Relative paths (e.g., roms/...) are resolved against the USB mount.
- \${CART} and \${USB_ROOT} expand to the USB mount path; \${ROM} expands to the resolved ROM path.
- Use the same pattern for RetroArch (platform: retroarch, core: ..., rom: ...).
EOF
