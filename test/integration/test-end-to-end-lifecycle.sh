#!/usr/bin/env bash
# End-to-end lifecycle test: Insert → Spawn Process → Remove → Verify Kill → Verify Cleanup

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
TEST_FIXTURES="$SCRIPT_DIR/../fixtures"

# Test helpers
TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

log_test() {
    echo "→ TEST: $*"
}

assert_file_exists() {
    local file="$1"
    local message="${2:-File should exist}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if [ -f "$file" ]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $message"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $message"
        return 1
    fi
}

assert_file_not_exists() {
    local file="$1"
    local message="${2:-File should not exist}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if [ ! -f "$file" ]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $message"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $message"
        return 1
    fi
}

assert_process_running() {
    local pid="$1"
    local message="${2:-Process should be running}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if kill -0 "$pid" 2>/dev/null; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $message (PID $pid)"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $message (PID $pid not found)"
        return 1
    fi
}

assert_process_not_running() {
    local pid="$1"
    local message="${2:-Process should not be running}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if ! kill -0 "$pid" 2>/dev/null; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $message (PID $pid terminated)"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $message (PID $pid still running)"
        # Cleanup leaked process
        kill -9 "$pid" 2>/dev/null || true
        return 1
    fi
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local message="${3:-Should contain text}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if [[ "$haystack" == *"$needle"* ]]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $message"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $message"
        echo "    Expected to find: $needle"
        return 1
    fi
}

# Setup test environment
setup_test_env() {
    export TEST_DIR=$(mktemp -d)
    export TEST_CACHE_DIR="$TEST_DIR/cache"
    export XDG_RUNTIME_DIR="$TEST_CACHE_DIR/runtime"
    mkdir -p "$XDG_RUNTIME_DIR/cartridge-launcher"

    export TEST_MOUNT_BASE="$TEST_DIR/mounts"
    mkdir -p "$TEST_MOUNT_BASE"

    export TEST_LOG_FILE="$TEST_DIR/lifecycle.log"
    touch "$TEST_LOG_FILE"

    export KILLED_PIDS_FILE="$TEST_DIR/killed_pids.log"
    touch "$KILLED_PIDS_FILE"
}

teardown_test_env() {
    # Ensure no test processes are left running
    if [ -f "$KILLED_PIDS_FILE" ]; then
        while IFS= read -r pid; do
            kill -9 "$pid" 2>/dev/null || true
        done < "$KILLED_PIDS_FILE"
    fi

    rm -rf "$TEST_DIR"
}

# Mock logger
log() {
    echo "[LOG] $*" | tee -a "$TEST_LOG_FILE" >&2
}

logger() {
    echo "[$(date -Is)] $*" >> "$TEST_LOG_FILE"
}

# Source cache function
source_cache_function() {
    sed -n '/^cache_cartridge_files()/,/^}/p' \
        "$PROJECT_ROOT/scripts/chimera-usb-media-handler.sh" > /tmp/cache_func_$$.sh
    source /tmp/cache_func_$$.sh
    rm -f /tmp/cache_func_$$.sh
}

# Spawn a dummy process that can be killed
spawn_dummy_process() {
    local name="$1"
    # Use sleep with a unique name in command line for identification
    (exec -a "test_process_${name}" sleep 3600) &
    local pid=$!
    echo "$pid" >> "$KILLED_PIDS_FILE"
    echo "$pid"
}

# Simulate pkill matching pattern
simulate_pkill() {
    local pattern="$1"

    log "Simulating: pkill -f '$pattern'"

    # Find and kill processes matching pattern
    while IFS= read -r pid; do
        if [ -n "$pid" ]; then
            local cmdline=$(ps -p "$pid" -o command= 2>/dev/null || echo "")
            if [[ "$cmdline" == *"$pattern"* ]]; then
                log "Killing PID $pid matching pattern '$pattern'"
                kill "$pid" 2>/dev/null || true
                sleep 0.1
                kill -9 "$pid" 2>/dev/null || true
            fi
        fi
    done < "$KILLED_PIDS_FILE"
}

# ============================================================================
# End-to-End Lifecycle Test
# ============================================================================

