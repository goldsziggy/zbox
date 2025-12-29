mod settings_ui;

use eframe::egui;
use rfd::FileDialog;
use serde_yaml;
use std::path::PathBuf;

use cartridge_launcher::{
    utils::{DetectedPlatform, PlatformDetector, UserConfig},
    CartridgeConfig, EmulatorConfig, MameConfig, Metadata, PlatformConfig, RetroArchConfig,
    SteamConfig,
};

fn main() -> eframe::Result {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([800.0, 600.0])
            .with_min_inner_size([600.0, 400.0]),
        ..Default::default()
    };

    eframe::run_native(
        "Cartridge Creator",
        options,
        Box::new(|_cc| Ok(Box::new(CartridgeCreatorApp::default()))),
    )
}

#[derive(PartialEq, Clone, Copy)]
enum Platform {
    Steam,
    RetroArch,
    Mame,
    Dolphin,
    PCSX2,
    PPSSPP,
}

impl Platform {
    fn as_str(&self) -> &str {
        match self {
            Platform::Steam => "steam",
            Platform::RetroArch => "retroarch",
            Platform::Mame => "mame",
            Platform::Dolphin => "dolphin",
            Platform::PCSX2 => "pcsx2",
            Platform::PPSSPP => "ppsspp",
        }
    }

    fn display_name(&self) -> &str {
        match self {
            Platform::Steam => "Steam",
            Platform::RetroArch => "RetroArch",
            Platform::Mame => "MAME",
            Platform::Dolphin => "Dolphin (GameCube/Wii)",
            Platform::PCSX2 => "PCSX2 (PlayStation 2)",
            Platform::PPSSPP => "PPSSPP (PSP)",
        }
    }

    fn all() -> Vec<Platform> {
        vec![
            Platform::Steam,
            Platform::RetroArch,
            Platform::Mame,
            Platform::Dolphin,
            Platform::PCSX2,
            Platform::PPSSPP,
        ]
    }
}

struct CartridgeCreatorApp {
    // Basic fields
    name: String,
    platform: Platform,

    // Steam fields
    steam_appid: String,
    steam_launch_options: String,

    // RetroArch fields
    retroarch_core: String,
    retroarch_rom: String,
    retroarch_config: String,

    // Emulator fields
    emulator_binary: String,
    emulator_rom: String,
    emulator_args: String,

    // MAME fields
    mame_rom: String,
    mame_bios: String,
    mame_args: String,

    // Metadata (optional)
    description: String,
    publisher: String,
    year: String,

    // UI state
    yaml_preview: String,
    validation_message: String,
    validation_ok: bool,

    // Platform detection and config
    detected_platforms: Vec<DetectedPlatform>,
    user_config: UserConfig,
    show_settings: bool,

    // Settings UI state
    new_custom_platform_name: String,
    new_custom_platform_binary: String,
    new_custom_platform_path: String,
}

impl Default for CartridgeCreatorApp {
    fn default() -> Self {
        let detector = PlatformDetector::new();
        let detected_platforms = detector.detect_platforms();
        let user_config = UserConfig::load();

        Self {
            name: String::new(),
            platform: Platform::Steam,
            steam_appid: String::new(),
            steam_launch_options: String::new(),
            retroarch_core: String::new(),
            retroarch_rom: String::new(),
            retroarch_config: String::new(),
            emulator_binary: String::new(),
            emulator_rom: String::new(),
            emulator_args: String::new(),
            mame_rom: String::new(),
            mame_bios: String::new(),
            mame_args: String::new(),
            description: String::new(),
            publisher: String::new(),
            year: String::new(),
            yaml_preview: String::new(),
            validation_message: String::new(),
            validation_ok: false,
            detected_platforms,
            user_config,
            show_settings: false,
            new_custom_platform_name: String::new(),
            new_custom_platform_binary: String::new(),
            new_custom_platform_path: String::new(),
        }
    }
}

