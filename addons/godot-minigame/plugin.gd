@tool
extends EditorPlugin

const SDK_AUTOLOAD := "MiniGameSDK"
const SDK_PATH := "res://addons/godot-minigame/runtime/MiniGameSDK.gd"
const LEGACY_SDK_PATHS: PackedStringArray = [
	"res://addons/godot-minigame/MiniGameSDK.gd",
]
const SDK_AUTOLOAD_SETTING := "autoload/" + SDK_AUTOLOAD
const TOOL_MENU_DOWNLOAD_DEFAULT := "下载当前版本 Minigame 默认模板"
const LOCAL_TEMPLATE_DIR := "res://godot-minigame"
const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")
const MiniGameExportPlatform = preload("res://addons/godot-minigame/editor/export_platform.gd")
const TemplateDownload = preload("res://addons/godot-minigame/editor/template_download.gd")
const ExportFilter = preload("res://addons/godot-minigame/editor/export_filter.gd")

var _export_platforms: Array[EditorExportPlatformExtension] = []
var _export_filter: EditorExportPlugin
var _splash_export: EditorExportPlugin
var _template_inspector := preload("editor/template_inspector.gd").new()

func _enter_tree() -> void:
	_export_filter = ExportFilter.new()
	add_export_plugin(_export_filter)

	if OS.get_cmdline_user_args().has(Exporter.OMIT_BOOT_SPLASH_ARG):
		_splash_export = SplashExport.new()
		add_export_plugin(_splash_export)

	if Engine.is_editor_hint():
		var exporter := Exporter.new()
		exporter.migrate_upstream_template()
		exporter.migrate_compiled_template()
		_import_local_spine_template()
		add_tool_menu_item(TOOL_MENU_DOWNLOAD_DEFAULT, _on_download_default_template)
		_template_inspector.download_requested.connect(_on_download_default_template)
		add_inspector_plugin(_template_inspector)
		if DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has(Exporter.MINIGAME_PACK_ARG):
			_ensure_template.call_deferred()

	for platform_id in Exporter.SUPPORTED_PLATFORMS:
		var platform := MiniGameExportPlatform.new(platform_id)
		_export_platforms.append(platform)
		add_export_platform(platform)

	var current_sdk_path := _current_autoload_path()
	if not ProjectSettings.has_setting(SDK_AUTOLOAD_SETTING):
		add_autoload_singleton(SDK_AUTOLOAD, SDK_PATH)
	elif LEGACY_SDK_PATHS.has(current_sdk_path):
		remove_autoload_singleton(SDK_AUTOLOAD)
		add_autoload_singleton(SDK_AUTOLOAD, SDK_PATH)
	elif current_sdk_path != SDK_PATH:
		push_error(
			"Godot Mini Game cannot register %s because the name is already used by %s" % [
				SDK_AUTOLOAD,
				current_sdk_path,
			]
		)


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		remove_inspector_plugin(_template_inspector)
		_template_inspector.download_requested.disconnect(_on_download_default_template)
		remove_tool_menu_item(TOOL_MENU_DOWNLOAD_DEFAULT)
	for platform in _export_platforms:
		remove_export_platform(platform)
	_export_platforms.clear()
	if _export_filter:
		remove_export_plugin(_export_filter)
		_export_filter = null
	if _splash_export:
		remove_export_plugin(_splash_export)
		_splash_export = null
	# Ownership is derived from the path, not transient editor-session state. This
	# keeps disable/uninstall behavior correct after the editor has been restarted
	# while still preserving a user autoload that merely shares the same name.
	if _current_autoload_path() == SDK_PATH:
		remove_autoload_singleton(SDK_AUTOLOAD)


func _ensure_template() -> void:
	if not is_inside_tree() or Exporter.get_template_status("default").ready:
		return
	_download_template(true)


func _import_local_spine_template() -> void:
	var template_path := _find_local_spine_template()
	if template_path.is_empty():
		return
	var exporter := Exporter.new()
	if Exporter.get_template_status("external").ready:
		return
	if exporter.import_external_template(template_path) != OK:
		push_warning("无法安装 Spine 模板，请检查 " + template_path)


func _find_local_spine_template() -> String:
	var version := Exporter.get_godot_version_key()
	if not version.ends_with(".stable") or not DirAccess.dir_exists_absolute(LOCAL_TEMPLATE_DIR):
		return ""
	var parts := version.split(".")
	var tag := version.trim_suffix(".stable") + "-stable"
	if parts.size() == 4 and parts[2] == "0":
		tag = "%s.%s-stable" % [parts[0], parts[1]]
	var prefix := "godot_minigame_template_%s_spine-" % tag
	var candidate := ""
	for version_tag in Exporter.TemplateBundle.SPINE_VERSIONS:
		var path := LOCAL_TEMPLATE_DIR.path_join(prefix + str(version_tag) + "_release.zip")
		if FileAccess.file_exists(path):
			if not candidate.is_empty():
				push_warning("发现多个 Spine 模板，请在 custom_template/release 指定所需的 ZIP。")
				return ""
			candidate = path
	return candidate


func _on_download_default_template() -> void:
	_download_template(false)


func _download_template(automatic: bool) -> void:
	if _template_inspector.downloading:
		return
	var version := Exporter.get_godot_version_key()
	var commit := Exporter._editor_commit_string()
	_template_inspector.set_state(true, false, "正在获取 Godot %s 模板" % version)
	print("[godot-minigame] 正在获取 Godot %s 引擎模板…" % version)
	var downloader := TemplateDownload.new()
	var entry := TemplateDownload.find_for_editor(TemplateDownload.load_catalog(), version, commit)
	if entry.is_empty() or not automatic:
		var catalog := await downloader.fetch_remote_catalog(self)
		if not is_inside_tree():
			return
		var remote := TemplateDownload.find_for_editor(catalog, version, commit)
		if not remote.is_empty():
			entry = remote
	if entry.is_empty():
		var reason := downloader.last_error
		if reason.is_empty():
			reason = "没有匹配 Godot %s (%s) 的模板，请选择 external 并指定匹配的 ZIP。" % [version, commit.left(12)]
		_finish_download(automatic, false, reason)
		return

	var zip_path := TemplateDownload.download_path(entry) + ".%d-%d.zip" % [OS.get_process_id(), Time.get_ticks_usec()]
	var err := await downloader.download(self, entry, zip_path)
	if not is_inside_tree():
		return
	if err != OK:
		_finish_download(automatic, false, downloader.last_error)
		return
	var exporter := Exporter.new()
	err = exporter.import_upstream_template(zip_path)
	DirAccess.remove_absolute(zip_path)
	if err != OK:
		_finish_download(automatic, false, "模板安装失败：%s" % error_string(err))
		return
	_finish_download(automatic, true, "Godot %s 模板已就绪。" % version)


func _finish_download(automatic: bool, success: bool, message: String) -> void:
	_template_inspector.set_state(false, not success, message)
	if not automatic:
		_show_notice("Minigame 引擎模板", message)
	elif success:
		print("[godot-minigame] " + message)
	else:
		push_warning("[godot-minigame] %s 可在小游戏导出预设的「Template → 来源」点击「重新下载」。" % message)


func _show_notice(title: String, message: String) -> void:
	if not Engine.is_editor_hint():
		print("[%s] %s" % [title, message])
		return
	var dialog := AcceptDialog.new()
	dialog.title = title
	dialog.dialog_text = message
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	EditorInterface.get_base_control().add_child(dialog)
	dialog.popup_centered()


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
