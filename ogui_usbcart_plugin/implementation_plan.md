# OpenGamepadUI USB Cartridge Plugin - Implementation Plan

## Overview

This plan outlines the implementation of a drop-in OpenGamepadUI plugin that detects USB game cartridges via DBus and provides a controller-friendly interface for launching them.

**Approach:** CLI-based DBus communication (no custom OGUI build required)

---

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│  USB Insert (udev)                                      │
└────────────────┬────────────────────────────────────────┘
                 │
                 v
┌─────────────────────────────────────────────────────────┐
│  cartridge-scanner (Rust)                               │
│  - Scans for cartridge.yaml                             │
│  - Validates cartridge                                  │
│  - Emits DBus signal                                    │
│  - Maintains state via DBus service                     │
└────────────────┬────────────────────────────────────────┘
                 │
                 │ DBus (org.opengamepadui.Cartridge)
                 v
┌─────────────────────────────────────────────────────────┐
│  OpenGamepadUI Plugin (GDScript)                        │
│  ┌─────────────────────────────────────────────────┐   │
│  │ DBusMonitor (Thread)                            │   │
│  │ - Monitors gdbus for signals                    │   │
│  │ - Parses CartridgeInserted/Removed              │   │
│  │ - Emits GDScript signals                        │   │
│  └─────────────┬───────────────────────────────────┘   │
│                v                                         │
│  ┌─────────────────────────────────────────────────┐   │
│  │ CartridgeManager                                │   │
│  │ - Maintains cartridge list                      │   │
│  │ - Reads cartridge.yaml files                    │   │
│  │ - Handles auto-launch logic                     │   │
│  │ - Launches via cartridge-launcher               │   │
│  └─────────────┬───────────────────────────────────┘   │
│                v                                         │
│  ┌─────────────────────────────────────────────────┐   │
│  │ CartridgeOverlay (UI)                           │   │
│  │ - Controller-friendly card list                 │   │
│  │ - Platform icons + artwork                      │   │
│  │ - Launch confirmation                           │   │
│  └─────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────┘
                 │
                 v
┌─────────────────────────────────────────────────────────┐
│  cartridge-launcher (Rust)                              │
│  - Launches game via platform adapter                   │
└─────────────────────────────────────────────────────────┘
```

---

## Phase 1: DBus Service (Rust - cartridge-scanner)

### 1.1 Add DBus Dependencies

**File:** `/Users/ziggy/sandbox/zbox/Cargo.toml`

```toml
[dependencies]
# ... existing dependencies ...
zbus = "4.0"
zbus_macros = "4.0"
tokio = { version = "1.40", features = ["full", "rt-multi-thread"] }
```

### 1.2 DBus Interface Definition

**Service Name:** `org.opengamepadui.Cartridge`
**Object Path:** `/org/opengamepadui/Cartridge`
**Interface:** `org.opengamepadui.Cartridge`

#### Methods:
```rust
// Returns list of currently mounted cartridges
GetCartridges() -> Vec<(String, String)>
// Returns: [(yaml_path, mount_point), ...]

// Returns info for specific cartridge
GetCartridge(yaml_path: String) -> (String, String)
// Returns: (yaml_path, mount_point)
```

#### Signals:
```rust
CartridgeInserted(yaml_path: String, mount_point: String)
CartridgeRemoved(yaml_path: String, mount_point: String)
```

### 1.3 Implementation Structure

**New file:** `src/scanner/dbus_service.rs`

```rust
use zbus::{dbus_interface, ConnectionBuilder, SignalContext};
use std::sync::{Arc, Mutex};
use std::collections::HashMap;

#[derive(Clone)]
pub struct CartridgeInfo {
    pub yaml_path: String,
    pub mount_point: String,
}

pub struct CartridgeService {
    cartridges: Arc<Mutex<HashMap<String, CartridgeInfo>>>,
}

#[dbus_interface(name = "org.opengamepadui.Cartridge")]
impl CartridgeService {
    async fn get_cartridges(&self) -> Vec<(String, String)> {
        let cartridges = self.cartridges.lock().unwrap();
        cartridges
            .values()
            .map(|c| (c.yaml_path.clone(), c.mount_point.clone()))
            .collect()
    }

    async fn get_cartridge(&self, yaml_path: String) -> Result<(String, String), zbus::fdo::Error> {
        let cartridges = self.cartridges.lock().unwrap();
        cartridges
            .get(&yaml_path)
            .map(|c| (c.yaml_path.clone(), c.mount_point.clone()))
            .ok_or_else(|| zbus::fdo::Error::Failed("Cartridge not found".into()))
    }

    #[dbus_interface(signal)]
    async fn cartridge_inserted(
        signal_ctxt: &SignalContext<'_>,
        yaml_path: String,
        mount_point: String,
    ) -> zbus::Result<()>;

