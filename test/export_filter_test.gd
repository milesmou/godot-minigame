extends SceneTree

const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")
const ExportFilter = preload("res://addons/godot-minigame/editor/export_filter.gd")


func _init() -> void:
	var failed := false
	failed = not _test_hook_ordering() or failed
	failed = not _test_editor_and_root_excluded() or failed
	failed = not _test_runtime_cross_platform_included() or failed
	failed = not _test_platform_subdirs() or failed
	var mini := PackedStringArray(["web", "minigame", "wechat"])
	var web := PackedStringArray(["web"])
	for version in ["4.2", "4.3"]:
		Engine.set_meta(Exporter.SPINE_EXPORT_META, version)
		failed = ExportFilter.spine_export_version(mini) != version or failed
		failed = not ExportFilter.spine_export_version(web).is_empty() or failed
		failed = not FileAccess.file_exists(Exporter.SPINE_LICENSES[version]) or failed
	Engine.remove_meta(Exporter.SPINE_EXPORT_META)
	failed = not ExportFilter.spine_export_version(mini).is_empty() or failed
	failed = not Exporter.spine_dependency_error("").is_empty() or failed
	var extension := "res://bin/spine_godot_extension.gdextension"
	var library := "res://bin/web/libspine_godot.web.template_release.wasm32.wasm"
	for platform in ["windows", "linux", "macos", "android", "ios", "web"]:
		failed = ExportFilter.should_skip(extension, PackedStringArray([platform])) or failed
		failed = ExportFilter.should_skip(library, PackedStringArray([platform])) or failed
	for host in ["wechat", "douyin", "tiktok"]:
		var features := PackedStringArray(["web", "minigame", host])
		failed = ExportFilter.should_skip(extension, features, false) or failed
		failed = ExportFilter.should_skip(library, features, false) or failed
		failed = not ExportFilter.should_skip(extension, features, true) or failed
		failed = not ExportFilter.should_skip(library, features, true) or failed
		failed = ExportFilter.should_skip("res://bin/other.gdextension", features, true) or failed
		failed = ExportFilter.should_skip("res://actors/hero.skel", features, true) or failed
		failed = not ExportFilter.should_skip(
			"res://addons/spine-godot-minigame/plugin.cfg", features) or failed
	failed = not _test_collect_runtime_scripts() or failed
	if failed:
		quit(1)
		return
	print("export_filter_test.gd: ok")
	quit(0)


func _assert(cond: bool, msg: String) -> bool:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		return false
	return true


func _test_hook_ordering() -> bool:
	var hook_name: String = ExportFilter.HOOK_NAME
	return _assert(hook_name < "GDScript", "Export filter name '%s' must sort before 'GDScript'" % hook_name)


func _test_editor_and_root_excluded() -> bool:
	var presets: Array[PackedStringArray] = [
		PackedStringArray(["windows", "pc"]),
		PackedStringArray(["web", "wasm32", "minigame", "wechat"]),
		PackedStringArray(["web", "wasm32"]),
	]
	var excluded_paths := [
		"res://addons/godot-minigame/plugin.cfg",
		"res://addons/godot-minigame/plugin.gd",
		"res://addons/godot-minigame/GODOT_COPYRIGHT.txt",
		"res://addons/godot-minigame/THIRD_PARTY_NOTICES.md",
		"res://addons/godot-minigame/editor/exporter.gd",
		"res://addons/godot-minigame/editor/export_platform.gd",
		"res://addons/godot-minigame/editor/certified_templates.json",
		"res://addons/godot-minigame/editor/icons/wechat.svg",
		"res://addons/godot-minigame/editor/templates/common/adapter.js",
	]
	for features in presets:
		for path in excluded_paths:
			if not _assert(ExportFilter.should_skip(path, features), "Expected skip for %s (%s)" % [path, features]):
				return false
	return true


func _test_runtime_cross_platform_included() -> bool:
	var sdk_path := "res://addons/godot-minigame/runtime/MiniGameSDK.gd"
	for features in [
		PackedStringArray(["windows", "pc"]),
		PackedStringArray(["android"]),
		PackedStringArray(["web", "wasm32", "minigame", "wechat"]),
		PackedStringArray(["web", "wasm32"]),
	]:
		if not _assert(not ExportFilter.should_skip(sdk_path, features), "Cross-platform runtime must stay in %s" % [features]):
			return false
	if not _assert(not ExportFilter.should_skip("res://scripts/main.gd", PackedStringArray(["windows"])),
		"Non-addon files must never be skipped"):
		return false
	return true


