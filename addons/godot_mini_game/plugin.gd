@tool
extends EditorPlugin

const SDK_AUTOLOAD := "MiniGameSDK"
const SDK_PATH := "res://addons/godot_mini_game/MiniGameSDK.gd"
const SDK_AUTOLOAD_SETTING := "autoload/" + SDK_AUTOLOAD
const Exporter = preload("res://addons/godot_mini_game/exporter.gd")

var dock: Control
var _splash_export: EditorExportPlugin

func _enter_tree() -> void:
	if OS.get_cmdline_user_args().has(Exporter.OMIT_BOOT_SPLASH_ARG):
		_splash_export = SplashExport.new()
		add_export_plugin(_splash_export)
	dock = preload("res://addons/godot_mini_game/export_dock.tscn").instantiate()
	add_control_to_dock(DOCK_SLOT_RIGHT_BL, dock)

	if not ProjectSettings.has_setting(SDK_AUTOLOAD_SETTING):
		add_autoload_singleton(SDK_AUTOLOAD, SDK_PATH)
	elif _current_autoload_path() != SDK_PATH:
		push_error(
			"Godot Mini Game cannot register %s because the name is already used by %s" % [
				SDK_AUTOLOAD,
				_current_autoload_path(),
			]
		)


func _exit_tree() -> void:
	if _splash_export:
		remove_export_plugin(_splash_export)
	if dock:
		remove_control_from_docks(dock)
		dock.queue_free()
		dock = null
	# Ownership is derived from the path, not transient editor-session state. This
	# keeps disable/uninstall behavior correct after the editor has been restarted
	# while still preserving a user autoload that merely shares the same name.
	if _current_autoload_path() == SDK_PATH:
		remove_autoload_singleton(SDK_AUTOLOAD)


func _current_autoload_path() -> String:
	if not ProjectSettings.has_setting(SDK_AUTOLOAD_SETTING):
		return ""
	return str(ProjectSettings.get_setting(SDK_AUTOLOAD_SETTING, "")).trim_prefix("*")


class SplashExport extends EditorExportPlugin:
	const BOOT_IMAGE := "application/boot_splash/image"
	const SHOW_IMAGE := "application/boot_splash/show_image"
	var _settings := {}

	func _get_name() -> String:
		return "GodotMiniGameSplash"

	func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		_settings = {
			BOOT_IMAGE: ProjectSettings.get_setting(BOOT_IMAGE, ""),
			SHOW_IMAGE: ProjectSettings.get_setting(SHOW_IMAGE, true),
		}
		ProjectSettings.set_setting(BOOT_IMAGE, "")
		ProjectSettings.set_setting(SHOW_IMAGE, false)

	func _export_end() -> void:
		for setting in _settings:
			ProjectSettings.set_setting(setting, _settings[setting])
		_settings.clear()