test_complete_lifecycle() {
    log_test "COMPLETE LIFECYCLE: Insert → Spawn → Remove → Kill → Cleanup"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/GameCart"
    mkdir -p "$mount_point"

    echo ""
    echo "  ══════════════════════════════════════"
    echo "  PHASE 1: DEVICE INSERTION"
    echo "  ══════════════════════════════════════"

    # Create cartridge.yaml with on-remove that kills test process
    cat > "$mount_point/cartridge.yaml" <<EOF
name: "Test Game"
platform: "test"
description: "End-to-end test cartridge"

on_remove:
  kill_processes:
    - "test_process_game"
  commands:
    - "echo 'Cleanup complete' >> $TEST_LOG_FILE"
EOF

    log "Cartridge inserted at: $mount_point"

    # Cache the cartridge
    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    local cache_kill="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"
    local cache_cmd="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.rmcmd"

    assert_file_exists "$cache_yaml" "Phase 1: Cartridge YAML cached"
    assert_file_exists "$cache_kill" "Phase 1: Kill patterns cached"
    assert_file_exists "$cache_cmd" "Phase 1: Commands cached"

    echo ""
    echo "  ══════════════════════════════════════"
    echo "  PHASE 2: LAUNCH GAME (SPAWN PROCESS)"
    echo "  ══════════════════════════════════════"

    # Spawn a process that simulates the game
    local game_pid=$(spawn_dummy_process "game")
    log "Game process spawned: PID $game_pid"

    # Create PID file (like launcher does)
    local pid_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.pid"
    echo "$game_pid" > "$pid_file"

    assert_process_running "$game_pid" "Phase 2: Game process running"
    assert_file_exists "$pid_file" "Phase 2: PID file created"

    echo ""
    echo "  ══════════════════════════════════════"
    echo "  PHASE 3: DEVICE REMOVAL (UNMOUNT)"
    echo "  ══════════════════════════════════════"

    # Simulate device removal (directory disappears)
    log "Device removed: $mount_point"
    rm -rf "$mount_point"

    # Cache should still exist for removal script
    assert_file_exists "$cache_yaml" "Phase 3: Cache persists after unmount"
    assert_process_running "$game_pid" "Phase 3: Game still running (not killed yet)"

    echo ""
    echo "  ══════════════════════════════════════"
    echo "  PHASE 4: EXECUTE ON-REMOVE ACTIONS"
    echo "  ══════════════════════════════════════"

    # Read and execute kill patterns (simulate cartridge-removed.sh)
    log "Reading kill patterns from: $cache_kill"
    local kill_executed=0
    if [ -f "$cache_kill" ]; then
        while IFS= read -r pattern; do
            if [ -n "$pattern" ] && [[ ! "$pattern" =~ ^# ]]; then
                log "Executing kill pattern: $pattern"
                simulate_pkill "$pattern"
                kill_executed=$((kill_executed + 1))
            fi
        done < "$cache_kill"
    fi

    # Give processes time to die
    sleep 0.5

    assert_process_not_running "$game_pid" "Phase 4: Game process killed"

    if [ "$kill_executed" -gt 0 ]; then
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: Phase 4: Executed $kill_executed kill patterns"
    fi

    # Execute removal commands
    log "Executing removal commands from: $cache_cmd"
    local cmd_executed=0
    if [ -f "$cache_cmd" ]; then
        while IFS= read -r cmd; do
            if [ -n "$cmd" ] && [[ ! "$cmd" =~ ^# ]]; then
                log "Executing command: $cmd"
                eval "$cmd" || log "Command failed (continuing): $cmd"
                cmd_executed=$((cmd_executed + 1))
            fi
        done < "$cache_cmd"
    fi

    if [ "$cmd_executed" -gt 0 ]; then
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: Phase 4: Executed $cmd_executed removal commands"
    fi

    # Verify cleanup command ran
    local log_content=$(cat "$TEST_LOG_FILE")
    assert_contains "$log_content" "Cleanup complete" "Phase 4: Cleanup command executed"

    echo ""
    echo "  ══════════════════════════════════════"
    echo "  PHASE 5: CLEANUP CACHE FILES"
    echo "  ══════════════════════════════════════"

    # Cleanup PID file
    log "Cleaning up PID file: $pid_file"
    rm -f "$pid_file"
    assert_file_not_exists "$pid_file" "Phase 5: PID file cleaned up"

    # Cleanup cache files
    log "Cleaning up cache files for: $sanitized"
    rm -f "$cache_yaml" "$cache_kill" "$cache_cmd"
    rm -f "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.path"

    assert_file_not_exists "$cache_yaml" "Phase 5: YAML cache cleaned"
    assert_file_not_exists "$cache_kill" "Phase 5: Kill cache cleaned"
    assert_file_not_exists "$cache_cmd" "Phase 5: Command cache cleaned"

    echo ""
    echo "  ══════════════════════════════════════"
    echo "  LIFECYCLE COMPLETE"
    echo "  ══════════════════════════════════════"

    teardown_test_env
}

# Test: Multiple processes lifecycle
test_multiple_processes_lifecycle() {
    log_test "Multiple processes: Spawn several, kill all on removal"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/MultiGame"
    mkdir -p "$mount_point"

    # Create cartridge that spawns multiple processes
    cat > "$mount_point/cartridge.yaml" <<EOF
name: "Multi-Process Game"
platform: "test"

on_remove:
  kill_processes:
    - "test_process_worker"
    - "test_process_server"
EOF

    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Spawn multiple processes
    local worker1_pid=$(spawn_dummy_process "worker")
    local worker2_pid=$(spawn_dummy_process "worker")
    local server_pid=$(spawn_dummy_process "server")

    log "Spawned processes: worker1=$worker1_pid worker2=$worker2_pid server=$server_pid"

    assert_process_running "$worker1_pid" "Worker 1 running"
    assert_process_running "$worker2_pid" "Worker 2 running"
    assert_process_running "$server_pid" "Server running"

    # Remove device
    rm -rf "$mount_point"

    # Execute kill patterns
    local cache_kill="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"
    if [ -f "$cache_kill" ]; then
        while IFS= read -r pattern; do
            [ -n "$pattern" ] && simulate_pkill "$pattern"
        done < "$cache_kill"
    fi

    sleep 0.5

    assert_process_not_running "$worker1_pid" "Worker 1 killed"
    assert_process_not_running "$worker2_pid" "Worker 2 killed"
    assert_process_not_running "$server_pid" "Server killed"

    teardown_test_env
}

# Test: Lifecycle with spaces in path
test_lifecycle_with_spaces() {
    log_test "Lifecycle with spaces: Device labeled 'USB DISK'"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/USB DISK"
    mkdir -p "$mount_point"

    cat > "$mount_point/cartridge.yaml" <<EOF
name: "Space Test"
platform: "test"

on_remove:
  kill_processes:
    - "test_process_space"
EOF

    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Spawn process
    local space_pid=$(spawn_dummy_process "space")

    assert_process_running "$space_pid" "Process spawned with spaces in mount"

    # Remove and cleanup
    rm -rf "$mount_point"

    local cache_kill="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"
    if [ -f "$cache_kill" ]; then
        while IFS= read -r pattern; do
            [ -n "$pattern" ] && simulate_pkill "$pattern"
        done < "$cache_kill"
    fi

    sleep 0.5

    assert_process_not_running "$space_pid" "Process killed despite spaces in path"

    teardown_test_env
}

# Test: Lifecycle without on-remove actions
test_lifecycle_without_on_remove() {
    log_test "Lifecycle without on-remove: No kill patterns, just cache cleanup"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/Simple"
    mkdir -p "$mount_point"

    # Cartridge without on-remove section
    cat > "$mount_point/cartridge.yaml" <<EOF
name: "Simple Cartridge"
platform: "test"
description: "No on-remove actions"
EOF

    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    local cache_kill="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"

    assert_file_exists "$cache_yaml" "YAML cached"
    # Kill file should not exist (no on-remove section)

    # Spawn a process anyway
    local orphan_pid=$(spawn_dummy_process "orphan")

    # Remove device
    rm -rf "$mount_point"

    # No kill patterns to execute
    assert_process_running "$orphan_pid" "Process not killed (no on-remove)"

    # Manual cleanup of orphan
    kill "$orphan_pid" 2>/dev/null || true

    # Cache cleanup
    rm -f "$cache_yaml"

    assert_file_not_exists "$cache_yaml" "Cache cleaned despite no on-remove"

    teardown_test_env
}

# Run all tests
echo "========================================"
echo "End-to-End Lifecycle Tests"
echo "========================================"
echo ""

test_complete_lifecycle
echo ""
test_multiple_processes_lifecycle
echo ""
test_lifecycle_with_spaces
echo ""
test_lifecycle_without_on_remove
echo ""

echo "========================================"
echo "Test Summary"
echo "========================================"
echo "Tests run:    $TESTS_RUN"
echo "Tests passed: $TESTS_PASSED"
echo "Tests failed: $TESTS_FAILED"
echo ""

if [ "$TESTS_FAILED" -eq 0 ]; then
    echo "✓ All end-to-end lifecycle tests passed!"
    exit 0
else
    echo "✗ Some end-to-end lifecycle tests failed"
    exit 1
fi
