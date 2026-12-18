@tool
extends EditorPlugin

## Empacota o AAR do plugin Android "ArcShare" (arquitetura v2) no export
## Android. Sem este export plugin o APK sai sem o singleton `ArcShare` e o
## compartilhamento nativo vira fallback de cópia para a área de transferência.
## Requer "Use Gradle Build" no preset Android (v2 é gravado no manifest via
## manifest merger do Gradle).

var export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	export_plugin = AndroidExportPlugin.new()
	add_export_plugin(export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(export_plugin)
	export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:
	var _plugin_name = "ArcShare"

	func _supports_platform(platform):
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(platform, debug):
		# Mesmo AAR em debug e release: o plugin é Java puro, sem .so próprio.
		# Caminho relativo a res://addons/ (resolvido pelo export do Godot).
		return PackedStringArray(["arc_share/bin/arc_share-release.aar"])

	func _get_name():
		return _plugin_name
