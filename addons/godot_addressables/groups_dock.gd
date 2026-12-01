@tool
extends VBoxContainer

signal build_requested(preset: String)

const Builder = preload("res://addons/godot_addressables/pack_builder.gd")
const ENTRY_DRAG := "godot_addressables_entry"

var _config := {"profiles": {}}
var _source_text := ""
var _source_exists := false
var _available := true
var _profile := ""
var _picker: OptionButton
var _search: LineEdit
var _tree: Tree
var _status: Label
var _add_group_button: Button
var _add_files_button: Button
var _edit_button: Button
var _remove_button: Button
var _build_button: Button


func _ready() -> void:
	name = "Addressables"
	custom_minimum_size = Vector2(260, 200)

	var profiles := HBoxContainer.new()
	add_child(profiles)
	_picker = OptionButton.new()
	_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker.fit_to_longest_item = false
	_picker.tooltip_text = "启动导出预设"
	_picker.item_selected.connect(func(index: int) -> void:
		_profile = _picker.get_item_text(index)
		_refresh_tree())
	profiles.add_child(_picker)
	_button(profiles, "+", "新建配置（对应启动导出预设）", _show_profile_form)
	_button(profiles, "−", "移除当前配置", _confirm_remove_profile)
	_button(profiles, "Catalog", "设置当前配置的远程 Catalog 地址", _show_catalog_form)

	_search = LineEdit.new()
	_search.placeholder_text = "搜索组、地址或资源路径"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_value: String) -> void: _refresh_tree())
	add_child(_search)

	var actions := HFlowContainer.new()
	add_child(actions)
	_add_group_button = _button(actions, "新建组", "", func() -> void: _show_group_form(""))
	_add_files_button = _button(actions, "加入选中资源", "将文件系统面板中选中的文件加入当前组", _add_selected_files)
	_edit_button = _button(actions, "编辑", "", _edit_selection)
	_remove_button = _button(actions, "移除", "", _confirm_remove_selection)

	_tree = Tree.new()
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.hide_root = true
	_tree.columns = 2
	_tree.column_titles_visible = true
	_tree.set_column_title(0, "资源组 / 地址")
	_tree.set_column_title(1, "预设 / 资源")
	_tree.set_column_expand_ratio(0, 3)
	_tree.set_column_expand_ratio(1, 2)
	_tree.set_column_clip_content(0, true)
	_tree.set_column_clip_content(1, true)
	_tree.item_selected.connect(_refresh_actions)
	_tree.item_activated.connect(_edit_selection)
	_tree.set_drag_forwarding(_get_entry_drag, _can_drop, _drop)
	add_child(_tree)

	var footer := HFlowContainer.new()
	add_child(footer)
	_button(footer, "重载", "从磁盘重新读取配置", _reload)
	_button(footer, "验证", "检查当前配置、资源路径与导出预设", _validate)
	_build_button = _button(footer, "构建原生包", "", func() -> void:
		if _validate():
			build_requested.emit(_profile))
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_reload()


