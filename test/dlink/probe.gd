extends Node2D


func _ready() -> void:
	var ext := GDExtensionManager.is_extension_loaded("res://bin/spine_godot_extension.gdextension")
	var reg := ClassDB.class_exists("SpineSprite")
	var format_ok := ResourceLoader.get_recognized_extensions_for_type("GDExtension").has("gdextension")
	var sprite := get_node_or_null("Sprite")
	var ok := ext and format_ok and reg and sprite != null and sprite.get_class() == "SpineSprite" and sprite.has_method("get_animation_state")
	print("DLINK_CHECK ext=", ext, " class=", reg, " scene=", sprite, " format_ok=", format_ok)
	if ok:
		var mode: Variant = sprite.call("get_update_mode")
		ok = typeof(mode) == TYPE_INT and mode in [0, 1, 2]
		print("DLINK_METHOD SpineSprite.get_update_mode()=", mode)
	# Build the page before Godot draws its first frame on the shared canvas.
	RenderingServer.set_default_clear_color(Color("102f30") if ok else Color("421b24"))
	_add_line("GODOT 4.7.2    /    SPINE 4.3", -72, 14, Color("b0d6cf"))
	_add_line("SPINE DLINK PASS" if ok else "SPINE DLINK FAILED", -28, 26,
			Color("72f1bc") if ok else Color("ffb4bc"))
	_add_line("SpineSprite  ·  Single-thread WASM", 26, 16, Color.WHITE)
	await RenderingServer.frame_post_draw
	print("SPINE_DLINK_PASS" if ok else "SPINE_DLINK_FAILED")


func _add_line(text: String, y: int, size: int, color: Color) -> void:
	var label := Label.new()
	label.text = text
	var viewport := get_viewport_rect().size
	label.position = Vector2(0, viewport.y / 2 + y)
	label.size.x = viewport.x
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	add_child(label)
