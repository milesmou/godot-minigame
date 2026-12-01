@tool
extends EditorInspectorPlugin

const Reference = preload("asset_reference.gd")


func _can_handle(object: Object) -> bool:
	return object is Reference


func _parse_property(_object: Object, _type: int, property: String, _hint: int,
		_hint_text: String, _usage: int, _wide: bool) -> bool:
	if property != "address":
		return false
	add_property_editor(property, AddressProperty.new())
	return true


class AddressProperty extends EditorProperty:
	var _field := LineEdit.new()

	func _init() -> void:
		_field.placeholder_text = "拖入已登记资源，或输入地址"
		add_child(_field)
		add_focusable(_field)
		_field.text_submitted.connect(_commit)
		_field.focus_exited.connect(func() -> void: _commit(_field.text))
		_field.set_drag_forwarding(Callable(), _can_drop, _drop)
		set_drag_forwarding(Callable(), _can_drop, _drop)

	func _update_property() -> void:
		_field.text = get_edited_object().get(get_edited_property())

	func _set_read_only(read_only: bool) -> void:
		_field.editable = not read_only

	func _commit(value: String) -> void:
		var address := value.strip_edges()
		if _field.editable and get_edited_object() and get_edited_object().get(get_edited_property()) != address:
			emit_changed(get_edited_property(), address)

	func _can_drop(_position: Vector2, data: Variant) -> bool:
		return _field.editable and not _drag_address(data).is_empty()

	func _drop(_position: Vector2, data: Variant) -> void:
		var address := _drag_address(data)
		if _field.editable and not address.is_empty():
			_field.text = address
			_commit(address)

	func _drag_address(data: Variant) -> String:
		if not data is Dictionary:
			return ""
		if data.get("type") == "godot_addressables_entry":
			return data.get("selection", {}).get("address", "")
		var files: Variant = data.get("files")
		if not files is PackedStringArray or files.size() != 1:
			return ""
		const CONFIG_PATH := "res://addressables.json"
		if not FileAccess.file_exists(CONFIG_PATH):
			return ""
		var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if not config is Dictionary or not config.get("profiles") is Dictionary:
			return ""
		var found := ""
		for groups in config.profiles.values():
			if not groups is Array:
				continue
			for group in groups:
				if not group is Dictionary or not group.get("addresses") is Dictionary:
					continue
				for address in group.addresses:
					if group.addresses[address] == files[0]:
						if not found.is_empty() and found != address:
							return ""
						found = address
		return found
