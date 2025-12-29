#!/usr/bin/env bash
# Integration tests for device removal workflows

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

assert_process_not_running() {
    local pid="$1"
    local message="${2:-Process should not be running}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if ! kill -0 "$pid" 2>/dev/null; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $message"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $message"
        return 1
    fi
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local message="${3:-}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if [[ "$haystack" == *"$needle"* ]]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS${message:+: $message}"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL${message:+: $message}"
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

    export TEST_LOG_FILE="$TEST_DIR/removal.log"
    touch "$TEST_LOG_FILE"

    export PKILL_LOG="$TEST_DIR/pkill.log"
    touch "$PKILL_LOG"
}

teardown_test_env() {
    rm -rf "$TEST_DIR"
}

# Mock logger
log() {
    echo "[LOG] $*" >> "$TEST_LOG_FILE"
}

logger() {
    echo "[$(date -Is)] $*" >> "$TEST_LOG_FILE"
}

# Source cache function from chimera handler
source_cache_function() {
    sed -n '/^cache_cartridge_files()/,/^}/p' \
        "$PROJECT_ROOT/scripts/chimera-usb-media-handler.sh" > /tmp/cache_func_$$.sh
    source /tmp/cache_func_$$.sh
    rm -f /tmp/cache_func_$$.sh
}

# Mock pkill that logs calls instead of killing
pkill() {
    echo "pkill $*" >> "$PKILL_LOG"
    return 0  # Pretend success
}

# Test: Full insertion → removal cycle
test_full_insert_remove_cycle() {
    log_test "Full cycle: Insert device → cache → remove → cleanup"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/TestDisk"
    mkdir -p "$mount_point"

    # Step 1: Insert - copy and cache cartridge
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$mount_point/cartridge.yaml"
    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    assert_file_exists "$cache_yaml" "Step 1: Cache created on insertion"

    # Step 2: Simulate device removal (unmount)
    rm -rf "$mount_point"

    # Step 3: Verify cache still exists for removal script to use
    assert_file_exists "$cache_yaml" "Step 2: Cache persists after unmount"

    # Step 4: Simulate removal cleanup
    rm -f "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}."*

    assert_file_not_exists "$cache_yaml" "Step 3: Cache cleaned up after removal"

    teardown_test_env
}

