extends SceneTree
## Headless helper invoked by prepare_dlink_test.py to export the dynamic-link
## probe project through the official godot-minigame Exporter pipeline.
##
## Usage:
##   godot --headless --path <repo> --script res://test/dlink/export_dlink.gd -- \
##     <platform> <appid> <orientation> <output_dir> <pck_path> <template_path> [project_root]

const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 6:
		push_error("Usage: export_dlink.gd -- <platform> <appid> <orientation> <output_dir> <pck_path> <template_path> [project_root]")
		quit(2)
		return

	var platform := args[0]
	var appid := args[1]
	var orientation := args[2]
	var output_dir := args[3]
	var pck_path := args[4]
	var template_path := args[5]
	var project_root := args[6] if args.size() >= 7 else ""

	var exporter := Exporter.new()
	exporter.gdextension_project_root = project_root
	exporter.log_callback = func(message: String) -> void:
		print("[dlink-export] ", message)

	var err := exporter.export_mini_game_with_pack(
		platform,
		appid,
		orientation,
		output_dir,
		func(target_pck_path: String) -> Error:
			if not FileAccess.file_exists(pck_path):
				return ERR_FILE_NOT_FOUND
			return DirAccess.copy_absolute(pck_path, target_pck_path),
		template_path,
	)
	if err != OK:
		push_error("export_mini_game_with_pack failed: %s" % error_string(err))
		quit(1)
		return
	print("DLINK_EXPORT_OK ", output_dir)
	quit(0)
