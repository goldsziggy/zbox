use clap::Parser;
use colored::*;
use std::io::{self, Write};

#[derive(Parser)]
#[command(name = "cartridge-creator")]
#[command(about = "Interactive tool to create cartridge.yaml files")]
struct Args {
    /// Output path for cartridge.yaml
    #[arg(short, long, default_value = "cartridge.yaml")]
    output: String,
}

fn main() {
    let args = Args::parse();

    println!("{}", "Cartridge Creator".cyan().bold());
    println!("Create a cartridge.yaml file interactively\n");

    // Get basic info
    let name = prompt("Game name: ");
    let platform = prompt_choice(
        "Platform: ",
        &["steam", "retroarch", "mame", "dolphin", "pcsx2"],
    );

    // Platform-specific configuration
    let yaml = match platform.as_str() {
        "steam" => create_steam_cartridge(&name),
        "retroarch" => create_retroarch_cartridge(&name),
        "mame" => create_mame_cartridge(&name),
        "dolphin" | "pcsx2" => create_emulator_cartridge(&name, &platform),
        _ => {
            eprintln!("Unsupported platform");
            std::process::exit(1);
        }
    };

    // Write to file
    std::fs::write(&args.output, yaml).unwrap();

    println!(
        "\n{} Cartridge created: {}",
        "✓".green().bold(),
        args.output.bold()
    );
}

fn prompt(msg: &str) -> String {
    print!("{}", msg);
    io::stdout().flush().unwrap();
    let mut input = String::new();
    io::stdin().read_line(&mut input).unwrap();
    input.trim().to_string()
}

fn prompt_choice(msg: &str, choices: &[&str]) -> String {
    println!("{}", msg);
    for (i, choice) in choices.iter().enumerate() {
        println!("  {}. {}", i + 1, choice);
    }
    print!("Choose (1-{}): ", choices.len());
    io::stdout().flush().unwrap();

    let mut input = String::new();
    io::stdin().read_line(&mut input).unwrap();
    let choice = input.trim().parse::<usize>().unwrap_or(1);

    choices.get(choice - 1).unwrap_or(&choices[0]).to_string()
}

fn create_steam_cartridge(name: &str) -> String {
    let appid = prompt("Steam App ID: ");
    let launch_options = prompt("Launch options (optional): ");

    let launch_opts = if launch_options.is_empty() {
        String::new()
    } else {
        format!("\n  launch_options: \"{}\"", launch_options)
    };

    format!(
        r#"version: "1.0"
name: "{}"
platform: "steam"

steam:
  appid: {}{}
"#,
        name, appid, launch_opts
    )
}

fn create_retroarch_cartridge(name: &str) -> String {
    let core = prompt("RetroArch core (e.g., mgba_libretro): ");
    let rom = prompt("ROM path (relative to USB root): ");

    format!(
        r#"version: "1.0"
name: "{}"
platform: "retroarch"

retroarch:
  core: "{}"
  rom: "{}"
"#,
        name, core, rom
    )
}

fn create_mame_cartridge(name: &str) -> String {
    let rom = prompt("MAME ROM name (e.g., pacman): ");

    format!(
        r#"version: "1.0"
name: "{}"
platform: "mame"

mame:
  rom: "{}"
"#,
        name, rom
    )
}

fn create_emulator_cartridge(name: &str, platform: &str) -> String {
    let binary = prompt(&format!("Emulator binary (e.g., {}): ", platform));
    let rom = prompt("ROM/ISO path (relative to USB root): ");
    let args = prompt("Launch arguments (e.g., -b -e ${{ROM}}): ");

    format!(
        r#"version: "1.0"
name: "{}"
platform: "{}"

emulator:
  binary: "{}"
  rom: "{}"
  args: [{}]
"#,
        name,
        platform,
        binary,
        rom,
        args.split_whitespace()
            .map(|a| format!("\"{}\"", a))
            .collect::<Vec<_>>()
            .join(", ")
    )
}
