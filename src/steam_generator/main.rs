mod generator;
mod manifest_parser;
mod steam_library;

use anyhow::{bail, Context, Result};
use clap::Parser;
use colored::*;
use generator::{generate_game, GenerationOptions};
use manifest_parser::parse_manifest;
use std::collections::HashSet;
use std::fs;
use std::path::PathBuf;
use steam_library::{discover_libraries, find_manifests};

#[derive(Parser, Debug)]
#[command(name = "steam-cartridge-generator")]
#[command(about = "Generate cartridge files for your Steam library")]
struct Args {
    /// Output directory for generated cartridges
    #[arg(short, long, default_value = "steam-cartridges")]
    output: PathBuf,

    /// Optional custom Steam install directory
    #[arg(long, value_name = "PATH")]
    steam_dir: Option<PathBuf>,

    /// Only include specific app IDs (comma separated)
    #[arg(long, value_name = "IDS")]
    app_ids: Option<String>,

    /// Case-insensitive substring filter for game names
    #[arg(long, value_name = "PATTERN")]
    name_filter: Option<String>,

    /// Only include installed games
    #[arg(long, default_value_t = true, action = clap::ArgAction::Set)]
    installed_only: bool,

    /// Preview actions without writing files
    #[arg(long)]
    dry_run: bool,

    /// Enable verbose logging
    #[arg(short, long)]
    verbose: bool,

    /// Overwrite existing cartridge directories
    #[arg(long)]
    force: bool,
}

fn main() -> Result<()> {
    let args = Args::parse();

    init_logging(args.verbose);

    let app_id_filter = parse_app_ids(&args.app_ids)?;
    let name_filter = args.name_filter.as_ref().map(|s| s.to_lowercase());

    let libraries = discover_libraries(args.steam_dir.clone())?;
    println!(
        "{} Found {} Steam librar{}",
        "✓".green().bold(),
        libraries.len(),
        if libraries.len() == 1 { "y" } else { "ies" }
    );
    if args.verbose {
        for lib in &libraries {
            println!("    {}", lib.steamapps.display());
        }
    }

    let mut manifest_paths = Vec::new();
    for library in &libraries {
        let mut manifests = find_manifests(library)?;
        manifest_paths.append(&mut manifests);
    }

    if manifest_paths.is_empty() {
        bail!("No Steam app manifests found. Try specifying --steam-dir.");
    }

    println!(
        "{} Scanning {} manifest{}",
        "→".cyan().bold(),
        manifest_paths.len(),
        if manifest_paths.len() == 1 { "" } else { "s" }
    );

    let mut games = Vec::new();
    for path in manifest_paths {
        match parse_manifest(&path) {
            Ok(game) => games.push(game),
            Err(err) => eprintln!(
                "{} Failed to parse {}: {}",
                "!".yellow(),
                path.display(),
                err
            ),
        }
    }

    let filtered: Vec<_> = games
        .into_iter()
        .filter(|game| {
            if args.installed_only && !game.installed() {
                return false;
            }

            if let Some(filter) = &app_id_filter {
                if !filter.contains(&game.appid) {
                    return false;
                }
            }

            if let Some(filter) = &name_filter {
                if !game.name.to_lowercase().contains(filter) {
                    return false;
                }
            }

            true
        })
        .collect();

    if filtered.is_empty() {
        bail!("No games matched the provided filters.");
    }

    let opts = GenerationOptions {
        output_dir: args.output.clone(),
        dry_run: args.dry_run,
        force: args.force,
        verbose: args.verbose,
    };

    if !opts.dry_run {
        fs::create_dir_all(&opts.output_dir)
            .with_context(|| format!("Failed to create {}", opts.output_dir.display()))?;
    }

    println!(
        "{} Generating {} cartridge{} in {}",
        "→".cyan().bold(),
        filtered.len(),
        if filtered.len() == 1 { "" } else { "s" },
        opts.output_dir.display()
    );

    let mut used_names = HashSet::new();
    let mut generated = 0usize;

    for (idx, game) in filtered.iter().enumerate() {
        match generate_game(game, &opts, &mut used_names) {
            Ok(path) => {
                generated += 1;
                println!(
                    "[{}/{}] {} {} ({})",
                    idx + 1,
                    filtered.len(),
                    "✓".green().bold(),
                    game.name,
                    path.file_name().unwrap().to_string_lossy()
                );
            }
            Err(err) => eprintln!(
                "[{}/{}] {} {} ({})",
                idx + 1,
                filtered.len(),
                "✗".red().bold(),
                game.name,
                err
            ),
        }
    }

    println!(
        "{} Generated {} cartridge{}{}",
        "✓".green().bold(),
        generated,
        if generated == 1 { "" } else { "s" },
        if opts.dry_run {
            " (dry run: no files written)"
        } else {
            ""
        }
    );

    Ok(())
}

fn parse_app_ids(raw: &Option<String>) -> Result<Option<HashSet<u64>>> {
    let Some(raw_ids) = raw else {
        return Ok(None);
    };

    let mut ids = HashSet::new();
    for part in raw_ids.split(',') {
        let trimmed = part.trim();
        if trimmed.is_empty() {
            continue;
        }

        let id = trimmed
            .parse::<u64>()
            .with_context(|| format!("Invalid app id: {}", trimmed))?;
        ids.insert(id);
    }

    Ok(Some(ids))
}

fn init_logging(verbose: bool) {
    let level = if verbose { "debug" } else { "warn" };
    let _ = env_logger::Builder::from_env(env_logger::Env::default().default_filter_or(level))
        .format_timestamp(None)
        .try_init();
}