func _button(parent: Container, title: String, tip: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.tooltip_text = tip
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _reload() -> void:
	_source_exists = FileAccess.file_exists(Builder.CONFIG_PATH)
	_source_text = FileAccess.get_file_as_string(Builder.CONFIG_PATH) if _source_exists else ""
	var parsed: Variant = JSON.parse_string(_source_text) if _source_exists else {"profiles": {}}
	_available = parsed is Dictionary and parsed.get("profiles") is Dictionary
	_available = _available and parsed.get("catalog_urls", {}) is Dictionary
	if _available:
		for name in parsed.profiles:
			var groups: Variant = parsed.profiles[name]
			if not groups is Array or not _is_editable_profile(groups):
				_available = false
				break
	_config = parsed if _available else {"profiles": {}}
	_refresh_profiles()
	_status.text = (
		"将文件系统中的资源拖到组上，或用「加入选中资源」。" if _available
		else "addressables.json 的结构无效。修正文件后点「重载」。"
	)


func _is_editable_profile(groups: Array) -> bool:
	var ids := {}
	for group in groups:
		if (
			not group is Dictionary or not group.get("id") is String
			or not group.get("preset") is String or not group.get("addresses") is Dictionary
			or not group.get("dependencies", []) is Array or ids.has(group.id)
			or not group.get("labels", {}) is Dictionary or not group.get("cdn_base_url", "") is String
		):
			return false
		ids[group.id] = true
		for path in group.addresses.values():
			if not path is String:
				return false
		for labels in group.get("labels", {}).values():
			if not labels is Array:
				return false
			for label in labels:
				if not label is String:
					return false
	return true


func _refresh_profiles(group_id: String = "", address: String = "") -> void:
	_picker.clear()
	var names: Array = _config.profiles.keys()
	names.sort()
	for preset in names:
		_picker.add_item(preset)
	if not names.has(_profile):
		_profile = str(names[0]) if not names.is_empty() else ""
	if not _profile.is_empty():
		_picker.select(names.find(_profile))
	else:
		_picker.text = "选择配置"
	_picker.disabled = names.is_empty()
	_refresh_tree(group_id, address)


func _groups() -> Array:
	return _config.profiles.get(_profile, [])


func _group(id: String) -> Dictionary:
	for group in _groups():
		if group.id == id:
			return group
	return {}


func _refresh_tree(selected_group: String = "", selected_address: String = "") -> void:
	if selected_group.is_empty():
		var selection := _selection()
		selected_group = selection.get("group", "")
		selected_address = selection.get("address", "")
	_tree.clear()
	var root := _tree.create_item()
	var query := _search.text.strip_edges().to_lower()
	var selected: TreeItem
	for group in _groups():
		var addresses: Dictionary = group.addresses
		var keys: Array = addresses.keys()
		keys.sort()
		var group_match: bool = query.is_empty() or query in group.id.to_lower() or query in group.preset.to_lower()
		if not group_match:
			keys = keys.filter(func(address: String) -> bool:
				var tags := ", ".join(PackedStringArray(group.get("labels", {}).get(address, [])))
				return query in address.to_lower() or query in addresses[address].to_lower() or query in tags.to_lower())
			if keys.is_empty():
				continue
		var row := _tree.create_item(root)
		row.set_text(0, group.id)
		var dependencies: Array = group.get("dependencies", [])
		if not dependencies.is_empty():
			row.set_tooltip_text(0, "依赖组：%s" % ", ".join(PackedStringArray(dependencies)))
		row.set_text(1, group.preset if group.get("cdn_base_url", "").is_empty() else group.preset + " · CDN")
		row.set_tooltip_text(1, group.preset)
		row.set_metadata(0, {"group": group.id})
		_set_row_icon(row, "Folder")
		if group.id == selected_group:
			selected = row
		for address in keys:
			var entry := _tree.create_item(row)
			var path: String = addresses[address]
			entry.set_text(0, address)
			entry.set_text(1, path.get_file())
			var labels := ", ".join(PackedStringArray(group.get("labels", {}).get(address, [])))
			entry.set_tooltip_text(1, path if labels.is_empty() else "%s\n标签：%s" % [path, labels])
			entry.set_metadata(0, {"group": group.id, "address": address})
			_set_row_icon(entry, "File")
			if group.id == selected_group and address == selected_address:
				selected = entry
	if selected:
		selected.select(0)
	_refresh_actions()


func _set_row_icon(row: TreeItem, icon: String) -> void:
	if has_theme_icon(icon, "EditorIcons"):
		row.set_icon(0, get_theme_icon(icon, "EditorIcons"))


func _selection(item: TreeItem = null) -> Dictionary:
	if item == null:
		item = _tree.get_selected()
	return item.get_metadata(0) if item else {}


func _refresh_actions() -> void:
	var selected := not _selection().is_empty()
	_add_group_button.disabled = not _available or _profile.is_empty()
	_add_files_button.disabled = not selected
	_edit_button.disabled = not selected
	_remove_button.disabled = not selected
	var platform := _preset_platform(_profile)
	_build_button.disabled = platform.is_empty() or platform == "Web"


func _show_profile_form() -> void:
	if not _available:
		return
	var form := _form("新建 Addressables 配置")
	var preset := _field(form.fields, "启动导出预设", "")
	form.dialog.confirmed.connect(func() -> void:
		var value := preset.text.strip_edges()
		if value.is_empty() or _config.profiles.has(value):
			form.error.text = "请输入尚未配置的启动预设名称。"
			return
		_config.profiles[value] = []
		_profile = value
		form.dialog.queue_free()
		_save())
	preset.grab_focus()


func _show_group_form(old_id: String) -> void:
	var current := _group(old_id)
	var form := _form("编辑资源组" if not current.is_empty() else "新建资源组")
	var id_field := _field(form.fields, "组 ID（小写英文、数字或下划线）", old_id)
	var preset := _field(form.fields, "资源组导出预设", current.get("preset", ""))
	var cdn := _field(form.fields, "CDN 基础 URL（留空使用本地交付）", current.get("cdn_base_url", ""))
	var checkboxes: Array[CheckBox] = []
	for group in _groups():
		if group.id == old_id:
			continue
		if checkboxes.is_empty():
			var title := Label.new()
			title.text = "依赖资源组"
			form.fields.add_child(title)
		var check := CheckBox.new()
		check.text = group.id
		check.button_pressed = current.get("dependencies", []).has(group.id)
		form.fields.add_child(check)
		checkboxes.append(check)
	form.dialog.confirmed.connect(func() -> void:
		var id := id_field.text.strip_edges()
		var export_preset := preset.text.strip_edges()
		if not Builder.is_group_id(id) or id == "cdn" or (id != old_id and not _group(id).is_empty()):
			form.error.text = "组 ID 无效或已存在。"
			return
		if export_preset.is_empty() or export_preset == _profile:
			form.error.text = "请输入独立的资源组导出预设。"
			return
		var cdn_url := cdn.text.strip_edges()
		if not Builder.is_https_url(cdn_url, true):
			form.error.text = "CDN 基础 URL 必须使用 HTTPS。"
			return
		var groups := _groups().duplicate(true)
		var updated := {
			"id": id, "preset": export_preset, "addresses": current.get("addresses", {}),
			"dependencies": [], "cdn_base_url": cdn_url,
		}
		for check in checkboxes:
			if check.button_pressed:
				updated.dependencies.append(check.text)
		for index in groups.size():
			var group: Dictionary = groups[index]
			if group.id == old_id:
				groups[index] = group.merged(updated, true)
			elif group.get("dependencies", []).has(old_id):
				var dependencies: Array = group.dependencies
				dependencies[dependencies.find(old_id)] = id
		if current.is_empty():
			groups.append(updated)
		var ordered := _dependency_order(groups)
		if ordered.size() != groups.size():
			form.error.text = "依赖存在循环或指向缺失的组。"
			return
		_config.profiles[_profile] = ordered
		form.dialog.queue_free()
		_save(id))
	id_field.grab_focus()


func _dependency_order(groups: Array) -> Array:
	var ordered := []
	var seen := {}
	while ordered.size() < groups.size():
		var before := ordered.size()
		for group in groups:
			if not seen.has(group.id) and seen.has_all(group.get("dependencies", [])):
				ordered.append(group)
				seen[group.id] = true
		if ordered.size() == before:
			break
	return ordered


func _edit_selection() -> void:
	var selection := _selection()
	if selection.is_empty():
		return
	if not selection.has("address"):
		_show_group_form(selection.group)
		return
	var path: String = _group(selection.group).addresses[selection.address]
	var form := _form("编辑资源地址")
	var address_field := _field(form.fields, "地址", selection.address)
	var labels := _field(form.fields, "标签（用逗号分隔）", ", ".join(
		PackedStringArray(_group(selection.group).get("labels", {}).get(selection.address, []))))
	var target := OptionButton.new()
	form.fields.add_child(target)
	for group in _groups():
		target.add_item(group.id)
		if group.id == selection.group:
			target.select(target.item_count - 1)
	form.dialog.confirmed.connect(func() -> void:
		var updated := address_field.text.strip_edges()
		if updated.is_empty() or (updated != selection.address and _has_address(updated)):
			form.error.text = "地址为空或已存在于当前配置。"
			return
		var id := target.get_item_text(target.selected)
		var tags := []
		for value in labels.text.replace("，", ",").split(","):
			var tag := value.strip_edges()
			if not tag.is_empty() and not tags.has(tag):
				tags.append(tag)
		_move_entry(selection, id, updated, path, tags)
		form.dialog.queue_free()
		_save(id, updated))
	address_field.grab_focus()


func _move_entry(selection: Dictionary, id: String, address: String, path: String, labels: Array) -> void:
	var source := _group(selection.group)
	source.addresses.erase(selection.address)
	source.get("labels", {}).erase(selection.address)
	var target := _group(id)
	target.addresses[address] = path
	if not labels.is_empty():
		if not target.has("labels"):
			target.labels = {}
		target.labels[address] = labels


func _show_catalog_form() -> void:
	if _profile.is_empty():
		return
	var form := _form("远程 Catalog")
	var url := _field(form.fields, "HTTPS URL（留空关闭）", _config.get("catalog_urls", {}).get(_profile, ""))
	form.dialog.confirmed.connect(func() -> void:
		var value := url.text.strip_edges()
		if not Builder.is_https_url(value, true) or (not value.is_empty() and not value.get_file().ends_with(".json")):
			form.error.text = "请输入以 .json 结尾的 HTTPS URL。"
			return
		if not _config.has("catalog_urls"):
			_config.catalog_urls = {}
		_config.catalog_urls[_profile] = value
		form.dialog.queue_free()
		_save())
	url.grab_focus()


func _has_address(address: String) -> bool:
	for group in _groups():
		if group.addresses.has(address):
			return true
	return false


func _form(title: String) -> Dictionary:
	var dialog := AcceptDialog.new()
	dialog.title = title
	dialog.dialog_hide_on_ok = false
	var layout := VBoxContainer.new()
	dialog.add_child(layout)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(scroll)
	var fields := VBoxContainer.new()
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(fields)
	var error := Label.new()
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(error)
	add_child(dialog)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(405, 300))
	return {"dialog": dialog, "fields": fields, "error": error}


