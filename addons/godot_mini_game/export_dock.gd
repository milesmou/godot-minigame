@tool
extends VBoxContainer

const Exporter = preload("res://addons/godot_mini_game/exporter.gd")
const TemplateDownload = preload("res://addons/godot_mini_game/core/template_download.gd")
const TemplateBuild = preload("res://addons/godot_mini_game/core/template_build.gd")
const ProjectBuildStorage = preload("res://addons/godot_mini_game/core/project_build_storage.gd")
const TEMPLATE_SOURCES := ["upstream", "compiled"]
const EXPORT_SECTION := "export"
const BUILD_SECTION := "godot_mini_game"
const BUILD_OPTIONS_KEY := "build_options"
const RELEASES_URL := "https://github.com/milesmou/godot_for_minigame/releases"

const PLATFORM_OPTIONS := [
	["微信小游戏", "wechat"],
	["抖音小游戏", "douyin"],
	["TikTok Mini Game", "tiktok"],
]
const PLATFORM_DISPLAY_NAMES := {
	"wechat": "微信小游戏",
	"douyin": "抖音小游戏",
	"tiktok": "TikTok Mini Game",
}
const ORIENTATION_OPTIONS := [
	["竖屏 (portrait)", "portrait"],
	["横屏 (landscape)", "landscape"],
]

@onready var platform_option: OptionButton = $PlatformOption
@onready var appid_input: LineEdit = $AppIdInput
@onready var orientation_option: OptionButton = $OrientationOption
@onready var preset_option: OptionButton = $PresetOption
@onready var game_logo_path: LineEdit = $GameLogoRow/Path
@onready var game_logo_reset: Button = $GameLogoRow/Reset
@onready var game_logo_dialog: FileDialog = $GameLogoDialog
@onready var game_logo_preview: TextureRect = $GameLogoRow/Preview
@onready var show_game_logo: CheckBox = $GameLogoHeader/ShowLogo
@onready var output_path: LineEdit = $OutputRow/OutputPath
@onready var browse_btn: Button = $OutputRow/BrowseBtn
@onready var open_output_btn: Button = $OutputRow/OpenOutputBtn
@onready var export_btn: Button = $ExportBtn
@onready var cancel_export_btn: Button = $CancelExportBtn
@onready var timeout_input: SpinBox = $TimeoutRow/TimeoutInput
@onready var status_label: RichTextLabel = $StatusLabel
@onready var folder_dialog: FileDialog = $FolderDialog
@onready var template_status: RichTextLabel = $TemplateStatus
@onready var template_source: OptionButton = $TemplateSource
@onready var template_hint: Label = $TemplateHint
@onready var download_btn: Button = $TemplateRow/DownloadBtn
@onready var build_btn: Button = $TemplateRow/BuildBtn
@onready var build_progress: VBoxContainer = $TemplateRow/BuildProgress
@onready var build_progress_label: Label = $TemplateRow/BuildProgress/Stage
@onready var refresh_btn: Button = $TemplateRow/RefreshBtn
@onready var title_label: Label = $Title
@onready var update_row: HBoxContainer = $UpdateRow
@onready var update_status: Label = $UpdateRow/Status
@onready var update_btn: Button = $UpdateRow/UpdateBtn
@onready var update_request: HTTPRequest = $UpdateRequest
@onready var update_deadline: Timer = $UpdateDeadline

var _active_exporter: RefCounted
var _active_download: RefCounted
var _export_settings := ConfigFile.new()
var _build_dialog: AcceptDialog
var _module_checks: Dictionary[String, CheckBox] = {}
var _group_checks: Dictionary[CheckBox, Array] = {}
var _installed_version := PackedInt64Array()
var _update_release_url := ""
## The certified template this editor can download, or {} when there is none.
var _download_entry: Dictionary = {}


