@tool
extends EditorExportPlatformExtension
## Native Godot export platform extension for WeChat, Douyin, and TikTok Mini Games.
## Registers directly in Project -> Export -> Add... alongside built-in platforms.

const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")
const ICONS_DIR := "res://addons/godot-minigame/editor/icons/"

const PLATFORM_SPECS := {
	"wechat": {
		"name": "WeChat Mini Game",
		"os_name": "WeChat Mini Game",
		"id_option": "application/appid",
		"id_required": false,
		"icon": ICONS_DIR + "wechat.svg",
		"bg": "#07C160",
	},
	"douyin": {
		"name": "Douyin Mini Game",
		"os_name": "Douyin Mini Game",
		"id_option": "application/appid",
		"id_required": false,
		"icon": ICONS_DIR + "douyin.svg",
		"bg": "#161823",
	},
	"tiktok": {
		"name": "TikTok Mini Game",
		"os_name": "TikTok Mini Game",
		"id_option": "application/client_key",
		"id_required": true,
		"icon": ICONS_DIR + "tiktok.svg",
		"bg": "#F4F5F7",
	},
}

var _platform_id: String = "wechat"
var _spec: Dictionary = PLATFORM_SPECS["wechat"]
var _logo: Texture2D
var _bbcode_regex: RegEx


func _init(platform_id: String = "wechat") -> void:
	if PLATFORM_SPECS.has(platform_id):
		_platform_id = platform_id
	else:
		_platform_id = "wechat"
	_spec = PLATFORM_SPECS[_platform_id]
	_logo = _load_logo_texture(
		str(_spec.get("icon", "")),
		str(_spec.get("bg", "#07C160")),
	)
	_bbcode_regex = RegEx.new()
	_bbcode_regex.compile("\\[/?[^\\]]+\\]")


func get_platform_id() -> String:
	return _platform_id


func _get_name() -> String:
	return str(_spec.get("name", "Mini Game"))


func _get_os_name() -> String:
	return str(_spec.get("os_name", "Mini Game"))


func _get_logo() -> Texture2D:
	return _logo


func _get_platform_features() -> PackedStringArray:
	return PackedStringArray(["web", "wasm32", "minigame", _platform_id])


func _get_preset_features(_preset: EditorExportPreset) -> PackedStringArray:
	return PackedStringArray(["web", "wasm32", "minigame", _platform_id, "nothreads"])


func _get_binary_extensions(_preset: EditorExportPreset) -> PackedStringArray:
	return PackedStringArray(["json"])


func _is_executable(_path: String) -> bool:
	return false


func _get_export_options() -> Array[Dictionary]:
	var id_option := str(_spec.get("id_option", "application/appid"))
	var options: Array[Dictionary] = [
		{
			"name": id_option,
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
			"default_value": "",
			"update_visibility": false,
		},
		{
			"name": "display/orientation",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_ENUM,
			"hint_string": "portrait,landscape",
			"default_value": "portrait",
			"update_visibility": false,
		},
		{
			"name": "splash/show_game_logo",
			"type": TYPE_BOOL,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
			"default_value": true,
			"update_visibility": true,
		},
		{
			"name": "splash/game_logo",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_FILE,
			"hint_string": "*.png",
			"default_value": "",
			"update_visibility": false,
		},
		{
			"name": "template/source",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_ENUM,
			"hint_string": "default,external",
			"default_value": "default",
			"update_visibility": true,
		},
		{
			"name": "custom_template/release",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_GLOBAL_FILE,
			"hint_string": "*.zip",
			"default_value": "",
			"update_visibility": false,
		},
		{
			"name": "cache/max_mb",
			"type": TYPE_INT,
			"hint": PROPERTY_HINT_RANGE,
			"hint_string": "%d,%d,1" % [Exporter.MIN_CACHE_MAX_MB, Exporter.MAX_CACHE_MAX_MB],
			"default_value": Exporter.DEFAULT_CACHE_MAX_MB,
			"update_visibility": false,
		},
	]
	return options


func _should_update_export_options() -> bool:
	return false


func _get_export_option_visibility(preset: EditorExportPreset, option: String) -> bool:
	if preset == null:
		return true
	if option == "splash/game_logo":
		return bool(preset.get("splash/show_game_logo"))
	if option == "custom_template/release":
		return _resolve_template_mode(str(preset.get("template/source"))) == "external"
	return true