    #[dbus_interface(signal)]
    async fn cartridge_removed(
        signal_ctxt: &SignalContext<'_>,
        yaml_path: String,
        mount_point: String,
    ) -> zbus::Result<()>;
}

impl CartridgeService {
    pub fn new() -> Self {
        Self {
            cartridges: Arc::new(Mutex::new(HashMap::new())),
        }
    }

    pub fn add_cartridge(&self, yaml_path: String, mount_point: String) {
        let mut cartridges = self.cartridges.lock().unwrap();
        cartridges.insert(
            yaml_path.clone(),
            CartridgeInfo {
                yaml_path,
                mount_point,
            },
        );
    }

    pub fn remove_cartridge(&self, yaml_path: &str) {
        let mut cartridges = self.cartridges.lock().unwrap();
        cartridges.remove(yaml_path);
    }
}

// Initialize DBus service
pub async fn start_dbus_service() -> Result<zbus::Connection, Box<dyn std::error::Error>> {
    let service = CartridgeService::new();
    let connection = ConnectionBuilder::session()?
        .name("org.opengamepadui.Cartridge")?
        .serve_at("/org/opengamepadui/Cartridge", service)?
        .build()
        .await?;
    Ok(connection)
}
```

### 1.4 Integration into Scanner

**File:** `src/scanner/main.rs`

Add at the top:
```rust
mod dbus_service;
use dbus_service::{start_dbus_service, CartridgeService};
```

Modify `main()`:
```rust
#[tokio::main]
async fn main() {
    let args = Args::parse();
    init_logger(args.debug);

    // Start DBus service
    let connection = match start_dbus_service().await {
        Ok(conn) => {
            info!("DBus service started: org.opengamepadui.Cartridge");
            conn
        }
        Err(e) => {
            warn!("Failed to start DBus service: {}. Continuing without DBus.", e);
            // Continue execution - DBus is optional
            None
        }
    };

    // ... existing scan logic ...

    // After successful cartridge validation
    if let Some(conn) = &connection {
        let iface_ref = conn
            .object_server()
            .interface::<_, CartridgeService>("/org/opengamepadui/Cartridge")
            .await?;

        let service = iface_ref.get().await;
        service.add_cartridge(
            selected.path.to_string_lossy().to_string(),
            args.mount_point.to_string_lossy().to_string(),
        );

        // Emit signal
        CartridgeService::cartridge_inserted(
            iface_ref.signal_context(),
            selected.path.to_string_lossy().to_string(),
            args.mount_point.to_string_lossy().to_string(),
        )
        .await?;
    }

    // ... rest of existing logic ...
}
```

### 1.5 Removal Detection

**New script:** `scripts/cartridge-removed.sh`

```bash
#!/bin/bash
# Called by udev on USB removal
# Notifies DBus service that cartridge was removed

MOUNT_POINT="$1"

# Find cartridge.yaml at this mount point
YAML_PATH=$(find "$MOUNT_POINT" -name "cartridge.yaml" -print -quit 2>/dev/null)

if [ -n "$YAML_PATH" ]; then
    # Emit removal signal via gdbus
    gdbus call --session \
        --dest org.opengamepadui.Cartridge \
        --object-path /org/opengamepadui/Cartridge \
        --method org.opengamepadui.Cartridge.CartridgeRemoved \
        "$YAML_PATH" "$MOUNT_POINT" || true
fi
```

**Update udev rules:** `configs/99-cartridge-detector.rules`

```
ACTION=="add", SUBSYSTEM=="block", ENV{ID_BUS}=="usb", ENV{DEVTYPE}=="partition", TAG+="systemd", ENV{SYSTEMD_WANTS}+="cartridge-scan@%k.service"
ACTION=="remove", SUBSYSTEM=="block", ENV{ID_BUS}=="usb", ENV{DEVTYPE}=="partition", RUN+="/usr/local/libexec/cartridge-launcher/cartridge-removed.sh /run/media/%E{CARTRIDGE_USER}/%E{ID_FS_LABEL}"
```

---

## Phase 2: Plugin Scaffold

### 2.1 Directory Structure

```
ogui_usbcart_plugin/
├── plugin.json                 # Plugin metadata
├── plugin.gd                   # Main plugin entry
├── autoload/
│   ├── cartridge_manager.gd    # Global singleton
│   └── dbus_monitor.gd         # DBus signal monitoring
├── ui/
│   ├── cartridge_overlay.tscn  # Main overlay UI
│   ├── cartridge_overlay.gd    # Overlay controller
│   ├── cartridge_card.tscn     # Individual cartridge card
│   ├── cartridge_card.gd       # Card controller
│   └── settings_panel.tscn     # Settings menu
├── scripts/
│   ├── cartridge.gd            # Cartridge data class
│   └── dbus_client.gd          # DBus CLI wrapper
├── assets/
│   └── icons/                  # Platform fallback icons
│       ├── steam.svg
│       ├── retroarch.svg
│       ├── dolphin.svg
│       ├── pcsx2.svg
│       ├── rpcs3.svg
│       └── unknown.svg
├── README.md
└── LICENSE
```

### 2.2 plugin.json

```json
{
  "plugin.id": "org.opengamepadui.usbcart",
  "plugin.name": "USB Cartridge Support",
  "plugin.version": "0.1.0",
  "plugin.min-api-version": "0.0.0",
  "entrypoint": "plugin.gd",
  "author": {
    "name": "OpenGamepadUI Community",
    "url": "https://github.com/ShadowBlip/OpenGamepadUI"
  },
  "description": "Adds support for USB game cartridges with automatic detection and launching",
  "store.tags": ["library", "overlay", "hardware"]
}
```

### 2.3 plugin.gd

```gdscript
extends Plugin

