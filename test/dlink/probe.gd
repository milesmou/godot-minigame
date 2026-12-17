extends Node2D

const ANIMATION_NAME := "walk"
const TEST_BONE := "hip"
const ANIMATION_WAIT_SECONDS := 0.35


func _ready() -> void:
	var ext := GDExtensionManager.is_extension_loaded("res://bin/spine_godot_extension.gdextension")
	var reg := ClassDB.class_exists("SpineSprite")
	var format_ok := ResourceLoader.get_recognized_extensions_for_type("GDExtension").has("gdextension")
	var sprite := get_node_or_null("Sprite")
	var ok := ext and format_ok and reg and sprite != null and sprite.get_class() == "SpineSprite" and sprite.has_method("get_animation_state")
	print("DLINK_CHECK ext=", ext, " class=", reg, " scene=", sprite, " format_ok=", format_ok)
	var animation_ok := false
	if ok:
		var mode: Variant = sprite.call("get_update_mode")
		ok = typeof(mode) == TYPE_INT and mode in [0, 1, 2]
		print("DLINK_METHOD SpineSprite.get_update_mode()=", mode)
		if ok:
			animation_ok = await _verify_spine_animation(sprite)
			ok = animation_ok
	# Build the page before Godot draws its first frame on the shared canvas.
	RenderingServer.set_default_clear_color(Color("102f30") if ok else Color("421b24"))
	_add_line("GODOT 4.7.2    /    SPINE 4.3", -72, 14, Color("b0d6cf"))
	_add_line("SPINE DLINK PASS" if ok else "SPINE DLINK FAILED", -28, 26,
			Color("72f1bc") if ok else Color("ffb4bc"))
	_add_line("Spineboy walk  ·  Single-thread WASM", 26, 16, Color.WHITE)
	if DisplayServer.get_name() == "headless":
		_report(ok, animation_ok)
		get_tree().quit(0 if ok else 1)
		return
	await RenderingServer.frame_post_draw
	_report(ok, animation_ok)


func _verify_spine_animation(sprite: Node) -> bool:
	var skeleton_data = sprite.call("get_skeleton_data_res")
	var skeleton = sprite.call("get_skeleton")
	var state = sprite.call("get_animation_state")
	if skeleton_data == null or skeleton == null or state == null:
		print("DLINK_ANIM loaded=false data=", skeleton_data != null,
				" skeleton=", skeleton != null, " state=", state != null)
		return false
	state.call("set_animation", ANIMATION_NAME, true, 0)
	var track = state.call("get_track", 0)
	if track == null:
		print("DLINK_ANIM loaded=true track=false")
		return false
	var animation = track.call("get_animation")
	var animation_name := "" if animation == null else str(animation.call("get_name"))
	var before_time := float(track.call("get_track_time"))
	var before_position: Vector2 = sprite.call("get_global_bone_transform", TEST_BONE).origin
	await get_tree().create_timer(ANIMATION_WAIT_SECONDS).timeout
	var current = state.call("get_track", 0)
	var after_time := before_time if current == null else float(current.call("get_track_time"))
	var after_position: Vector2 = sprite.call("get_global_bone_transform", TEST_BONE).origin
	var advanced := after_time > before_time + 0.05
	var moved := before_position.distance_to(after_position) > 0.01
	print("DLINK_ANIM name=", animation_name, " loaded=true advanced=", advanced,
			" moved=", moved, " time=", before_time, "->", after_time)
	return animation_name == ANIMATION_NAME and advanced and moved


func _report(ok: bool, animation_ok: bool) -> void:
	print("SPINE_ANIM_PASS" if animation_ok else "SPINE_ANIM_FAILED")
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