func _field(fields: VBoxContainer, caption: String, value: String) -> LineEdit:
	var label := Label.new()
	label.text = caption
	fields.add_child(label)
	var edit := LineEdit.new()
	edit.text = value
	fields.add_child(edit)
	return edit


func _confirm_remove_profile() -> void:
	if not _profile.is_empty():
		var name_to_remove := _profile
		_confirm("移除配置 %s 及其所有资源组？" % name_to_remove, func() -> void:
			_config.profiles.erase(name_to_remove)
			_config.get("catalog_urls", {}).erase(name_to_remove)
			_save())


func _confirm_remove_selection() -> void:
	var selection := _selection()
	if selection.is_empty():
		return
	if selection.has("address"):
		_confirm("移除地址 %s？" % selection.address, func() -> void:
			_group(selection.group).addresses.erase(selection.address)
			_group(selection.group).get("labels", {}).erase(selection.address)
			_save(selection.group))
		return
	_confirm("移除资源组 %s、其中的地址和引用该组的依赖？" % selection.group, func() -> void:
		_groups().erase(_group(selection.group))
		for group in _groups():
			if group.has("dependencies"):
				group.dependencies.erase(selection.group)
		_save())


func _confirm(message: String, action: Callable) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.dialog_text = message
	add_child(dialog)
	dialog.confirmed.connect(action)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()