func _ready() -> void:
	var plugin_config := ConfigFile.new()
	if plugin_config.load("res://addons/godot_mini_game/plugin.cfg") == OK:
		var version := str(plugin_config.get_value("plugin", "version", ""))
		_installed_version = _version_parts(version)
		if not version.is_empty():
			title_label.text += "  v" + version.trim_prefix("v")
	update_btn.pressed.connect(func() -> void: OS.shell_open(_update_release_url))
	update_request.request_completed.connect(_on_update_result)
	update_deadline.timeout.connect(_on_update_timeout)
	if Engine.is_editor_hint() and not _installed_version.is_empty():
		visibility_changed.connect(_check_for_update)
		_check_for_update.call_deferred()

	platform_option.clear()
	for option in PLATFORM_OPTIONS:
		platform_option.add_item(str(option[0]))
		platform_option.set_item_metadata(platform_option.item_count - 1, option[1])

	orientation_option.clear()
	for option in ORIENTATION_OPTIONS:
		orientation_option.add_item(str(option[0]))
		orientation_option.set_item_metadata(orientation_option.item_count - 1, option[1])

	_load_export_settings()
	if Engine.is_editor_hint():
		open_output_btn.icon = EditorInterface.get_editor_theme().get_icon("Folder", "EditorIcons")
		var exporter := Exporter.new()
		var err := exporter.migrate_upstream_template()
		if err != OK:
			_log("[color=yellow]迁移兼容模板失败：%s[/color]" % error_string(err))
		err = exporter.migrate_compiled_template()
		if err != OK:
			_log("[color=yellow]迁移工程编译模板失败：%s[/color]" % error_string(err))
	platform_option.item_selected.connect(_save_selected_option.bind(platform_option, "platform"))
	orientation_option.item_selected.connect(_save_selected_option.bind(orientation_option, "orientation"))
	preset_option.item_selected.connect(_save_selected_option.bind(preset_option, "web_preset"))
	appid_input.text_changed.connect(_save_export_setting.bind("appid"))
	output_path.text_changed.connect(_save_export_setting.bind("output_directory"))
	timeout_input.value_changed.connect(_save_export_setting.bind("timeout_seconds"))
	template_source.item_selected.connect(_on_template_source_selected)
	_refresh_template_status()
	folder_dialog.current_dir = ProjectSettings.globalize_path("res://")
	game_logo_dialog.current_dir = ProjectSettings.globalize_path("res://")
	$GameLogoRow/Browse.pressed.connect(game_logo_dialog.popup_centered.bind(Vector2i(600, 400)))
	game_logo_dialog.file_selected.connect(_set_game_logo)
	game_logo_reset.pressed.connect(_set_game_logo.bind(Exporter.DEFAULT_GAME_LOGO))
	show_game_logo.toggled.connect(_on_show_game_logo_toggled)

	browse_btn.pressed.connect(_on_browse)
	open_output_btn.pressed.connect(_on_open_output_directory)
	export_btn.pressed.connect(_on_export)
	cancel_export_btn.pressed.connect(_on_cancel_export)
	folder_dialog.dir_selected.connect(_on_dir_selected)
	download_btn.pressed.connect(_on_download_template)
	build_btn.pressed.connect(_on_choose_modules)
	$ClearLogBtn.pressed.connect(status_label.clear)
	status_label.meta_clicked.connect(func(meta: Variant) -> void: OS.shell_open(str(meta)))
	# The "Refresh" button refreshes BOTH the template status and the export
	# preset list, because users frequently create their Web preset *after*
	# enabling the plugin and would otherwise be stuck staring at "(未找到导出预设)"
	# until they restarted the editor.
	refresh_btn.pressed.connect(_refresh_all)

	_log("[b]小游戏导出插件已就绪[/b]")


static func _version_parts(version: String) -> PackedInt64Array:
	var parts := version.trim_prefix("v").split(".")
	if parts.size() != 3:
		return PackedInt64Array()
	var numeric := PackedInt64Array()
	for part in parts:
		if not part.is_valid_int() or part.begins_with("+") or part.begins_with("-"):
			return PackedInt64Array()
		numeric.append(part.to_int())
	return numeric