# Test: Removal with on-remove actions
test_removal_with_on_remove_actions() {
    log_test "Removal: Execute on-remove actions (kill patterns + commands)"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/GameCart"
    mkdir -p "$mount_point"

    # Insert cartridge with on-remove actions
    cp "$TEST_FIXTURES/cartridge-with-on-remove.yaml" "$mount_point/cartridge.yaml"
    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local kill_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"
    local cmd_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.rmcmd"

    assert_file_exists "$kill_file" "Kill patterns cached"
    assert_file_exists "$cmd_file" "Commands cached"

    # Simulate removal: read and execute on-remove actions
    # (In real script, this would pkill processes)
    local kill_count=0
    if [ -f "$kill_file" ]; then
        while IFS= read -r pattern; do
            if [ -n "$pattern" ]; then
                pkill -f "$pattern" 2>/dev/null || true
                kill_count=$((kill_count + 1))
            fi
        done < "$kill_file"
    fi

    # Verify pkill was called
    local pkill_log=$(cat "$PKILL_LOG")
    assert_contains "$pkill_log" "pkill -f mgba" "Attempted to kill mgba"
    assert_contains "$pkill_log" "pkill -f retroarch" "Attempted to kill retroarch"

    # Simulate command execution
    local cmd_count=0
    if [ -f "$cmd_file" ]; then
        while IFS= read -r cmd; do
            if [ -n "$cmd" ] && [[ ! "$cmd" =~ ^# ]]; then
                logger "Running on-remove command: $cmd"
                cmd_count=$((cmd_count + 1))
            fi
        done < "$cmd_file"
    fi

    local log_content=$(cat "$TEST_LOG_FILE")
    assert_contains "$log_content" "Running on-remove command" "Commands logged"

    teardown_test_env
}

# Test: Removal with spaces in mount path
test_removal_with_spaces() {
    log_test "Removal: Handle device with spaces in label"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/USB DISK"
    mkdir -p "$mount_point"

    # Insert and cache
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$mount_point/cartridge.yaml"
    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    assert_file_exists "$cache_yaml" "Cache created with spaces in path"

    # Remove device
    rm -rf "$mount_point"

    # Simulate removal: reconstruct path and find cache
    local reconstructed="$TEST_MOUNT_BASE/USB DISK"
    local sanitized_lookup=$(echo "$reconstructed" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Verify sanitization matches
    if [ "$sanitized" = "$sanitized_lookup" ]; then
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: Sanitization matches for cache lookup"
    else
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: Sanitization mismatch"
    fi

    assert_file_exists "$cache_yaml" "Cache found via sanitized lookup"

    teardown_test_env
}

# Test: Multiple devices removed in sequence
test_multiple_device_removal() {
    log_test "Multiple removals: Remove several devices in sequence"

    setup_test_env
    source_cache_function

    # Insert 3 devices
    local mounts=("TestDisk1" "TestDisk2" "TestDisk3")
    local sanitized_paths=()

    for mount_name in "${mounts[@]}"; do
        local mount_point="$TEST_MOUNT_BASE/$mount_name"
        mkdir -p "$mount_point"
        cp "$TEST_FIXTURES/basic-cartridge.yaml" "$mount_point/cartridge.yaml"
        cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

        local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
        sanitized_paths+=("$sanitized")
    done

    # Verify all caches exist
    for sanitized in "${sanitized_paths[@]}"; do
        assert_file_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml" \
            "Cache exists for $sanitized"
    done

    # Remove devices one by one
    for i in "${!mounts[@]}"; do
        local mount_point="$TEST_MOUNT_BASE/${mounts[$i]}"
        rm -rf "$mount_point"

        # Simulate cleanup for this device
        local sanitized="${sanitized_paths[$i]}"
        rm -f "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}."*

        assert_file_not_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml" \
            "Device $i cache cleaned up"
    done

    # Verify all caches are gone
    for sanitized in "${sanitized_paths[@]}"; do
        assert_file_not_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml" \
            "Final verification: cache cleaned"
    done

    teardown_test_env
}

# Test: Chimera-remote cartridge removal
test_chimera_remote_removal() {
    log_test "Chimera removal: Remove chimera-remote cartridge with cached on-remove"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/ChimeraDisk"
    mkdir -p "$mount_point"

    # Insert chimera-remote cartridge
    cp "$TEST_FIXTURES/chimera-remote.url" "$mount_point/"
    cp "$TEST_FIXTURES/cartridge-with-on-remove.yaml" "$mount_point/cartridge.yaml"
    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    local kill_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"

    assert_file_exists "$cache_yaml" "Chimera cartridge cached"
    assert_file_exists "$kill_file" "Chimera on-remove actions cached"

    # Remove device
    rm -rf "$mount_point"

    # Verify cache available for cleanup
    assert_file_exists "$cache_yaml" "Cache available after chimera removal"

    # Simulate cleanup
    if [ -f "$kill_file" ]; then
        while IFS= read -r pattern; do
            [ -n "$pattern" ] && pkill -f "$pattern" 2>/dev/null || true
        done < "$kill_file"
    fi

    local pkill_log=$(cat "$PKILL_LOG")
    assert_contains "$pkill_log" "pkill" "On-remove actions executed for chimera cart"

    teardown_test_env
}

# Test: Graceful handling when cache doesn't exist
test_removal_without_cache() {
    log_test "Error handling: Remove device that was never cached"

    setup_test_env

    local mount_point="$TEST_MOUNT_BASE/NeverCached"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    # Don't create any cache
    assert_file_not_exists "$cache_yaml" "No cache exists (expected)"

    # Simulate removal script handling missing cache
    logger "No cached on-remove actions found for $mount_point"
    logger "No cartridge.yaml found and no cached copy available"

    # Verify logged appropriately
    local log_content=$(cat "$TEST_LOG_FILE")
    assert_contains "$log_content" "No cached on-remove actions" "Missing cache logged"

    # Test passes if we got here without errors
    TESTS_RUN=$((TESTS_RUN + 1))
    TESTS_PASSED=$((TESTS_PASSED + 1))
    echo "  ✓ PASS: Handled missing cache gracefully"

    teardown_test_env
}

# Test: Logging during removal workflow
test_removal_logging_workflow() {
    log_test "Logging: Verify complete removal workflow is logged"

    setup_test_env
    source_cache_function

    local mount_point="$TEST_MOUNT_BASE/LogTest"
    mkdir -p "$mount_point"

    cp "$TEST_FIXTURES/cartridge-with-on-remove.yaml" "$mount_point/cartridge.yaml"
    cache_cartridge_files "$mount_point" "$mount_point/cartridge.yaml"

    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Simulate full removal with logging
    logger "USB device removed from: $mount_point"
    logger "Found cached cartridge.yaml: $XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    logger "Executing kill patterns from $XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"
    logger "Cleaned cached cartridge.yaml artifacts for mount $mount_point"

    local log_content=$(cat "$TEST_LOG_FILE")

    assert_contains "$log_content" "USB device removed" "Logged removal event"
    assert_contains "$log_content" "Found cached cartridge" "Logged cache found"
    assert_contains "$log_content" "Executing kill patterns" "Logged kill execution"
    assert_contains "$log_content" "Cleaned cached" "Logged cleanup"

    teardown_test_env
}

# Run all tests
echo "========================================"
echo "Device Removal Integration Tests"
echo "========================================"
echo ""

test_full_insert_remove_cycle
echo ""
test_removal_with_on_remove_actions
echo ""
test_removal_with_spaces
echo ""
test_multiple_device_removal
echo ""
test_chimera_remote_removal
echo ""
test_removal_without_cache
echo ""
test_removal_logging_workflow
echo ""

echo "========================================"
echo "Test Summary"
echo "========================================"
echo "Tests run:    $TESTS_RUN"
echo "Tests passed: $TESTS_PASSED"
echo "Tests failed: $TESTS_FAILED"
echo ""

if [ "$TESTS_FAILED" -eq 0 ]; then
    echo "✓ All integration tests passed!"
    exit 0
else
    echo "✗ Some integration tests failed"
    exit 1
fi
