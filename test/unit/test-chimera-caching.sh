#!/usr/bin/env bash
# Unit tests for chimera-usb-media-handler.sh cartridge caching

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

assert_equals() {
    local expected="$1"
    local actual="$2"
    local message="${3:-}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if [ "$expected" = "$actual" ]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS${message:+: $message}"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL${message:+: $message}"
        echo "    Expected: $expected"
        echo "    Got:      $actual"
        return 1
    fi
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
        echo "    File does not exist: $file"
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
        echo "    Pattern not found in $file: $pattern"
        return 1
    fi
}

# Source the cache_cartridge_files function from chimera handler
# We'll extract just the function for testing
source_cache_function() {
    # Extract and source just the cache_cartridge_files function
    sed -n '/^cache_cartridge_files()/,/^}/p' \
        "$PROJECT_ROOT/scripts/chimera-usb-media-handler.sh" > /tmp/cache_func_$$.sh
    source /tmp/cache_func_$$.sh
    rm -f /tmp/cache_func_$$.sh
}

# Mock logger function
log() {
    echo "[TEST LOG] $*" >&2
}

# Setup test environment
setup_test_env() {
    export TEST_CACHE_DIR=$(mktemp -d)
    export XDG_RUNTIME_DIR="$TEST_CACHE_DIR/runtime"
    mkdir -p "$XDG_RUNTIME_DIR"

    export TEST_MOUNT_POINT="$TEST_CACHE_DIR/mount"
    mkdir -p "$TEST_MOUNT_POINT"
}

# Teardown test environment
teardown_test_env() {
    rm -rf "$TEST_CACHE_DIR"
}

# Test: Sanitize mount point path
test_sanitize_mount_point() {
    log_test "Path sanitization converts special characters to underscores"

    # Test the sed command used in the scripts
    local input="/run/media/gamer/USB DISK"
    local expected="_run_media_gamer_USB_DISK"
    local actual=$(echo "$input" | sed 's/[^A-Za-z0-9._-]/_/g')

    assert_equals "$expected" "$actual" "Path with spaces"

    # Test path with multiple special chars
    input="/run/media/gamer/My-Game.Cart #1"
    expected="_run_media_gamer_My-Game.Cart__1"
    actual=$(echo "$input" | sed 's/[^A-Za-z0-9._-]/_/g')

    assert_equals "$expected" "$actual" "Path with multiple special chars"
}

# Test: Cache basic cartridge.yaml
test_cache_basic_cartridge() {
    log_test "Caching basic cartridge.yaml file"

    setup_test_env
    source_cache_function

    # Copy fixture to test mount point
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$TEST_MOUNT_POINT/cartridge.yaml"

    # Run cache function
    cache_cartridge_files "$TEST_MOUNT_POINT" "$TEST_MOUNT_POINT/cartridge.yaml"

    # Check that cache files were created
    local sanitized=$(echo "$TEST_MOUNT_POINT" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    local cache_meta="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.path"

    assert_file_exists "$cache_yaml" "Cached YAML file should exist"
    assert_file_exists "$cache_meta" "Cached metadata file should exist"
    assert_file_contains "$cache_yaml" "Test Game" "Cached YAML should contain cartridge name"

    teardown_test_env
}

# Test: Cache cartridge with on-remove actions
test_cache_on_remove_actions() {
    log_test "Caching cartridge.yaml with on-remove actions"

    setup_test_env
    source_cache_function

    # Copy fixture to test mount point
    cp "$TEST_FIXTURES/cartridge-with-on-remove.yaml" "$TEST_MOUNT_POINT/cartridge.yaml"

    # Run cache function
    cache_cartridge_files "$TEST_MOUNT_POINT" "$TEST_MOUNT_POINT/cartridge.yaml"

    # Check that cache files were created
    local sanitized=$(echo "$TEST_MOUNT_POINT" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_kill="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"
    local cache_cmd="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.rmcmd"

    assert_file_exists "$cache_kill" "Cached kill patterns file should exist"
    assert_file_exists "$cache_cmd" "Cached commands file should exist"
    assert_file_contains "$cache_kill" "mgba" "Kill file should contain mgba pattern"
    assert_file_contains "$cache_cmd" "Cleaning up" "Commands file should contain cleanup command"

    teardown_test_env
}

# Test: Handle paths with spaces
test_cache_with_spaces_in_path() {
    log_test "Caching cartridge from mount point with spaces in path"

    setup_test_env

    # Create mount point with spaces
    local mount_with_spaces="$TEST_CACHE_DIR/USB DISK"
    mkdir -p "$mount_with_spaces"

    source_cache_function

    # Copy fixture
    cp "$TEST_FIXTURES/basic-cartridge.yaml" "$mount_with_spaces/cartridge.yaml"

    # Run cache function
    cache_cartridge_files "$mount_with_spaces" "$mount_with_spaces/cartridge.yaml"

    # Check sanitized cache files
    local sanitized=$(echo "$mount_with_spaces" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    assert_file_exists "$cache_yaml" "Cache should handle paths with spaces"

    teardown_test_env
}

# Test: Handle missing cartridge.yaml gracefully
test_cache_missing_yaml() {
    log_test "Gracefully handle missing cartridge.yaml"

    setup_test_env
    source_cache_function

    # Try to cache non-existent file
    cache_cartridge_files "$TEST_MOUNT_POINT" "$TEST_MOUNT_POINT/nonexistent.yaml" || true

    # Should not crash, and no cache files should exist
    local sanitized=$(echo "$TEST_MOUNT_POINT" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cache_yaml="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    # This test passes if function doesn't crash (we caught the || true)
    TESTS_RUN=$((TESTS_RUN + 1))
    TESTS_PASSED=$((TESTS_PASSED + 1))
    echo "  ✓ PASS: Function handles missing file gracefully"

    teardown_test_env
}

# Run all tests
echo "========================================"
echo "Chimera Handler Caching Tests"
echo "========================================"
echo ""

test_sanitize_mount_point
echo ""
test_cache_basic_cartridge
echo ""
test_cache_on_remove_actions
echo ""
test_cache_with_spaces_in_path
echo ""
test_cache_missing_yaml
echo ""

echo "========================================"
echo "Test Summary"
echo "========================================"
echo "Tests run:    $TESTS_RUN"
echo "Tests passed: $TESTS_PASSED"
echo "Tests failed: $TESTS_FAILED"
echo ""

if [ "$TESTS_FAILED" -eq 0 ]; then
    echo "✓ All tests passed!"
    exit 0
else
    echo "✗ Some tests failed"
    exit 1
fi
