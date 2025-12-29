extends Control

## Settings menu for USB Cartridge plugin

@onready var auto_launch_option: OptionButton = $Margin/VBox/AutoLaunchRow/AutoLaunchOption
@onready var notifications_check: CheckBox = $Margin/VBox/NotificationsCheck

const CartridgeManager = preload("res://plugins/org.opengamepadui.usbcart/autoload/cartridge_manager.gd")

var manager: CartridgeManager

func _ready() -> void:
	manager = get_node_or_null("/root/Main/PluginManager/org.opengamepadui.usbcart/CartridgeManager")
	_setup_options()
	_load_settings()

	auto_launch_option.item_selected.connect(_on_auto_launch_changed)
	notifications_check.toggled.connect(_on_notifications_toggled)

func _setup_options() -> void:
	auto_launch_option.clear()
	auto_launch_option.add_item("Always auto-launch", 0)
	auto_launch_option.add_item("Auto-launch single cartridge", 1)
	auto_launch_option.add_item("Auto-launch if default", 2)
	auto_launch_option.add_item("Never auto-launch", 3)

	# Disable controls if manager missing
	var enabled := manager != null
	auto_launch_option.disabled = not enabled
	notifications_check.disabled = not enabled

func _load_settings() -> void:
	if manager == null:
		return

	match manager.auto_launch_mode:
		"always":
			auto_launch_option.select(0)
		"single":
			auto_launch_option.select(1)
		"default":
			auto_launch_option.select(2)
		"never":
			auto_launch_option.select(3)

	notifications_check.button_pressed = manager.show_notifications

func _on_auto_launch_changed(index: int) -> void:
	if manager == null:
		return

	var modes := ["always", "single", "default", "never"]
	if index < 0 or index >= modes.size():
		return

	manager.auto_launch_mode = modes[index]

	var settings = get_node_or_null("/root/SettingsManager")
	if settings:
		settings.set_value("usbcart", "auto_launch_mode", manager.auto_launch_mode)

func _on_notifications_toggled(enabled: bool) -> void:
	if manager == null:
		return

	manager.show_notifications = enabled

	var settings = get_node_or_null("/root/SettingsManager")
	if settings:
		settings.set_value("usbcart", "show_notifications", enabled)
