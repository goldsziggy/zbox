#!/usr/bin/env bash
# Test runner for cartridge-launcher project
# Runs both shell script tests and Rust tests

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Test tracking
TOTAL_SUITES=0
PASSED_SUITES=0
FAILED_SUITES=0

print_header() {
    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
}

print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_failure() {
    echo -e "${RED}✗ $1${NC}"
}

print_info() {
    echo -e "${YELLOW}→ $1${NC}"
}

run_shell_test() {
    local test_file="$1"
    local test_name=$(basename "$test_file" .sh)

    print_info "Running: $test_name"

    TOTAL_SUITES=$((TOTAL_SUITES + 1))

    if bash "$test_file"; then
        print_success "$test_name passed"
        PASSED_SUITES=$((PASSED_SUITES + 1))
        return 0
    else
        print_failure "$test_name failed"
        FAILED_SUITES=$((FAILED_SUITES + 1))
        return 1
    fi
}

run_rust_tests() {
    print_info "Running Rust unit tests"

    TOTAL_SUITES=$((TOTAL_SUITES + 1))

    cd "$PROJECT_ROOT"

    if cargo test --lib --test scanner_caching --test path_resolver 2>&1 | tee /tmp/cargo-test.log; then
        print_success "Rust unit tests passed"
        PASSED_SUITES=$((PASSED_SUITES + 1))
        return 0
    else
        print_failure "Rust unit tests failed"
        FAILED_SUITES=$((FAILED_SUITES + 1))
        return 1
    fi
}

# Main test execution
print_header "Cartridge Launcher Test Suite"

echo "Test directory: $SCRIPT_DIR"
echo "Project root: $PROJECT_ROOT"
echo ""

# Check dependencies
print_info "Checking dependencies..."

if ! command -v bash >/dev/null 2>&1; then
    print_failure "bash not found"
    exit 1
fi

if ! command -v cargo >/dev/null 2>&1; then
    print_failure "cargo not found (Rust tests will be skipped)"
    SKIP_RUST=1
else
    SKIP_RUST=0
fi

if ! command -v python3 >/dev/null 2>&1; then
    print_failure "python3 not found (some tests may fail)"
fi

print_success "Dependencies OK"
echo ""

# Run shell script tests
print_header "Shell Script Unit Tests"

# Make test scripts executable
chmod +x "$SCRIPT_DIR"/unit/*.sh 2>/dev/null || true

# Run each shell test
for test_file in "$SCRIPT_DIR"/unit/test-*.sh; do
    if [ -f "$test_file" ]; then
        run_shell_test "$test_file" || true
        echo ""
    fi
done

# Run integration tests
print_header "Integration Tests"

# Make integration test scripts executable
chmod +x "$SCRIPT_DIR"/integration/*.sh 2>/dev/null || true

# Run each integration test
for test_file in "$SCRIPT_DIR"/integration/test-*.sh; do
    if [ -f "$test_file" ]; then
        run_shell_test "$test_file" || true
        echo ""
    fi
done

# Run Rust tests
if [ "$SKIP_RUST" -eq 0 ]; then
    print_header "Rust Unit Tests"
    run_rust_tests || true
    echo ""
else
    print_info "Skipping Rust tests (cargo not available)"
    echo ""
fi

# Final summary
print_header "Test Summary"

echo "Total test suites: $TOTAL_SUITES"
echo "Passed:           $PASSED_SUITES"
echo "Failed:           $FAILED_SUITES"
echo ""

if [ "$FAILED_SUITES" -eq 0 ]; then
    print_success "All test suites passed!"
    echo ""
    exit 0
else
    print_failure "Some test suites failed"
    echo ""
    exit 1
fi
