#!/usr/bin/env bash
# chimera-usb-media-handler.sh
# Trigger a ChimeraOS remote launch when a USB drive with launch metadata is inserted.
set -euo pipefail

log() { logger -t chimera-usb-media-handler "$*"; }
fatal() { log "error: $*"; echo "chimera-usb-media-handler: $*" >&2; exit 1; }

device_arg="${1:-}"
[ -n "$device_arg" ] || fatal "usage: $0 <device>"

ENV_FILE="/etc/chimera-usb-media-handler.env"
[ -f "$ENV_FILE" ] && . "$ENV_FILE"

CHIMERA_REMOTE_HOST="${CHIMERA_REMOTE_HOST:-chimeraos.local}"
CHIMERA_REMOTE_PORT="${CHIMERA_REMOTE_PORT:-8844}"
CHIMERA_REMOTE_SCHEME="${CHIMERA_REMOTE_SCHEME:-http}"
CHIMERA_REMOTE_TIMEOUT="${CHIMERA_REMOTE_TIMEOUT:-3}"
AUTO_MOUNT="${AUTO_MOUNT:-1}"
CARTRIDGE_USER="${CARTRIDGE_USER:-${USER:-root}}"
MOUNT_BASE="${MOUNT_BASE:-/run/media/${CARTRIDGE_USER}}"
STEAM_APPID_POLL_ATTEMPTS="${STEAM_APPID_POLL_ATTEMPTS:-5}"
STEAM_APPID_POLL_INTERVAL="${STEAM_APPID_POLL_INTERVAL:-1}"
# Ensure HOME is set (systemd units may not provide it)
if [ -z "${HOME:-}" ]; then
  if [ "$CARTRIDGE_USER" = "root" ]; then
    HOME="/root"
  else
    HOME="/home/${CARTRIDGE_USER}"
  fi
fi
# Create array of remote target files (can be overridden via env)
if [ -z "${REMOTE_TARGET_FILES:-}" ]; then
  REMOTE_TARGET_FILES=("chimera-remote.url" "chimera-remote.txt")
else
  # If set as string from env, convert to array by word splitting
  read -ra REMOTE_TARGET_FILES <<< "$REMOTE_TARGET_FILES"
fi
SEEK_CARTRIDGE_YAML="${SEEK_CARTRIDGE_YAML:-1}"

dev_name="${device_arg#/dev/}"
dev_path="/dev/${dev_name}"
[ -b "$dev_path" ] || fatal "device not present: $dev_path"

find_existing_mount() {
  local mounts
  mapfile -t mounts < <(findmnt -nr -o TARGET -- "$dev_path" 2>/dev/null || true)

  if [ "${#mounts[@]}" -eq 0 ]; then
    return 0
  fi

  # If multiple mounts exist, try to find one with cartridge files
  if [ "${#mounts[@]}" -gt 1 ]; then
    log "find_existing_mount: found ${#mounts[@]} mount points for $dev_path"
    for mount in "${mounts[@]}"; do
      mount="$(decode_escaped_string "$mount")"
      log "find_existing_mount: checking mount: $mount"

      # Check if this mount has any cartridge markers
      for name in "${REMOTE_TARGET_FILES[@]}"; do
        if [ -f "$mount/$name" ] || [ -f "$mount/._$name" ]; then
          log "find_existing_mount: found remote file at $mount"
          echo "$mount"
          return 0
        fi
      done

      # Check for cartridge.yaml
      if [ "$SEEK_CARTRIDGE_YAML" = "1" ]; then
        if find "$mount" -maxdepth 2 -name "cartridge.yaml" -print -quit 2>/dev/null | grep -q .; then
          log "find_existing_mount: found cartridge.yaml at $mount"
          echo "$mount"
          return 0
        fi
      fi
    done

    # No cartridge files found, return first mount
    log "find_existing_mount: no cartridge files found, using first mount: ${mounts[0]}"
  fi

  local result="${mounts[0]}"
  result="$(decode_escaped_string "$result")"
  log "find_existing_mount: found mount at: $result"
  log "find_existing_mount: raw bytes: $(echo -n "$result" | od -An -tx1 | tr -d '\n')"
  echo "$result"
}