func _get_export_option_warning(preset: EditorExportPreset, option: StringName) -> String:
	if preset == null:
		return ""
	var opt_name := str(option)
	if opt_name == "application/client_key" and bool(_spec.get("id_required", false)):
		if str(preset.get(opt_name)).strip_edges().is_empty():
			return "TikTok Mini Game 导出需要填写 Client Key。"
	elif opt_name == "custom_template/release":
		if _resolve_template_mode(str(preset.get("template/source"))) == "external":
			var custom_path := str(preset.get(opt_name)).strip_edges()
			if not custom_path.is_empty():
				var resolved := ProjectSettings.globalize_path(custom_path)
				if not FileAccess.file_exists(resolved) and not DirAccess.dir_exists_absolute(resolved):
					return "外部模板路径不存在。"
	elif opt_name == "cache/max_mb":
		var cache_max_mb := int(preset.get(opt_name))
		if cache_max_mb < Exporter.MIN_CACHE_MAX_MB or cache_max_mb > Exporter.MAX_CACHE_MAX_MB:
			return "缓存容量上限必须在 %d 到 %d MiB 之间。" % [
				Exporter.MIN_CACHE_MAX_MB, Exporter.MAX_CACHE_MAX_MB,
			]
	elif opt_name == "splash/game_logo" and bool(preset.get("splash/show_game_logo")):
		var resolved_logo := Exporter.resolve_game_logo_path(str(preset.get(opt_name)))
		if not resolved_logo.is_empty():
			if not FileAccess.file_exists(resolved_logo):
				return "游戏 Logo PNG 文件不存在。"
	return ""


func _has_valid_project_configuration(_preset: EditorExportPreset) -> bool:
	return true


func _has_valid_export_configuration(preset: EditorExportPreset, _debug: bool) -> bool:
	var errors := PackedStringArray()
	var missing_templates := false

	if preset == null:
		set_config_missing_templates(false)
		set_config_error("Export preset is missing.")
		return false

	var id_option := str(_spec.get("id_option", "application/appid"))
	if bool(_spec.get("id_required", false)):
		if str(preset.get(id_option)).strip_edges().is_empty():
			errors.append("TikTok Mini Game 导出需要填写 Client Key (%s)。" % id_option)

	if bool(preset.get("splash/show_game_logo")):
		var logo_path := str(preset.get("splash/game_logo")).strip_edges()
		var resolved_logo := Exporter.resolve_game_logo_path(logo_path)
		if not resolved_logo.is_empty():
			if not FileAccess.file_exists(resolved_logo):
				errors.append("游戏 Logo 文件不存在：%s" % logo_path)
	var cache_max_mb := int(preset.get("cache/max_mb"))
	if cache_max_mb < Exporter.MIN_CACHE_MAX_MB or cache_max_mb > Exporter.MAX_CACHE_MAX_MB:
		errors.append("缓存容量上限必须在 %d 到 %d MiB 之间，当前为 %d MiB。" % [
			Exporter.MIN_CACHE_MAX_MB, Exporter.MAX_CACHE_MAX_MB, cache_max_mb,
		])

	var dependency_error := Exporter.spine_dependency_error()
	if not dependency_error.is_empty():
		errors.append(dependency_error)
	var source_mode := _resolve_template_mode(str(preset.get("template/source")))
	var custom_template := ""
	if source_mode == "external":
		custom_template = str(preset.get("custom_template/release")).strip_edges()

	if source_mode == "external" and not custom_template.is_empty():
		var resolved := ProjectSettings.globalize_path(custom_template)
		if not FileAccess.file_exists(resolved) and not DirAccess.dir_exists_absolute(resolved):
			missing_templates = true
			errors.append("找不到外部模板：%s" % custom_template)
	else:
		var status := Exporter.get_template_status(source_mode)
		if not bool(status.get("ready", false)):
			missing_templates = true
			if Exporter.spine_adapter_enabled():
				errors.append("请将 template/source 设为 external，在 custom_template/release 选择与编辑器匹配的 Spine 小游戏模板 ZIP。")
			elif source_mode == "default":
				errors.append(
					"未安装当前编辑器 (%s) 的默认模板。可在「Template → 来源」旁下载模板，或切换为 external 选择 ZIP。"
					% Exporter.get_godot_version_key()
				)
			else:
				errors.append(
					"未找到与当前编辑器 (%s) 匹配的外部模板。请在 custom_template/release 选择自建模板 ZIP。"
					% Exporter.get_godot_version_key()
				)

	set_config_missing_templates(missing_templates)
	set_config_error("\n".join(errors))
	return errors.is_empty()


func _can_export(preset: EditorExportPreset, debug: bool) -> bool:
	return _has_valid_export_configuration(preset, debug) and _has_valid_project_configuration(preset)


func _export_pack(
	preset: EditorExportPreset,
	debug: bool,
	path: String,
	_flags: int,
) -> Error:
	var result := save_pack(preset, debug, path)
	return int(result.get("result", ERR_CANT_CREATE)) as Error


func _export_zip(
	preset: EditorExportPreset,
	debug: bool,
	path: String,
	_flags: int,
) -> Error:
	var result := save_zip(preset, debug, path)
	return int(result.get("result", ERR_CANT_CREATE)) as Error


