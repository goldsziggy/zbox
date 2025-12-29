use anyhow::{anyhow, Context, Result};
use glob::glob;
use keyvalues_parser::{Obj, Value, Vdf};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

/// Represents a Steam library's `steamapps` directory.
#[derive(Debug, Clone)]
pub struct SteamLibrary {
    pub steamapps: PathBuf,
}

impl SteamLibrary {
    pub fn library_file(&self) -> PathBuf {
        self.steamapps.join("libraryfolders.vdf")
    }
}

pub fn discover_libraries(custom_dir: Option<PathBuf>) -> Result<Vec<SteamLibrary>> {
    let mut candidates = Vec::new();

    if let Some(dir) = custom_dir {
        candidates.push(as_steamapps(dir));
    } else if let Some(home) = dirs::home_dir() {
        candidates.push(home.join(".steam/steam/steamapps"));
        candidates.push(home.join(".local/share/Steam/steamapps"));
    }

    let mut found = Vec::new();
    let mut seen = HashSet::new();

    for steamapps in candidates {
        if !steamapps.exists() {
            continue;
        }

        add_library(&steamapps, &mut found, &mut seen);

        let library_file = steamapps.join("libraryfolders.vdf");
        if library_file.exists() {
            for extra in parse_library_folders(&library_file)? {
                add_library(&extra.steamapps, &mut found, &mut seen);
            }
        }
    }

    if found.is_empty() {
        Err(anyhow!(
            "Steam not found. Use --steam-dir to specify the install path."
        ))
    } else {
        Ok(found)
    }
}

pub fn find_manifests(library: &SteamLibrary) -> Result<Vec<PathBuf>> {
    let pattern = library.steamapps.join("appmanifest_*.acf");
    let pattern_str = pattern.to_string_lossy().to_string();

    let mut manifests = Vec::new();
    for entry in glob(&pattern_str).context("Failed to scan Steam appmanifest files")? {
        match entry {
            Ok(path) => manifests.push(path),
            Err(err) => eprintln!("Failed to read manifest entry: {}", err),
        }
    }

    Ok(manifests)
}

fn add_library(path: &Path, found: &mut Vec<SteamLibrary>, seen: &mut HashSet<String>) {
    let normalized = normalize(path);
    if seen.insert(normalized) {
        found.push(SteamLibrary {
            steamapps: path.to_path_buf(),
        });
    }
}

fn parse_library_folders(path: &Path) -> Result<Vec<SteamLibrary>> {
    let contents =
        fs::read_to_string(path).with_context(|| format!("Failed to read {}", path.display()))?;
    let vdf =
        Vdf::parse(&contents).with_context(|| format!("Failed to parse {}", path.display()))?;

    let mut libraries = Vec::new();
    let root = match vdf.value.get_obj() {
        Some(obj) => obj,
        None => return Ok(libraries),
    };

    for (key, values) in root.iter() {
        if !key.chars().all(|c| c.is_ascii_digit()) {
            continue;
        }

        let Some(obj) = values.first().and_then(Value::get_obj) else {
            continue;
        };

        if let Some(path) = path_field(obj, "path") {
            libraries.push(SteamLibrary {
                steamapps: PathBuf::from(path).join("steamapps"),
            });
        }
    }

    Ok(libraries)
}

fn path_field<'a>(obj: &'a Obj<'a>, key: &str) -> Option<&'a str> {
    obj.get(key)?.first()?.get_str()
}

fn as_steamapps(path: PathBuf) -> PathBuf {
    if path.ends_with("steamapps") {
        path
    } else {
        path.join("steamapps")
    }
}

fn normalize(path: &Path) -> String {
    path.to_string_lossy().to_string()
}
