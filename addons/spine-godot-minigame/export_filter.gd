@tool
extends EditorExportPlugin

const ROOT := "res://addons/spine-godot-minigame/"
const EXTENSION := "res://bin/spine_godot_extension.gdextension"


func _get_name() -> String:
	return "0 Spine Godot Mini Game Filter"


static func is_minigame(features: PackedStringArray) -> bool:
	return features.has("minigame") or OS.get_cmdline_user_args().has("--godot-mini-game-pack")


func _export_begin(features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
	var license := ROOT + "SPINE_LICENSE.txt"
	if is_minigame(features) and FileAccess.file_exists(license):
		add_file(license, FileAccess.get_file_as_bytes(license), false)


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	if should_skip(path, features):
		skip()


static func should_skip(path: String, features: PackedStringArray) -> bool:
	if path.begins_with(ROOT):
		return true
	if not is_minigame(features):
		return false
	# The official bin directory may also contain other GDExtensions.
	return path == EXTENSION or (path.begins_with("res://bin/") and "/libspine_godot." in path)
