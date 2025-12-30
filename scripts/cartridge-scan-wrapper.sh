#!/usr/bin/env bash
set -euo pipefail

log() { logger -t cartridge-scan-wrapper "$*"; }
fatal() { log "error: $*"; echo "$*" >&2; exit 1; }

device_arg="${1:-}"
[ -n "$device_arg" ] || fatal "usage: $0 <device>"

config_file="/etc/cartridge-launcher/env"
[ -f "$config_file" ] && . "$config_file" # optional overrides

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PREFIX_BIN="$(cd "$SCRIPT_DIR/../.." >/dev/null 2>&1 && pwd)/bin"
CARTRIDGE_SCANNER_BIN="${CARTRIDGE_SCANNER_BIN:-}"
if [ -z "$CARTRIDGE_SCANNER_BIN" ] && [ -x "$PREFIX_BIN/cartridge-scanner" ]; then
  CARTRIDGE_SCANNER_BIN="$PREFIX_BIN/cartridge-scanner"
elif [ -z "$CARTRIDGE_SCANNER_BIN" ] && command -v cartridge-scanner >/dev/null 2>&1; then
  CARTRIDGE_SCANNER_BIN="$(command -v cartridge-scanner)"
fi
CARTRIDGE_SCANNER_BIN="${CARTRIDGE_SCANNER_BIN:-/usr/local/bin/cartridge-scanner}"

HANDLER_BIN="${HANDLER_BIN:-}"
if [ -z "$HANDLER_BIN" ] && [ -x "$SCRIPT_DIR/chimera-usb-media-handler.sh" ]; then
  HANDLER_BIN="$SCRIPT_DIR/chimera-usb-media-handler.sh"
elif [ -z "$HANDLER_BIN" ] && [ -x "$PREFIX_BIN/../libexec/cartridge-launcher/chimera-usb-media-handler.sh" ]; then
  HANDLER_BIN="$PREFIX_BIN/../libexec/cartridge-launcher/chimera-usb-media-handler.sh"
fi
HANDLER_BIN="${HANDLER_BIN:-/usr/local/libexec/cartridge-launcher/chimera-usb-media-handler.sh}"
# Create array of remote target files (can be overridden via env)
if [ -z "${REMOTE_TARGET_FILES:-}" ]; then
  REMOTE_TARGET_FILES=("chimera-remote.url" "chimera-remote.txt" "._chimera-remote.url" "._chimera-remote.txt")
else
  # If set as string from env, convert to array by word splitting
  read -ra REMOTE_TARGET_FILES <<< "$REMOTE_TARGET_FILES"
fi
log "REMOTE_TARGET_FILES array has ${#REMOTE_TARGET_FILES[@]} elements"

dev_name="${device_arg#/dev/}"
dev_path="/dev/${dev_name}"
[ -b "$dev_path" ] || fatal "device not present: $dev_path"

# Defaults (can be overridden via env file)
AUTO_MOUNT="${AUTO_MOUNT:-1}"
CARTRIDGE_USER="${CARTRIDGE_USER:-root}"
MOUNT_BASE="${MOUNT_BASE:-/run/media/${CARTRIDGE_USER}}"
# Optional display/DBus overrides for launching UI apps from the scanner context
CARTRIDGE_DISPLAY="${CARTRIDGE_DISPLAY:-}"
CARTRIDGE_XDG_RUNTIME_DIR="${CARTRIDGE_XDG_RUNTIME_DIR:-}"
CARTRIDGE_DBUS_SESSION="${CARTRIDGE_DBUS_SESSION:-}"

find_existing_mount() {
  local result
  result="$(findmnt -nr -o TARGET -- "$dev_path" 2>/dev/null || true)"
  if [ -n "$result" ]; then
    # Unescape any \x20 sequences that findmnt might have added
    result="$(echo -e "$result")"
    log "find_existing_mount: found mount at: $result"
  fi
  echo "$result"
}

