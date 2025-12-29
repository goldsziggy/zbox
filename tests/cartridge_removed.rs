use assert_cmd::Command;
use std::fs::{self, create_dir_all, write};
use std::path::{Path, PathBuf};
use tempfile::TempDir;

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

/// Create stubbed system binaries in `bin_dir` to isolate the bash script behavior.
fn install_stubs(bin_dir: &Path, mounts: &[PathBuf]) {
    let mounts_joined = mounts
        .iter()
        .map(|p| p.to_string_lossy().into_owned())
        .collect::<Vec<_>>()
        .join("\n");
    let write_stub = |name: &str, body: &str| {
        let path = bin_dir.join(name);
        write(&path, body).unwrap();
        let mut perms = fs::metadata(&path).unwrap().permissions();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            perms.set_mode(0o755);
        }
        fs::set_permissions(&path, perms).unwrap();
    };

    // findmnt: only supports the used forms (-rn -o TARGET) and echoes FAKE_MOUNTS
    write_stub(
        "findmnt",
        &format!(
            "#!/usr/bin/env bash\nif [ \"$1\" = \"-rn\" ] && [ \"$2\" = \"-o\" ] && [ \"$3\" = \"TARGET\" ]; then printf '%s\\n' \"{}\"; exit 0; fi\nif [ \"$1\" = \"-nr\" ] && [ \"$2\" = \"-o\" ] && [ \"$3\" = \"TARGET\" ]; then printf '%s\\n' \"{}\"; exit 0; fi\nexit 0\n",
            mounts_joined, mounts_joined
        ),
    );

    // mountpoint: returns 0 if arg matches one of the mounts
    write_stub(
        "mountpoint",
        &format!(
            "#!/usr/bin/env bash\nfor m in {}; do if [ \"$1\" = \"$m\" ]; then exit 0; fi; done; exit 1\n",
            mounts
                .iter()
                .map(|p| format!("\"{}\"", p.to_string_lossy()))
                .collect::<Vec<_>>()
                .join(" ")
        ),
    );

    // logger: echo for visibility
    write_stub("logger", "#!/usr/bin/env bash\necho \"$@\"\n");

    // timeout: drop first arg if it looks like a duration, then exec
    write_stub(
        "timeout",
        "#!/usr/bin/env bash\nif [[ \"$1\" =~ ^[0-9]+(s)?$ ]]; then shift; fi\nexec \"$@\"\n",
    );

    // gdbus/udevadm/blkid/pgrep/pkill: no-ops
    for name in ["gdbus", "udevadm", "blkid", "pgrep", "pkill"] {
        write_stub(name, "#!/usr/bin/env bash\nexit 0\n");
    }
}

fn base_env(bin_dir: &Path, app_track: &Path, mounts: &[PathBuf]) -> Vec<(String, String)> {
    vec![
        ("PATH".into(), format!("{}:{}", bin_dir.display(), std::env::var("PATH").unwrap())),
        ("CARTRIDGE_REMOVAL_DELAY".into(), "0".into()),
        ("CARTRIDGE_APP_TRACK_DIR".into(), app_track.display().to_string()),
        ("FAKE_MOUNTS".into(), mounts.iter().map(|p| p.to_string_lossy()).collect::<Vec<_>>().join("\n")),
    ]
}

fn cache_paths(cache_dir: &Path, mount: &Path) -> (PathBuf, PathBuf) {
    let sanitized = sanitize_mount_point(mount);
    (
        cache_dir.join(format!("{}.yaml", sanitized)),
        cache_dir.join(format!("{}.path", sanitized)),
    )
}

