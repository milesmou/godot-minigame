extends SceneTree

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var exporter = preload("res://addons/godot-minigame/editor/exporter.gd").new()
	var err = exporter._patch_godot_js(args[0], args[1])
	quit(err)