const CartridgeManager = preload("res://plugins/org.opengamepadui.usbcart/autoload/cartridge_manager.gd")
const CartridgeOverlay = preload("res://plugins/org.opengamepadui.usbcart/ui/cartridge_overlay.tscn")

var manager: CartridgeManager
var overlay: Control

func _init() -> void:
    logger.info("USB Cartridge plugin initializing")

func _ready() -> void:
    logger.info("USB Cartridge plugin ready")

    # Create global manager
    manager = CartridgeManager.new()
    manager.name = "CartridgeManager"
    add_child(manager)

    # Register overlay
    overlay = CartridgeOverlay.instantiate()
    var home_state = get_node("/root/Main/HomeState")
    if home_state:
        var overlay_container = home_state.get_node("OverlayContainer")
        if overlay_container:
            overlay_container.add_child(overlay)

    # Register in library menu (if applicable)
    var library_manager = get_tree().root.get_node_or_null("Main/LibraryManager")
    if library_manager:
        library_manager.register_provider("USB Cartridges", manager)

    logger.info("USB Cartridge plugin initialized")

func unload() -> void:
    logger.info("USB Cartridge plugin unloading")
    if manager:
        manager.stop_monitoring()
        manager.queue_free()
    if overlay:
        overlay.queue_free()
```

---

## Phase 3: DBus Client (GDScript)

### 3.1 DBus CLI Wrapper

**File:** `scripts/dbus_client.gd`

```gdscript
extends RefCounted
class_name DBusClient

## Wrapper for gdbus CLI to communicate with cartridge service

const SERVICE = "org.opengamepadui.Cartridge"
const OBJECT_PATH = "/org/opengamepadui/Cartridge"
const INTERFACE = "org.opengamepadui.Cartridge"

## Call GetCartridges method
static func get_cartridges() -> Array:
    var output = []
    var exit_code = OS.execute("gdbus", [
        "call",
        "--session",
        "--dest", SERVICE,
        "--object-path", OBJECT_PATH,
        "--method", INTERFACE + ".GetCartridges"
    ], output, true)

    if exit_code != 0:
        push_error("Failed to call GetCartridges: " + str(output))
        return []

    return _parse_cartridge_list(output[0] if output.size() > 0 else "")

## Call GetCartridge method
static func get_cartridge(yaml_path: String) -> Dictionary:
    var output = []
    var exit_code = OS.execute("gdbus", [
        "call",
        "--session",
        "--dest", SERVICE,
        "--object-path", OBJECT_PATH,
        "--method", INTERFACE + ".GetCartridge",
        yaml_path
    ], output, true)

    if exit_code != 0:
        return {}

    return _parse_cartridge_tuple(output[0] if output.size() > 0 else "")

## Parse gdbus array output: [('path1', 'mount1'), ('path2', 'mount2')]
static func _parse_cartridge_list(text: String) -> Array:
    var result = []
    # Simple regex-based parsing of gdbus output
    var regex = RegEx.new()
    regex.compile("\\('([^']+)', '([^']+)'\\)")

    for match in regex.search_all(text):
        result.append({
            "yaml_path": match.get_string(1),
            "mount_point": match.get_string(2)
        })

    return result

## Parse gdbus tuple output: ('path', 'mount')
static func _parse_cartridge_tuple(text: String) -> Dictionary:
    var regex = RegEx.new()
    regex.compile("\\('([^']+)', '([^']+)'\\)")
    var match = regex.search(text)

    if match:
        return {
            "yaml_path": match.get_string(1),
            "mount_point": match.get_string(2)
        }

    return {}

