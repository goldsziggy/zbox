extends Node
class_name DBusMonitor

## Monitors DBus signals for cartridge insertion/removal
## Uses gdbus monitor in a background thread and emits GDScript signals

signal cartridge_inserted(yaml_path: String, mount_point: String)
signal cartridge_removed(yaml_path: String, mount_point: String)

const SERVICE = "org.opengamepadui.Cartridge"
const MONITOR_POLL_MS := 500
const OUTPUT_FILE := "/tmp/ogui_cartridge_monitor.log"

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
	var err := _monitor_thread.start(Callable(self, "_monitor_dbus_signals"))
	if err != OK:
		push_error("[DBusMonitor] Failed to start monitor thread: %s" % error_string(err))
		_monitoring = false
		_monitor_thread = null

func stop_monitoring() -> void:
	_monitoring = false

	if _monitor_pid > 0:
		OS.execute("kill", [str(_monitor_pid)], [], false)
		_monitor_pid = -1

	if _monitor_thread:
		_monitor_thread.wait_to_finish()
		_monitor_thread = null

	# Remove monitor log file to avoid stale reads
	if FileAccess.file_exists(OUTPUT_FILE):
		DirAccess.remove_absolute(OUTPUT_FILE)

func _monitor_dbus_signals() -> void:
	var pid_output: Array = []
	var command := "gdbus monitor --session --dest %s > %s 2>&1 & echo $!" % [SERVICE, OUTPUT_FILE]
	var exit_code := OS.execute("sh", ["-c", command], pid_output, true)

	if exit_code != OK or pid_output.is_empty():
		push_error("[DBusMonitor] Failed to start gdbus monitor: %s" % pid_output)
		_monitoring = false
		return

	_monitor_pid = int(pid_output[0].strip_edges())

	var last_size := 0
	while _monitoring:
		OS.delay_msec(MONITOR_POLL_MS)

		if not FileAccess.file_exists(OUTPUT_FILE):
			continue

		var file := FileAccess.open(OUTPUT_FILE, FileAccess.READ)
		if file == null:
			continue

		var file_size := file.get_length()
		if file_size < last_size:
			last_size = 0

		if file_size <= last_size:
			file.close()
			continue

		file.seek(last_size)
		var new_content := file.get_as_text()
		file.close()
		last_size = file_size

		_parse_monitor_output(new_content)

func _parse_monitor_output(content: String) -> void:
	for raw_line in content.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty():
			continue

		if "CartridgeInserted" in line:
			var params := _extract_signal_params(line)
			if params.size() == 2:
				call_deferred("emit_signal", "cartridge_inserted", params[0], params[1])
		elif "CartridgeRemoved" in line:
			var params := _extract_signal_params(line)
			if params.size() == 2:
				call_deferred("emit_signal", "cartridge_removed", params[0], params[1])

func _extract_signal_params(line: String) -> Array:
	var regex := RegEx.new()
	if regex.compile("\\('([^']+)', '([^']+)'\\)") != OK:
		return []

	var match := regex.search(line)
	if match:
		return [match.get_string(1), match.get_string(2)]

	return []

func _exit_tree() -> void:
	stop_monitoring()
