@tool
extends EditorPlugin

const SDK_AUTOLOAD := "MiniGameSDK"
const SDK_PATH := "res://addons/godot_minigame/runtime/MiniGameSDK.gd"
const LEGACY_SDK_PATHS: PackedStringArray = [
	"res://addons/godot_minigame/MiniGameSDK.gd",
	"res://addons/godot_mini_game/MiniGameSDK.gd",
]
const SDK_AUTOLOAD_SETTING := "autoload/" + SDK_AUTOLOAD
const TOOL_MENU_DOWNLOAD_DEFAULT := "下载当前版本 Minigame 默认模板"
const Exporter = preload("res://addons/godot_minigame/editor/exporter.gd")
const MiniGameExportPlatform = preload("res://addons/godot_minigame/editor/export_platform.gd")
const TemplateDownload = preload("res://addons/godot_minigame/editor/template_download.gd")
const ExportFilter = preload("res://addons/godot_minigame/editor/export_filter.gd")

var _export_platforms: Array[EditorExportPlatformExtension] = []
var _export_filter: EditorExportPlugin
var _splash_export: EditorExportPlugin
var _downloading_template := false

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
		add_tool_menu_item(TOOL_MENU_DOWNLOAD_DEFAULT, _on_download_default_template)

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


func _on_download_default_template() -> void:
	if _downloading_template:
		_show_notice("Minigame 默认模板", "正在下载默认模板，请稍候完成。")
		return
	_downloading_template = true
	var editor_version := Exporter.get_godot_version_key()
	var editor_commit := Exporter._editor_commit_string()
	print("[godot_minigame] 正在从 %s 获取默认模板清单..." % TemplateDownload.remote_catalog_url())

	var downloader := TemplateDownload.new()
	var catalog := await downloader.fetch_remote_catalog(self)
	if catalog.is_empty():
		_downloading_template = false
		_show_notice(
			"下载 Minigame 默认模板失败",
			"%s\n\n也可以先用 godot-engine-template-builder 构建模板，然后在导出预设中将 template/source 切换为 external 并选择 ZIP。" % downloader.last_error,
		)
		return

	var entry := TemplateDownload.find_for_editor(catalog, editor_version, editor_commit)
	if entry.is_empty():
		_downloading_template = false
		_show_notice(
			"未找到匹配的默认模板",
			"默认模板源中暂无与当前编辑器 (%s / %s) 匹配的全模块模板。\n\n你可以使用 godot-engine-template-builder 构建该版本模板，并在导出预设中将 template/source 切换为 external。" % [
				editor_version,
				editor_commit.left(12),
			],
		)
		return

	var zip_path := TemplateDownload.download_path(entry)
	print("[godot_minigame] 正在下载 %s ..." % TemplateDownload.download_url(entry))
	var download_err := await downloader.download(self, entry, zip_path)
	if download_err != OK:
		_downloading_template = false
		_show_notice("下载 Minigame 默认模板失败", downloader.last_error)
		return

	var exporter := Exporter.new()
	var import_err := exporter.import_template_zip(zip_path)
	if FileAccess.file_exists(zip_path):
		DirAccess.remove_absolute(zip_path)
	_downloading_template = false
	if import_err != OK:
		_show_notice("安装 Minigame 默认模板失败", "导入模板失败：%s" % error_string(import_err))
		return

	_show_notice(
		"Minigame 默认模板已就绪",
		"已成功下载并安装 Godot %s 默认全模块模板。\n现在可以直接在「项目 → 导出」中使用默认模板 (default) 导出。" % editor_version,
	)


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