## Check if DBus service is available
static func is_service_available() -> bool:
    var output = []
    var exit_code = OS.execute("gdbus", [
        "introspect",
        "--session",
        "--dest", SERVICE,
        "--object-path", OBJECT_PATH
    ], output, true)

    return exit_code == 0
```

### 3.2 DBus Signal Monitor

**File:** `autoload/dbus_monitor.gd`

```gdscript
extends Node
class_name DBusMonitor

## Monitors DBus signals in a background thread

signal cartridge_inserted(yaml_path: String, mount_point: String)
signal cartridge_removed(yaml_path: String, mount_point: String)

const SERVICE = "org.opengamepadui.Cartridge"

var _monitoring := false
var _monitor_thread: Thread
var _monitor_pid: int = -1

func _ready() -> void:
    start_monitoring()

func start_monitoring() -> void:
    if _monitoring:
        return

    _monitoring = true
    _monitor_thread = Thread.new()
    _monitor_thread.start(_monitor_dbus_signals)

func stop_monitoring() -> void:
    _monitoring = false

    # Kill monitor process
    if _monitor_pid > 0:
        OS.execute("kill", [str(_monitor_pid)], [], false)
        _monitor_pid = -1

    if _monitor_thread:
        _monitor_thread.wait_to_finish()
        _monitor_thread = null

func _monitor_dbus_signals() -> void:
    # Start gdbus monitor in background
    var output_file = "/tmp/ogui_cartridge_monitor.log"

    # Launch gdbus monitor
    var pid_output = []
    OS.execute("sh", [
        "-c",
        "gdbus monitor --session --dest %s > %s 2>&1 & echo $!" % [SERVICE, output_file]
    ], pid_output, true)

    if pid_output.size() > 0:
        _monitor_pid = int(pid_output[0].strip_edges())

    # Poll the output file
    var last_size = 0
    while _monitoring:
        OS.delay_msec(500)  # Poll every 500ms

        if not FileAccess.file_exists(output_file):
            continue

        var file = FileAccess.open(output_file, FileAccess.READ)
        if not file:
            continue

        var file_size = file.get_length()
        if file_size <= last_size:
            file.close()
            continue

        # Read new content
        file.seek(last_size)
        var new_content = file.get_as_text()
        file.close()
        last_size = file_size

        # Parse signals
        _parse_monitor_output(new_content)

func _parse_monitor_output(content: String) -> void:
    var lines = content.split("\n")

    for line in lines:
        line = line.strip_edges()

        # Match: /org/opengamepadui/Cartridge: org.opengamepadui.Cartridge.CartridgeInserted ('yaml', 'mount')
        if "CartridgeInserted" in line:
            var data = _extract_signal_params(line)
            if data.size() == 2:
                call_deferred("emit_signal", "cartridge_inserted", data[0], data[1])

        elif "CartridgeRemoved" in line:
            var data = _extract_signal_params(line)
            if data.size() == 2:
                call_deferred("emit_signal", "cartridge_removed", data[0], data[1])

func _extract_signal_params(line: String) -> Array:
    var regex = RegEx.new()
    regex.compile("\\('([^']+)', '([^']+)'\\)")
    var match = regex.search(line)

    if match:
        return [match.get_string(1), match.get_string(2)]

    return []

func _exit_tree() -> void:
    stop_monitoring()
```

---

## Phase 4: Cartridge Manager

### 4.1 Cartridge Data Class

**File:** `scripts/cartridge.gd`

```gdscript
extends RefCounted
class_name Cartridge

var yaml_path: String
var mount_point: String
var config: Dictionary

var name: String
var platform: String
var default: bool
var artwork_path: String
var description: String

func _init(p_yaml_path: String, p_mount_point: String) -> void:
    yaml_path = p_yaml_path
    mount_point = p_mount_point
    _load_config()

func _load_config() -> void:
    if not FileAccess.file_exists(yaml_path):
        push_error("Cartridge YAML not found: " + yaml_path)
        return

    var file = FileAccess.open(yaml_path, FileAccess.READ)
    if not file:
        push_error("Failed to open cartridge YAML: " + yaml_path)
        return

    var yaml_text = file.get_as_text()
    file.close()

    # Parse YAML (using simple parsing for now)
    config = _parse_yaml(yaml_text)

    # Extract common fields
    name = config.get("name", "Unknown Cartridge")
    platform = config.get("platform", "unknown")
    default = config.get("default", false)
    description = config.get("description", "")

    # Artwork path (relative to cartridge root)
    if "artwork" in config:
        artwork_path = mount_point.path_join(config["artwork"])
    else:
        artwork_path = ""