mount_device() {
  [ "$AUTO_MOUNT" = "1" ] || return 1

  fs_type="$(blkid -o value -s TYPE "$dev_path" 2>/dev/null || true)"
  label="$(blkid -o value -s LABEL "$dev_path" 2>/dev/null || true)"
  label="${label:-chimera}"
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

  if command -v udisksctl >/dev/null 2>&1; then
    if mp="$(udisksctl mount -b "$dev_path" 2>/dev/null | awk '{print $NF}' | tr -d '.')" && [ -n "$mp" ]; then
      echo "$mp"
      return 0
    fi
  fi

  return 1
}

read_appledouble_data() {
  local path="$1"
  python3 - "$path" <<'PYEOF' 2>/dev/null
import sys
import struct

path = sys.argv[1]
try:
    with open(path, 'rb') as f:
        # Read AppleDouble header
        magic = f.read(4)
        if magic != b'\x00\x05\x16\x07':
            sys.exit(1)  # Not a valid AppleDouble file

        version = struct.unpack('>I', f.read(4))[0]
        f.read(16)  # Skip filler
        num_entries = struct.unpack('>H', f.read(2))[0]

        # Read entry descriptors to find data fork (entry ID 1)
        data_fork_offset = None
        data_fork_length = None

        for _ in range(num_entries):
            entry_id = struct.unpack('>I', f.read(4))[0]
            entry_offset = struct.unpack('>I', f.read(4))[0]
            entry_length = struct.unpack('>I', f.read(4))[0]

            if entry_id == 1:  # Data fork
                data_fork_offset = entry_offset
                data_fork_length = entry_length
                break

        if data_fork_offset and data_fork_length > 0:
            f.seek(data_fork_offset)
            data = f.read(data_fork_length)
            # Decode and print first non-empty line
            text = data.decode('utf-8', errors='ignore')
            for line in text.split('\n'):
                line = line.strip()
                if line and not line.startswith('#'):
                    print(line)
                    break
except Exception:
    sys.exit(1)
PYEOF
}

read_target_file() {
  local path="$1"

  # Check if this is a macOS AppleDouble sidecar file (._filename)
  if [[ "$(basename "$path")" == ._* ]]; then
    # Parse AppleDouble format to extract data fork
    if command -v python3 >/dev/null 2>&1; then
      result="$(read_appledouble_data "$path")"
      if [ -n "$result" ]; then
        echo "$result"
        return 0
      fi
    fi
    # If Python parsing fails, the file might not have actual content
    return 1
  else
    # Regular text file
    sed -n 's/^[[:space:]]*//;s/[[:space:]]*$//;/^#/d;/^$/d;p;q' "$path" 2>/dev/null
  fi
}

extract_appid_from_yaml() {
  local yaml_path="$1"
  python3 - "$yaml_path" <<'PY' 2>/dev/null
import sys, re
path = sys.argv[1]
platform = None
appid = None
with open(path, encoding="utf-8", errors="ignore") as fh:
    for line in fh:
        if platform is None:
            m = re.search(r'platform:\s*["\']?([A-Za-z0-9_-]+)', line)
            if m:
                platform = m.group(1).lower()
        if appid is None:
            m = re.search(r'appid:\s*([0-9]+)', line)
            if m:
                appid = m.group(1)
        if platform and appid:
            break
if platform == "steam" and appid:
    print(appid)
PY
}

# Decode common escape sequences (e.g., \x20) that may appear in mount paths or labels
decode_escaped_string() {
  local input="$1"
  local prev=""
  local decoded="$input"

  # Run decode at least once; loop in case the string was double-escaped
  while [[ "$decoded" == *\\x* || "$decoded" == *\\0* ]]; do
    prev="$decoded"
    decoded="$(printf '%b' "$decoded" 2>/dev/null || echo "$decoded")"
    if [ "$decoded" = "$prev" ]; then
      break
    fi
  done

  echo "$decoded"
}

