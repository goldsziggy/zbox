extends RefCounted
class_name Cartridge

## Data class representing a USB game cartridge
## Loads cartridge.yaml metadata and provides launch helpers

var yaml_path: String
var mount_point: String
var config: Dictionary

var name: String
var platform: String
var default: bool
var artwork_path: String
var description: String

func _init(p_yaml_path: String = "", p_mount_point: String = "") -> void:
	yaml_path = p_yaml_path
	mount_point = p_mount_point
	_load_config()

func get_icon_path() -> String:
	var plugin_base = "res://plugins/org.opengamepadui.usbcart"
	var icon_platform := platform if platform.length() > 0 else "unknown"
	return plugin_base.path_join("assets/icons/%s.svg" % icon_platform)

func launch() -> bool:
	var args := [
		yaml_path,
		"--mount-point",
		mount_point
	]

	var pid := OS.create_process("cartridge-launcher", args)
	if pid > 0:
		print("[Cartridge] Launched %s (pid %d)" % [name, pid])
		return true

	push_error("[Cartridge] Failed to launch: %s" % name)
	return false

func _load_config() -> void:
	if yaml_path.is_empty():
		return

	if not FileAccess.file_exists(yaml_path):
		push_error("[Cartridge] YAML not found: %s" % yaml_path)
		return

	var file := FileAccess.open(yaml_path, FileAccess.READ)
	if file == null:
		push_error("[Cartridge] Failed to open YAML: %s" % yaml_path)
		return

	var yaml_text := file.get_as_text()
	file.close()

	config = _parse_yaml(yaml_text)

	name = config.get("name", "Unknown Cartridge")
	platform = config.get("platform", "unknown")
	default = config.get("default", false)
	description = config.get("description", "")

	if config.has("artwork"):
		artwork_path = mount_point.path_join(str(config["artwork"]))
	else:
		artwork_path = ""

func _parse_yaml(text: String) -> Dictionary:
	var result: Dictionary = {}
	var lines := text.split("\n")

	for line in lines:
		var trimmed := line.strip_edges()
		if trimmed.is_empty() or trimmed.begins_with("#"):
			continue

		if ":" in trimmed:
			var parts := trimmed.split(":", true, 1)
			if parts.size() != 2:
				continue

			var key := parts[0].strip_edges()
			var value := parts[1].strip_edges()

			if value.begins_with('"') and value.ends_with('"') and value.length() >= 2:
				value = value.substr(1, value.length() - 2)

			if value == "true":
				result[key] = true
			elif value == "false":
				result[key] = false
			else:
				result[key] = value

	return result