func _check_for_update() -> void:
	if not is_visible_in_tree() or not update_deadline.is_stopped():
		return
	# GitHub's latest release URL redirects to the stable release tag.
	var err := update_request.request(RELEASES_URL + "/latest", [], HTTPClient.METHOD_HEAD)
	if err == OK:
		update_deadline.start()


func _on_update_timeout() -> void:
	update_request.cancel_request()


func _on_update_result(result: int, response_code: int, headers: PackedStringArray, _body: PackedByteArray) -> void:
	if update_deadline.is_stopped():
		return
	update_deadline.stop()
	var tag := ""
	if result == HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED and response_code in [301, 302, 303, 307, 308]:
		var tag_prefix := RELEASES_URL + "/tag/"
		for header in headers:
			if not header.to_lower().begins_with("location:"):
				continue
			var location := header.substr(9).strip_edges()
			if location.begins_with(tag_prefix):
				tag = location.trim_prefix(tag_prefix)
			break
	var latest := _version_parts(tag)
	if latest.is_empty():
		return
	for index in range(latest.size()):
		if latest[index] == _installed_version[index]:
			continue
		if latest[index] > _installed_version[index]:
			update_status.text = "发现新版 v%s" % tag.trim_prefix("v")
			_update_release_url = RELEASES_URL + "/tag/" + tag
			update_row.show()
			return
		break
	update_row.hide()


func _load_export_settings() -> void:
	var path := ProjectBuildStorage.EXPORT_SETTINGS_PATH
	var exists := FileAccess.file_exists(path)
	var legacy_source := "upstream"
	if exists:
		var err := _export_settings.load(path)
		if err != OK:
			_log("[color=red]读取导出配置失败：%s[/color]" % error_string(err))
	elif Engine.is_editor_hint():
		legacy_source = str(EditorInterface.get_editor_settings().get_project_metadata(
			"godot_mini_game", "template_source", legacy_source))
	_restore_option(platform_option, "platform")
	_restore_option(orientation_option, "orientation")
	_refresh_presets()
	appid_input.text = str(_export_settings.get_value(EXPORT_SECTION, "appid", ""))
	var saved_logo := str(_export_settings.get_value(EXPORT_SECTION, "game_logo", ""))
	_display_game_logo(saved_logo if not saved_logo.is_empty() else Exporter.DEFAULT_GAME_LOGO)
	show_game_logo.set_pressed_no_signal(bool(_export_settings.get_value(EXPORT_SECTION, "show_game_logo", true)))
	$GameLogoRow.visible = show_game_logo.button_pressed
	output_path.text = str(_export_settings.get_value(EXPORT_SECTION, "output_directory", ""))
	timeout_input.value = float(_export_settings.get_value(EXPORT_SECTION, "timeout_seconds", timeout_input.value))
	var source := str(_export_settings.get_value(EXPORT_SECTION, "template_source", legacy_source))
	if source == "external":
		source = "compiled"
		if exists:
			_save_export_setting(source, "template_source")
	template_source.select(maxi(0, TEMPLATE_SOURCES.find(source)))
	if not exists and Engine.is_editor_hint():
		_export_settings.set_value(EXPORT_SECTION, "platform", platform_option.get_selected_metadata())
		_export_settings.set_value(EXPORT_SECTION, "appid", appid_input.text)
		_export_settings.set_value(EXPORT_SECTION, "orientation", orientation_option.get_selected_metadata())
		_export_settings.set_value(EXPORT_SECTION, "web_preset", preset_option.get_selected_metadata())
		_export_settings.set_value(EXPORT_SECTION, "game_logo", game_logo_path.text)
		_export_settings.set_value(EXPORT_SECTION, "output_directory", output_path.text)
		_export_settings.set_value(EXPORT_SECTION, "template_source", _selected_template_source())
		_export_settings.set_value(EXPORT_SECTION, "timeout_seconds", timeout_input.value)
		_write_export_settings()


func _restore_option(option: OptionButton, key: String) -> void:
	var saved := str(_export_settings.get_value(EXPORT_SECTION, key, ""))
	for index in range(option.item_count):
		if option.get_item_metadata(index) == saved:
			option.select(index)
			return


