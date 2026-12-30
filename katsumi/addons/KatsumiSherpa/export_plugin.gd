
@tool
extends EditorPlugin

var export_plugin: EditorExportPlugin

func _enter_tree() -> void:
	export_plugin = AndroidExportPlugin.new()
	add_export_plugin(export_plugin)

func _exit_tree() -> void:
	if export_plugin != null:
		remove_export_plugin(export_plugin)
		export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:
	var _plugin_name := "KatsumiSherpa"

	func _supports_platform(platform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_name() -> String:
		return _plugin_name

	func _get_android_libraries(
		platform,
		debug: bool
	) -> PackedStringArray:
		var relative_path: String

		if debug:
			relative_path = "KatsumiSherpa/bin/debug/KatsumiSherpa-debug.aar"
		else:
			relative_path = "KatsumiSherpa/bin/release/KatsumiSherpa-release.aar"

		var full_path := "res://addons/" + relative_path

		if not FileAccess.file_exists(full_path):
			push_error("KATSUMI SHERPA: AAR NAO ENCONTRADO: " + full_path)
			return PackedStringArray()

		print("KATSUMI SHERPA: AAR INCLUIDO: ", relative_path)
		return PackedStringArray([relative_path])