mount_device() {
  [ "$AUTO_MOUNT" = "1" ] || return 1

  fs_type="$(blkid -o value -s TYPE "$dev_path" 2>/dev/null || true)"
  label="$(blkid -o value -s LABEL "$dev_path" 2>/dev/null || true)"
  label="${label:-cartridge}"
  mount_point="${MOUNT_BASE}/${label}"

  mkdir -p "$mount_point"

  uid="$(id -u "$CARTRIDGE_USER" 2>/dev/null || echo 0)"
  gid="$(id -g "$CARTRIDGE_USER" 2>/dev/null || echo 0)"

  mount_opts="uid=${uid},gid=${gid},umask=022"
  fstype_opt="$fs_type"
  case "$fs_type" in
    ntfs|ntfs3) mount_opts="${mount_opts},windows_names"; fstype_opt="ntfs3" ;;
    vfat|msdos) mount_opts="${mount_opts},flush" ;;
    exfat) mount_opts="${mount_opts}" ;;
    *) fstype_opt="auto" ;;
  esac

  if mount -t "$fstype_opt" -o "$mount_opts" "$dev_path" "$mount_point"; then
    echo "$mount_point"
    return 0
  fi

  # Fallback to udisksctl if available
  if command -v udisksctl >/dev/null 2>&1; then
    if mp="$(udisksctl mount -b "$dev_path" 2>/dev/null | awk '{print $NF}' | tr -d '.')" && [ -n "$mp" ]; then
      echo "$mp"
      return 0
    fi
  fi

  return 1
}

mount_point="$(find_existing_mount)"
if [ -z "$mount_point" ]; then
  mount_point="$(mount_device || true)"
fi

[ -n "$mount_point" ] || fatal "no mount available for $dev_path (auto-mount=$AUTO_MOUNT)"
log "device $dev_path mounted at $mount_point"
log "mount_point raw bytes: $(echo -n "$mount_point" | od -An -tx1 | tr -d '\n')"

# Debug listing of root contents (limited)
if command -v find >/dev/null 2>&1; then
  find "$mount_point" -maxdepth 1 -mindepth 1 -printf 'entry: %f\n' 2>/dev/null | head -n 50 | while read -r entry; do
    log "root-entry: $entry"
  done
fi

for name in "${REMOTE_TARGET_FILES[@]}"; do
  log "checking for remote target file: [$name]"
  log "testing path: $mount_point/$name"
  if [ -e "$mount_point/$name" ]; then
    log "candidate exists: $mount_point/$name"
  fi
  # Try direct file test first (faster and more reliable)
  if [ -f "$mount_point/$name" ]; then
    log "found remote target $name at $mount_point, invoking Chimera handler for $dev_path"
    exec "$HANDLER_BIN" "$dev_path"
  fi
  # Try case-insensitive search using find as fallback
  remote_file="$(find "$mount_point" -maxdepth 1 -type f -iname "$name" -print -quit 2>/dev/null || true)"
  if [ -n "$remote_file" ]; then
    log "found remote target $(basename "$remote_file") at $mount_point, invoking Chimera handler for $dev_path"
    exec "$HANDLER_BIN" "$dev_path"
  else
    log "no match for $name via case-insensitive search at $mount_point"
  fi
  # Handle macOS resource-fork sidecars where the real file may be hidden and the sidecar lacks content.
  if [[ "$name" == ._chimera-remote.* ]]; then
    real_name="${name#._}"
    if [ -f "$mount_point/$real_name" ]; then
      log "macOS sidecar $(basename "$name") found; using real file $real_name at $mount_point"
      exec "$HANDLER_BIN" "$dev_path"
    fi
  fi
done
log "no remote target file found at $mount_point (looked for: ${REMOTE_TARGET_FILES[*]})"

log "launching scanner for $dev_path at $mount_point"
# If a non-root cartridge user is configured, run the scanner (and thus the launcher) as that user
if [ "$CARTRIDGE_USER" != "root" ]; then
  target_uid="$(id -u "$CARTRIDGE_USER" 2>/dev/null || echo 1000)"
  export DISPLAY="${CARTRIDGE_DISPLAY:-:0}"
  export XDG_RUNTIME_DIR="${CARTRIDGE_XDG_RUNTIME_DIR:-/run/user/${target_uid}}"
  export DBUS_SESSION_BUS_ADDRESS="${CARTRIDGE_DBUS_SESSION:-unix:path=/run/user/${target_uid}/bus}"
  exec sudo -u "$CARTRIDGE_USER" -E "$CARTRIDGE_SCANNER_BIN" "$mount_point"
else
  exec "$CARTRIDGE_SCANNER_BIN" "$mount_point"
fi
