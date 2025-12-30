#!/usr/bin/env bash
# cartridge-removed.sh
# Called by udev when a USB device is removed
# Notifies the DBus service that a cartridge was removed

set -euo pipefail
shopt -s nullglob

LOG_FILE="/tmp/cartridge-removed.log"
log() {
    # Try logger first, but don't fail if it doesn't work
    logger -t cartridge-removed "$*" 2>/dev/null || true
    # Always write to local log file as backup
    printf '%s [%s] %s\n' "$(date -Is)" "$$" "$*" >> "$LOG_FILE" 2>/dev/null || true
    # Also echo to stderr in case we're being run interactively
    echo "[cartridge-removed] $*" >&2 || true
}

# Source environment configuration if available
if [ -f /etc/cartridge-launcher/env ]; then
    # shellcheck disable=SC1091
    . /etc/cartridge-launcher/env
fi

# Decode common escape sequences (e.g., \x20) that may come from udev/env vars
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

# Resolve a /dev path to UUID::Serial (serial often unknown during removal)
devpath_to_uuid_serial() {
    local devpath="$1"
    [ -n "$devpath" ] || return 1
    if [ ! -b "$devpath" ]; then
        return 1
    fi

    local uuid=""
    uuid="$(blkid -s UUID -o value "$devpath" 2>/dev/null || true)"
    if [ -z "$uuid" ]; then
        uuid="$(blkid -s PARTUUID -o value "$devpath" 2>/dev/null || true)"
    fi

    if [ -z "$uuid" ]; then
        return 1
    fi

    echo "${uuid}::UNKNOWN"
    return 0
}

# Check if a mount contains cartridge markers (cartridge.yaml or remote files)
mount_has_cartridge_marker() {
    local mount_path="$1"
    [ -d "$mount_path" ] || return 1

    # Look for cartridge.yaml up to depth 2 (aligns with scanner behavior)
    if find "$mount_path" -maxdepth 2 -name "cartridge.yaml" -print -quit 2>/dev/null | grep -q .; then
        echo "$mount_path"
        return 0
    fi

    # Look for remote launch files (and macOS sidecars)
    for name in "${REMOTE_TARGET_FILES[@]}"; do
        if [ -f "$mount_path/$name" ] || [ -f "$mount_path/._$name" ]; then
            echo "$mount_path"
            return 0
        fi
    done

    return 1
}