func _parse_yaml(text: String) -> Dictionary:
    # Simple YAML parser for cartridge.yaml format
    # For production, consider a proper YAML library
    var result = {}
    var lines = text.split("\n")

    for line in lines:
        line = line.strip_edges()
        if line.is_empty() or line.begins_with("#"):
            continue

        if ":" in line:
            var parts = line.split(":", true, 1)
            if parts.size() == 2:
                var key = parts[0].strip_edges()
                var value = parts[1].strip_edges()

                # Remove quotes
                if value.begins_with('"') and value.ends_with('"'):
                    value = value.substr(1, value.length() - 2)

                # Parse booleans
                if value == "true":
                    result[key] = true
                elif value == "false":
                    result[key] = false
                else:
                    result[key] = value

    return result

func get_icon_path() -> String:
    # Return platform icon path
    var plugin_base = "res://plugins/org.opengamepadui.usbcart"
    return plugin_base.path_join("assets/icons/%s.svg" % platform)

func launch() -> void:
    # Launch cartridge via cartridge-launcher
    var args = [
        yaml_path,
        "--mount-point",
        mount_point
    ]

    var pid = OS.create_process("cartridge-launcher", args)
    if pid > 0:
        print("Launched cartridge: %s (PID: %d)" % [name, pid])
    else:
        push_error("Failed to launch cartridge: " + name)
```

### 4.2 Cartridge Manager

**File:** `autoload/cartridge_manager.gd`

```gdscript
extends Node
class_name CartridgeManager

signal cartridges_changed()
signal cartridge_launched(cartridge: Cartridge)
signal launch_failed(cartridge: Cartridge, error: String)

var active_cartridges: Array[Cartridge] = []
var dbus_monitor: DBusMonitor

# Settings
var auto_launch_mode: String = "single"  # "always", "single", "default", "never"
var show_notifications: bool = true

func _ready() -> void:
    _load_settings()

    # Create DBus monitor
    dbus_monitor = DBusMonitor.new()
    dbus_monitor.name = "DBusMonitor"
    add_child(dbus_monitor)

    # Connect signals
    dbus_monitor.cartridge_inserted.connect(_on_cartridge_inserted)
    dbus_monitor.cartridge_removed.connect(_on_cartridge_removed)

    # Initial query
    _refresh_cartridges()

func _load_settings() -> void:
    var settings = get_node_or_null("/root/SettingsManager")
    if settings:
        auto_launch_mode = settings.get_value("usbcart", "auto_launch_mode", "single")
        show_notifications = settings.get_value("usbcart", "show_notifications", true)

func _refresh_cartridges() -> void:
    var cartridge_data = DBusClient.get_cartridges()

    active_cartridges.clear()
    for data in cartridge_data:
        var cart = Cartridge.new(data["yaml_path"], data["mount_point"])
        active_cartridges.append(cart)

    cartridges_changed.emit()

    # Auto-launch logic
    _check_auto_launch()

func _on_cartridge_inserted(yaml_path: String, mount_point: String) -> void:
    print("Cartridge inserted: %s at %s" % [yaml_path, mount_point])

    # Add to list
    var cart = Cartridge.new(yaml_path, mount_point)
    active_cartridges.append(cart)

    cartridges_changed.emit()

    # Show notification
    if show_notifications:
        _show_notification("Cartridge Detected", cart.name)

    # Auto-launch check
    _check_auto_launch()

func _on_cartridge_removed(yaml_path: String, mount_point: String) -> void:
    print("Cartridge removed: %s" % yaml_path)

    # Remove from list
    for i in range(active_cartridges.size() - 1, -1, -1):
        if active_cartridges[i].yaml_path == yaml_path:
            active_cartridges.remove_at(i)

    cartridges_changed.emit()

func _check_auto_launch() -> void:
    match auto_launch_mode:
        "always":
            if active_cartridges.size() > 0:
                launch_cartridge(active_cartridges[0])

        "single":
            if active_cartridges.size() == 1:
                launch_cartridge(active_cartridges[0])

        "default":
            # Find default cartridge
            for cart in active_cartridges:
                if cart.default:
                    launch_cartridge(cart)
                    break

        "never":
            pass  # Do nothing

func launch_cartridge(cartridge: Cartridge) -> void:
    print("Launching cartridge: %s" % cartridge.name)
    cartridge.launch()
    cartridge_launched.emit(cartridge)

func _show_notification(title: String, message: String) -> void:
    # Use OGUI notification system if available
    var notifier = get_node_or_null("/root/NotificationManager")
    if notifier:
        notifier.show(title, message)

func stop_monitoring() -> void:
    if dbus_monitor:
        dbus_monitor.stop_monitoring()
```

---

## Phase 5: UI Components

### 5.1 Cartridge Card

**File:** `ui/cartridge_card.tscn`

```
[Scene structure]
CartridgeCard (PanelContainer)
├─ MarginContainer
   └─ HBoxContainer
      ├─ TextureRect (icon)
      ├─ VBoxContainer
      │  ├─ Label (name)
      │  └─ Label (platform)
      └─ Button (launch_button)
