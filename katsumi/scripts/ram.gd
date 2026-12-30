extends Label

# ============================================================
# KASUMI PERFORMANCE MONITOR V2
# ============================================================

@export var update_interval: float = 0.5

var timer: float = 0.0

var rss_mb: float = 0.0
var peak_rss_mb: float = 0.0


func _ready() -> void:
	_update_stats()


func _process(delta: float) -> void:
	timer += delta

	if timer >= update_interval:
		timer = 0.0
		_update_stats()


func _update_stats() -> void:
	var godot_bytes: int = OS.get_static_memory_usage()
	var godot_mb: float = godot_bytes / 1048576.0

	rss_mb = _get_android_rss_mb()

	if rss_mb > peak_rss_mb:
		peak_rss_mb = rss_mb

	var fps: float = Engine.get_frames_per_second()

	text = (
		"RAM REAL: %.1f MB\n"
		+ "Godot: %.1f MB\n"
		+ "Pico: %.1f MB\n"
		+ "FPS: %.0f"
	) % [
		rss_mb,
		godot_mb,
		peak_rss_mb,
		fps
	]


# ============================================================
# RAM REAL DO PROCESSO
# ============================================================

func _get_android_rss_mb() -> float:
	var file := FileAccess.open(
		"/proc/self/status",
		FileAccess.READ
	)

	if file == null:
		return -1.0

	while not file.eof_reached():
		var line := file.get_line()

		if line.begins_with("VmRSS:"):
			file.close()

			var cleaned := line.replace(
				"VmRSS:",
				""
			)

			cleaned = cleaned.replace(
				"kB",
				""
			)

			cleaned = cleaned.strip_edges()

			# Remove tabs/espacos extras.
			var parts := cleaned.split(
				" ",
				false
			)

			if parts.size() > 0:
				var kb: float = float(
					parts[0]
				)

				return kb / 1024.0

			return -1.0

	file.close()

	return -1.0