func _test_platform_subdirs() -> bool:
	var win := PackedStringArray(["windows", "pc"])
	var wx := PackedStringArray(["web", "wasm32", "minigame", "wechat"])
	var dy := PackedStringArray(["web", "wasm32", "minigame", "douyin"])
	var web := PackedStringArray(["web", "wasm32"])

	# Native pack: keeps runtime/native/ shared + windows/, skips android/ and runtime/minigame/
	if not _assert(not ExportFilter.should_skip("res://addons/godot-minigame/runtime/native/shared.gd", win), "native shared"):
		return false
	if not _assert(not ExportFilter.should_skip("res://addons/godot-minigame/runtime/native/windows/win.gd", win), "native windows"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/native/android/and.gd", win), "skip android on windows"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/minigame/common.gd", win), "skip minigame on windows"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/web/browser.gd", win), "skip web on windows"):
		return false

	# Minigame pack: keeps runtime/minigame/ shared + target host, skips other host, runtime/native/, and runtime/web/
	if not _assert(not ExportFilter.should_skip("res://addons/godot-minigame/runtime/minigame/common.gd", wx), "minigame shared on wx"):
		return false
	if not _assert(not ExportFilter.should_skip("res://addons/godot-minigame/runtime/minigame/wechat/wx.gd", wx), "wechat on wx"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/minigame/bytedance/tt.gd", wx), "skip bytedance on wx"):
		return false
	if not _assert(not ExportFilter.should_skip("res://addons/godot-minigame/runtime/minigame/bytedance/tt.gd", dy), "bytedance on douyin"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/native/shared.gd", wx), "skip native on wx"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/web/browser.gd", wx), "skip web on wx"):
		return false

	# Browser Web pack: keeps runtime/ common + runtime/web/, skips runtime/native/ and runtime/minigame/
	if not _assert(not ExportFilter.should_skip("res://addons/godot-minigame/runtime/web/browser.gd", web), "keep web on browser web"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/native/shared.gd", web), "skip native on web"):
		return false
	if not _assert(ExportFilter.should_skip("res://addons/godot-minigame/runtime/minigame/common.gd", web), "skip minigame on web"):
		return false
	return true


func _test_collect_runtime_scripts() -> bool:
	var tmp := OS.get_temp_dir().path_join("godot_minigame_export_filter_test_%d" % OS.get_process_id())
	var files := [
		"common.gd",
		"web/browser.gd",
		"native/shared.gd",
		"native/windows/win.gd",
		"native/android/and.gd",
		"minigame/shared.gd",
		"minigame/wechat/wx.gd",
		"minigame/bytedance/tt.gd",
	]
	for rel in files:
		var full := tmp.path_join(rel)
		DirAccess.make_dir_recursive_absolute(full.get_base_dir())
		var f := FileAccess.open(full, FileAccess.WRITE)
		if f == null:
			push_error("Failed to create fixture: " + full)
			return false
		f.store_string("extends RefCounted\n")
		f.close()

	var ok := true
	var check := func(label: String, features: PackedStringArray, expected_rels: Array) -> bool:
		var got := ExportFilter.collect_runtime_scripts(features, tmp)
		var got_rels: Array[String] = []
		var prefix := tmp + "/"
		for p in got:
			got_rels.append(p.trim_prefix(prefix))
		expected_rels.sort()
		return _assert(got_rels == expected_rels, "%s: expected %s got %s" % [label, expected_rels, got_rels])

	ok = check.call("web", PackedStringArray(["web", "wasm32"]), ["common.gd", "web/browser.gd"]) and ok
	ok = check.call("wechat", PackedStringArray(["web", "wasm32", "minigame", "wechat"]), ["common.gd", "minigame/shared.gd", "minigame/wechat/wx.gd"]) and ok
	ok = check.call("douyin", PackedStringArray(["web", "wasm32", "minigame", "douyin"]), ["common.gd", "minigame/shared.gd", "minigame/bytedance/tt.gd"]) and ok
	ok = check.call("windows", PackedStringArray(["windows", "pc"]), ["common.gd", "native/shared.gd", "native/windows/win.gd"]) and ok

	_remove_dir_recursive(tmp)
	return ok


func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	while true:
		var entry := dir.get_next()
		if entry.is_empty():
			break
		if entry == "." or entry == "..":
			continue
		var full := path.path_join(entry)
		if dir.current_is_dir():
			_remove_dir_recursive(full)
		else:
			DirAccess.remove_absolute(full)
	dir.list_dir_end()
	DirAccess.remove_absolute(path)
