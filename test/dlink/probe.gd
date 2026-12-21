extends Control

const EXTENSION_PATH := "res://bin/dlink_probe.gdextension"
const CLASS_NAME := "DlinkProbe"

var _probe: Object = null
var _status_label: Label = null
var _detail_label: Label = null
var _counter_label: Label = null
var _bump_button: Button = null


func _ready() -> void:
	var ext_loaded := GDExtensionManager.is_extension_loaded(EXTENSION_PATH)
	var format_ok := ResourceLoader.get_recognized_extensions_for_type("GDExtension").has("gdextension")
	var class_exists := ClassDB.class_exists(CLASS_NAME)
	var can_instantiate := class_exists and ClassDB.can_instantiate(CLASS_NAME)

	var ping_val := ""
	var add_val := -1
	var c1 := -1
	var c2 := -1
	var global_hits := -1
	var call_ok := false

	if can_instantiate:
		_probe = ClassDB.instantiate(CLASS_NAME)
		if _probe != null:
			ping_val = str(_probe.call("ping"))
			add_val = int(_probe.call("add", 19, 23))
			c1 = int(_probe.call("bump_counter"))
			c2 = int(_probe.call("bump_counter"))
			global_hits = int(_probe.call("get_global_hits"))
			call_ok = (
				ping_val == "dlink-probe-ok"
				and add_val == 42
				and c1 == 1
				and c2 == 2
				and global_hits >= 2
			)

	var ok := ext_loaded and format_ok and class_exists and can_instantiate and call_ok
	print(
		"DLINK_CHECK ext=", ext_loaded,
		" format_ok=", format_ok,
		" class=", class_exists,
		" can_instantiate=", can_instantiate,
	)
	print(
		"DLINK_CALL ping=", ping_val,
		" add=", add_val,
		" counter1=", c1,
		" counter2=", c2,
		" global_hits=", global_hits,
		" ok=", call_ok,
	)

	_build_ui(ok, ext_loaded, class_exists, ping_val, add_val, c2, global_hits)

	if DisplayServer.get_name() == "headless":
		_report(ok)
		get_tree().quit(0 if ok else 1)
		return

	await RenderingServer.frame_post_draw
	_report(ok)


func _build_ui(
	ok: bool,
	ext_loaded: bool,
	class_exists: bool,
	ping_val: String,
	add_val: int,
	counter_val: int,
	global_hits: int,
) -> void:
	RenderingServer.set_default_clear_color(Color("#0f2b24") if ok else Color("#3c151d"))

	var bg := ColorRect.new()
	bg.color = Color("#0f2b24") if ok else Color("#3c151d")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	margin.add_child(vbox)

	var ver := Engine.get_version_info()
	var version_text := "Godot %d.%d.%d.%s  |  %s" % [
		int(ver.major), int(ver.minor), int(ver.patch), str(ver.status), OS.get_name(),
	]
	var header := Label.new()
	header.text = version_text
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 14)
	header.add_theme_color_override("font_color", Color("#a9d6c8"))
	vbox.add_child(header)

	_status_label = Label.new()
	_status_label.text = "DLINK TEST PASS" if ok else "DLINK TEST FAILED"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 28)
	_status_label.add_theme_color_override(
		"font_color", Color("#6ef2b8") if ok else Color("#ff9aa8"),
	)
	vbox.add_child(_status_label)

	_detail_label = Label.new()
	_detail_label.text = (
		"Extension: %s\nClassDB DlinkProbe: %s\nping(): %s\nadd(19, 23): %d" % [
			str(ext_loaded), str(class_exists), ping_val, add_val,
		]
	)
	_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.add_theme_font_size_override("font_size", 15)
	_detail_label.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(_detail_label)

	_counter_label = Label.new()
	_counter_label.text = "counter = %d  |  global_hits = %d" % [counter_val, global_hits]
	_counter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_counter_label.add_theme_font_size_override("font_size", 16)
	_counter_label.add_theme_color_override("font_color", Color("#ffe082"))
	vbox.add_child(_counter_label)

	_bump_button = Button.new()
	_bump_button.text = "Call DlinkProbe.bump_counter()"
	_bump_button.custom_minimum_size = Vector2(240, 48)
	_bump_button.disabled = _probe == null
	_bump_button.pressed.connect(_on_bump_pressed)
	vbox.add_child(_bump_button)


func _on_bump_pressed() -> void:
	if _probe == null:
		return
	var next_counter := int(_probe.call("bump_counter"))
	var next_hits := int(_probe.call("get_global_hits"))
	_counter_label.text = "counter = %d  |  global_hits = %d" % [next_counter, next_hits]
	print("DLINK_BUMP counter=", next_counter, " global_hits=", next_hits)


func _report(ok: bool) -> void:
	print("DLINK_TEST_PASS" if ok else "DLINK_TEST_FAILED")
