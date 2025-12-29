use super::CartridgeCreatorApp;
use eframe::egui;
use rfd::FileDialog;

impl CartridgeCreatorApp {
    pub fn show_settings_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_settings;
        egui::Window::new("⚙ Settings")
            .open(&mut open)
            .default_size([700.0, 500.0])
            .show(ctx, |ui| {
                egui::ScrollArea::vertical().show(ui, |ui| {
                    self.render_settings_content(ui);
                });
            });
        self.show_settings = open;
    }

    fn render_settings_content(&mut self, ui: &mut egui::Ui) {
        ui.heading("Platform Detection");
        ui.add_space(10.0);

        // Show/hide non-installed platforms toggle
        ui.checkbox(
            &mut self.user_config.show_only_installed,
            "Show only installed platforms",
        );

        ui.add_space(15.0);
        ui.separator();
        ui.add_space(10.0);

        // Detected Platforms
        ui.heading("Detected Platforms");
        ui.label("Platforms found on your system:");
        ui.add_space(10.0);

        // Group platforms by type
        self.render_platforms_by_type(ui);

        ui.add_space(15.0);
        ui.separator();
        ui.add_space(10.0);

        // Custom Platforms
        ui.heading("Custom Platforms");
        ui.label("Add your own emulators and platforms:");
        ui.add_space(10.0);

        // List existing custom platforms
        let mut platforms_to_remove = Vec::new();
        for (idx, platform) in self.user_config.custom_platforms.iter().enumerate() {
            ui.horizontal(|ui| {
                ui.label(format!("📦 {}", platform.name));
                ui.label(format!("({})", platform.binary_name));
                if ui.small_button("🗑").clicked() {
                    platforms_to_remove.push(idx);
                }
            });
        }

        // Remove platforms marked for deletion
        for idx in platforms_to_remove.iter().rev() {
            self.user_config.custom_platforms.remove(*idx);
        }

        ui.add_space(10.0);

        // Add new custom platform
        ui.group(|ui| {
            ui.label("Add New Custom Platform:");
            ui.add_space(5.0);

            ui.horizontal(|ui| {
                ui.label("Name:");
                ui.text_edit_singleline(&mut self.new_custom_platform_name);
            });

            ui.horizontal(|ui| {
                ui.label("Binary:");
                ui.text_edit_singleline(&mut self.new_custom_platform_binary);
            });

            ui.horizontal(|ui| {
                ui.label("Path:");
                ui.text_edit_singleline(&mut self.new_custom_platform_path);
                if ui.button("📁").clicked() {
                    if let Some(path) = FileDialog::new().pick_file() {
                        self.new_custom_platform_path = path.to_string_lossy().to_string();
                    }
                }
            });

            ui.add_space(5.0);

            if ui.button("➕ Add Platform").clicked() {
                if !self.new_custom_platform_name.is_empty()
                    && !self.new_custom_platform_binary.is_empty()
                {
                    self.user_config.add_custom_platform(
                        cartridge_launcher::utils::CustomPlatform {
                            name: self.new_custom_platform_name.clone(),
                            binary_name: self.new_custom_platform_binary.clone(),
                            binary_path: std::path::PathBuf::from(&self.new_custom_platform_path),
                            default_args: vec![],
                            supports_rom_variable: true,
                        },
                    );

                    // Clear input fields
                    self.new_custom_platform_name.clear();
                    self.new_custom_platform_binary.clear();
                    self.new_custom_platform_path.clear();
                }
            }
        });

        ui.add_space(20.0);

        // Save/Cancel buttons
        ui.horizontal(|ui| {
            if ui.button("💾 Save Settings").clicked() {
                if let Err(e) = self.user_config.save() {
                    eprintln!("Failed to save settings: {}", e);
                } else {
                    self.show_settings = false;
                }
            }

            if ui.button("Cancel").clicked() {
                self.user_config = cartridge_launcher::utils::UserConfig::load();
                self.show_settings = false;
            }
        });
    }

    fn render_platforms_by_type(&self, ui: &mut egui::Ui) {
        use cartridge_launcher::utils::PlatformType;

        let types = [
            (PlatformType::Steam, "🎮 Steam"),
            (PlatformType::RetroArch, "👾 RetroArch"),
            (PlatformType::Mame, "🕹 MAME"),
            (PlatformType::Emulator, "📺 Emulators"),
        ];

        for (platform_type, header) in types {
            let platforms: Vec<_> = self
                .detected_platforms
                .iter()
                .filter(|p| p.platform_type == platform_type)
                .filter(|p| !self.user_config.show_only_installed || p.installed)
                .collect();

            if platforms.is_empty() {
                continue;
            }

            ui.label(egui::RichText::new(header).strong());
            ui.indent(format!("indent_{:?}", platform_type), |ui| {
                for platform in platforms {
                    ui.horizontal(|ui| {
                        let status = if platform.installed { "✓" } else { "✗" };
                        let color = if platform.installed {
                            egui::Color32::GREEN
                        } else {
                            egui::Color32::GRAY
                        };

                        ui.colored_label(color, status);
                        ui.label(&platform.name);

                        if let Some(path) = &platform.binary_path {
                            ui.label(
                                egui::RichText::new(format!("({})", path.display()))
                                    .small()
                                    .color(egui::Color32::GRAY),
                            );
                        } else {
                            ui.label(
                                egui::RichText::new("(not found)")
                                    .small()
                                    .color(egui::Color32::GRAY),
                            );
                        }
                    });
                }
            });

            ui.add_space(10.0);
        }
    }

    pub fn get_installed_emulators(&self) -> Vec<String> {
        self.detected_platforms
            .iter()
            .filter(|p| {
                p.installed && p.platform_type == cartridge_launcher::utils::PlatformType::Emulator
            })
            .map(|p| p.name.clone())
            .collect()
    }

    pub fn get_binary_for_platform(&self, platform_name: &str) -> Option<String> {
        self.detected_platforms
            .iter()
            .find(|p| p.name == platform_name)
            .and_then(|p| p.binary_path.as_ref())
            .map(|p| p.to_string_lossy().to_string())
            .or_else(|| {
                // Check custom platforms
                self.user_config
                    .custom_platforms
                    .iter()
                    .find(|p| p.name == platform_name)
                    .map(|p| p.binary_path.to_string_lossy().to_string())
            })
    }
}
