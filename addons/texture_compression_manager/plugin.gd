@tool
extends EditorPlugin

const TextureImports := preload("texture_imports.gd")
const SETTINGS_PATH := "res://texture_compression.cfg"
const SETTINGS_SECTION := "compression"

var _dialog: AcceptDialog
var _mode: OptionButton
var _quality: SpinBox
var _high_quality: CheckBox
var _lock_mode: CheckBox
var _exclusions: TextEdit
var _status: Label
var _results: ItemList
var _actions: Array[Button] = []
var _busy := false


func _enter_tree() -> void:
	add_tool_menu_item("纹理压缩管理", _open_manager)


func _exit_tree() -> void:
	remove_tool_menu_item("纹理压缩管理")
	if is_instance_valid(_dialog):
		_dialog.queue_free()


func _open_manager() -> void:
	if not is_instance_valid(_dialog):
		_build_dialog()
		_load_settings()
		_refresh_mode_controls()
		_preview()
	_dialog.popup_centered(Vector2i(Vector2(720, 590) * EditorInterface.get_editor_scale()))


func _build_dialog() -> void:
	_dialog = AcceptDialog.new()
	_dialog.title = "纹理压缩管理"
	_dialog.ok_button_text = "关闭"
	_dialog.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_PRIMARY_SCREEN
	EditorInterface.get_base_control().add_child(_dialog)
	var content := VBoxContainer.new()
	_dialog.add_child(content)

	var formats := HBoxContainer.new()
	content.add_child(formats)
	_add_label(formats, "压缩格式")
	_mode = OptionButton.new()
	_mode.add_item("无损（Lossless）", TextureImports.Mode.LOSSLESS)
	_mode.add_item("有损（Lossy）", TextureImports.Mode.LOSSY)
	_mode.add_item("显存压缩（VRAM Compressed）", TextureImports.Mode.VRAM_COMPRESSED)
	_mode.add_item("显存无压缩（VRAM Uncompressed）", TextureImports.Mode.VRAM_UNCOMPRESSED)
	_mode.add_item("Basis Universal", TextureImports.Mode.BASIS_UNIVERSAL)
	formats.add_child(_mode)
	_quality = SpinBox.new()
	_quality.min_value = 0.0
	_quality.max_value = 1.0
	_quality.step = 0.01
	_quality.prefix = "质量"
	formats.add_child(_quality)
	_high_quality = CheckBox.new()
	_high_quality.text = "高质量（ASTC / BPTC）"
	_high_quality.tooltip_text = "默认使用 ETC2 / S3TC。实际生成的目标变体由项目的纹理导入设置决定。"
	formats.add_child(_high_quality)

	_lock_mode = CheckBox.new()
	_lock_mode.text = "锁定所选格式（关闭 Godot 的 3D 压缩自动切换）"
	content.add_child(_lock_mode)
	_add_label(content, "排除规则，每行一条，命中任意规则即跳过")
	_exclusions = TextEdit.new()
	_exclusions.placeholder_text = "res://assets/ui/\nres://icon.svg\n*_normal.png\n*.svg"
	_exclusions.custom_minimum_size.y = 100.0 * EditorInterface.get_editor_scale()
	content.add_child(_exclusions)

	var buttons := HBoxContainer.new()
	content.add_child(buttons)
	_add_action(buttons, "预览", _preview)
	_add_action(buttons, "保存配置", _save_only)
	_add_action(buttons, "应用并重导入", _apply)
	_status = _add_label(content, "")
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_results = ItemList.new()
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_results)

	_mode.item_selected.connect(_mode_changed)
	_quality.value_changed.connect(func(_value: float) -> void: _invalidate_preview())
	_high_quality.toggled.connect(func(_pressed: bool) -> void: _invalidate_preview())
	_lock_mode.toggled.connect(func(_pressed: bool) -> void: _invalidate_preview())
	_exclusions.text_changed.connect(_invalidate_preview)


func _add_label(parent: Container, value: String) -> Label:
	var label := Label.new()
	label.text = value
	parent.add_child(label)
	return label


func _add_action(parent: Container, title: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)
	_actions.append(button)


