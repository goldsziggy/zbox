extends Node
class_name CartridgeManager

## Manages USB cartridge detection, state, and launching
## Starts DBus monitoring and keeps an in-memory list of cartridges

signal cartridges_changed()
signal cartridge_launched(cartridge: Cartridge)
signal launch_failed(cartridge: Cartridge, error: String)

const DBusMonitor = preload("res://plugins/org.opengamepadui.usbcart/autoload/dbus_monitor.gd")
const DBusClient = preload("res://plugins/org.opengamepadui.usbcart/scripts/dbus_client.gd")
const Cartridge = preload("res://plugins/org.opengamepadui.usbcart/scripts/cartridge.gd")

var active_cartridges: Array[Cartridge] = []
var dbus_monitor: DBusMonitor

# Settings
var auto_launch_mode: String = "single"  # "always", "single", "default", "never"
var show_notifications: bool = true

func _ready() -> void:
	print("[CartridgeManager] Initializing")
	_load_settings()
	_start_monitor()
	_refresh_cartridges()

func _load_settings() -> void:
	var settings = get_node_or_null("/root/SettingsManager")
	if settings:
		auto_launch_mode = settings.get_value("usbcart", "auto_launch_mode", "single")
		show_notifications = settings.get_value("usbcart", "show_notifications", true)

func stop_monitoring() -> void:
	if dbus_monitor:
		dbus_monitor.stop_monitoring()
		dbus_monitor = null

func launch_cartridge(cartridge: Cartridge) -> void:
	if cartridge.launch():
		cartridge_launched.emit(cartridge)
	else:
		launch_failed.emit(cartridge, "Launch failed")

func _start_monitor() -> void:
	if dbus_monitor:
		return

	dbus_monitor = DBusMonitor.new()
	dbus_monitor.name = "DBusMonitor"
	add_child(dbus_monitor)

	dbus_monitor.cartridge_inserted.connect(_on_cartridge_inserted)
	dbus_monitor.cartridge_removed.connect(_on_cartridge_removed)

func _refresh_cartridges() -> void:
	if not DBusClient.is_service_available():
		print("[CartridgeManager] DBus service unavailable, skipping initial refresh")
		return

	var cartridge_data: Array = DBusClient.get_cartridges()
	active_cartridges.clear()

	for data in cartridge_data:
		if not data.has("yaml_path") or not data.has("mount_point"):
			continue
		var cart := Cartridge.new(data["yaml_path"], data["mount_point"])
		active_cartridges.append(cart)

	if not cartridge_data.is_empty():
		print("[CartridgeManager] Loaded %d cartridges from DBus" % active_cartridges.size())

	cartridges_changed.emit()
	_check_auto_launch()

func _on_cartridge_inserted(yaml_path: String, mount_point: String) -> void:
	# Avoid duplicates
	if _find_cartridge_index(yaml_path) >= 0:
		return

	var cart := Cartridge.new(yaml_path, mount_point)
	active_cartridges.append(cart)
	cartridges_changed.emit()
	print("[CartridgeManager] Cartridge inserted: %s" % yaml_path)
	_show_notification("Cartridge detected", cart.name)
	_check_auto_launch()

func _on_cartridge_removed(yaml_path: String, _mount_point: String) -> void:
	var idx := _find_cartridge_index(yaml_path)
	if idx >= 0:
		active_cartridges.remove_at(idx)
		cartridges_changed.emit()
		print("[CartridgeManager] Cartridge removed: %s" % yaml_path)
		_focus_ogui()

func _find_cartridge_index(yaml_path: String) -> int:
	for i in range(active_cartridges.size()):
		if active_cartridges[i].yaml_path == yaml_path:
			return i
	return -1

func _check_auto_launch() -> void:
	match auto_launch_mode:
		"always":
			if active_cartridges.size() > 0:
				launch_cartridge(active_cartridges[0])
		"single":
			if active_cartridges.size() == 1:
				launch_cartridge(active_cartridges[0])
		"default":
			for cart in active_cartridges:
				if cart.default:
					launch_cartridge(cart)
					break
		"never":
			pass

func _show_notification(title: String, message: String) -> void:
	if not show_notifications:
		return

	var notifier = get_node_or_null("/root/NotificationManager")
	if notifier and notifier.has_method("show"):
		notifier.show(title, message)

func _focus_ogui() -> void:
	var win_id := DisplayServer.window_get_window_id()
	DisplayServer.window_set_minimized(win_id, false)
	DisplayServer.window_request_attention(win_id)
