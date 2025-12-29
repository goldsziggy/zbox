# Cartridge Launcher Test Suite

This directory contains unit and integration tests for the cartridge launcher system.

## Test Structure

```
test/
├── fixtures/           # Test data files
│   ├── basic-cartridge.yaml
│   ├── cartridge-with-on-remove.yaml
│   └── chimera-remote.url
├── unit/              # Unit tests for individual components
│   ├── test-chimera-caching.sh
│   └── test-path-resolution.sh
├── integration/       # Integration tests (future)
└── run-tests.sh       # Main test runner
```

## Running Tests

### Run All Tests

```bash
./test/run-tests.sh
```

This will run:
- Shell script unit tests
- Rust unit tests
- Integration tests (if any)

### Run Individual Test Suites

**Shell script tests:**
```bash
./test/unit/test-chimera-caching.sh
./test/unit/test-path-resolution.sh
```

**Rust tests:**
```bash
cargo test
```

**Specific Rust test file:**
```bash
cargo test --test scanner_caching
cargo test --test path_resolver
```

## Test Coverage

### Unit Tests

#### Shell Script Tests

**Device Insertion Tests:**

**test-chimera-caching.sh** - Tests for chimera-usb-media-handler.sh:
- Path sanitization (special characters, spaces, etc.)
- Basic cartridge.yaml caching
- On-remove actions caching (kill patterns, commands)
- Handling paths with spaces
- Graceful handling of missing files

**test-path-resolution.sh** - Tests for cartridge-removed.sh:
- Label decoding (escaped spaces like \x20)
- Complex label decoding with multiple escape sequences
- Path sanitization consistency
- Resolving mount points from existing directories
- Reconstructing mount points when device is unmounted
- Cache filename matching between insertion and removal

**Device Removal Tests:**

**test-cartridge-removal.sh** - Tests for cartridge-removed.sh removal behavior:
- Cache lookup (basic, with spaces, multiple directories)
- Reading kill patterns from cache
- Reading removal commands from cache
- Simulated process killing (pkill)
- Simulated command execution
- Cache cleanup verification
- PID file management
- Removal event logging
- Error handling (missing cache, missing files)

#### Rust Tests

**scanner_caching.rs** - Tests for scanner caching logic:
- Mount point sanitization (basic, spaces, special chars)
- Sanitization consistency across different input types
- Cache file creation and naming
- Complex path handling
- Cache lifecycle simulation
- Multiple cache directory support
- Edge cases (empty paths, unicode, etc.)

**path_resolver.rs** - Tests for path resolution:
- USB root path substitution
- Variable substitution (${USB_ROOT}, ${CART}, ${ROM})
- Relative path resolution

### Integration Tests

**Device Insertion Integration Tests (test-device-insertion.sh):**
- Basic cartridge insertion workflow
- Device with spaces in label ("USB DISK")
- Chimera-remote cartridge insertion
- Multiple devices simultaneously
- Cache persistence after unmount

**Device Removal Integration Tests (test-device-removal.sh):**
- Full insert → remove cycle
- Removal with on-remove actions (kill patterns + commands)
- Removal with spaces in mount path
- Multiple device removal in sequence
- Chimera-remote cartridge removal
- Removal without cache (error handling)
- Complete removal logging workflow

**End-to-End Lifecycle Tests (test-end-to-end-lifecycle.sh):**
- **Complete lifecycle**: Insert → Spawn Process → Remove → Kill → Cleanup
  - Phase 1: Device insertion and caching
  - Phase 2: Launch game (spawn test process)
  - Phase 3: Device removal (unmount)
  - Phase 4: Execute on-remove actions (kill processes)
  - Phase 5: Cleanup cache files
- Multiple processes lifecycle
- Lifecycle with spaces in path
- Lifecycle without on-remove actions

## Test Fixtures

### basic-cartridge.yaml
A minimal cartridge configuration for basic testing.

### cartridge-with-on-remove.yaml
A cartridge with on-remove actions (kill_processes and commands) to test cleanup functionality.

### chimera-remote.url
A Chimera remote launch file for testing the chimera handler path.

## Adding New Tests

### Adding Shell Script Tests

1. Create a new test file in `test/unit/`:
   ```bash
   touch test/unit/test-my-feature.sh
   chmod +x test/unit/test-my-feature.sh
   ```

2. Use the test helper functions:
   ```bash
   #!/usr/bin/env bash
   source test-helpers.sh  # If you create shared helpers

   test_my_feature() {
       log_test "Description of test"
       assert_equals "expected" "actual" "Test message"
   }
   ```

3. The test runner will automatically discover and run it.

### Adding Rust Tests

1. Create a new test file in `tests/`:
   ```bash
   touch tests/my_feature.rs
   ```

2. Write standard Rust tests:
   ```rust
   #[test]
   fn test_my_feature() {
       assert_eq!(expected, actual);
   }
   ```

3. Run with `cargo test --test my_feature`

## CI/CD Integration

To integrate with CI/CD pipelines:

```bash
# Run all tests and fail on any error
./test/run-tests.sh

# Or use cargo for just Rust tests
cargo test --all
```

## Dependencies

- **bash** - For shell script tests
- **cargo** - For Rust tests
- **python3** - For YAML parsing in tests (optional but recommended)

## Troubleshooting

### Tests fail with "permission denied"

Make sure test scripts are executable:
```bash
chmod +x test/run-tests.sh test/unit/*.sh
```

### Python-related test failures

Some tests use Python for YAML parsing. Install Python 3:
```bash
# macOS
brew install python3

# Linux
sudo apt-get install python3 python3-yaml
```

### Rust tests fail to compile

Make sure you have Rust installed:
```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
```

## Future Improvements

- [ ] Add integration tests that simulate full device workflows
- [ ] Add mocking for DBus calls
- [ ] Add performance benchmarks
- [ ] Add fuzzing tests for path sanitization
- [ ] Add tests for concurrent device insertions
- [ ] Add tests for edge cases (device removed during scanning, etc.)