impl CartridgeCreatorApp {
    fn build_config(&self) -> Result<CartridgeConfig, String> {
        if self.name.trim().is_empty() {
            return Err("Game name is required".to_string());
        }

        let platform_config = match self.platform {
            Platform::Steam => {
                let appid = self
                    .steam_appid
                    .parse::<u64>()
                    .map_err(|_| "Invalid Steam App ID (must be a number)".to_string())?;

                if appid == 0 {
                    return Err("Steam App ID cannot be 0".to_string());
                }

                PlatformConfig::Steam {
                    steam: SteamConfig {
                        appid,
                        launch_options: if self.steam_launch_options.trim().is_empty() {
                            None
                        } else {
                            Some(self.steam_launch_options.clone())
                        },
                    },
                }
            }
            Platform::RetroArch => {
                if self.retroarch_core.trim().is_empty() {
                    return Err("RetroArch core is required".to_string());
                }
                if self.retroarch_rom.trim().is_empty() {
                    return Err("ROM path is required".to_string());
                }

                PlatformConfig::RetroArch {
                    retroarch: RetroArchConfig {
                        core: self.retroarch_core.clone(),
                        rom: PathBuf::from(&self.retroarch_rom),
                        config: if self.retroarch_config.trim().is_empty() {
                            None
                        } else {
                            Some(PathBuf::from(&self.retroarch_config))
                        },
                    },
                }
            }
            Platform::Mame => {
                if self.mame_rom.trim().is_empty() {
                    return Err("MAME ROM name is required".to_string());
                }

                PlatformConfig::Mame {
                    mame: MameConfig {
                        rom: self.mame_rom.clone(),
                        bios: if self.mame_bios.trim().is_empty() {
                            None
                        } else {
                            Some(self.mame_bios.clone())
                        },
                        args: if self.mame_args.trim().is_empty() {
                            vec![]
                        } else {
                            self.mame_args
                                .split_whitespace()
                                .map(String::from)
                                .collect()
                        },
                    },
                }
            }
            Platform::Dolphin | Platform::PCSX2 | Platform::PPSSPP => {
                if self.emulator_binary.trim().is_empty() {
                    return Err("Emulator binary is required".to_string());
                }
                if self.emulator_rom.trim().is_empty() {
                    return Err("ROM/ISO path is required".to_string());
                }

                PlatformConfig::Emulator {
                    emulator: EmulatorConfig {
                        binary: self.emulator_binary.clone(),
                        rom: PathBuf::from(&self.emulator_rom),
                        args: if self.emulator_args.trim().is_empty() {
                            vec![]
                        } else {
                            self.emulator_args
                                .split_whitespace()
                                .map(String::from)
                                .collect()
                        },
                        working_dir: None,
                    },
                }
            }
        };

        let metadata = if !self.description.is_empty()
            || !self.publisher.is_empty()
            || !self.year.is_empty()
        {
            Some(Metadata {
                description: if self.description.is_empty() {
                    None
                } else {
                    Some(self.description.clone())
                },
                publisher: if self.publisher.is_empty() {
                    None
                } else {
                    Some(self.publisher.clone())
                },
                year: if self.year.is_empty() {
                    None
                } else {
                    self.year.parse::<u16>().ok()
                },
                artwork: None,
            })
        } else {
            None
        };

        Ok(CartridgeConfig {
            version: "1.0".to_string(),
            name: self.name.clone(),
            platform: self.platform.as_str().to_string(),
            platform_config,
            metadata,
            default: None,
            pre_launch: None,
            post_exit: None,
            chimera_session: None,
            on_remove: None,
        })
    }

    fn update_preview(&mut self) {
        match self.build_config() {
            Ok(config) => match serde_yaml::to_string(&config) {
                Ok(yaml) => {
                    self.yaml_preview = yaml;
                    self.validation_message = "✓ Configuration is valid".to_string();
                    self.validation_ok = true;
                }
                Err(e) => {
                    self.validation_message = format!("YAML error: {}", e);
                    self.validation_ok = false;
                }
            },
            Err(e) => {
                self.validation_message = format!("✗ {}", e);
                self.validation_ok = false;
                self.yaml_preview =
                    format!("# Error: {}\n# Fix the errors above to see preview", e);
            }
        }
    }

    fn save_cartridge(&self) {
        if let Ok(config) = self.build_config() {
            if let Some(path) = FileDialog::new()
                .set_file_name("cartridge.yaml")
                .add_filter("YAML", &["yaml", "yml"])
                .save_file()
            {
                match serde_yaml::to_string(&config) {
                    Ok(yaml) => {
                        if let Err(e) = std::fs::write(&path, yaml) {
                            eprintln!("Failed to save file: {}", e);
                        }
                    }
                    Err(e) => {
                        eprintln!("Failed to serialize YAML: {}", e);
                    }
                }
            }
        }
    }
}