# Scan all mounts under /run/media/* for cartridge markers
any_cartridge_markers_present() {
    local found_mount=""
    while IFS= read -r tgt; do
        # Limit to user media mounts to avoid system mounts
        if [[ "$tgt" != /run/media/*/* ]]; then
            continue
        fi
        if found_mount="$(mount_has_cartridge_marker "$tgt")"; then
            MARKER_MOUNT_FOUND="$found_mount"
            return 0
        fi
    done < <(findmnt -rn -o TARGET 2>/dev/null || true)

    MARKER_MOUNT_FOUND=""
    return 1
}

# Log script invocation immediately (before any other processing)
logger -t cartridge-removed "=== SCRIPT STARTED ===" 2>/dev/null || true
printf '%s [%s] %s\n' "$(date -Is)" "$$" "=== SCRIPT STARTED ===" >> "/tmp/cartridge-removed.log" 2>/dev/null || true

ARG1="${1:-}"
ARG2="${2:-}"
ARG3="${3:-}"  # NEW: ID_FS_UUID from udev
ARG4="${4:-}"  # NEW: ID_PART_ENTRY_UUID from udev
REMOVED_DEV_PATH="$ARG1"

# Log raw arguments immediately
logger -t cartridge-removed "raw args: arg1='$ARG1' arg2='$ARG2' arg3='$ARG3' arg4='$ARG4'" 2>/dev/null || true
printf '%s [%s] %s\n' "$(date -Is)" "$$" "raw args: arg1='$ARG1' arg2='$ARG2' arg3='$ARG3' arg4='$ARG4'" >> "/tmp/cartridge-removed.log" 2>/dev/null || true

# Build PID_BASENAMES array with proper cache directory locations
# This must match where the Rust launcher creates cache files
PID_BASENAMES=()
if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    PID_BASENAMES+=("$XDG_RUNTIME_DIR/cartridge-launcher")
fi
# Expand glob pattern for /run/user/*/cartridge-launcher
for dir in /run/user/*/cartridge-launcher; do
    if [ -d "$dir" ]; then
        PID_BASENAMES+=("$dir")
    fi
done
PID_BASENAMES+=("/tmp/cartridge-launcher")
PID_BASENAMES+=("/run/cartridge-launcher")
MOUNT_POINT=""
PID_NAME=""
SANITIZED=""
SHOULD_KILL_MGBA=0
CACHED_YAML=""
CACHED_META=""
DBUS_YAML_PATH=""
YAML_CONTENT_PATH=""
KILL_PATTERNS_FILE=""
REMOVE_COMMANDS_FILE=""
BASES_FOUND=()
REMOVED_DEVICE_UUID=""  # NEW: UUID of the device being removed
CACHED_DEVICE_UUID=""   # NEW: UUID of the active cartridge (legacy single value)
declare -a CACHED_DEVICE_UUIDS=()  # NEW: list of cached UUIDs (handles legacy multi-line files)
VERIFICATION_DELAY="${CARTRIDGE_REMOVAL_DELAY:-2}"  # NEW: Delay before killing (default 2 seconds)
REMOTE_TARGET_FILES=(${REMOTE_TARGET_FILES:-chimera-remote.url chimera-remote.txt})
MARKER_MOUNT_FOUND=""
CACHE_BASENAME="cartridge"
SINGLE_CART_MODE=1

# Directory to store app ID tracking files (allow override for testing)
APP_TRACK_DIR="${CARTRIDGE_APP_TRACK_DIR:-/run/user/$(id -u)/cartridge-launcher}"
mkdir -p "$APP_TRACK_DIR" 2>/dev/null || true

if [ -z "$ARG1" ]; then
    echo "Usage: $0 <mount_point|device_path> [label_enc]" >&2
    exit 1
fi

# Extract device UUID and serial from udev arguments or blkid
extract_removed_device_uuid() {
    local fs_uuid="$1"
    local part_uuid="$2"
    local devname="$3"

    local uuid=""

    # Prefer filesystem UUID
    if [ -n "$fs_uuid" ]; then
        uuid="$fs_uuid"
    # Try partition UUID
    elif [ -n "$part_uuid" ]; then
        uuid="$part_uuid"
    # Fallback: try to get UUID from devname using blkid (if device still exists)
    elif [ -n "$devname" ] && [ -b "$devname" ]; then
        uuid="$(blkid -s UUID -o value "$devname" 2>/dev/null || true)"
        if [ -z "$uuid" ]; then
            uuid="$(blkid -s PARTUUID -o value "$devname" 2>/dev/null || true)"
        fi
    fi

    # If no UUID found, cannot proceed
    if [ -z "$uuid" ]; then
        echo ""
        return 1
    fi

    # Get device serial number for unique identification
    local serial="UNKNOWN"
    if [ -n "$devname" ] && [ -b "$devname" ]; then
        serial="$(udevadm info --query=property --name="$devname" 2>/dev/null | grep -E "^ID_SERIAL=" | cut -d= -f2 || echo "UNKNOWN")"
    fi

    # Sanitize serial to prevent empty or problematic values
    serial="${serial:-UNKNOWN}"

    # Combine UUID and serial number for unique device identifier
    # Validate that UUID is not empty or just whitespace
    if [ -n "$uuid" ] && [ "${uuid//[[:space:]]/}" != "" ]; then
        echo "${uuid}::${serial}"
        return 0
    else
        # UUID is invalid
        echo ""
        return 1
    fi
}

# Resolve mount point from the provided argument(s)
resolve_mount_point() {
    local arg="$1"
    local label_enc="$2"

    # If the argument is an encoded path, try decoding it first
    local decoded_arg
    decoded_arg="$(decode_escaped_string "$arg")"

    # If arg is an existing directory, use it directly
    if [ -d "$arg" ]; then
        echo "$arg"
        return 0
    fi
    if [ -n "$decoded_arg" ] && [ "$decoded_arg" != "$arg" ] && [ -d "$decoded_arg" ]; then
        echo "$decoded_arg"
        return 0
    fi

    # If arg looks like a block device, try to find its mount
    if [[ "$arg" == /dev/* ]]; then
        if mp="$(findmnt -nr -o TARGET -- "$arg" 2>/dev/null | head -1)"; then
            if [ -n "$mp" ]; then
                # Unescape any encoded sequences that findmnt might have added
                mp="$(decode_escaped_string "$mp")"
                echo "$mp"
                return 0
            fi
        fi
    fi

    # If we have an encoded label, decode and reconstruct the mount point
    # Note: The directory may not exist if the device is already unmounted,
    # but we still need to construct the correct path for cache lookup
    if [ -n "$label_enc" ]; then
        # Decode ID_FS_LABEL_ENC (handles \x20 for spaces)
        decoded_label="$(decode_escaped_string "$label_enc")"

        # First, try to find the mount point if it still exists
        for base in /run/media/* /run/media; do
            if [ -d "$base" ]; then
                if [ -d "$base/$decoded_label" ]; then
                    echo "$base/$decoded_label"
                    return 0
                fi
            fi
        done

        # Even if the directory doesn't exist (device already unmounted),
        # reconstruct the expected mount point path for cache lookup
        # Try to determine the username from common mount bases
        for user_dir in /run/media/*; do
            if [ -d "$user_dir" ]; then
                username="$(basename "$user_dir")"
                expected_mount="/run/media/$username/$decoded_label"
                log "Device already unmounted; reconstructing mount point: $expected_mount"
                echo "$expected_mount"
                return 0
            fi
        done

        # Fallback: try common usernames
        for username in gamer root "${USER:-}" "${SUDO_USER:-}"; do
            if [ -z "$username" ]; then
                continue
            fi
            if [ -d "/run/media/$username" ]; then
                expected_mount="/run/media/$username/$decoded_label"
                log "Reconstructing mount point using username '$username': $expected_mount"
                echo "$expected_mount"
                return 0
            fi
        done
    fi

    echo ""
    return 1
}

log "Resolving mount point from arg1='$ARG1' arg2='$ARG2'"
MOUNT_POINT="$(resolve_mount_point "$ARG1" "$ARG2" || true)"
log "Mount point resolution result: '$MOUNT_POINT'"

MOUNT_POINT="$(decode_escaped_string "$MOUNT_POINT")"
log "Mount point after decoding: '$MOUNT_POINT'"

if [ -z "$MOUNT_POINT" ]; then
    log "ERROR: could not resolve mount point from arg='$ARG1' label_enc='$ARG2'"
    log "Exiting early - no mount point resolved"
    exit 0
fi

log "Mount point resolved successfully: $MOUNT_POINT"

SANITIZED="$CACHE_BASENAME"
PID_NAME="${SANITIZED}.pid"
ORPHAN_SENTINEL="$APP_TRACK_DIR/${SANITIZED}.orphan"

# Entry log for observability
log "script invoked for mount: $MOUNT_POINT (arg='$ARG1', label_enc='$ARG2')"

# Log for debugging
log "USB device removed from: $MOUNT_POINT"

# NEW: Extract UUID of the device that was removed
REMOVED_DEVICE_UUID="$(extract_removed_device_uuid "$ARG3" "$ARG4" "$ARG1" || true)"
if [ -n "$REMOVED_DEVICE_UUID" ]; then
    log "Removed device UUID: $REMOVED_DEVICE_UUID"
else
    log "Warning: Could not determine UUID of removed device"
fi

# Check for cached cartridge.yaml and metadata
for base in "${PID_BASENAMES[@]}"; do
    candidate="$base/${SANITIZED}.yaml"
    if [ -f "$candidate" ]; then
        CACHED_YAML="$candidate"
        meta_candidate="$base/${SANITIZED}.path"
        if [ -f "$meta_candidate" ]; then
            CACHED_META="$meta_candidate"
        fi
        # NEW: Load cached device UUID
        device_id_candidate="$base/${SANITIZED}.device-id"
        if [ -f "$device_id_candidate" ]; then
            # Read all non-empty lines, trimming whitespace; keep both legacy single-value and any newer multi-value cases
            while IFS= read -r line; do
                trimmed="${line#"${line%%[![:space:]]*}"}"
                trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
                if [ -n "$trimmed" ]; then
                    CACHED_DEVICE_UUIDS+=("$trimmed")
                    # If this looks like a device path, try to resolve its UUID now (while device may still exist)
                    if [[ "$trimmed" == /dev/* ]]; then
                        if resolved="$(devpath_to_uuid_serial "$trimmed")"; then
                            CACHED_DEVICE_UUIDS+=("$resolved")
                        fi
                    fi
                fi
            done < "$device_id_candidate"

            if [ "${#CACHED_DEVICE_UUIDS[@]}" -gt 0 ]; then
                CACHED_DEVICE_UUID="${CACHED_DEVICE_UUIDS[-1]}"
                log "Cached device UUIDs: ${CACHED_DEVICE_UUIDS[*]}"
            else
                log "Warning: Cached device UUID file exists but contains invalid data"
                CACHED_DEVICE_UUID=""
            fi
        fi
        log "Found cached cartridge.yaml: $candidate (meta: ${CACHED_META:-none})"
        break
    fi
done

# Check for cached removal patterns/commands
log "Searching for cache files in directories: ${PID_BASENAMES[*]}"
log "Looking for cache files with sanitized name: ${SANITIZED}"
for base in "${PID_BASENAMES[@]}"; do
    if [ ! -d "$base" ]; then
        log "Cache directory does not exist: $base"
        continue
    fi
    log "Checking cache directory: $base"
    
    kill_file="$base/${SANITIZED}.kill"
    cmd_file="$base/${SANITIZED}.rmcmd"
    
    if [ -z "$KILL_PATTERNS_FILE" ] && [ -f "$kill_file" ]; then
        KILL_PATTERNS_FILE="$kill_file"
        log "Found kill patterns file: $KILL_PATTERNS_FILE"
    elif [ -f "$kill_file" ]; then
        log "Kill patterns file exists but already found: $kill_file"
    else
        log "Kill patterns file not found: $kill_file"
    fi
    
    if [ -z "$REMOVE_COMMANDS_FILE" ] && [ -f "$cmd_file" ]; then
        REMOVE_COMMANDS_FILE="$cmd_file"
        log "Found remove commands file: $REMOVE_COMMANDS_FILE"
    elif [ -f "$cmd_file" ]; then
        log "Remove commands file exists but already found: $cmd_file"
    else
        log "Remove commands file not found: $cmd_file"
    fi
done
if [ -n "$KILL_PATTERNS_FILE" ] || [ -n "$REMOVE_COMMANDS_FILE" ]; then
    log "Found cached removal actions (kill: ${KILL_PATTERNS_FILE:-none}, cmd: ${REMOVE_COMMANDS_FILE:-none})"
else
    log "No cached on-remove actions found for $MOUNT_POINT (sanitized: ${SANITIZED})"
fi

# Function to get running Steam app ID from registry.vdf
get_running_steam_appid() {
    local registry_file="${HOME:-}/.steam/registry.vdf"

    # Also check common alternate locations
    if [ ! -f "$registry_file" ]; then
        registry_file="/home/$(whoami)/.steam/registry.vdf"
    fi
    if [ ! -f "$registry_file" ]; then
        registry_file="/home/gamer/.steam/registry.vdf"
    fi

    if [ ! -f "$registry_file" ]; then
        return 0
    fi

    # Parse VDF to find RunningAppID
    # Look for pattern: "RunningAppID"		"12345"
    grep -A 1 '"RunningAppID"' "$registry_file" 2>/dev/null | \
        grep -oP '"\K[0-9]+(?=")' | head -1 || true
    return 0
}

# Function to stop a Steam game by app ID
stop_steam_game() {
    local appid="$1"
    logger -t cartridge-removed "Stopping Steam game with appid: $appid"

    # Try using Steam's protocol to stop the game
    if command -v steam >/dev/null 2>&1; then
        steam steam://stop/"$appid" 2>/dev/null || true
    fi

    # Also try killing the process directly by finding it
    # Steam games often run with the app ID in their command line
    pkill -f "SteamAppId.*$appid" 2>/dev/null || true
    pkill -f "appid.*$appid" 2>/dev/null || true

    # For Proton games, look for the reaper process
    pkill -f "reaper.*$appid" 2>/dev/null || true
}

# Function to get the app ID that was launched from this cartridge
get_cartridge_appid() {
    local mount_point="$1"
    local _unused="$mount_point"
    local track_file="$APP_TRACK_DIR/${CACHE_BASENAME}.appid"

    if [ -f "$track_file" ]; then
        cat "$track_file" 2>/dev/null || true
    fi
    return 0
}

# Function to clean up tracking file
cleanup_cartridge_tracking() {
    local mount_point="$1"
    local _unused="$mount_point"
    local track_file="$APP_TRACK_DIR/${CACHE_BASENAME}.appid"
    rm -f "$track_file" 2>/dev/null || true
}

run_kill_patterns() {
    local file="$1"
    [ -f "$file" ] || return

    log "Executing kill patterns from $file"
    local pattern_count=0
    local killed_count=0
    
    while IFS= read -r pattern; do
        # Skip empty lines or comments
        if [ -z "${pattern// }" ] || [[ "$pattern" =~ ^# ]]; then
            continue
        fi
        
        pattern_count=$((pattern_count + 1))
        log "Processing kill pattern #$pattern_count: '$pattern'"
        
        # Check for matching processes before killing
        log "Running: pgrep -i -f '$pattern'"
        local matching_pids
        matching_pids=$(pgrep -i -f "$pattern" 2>/dev/null || true)
        
        if [ -z "$matching_pids" ]; then
            log "No processes found matching pattern '$pattern'"
            continue
        fi
        
        # Log found processes
        local pid_list
        pid_list=$(echo "$matching_pids" | tr '\n' ' ')
        log "Found processes matching '$pattern': PIDs $pid_list"
        
        # Show process details
        for pid in $matching_pids; do
            if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
                local cmdline
                cmdline=$(ps -p "$pid" -o command= 2>/dev/null | head -c 100 || echo "unknown")
                log "  PID $pid: $cmdline"
            fi
        done
        
        # Attempt graceful kill first
        log "Running: pkill -i -f '$pattern'"
        if pkill -i -f "$pattern" 2>/dev/null; then
            killed_count=$((killed_count + 1))
            log "TERM signal sent successfully for pattern '$pattern'"
        else
            log "No processes to kill for pattern '$pattern' (may have already exited)"
        fi
        
        sleep 0.5
        
        # Force kill if still running
        log "Running: pgrep -i -f '$pattern' (checking for remaining processes)"
        matching_pids=$(pgrep -i -f "$pattern" 2>/dev/null || true)
        if [ -n "$matching_pids" ]; then
            local force_pids
            force_pids=$(echo "$matching_pids" | tr '\n' ' ')
            log "Processes still running, sending KILL signal: PIDs $force_pids"
            log "Running: pkill -9 -i -f '$pattern'"
            pkill -9 -i -f "$pattern" 2>/dev/null || true
        fi
        
        # Verify processes are gone
        sleep 0.2
        log "Running: pgrep -i -f '$pattern' (verification check)"
        if pgrep -i -f "$pattern" >/dev/null 2>&1; then
            local remaining_pids
            remaining_pids=$(pgrep -i -f "$pattern" 2>/dev/null | tr '\n' ' ' || true)
            log "WARNING: processes matching '$pattern' may still be running: PIDs $remaining_pids"
        else
            log "Pattern '$pattern' cleared - all matching processes terminated"
        fi
    done < "$file"
    
    log "Kill patterns execution complete: $pattern_count patterns processed, $killed_count patterns had processes killed"
}

run_remove_commands() {
    local file="$1"
    [ -f "$file" ] || return

    log "Executing removal commands from $file"
    local cmd_count=0
    local success_count=0
    local fail_count=0
    
    while IFS= read -r cmd; do
        if [ -z "${cmd// }" ] || [[ "$cmd" =~ ^# ]]; then
            continue
        fi
        
        cmd_count=$((cmd_count + 1))
        log "Running on-remove command #$cmd_count: $cmd"
        
        if sh -c "$cmd" >/dev/null 2>&1; then
            success_count=$((success_count + 1))
            log "Command #$cmd_count succeeded: $cmd"
        else
            fail_count=$((fail_count + 1))
            log "Command #$cmd_count failed (ignored): $cmd"
        fi
    done < "$file"
    
    log "Removal commands execution complete: $cmd_count commands processed, $success_count succeeded, $fail_count failed"
}

# Kill all mGBA processes (handles multi-window spawns)
kill_all_mgba_instances() {
    if pgrep -i -f 'mgba' >/dev/null 2>&1; then
        log "Killing all mGBA processes"
        pgrep -i -fl 'mgba' 2>/dev/null | while read -r line; do
            log "mGBA proc: $line"
        done || true
        pkill -i -f 'mgba' 2>/dev/null || true
        sleep 1
        pkill -9 -i -f 'mgba' 2>/dev/null || true
        log "mGBA kill sequence complete"
    else
        log "No mGBA processes found to kill"
    fi
}

# ============================================================================
# SAFEGUARD: Timer and Verification Checks
# ============================================================================
# Wait before executing removal logic to allow verification checks
if [ "$VERIFICATION_DELAY" -gt 0 ]; then
    log "Waiting ${VERIFICATION_DELAY} seconds before verification checks..."
    sleep "$VERIFICATION_DELAY"
fi

log "=== Starting verification checks ==="
verification_failed=0
marker_present=0
mount_still_mounted=0

log "Verification check 1: Checking if mount point is still mounted"
log "  Mount point: $MOUNT_POINT"
log "  Mount point exists as directory: $([ -d "$MOUNT_POINT" ] && echo "yes" || echo "no")"
if [ -d "$MOUNT_POINT" ] && mountpoint -q "$MOUNT_POINT" 2>/dev/null; then
    mount_still_mounted=1
    log "  Mount point is still mounted (mountpoint check)"
else
    log "  Mount point is not mounted (mountpoint check)"
fi

# Re-evaluate mount status: if device node is gone or findmnt shows no source, treat as unmounted
if [ "$mount_still_mounted" -eq 1 ]; then
    log "  Re-evaluating mount status..."
    if [ -n "$ARG1" ] && [ ! -b "$ARG1" ]; then
        log "  Device node $ARG1 is gone; treating as unmounted"
        mount_still_mounted=0
    else
        log "  Running: findmnt -nr -o TARGET,SOURCE -- '$MOUNT_POINT'"
        findmnt_output=$(findmnt -nr -o TARGET,SOURCE -- "$MOUNT_POINT" 2>/dev/null || true)
        if [ -z "$findmnt_output" ]; then
            mount_still_mounted=0
            log "  findmnt returned no output; treating as unmounted"
        else
            log "  findmnt output: $findmnt_output"
            echo "$findmnt_output" | while read -r tgt src; do
                if [ -z "$tgt" ] || [ -z "$src" ]; then
                    mount_still_mounted=0
                    log "  findmnt returned empty source for $MOUNT_POINT; treating as unmounted"
                fi
            done
        fi
    fi
fi

log "Verification check 2: Checking for cartridge markers on any mount"
log "  Running: any_cartridge_markers_present"
if any_cartridge_markers_present; then
    marker_present=1
    log "  Cartridge markers still present on mount: $MARKER_MOUNT_FOUND - skipping cleanup"
    rm -f "$ORPHAN_SENTINEL" 2>/dev/null || true
else
    log "  No cartridge markers found on any mount"
fi

# If the target mount is still mounted, do not clean anything
if [ "$mount_still_mounted" -eq 1 ]; then
    log "VERIFICATION FAILED: Mount point still mounted; aborting cleanup to avoid killing active device"
    verification_failed=1
else
    log "  Mount point verification passed: not mounted"
fi

# If any cartridge marker exists anywhere, bail to avoid removing an active cartridge
if [ "$marker_present" -eq 1 ]; then
    log "VERIFICATION FAILED: Cartridge markers present; aborting cleanup to avoid removing active cartridge"
    verification_failed=1
else
    log "  Cartridge marker verification passed: no markers found"
fi

# Orphan detection with two-pass confirmation: if no mounts have markers and target mount is gone
if [ "$verification_failed" -eq 0 ] && [ "$mount_still_mounted" -eq 0 ] && [ "$marker_present" -eq 0 ]; then
    if [ "$SINGLE_CART_MODE" -eq 1 ]; then
        log "Single-cart mode: mount gone and no markers; proceeding with cleanup"
        rm -f "$ORPHAN_SENTINEL" 2>/dev/null || true
    elif [ -n "$REMOVED_DEVICE_UUID" ]; then
        log "Mount gone, no cartridge markers, and removal UUID present; proceeding with cleanup now"
        rm -f "$ORPHAN_SENTINEL" 2>/dev/null || true
    elif [ -f "$ORPHAN_SENTINEL" ]; then
        log "Orphan confirmed on second detection; proceeding with cleanup"
        rm -f "$ORPHAN_SENTINEL" 2>/dev/null || true
    else
        log "Orphan candidate detected (mount gone, no cartridge markers). Marking for next run."
        touch "$ORPHAN_SENTINEL" 2>/dev/null || true
        verification_failed=1
    fi
fi

# VERIFICATION CHECK 3: ROM Path Accessibility
# Check if the ROM file from cartridge.yaml is still accessible
if [ -n "$CACHED_YAML" ] && [ -f "$CACHED_YAML" ]; then
    # Extract ROM path from cached YAML (look for common fields: rom, binary, path)
    rom_path=""

    # Try to extract rom/binary/path fields from YAML using simple grep
    # This avoids requiring a YAML parser
    for field in "rom:" "binary:" "path:" "executable:"; do
        candidate="$(grep -E "^[[:space:]]*${field}" "$CACHED_YAML" 2>/dev/null | head -1 | sed -E "s/^[[:space:]]*${field}[[:space:]]*[\"']?([^\"']+)[\"']?.*/\1/" || true)"
        if [ -n "$candidate" ]; then
            rom_path="$candidate"
            break
        fi
    done

    if [ -n "$rom_path" ]; then
        log "Checking ROM path accessibility: $rom_path"

        # Resolve relative paths against mount point
        if [[ "$rom_path" != /* ]]; then
            rom_path="$MOUNT_POINT/$rom_path"
        fi

        if [ -e "$rom_path" ]; then
            log "SAFEGUARD TRIGGERED: ROM path is still accessible!"
            log "  ROM path: $rom_path"
            log "  The cartridge appears to still be mounted. Aborting kill sequence."
            verification_failed=1
        else
            log "Verification passed: ROM path is not accessible (cartridge removed)"
        fi
    else
        log "Could not extract ROM path from cached YAML - skipping ROM path check"
    fi
fi

# Exit early if verification failed
if [ "$verification_failed" -eq 1 ]; then
    log "=== VERIFICATION CHECKS FAILED ==="
    log "Summary:"
    log "  Mount still mounted: $mount_still_mounted"
    log "  Cartridge markers present: $marker_present"
    log "  Verification failed: $verification_failed"
    log "  Kill patterns file: ${KILL_PATTERNS_FILE:-not found}"
    log "  Remove commands file: ${REMOVE_COMMANDS_FILE:-not found}"
    log "NOT killing processes or cleaning cache"
    log "This was likely a false trigger from an unrelated USB device removal"
    log "=== END VERIFICATION CHECKS ==="
    exit 0
fi

log "=== All verification checks passed ==="
log "Summary:"
log "  Mount still mounted: $mount_still_mounted"
log "  Cartridge markers present: $marker_present"
log "  Verification failed: $verification_failed"
log "Proceeding with cartridge removal"
log "=== END VERIFICATION CHECKS ==="
# ============================================================================

# Kill any running launcher processes tied to this mount
for base in "${PID_BASENAMES[@]}"; do
    pid_file="$base/$PID_NAME"
    if [ -f "$pid_file" ]; then
        log "Found PID file for mount: $pid_file"
        while IFS= read -r pid; do
            if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
                # Track if this cartridge launched mGBA so we can kill all instances
                proc_name="$(ps -p "$pid" -o comm= 2>/dev/null || true)"
                if echo "$proc_name" | grep -qi "mgba"; then
                    SHOULD_KILL_MGBA=1
                    log "PID $pid ($proc_name) looks like mGBA; will trigger global mGBA kill"
                fi

                kill "$pid" 2>/dev/null || true
                log "Killed process $pid for mount $MOUNT_POINT"
            else
                log "PID $pid not running or cannot signal; skipping"
            fi
        done < "$pid_file"
        rm -f "$pid_file"
        log "Removed PID file $pid_file"
    fi
done

# Check if this cartridge launched a Steam game and stop it if still running
cartridge_appid="$(get_cartridge_appid "$MOUNT_POINT")"
if [ -n "$cartridge_appid" ]; then
    log "Cartridge at $MOUNT_POINT launched Steam app: $cartridge_appid"

    # Get currently running Steam app
    running_appid="$(get_running_steam_appid)"

    if [ -n "$running_appid" ] && [ "$running_appid" = "$cartridge_appid" ]; then
        logger -t cartridge-removed "Game $cartridge_appid is still running, stopping it"
        stop_steam_game "$cartridge_appid"
    else
        if [ -n "$running_appid" ]; then
            logger -t cartridge-removed "Different game is running ($running_appid), not stopping"
        else
            logger -t cartridge-removed "No Steam game currently running"
        fi
    fi

    # Clean up tracking file
    cleanup_cartridge_tracking "$MOUNT_POINT"
fi

# Execute optional on-remove actions
log "=== Starting on-remove actions execution ==="
if [ -n "$KILL_PATTERNS_FILE" ]; then
    log "Executing kill patterns from file: $KILL_PATTERNS_FILE"
    run_kill_patterns "$KILL_PATTERNS_FILE"
else
    log "No kill patterns file specified - skipping process kills"
fi

if [ -n "$REMOVE_COMMANDS_FILE" ]; then
    log "Executing removal commands from file: $REMOVE_COMMANDS_FILE"
    run_remove_commands "$REMOVE_COMMANDS_FILE"
else
    log "No removal commands file specified - skipping command execution"
fi
log "=== Completed on-remove actions execution ==="

# Debug: list cache directory contents for troubleshooting
for base in "${PID_BASENAMES[@]}"; do
    for dir in $base; do
        if [ -d "$dir" ]; then
            log "Cache dir $dir contents: $(ls -1 "$dir" 2>/dev/null | tr '\n' ' ')"
        fi
    done
done

# Find cartridge.yaml at this mount point (before it's unmounted)
# This might fail if the device is already unmounted, which is fine
YAML_CONTENT_PATH=$(find "$MOUNT_POINT" -maxdepth 3 -name "cartridge.yaml" -print -quit 2>/dev/null || true)
DBUS_YAML_PATH="$YAML_CONTENT_PATH"

# If not found on mount, fall back to cached copy
if [ -z "$YAML_CONTENT_PATH" ] && [ -n "$CACHED_YAML" ]; then
    YAML_CONTENT_PATH="$CACHED_YAML"
    if [ -n "$CACHED_META" ]; then
        DBUS_YAML_PATH="$(cat "$CACHED_META" 2>/dev/null || true)"
    fi
    DBUS_YAML_PATH="${DBUS_YAML_PATH:-$CACHED_YAML}"
    log "Using cached cartridge.yaml for detection: $CACHED_YAML (dbus path: $DBUS_YAML_PATH)"
fi

if [ -n "$YAML_CONTENT_PATH" ]; then
    log "Found cartridge at: $YAML_CONTENT_PATH"

    # If this cartridge uses mGBA, ensure all mGBA instances are terminated
    if grep -qiE '^[[:space:]]*binary:[[:space:]]*\"?mgba' "$YAML_CONTENT_PATH"; then
        SHOULD_KILL_MGBA=1
        log "YAML indicates mgba binary; marking for global mGBA kill"
    fi

    # Emit removal signal via gdbus
    # Use timeout to avoid hanging if DBus service is not available
    timeout 2s gdbus call --session \
        --dest org.opengamepadui.Cartridge \
        --object-path /org/opengamepadui/Cartridge \
        --method org.opengamepadui.Cartridge.CartridgeRemoved \
        "${DBUS_YAML_PATH:-$YAML_CONTENT_PATH}" "$MOUNT_POINT" 2>&1 | logger -t cartridge-removed || {
        logger -t cartridge-removed "Failed to send removal signal (DBus service may not be running)"
    }
else
    log "No cartridge.yaml found at $MOUNT_POINT and no cached copy available"
fi

# Cleanup cached YAML and meta files
for base in "${PID_BASENAMES[@]}"; do
    rm -f "$base/${SANITIZED}.yaml" "$base/${SANITIZED}.path" "$base/${SANITIZED}.kill" "$base/${SANITIZED}.rmcmd" "$base/${SANITIZED}.device-id"
done
log "Cleaned cached cartridge.yaml artifacts for mount $MOUNT_POINT"

if [ "$SHOULD_KILL_MGBA" -eq 1 ]; then
    kill_all_mgba_instances
else
    log "No mGBA kill requested"
fi

exit 0