# Cache cartridge.yaml and on-remove actions for cleanup on device removal
cache_cartridge_files() {
  local mount_point="$1"
  local yaml_path="$2"
  local dev_path="${3:-}"  # NEW: Device path for UUID extraction (optional)

  [ -f "$yaml_path" ] || return 0

  # Sanitize mount point for cache filename (same logic as Rust code and cartridge-removed.sh)
  local sanitized
  sanitized="$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')"

  # NEW: Capture device UUID and serial for verification on removal
  local device_uuid=""
  if [ -n "$dev_path" ] && [ -b "$dev_path" ]; then
    # Try filesystem UUID first
    device_uuid="$(blkid -s UUID -o value "$dev_path" 2>/dev/null || true)"

    # If no filesystem UUID, try partition UUID
    if [ -z "$device_uuid" ]; then
      device_uuid="$(blkid -s PARTUUID -o value "$dev_path" 2>/dev/null || true)"
    fi

    # If still no UUID, use device path as fallback
    if [ -z "$device_uuid" ]; then
      device_uuid="$(basename "$dev_path")"
    fi

    # Get device serial number for unique identification
    local serial
    serial="$(udevadm info --query=property --name="$dev_path" 2>/dev/null | grep -E "^ID_SERIAL=" | cut -d= -f2 || echo "UNKNOWN")"

    # Sanitize serial to prevent special characters from breaking parsing
    serial="${serial:-UNKNOWN}"

    # Combine UUID and serial number for unique device identifier
    # Only if we have a valid UUID (not empty or just whitespace)
    if [ -n "$device_uuid" ] && [ "$device_uuid" != "." ]; then
      device_uuid="${device_uuid}::${serial}"
      log "Captured device identifier (UUID::Serial): $device_uuid for mount $mount_point"
    else
      device_uuid=""
      log "Warning: Could not determine valid device UUID for $dev_path"
    fi
  else
    log "Warning: No device path provided for UUID extraction"
  fi

  # Determine cache directories (same order as scanner)
  local cache_dirs=()
  local uid
  uid="$(id -u 2>/dev/null || echo 0)"

  if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    cache_dirs+=("$XDG_RUNTIME_DIR/cartridge-launcher")
  else
    cache_dirs+=("/run/user/$uid/cartridge-launcher")
  fi
  cache_dirs+=("/tmp/cartridge-launcher" "/run/cartridge-launcher")

  local cached_any=0

  for cache_dir in "${cache_dirs[@]}"; do
    mkdir -p "$cache_dir" 2>/dev/null || continue

    local yaml_cache="$cache_dir/${sanitized}.yaml"
    local meta_cache="$cache_dir/${sanitized}.path"
    local kill_cache="$cache_dir/${sanitized}.kill"
    local cmd_cache="$cache_dir/${sanitized}.rmcmd"
    local device_id_cache="$cache_dir/${sanitized}.device-id"  # NEW

    # Cache the cartridge.yaml content
    if cp "$yaml_path" "$yaml_cache" 2>/dev/null; then
      echo "$yaml_path" > "$meta_cache" 2>/dev/null || true
      cached_any=1
      log "Cached cartridge.yaml to $yaml_cache"

      # NEW: Cache device UUID if available
      if [ -n "$device_uuid" ]; then
        echo "$device_uuid" > "$device_id_cache" 2>/dev/null || true
        log "Cached device ID to $device_id_cache: $device_uuid"
      fi
    fi

    # Parse and cache on-remove actions using simple text parsing
    # This avoids requiring PyYAML to be installed
    if grep -q "^on_remove:" "$yaml_path" 2>/dev/null; then
      # Extract kill_processes section
      awk '
        BEGIN { in_kill=0; in_onremove=0 }
        /^on_remove:/ { in_onremove=1; next }
        in_onremove && /^[^ ]/ && !/^[[:space:]]/ { in_onremove=0 }
        in_onremove && /^[[:space:]]*kill_processes:/ { in_kill=1; next }
        in_onremove && /^[[:space:]]*commands:/ { in_kill=0; next }
        in_kill && /^[[:space:]]*-/ {
          line = $0
          sub(/^[[:space:]]*-[[:space:]]*/, "", line)
          gsub(/"/, "", line)
          if (length(line) > 0) print line
        }
      ' "$yaml_path" > "$kill_cache" 2>/dev/null || true

      # Extract commands section
      awk '
        BEGIN { in_cmd=0; in_onremove=0 }
        /^on_remove:/ { in_onremove=1; next }
        in_onremove && /^[^ ]/ && !/^[[:space:]]/ { in_onremove=0 }
        in_onremove && /^[[:space:]]*commands:/ { in_cmd=1; next }
        in_onremove && /^[[:space:]]*kill_processes:/ { in_cmd=0; next }
        in_cmd && /^[[:space:]]*-/ {
          line = $0
          sub(/^[[:space:]]*-[[:space:]]*/, "", line)
          gsub(/"/, "", line)
          if (length(line) > 0) print line
        }
      ' "$yaml_path" > "$cmd_cache" 2>/dev/null || true
    fi

    if [ -f "$kill_cache" ] || [ -f "$cmd_cache" ]; then
      cached_any=1
      log "Cached on-remove actions to $cache_dir"
    fi
  done

  if [ "$cached_any" -eq 1 ]; then
    log "Cached cartridge removal data for mount $mount_point (sanitized: $sanitized)"
  fi

  return 0
}

find_launch_target() {
  local mount_point="$1"
  log "find_launch_target: searching in $mount_point"
  log "find_launch_target: REMOTE_TARGET_FILES has ${#REMOTE_TARGET_FILES[@]} elements"
  log "find_launch_target: mount_point raw bytes: $(echo -n "$mount_point" | od -An -tx1 | tr -d '\n')"

  local found_remote_file=""
  for name in "${REMOTE_TARGET_FILES[@]}"; do
    # Skip macOS sidecar files in the main loop - we'll check them as fallbacks
    if [[ "$name" == ._* ]]; then
      continue
    fi

    local candidate="$mount_point/$name"
    log "find_launch_target: checking [$name] at path: $candidate"
    log "find_launch_target: candidate raw bytes: $(echo -n "$candidate" | od -An -tx1 | tr -d '\n')"
    log "find_launch_target: ls output: $(ls -la "$mount_point" 2>&1 | head -5 || echo 'ls failed')"
    if [ -f "$candidate" ]; then
      found_remote_file="$candidate"
      log "find_launch_target: file exists, reading contents"
      if target="$(read_target_file "$candidate")" && [ -n "$target" ]; then
        log "find_launch_target: found target: $target"
        echo "$target"
        return 0
      else
        log "find_launch_target: file exists but read_target_file returned empty"
        # Try macOS sidecar file as fallback
        local sidecar="$mount_point/._$name"
        if [ -f "$sidecar" ]; then
          log "find_launch_target: trying macOS sidecar file: $sidecar"
          log "find_launch_target: sidecar file size: $(stat -c%s "$sidecar" 2>/dev/null || stat -f%z "$sidecar" 2>/dev/null || echo 'unknown')"
          if target="$(read_target_file "$sidecar")" && [ -n "$target" ]; then
            log "find_launch_target: found target in sidecar: $target"
            echo "$target"
            return 0
          else
            log "find_launch_target: sidecar file exists but no data fork content found (file may have been created but never had content added)"
          fi
        fi
      fi
    else
      log "find_launch_target: file does not exist (test -f failed)"
      log "find_launch_target: stat output: $(stat "$candidate" 2>&1 || echo 'stat failed')"
    fi
  done

  # If we found a remote file but couldn't read it, don't fall back to cartridge.yaml
  if [ -n "$found_remote_file" ]; then
    log "find_launch_target: remote file exists at $found_remote_file but is empty or invalid"
    return 1
  fi

  if [ "$SEEK_CARTRIDGE_YAML" = "1" ]; then
    local yaml_path
    yaml_path=$(find "$mount_point" -maxdepth 2 -name "cartridge.yaml" -print -quit 2>/dev/null || true)
    if [ -n "$yaml_path" ]; then
      if target="$(extract_appid_from_yaml "$yaml_path")" && [ -n "$target" ]; then
        echo "$target"
        return 0
      fi
    fi
  fi

  return 1
}

build_launch_url() {
  local target="$1"
  if [[ "$target" =~ :// ]]; then
    echo "$target"
  else
    echo "${CHIMERA_REMOTE_SCHEME}://${CHIMERA_REMOTE_HOST}:${CHIMERA_REMOTE_PORT}/launch/${target}"
  fi
}

# Query ChimeraOS for currently running app via registry.vdf
get_running_appid_from_registry() {
  local registry_file="$HOME/.steam/registry.vdf"

  # Check common alternate locations
  if [ ! -f "$registry_file" ]; then
    registry_file="/home/$(whoami)/.steam/registry.vdf"
  fi
  if [ ! -f "$registry_file" ]; then
    registry_file="/home/gamer/.steam/registry.vdf"
  fi

  if [ ! -f "$registry_file" ]; then
    return 1
  fi

  # Parse VDF to find RunningAppID
  grep -A 1 '"RunningAppID"' "$registry_file" 2>/dev/null | \
    grep -oP '"\K[0-9]+(?=")' | head -1 || true
}

# Track Steam app ID for cartridge removal
track_steam_appid() {
  local mount_point="$1"
  local target="$2"
  local appid=""
  local is_session_id=0

  # Check if target is a numeric Steam app ID (but not too large to be a session ID)
  if [[ "$target" =~ ^[0-9]+$ ]] && [ "${#target}" -le 8 ]; then
    appid="$target"
  # Check if target is a Steam URL and extract app ID
  elif [[ "$target" =~ store\.steampowered\.com/app/([0-9]+) ]]; then
    appid="${BASH_REMATCH[1]}"
    log "Extracted Steam app ID $appid from Steam Store URL"
  elif [[ "$target" =~ steam://rungameid/([0-9]+) ]]; then
    appid="${BASH_REMATCH[1]}"
    log "Extracted Steam app ID $appid from steam:// URL"
  # Check if target is a Chimera launch URL with a Steam app ID
  elif [[ "$target" =~ /launch/([0-9]{1,8})([?&]|$) ]]; then
    appid="${BASH_REMATCH[1]}"
    log "Extracted Steam app ID $appid from Chimera launch URL"
  elif [[ "$target" =~ /launch/([0-9]{9,})([?&]|$) ]]; then
    # Likely a session ID; we need to detect the running app separately
    is_session_id=1
    log "Launch target looks like a session ID (${BASH_REMATCH[1]}), will poll Steam registry for app ID"
  elif [[ "$target" =~ ^[0-9]{9,}$ ]]; then
    is_session_id=1
    log "Numeric launch target looks like a session ID ($target), will poll Steam registry for app ID"
  fi

  # If we couldn't extract an app ID from the target, try checking what's actually running
  if [ -z "$appid" ]; then
    log "Could not extract app ID from target '$target', checking Steam registry..."

    # Poll the registry a few times to give the game time to start (helps with session IDs)
    local attempt=1
    while [ "$attempt" -le "$STEAM_APPID_POLL_ATTEMPTS" ]; do
      # Wait a moment before the first check to allow startup
      if [ "$attempt" -gt 1 ] || [ "$is_session_id" -eq 1 ]; then
        sleep "$STEAM_APPID_POLL_INTERVAL"
      fi

      appid="$(get_running_appid_from_registry)"
      if [ -n "$appid" ]; then
        log "Detected running Steam app ID $appid from registry.vdf (attempt $attempt/$STEAM_APPID_POLL_ATTEMPTS)"
        break
      fi

      log "Registry check attempt $attempt/$STEAM_APPID_POLL_ATTEMPTS did not find an app ID"
      attempt=$((attempt + 1))
    done

    if [ -z "$appid" ]; then
      log "warn: Could not determine Steam app ID from target or registry after polling"
      return 0
    fi
  fi

  # Track the app ID if we found one
  if [ -n "$appid" ]; then
    local app_track_dir="/run/user/$(id -u)/cartridge-launcher"
    mkdir -p "$app_track_dir" 2>/dev/null || true

    local track_file="$app_track_dir/$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g').appid"
    echo "$appid" > "$track_file" 2>/dev/null || true

    if [ -f "$track_file" ]; then
      log "Tracked Steam app ID $appid for mount point $mount_point"
    else
      log "warn: Failed to track Steam app ID to $track_file"
    fi
  fi

  return 0
}

mounted_here=0
mount_point="$(find_existing_mount)"
if [ -z "$mount_point" ]; then
  mount_point="$(mount_device || true)"
  mounted_here=1
fi

[ -n "$mount_point" ] && mount_point="$(decode_escaped_string "$mount_point")"

[ -n "$mount_point" ] || fatal "no mount available for $dev_path (auto-mount=$AUTO_MOUNT)"
log "device $dev_path mounted at: $mount_point"
log "mount_point length: ${#mount_point}, raw bytes: $(echo -n "$mount_point" | od -An -tx1 | tr -d '\n')"

# Check if any remote file exists first to provide better error messages
found_empty_remote=""
for name in "${REMOTE_TARGET_FILES[@]}"; do
  # Skip sidecar files for error reporting
  if [[ "$name" == ._* ]]; then
    continue
  fi
  if [ -f "$mount_point/$name" ]; then
    found_empty_remote="$name"
    break
  fi
done

# Cache cartridge.yaml if it exists (for cleanup on removal)
yaml_path=$(find "$mount_point" -maxdepth 2 -name "cartridge.yaml" -print -quit 2>/dev/null || true)
if [ -n "$yaml_path" ]; then
  cache_cartridge_files "$mount_point" "$yaml_path" "$dev_path"
fi

launch_target="$(find_launch_target "$mount_point" || true)"
if [ -z "$launch_target" ]; then
  if [ -n "$found_empty_remote" ]; then
    # Check if there's a sidecar file too
    sidecar="$mount_point/._$found_empty_remote"
    if [ -f "$sidecar" ]; then
      fatal "$found_empty_remote exists but is empty (macOS sidecar ._$found_empty_remote also checked) - please add a valid URL or Steam app ID to the file"
    else
      fatal "$found_empty_remote exists but is empty or contains only comments/whitespace - please add a valid URL or Steam app ID"
    fi
  else
    fatal "no launch metadata found (looked for: ${REMOTE_TARGET_FILES[*]} or cartridge.yaml)"
  fi
fi

launch_url="$(build_launch_url "$launch_target")"
log "sending ChimeraOS remote launch request to $launch_url from $mount_point"
log "original launch target: $launch_target"

# Capture full response including redirects and headers
response_file="/tmp/chimera_response_$$"
status="$(curl -sS -L -D "$response_file" -o /dev/null -w "%{http_code}" --max-time "$CHIMERA_REMOTE_TIMEOUT" "$launch_url" || echo "000")"

# Log response headers for debugging
if [ -f "$response_file" ]; then
  log "ChimeraOS response headers:"
  while IFS= read -r line; do
    log "  $line"
  done < "$response_file"
  rm -f "$response_file"
fi

if [[ "$status" =~ ^2 ]] || [[ "$status" =~ ^3 ]]; then
  log "launch request succeeded with status $status"

  # Track the app ID for automatic cleanup on cartridge removal
  track_steam_appid "$mount_point" "$launch_target"
else
  fatal "remote launch request failed (status=$status, url=$launch_url)"
fi

if [ "$mounted_here" -eq 1 ]; then
  umount "$mount_point" 2>/dev/null || log "warn: failed to unmount $mount_point"
fi