func _set_game_logo(path: String) -> void:
	_display_game_logo(ProjectSettings.localize_path(path))
	_save_export_setting(game_logo_path.text, "game_logo")


func _display_game_logo(path: String) -> void:
	game_logo_path.text = path
	game_logo_path.tooltip_text = path
	game_logo_reset.disabled = path == Exporter.DEFAULT_GAME_LOGO
	game_logo_preview.texture = null
	game_logo_preview.tooltip_text = path
	if FileAccess.file_exists(path):
		var image := Image.new()
		if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK:
			game_logo_preview.texture = ImageTexture.create_from_image(image)


func _on_show_game_logo_toggled(enabled: bool) -> void:
	$GameLogoRow.visible = enabled
	_save_export_setting(enabled, "show_game_logo")


func _save_selected_option(index: int, option: OptionButton, key: String) -> void:
	_save_export_setting(option.get_item_metadata(index), key)


func _save_export_setting(value: Variant, key: String) -> void:
	if _export_settings.has_section_key(EXPORT_SECTION, key):
		if _export_settings.get_value(EXPORT_SECTION, key) == value:
			return
	_export_settings.set_value(EXPORT_SECTION, key, value)
	_write_export_settings()


func _write_export_settings() -> void:
	var err := ProjectBuildStorage.save_config(_export_settings, ProjectBuildStorage.EXPORT_SETTINGS_PATH)
	if err != OK:
		_log("[color=red]保存导出配置失败：%s[/color]" % error_string(err))


func _refresh_all() -> void:
	_refresh_presets()
	_refresh_template_status()
	_log("已刷新预设和模板状态")


func _refresh_presets() -> void:
	var previous := str(_export_settings.get_value(EXPORT_SECTION, "web_preset", ""))
	preset_option.clear()
	var cfg := ConfigFile.new()
	var err := cfg.load("res://export_presets.cfg")
	if err != OK:
		_set_no_preset("(未找到 export_presets.cfg)")
		return
	var selected_index := -1
	for section in cfg.get_sections():
		if section.begins_with("preset."):
			var preset_name: String = cfg.get_value(section, "name", "")
			var preset_platform: String = cfg.get_value(section, "platform", "")
			if preset_name.is_empty() or preset_platform != "Web":
				continue
			preset_option.add_item(preset_name)
			var index := preset_option.item_count - 1
			preset_option.set_item_metadata(index, preset_name)
			if preset_name == previous:
				selected_index = index
	if preset_option.item_count == 0:
		_set_no_preset("(未找到 Web 导出预设)")
		return
	preset_option.disabled = false
	preset_option.select(selected_index if selected_index >= 0 else 0)


func _set_no_preset(label: String) -> void:
	preset_option.add_item(label)
	preset_option.set_item_metadata(0, "")
	preset_option.disabled = true


func _selected_template_source() -> String:
	return TEMPLATE_SOURCES[template_source.selected]


func _on_template_source_selected(_index: int) -> void:
	_save_export_setting(_selected_template_source(), "template_source")
	_refresh_template_status()


