use crate::manifest_parser::GameManifest;
use anyhow::{anyhow, Context, Result};
use colored::*;
use std::collections::HashSet;
use std::fs;
use std::path::PathBuf;

use cartridge_launcher::{CartridgeConfig, PlatformConfig, SteamConfig, CARTRIDGE_VERSION};

#[derive(Debug, Clone)]
pub struct GenerationOptions {
    pub output_dir: PathBuf,
    pub dry_run: bool,
    pub force: bool,
    pub verbose: bool,
}

pub fn generate_game(
    game: &GameManifest,
    opts: &GenerationOptions,
    used_names: &mut HashSet<String>,
) -> Result<PathBuf> {
    let dir_name = unique_dir_name(&game.name, game.appid, used_names);
    let target_dir = opts.output_dir.join(dir_name);

    if target_dir.exists() && !opts.force {
        return Err(anyhow!(
            "Output directory already exists: {}",
            target_dir.display()
        ));
    }

    if opts.dry_run {
        return Ok(target_dir);
    }

    fs::create_dir_all(&target_dir)
        .with_context(|| format!("Failed to create {}", target_dir.display()))?;

    let config = CartridgeConfig {
        version: CARTRIDGE_VERSION.to_string(),
        name: game.name.clone(),
        platform: "steam".to_string(),
        platform_config: PlatformConfig::Steam {
            steam: SteamConfig {
                appid: game.appid,
                launch_options: None,
            },
        },
        default: None,
        metadata: None,
        pre_launch: None,
        post_exit: None,
        chimera_session: None,
        on_remove: None,
    };

    let yaml = serde_yaml::to_string(&config).context("Failed to serialize cartridge.yaml")?;
    fs::write(target_dir.join("cartridge.yaml"), yaml).with_context(|| {
        format!(
            "Failed to write {}",
            target_dir.join("cartridge.yaml").display()
        )
    })?;

    fs::write(
        target_dir.join("chimera-remote.url"),
        format!("{}", game.appid),
    )
    .with_context(|| {
        format!(
            "Failed to write {}",
            target_dir.join("chimera-remote.url").display()
        )
    })?;

    if opts.verbose {
        println!("  {} {}", "generated".green().bold(), target_dir.display());
    }

    Ok(target_dir)
}

pub fn sanitize_dir_name(name: &str) -> String {
    let mut sanitized = String::new();
    for ch in name.chars() {
        if ch.is_ascii_alphanumeric() || ch == '_' || ch == '-' || ch == '.' {
            sanitized.push(ch);
        } else if ch.is_ascii_whitespace() {
            sanitized.push('_');
        }
    }

    sanitized.trim_matches('_').to_string()
}

fn unique_dir_name(name: &str, appid: u64, used: &mut HashSet<String>) -> String {
    let base = {
        let s = sanitize_dir_name(name);
        if s.is_empty() {
            format!("steam_{}", appid)
        } else {
            s
        }
    };

    let mut candidate = base.clone();
    if used.contains(&candidate) {
        candidate = format!("{}_{}", base, appid);
    }

    let mut counter = 1;
    while used.contains(&candidate) {
        counter += 1;
        candidate = format!("{}_{}", base, counter);
    }

    used.insert(candidate.clone());
    candidate
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitizes_basic_names() {
        assert_eq!(sanitize_dir_name("Portal 2"), "Portal_2");
        assert_eq!(sanitize_dir_name("Team Fortress 2"), "Team_Fortress_2");
        assert_eq!(sanitize_dir_name("Crash/Drive?"), "CrashDrive");
    }

    #[test]
    fn de_dupes_names() {
        let mut used = HashSet::new();
        let opts = GenerationOptions {
            output_dir: PathBuf::from("out"),
            dry_run: true,
            force: false,
            verbose: false,
        };

        let game = GameManifest {
            appid: 1,
            name: "Portal 2".into(),
            installdir: None,
            state_flags: 4,
            manifest_path: PathBuf::new(),
        };

        let dir1 = unique_dir_name(&game.name, game.appid, &mut used);
        let dir2 = unique_dir_name(&game.name, game.appid, &mut used);

        assert_eq!(dir1, "Portal_2");
        assert_eq!(dir2, "Portal_2_1");
        assert!(opts.dry_run); // silence unused warnings in test
    }
}
