extends RefCounted
class_name DBusClient

## Wrapper for gdbus CLI to communicate with cartridge service
## Provides simple helpers for cartridge queries and availability checks

const SERVICE = "org.opengamepadui.Cartridge"
const OBJECT_PATH = "/org/opengamepadui/Cartridge"
const INTERFACE = "org.opengamepadui.Cartridge"

## Call GetCartridges method
static func get_cartridges() -> Array:
	var output: Array = []
	var exit_code := OS.execute("gdbus", [
		"call",
		"--session",
		"--dest", SERVICE,
		"--object-path", OBJECT_PATH,
		"--method", INTERFACE + ".GetCartridges"
	], output, true)

	if exit_code != OK:
		push_error("[DBusClient] Failed to call GetCartridges (exit %d): %s" % [exit_code, output])
		return []

	return _parse_cartridge_list(_join_output(output))

## Call GetCartridge method
static func get_cartridge(yaml_path: String) -> Dictionary:
	var output: Array = []
	var exit_code := OS.execute("gdbus", [
		"call",
		"--session",
		"--dest", SERVICE,
		"--object-path", OBJECT_PATH,
		"--method", INTERFACE + ".GetCartridge",
		yaml_path
	], output, true)

	if exit_code != OK:
		push_error("[DBusClient] Failed to call GetCartridge (exit %d): %s" % [exit_code, output])
		return {}

	return _parse_cartridge_tuple(_join_output(output))

## Check if DBus service is available
static func is_service_available() -> bool:
	var output: Array = []
	var exit_code := OS.execute("gdbus", [
		"introspect",
		"--session",
		"--dest", SERVICE,
		"--object-path", OBJECT_PATH
	], output, true)

	if exit_code != OK:
		return false

	return true

## Parse gdbus array output: [('path1', 'mount1'), ('path2', 'mount2')]
static func _parse_cartridge_list(text: String) -> Array:
	var result: Array = []
	var regex := RegEx.new()

	if regex.compile("\\('([^']+)', '([^']+)'\\)") != OK:
		return result

	for match in regex.search_all(text):
		result.append({
			"yaml_path": match.get_string(1),
			"mount_point": match.get_string(2)
		})

	return result

## Parse gdbus tuple output: ('path', 'mount')
static func _parse_cartridge_tuple(text: String) -> Dictionary:
	var regex := RegEx.new()

	if regex.compile("\\('([^']+)', '([^']+)'\\)") != OK:
		return {}

	var match := regex.search(text)
	if match:
		return {
			"yaml_path": match.get_string(1),
			"mount_point": match.get_string(2)
		}

	return {}

static func _join_output(output: Array) -> String:
	if output.is_empty():
		return ""

	var lines := PackedStringArray()
	for item in output:
		lines.append(str(item))

	return "\n".join(lines)