func _add_selected_files() -> void:
	var selection := _selection()
	if not selection.is_empty():
		_add_files(selection.group, EditorInterface.get_selected_paths())


func _get_entry_drag(position: Vector2) -> Variant:
	var item := _tree.get_item_at_position(position)
	if not item:
		return null
	var selection := _selection(item)
	if not selection.has("address"):
		return null
	var preview := Label.new()
	preview.text = selection.address
	_tree.set_drag_preview(preview)
	return {"type": ENTRY_DRAG, "selection": selection}


func _can_drop(position: Vector2, data: Variant) -> bool:
	var item := _tree.get_item_at_position(position)
	if not item or not data is Dictionary:
		return false
	var target := _selection(item)
	var allowed: bool = (
		(data.get("type") in ["files", "files_and_dirs"] and data.get("files") is PackedStringArray)
		or (data.get("type") == ENTRY_DRAG and data.selection.group != target.group)
	)
	if allowed:
		_tree.drop_mode_flags = Tree.DROP_MODE_ON_ITEM
	return allowed


func _drop(position: Vector2, data: Variant) -> void:
	if not _can_drop(position, data):
		return
	var target: Dictionary = _selection(_tree.get_item_at_position(position))
	if data.type == ENTRY_DRAG:
		var source: Dictionary = data.selection
		var group := _group(source.group)
		_move_entry(source, target.group, source.address, group.addresses[source.address],
			group.get("labels", {}).get(source.address, []))
		_save(target.group, source.address)
	else:
		_add_files(target.group, data.files)


