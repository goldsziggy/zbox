#!/usr/bin/env bash
# Integration test: Full device insertion and caching workflow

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
    local message="${2:-File should exist: $file}"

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

assert_file_contains() {
    local file="$1"
    local pattern="$2"
    local message="${3:-File should contain pattern}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if [ -f "$file" ] && grep -q "$pattern" "$file"; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $message"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $message"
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

    # Create mock device mounts with various label formats
    export MOUNT_BASIC="$TEST_MOUNT_BASE/TestDisk"
    export MOUNT_SPACES="$TEST_MOUNT_BASE/USB DISK"
    export MOUNT_SPECIAL="$TEST_MOUNT_BASE/My-Game.v1"

    mkdir -p "$MOUNT_BASIC"
    mkdir -p "$MOUNT_SPACES"
    mkdir -p "$MOUNT_SPECIAL"
}

teardown_test_env() {
    rm -rf "$TEST_DIR"
}

# Mock logger
log() {
    echo "[TEST LOG] $*" >&2
}

# Source cache function from chimera handler
source_cache_function() {
    sed -n '/^cache_cartridge_files()/,/^}/p' \
        "$PROJECT_ROOT/scripts/chimera-usb-media-handler.sh" > /tmp/cache_func_$$.sh
    source /tmp/cache_func_$$.sh
    rm -f /tmp/cache_func_$$.sh
}

# Test: Full workflow for basic cartridge
test_basic_cartridge_workflow() {
    log_test "Full workflow: Basic cartridge insertion and caching"

    setup_test_env
    source_cache_function

    # Step 1: Simulate device insertion
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$MOUNT_BASIC/cartridge.yaml"

    # Step 2: Cache the cartridge
    cache_cartridge_files "$MOUNT_BASIC" "$MOUNT_BASIC/cartridge.yaml"

    # Step 3: Verify cache was created
    local sanitized=$(echo "$MOUNT_BASIC" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    local cache_meta="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.path"

    assert_file_exists "$cache_yaml" "Basic cartridge YAML cached"
    assert_file_exists "$cache_meta" "Basic cartridge metadata cached"
    assert_file_contains "$cache_yaml" "Test Game" "Cached YAML contains game name"

    teardown_test_env
}

# Test: Cartridge with spaces in mount path
test_spaces_in_mount_workflow() {
    log_test "Full workflow: Device with spaces in label"

    setup_test_env
    source_cache_function

    # Step 1: Simulate device insertion with spaces
    cp "$TEST_FIXTURES/cartridge-with-on-remove.yaml" "$MOUNT_SPACES/cartridge.yaml"

    # Step 2: Cache the cartridge
    cache_cartridge_files "$MOUNT_SPACES" "$MOUNT_SPACES/cartridge.yaml"

    # Step 3: Verify cache was created with correct sanitization
    local sanitized=$(echo "$MOUNT_SPACES" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    local cache_kill="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"
    local cache_cmd="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.rmcmd"

    assert_file_exists "$cache_yaml" "YAML cached with spaces in path"
    assert_file_exists "$cache_kill" "Kill patterns cached"
    assert_file_exists "$cache_cmd" "Commands cached"
    assert_file_contains "$cache_kill" "mgba" "Kill file contains mgba"
    assert_file_contains "$cache_cmd" "Cleaning up" "Commands file contains cleanup"

    # Step 4: Simulate device removal - verify cache can be found
    # Even if mount point is reconstructed with spaces
    local reconstructed_mount="$TEST_MOUNT_BASE/USB DISK"
    local sanitized_reconstructed=$(echo "$reconstructed_mount" | sed 's/[^A-Za-z0-9._-]/_/g')

    if [ "$sanitized" = "$sanitized_reconstructed" ]; then
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: Sanitized paths match for cache lookup"
    else
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: Sanitized paths don't match"
        echo "    Original:      $sanitized"
        echo "    Reconstructed: $sanitized_reconstructed"
    fi

    teardown_test_env
}

# Test: Chimera remote workflow
test_chimera_remote_workflow() {
    log_test "Full workflow: Chimera remote cartridge"

    setup_test_env
    source_cache_function

    # Step 1: Create USB with both chimera-remote.url AND cartridge.yaml
    cp "$TEST_FIXTURES/chimera-remote.url" "$MOUNT_BASIC/chimera-remote.url"
    cp "$TEST_FIXTURES/cartridge-with-on-remove.yaml" "$MOUNT_BASIC/cartridge.yaml"

    # Step 2: Cache the cartridge (chimera handler should do this now)
    cache_cartridge_files "$MOUNT_BASIC" "$MOUNT_BASIC/cartridge.yaml"

    # Step 3: Verify cache was created even for chimera-remote cartridges
    local sanitized=$(echo "$MOUNT_BASIC" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    local cache_kill="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"

    assert_file_exists "$cache_yaml" "Chimera cartridge YAML cached"
    assert_file_exists "$cache_kill" "Chimera cartridge on-remove actions cached"

    teardown_test_env
}

# Test: Multiple devices simultaneously
test_multiple_devices_workflow() {
    log_test "Full workflow: Multiple devices inserted simultaneously"

    setup_test_env
    source_cache_function

    # Insert multiple devices
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$MOUNT_BASIC/cartridge.yaml"
    cp "$TEST_FIXTURES/cartridge-with-on-remove.yaml" "$MOUNT_SPACES/cartridge.yaml"
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$MOUNT_SPECIAL/cartridge.yaml"

    # Cache all cartridges
    cache_cartridge_files "$MOUNT_BASIC" "$MOUNT_BASIC/cartridge.yaml"
    cache_cartridge_files "$MOUNT_SPACES" "$MOUNT_SPACES/cartridge.yaml"
    cache_cartridge_files "$MOUNT_SPECIAL" "$MOUNT_SPECIAL/cartridge.yaml"

    # Verify all caches exist independently
    local sanitized1=$(echo "$MOUNT_BASIC" | sed 's/[^A-Za-z0-9._-]/_/g')
    local sanitized2=$(echo "$MOUNT_SPACES" | sed 's/[^A-Za-z0-9._-]/_/g')
    local sanitized3=$(echo "$MOUNT_SPECIAL" | sed 's/[^A-Za-z0-9._-]/_/g')

    assert_file_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized1}.yaml" "Device 1 cached"
    assert_file_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized2}.yaml" "Device 2 cached"
    assert_file_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized3}.yaml" "Device 3 cached"

    # Verify sanitized names are all different
    if [ "$sanitized1" != "$sanitized2" ] && [ "$sanitized2" != "$sanitized3" ] && [ "$sanitized1" != "$sanitized3" ]; then
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: All devices have unique cache identifiers"
    else
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: Cache identifier collision detected"
    fi

    teardown_test_env
}