func _refresh_template_status() -> void:
	if not template_status:
		return
	var source := _selected_template_source()
	var uses_custom := source == "compiled"
	var status := Exporter.get_template_status(source)
	build_btn.visible = uses_custom and not build_progress.visible
	template_hint.text = (
		"勾选需要保留的模块，编译与当前编辑器匹配的模板。"
		if uses_custom
		else "自动匹配内置或模板库中的兼容模板。已认证版本可下载。")
	_download_entry = {}
	download_btn.hide()

	var ver_key := Exporter.get_godot_version_key()
	var template_version: String = status.get("template_version", "")
	var template_commit: String = status.get("template_commit", "")
	var emscripten_version: String = status.get("emscripten_version", "")
	var bridge_abi: int = status.get("bridge_abi", 0)
	var template_revision: int = status.get("template_revision", 0)
	var version_note := ""
	if not template_version.is_empty():
		version_note = "模板 %s / 编辑器 %s" % [template_version, ver_key]
		if not template_commit.is_empty():
			version_note += " / commit %s" % template_commit.substr(0, 10)
		if not emscripten_version.is_empty():
			version_note += " / emsdk %s" % emscripten_version
		if bridge_abi > 0:
			version_note += " / ABI %d" % bridge_abi
		if template_revision > 0:
			version_note += " / r%d" % template_revision
	else:
		version_note = "编辑器 %s" % ver_key
	template_status.clear()
	match status.source:
		"compiled":
			template_status.append_text("[color=green]✓ 自定义模板就绪[/color] (%s)" % version_note)
		"bundled":
			template_status.append_text("[color=green]✓ 兼容模板就绪[/color] (内置, %s)" % version_note)
		"store":
			template_status.append_text("[color=green]✓ 兼容模板就绪[/color] (模板库, %s)" % version_note)
			_offer_newer_revision(status, template_revision)
		"store_legacy":
			template_status.append_text("[color=green]✓ 兼容模板就绪[/color] (旧模板库, %s)" % version_note)
			_offer_newer_revision(status, template_revision)
		_:
			if uses_custom:
				template_status.append_text("暂无匹配当前编辑器的自定义模板。")
				return
			template_status.append_text("[color=red]✗ 未找到精确匹配的引擎模板[/color] (Godot %s)" % ver_key)
			_download_entry = TemplateDownload.find_for_editor(
				TemplateDownload.load_catalog(),
				str(status.get("editor_version", "")),
				str(status.get("editor_commit", "")),
			)
			if _download_entry.is_empty():
				template_status.append_text("\n当前编辑器没有已认证的模板。")
			else:
				template_status.append_text("\n可下载与当前编辑器匹配的已认证模板。")
	download_btn.visible = not _download_entry.is_empty()
	if download_btn.visible and not _active_download:
		download_btn.text = "下载 %s 模板" % _short_version(str(_download_entry.godotVersion))


## A store template can be an older revision of a certified one (for example
## the 4.6.3/4.7.2 r1 builds that lack JavaScriptBridge). Offer the newer
## certified revision; the store prefers the highest revision once imported.
func _offer_newer_revision(status: Dictionary, installed_revision: int) -> void:
	var entry := TemplateDownload.find_for_editor(
		TemplateDownload.load_catalog(),
		str(status.get("editor_version", "")),
		str(status.get("editor_commit", "")),
	)
	if entry.is_empty() or int(entry.get("templateRevision", 0)) <= installed_revision:
		return
	_download_entry = entry
	template_status.append_text(
		"\n[color=yellow]已认证模板有新修订 r%d（当前 r%d），点击「下载」更新。[/color]"
		% [int(entry.templateRevision), installed_revision])


func _on_download_template() -> void:
	if _download_entry.is_empty() or _active_download:
		return
	var entry := _download_entry
	var directory_err := ProjectBuildStorage.ensure_directory()
	if directory_err != OK:
		_log("[color=red]无法创建工程模板目录：%s[/color]" % error_string(directory_err))
		return
	var filename := "%d-%d-%s" % [OS.get_process_id(), Time.get_ticks_usec(), entry.asset]
	var destination := ProjectSettings.globalize_path(
		ProjectBuildStorage.ROOT.path_join("downloads").path_join(filename))
	var downloader := TemplateDownload.new()
	_active_download = downloader
	_set_template_busy(true)
	_log("[color=cyan]正在下载 Godot %s 引擎模板 ...[/color]" % _short_version(str(entry.godotVersion)))
	var ticker := Timer.new()
	ticker.wait_time = 0.5
	ticker.timeout.connect(_show_download_progress.bind(downloader))
	add_child(ticker)
	ticker.start()

	var err: Error = await downloader.download(self, entry, destination)
	ticker.queue_free()
	if err == OK:
		_log("SHA-256 校验通过，正在导入 ...")
		var exporter := Exporter.new()
		exporter.log_callback = _log
		err = exporter.import_upstream_template(destination)
		DirAccess.remove_absolute(destination)
		if err == OK:
			_log("[color=green][b]模板下载并导入成功！[/b][/color]")
			_show_toast("模板已就绪", "Godot %s 的引擎模板已下载、校验并导入。" % _short_version(str(entry.godotVersion)))
		else:
			_log("[color=red]模板导入失败[/color]")
	else:
		_log("[color=red]模板下载失败：%s[/color]" % downloader.last_error)
		var release_url := TemplateDownload.release_url(entry)
		_log("模板发布页面：[url=%s]%s[/url]" % [release_url, release_url])
	_active_download = null
	_set_template_busy(false)
	_refresh_template_status()


