@tool
extends EditorInspectorPlugin

signal download_requested
signal state_changed(busy: bool, failed: bool, message: String)

var downloading := false
var retry := false
var detail := ""


func _can_handle(object: Object) -> bool:
	return object is EditorExportPreset and object.has("template/source") and object.has("splash/show_game_logo")


func _parse_property(
	_object: Object, _type: Variant.Type, path: String, _hint: PropertyHint,
	_hint_text: String, _usage: int, _wide: bool,
) -> bool:
	if path != "template/source":
		return false
	var editor := SourceEditor.new()
	editor.download.pressed.connect(download_requested.emit)
	state_changed.connect(editor.update_download)
	editor.update_download(downloading, retry, detail)
	add_property_editor(path, editor)
	return true


func set_state(busy: bool, failed: bool, message: String) -> void:
	downloading = busy
	retry = failed
	detail = message
	state_changed.emit(busy, failed, message)


class SourceEditor extends EditorProperty:
	var source := OptionButton.new()
	var download := Button.new()

	func _init() -> void:
		var row := HBoxContainer.new()
		add_child(row)
		source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		source.add_item("default")
		source.add_item("external")
		row.add_child(source)
		row.add_child(download)
		add_focusable(source)
		add_focusable(download)
		source.item_selected.connect(_select_source)

	func _select_source(index: int) -> void:
		emit_changed(get_edited_property(), source.get_item_text(index))

	func _update_property() -> void:
		source.select(1 if get_edited_object().get(get_edited_property()) == "external" else 0)
		download.visible = source.selected == 0

	static func configure_button(button: Button, busy: bool, failed: bool, message: String) -> void:
		button.disabled = busy
		button.text = "下载中…" if busy else ("重新下载" if failed else "下载模板")
		button.tooltip_text = message

	func update_download(busy: bool, failed: bool, message: String) -> void:
		var finished := download.disabled and not busy
		configure_button(download, busy, failed, message)
		if finished and is_inside_tree():
			var parent := get_parent()
			while parent and not parent is EditorInspector:
				parent = parent.get_parent()
			if parent is EditorInspector:
				parent.property_edited.emit(get_edited_property())