#[test]
fn skips_cleanup_when_marker_present_anywhere() {
    let temp = TempDir::new().unwrap();
    let bin_dir = temp.path().join("bin");
    let cache_dir = PathBuf::from("/tmp/cartridge-launcher");
    let app_track = temp.path().join("app-track");
    create_dir_all(&bin_dir).unwrap();
    create_dir_all(&cache_dir).unwrap();
    create_dir_all(&app_track).unwrap();

    // Mounts: marker on /run/media/gamer/USB1, removal triggered for USB2
    let marker_mount = temp.path().join("run/media/gamer/USB1");
    let target_mount = temp.path().join("run/media/gamer/USB2");
    create_dir_all(&marker_mount).unwrap();
    create_dir_all(&target_mount).unwrap();
    write(marker_mount.join("cartridge.yaml"), "name: Marker\n").unwrap();

    install_stubs(&bin_dir, &[marker_mount.clone(), target_mount.clone()]);

    // Place cache for target
    let (yaml_cache, _) = cache_paths(&cache_dir, &target_mount);
    write(&yaml_cache, "name: Test\n").unwrap();

    Command::new("bash")
        .arg("scripts/cartridge-removed.sh")
        .arg(target_mount.to_string_lossy().to_string())
        .envs(base_env(
            &bin_dir,
            &app_track,
            &[marker_mount.clone(), target_mount.clone()],
        ))
        .assert()
        .success();

    // Sentinel should not be created, cache should remain
    let sentinel = app_track.join(format!("{}.orphan", sanitize_mount_point(&target_mount)));
    assert!(!sentinel.exists(), "Sentinel should not be created when markers are present");
    assert!(yaml_cache.exists(), "Cache should not be removed when markers are present");
}

#[test]
fn orphan_requires_two_passes_before_cleanup() {
    let temp = TempDir::new().unwrap();
    let bin_dir = temp.path().join("bin");
    let cache_dir = PathBuf::from("/tmp/cartridge-launcher");
    let app_track = temp.path().join("app-track");
    create_dir_all(&bin_dir).unwrap();
    create_dir_all(&cache_dir).unwrap();
    create_dir_all(&app_track).unwrap();

    let target_mount = temp.path().join("run/media/gamer/USB3");
    create_dir_all(&target_mount).unwrap();

    install_stubs(&bin_dir, &[]);

    // Place cache for target
    let (yaml_cache, meta_cache) = cache_paths(&cache_dir, &target_mount);
    write(&yaml_cache, "name: Test\n").unwrap();
    write(&meta_cache, target_mount.join("cartridge.yaml").to_string_lossy().to_string()).unwrap();

    let sentinel = app_track.join(format!("{}.orphan", sanitize_mount_point(&target_mount)));

    // First pass: should mark orphan and keep cache
    Command::new("bash")
        .arg("scripts/cartridge-removed.sh")
        .arg(target_mount.to_string_lossy().to_string())
        .envs(base_env(&bin_dir, &app_track, &[]))
        .assert()
        .success();

    assert!(sentinel.exists(), "First orphan detection should create sentinel");
    assert!(yaml_cache.exists(), "Cache should remain after first orphan detection");

    // Second pass: should clear sentinel and clean cache
    Command::new("bash")
        .arg("scripts/cartridge-removed.sh")
        .arg(target_mount.to_string_lossy().to_string())
        .envs(base_env(&bin_dir, &app_track, &[]))
        .assert()
        .success();

    assert!(!sentinel.exists(), "Sentinel should be removed on confirmed orphan cleanup");
    assert!(!yaml_cache.exists(), "Cache should be cleaned on confirmed orphan");
}

#[test]
fn mount_still_mounted_skips_cleanup() {
    let temp = TempDir::new().unwrap();
    let bin_dir = temp.path().join("bin");
    let cache_dir = PathBuf::from("/tmp/cartridge-launcher");
    let app_track = temp.path().join("app-track");
    create_dir_all(&bin_dir).unwrap();
    create_dir_all(&cache_dir).unwrap();
    create_dir_all(&app_track).unwrap();

    let target_mount = temp.path().join("run/media/gamer/USB4");
    create_dir_all(&target_mount).unwrap();

    install_stubs(&bin_dir, &[target_mount.clone()]);

    let (yaml_cache, _) = cache_paths(&cache_dir, &target_mount);
    write(&yaml_cache, "name: Test\n").unwrap();

    Command::new("bash")
        .arg("scripts/cartridge-removed.sh")
        .arg(target_mount.to_string_lossy().to_string())
        .envs(base_env(&bin_dir, &app_track, &[target_mount.clone()]))
        .assert()
        .success();

    let sentinel = app_track.join(format!("{}.orphan", sanitize_mount_point(&target_mount)));
    assert!(!sentinel.exists(), "No sentinel when mount is still mounted");
    assert!(yaml_cache.exists(), "Cache should remain when mount is still mounted");
}