func _show_download_progress(downloader: RefCounted) -> void:
	var received: Vector2i = downloader.progress()
	if received.y > 0:
		download_btn.text = "下载中 %d%%" % int(100.0 * received.x / received.y)
	else:
		download_btn.text = "下载中 %.1f MB" % (received.x / 1048576.0)


func _on_choose_modules() -> void:
	var config := ConfigFile.new()
	if not _load_build_options(config):
		return
	if not _build_dialog:
		_create_build_dialog()
	var disabled: PackedStringArray
	if config.has_section_key(BUILD_SECTION, BUILD_OPTIONS_KEY):
		var saved: Variant = config.get_value(BUILD_SECTION, BUILD_OPTIONS_KEY, PackedStringArray())
		if saved is Array or saved is PackedStringArray:
			disabled = PackedStringArray(saved)
	else:
		var status := Exporter.get_template_status("compiled")
		disabled = PackedStringArray(status.get("disabled_modules", []))
		disabled.append_array(PackedStringArray(status.get("disabled_features", [])))
	for option in _module_checks:
		_module_checks[option].set_pressed_no_signal(not disabled.has(option))
	for group_check in _group_checks:
		_update_group_check(group_check, _group_checks[group_check])
	_build_dialog.popup_centered_clamped(Vector2i(520, 460), 0.75)


func _create_build_dialog() -> void:
	_build_dialog = AcceptDialog.new()
	_build_dialog.title = "选择引擎模块"
	_build_dialog.ok_button_text = "编译"
	_build_dialog.set_hide_on_ok(false)
	_build_dialog.confirmed.connect(_save_module_selection.bind(true))
	_build_dialog.add_button("保存", false, "save")
	_build_dialog.custom_action.connect(func(_action: StringName) -> void: _save_module_selection(false))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_build_dialog.add_child(scroll)
	var modules := VBoxContainer.new()
	modules.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(modules)
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = "取消勾选以裁剪功能。Godot 会同时移除缺少依赖的模块。首次编译会下载源码和 Emscripten SDK。"
	if OS.get_name() == "Windows":
		hint.text += "\nWindows 使用原生构建工具，自动安装缺少的编译依赖。"
	modules.add_child(hint)
	var groups := TemplateBuild.option_groups(Engine.get_version_info())
	for group in groups:
		var header := HBoxContainer.new()
		modules.add_child(header)
		var heading := Label.new()
		heading.text = group
		header.add_child(heading)
		var group_check := CheckBox.new()
		group_check.tooltip_text = "全选或取消勾选「%s」下的模块" % group
		header.add_child(group_check)
		var grid := GridContainer.new()
		grid.columns = 2
		modules.add_child(grid)
		var checks: Array[CheckBox] = []
		for option in groups[group]:
			var checkbox := CheckBox.new()
			checkbox.text = groups[group][option]
			checkbox.tooltip_text = TemplateBuild.option_tooltip(option)
			grid.add_child(checkbox)
			_module_checks[option] = checkbox
			checks.append(checkbox)
			checkbox.toggled.connect(func(_pressed: bool) -> void: _update_group_check(group_check, checks))
		_group_checks[group_check] = checks
		group_check.toggled.connect(func(pressed: bool) -> void:
			for checkbox in checks:
				checkbox.set_pressed_no_signal(pressed)
		)
	add_child(_build_dialog)


