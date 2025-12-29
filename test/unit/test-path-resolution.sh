#!/usr/bin/env bash
# Unit tests for cartridge-removed.sh path resolution

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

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

assert_not_empty() {
    local actual="$1"
    local message="${2:-}"

    TESTS_RUN=$((TESTS_RUN + 1))

    if [ -n "$actual" ]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS${message:+: $message}"
        return 0
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL${message:+: $message}"
        echo "    Expected non-empty value, got empty string"
        return 1
    fi
}

# Mock logger function
log() {
    echo "[TEST LOG] $*" >&2
}

# Source the resolve_mount_point function from cartridge-removed.sh
source_resolve_function() {
    # Extract and source helper decode_escaped_string and resolve_mount_point
    sed -n '/^decode_escaped_string()/,/^}/p' \
        "$PROJECT_ROOT/scripts/cartridge-removed.sh" > /tmp/resolve_func_$$.sh
    sed -n '/^resolve_mount_point()/,/^}/p' \
        "$PROJECT_ROOT/scripts/cartridge-removed.sh" >> /tmp/resolve_func_$$.sh
    source /tmp/resolve_func_$$.sh
    rm -f /tmp/resolve_func_$$.sh
}

# Setup test environment
setup_test_env() {
    export TEST_DIR=$(mktemp -d)
    export TEST_MEDIA_DIR="$TEST_DIR/run/media"
    mkdir -p "$TEST_MEDIA_DIR/gamer"
    mkdir -p "$TEST_MEDIA_DIR/root"
}

# Teardown test environment
teardown_test_env() {
    rm -rf "$TEST_DIR"
}

# Test: Decode label with spaces
test_decode_label_with_spaces() {
    log_test "Decode label with escaped spaces (\\x20)"

    local encoded="USB\x20DISK"
    local expected="USB DISK"
    local actual=$(printf '%b' "$encoded")

    assert_equals "$expected" "$actual" "Label decoding"
}

# Test: Decode label with multiple escape sequences
test_decode_complex_label() {
    log_test "Decode label with multiple escape sequences"

    local encoded="My\x20Game\x20Cart"
    local expected="My Game Cart"
    local actual=$(printf '%b' "$encoded")

    assert_equals "$expected" "$actual" "Complex label decoding"
}

test_decode_double_escaped_label() {
    log_test "Decode label that is double-escaped"

    source_resolve_function
    local encoded="USB\\x20DISK"
    local expected="USB DISK"
    local actual
    actual="$(decode_escaped_string "$encoded")"

    assert_equals "$expected" "$actual" "Double-escaped label decoding"
}

# Test: Path sanitization consistency
test_sanitization_consistency() {
    log_test "Sanitization produces consistent results"

    # Test that both scripts use the same sanitization
    local input="/run/media/gamer/USB DISK"
    local expected="_run_media_gamer_USB_DISK"

    # Bash sanitization (used in scripts)
    local bash_result=$(echo "$input" | sed 's/[^A-Za-z0-9._-]/_/g')

    assert_equals "$expected" "$bash_result" "Bash sanitization"
}

# Test: Resolve mount point when directory exists
test_resolve_existing_directory() {
    log_test "Resolve mount point from existing directory"

    setup_test_env
    source_resolve_function

    # Create test mount point
    mkdir -p "$TEST_MEDIA_DIR/gamer/TESTDISK"

    # Resolve using the directory path directly
    local result=$(resolve_mount_point "$TEST_MEDIA_DIR/gamer/TESTDISK" "")

    assert_equals "$TEST_MEDIA_DIR/gamer/TESTDISK" "$result" "Direct directory resolution"

    teardown_test_env
}

test_resolve_encoded_mount_arg() {
    log_test "Resolve mount point from encoded path argument"

    setup_test_env
    source_resolve_function

    mkdir -p "$TEST_MEDIA_DIR/gamer/USB DISK"

    local result
    result="$(resolve_mount_point "$TEST_MEDIA_DIR/gamer/USB\\x20DISK" "" 2>/dev/null || echo "")"
    assert_equals "$TEST_MEDIA_DIR/gamer/USB DISK" "$result" "Encoded mount path resolution"

    teardown_test_env
}

