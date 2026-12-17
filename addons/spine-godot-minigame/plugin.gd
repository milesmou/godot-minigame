@tool
extends EditorPlugin

var _filter := preload("export_filter.gd").new()
const EXPORTER := "res://addons/godot-minigame/editor/exporter.gd"
const LOCAL_TEMPLATE := "res://godot-minigame/godot_minigame_template_4.7.2-stable_spine-4.3_release.zip"


func _enter_tree() -> void:
	add_export_plugin(_filter)
	if not FileAccess.file_exists(_filter.EXTENSION):
		push_warning("spine-godot-minigame 需要官方 spine-godot，请将官方 ZIP 的 bin/ 解压到项目根目录。")
		return
	if not FileAccess.file_exists(EXPORTER):
		push_warning("请安装并启用 godot-minigame 以导出小游戏。")
		return
	# Import offline bundles before export validation, including headless exports.
	if FileAccess.file_exists(LOCAL_TEMPLATE):
		var exporter = load(EXPORTER).new()
		if not exporter.has_method("spine_adapter_enabled"):
			push_warning("请更新 godot-minigame 以支持官方 Spine 扩展。")
			return
		if exporter.spine_adapter_enabled() and exporter.get_godot_version_key() == "4.7.2.stable" and not exporter.get_template_status("default").ready:
			if exporter.import_external_template(LOCAL_TEMPLATE) != OK:
				push_warning("无法安装 Spine 模板，请检查 " + LOCAL_TEMPLATE)


func _exit_tree() -> void:
	remove_export_plugin(_filter)