func _update_group_check(group_check: CheckBox, checks: Array[CheckBox]) -> void:
	group_check.set_pressed_no_signal(checks.all(func(checkbox: CheckBox) -> bool: return checkbox.button_pressed))


func _load_build_options(config: ConfigFile) -> bool:
	var err := config.load(ProjectBuildStorage.OPTIONS_PATH)
	if err == OK or err == ERR_FILE_NOT_FOUND:
		return true
	_log("[color=red]读取模块配置失败：%s[/color]" % error_string(err))
	return false


func _save_module_selection(compile_template: bool) -> void:
	var disabled := PackedStringArray()
	for option in _module_checks:
		if not _module_checks[option].button_pressed:
			disabled.append(option)
	var config := ConfigFile.new()
	if not _load_build_options(config):
		return
	config.set_value(BUILD_SECTION, BUILD_OPTIONS_KEY, disabled)
	var err := ProjectBuildStorage.save_options(config)
	if err != OK:
		_log("[color=red]保存模块配置失败：%s[/color]" % error_string(err))
		return
	_build_dialog.hide()
	_log("模块配置已保存")
	if compile_template:
		await _build_template(disabled)


func _build_template(disabled: PackedStringArray) -> void:
	var builder := TemplateBuild.new()
	var err := builder.start(disabled)
	if err != OK:
		_log("[color=red]无法开始编译：%s[/color]" % builder.last_error)
		return
	_set_template_busy(true)
	_log("[color=cyan]正在编译自定义模板…[/color]")
	var started := Time.get_ticks_msec()
	var stage := TemplateBuild.Stage.PREPARING
	build_btn.hide()
	build_progress_label.text = _build_progress_text(stage, started)
	build_progress.show()
	while OS.is_process_running(builder.pid):
		stage = builder.poll_stage(stage)
		build_progress_label.text = _build_progress_text(stage, started)
		await get_tree().create_timer(0.5).timeout

	var exit_code := OS.get_process_exit_code(builder.pid)
	var bundle_path := builder.bundle_path()
	if exit_code == 0 and not bundle_path.is_empty():
		build_progress_label.text = _build_progress_text(TemplateBuild.Stage.INSTALLING, started)
		await get_tree().create_timer(0.05).timeout
		var exporter := Exporter.new()
		exporter.log_callback = _log
		err = exporter.import_compiled_template(bundle_path)
		if err == OK:
			DirAccess.remove_absolute(bundle_path)
			if FileAccess.file_exists(bundle_path + ".sha256"):
				DirAccess.remove_absolute(bundle_path + ".sha256")
			_log("[color=green]自定义模板编译完成。[/color]")
		else:
			_log("[color=red]安装编译模板失败：%s[/color]" % error_string(err))
	else:
		_log("[color=red]自定义模板编译失败（退出码 %d）[/color]" % exit_code)
		var diagnostics := builder.log_tail()
		if not diagnostics.is_empty():
			_log(diagnostics.replace("[", "[lb]"))
	var log_file := builder.log_path()
	if FileAccess.file_exists(log_file):
		_log("编译日志 [url=%s]%s[/url]" % [log_file, log_file])
	build_progress.hide()
	_set_template_busy(false)
	_refresh_template_status()


static func _build_progress_text(stage: TemplateBuild.Stage, started: int) -> String:
	var seconds := int((Time.get_ticks_msec() - started) / 1000.0)
	return "%s（%d 秒）" % [TemplateBuild.STAGE_LABELS[stage], seconds]


func _set_template_busy(busy: bool) -> void:
	download_btn.disabled = busy
	build_btn.disabled = busy
	refresh_btn.disabled = busy
	template_source.disabled = busy
	export_btn.disabled = busy


static func _short_version(version: String) -> String:
	return version.trim_suffix(".stable")


func _on_browse() -> void:
	folder_dialog.popup_centered()


func _on_dir_selected(dir: String) -> void:
	output_path.text = ProjectSettings.localize_path(dir)
	_save_export_setting(output_path.text, "output_directory")