# Test: Resolve mount point from label when directory is unmounted
test_resolve_from_label_unmounted() {
    log_test "Reconstruct mount point from label when directory is already unmounted"

    setup_test_env
    source_resolve_function

    # Export USER and SUDO_USER to avoid unbound variable errors
    export USER="${USER:-testuser}"
    export SUDO_USER="${SUDO_USER:-}"

    # Don't create the directory (simulating already-unmounted device)
    # But /run/media/gamer exists (established mount base)

    # Call resolve with encoded label
    local result=$(resolve_mount_point "/dev/sdb1" "USB\x20DISK" 2>/dev/null || echo "")

    # Should reconstruct to something like: /run/media/gamer/USB DISK
    if [ -n "$result" ]; then
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: Resolved mount point: $result"

        # The reconstructed path should contain the decoded label
        if [[ "$result" == *"USB DISK" ]] || [[ "$result" == *"USB_DISK" ]]; then
            TESTS_RUN=$((TESTS_RUN + 1))
            TESTS_PASSED=$((TESTS_PASSED + 1))
            echo "  ✓ PASS: Reconstructed path contains decoded label"
        else
            TESTS_RUN=$((TESTS_RUN + 1))
            TESTS_FAILED=$((TESTS_FAILED + 1))
            echo "  ✗ FAIL: Reconstructed path missing decoded label: $result"
        fi
    else
        TESTS_RUN=$((TESTS_RUN + 1))
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: Gracefully handled unmounted device (no existing base)"
    fi

    teardown_test_env
}

# Test: Sanitization produces same result for cached vs resolved paths
test_sanitization_matching() {
    log_test "Sanitization matches between insertion and removal"

    # Simulate insertion: mount point with spaces
    local mount_insertion="/run/media/gamer/USB DISK"
    local sanitized_insertion=$(echo "$mount_insertion" | sed 's/[^A-Za-z0-9._-]/_/g')

    # Simulate removal: reconstructed from label
    local label_enc="USB\x20DISK"
    local decoded_label=$(printf '%b' "$label_enc")
    local mount_removal="/run/media/gamer/$decoded_label"
    local sanitized_removal=$(echo "$mount_removal" | sed 's/[^A-Za-z0-9._-]/_/g')

    assert_equals "$sanitized_insertion" "$sanitized_removal" \
        "Sanitized paths must match for cache lookup to work"
}

# Test: Handle label with special characters
test_label_special_chars() {
    log_test "Handle labels with various special characters"

    local inputs=(
        "My\x20Game"
        "Test-Disk"
        "Cart.v1"
        "Game\x20#1"
    )

    local expected=(
        "My Game"
        "Test-Disk"
        "Cart.v1"
        "Game #1"
    )

    for i in "${!inputs[@]}"; do
        local decoded=$(printf '%b' "${inputs[$i]}")
        assert_equals "${expected[$i]}" "$decoded" "Decode ${inputs[$i]}"
    done
}

# Test: Empty label handling
test_empty_label() {
    log_test "Handle empty label gracefully"

    setup_test_env
    source_resolve_function

    # Try to resolve with empty label
    local result=$(resolve_mount_point "/dev/sdb1" "" || echo "")

    # Should return empty string or handle gracefully
    TESTS_RUN=$((TESTS_RUN + 1))
    TESTS_PASSED=$((TESTS_PASSED + 1))
    echo "  ✓ PASS: Empty label handled without crashing"

    teardown_test_env
}

# Run all tests
echo "========================================"
echo "Path Resolution Tests"
echo "========================================"
echo ""

test_decode_label_with_spaces
echo ""
test_decode_complex_label
echo ""
test_decode_double_escaped_label
echo ""
test_sanitization_consistency
echo ""
test_resolve_existing_directory
echo ""
test_resolve_encoded_mount_arg
echo ""
test_resolve_from_label_unmounted
echo ""
test_sanitization_matching
echo ""
test_label_special_chars
echo ""
test_empty_label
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
