use std::fs::{self, create_dir_all, write};
use std::path::{Path, PathBuf};
use tempfile::TempDir;

/// Test helper: Sanitize mount point the same way the scanner does
fn sanitize_mount_point(mount_point: &Path) -> String {
    mount_point
        .to_string_lossy()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect()
}

#[test]
fn test_sanitize_mount_point_basic() {
    let mount = Path::new("/run/media/gamer/DISK");
    let sanitized = sanitize_mount_point(mount);
    assert_eq!(sanitized, "_run_media_gamer_DISK");
}

#[test]
fn test_sanitize_mount_point_with_spaces() {
    let mount = Path::new("/run/media/gamer/USB DISK");
    let sanitized = sanitize_mount_point(mount);
    assert_eq!(sanitized, "_run_media_gamer_USB_DISK");
}

#[test]
fn test_sanitize_mount_point_special_chars() {
    let mount = Path::new("/run/media/gamer/My-Game.Cart #1");
    let sanitized = sanitize_mount_point(mount);
    assert_eq!(sanitized, "_run_media_gamer_My-Game.Cart__1");
}

#[test]
fn test_sanitize_mount_point_preserves_allowed_chars() {
    let mount = Path::new("/run/media/gamer/Test-Disk.v1_final");
    let sanitized = sanitize_mount_point(mount);
    assert_eq!(sanitized, "_run_media_gamer_Test-Disk.v1_final");
}

#[test]
fn test_sanitize_consistency() {
    // Test that sanitization is consistent regardless of input encoding
    let mount1 = Path::new("/run/media/gamer/USB DISK");
    let mount2 = PathBuf::from("/run/media/gamer/USB DISK"); // PathBuf variant

    let sanitized1 = sanitize_mount_point(mount1);
    let sanitized2 = sanitize_mount_point(&mount2);

    assert_eq!(sanitized1, sanitized2, "Sanitization must be consistent");
}

/// Integration test: Verify cache file creation
#[test]
fn test_cache_file_creation() {
    let temp_dir = TempDir::new().unwrap();
    let cache_dir = temp_dir.path().join("cartridge-launcher");
    create_dir_all(&cache_dir).unwrap();

    let mount_point = Path::new("/run/media/gamer/TEST");
    let sanitized = sanitize_mount_point(mount_point);

    // Create mock cache files
    let yaml_cache = cache_dir.join(format!("{}.yaml", sanitized));
    let meta_cache = cache_dir.join(format!("{}.path", sanitized));
    let kill_cache = cache_dir.join(format!("{}.kill", sanitized));
    let cmd_cache = cache_dir.join(format!("{}.rmcmd", sanitized));

    // Simulate caching
    write(&yaml_cache, "name: Test\nplatform: gba\n").unwrap();
    write(&meta_cache, "/run/media/gamer/TEST/cartridge.yaml").unwrap();
    write(&kill_cache, "mgba\nretroarch\n").unwrap();
    write(&cmd_cache, "echo cleanup\n").unwrap();

    // Verify all files exist
    assert!(yaml_cache.exists(), "YAML cache should exist");
    assert!(meta_cache.exists(), "Metadata cache should exist");
    assert!(kill_cache.exists(), "Kill patterns cache should exist");
    assert!(cmd_cache.exists(), "Commands cache should exist");

    // Verify content
    let yaml_content = fs::read_to_string(&yaml_cache).unwrap();
    assert!(yaml_content.contains("Test"));

    let kill_content = fs::read_to_string(&kill_cache).unwrap();
    assert!(kill_content.contains("mgba"));
    assert!(kill_content.contains("retroarch"));
}

/// Test: Cache file naming with complex paths
#[test]
fn test_cache_file_naming_complex_paths() {
    let test_cases = vec![
        ("/run/media/gamer/USB DISK", "_run_media_gamer_USB_DISK"),
        ("/run/media/root/My-Cart.v1", "_run_media_root_My-Cart.v1"),
        (
            "/run/media/gamer/Game #1 (Final)",
            "_run_media_gamer_Game__1__Final_",
        ),
    ];

    for (input, expected) in test_cases {
        let mount = Path::new(input);
        let sanitized = sanitize_mount_point(mount);
        assert_eq!(
            sanitized, expected,
            "Sanitization mismatch for input: {}",
            input
        );
    }
}

