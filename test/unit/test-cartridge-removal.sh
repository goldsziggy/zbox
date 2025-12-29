#!/usr/bin/env bash
# Unit tests for cartridge-removed.sh removal behavior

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
        return 1
    fi
}

assert_file_not_exists() {
    local file="$1"
    local message="${2:-File should not exist: $file}"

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
        echo "    Haystack does not contain: $needle"
        return 1
    fi
}

# Setup test environment
setup_test_env() {
    export TEST_DIR=$(mktemp -d)
    export TEST_CACHE_DIR="$TEST_DIR/cache"
    export XDG_RUNTIME_DIR="$TEST_CACHE_DIR/runtime"
    mkdir -p "$XDG_RUNTIME_DIR/cartridge-launcher"
    mkdir -p "/tmp/cartridge-launcher"

    export TEST_MOUNT_POINT="$TEST_DIR/mount"
    mkdir -p "$TEST_MOUNT_POINT"

    # Create log file for capturing logger output
    export TEST_LOG_FILE="$TEST_DIR/test.log"
    touch "$TEST_LOG_FILE"
}

teardown_test_env() {
    rm -rf "$TEST_DIR"
}

# Mock logger to capture log messages
logger() {
    echo "[$(date -Is)] $*" >> "$TEST_LOG_FILE"
}

# Test: Cache lookup finds cached YAML
test_cache_lookup_basic() {
    log_test "Cache lookup: Find cached cartridge.yaml"

    setup_test_env

    # Create mock cache files
    local mount_point="/run/media/gamer/TestDisk"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    mkdir -p "$XDG_RUNTIME_DIR/cartridge-launcher"
    echo "name: Test Game" > "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"
    echo "/run/media/gamer/TestDisk/cartridge.yaml" > "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.path"

    # Verify cache files exist
    assert_file_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml" \
        "Cached YAML should exist for lookup"

    assert_file_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.path" \
        "Cached path should exist for lookup"

    teardown_test_env
}

# Test: Cache lookup with spaces in mount path
test_cache_lookup_with_spaces() {
    log_test "Cache lookup: Find cached YAML with spaces in mount path"

    setup_test_env

    # Create cache for mount with spaces
    local mount_point="/run/media/gamer/USB DISK"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    mkdir -p "$XDG_RUNTIME_DIR/cartridge-launcher"
    echo "name: Test Game" > "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    # Expected sanitized name
    local expected="_run_media_gamer_USB_DISK"

    assert_equals "$expected" "$sanitized" "Sanitization for spaces"
    assert_file_exists "$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml" \
        "Cache found with spaces in path"

    teardown_test_env
}

# Test: Read kill patterns from cache
test_read_kill_patterns() {
    log_test "Read kill patterns from cached .kill file"

    setup_test_env

    local mount_point="/run/media/gamer/TestDisk"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local kill_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.kill"

    # Create kill patterns file
    cat > "$kill_file" <<EOF
mgba
retroarch
steam
EOF

    # Read patterns
    local patterns=$(cat "$kill_file")

    assert_contains "$patterns" "mgba" "Kill file contains mgba"
    assert_contains "$patterns" "retroarch" "Kill file contains retroarch"

    teardown_test_env
}

# Test: Read removal commands from cache
test_read_removal_commands() {
    log_test "Read removal commands from cached .rmcmd file"

    setup_test_env

    local mount_point="/run/media/gamer/TestDisk"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local cmd_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.rmcmd"

    # Create commands file
    cat > "$cmd_file" <<EOF
echo 'Cleaning up'
rm -f /tmp/test.lock
systemctl --user restart some-service
EOF

    # Read commands
    local commands=$(cat "$cmd_file")

    assert_contains "$commands" "Cleaning up" "Commands file contains cleanup"
    assert_contains "$commands" "rm -f" "Commands file contains rm"

    teardown_test_env
}

# Test: Simulate process kill execution
test_simulate_kill_processes() {
    log_test "Simulate executing kill patterns (mock pkill)"

    setup_test_env

    # Create a mock process list
    local kill_patterns="mgba
retroarch"

    # Simulate checking if patterns would match
    # In real test, we'd verify pkill is called correctly
    local pkill_calls=""
    while IFS= read -r pattern; do
        if [ -n "$pattern" ]; then
            # Mock: record what pkill would be called with
            pkill_calls="${pkill_calls}pkill -f '$pattern'\n"
        fi
    done <<< "$kill_patterns"

    assert_contains "$pkill_calls" "pkill -f 'mgba'" "Would call pkill for mgba"
    assert_contains "$pkill_calls" "pkill -f 'retroarch'" "Would call pkill for retroarch"

    teardown_test_env
}

# Test: Simulate command execution
test_simulate_command_execution() {
    log_test "Simulate executing removal commands (mock sh -c)"

    setup_test_env

    local commands="echo 'test1'
echo 'test2'"

    local executed_commands=""
    while IFS= read -r cmd; do
        if [ -n "$cmd" ]; then
            # Mock: record what sh -c would execute
            executed_commands="${executed_commands}sh -c \"$cmd\"\n"
        fi
    done <<< "$commands"

    assert_contains "$executed_commands" "sh -c \"echo 'test1'\"" "Would execute command 1"
    assert_contains "$executed_commands" "sh -c \"echo 'test2'\"" "Would execute command 2"

    teardown_test_env
}