func _export_project(
	preset: EditorExportPreset,
	debug: bool,
	path: String,
	_flags: int,
) -> Error:
	if preset == null:
		add_message(EXPORT_MESSAGE_ERROR, "Export", "Export preset is null.")
		return ERR_INVALID_PARAMETER

	var output_dir := _resolve_output_dir(path)
	if output_dir.is_empty():
		add_message(EXPORT_MESSAGE_ERROR, "Export", "导出路径无效：%s" % path)
		return ERR_INVALID_PARAMETER

	var id_option := str(_spec.get("id_option", "application/appid"))
	var appid := str(preset.get(id_option)).strip_edges()
	var orientation := str(preset.get("display/orientation")).strip_edges()
	if orientation.is_empty():
		orientation = "portrait"
	var show_logo := bool(preset.get("splash/show_game_logo"))
	var logo_path := str(preset.get("splash/game_logo")).strip_edges()
	var template_source := _resolve_template_mode(str(preset.get("template/source")))
	var custom_template := ""
	if template_source == "external":
		custom_template = str(preset.get("custom_template/release")).strip_edges()
	var cache_max_mb := int(preset.get("cache/max_mb"))

	var exporter := Exporter.new()
	exporter.template_mode = template_source
	exporter.show_game_logo = show_logo
	exporter.game_logo_path = logo_path
	exporter.cache_max_mb = cache_max_mb
	exporter.log_callback = func(msg: String) -> void:
		_forward_exporter_log(msg)

	var export_pck := func(pck_path: String) -> Error:
		return _save_project_pack(preset, debug, pck_path)

	var err := exporter.export_mini_game_with_pack(
		_platform_id,
		appid,
		orientation,
		output_dir,
		export_pck,
		custom_template,
	)
	if err != OK:
		add_message(
			EXPORT_MESSAGE_ERROR,
			_get_name(),
			"导出失败 (%s): %s" % [_platform_id, error_string(err)],
		)
	return err


func _save_project_pack(preset: EditorExportPreset, debug: bool, pck_path: String) -> Error:
	const BOOT_IMAGE := "application/boot_splash/image"
	const SHOW_IMAGE := "application/boot_splash/show_image"
	var omit_boot_splash := not str(ProjectSettings.get_setting(BOOT_IMAGE, "")).is_empty()
	var saved_boot_image: Variant = null
	var saved_show_image: Variant = null
	if omit_boot_splash:
		saved_boot_image = ProjectSettings.get_setting(BOOT_IMAGE, "")
		saved_show_image = ProjectSettings.get_setting(SHOW_IMAGE, true)
		ProjectSettings.set_setting(BOOT_IMAGE, "")
		ProjectSettings.set_setting(SHOW_IMAGE, false)
	var pack_result := save_pack(preset, debug, pck_path)
	if omit_boot_splash:
		ProjectSettings.set_setting(BOOT_IMAGE, saved_boot_image)
		ProjectSettings.set_setting(SHOW_IMAGE, saved_show_image)
	return int(pack_result.get("result", ERR_CANT_CREATE)) as Error


static func _resolve_template_mode(source_mode: String) -> String:
	var mode := source_mode.strip_edges().to_lower()
	if mode == "external":
		return "external"
	return "default"


static func _resolve_output_dir(path: String) -> String:
	var trimmed := path.strip_edges()
	if trimmed.is_empty():
		return ""
	var global_path := ProjectSettings.globalize_path(trimmed).simplify_path()
	var ext := global_path.get_extension().to_lower()
	if not ext.is_empty():
		return global_path.get_base_dir()
	return global_path


func _forward_exporter_log(msg: String) -> void:
	var plain := _bbcode_regex.sub(msg, "", true) if _bbcode_regex else msg
	if msg.contains("[color=red]"):
		add_message(EXPORT_MESSAGE_ERROR, _get_name(), plain)
		push_error("[%s] %s" % [_get_name(), plain])
	elif msg.contains("[color=yellow]"):
		add_message(EXPORT_MESSAGE_WARNING, _get_name(), plain)
		push_warning("[%s] %s" % [_get_name(), plain])
	else:
		print("[%s] %s" % [_get_name(), plain])


static func _load_logo_texture(icon_path: String, fallback_bg: String) -> Texture2D:
	if not icon_path.is_empty() and FileAccess.file_exists(icon_path):
		var svg_text := FileAccess.get_file_as_string(icon_path)
		if not svg_text.is_empty():
			var image := Image.new()
			var scale := 1.0
			if Engine.is_editor_hint() and EditorInterface != null:
				scale = maxf(1.0, EditorInterface.get_editor_scale())
			if image.load_svg_from_string(svg_text, scale) == OK:
				return ImageTexture.create_from_image(image)
	var fallback := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	fallback.fill(Color.from_string(fallback_bg, Color(0.2, 0.7, 0.4)))
	return ImageTexture.create_from_image(fallback)