func _add_files(id: String, files: PackedStringArray) -> void:
	var added := 0
	var used_paths := {}
	for group in _groups():
		for path in group.addresses.values():
			used_paths[path] = true
	for path in files:
		if not path.begins_with("res://") or used_paths.has(path) or not ResourceLoader.exists(path):
			continue
		var base := path.trim_prefix("res://").get_basename()
		var address := base
		var suffix := 2
		while _has_address(address):
			address = "%s_%d" % [base, suffix]
			suffix += 1
		_group(id).addresses[address] = path
		used_paths[path] = true
		added += 1
	if added > 0 and _save(id):
		_status.text = "已加入 %d 项。请确认资源组的导出预设包含这些文件。" % added
	elif added == 0:
		_status.text = "没有可加入的资源。请选择尚未登记的 Godot 资源文件。"


func _preset_platform(preset: String) -> String:
	var config := ConfigFile.new()
	if config.load("res://export_presets.cfg") == OK:
		for section in config.get_sections():
			if str(config.get_value(section, "name", "")) == preset:
				return str(config.get_value(section, "platform", ""))
	return ""


func _validate() -> bool:
	if _disk_changed():
		_reload()
		_status.text = "磁盘配置已更新，请重新验证。"
		return false
	if _profile.is_empty():
		_status.text = "请选择一个配置。"
		return false
	var validation := Builder.read_config(_profile)
	if validation.has("error"):
		_status.text = validation.error
		return false
	var platform := _preset_platform(_profile)
	if platform.is_empty():
		_status.text = "找不到启动导出预设 %s。" % _profile
		return false
	var resource_groups := {}
	for group in _groups():
		if _preset_platform(group.preset) != platform:
			_status.text = "组 %s 的预设 %s 缺失，或与启动预设的平台不同。" % [group.id, group.preset]
			return false
		for path in group.addresses.values():
			if resource_groups.has(path) and resource_groups[path] != group.id:
				_status.text = "资源 %s 同时登记在 %s 和 %s。" % [path, resource_groups[path], group.id]
				return false
			resource_groups[path] = group.id
	_status.text = "配置验证通过。导出时还会检查实际包内容及依赖。"
	return true


func _save(group: String = "", address: String = "") -> bool:
	if _disk_changed():
		_reload()
		_status.text = "磁盘配置已更新。本次编辑未写入，请重试。"
		return false
	var contents := JSON.stringify(_config, "\t", false) + "\n"
	var temporary := Builder.CONFIG_PATH + ".%d.tmp" % OS.get_process_id()
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	var written := file != null
	if file:
		written = file.store_string(contents)
		file.close()
	if not written or DirAccess.rename_absolute(temporary, Builder.CONFIG_PATH) != OK:
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)
		_reload()
		_status.text = "写入 addressables.json 失败。"
		return false
	_source_exists = true
	_source_text = contents
	_refresh_profiles(group, address)
	_status.text = "已保存到 addressables.json。"
	return true


func _disk_changed() -> bool:
	var exists := FileAccess.file_exists(Builder.CONFIG_PATH)
	return exists != _source_exists or (exists and FileAccess.get_file_as_string(Builder.CONFIG_PATH) != _source_text)
