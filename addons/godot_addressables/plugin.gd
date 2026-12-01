@tool
extends EditorPlugin

const BUILD_SCRIPT := "res://addons/godot_addressables/build_native.gd"
const MENU_ITEM := "Godot Addressables: Build Native Packs"
const GroupsDock = preload("res://addons/godot_addressables/groups_dock.gd")
const ReferenceInspector = preload("reference_inspector.gd")
var _groups_dock: Control
var _reference_inspector: EditorInspectorPlugin

func _enter_tree() -> void:
	_reference_inspector = ReferenceInspector.new()
	add_inspector_plugin(_reference_inspector)
	_groups_dock = GroupsDock.new()
	_groups_dock.name = "Addressables"
	_groups_dock.build_requested.connect(_show_builder)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _groups_dock)
	add_tool_menu_item(MENU_ITEM, _show_builder)


func _exit_tree() -> void:
	remove_inspector_plugin(_reference_inspector)
	remove_tool_menu_item(MENU_ITEM)
	if _groups_dock:
		remove_control_from_docks(_groups_dock)
		_groups_dock.queue_free()
		_groups_dock = null


func _show_builder(preset_name: String = "") -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Build Native Addressables"
	var fields := VBoxContainer.new()
	var preset := LineEdit.new()
	preset.placeholder_text = "Base export preset"
	preset.text = preset_name
	fields.add_child(preset)
	var output := LineEdit.new()
	output.placeholder_text = "New output directory"
	fields.add_child(output)
	dialog.add_child(fields)
	add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		_start_pack_build(preset.text.strip_edges(), output.text.strip_edges())
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(480, 150))
	preset.grab_focus()


func _start_pack_build(preset: String, output: String) -> void:
	if preset.is_empty() or output.is_empty():
		push_error("Enter a base export preset and a new output directory.")
		return
	var log_path := ProjectSettings.globalize_path("user://addressables-build-%d.log" % Time.get_ticks_usec())
	var args := PackedStringArray([
		"--headless", "--log-file", log_path, "--path", ProjectSettings.globalize_path("res://"),
		"--script", BUILD_SCRIPT, "--", preset, output,
	])
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		push_error("Could not start the Addressables builder.")
		return
	print("Building Addressables. Log: %s" % log_path)
	while OS.is_process_running(pid):
		await get_tree().create_timer(0.5).timeout
	if OS.get_process_exit_code(pid) == 0:
		print("Addressables build complete: %s" % output)
	else:
		push_error("Addressables build failed. Log: %s" % log_path)