# Test: Cache persistence across restarts
test_cache_persistence() {
    log_test "Cache persistence: Verify cache survives across simulated restarts"

    setup_test_env
    source_cache_function

    # Insert and cache device
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$MOUNT_BASIC/cartridge.yaml"
    cache_cartridge_files "$MOUNT_BASIC" "$MOUNT_BASIC/cartridge.yaml"

    local sanitized=$(echo "$MOUNT_BASIC" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    # Verify cache exists
    assert_file_exists "$cache_yaml" "Initial cache created"

    # Simulate "unmounting" (remove mount directory)
    rm -rf "$MOUNT_BASIC"

    # Cache should still exist
    assert_file_exists "$cache_yaml" "Cache persists after device unmounted"

    # Simulate device removal detection - cache should still be readable
    if [ -f "$cache_yaml" ]; then
        local content=$(cat "$cache_yaml")
        if echo "$content" | grep -q "Test Game"; then
            TESTS_RUN=$((TESTS_RUN + 1))
            TESTS_PASSED=$((TESTS_PASSED + 1))
            echo "  ✓ PASS: Cache content readable after unmount"
        else
            TESTS_RUN=$((TESTS_RUN + 1))
            TESTS_FAILED=$((TESTS_FAILED + 1))
            echo "  ✗ FAIL: Cache content corrupted"
        fi
    fi

    teardown_test_env
}

# Run all integration tests
echo "========================================"
echo "Device Insertion Integration Tests"
echo "========================================"
echo ""

test_basic_cartridge_workflow
echo ""
test_spaces_in_mount_workflow
echo ""
test_chimera_remote_workflow
echo ""
test_multiple_devices_workflow
echo ""
test_cache_persistence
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
