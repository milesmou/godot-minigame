@tool
extends EditorExportPlugin
## Excludes plugin entry, editor/ tooling, and non-target platform runtime
## scripts from exported PCK packages, and auto-includes dynamically loaded
## target-platform runtime scripts when exporting selected scenes/resources.

const HOOK_NAME := "0 Godot Mini Game Export Filter"
const ADDON_PREFIX := "res://addons/godot-minigame/"
const RUNTIME_PREFIX := ADDON_PREFIX + "runtime/"
const NATIVE_OS_DIRS := ["windows", "macos", "linux", "android", "ios"]
const MINIGAME_HOST_DIRS := ["wechat", "bytedance"]
const SPINE_LICENSE_TARGET := ADDON_PREFIX + "SPINE_LICENSE.txt"
const LEGACY_SPINE_PREFIX := "res://addons/spine-godot-minigame/"


const Exporter = preload("exporter.gd")
const FONT_SETTING := "gui/theme/custom_font"
const FONT_SOURCE := ADDON_PREFIX + "editor/fonts/MiniGameSans.ttf"
const FONT_TARGET := RUNTIME_PREFIX + "minigame/MiniGameSans.fontdata"
const FONT_LICENSE := ADDON_PREFIX + "editor/fonts/OFL.txt"
var _previous_font: Variant
var _using_default_font := false
var _spine_license_added := false


func _enable_default_font(features: PackedStringArray, preset: EditorExportPreset) -> void:
	if not features.has("minigame") and not OS.get_cmdline_user_args().has(Exporter.MINIGAME_PACK_ARG):
		return
	if Exporter.project_default_font_configured(preset):
		return
	var imported := ConfigFile.new()
	if imported.load(FONT_SOURCE + ".import") != OK:
		push_error("MiniGame: import the bundled MiniGameSans.ttf before exporting.")
		return
	var data := FileAccess.get_file_as_bytes(imported.get_value("remap", "path", ""))
	var license := FileAccess.get_file_as_bytes(FONT_LICENSE)
	if data.is_empty() or license.is_empty():
		push_error("MiniGame: missing bundled font data or OFL license.")
		return
	add_file(FONT_TARGET, data, false)
	add_file(FONT_TARGET.get_base_dir().path_join("OFL.txt"), license, false)
	_previous_font = ProjectSettings.get_setting(FONT_SETTING)
	_using_default_font = true
	ProjectSettings.set_setting(FONT_SETTING, FONT_TARGET)


func _export_end() -> void:
	if _using_default_font:
		ProjectSettings.set_setting(FONT_SETTING, _previous_font)
		_using_default_font = false


func _get_name() -> String:
	# Export hooks run in name order. Prefix with "0 " so this filter runs
	# before Godot's built-in "GDScript" export plugin compiles scripts.
	return HOOK_NAME


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	_spine_license_added = false
	var preset := get_export_preset()
	if preset == null:
		return
	_enable_default_font(features, preset)
	if preset.get_export_filter() == EditorExportPreset.EXPORT_ALL_RESOURCES:
		return

	var exported_files := preset.get_files_to_export()
	for script_path in collect_runtime_scripts(features):
		if exported_files.has(script_path) or _is_autoload_script(script_path):
			continue
		if FileAccess.file_exists(script_path):
			add_file(script_path, FileAccess.get_file_as_bytes(script_path), false)


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	# Godot runs _export_begin before the platform resolves the selected template.
	# The template is known when save_pack starts visiting project files.
	var version := spine_export_version(features)
	var spine := not version.is_empty()
	if spine and not _spine_license_added:
		add_file(SPINE_LICENSE_TARGET, FileAccess.get_file_as_bytes(Exporter.SPINE_LICENSES[version]), false)
		_spine_license_added = true
	if should_skip(path, features, spine):
		skip()


static func collect_runtime_scripts(
	features: PackedStringArray,
	runtime_dir: String = RUNTIME_PREFIX,
) -> PackedStringArray:
	var result := PackedStringArray()
	var normalized_root := runtime_dir if runtime_dir.ends_with("/") else runtime_dir + "/"
	_scan_runtime_dir(normalized_root, normalized_root, features, result)
	result.sort()
	return result


static func _scan_runtime_dir(
	root_dir: String,
	current_dir: String,
	features: PackedStringArray,
	out: PackedStringArray,
) -> void:
	var dir := DirAccess.open(current_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	while true:
		var entry := dir.get_next()
		if entry.is_empty():
			break
		if entry.begins_with("."):
			continue
		var full_path := current_dir.path_join(entry)
		if dir.current_is_dir():
			_scan_runtime_dir(root_dir, full_path, features, out)
		elif entry.ends_with(".gd"):
			var rel := full_path.trim_prefix(root_dir)
			var logical_path := RUNTIME_PREFIX + rel
			if not should_skip(logical_path, features):
				out.append(full_path)
	dir.list_dir_end()


static func _is_autoload_script(path: String) -> bool:
	for prop in ProjectSettings.get_property_list():
		var name := str(prop.get("name", ""))
		if not name.begins_with("autoload/"):
			continue
		var value := str(ProjectSettings.get_setting(name, "")).trim_prefix("*")
		if value == path:
			return true
	return false


static func is_minigame_export(features: PackedStringArray) -> bool:
	return features.has("minigame") or OS.get_cmdline_user_args().has(Exporter.MINIGAME_PACK_ARG)


static func spine_export_version(features: PackedStringArray) -> String:
	if not is_minigame_export(features):
		return ""
	var version := str(Engine.get_meta(Exporter.SPINE_EXPORT_META, ""))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(Exporter.SPINE_PACK_ARG):
			version = arg.trim_prefix(Exporter.SPINE_PACK_ARG)
			break
	return version if Exporter.SPINE_LICENSES.has(version) else ""


static func should_skip(
	path: String,
	features: PackedStringArray,
	spine_template: bool = false,
) -> bool:
	if path.begins_with(LEGACY_SPINE_PREFIX):
		return true
	if spine_template and (
		path == Exporter.SPINE_EXTENSION
		or (path.begins_with("res://bin/") and "/libspine_godot." in path)
	):
		return true
	if not path.begins_with(ADDON_PREFIX):
		return false
	if not path.begins_with(RUNTIME_PREFIX):
		return true

	var rel := path.trim_prefix(RUNTIME_PREFIX)
	var is_minigame := features.has("minigame")
	var is_web := features.has("web") and not is_minigame

	if rel.begins_with("native/"):
		if is_minigame or is_web:
			return true
		var native_rel := rel.trim_prefix("native/")
		for os_name in NATIVE_OS_DIRS:
			if native_rel.begins_with(os_name + "/"):
				return not _has_native_os_feature(features, os_name)
		return false

	if rel.begins_with("minigame/"):
		if not is_minigame:
			return true
		var host_rel := rel.trim_prefix("minigame/")
		for host_name in MINIGAME_HOST_DIRS:
			if host_rel.begins_with(host_name + "/"):
				return not _has_minigame_host_feature(features, host_name)
		return false

	if rel.begins_with("web/"):
		return not is_web

	return false


static func _has_native_os_feature(features: PackedStringArray, os_name: String) -> bool:
	if features.has(os_name):
		return true
	if os_name == "linux" and features.has("linuxbsd"):
		return true
	return false


static func _has_minigame_host_feature(features: PackedStringArray, host_name: String) -> bool:
	if host_name == "wechat":
		return features.has("wechat")
	if host_name == "bytedance":
		return features.has("bytedance") or features.has("douyin") or features.has("tiktok")
	return features.has(host_name)