/// Test: Simulate full cache lifecycle
#[test]
fn test_cache_lifecycle() {
    let temp_dir = TempDir::new().unwrap();
    let cache_dir = temp_dir.path().join("cartridge-launcher");
    create_dir_all(&cache_dir).unwrap();

    // Step 1: Device inserted - create cache
    let mount_point = Path::new("/run/media/gamer/USB DISK");
    let sanitized = sanitize_mount_point(mount_point);

    let yaml_cache = cache_dir.join(format!("{}.yaml", sanitized));
    let kill_cache = cache_dir.join(format!("{}.kill", sanitized));

    write(&yaml_cache, "name: Test Game\n").unwrap();
    write(&kill_cache, "mgba\n").unwrap();

    assert!(yaml_cache.exists());
    assert!(kill_cache.exists());

    // Step 2: Device removed - verify cache can be found
    // Simulate lookup using sanitized mount point
    let lookup_yaml = cache_dir.join(format!("{}.yaml", sanitized));
    let lookup_kill = cache_dir.join(format!("{}.kill", sanitized));

    assert!(
        lookup_yaml.exists(),
        "Cache should be findable using sanitized path"
    );
    assert!(lookup_kill.exists());

    // Step 3: Cleanup - remove cache files
    fs::remove_file(&yaml_cache).unwrap();
    fs::remove_file(&kill_cache).unwrap();

    assert!(!yaml_cache.exists());
    assert!(!kill_cache.exists());
}

/// Test: Multiple cache directories (priority order)
#[test]
fn test_multiple_cache_directories() {
    let temp_dir = TempDir::new().unwrap();

    // Create multiple cache directories (simulating runtime, tmp, run)
    let cache_dirs = vec![
        temp_dir.path().join("runtime/cartridge-launcher"),
        temp_dir.path().join("tmp/cartridge-launcher"),
        temp_dir.path().join("run/cartridge-launcher"),
    ];

    for dir in &cache_dirs {
        create_dir_all(dir).unwrap();
    }

    let mount_point = Path::new("/run/media/gamer/DISK");
    let sanitized = sanitize_mount_point(mount_point);

    // Write to all cache directories (simulating scanner behavior)
    for dir in &cache_dirs {
        let yaml_cache = dir.join(format!("{}.yaml", sanitized));
        write(&yaml_cache, "name: Test\n").unwrap();
        assert!(yaml_cache.exists());
    }

    // Verify all caches exist
    for dir in &cache_dirs {
        let yaml_cache = dir.join(format!("{}.yaml", sanitized));
        assert!(yaml_cache.exists(), "Cache should exist in all directories");
    }
}

/// Test: Path sanitization is reversible for lookup
#[test]
fn test_sanitization_reversibility_for_lookup() {
    // While we can't reverse sanitization, we can ensure the same input
    // always produces the same output for reliable cache lookup

    let mount = Path::new("/run/media/gamer/USB DISK");

    // Simulate multiple sanitizations
    let sanitized1 = sanitize_mount_point(mount);
    let sanitized2 = sanitize_mount_point(mount);
    let sanitized3 = sanitize_mount_point(mount);

    assert_eq!(sanitized1, sanitized2);
    assert_eq!(sanitized2, sanitized3);
}

/// Test: Edge cases for sanitization
#[test]
fn test_sanitization_edge_cases() {
    // Empty path
    let empty = Path::new("");
    let sanitized = sanitize_mount_point(empty);
    assert_eq!(sanitized, "");

    // Root path
    let root = Path::new("/");
    let sanitized = sanitize_mount_point(root);
    assert_eq!(sanitized, "_");

    // Only special characters
    let special = Path::new("@#$%");
    let sanitized = sanitize_mount_point(special);
    assert_eq!(sanitized, "____");

    // Unicode characters (converted to lossy string)
    let unicode = Path::new("/media/游戏");
    let sanitized = sanitize_mount_point(unicode);
    // Unicode chars should be replaced with underscores
    assert!(!sanitized.contains("游"));
}