func _load_settings() -> void:
	var config := ConfigFile.new()
	var error := config.load(SETTINGS_PATH)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_warning("纹理压缩管理配置读取失败：%s" % error_string(error))
	config = config if error == OK else ConfigFile.new()
	var mode := clampi(int(config.get_value(SETTINGS_SECTION, "mode", 0)), 0, _mode.item_count - 1)
	_mode.select(_mode.get_item_index(mode))
	_quality.value = float(config.get_value(SETTINGS_SECTION, "lossy_quality", 0.7))
	_high_quality.button_pressed = bool(config.get_value(SETTINGS_SECTION, "high_quality", false))
	_lock_mode.button_pressed = bool(config.get_value(SETTINGS_SECTION, "lock_mode", true))
	_exclusions.text = str(config.get_value(SETTINGS_SECTION, "exclusions", ""))


func _save_settings() -> Error:
	var config := ConfigFile.new()
	config.set_value(SETTINGS_SECTION, "mode", _mode.get_selected_id())
	config.set_value(SETTINGS_SECTION, "lossy_quality", _quality.value)
	config.set_value(SETTINGS_SECTION, "high_quality", _high_quality.button_pressed)
	config.set_value(SETTINGS_SECTION, "lock_mode", _lock_mode.button_pressed)
	config.set_value(SETTINGS_SECTION, "exclusions", _exclusions.text)
	return TextureImports.save_config(config, SETTINGS_PATH)


func _save_only() -> void:
	var error := _save_settings()
	_status.text = "配置已保存到 texture_compression.cfg。" if error == OK else "保存配置失败（%s）。" % error_string(error)


func _mode_changed(_index: int) -> void:
	_refresh_mode_controls()
	_invalidate_preview()


func _refresh_mode_controls() -> void:
	_quality.visible = _mode.get_selected_id() == TextureImports.Mode.LOSSY
	_high_quality.visible = _mode.get_selected_id() == TextureImports.Mode.VRAM_COMPRESSED


func _invalidate_preview() -> void:
	_results.clear()
	_status.text = "设置已更改，可重新预览。"


func _desired_settings() -> Dictionary:
	return TextureImports.desired_settings(_mode.get_selected_id(), _quality.value,
			_high_quality.button_pressed, _lock_mode.button_pressed)


func _collect(filesystem: EditorFileSystem, settings: Dictionary) -> Dictionary:
	var directory := filesystem.get_filesystem()
	if filesystem.is_scanning() or directory == null:
		_status.text = "Godot 正在扫描资源，请稍后再试。"
		return {}
	var paths := TextureImports.find_textures(directory)
	paths.sort()
	return TextureImports.preview(paths, TextureImports.parse_exclusions(_exclusions.text), settings)


func _preview() -> void:
	var plan := _collect(EditorInterface.get_resource_filesystem(), _desired_settings())
	if plan.is_empty():
		return
	_status.text = "待修改 %d 张，已排除 %d 张，已符合 %d 张，读取失败 %d 张。" % [
		plan.changes.size(), plan.excluded.size(), plan.unchanged.size(), plan.errors.size(),
	]
	_results.clear()
	_list_results("读取失败", plan.errors)
	_list_results("待修改", plan.changes)
	_list_results("已排除", plan.excluded)
	_list_results("已符合", plan.unchanged)


func _list_results(state: String, paths: PackedStringArray) -> void:
	for path in paths:
		_results.add_item("%s    %s" % [state, path])


func _apply() -> void:
	if _busy:
		return
	var filesystem := EditorInterface.get_resource_filesystem()
	var settings := _desired_settings()
	var plan := _collect(filesystem, settings)
	if plan.is_empty():
		return
	var save_error := _save_settings()
	if save_error != OK:
		_status.text = "保存配置失败（%s）。" % error_string(save_error)
		return

	_busy = true
	for action in _actions:
		action.disabled = true
	_results.clear()
	_status.text = "正在应用导入设置…"
	var errors: PackedStringArray = plan.errors
	var updated := PackedStringArray()
	for path in plan.changes:
		var error := TextureImports.update_import(path, settings)
		if error == OK:
			updated.append(path)
		else:
			errors.append("%s（写入导入设置失败，%s）" % [path, error_string(error)])

	if not updated.is_empty():
		filesystem.reimport_files(updated)
	var imported := PackedStringArray()
	for path in updated:
		if TextureImports.import_matches(path, settings):
			imported.append(path)
		else:
			errors.append("%s（重导入失败或导入设置发生变化）" % path)
	_list_results("失败", errors)
	_list_results("已重导入", imported)
	_list_results("已排除", plan.excluded)
	_list_results("已符合", plan.unchanged)
	_status.text = "已重导入 %d 张，已排除 %d 张，已符合 %d 张，失败 %d 张。" % [
		imported.size(), plan.excluded.size(), plan.unchanged.size(), errors.size(),
	]
	for action in _actions:
		action.disabled = false
	_busy = false
