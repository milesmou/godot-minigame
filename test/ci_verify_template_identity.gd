extends SceneTree

const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")
const TemplateBundle = preload("res://addons/godot-minigame/editor/template_bundle.gd")


func _init() -> void:
	var status: Dictionary = Exporter.get_template_status()
	var valid: bool = (
		bool(status.get("ready", false))
		and str(status.get("source", "")) == "store"
		and str(status.get("template_version", ""))
			== OS.get_environment("EXPECTED_GODOT_VERSION")
		and str(status.get("template_commit", ""))
			== OS.get_environment("EXPECTED_GODOT_COMMIT")
		and TemplateBundle._read_text(str(status.template_directory).path_join("version.txt")).get_slice(" ", 2)
			== OS.get_environment("EXPECTED_BUNDLE_SHA")
		and int(status.get("bridge_abi", 0))
			== int(OS.get_environment("EXPECTED_BRIDGE_ABI"))
		and TemplateBundle.SCHEMA_VERSION
			== int(OS.get_environment("EXPECTED_TEMPLATE_SCHEMA"))
	)
	print(JSON.stringify(status))
	if not valid:
		push_error("Selected template does not match the certified identity")
	quit(0 if valid else 1)