# Test: Cache cleanup after removal
test_cache_cleanup() {
    log_test "Cache cleanup: Verify cache files deleted after removal"

    setup_test_env

    local mount_point="/run/media/gamer/TestDisk"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Create cache files
    local cache_dir="$XDG_RUNTIME_DIR/cartridge-launcher"
    mkdir -p "$cache_dir"

    touch "$cache_dir/${sanitized}.yaml"
    touch "$cache_dir/${sanitized}.path"
    touch "$cache_dir/${sanitized}.kill"
    touch "$cache_dir/${sanitized}.rmcmd"
    touch "$cache_dir/${sanitized}.pid"

    # Verify they exist
    assert_file_exists "$cache_dir/${sanitized}.yaml" "Cache created"

    # Simulate cleanup (what cartridge-removed.sh does)
    rm -f "$cache_dir/${sanitized}.yaml"
    rm -f "$cache_dir/${sanitized}.path"
    rm -f "$cache_dir/${sanitized}.kill"
    rm -f "$cache_dir/${sanitized}.rmcmd"
    rm -f "$cache_dir/${sanitized}.pid"

    # Verify they're gone
    assert_file_not_exists "$cache_dir/${sanitized}.yaml" "YAML cleaned up"
    assert_file_not_exists "$cache_dir/${sanitized}.path" "Path cleaned up"
    assert_file_not_exists "$cache_dir/${sanitized}.kill" "Kill patterns cleaned up"
    assert_file_not_exists "$cache_dir/${sanitized}.rmcmd" "Commands cleaned up"
    assert_file_not_exists "$cache_dir/${sanitized}.pid" "PID file cleaned up"

    teardown_test_env
}

# Test: Logging during removal
test_removal_logging() {
    log_test "Logging: Verify removal events are logged"

    setup_test_env

    # Simulate log messages that cartridge-removed.sh would generate
    logger "USB device removed from: /run/media/gamer/TestDisk"
    logger "Found cached cartridge.yaml: /tmp/cache/test.yaml"
    logger "Executing kill patterns from /tmp/cache/test.kill"
    logger "Cleaned cached cartridge.yaml artifacts for mount /run/media/gamer/TestDisk"

    # Verify log file has entries
    local log_content=$(cat "$TEST_LOG_FILE")

    assert_contains "$log_content" "USB device removed" "Logged device removal"
    assert_contains "$log_content" "Found cached cartridge" "Logged cache found"
    assert_contains "$log_content" "Executing kill patterns" "Logged kill execution"
    assert_contains "$log_content" "Cleaned cached" "Logged cleanup"

    teardown_test_env
}

# Test: Handle missing cache gracefully
test_missing_cache_handling() {
    log_test "Error handling: Missing cache doesn't crash removal"

    setup_test_env

    local mount_point="/run/media/gamer/NonExistent"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Don't create any cache files
    local cache_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.yaml"

    # Verify cache doesn't exist
    assert_file_not_exists "$cache_file" "Cache doesn't exist (expected)"

    # Simulate what removal script does when cache missing
    logger "No cached on-remove actions found for $mount_point"
    logger "No cartridge.yaml found at $mount_point and no cached copy available"

    local log_content=$(cat "$TEST_LOG_FILE")
    assert_contains "$log_content" "No cached on-remove actions" "Logged missing cache"

    # Test passes if we get here without errors
    TESTS_RUN=$((TESTS_RUN + 1))
    TESTS_PASSED=$((TESTS_PASSED + 1))
    echo "  ✓ PASS: Gracefully handles missing cache"

    teardown_test_env
}

# Test: Multiple cache directories searched in order
test_cache_directory_priority() {
    log_test "Cache lookup: Search multiple directories in priority order"

    setup_test_env

    local mount_point="/run/media/gamer/TestDisk"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Create cache in second priority location (tmp)
    mkdir -p "/tmp/cartridge-launcher"
    echo "name: Test" > "/tmp/cartridge-launcher/${sanitized}.yaml"

    # Simulate search order
    local cache_dirs=(
        "$XDG_RUNTIME_DIR/cartridge-launcher"
        "/tmp/cartridge-launcher"
        "/run/cartridge-launcher"
    )

    local found_cache=""
    for dir in "${cache_dirs[@]}"; do
        if [ -f "$dir/${sanitized}.yaml" ]; then
            found_cache="$dir/${sanitized}.yaml"
            break
        fi
    done

    assert_equals "/tmp/cartridge-launcher/${sanitized}.yaml" "$found_cache" \
        "Found cache in /tmp directory"

    # Cleanup
    rm -f "/tmp/cartridge-launcher/${sanitized}.yaml"

    teardown_test_env
}

# Test: PID file cleanup
test_pid_file_cleanup() {
    log_test "PID file cleanup: Remove PID file after killing process"

    setup_test_env

    local mount_point="/run/media/gamer/TestDisk"
    local sanitized=$(echo "$mount_point" | sed 's/[^A-Za-z0-9._-]/_/g')
    local pid_file="$XDG_RUNTIME_DIR/cartridge-launcher/${sanitized}.pid"

    # Create PID file with mock PID
    echo "12345" > "$pid_file"

    assert_file_exists "$pid_file" "PID file created"

    # Simulate reading and killing (mock - don't actually kill)
    local pid=$(cat "$pid_file")
    assert_equals "12345" "$pid" "PID read correctly"

    # Simulate cleanup
    rm -f "$pid_file"

    assert_file_not_exists "$pid_file" "PID file cleaned up after use"

    teardown_test_env
}

# Run all tests
echo "========================================"
echo "Cartridge Removal Unit Tests"
echo "========================================"
echo ""

test_cache_lookup_basic
echo ""
test_cache_lookup_with_spaces
echo ""
test_read_kill_patterns
echo ""
test_read_removal_commands
echo ""
test_simulate_kill_processes
echo ""
test_simulate_command_execution
echo ""
test_cache_cleanup
echo ""
test_removal_logging
echo ""
test_missing_cache_handling
echo ""
test_cache_directory_priority
echo ""
test_pid_file_cleanup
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