func _output_directory_path() -> String:
	var path := output_path.text.strip_edges().replace("\\", "/")
	if path.is_empty():
		return ""
	if not path.is_absolute_path():
		path = "res://".path_join(path)
	return ProjectSettings.globalize_path(path).simplify_path()


func _on_open_output_directory() -> void:
	var directory := _output_directory_path()
	if directory.is_empty():
		_log("请先选择输出目录。")
		return
	if not DirAccess.dir_exists_absolute(directory):
		_log("[color=red]输出目录尚不存在：%s[/color]" % directory)
		return
	if OS.shell_open(directory) != OK:
		_log("[color=red]无法打开输出目录：%s[/color]" % directory)


func _on_export() -> void:
	# Re-read export_presets.cfg every time the user clicks Export so we never
	# act on a stale snapshot taken when the dock was first instantiated.
	# This is the cheapest way to avoid the "(未找到导出预设)" sticky-state bug
	# where the user creates the preset *after* enabling the plugin.
	_refresh_presets()

	var platform: String = str(platform_option.get_item_metadata(platform_option.selected))
	var appid: String = appid_input.text.strip_edges()
	var orientation: String = str(orientation_option.get_item_metadata(orientation_option.selected))
	var output_dir: String = output_path.text.strip_edges()
	var preset_name: String = ""
	if preset_option.selected >= 0:
		preset_name = str(preset_option.get_item_metadata(preset_option.selected))

	if output_dir.is_empty():
		_log("[color=red]请选择输出目录[/color]")
		return
	if preset_name.is_empty():
		_log("[color=red]请先在 Project → Export 中创建一个 Web 导出预设；如已创建请点击「刷新」按钮[/color]")
		return
	if platform == "tiktok" and appid.is_empty():
		_log("[color=red]请填写 TikTok Client Key[/color]")
		appid_input.grab_focus()
		return

	_set_export_busy(true)
	_log("[color=cyan]开始导出 %s ...[/color]" % str(
		PLATFORM_DISPLAY_NAMES.get(platform, platform)))

	var exporter := Exporter.new()
	_active_exporter = exporter
	exporter.log_callback = _log
	exporter.pack_timeout_seconds = timeout_input.value
	exporter.template_mode = _selected_template_source()
	exporter.game_logo_path = game_logo_path.text
	exporter.show_game_logo = show_game_logo.button_pressed

	var err := await exporter.export_mini_game(
		platform,
		appid,
		orientation,
		preset_name,
		output_dir,
	)

	if err == OK:
		_log("[color=green][b]导出成功！[/b] → %s[/color]" % output_dir)
		_show_toast("导出成功！", "小游戏已导出到:\n%s" % output_dir)
	elif err == ERR_SKIP:
		_log("[color=yellow]导出已取消[/color]")
	elif err == ERR_TIMEOUT:
		_log("[color=red]资源导出超时；可调整超时秒数后重试[/color]")
	else:
		_log("[color=red][b]导出失败[/b][/color]")

	_active_exporter = null
	_set_export_busy(false)


func _on_cancel_export() -> void:
	if _active_exporter:
		_active_exporter.cancel_export()
		cancel_export_btn.disabled = true
		_log("正在取消导出，请等待子进程退出 ...")


func _set_export_busy(busy: bool) -> void:
	_set_template_busy(busy)
	cancel_export_btn.visible = busy
	cancel_export_btn.disabled = not busy
	timeout_input.editable = not busy


func _exit_tree() -> void:
	if _active_exporter:
		_active_exporter.cancel_export()


## Pops a one-shot modal dialog. The dialog is parented to the editor's base
## control instead of the dock itself, so it centers over the whole editor
## window and survives even if the dock is hidden / moved mid-export.
func _show_toast(title: String, message: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = title
	dialog.dialog_text = message
	dialog.min_size = Vector2i(320, 0)
	var parent: Node = EditorInterface.get_base_control() if Engine.is_editor_hint() else self
	parent.add_child(dialog)
	dialog.popup_centered()
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)


func _log(msg: String) -> void:
	if status_label:
		status_label.append_text(msg + "\n")
