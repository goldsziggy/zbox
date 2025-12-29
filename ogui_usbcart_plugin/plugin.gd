extends Plugin

## USB Cartridge Support Plugin for OpenGamepadUI
##
## This plugin adds support for USB game cartridges with automatic detection
## and launching via DBus communication with the cartridge-scanner daemon.

const CartridgeManager = preload("res://plugins/org.opengamepadui.usbcart/autoload/cartridge_manager.gd")
const CartridgeOverlay = preload("res://plugins/org.opengamepadui.usbcart/ui/cartridge_overlay.tscn")
const SettingsPanel = preload("res://plugins/org.opengamepadui.usbcart/ui/settings_panel.tscn")

var manager: CartridgeManager
var overlay: Control

func _init() -> void:
	logger.info("USB Cartridge plugin initializing")

func _ready() -> void:
	logger.info("USB Cartridge plugin ready")

	# Create global cartridge manager
	manager = CartridgeManager.new()
	manager.name = "CartridgeManager"
	add_child(manager)

	# Create and register overlay
	_setup_overlay()

	# Register library provider (if applicable)
	_register_library()

	logger.info("USB Cartridge plugin initialized successfully")

func get_settings_menu():
	return SettingsPanel.instantiate()

## Set up the cartridge overlay UI
func _setup_overlay() -> void:
	overlay = CartridgeOverlay.instantiate()

	# Try to add to overlay container
	var home_state = get_tree().root.get_node_or_null("Main/HomeState")
	if not home_state:
		logger.warn("HomeState not found, overlay may not be available")
		return

	var overlay_container = home_state.get_node_or_null("OverlayContainer")
	if overlay_container:
		overlay_container.add_child(overlay)
		logger.info("Cartridge overlay registered")
	else:
		logger.warn("OverlayContainer not found, overlay may not be available")

## Register as a library provider
func _register_library() -> void:
	var library_manager = get_tree().root.get_node_or_null("Main/LibraryManager")
	if library_manager and library_manager.has_method("register_provider"):
		# Register our manager as a library provider
		library_manager.register_provider("USB Cartridges", manager)
		logger.info("Registered as library provider")
	else:
		logger.debug("LibraryManager not available, skipping registration")

## Called when the plugin is being unloaded
func unload() -> void:
	logger.info("USB Cartridge plugin unloading")

	# Stop monitoring DBus
	if manager:
		manager.stop_monitoring()
		manager.queue_free()

	# Remove overlay
	if overlay:
		overlay.queue_free()

	logger.info("USB Cartridge plugin unloaded")
