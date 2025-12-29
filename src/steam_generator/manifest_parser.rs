use anyhow::{anyhow, Context, Result};
use keyvalues_parser::{Obj, Value, Vdf};
use std::fs;
use std::path::{Path, PathBuf};

/// Parsed data from a Steam `appmanifest_*.acf` file.
#[derive(Debug, Clone)]
pub struct GameManifest {
    pub appid: u64,
    pub name: String,
    pub installdir: Option<String>,
    pub state_flags: u32,
    pub manifest_path: PathBuf,
}

impl GameManifest {
    pub fn installed(&self) -> bool {
        self.state_flags & 4 != 0
    }
}

pub fn parse_manifest(path: &Path) -> Result<GameManifest> {
    let contents = fs::read_to_string(path)
        .with_context(|| format!("Failed to read manifest {}", path.display()))?;

    let vdf =
        Vdf::parse(&contents).with_context(|| format!("Failed to parse {}", path.display()))?;
    let root = vdf
        .value
        .get_obj()
        .ok_or_else(|| anyhow!("Manifest root is not an object"))?;

    let app_state = first_value(root, "AppState")
        .and_then(Value::get_obj)
        .ok_or_else(|| anyhow!("Missing AppState section"))?;

    let appid = parse_appid(required_field(app_state, "appid")?)?;
    let name = optional_field(app_state, "name")
        .unwrap_or("Unknown")
        .to_string();
    let installdir = optional_field(app_state, "installdir").map(str::to_string);
    let state_flags = optional_field(app_state, "StateFlags")
        .and_then(|s| s.parse::<u32>().ok())
        .unwrap_or(0);

    Ok(GameManifest {
        appid,
        name,
        installdir,
        state_flags,
        manifest_path: path.to_path_buf(),
    })
}

fn parse_appid(raw: &str) -> Result<u64> {
    raw.parse::<u64>()
        .with_context(|| format!("Invalid appid value: {}", raw))
}

fn first_value<'a>(obj: &'a Obj<'a>, key: &str) -> Option<&'a Value<'a>> {
    obj.get(key)?.first()
}

fn required_field<'a>(obj: &'a Obj<'a>, key: &str) -> Result<&'a str> {
    first_value(obj, key)
        .and_then(Value::get_str)
        .ok_or_else(|| anyhow!("Missing required field {}", key))
}

fn optional_field<'a>(obj: &'a Obj<'a>, key: &str) -> Option<&'a str> {
    first_value(obj, key).and_then(Value::get_str)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = r#"
"AppState"
{
    "appid"      "620"
    "name"       "Portal 2"
    "StateFlags" "4"
    "installdir" "Portal 2"
}
"#;

    #[test]
    fn parses_manifest() {
        let tmp = tempfile::NamedTempFile::new().unwrap();
        fs::write(tmp.path(), SAMPLE).unwrap();

        let manifest = parse_manifest(tmp.path()).unwrap();

        assert_eq!(manifest.appid, 620);
        assert_eq!(manifest.name, "Portal 2");
        assert_eq!(manifest.installdir.as_deref(), Some("Portal 2"));
        assert!(manifest.installed());
    }
}
