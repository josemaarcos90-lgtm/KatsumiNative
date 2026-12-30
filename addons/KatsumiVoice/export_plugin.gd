
@tool
extends EditorPlugin

var export_plugin: EditorExportPlugin

func _enter_tree() -> void:
	export_plugin = KatsumiVoiceExportPlugin.new()
	add_export_plugin(export_plugin)

func _exit_tree() -> void:
	if export_plugin != null:
		remove_export_plugin(export_plugin)
		export_plugin = null

class KatsumiVoiceExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "KatsumiVoice"

	func _supports_platform(platform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(platform, debug: bool) -> PackedStringArray:
		var path := "KatsumiVoice/bin/debug/KatsumiVoice-debug.aar" if debug else "KatsumiVoice/bin/release/KatsumiVoice-release.aar"

		if FileAccess.file_exists("res://addons/" + path):
			return PackedStringArray([path])

		push_warning("KatsumiVoice: AAR ainda não foi compilado: " + path)
		return PackedStringArray()