```

**File:** `ui/cartridge_card.gd`

```gdscript
extends PanelContainer
class_name CartridgeCard

signal launch_requested(cartridge: Cartridge)

@onready var icon: TextureRect = $Margin/HBox/Icon
@onready var name_label: Label = $Margin/HBox/VBox/NameLabel
@onready var platform_label: Label = $Margin/HBox/VBox/PlatformLabel
@onready var launch_button: Button = $Margin/HBox/LaunchButton

var cartridge: Cartridge

func setup(cart: Cartridge) -> void:
    cartridge = cart

    name_label.text = cart.name
    platform_label.text = cart.platform.capitalize()

    # Load icon
    if FileAccess.file_exists(cart.artwork_path):
        var image = Image.load_from_file(cart.artwork_path)
        if image:
            icon.texture = ImageTexture.create_from_image(image)
    else:
        # Load fallback platform icon
        var icon_path = cart.get_icon_path()
        if FileAccess.file_exists(icon_path):
            icon.texture = load(icon_path)

    launch_button.pressed.connect(_on_launch_pressed)

func _on_launch_pressed() -> void:
    launch_requested.emit(cartridge)
```

### 5.2 Cartridge Overlay

**File:** `ui/cartridge_overlay.gd`

```gdscript
extends Control
class_name CartridgeOverlay

@onready var cartridge_list: VBoxContainer = $Panel/Margin/VBox/ScrollContainer/CartridgeList
@onready var no_cartridges_label: Label = $Panel/Margin/VBox/NoCartridgesLabel

const CartridgeCardScene = preload("res://plugins/org.opengamepadui.usbcart/ui/cartridge_card.tscn")

var manager: CartridgeManager

func _ready() -> void:
    manager = get_node("/root/Main/PluginManager/org.opengamepadui.usbcart/CartridgeManager")
    if manager:
        manager.cartridges_changed.connect(_update_ui)
        _update_ui()

    visible = false  # Hidden by default

func _update_ui() -> void:
    # Clear existing cards
    for child in cartridge_list.get_children():
        child.queue_free()

    if manager.active_cartridges.is_empty():
        no_cartridges_label.visible = true
        cartridge_list.visible = false
        return

    no_cartridges_label.visible = false
    cartridge_list.visible = true

    # Create card for each cartridge
    for cart in manager.active_cartridges:
        var card = CartridgeCardScene.instantiate()
        card.setup(cart)
        card.launch_requested.connect(_on_launch_requested)
        cartridge_list.add_child(card)

    # Auto-focus first card
    if cartridge_list.get_child_count() > 0:
        var first_card = cartridge_list.get_child(0)
        first_card.grab_focus()

func _on_launch_requested(cartridge: Cartridge) -> void:
    manager.launch_cartridge(cartridge)
    visible = false  # Hide overlay after launch

func show_overlay() -> void:
    visible = true
    _update_ui()

func hide_overlay() -> void:
    visible = false
```

---

## Phase 6: Settings Menu

**File:** `ui/settings_panel.gd`

```gdscript
extends Control

@onready var auto_launch_option: OptionButton = $VBox/AutoLaunchOption
@onready var notifications_check: CheckBox = $VBox/NotificationsCheck

var manager: CartridgeManager

func _ready() -> void:
    manager = get_node("/root/Main/PluginManager/org.opengamepadui.usbcart/CartridgeManager")

    # Setup auto-launch options
    auto_launch_option.add_item("Always auto-launch", 0)
    auto_launch_option.add_item("Auto-launch single cartridge", 1)
    auto_launch_option.add_item("Auto-launch if default", 2)
    auto_launch_option.add_item("Never auto-launch", 3)

    # Load current settings
    _load_settings()

    # Connect signals
    auto_launch_option.item_selected.connect(_on_auto_launch_changed)
    notifications_check.toggled.connect(_on_notifications_toggled)

func _load_settings() -> void:
    match manager.auto_launch_mode:
        "always": auto_launch_option.selected = 0
        "single": auto_launch_option.selected = 1
        "default": auto_launch_option.selected = 2
        "never": auto_launch_option.selected = 3

    notifications_check.button_pressed = manager.show_notifications

func _on_auto_launch_changed(index: int) -> void:
    var mode = ["always", "single", "default", "never"][index]
    manager.auto_launch_mode = mode

    var settings = get_node_or_null("/root/SettingsManager")
    if settings:
        settings.set_value("usbcart", "auto_launch_mode", mode)