impl eframe::App for CartridgeCreatorApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        // Show settings window if requested
        if self.show_settings {
            self.show_settings_window(ctx);
        }

        egui::CentralPanel::default().show(ctx, |ui| {
            // Top bar with title and settings button
            ui.horizontal(|ui| {
                ui.heading("🎮 Cartridge Creator");
                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                    if ui.button("⚙ Settings").clicked() {
                        self.show_settings = true;
                    }

                    // Show detected platforms count
                    let installed_count = self.detected_platforms.iter().filter(|p| p.installed).count();
                    let total_count = self.detected_platforms.len();
                    ui.label(format!("🎮 {}/{} platforms detected", installed_count, total_count));
                });
            });
            ui.separator();

            egui::ScrollArea::vertical().show(ui, |ui| {
                // Two columns: form on left, preview on right
                ui.columns(2, |columns| {
                    // Left column: Form
                    columns[0].group(|ui| {
                        ui.heading("Basic Information");
                        ui.add_space(10.0);

                        ui.label("Game Name:");
                        if ui.text_edit_singleline(&mut self.name).changed() {
                            self.update_preview();
                        }

                        ui.add_space(10.0);
                        ui.label("Platform:");
                        let mut changed = false;
                        egui::ComboBox::from_id_salt("platform")
                            .selected_text(self.platform.display_name())
                            .show_ui(ui, |ui| {
                                for platform in Platform::all() {
                                    if ui
                                        .selectable_value(
                                            &mut self.platform,
                                            platform,
                                            platform.display_name(),
                                        )
                                        .changed()
                                    {
                                        changed = true;
                                    }
                                }
                            });
                        if changed {
                            self.update_preview();
                        }

                        ui.add_space(20.0);
                        ui.separator();
                        ui.add_space(10.0);

                        // Platform-specific fields
                        match self.platform {
                            Platform::Steam => {
                                ui.heading("Steam Configuration");
                                ui.add_space(10.0);

                                ui.label("Steam App ID:");
                                ui.add_space(5.0);
                                if ui.text_edit_singleline(&mut self.steam_appid).changed() {
                                    self.update_preview();
                                }
                                ui.label("Find App IDs on SteamDB.info");

                                ui.add_space(10.0);
                                ui.label("Launch Options (optional):");
                                if ui
                                    .text_edit_singleline(&mut self.steam_launch_options)
                                    .changed()
                                {
                                    self.update_preview();
                                }
                            }
                            Platform::RetroArch => {
                                ui.heading("RetroArch Configuration");
                                ui.add_space(10.0);

                                ui.label("Core:");
                                if ui.text_edit_singleline(&mut self.retroarch_core).changed() {
                                    self.update_preview();
                                }
                                ui.label("e.g., mgba_libretro, nestopia_libretro");

                                ui.add_space(10.0);
                                ui.label("ROM Path:");
                                ui.horizontal(|ui| {
                                    if ui.text_edit_singleline(&mut self.retroarch_rom).changed() {
                                        self.update_preview();
                                    }
                                    if ui.button("📁").clicked() {
                                        if let Some(path) = FileDialog::new().pick_file() {
                                            self.retroarch_rom =
                                                path.to_string_lossy().to_string();
                                            self.update_preview();
                                        }
                                    }
                                });

                                ui.add_space(10.0);
                                ui.label("Config Path (optional):");
                                ui.horizontal(|ui| {
                                    if ui.text_edit_singleline(&mut self.retroarch_config).changed()
                                    {
                                        self.update_preview();
                                    }
                                    if ui.button("📁").clicked() {
                                        if let Some(path) = FileDialog::new().pick_file() {
                                            self.retroarch_config =
                                                path.to_string_lossy().to_string();
                                            self.update_preview();
                                        }
                                    }
                                });
                            }
                            Platform::Mame => {
                                ui.heading("MAME Configuration");
                                ui.add_space(10.0);

                                ui.label("ROM Name:");
                                if ui.text_edit_singleline(&mut self.mame_rom).changed() {
                                    self.update_preview();
                                }
                                ui.label("e.g., pacman, galaga (without .zip)");

                                ui.add_space(10.0);
                                ui.label("BIOS (optional):");
                                if ui.text_edit_singleline(&mut self.mame_bios).changed() {
                                    self.update_preview();
                                }

                                ui.add_space(10.0);
                                ui.label("Arguments (optional):");
                                if ui.text_edit_singleline(&mut self.mame_args).changed() {
                                    self.update_preview();
                                }
                            }
                            Platform::Dolphin | Platform::PCSX2 | Platform::PPSSPP => {
                                ui.heading(format!("{} Configuration", self.platform.display_name()));
                                ui.add_space(10.0);

                                ui.label("Emulator Binary:");

                                // Show dropdown of installed emulators + manual entry
                                let installed_emulators = self.get_installed_emulators();
                                let has_installed = !installed_emulators.is_empty();

                                ui.horizontal(|ui| {
                                    if has_installed {
                                        egui::ComboBox::from_id_salt("emulator_select")
                                            .selected_text(if self.emulator_binary.is_empty() {
                                                "Select or type..."
                                            } else {
                                                &self.emulator_binary
                                            })
                                            .show_ui(ui, |ui| {
                                                for emu in &installed_emulators {
                                                    if let Some(binary) = self.get_binary_for_platform(emu) {
                                                        let binary_name = std::path::Path::new(&binary)
                                                            .file_name()
                                                            .and_then(|s| s.to_str())
                                                            .unwrap_or(&binary);

                                                        if ui.selectable_label(
                                                            self.emulator_binary == binary_name,
                                                            format!("✓ {}", emu)
                                                        ).clicked() {
                                                            self.emulator_binary = binary_name.to_string();
                                                            self.update_preview();
                                                        }
                                                    }
                                                }
                                            });
                                        ui.label("or");
                                    }

                                    if ui.text_edit_singleline(&mut self.emulator_binary).changed() {
                                        self.update_preview();
                                    }
                                });

                                if !has_installed {
                                    ui.label(
                                        egui::RichText::new(format!(
                                            "⚠ No {} emulator detected. Enter binary name manually.",
                                            self.platform.display_name()
                                        ))
                                        .small()
                                        .color(egui::Color32::from_rgb(200, 150, 0))
                                    );
                                }

                                ui.add_space(10.0);
                                ui.label("ROM/ISO Path:");
                                ui.horizontal(|ui| {
                                    if ui.text_edit_singleline(&mut self.emulator_rom).changed() {
                                        self.update_preview();
                                    }
                                    if ui.button("📁").clicked() {
                                        if let Some(path) = FileDialog::new().pick_file() {
                                            self.emulator_rom = path.to_string_lossy().to_string();
                                            self.update_preview();
                                        }
                                    }
                                });

                                ui.add_space(10.0);
                                ui.label("Launch Arguments (optional):");
                                if ui.text_edit_singleline(&mut self.emulator_args).changed() {
                                    self.update_preview();
                                }
                                ui.label("Use ${ROM} for ROM path");
                            }
                        }

                        ui.add_space(20.0);
                        ui.separator();
                        ui.add_space(10.0);

                        // Metadata (optional)
                        ui.heading("Metadata (Optional)");
                        ui.add_space(10.0);

                        ui.label("Description:");
                        if ui.text_edit_singleline(&mut self.description).changed() {
                            self.update_preview();
                        }

                        ui.add_space(10.0);
                        ui.label("Publisher:");
                        if ui.text_edit_singleline(&mut self.publisher).changed() {
                            self.update_preview();
                        }

                        ui.add_space(10.0);
                        ui.label("Year:");
                        if ui.text_edit_singleline(&mut self.year).changed() {
                            self.update_preview();
                        }
                    });

                    // Right column: Preview
                    columns[1].group(|ui| {
                        ui.heading("YAML Preview");
                        ui.add_space(10.0);

                        // Validation status
                        let color = if self.validation_ok {
                            egui::Color32::GREEN
                        } else {
                            egui::Color32::RED
                        };
                        ui.colored_label(color, &self.validation_message);

                        ui.add_space(10.0);

                        // YAML preview
                        egui::ScrollArea::vertical()
                            .max_height(400.0)
                            .show(ui, |ui| {
                                ui.add(
                                    egui::TextEdit::multiline(&mut self.yaml_preview.as_str())
                                        .font(egui::TextStyle::Monospace)
                                        .desired_width(f32::INFINITY)
                                        .desired_rows(20),
                                );
                            });

                        ui.add_space(20.0);

                        // Save button
                        let save_button = egui::Button::new("💾 Save Cartridge")
                            .min_size(egui::vec2(200.0, 40.0));

                        if ui
                            .add_enabled(self.validation_ok, save_button)
                            .clicked()
                        {
                            self.save_cartridge();
                        }
                    });
                });
            });
        });

        // Update preview on first frame
        if self.yaml_preview.is_empty() {
            self.update_preview();
        }
    }
}
