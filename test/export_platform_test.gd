extends SceneTree

const MiniGameExportPlatform = preload("res://addons/godot_minigame/editor/export_platform.gd")
const Exporter = preload("res://addons/godot_minigame/editor/exporter.gd")


func _init() -> void:
	var failed := false
	failed = not _test_platform_specs() or failed
	failed = not _test_output_dir_resolution() or failed
	failed = not _test_template_mode_resolution() or failed
	failed = not _test_export_mini_game_with_pack() or failed
	if failed:
		quit(1)
		return
	print("ALL EXPORT PLATFORM UNIT TESTS PASSED")
	quit(0)


func _assert(cond: bool, msg: String) -> bool:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		return false
	return true


func _test_platform_specs() -> bool:
	var expected := {
		"wechat": ["WeChat Mini Game", "application/appid", false],
		"douyin": ["Douyin Mini Game", "application/appid", false],
		"tiktok": ["TikTok Mini Game", "application/client_key", true],
	}
	for id in expected:
		if not _assert(MiniGameExportPlatform.PLATFORM_SPECS.has(id), "missing spec for %s" % id):
			return false
		var spec: Dictionary = MiniGameExportPlatform.PLATFORM_SPECS[id]
		if not _assert(spec.get("name") == expected[id][0], "name mismatch for %s" % id):
			return false
		if not _assert(spec.get("id_option") == expected[id][1], "id_option mismatch for %s" % id):
			return false
		if not _assert(bool(spec.get("id_required")) == expected[id][2], "id_required mismatch for %s" % id):
			return false
	return true


func _test_output_dir_resolution() -> bool:
	var dir_from_file := MiniGameExportPlatform._resolve_output_dir("res://build/wechat/game.json")
	var expected := ProjectSettings.globalize_path("res://build/wechat").simplify_path()
	if not _assert(dir_from_file == expected, "expected %s got %s" % [expected, dir_from_file]):
		return false
	var dir_direct := MiniGameExportPlatform._resolve_output_dir("res://build/wechat")
	if not _assert(dir_direct == expected, "expected %s got %s" % [expected, dir_direct]):
		return false
	if not _assert(MiniGameExportPlatform._resolve_output_dir("") == "", "empty path should return empty"):
		return false
	return true


func _test_template_mode_resolution() -> bool:
	if not _assert(MiniGameExportPlatform._resolve_template_mode("default") == "default",
		"explicit default should stay default"):
		return false
	if not _assert(MiniGameExportPlatform._resolve_template_mode("external") == "external",
		"explicit external should stay external"):
		return false
	if not _assert(MiniGameExportPlatform._resolve_template_mode("") == "default",
		"empty mode should fall back to default"):
		return false
	if not _assert(MiniGameExportPlatform._resolve_template_mode("auto") == "default",
		"legacy auto mode should fall back to default"):
		return false
	return true


func _test_export_mini_game_with_pack() -> bool:
	var mode := "external"
	var status := Exporter.get_template_status(mode)
	if not bool(status.get("ready", false)):
		mode = "default"
		status = Exporter.get_template_status(mode)
	if not bool(status.get("ready", false)):
		print("SKIP export_mini_game_with_pack: no template installed for ", Exporter.get_godot_version_key())
		return true

	var exporter := Exporter.new()
	exporter.template_mode = mode
	var out_dir := OS.get_temp_dir().path_join("godot_minigame_with_pack_unit_test")
	var err := exporter.export_mini_game_with_pack(
		"wechat",
		"wx_unit_test_001",
		"portrait",
		out_dir,
		func(pck_path: String) -> Error:
			var f := FileAccess.open(pck_path, FileAccess.WRITE)
			if f == null:
				return ERR_CANT_CREATE
			f.store_buffer("GDPC".to_utf8_buffer())
			f.close()
			return OK,
	)
	if not _assert(err == OK, "export_mini_game_with_pack failed: %s" % error_string(err)):
		return false
	var ok := true
	for rel in ["game.json", "game.js", "adapter.js", "engine/godot.bin", "engine/godot.wasm.br", "js/libs/godot.js"]:
		if not _assert(FileAccess.file_exists(out_dir.path_join(rel)), "missing exported file: %s" % rel):
			ok = false
	exporter._rm_rf(out_dir)
	return ok