func _on_notifications_toggled(enabled: bool) -> void:
    manager.show_notifications = enabled

    var settings = get_node_or_null("/root/SettingsManager")
    if settings:
        settings.set_value("usbcart", "show_notifications", enabled)
```

---

## Phase 7: Testing

### 7.1 Mock DBus Service

**File:** `test/mock_dbus_service.py`

```python
#!/usr/bin/env python3
"""
Mock DBus service for testing the USB Cartridge plugin.
Simulates cartridge insertion/removal events.
"""

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
import sys

class MockCartridgeService(dbus.service.Object):
    def __init__(self):
        bus_name = dbus.service.BusName(
            'org.opengamepadui.Cartridge',
            bus=dbus.SessionBus()
        )
        dbus.service.Object.__init__(
            self,
            bus_name,
            '/org/opengamepadui/Cartridge'
        )
        self.cartridges = {}

    @dbus.service.method(
        'org.opengamepadui.Cartridge',
        out_signature='a(ss)'
    )
    def GetCartridges(self):
        """Return list of active cartridges."""
        return list(self.cartridges.values())

    @dbus.service.method(
        'org.opengamepadui.Cartridge',
        in_signature='s',
        out_signature='(ss)'
    )
    def GetCartridge(self, yaml_path):
        """Return specific cartridge info."""
        if yaml_path in self.cartridges:
            return self.cartridges[yaml_path]
        raise dbus.exceptions.DBusException(
            'Cartridge not found',
            name='org.freedesktop.DBus.Error.Failed'
        )

    @dbus.service.signal('org.opengamepadui.Cartridge', signature='ss')
    def CartridgeInserted(self, yaml_path, mount_point):
        """Signal emitted when cartridge is inserted."""
        pass

    @dbus.service.signal('org.opengamepadui.Cartridge', signature='ss')
    def CartridgeRemoved(self, yaml_path, mount_point):
        """Signal emitted when cartridge is removed."""
        pass

    def insert_cartridge(self, yaml_path, mount_point):
        """Simulate cartridge insertion."""
        self.cartridges[yaml_path] = (yaml_path, mount_point)
        self.CartridgeInserted(yaml_path, mount_point)
        print(f"[INSERTED] {yaml_path} at {mount_point}")

    def remove_cartridge(self, yaml_path):
        """Simulate cartridge removal."""
        if yaml_path in self.cartridges:
            mount_point = self.cartridges[yaml_path][1]
            del self.cartridges[yaml_path]
            self.CartridgeRemoved(yaml_path, mount_point)
            print(f"[REMOVED] {yaml_path}")

def main():
    DBusGMainLoop(set_as_default=True)
    service = MockCartridgeService()
    loop = GLib.MainLoop()

    print("Mock DBus service started: org.opengamepadui.Cartridge")
    print("Commands:")
    print("  Press 'i' to insert test cartridge")
    print("  Press 'r' to remove test cartridge")
    print("  Press 'q' to quit")

    # For testing: auto-insert a cartridge after 2 seconds
    GLib.timeout_add_seconds(2, lambda: (
        service.insert_cartridge(
            '/tmp/test-cart/cartridge.yaml',
            '/tmp/test-cart'
        ),
        False
    ))

    try:
        loop.run()
    except KeyboardInterrupt:
        print("\nShutting down...")
        loop.quit()

if __name__ == '__main__':
    main()
```

### 7.2 Test Cartridge

**File:** `test/test-cart/cartridge.yaml`

```yaml
version: "1.0"
name: "Test Game - Super Demo"
platform: "steam"
default: true
description: "A test cartridge for development"

steam:
  app_id: "12345"
```

### 7.3 Test Script

**File:** `test/run_test.sh`

```bash
#!/bin/bash
set -e

echo "=== USB Cartridge Plugin Test Suite ==="

# 1. Start mock DBus service
echo "[1/4] Starting mock DBus service..."
python3 test/mock_dbus_service.py &
DBUS_PID=$!
sleep 2

# 2. Test DBus connection
echo "[2/4] Testing DBus connection..."
gdbus introspect --session \
    --dest org.opengamepadui.Cartridge \
    --object-path /org/opengamepadui/Cartridge

# 3. Test GetCartridges call
echo "[3/4] Testing GetCartridges..."
gdbus call --session \
    --dest org.opengamepadui.Cartridge \
    --object-path /org/opengamepadui/Cartridge \
    --method org.opengamepadui.Cartridge.GetCartridges

# 4. Monitor signals
echo "[4/4] Monitoring signals (Ctrl+C to stop)..."
gdbus monitor --session --dest org.opengamepadui.Cartridge

# Cleanup
kill $DBUS_PID 2>/dev/null || true
```

---

## Phase 8: Build & Package

### 8.1 Build Script

**File:** `build.sh`

```bash
#!/bin/bash
set -euo pipefail

PLUGIN_ID="org.opengamepadui.usbcart"
BUILD_DIR="build"
PLUGIN_DIR="$BUILD_DIR/plugins/$PLUGIN_ID"

echo "=== Building USB Cartridge Plugin ==="

# Clean build directory
rm -rf "$BUILD_DIR"
mkdir -p "$PLUGIN_DIR"

# Copy plugin files
echo "[1/3] Copying plugin files..."
cp -r \
    plugin.json \
    plugin.gd \
    autoload \
    scripts \
    ui \
    assets \
    "$PLUGIN_DIR/"

# Create archive
echo "[2/3] Creating plugin archive..."
cd "$BUILD_DIR"
zip -r "../${PLUGIN_ID}.zip" "plugins/"
cd ..

echo "[3/3] Plugin built: ${PLUGIN_ID}.zip"
echo ""
echo "Installation:"
echo "  cp ${PLUGIN_ID}.zip ~/.local/share/OpenGamepadUI/plugins/"
echo "  # Or use the plugin manager in OpenGamepadUI"
```

### 8.2 Installation

```bash
# Build plugin
./build.sh

# Install to OpenGamepadUI
cp org.opengamepadui.usbcart.zip ~/.local/share/OpenGamepadUI/plugins/

# Restart OpenGamepadUI
```

---

## Implementation Checklist

### Phase 1: DBus Service ✓
- [ ] Add zbus dependencies to Cargo.toml
- [ ] Create `src/scanner/dbus_service.rs`
- [ ] Implement CartridgeService with methods and signals
- [ ] Integrate into `src/scanner/main.rs`
- [ ] Create `scripts/cartridge-removed.sh`
- [ ] Update udev rules for removal detection
- [ ] Test with `gdbus` CLI

### Phase 2: Plugin Scaffold ✓
- [ ] Create directory structure
- [ ] Write `plugin.json`
- [ ] Write `plugin.gd` entry point
- [ ] Set up autoload scripts

### Phase 3: DBus Client ✓
- [ ] Implement `scripts/dbus_client.gd`
- [ ] Implement `autoload/dbus_monitor.gd`
- [ ] Test signal monitoring

### Phase 4: Cartridge Manager ✓
- [ ] Implement `scripts/cartridge.gd`
- [ ] Implement `autoload/cartridge_manager.gd`
- [ ] Add settings support
- [ ] Test auto-launch logic

### Phase 5: UI ✓
- [ ] Create `ui/cartridge_card.tscn` + `.gd`
- [ ] Create `ui/cartridge_overlay.tscn` + `.gd`
- [ ] Add controller navigation support
- [ ] Create platform icons

### Phase 6: Settings ✓
- [ ] Create `ui/settings_panel.tscn` + `.gd`
- [ ] Integrate with OGUI settings system

### Phase 7: Testing ✓
- [ ] Create mock DBus service
- [ ] Create test cartridges
- [ ] Write test scripts
- [ ] Manual testing checklist

### Phase 8: Package ✓
- [ ] Create build script
- [ ] Test installation
- [ ] Write user documentation
- [ ] Create README

---

## Notes & Considerations

### Performance
- DBus monitoring uses polling (500ms) - acceptable for USB events
- Consider moving to native extension if overhead becomes an issue

### Error Handling
- Graceful degradation if DBus service unavailable
- Clear error messages for missing dependencies
- Fallback icons for unknown platforms

### Future Enhancements
- Native GDExtension for better performance
- Support for network-mounted cartridges
- Cartridge favorites/bookmarks
- Recently played tracking
- Custom artwork upload

### Dependencies
- Requires `gdbus` (part of GLib, standard on Linux)
- Requires cartridge-scanner with DBus support
- Python 3 + python-dbus for mock service (testing only)

---

## Timeline Estimate

- **Phase 1 (DBus Service):** ~2-3 hours
- **Phase 2 (Plugin Scaffold):** ~1 hour
- **Phase 3 (DBus Client):** ~2 hours
- **Phase 4 (Cartridge Manager):** ~2-3 hours
- **Phase 5 (UI):** ~3-4 hours
- **Phase 6 (Settings):** ~1-2 hours
- **Phase 7 (Testing):** ~2-3 hours
- **Phase 8 (Package):** ~1 hour

**Total:** ~15-20 hours of development

---

## Ready to Begin Implementation?

With this plan in place, we can start implementing phase by phase. Recommended order:

1. Start with **Phase 1** (DBus service) - get the backend working
2. Move to **Phase 7** (mock service) - enable frontend testing
3. Implement **Phase 2-4** (plugin core) - get detection working
4. Build **Phase 5-6** (UI) - make it user-friendly
5. Polish and package (**Phase 8**)

Let's begin with Phase 1!
