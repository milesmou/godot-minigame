extends SceneTree

const Exporter = preload("res://addons/godot_mini_game/exporter.gd")
const PROFILE := "Addressables WeChat"
const SETTINGS := "res://addressables.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var exporter := Exporter.new()
	var root := "res://build/addressables-test/%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var result := await exporter.export_mini_game(
		"wechat", "test-app", "portrait", PROFILE, root)
	if result != OK:
		push_error("Addressables export failed: %s" % error_string(result))
		quit(1)
		return
	var base := ZIPReader.new()
	var group := ZIPReader.new()
	var manifest := Exporter._read_json_dictionary(root.path_join(Exporter.OUTPUT_MANIFEST))
	var config := Exporter._read_json_dictionary(root.path_join("game.json"))
	var group_path := "addressables/demo_level/content.zip"
	var scene_path := "scenes/addressable_level.tscn"
	var base_open := base.open(root.path_join("engine/godot.zip")) == OK
	var group_open := group.open(root.path_join(group_path)) == OK
	var valid: bool = base_open and group_open and (
		base.file_exists(".addressables/catalog.json")
		and not base.file_exists(scene_path)
		and not base.file_exists(scene_path + ".remap")
		and not base.file_exists("assets/godot.svg.import")
		and (group.file_exists(scene_path) or group.file_exists(scene_path + ".remap"))
		and group.file_exists("assets/godot.svg.import")
		and not group.file_exists("project.binary")
		and manifest.get("output_artifacts", {}).has(group_path)
		and config.get("subpackages", []).has({
			"name": "addressables_demo_level", "root": "addressables/demo_level/",
		})
	)
	if base_open:
		base.close()
	if group_open:
		group.close()
	var group_hash := FileAccess.get_sha256(root.path_join(group_path))
	if not valid:
		push_error("Addressables export did not split or declare the optional scene")
		quit(1)
		return
	var cdn_root := root + "-cdn"
	var cdn_valid := await _verify_cdn(cdn_root, group_hash)
	if cdn_valid:
		exporter._rm_rf(root)
	quit(0 if cdn_valid else 1)


func _verify_cdn(root: String, group_hash: String) -> bool:
	var original := FileAccess.get_file_as_string(SETTINGS)
	var config := Exporter._read_json_dictionary(SETTINGS)
	config.profiles[PROFILE][0].cdn_base_url = "https://cdn.example.test/levels"
	config.catalog_urls = {PROFILE: "https://cdn.example.test/levels/catalog.json"}
	if not _write_settings(JSON.stringify(config, "\t", false)):
		push_error("Cannot write the CDN export test profile")
		return false
	var exporter := Exporter.new()
	var result := await exporter.export_mini_game("wechat", "test-app", "portrait", PROFILE, root)
	var restored := _write_settings(original)
	if result != OK or not restored:
		push_error("CDN export or fixture restore failed: %s" % error_string(result))
		return false

	var filename := "demo_level-%s.zip" % group_hash
	var remote_path := "addressables/cdn/".path_join(filename)
	var catalog := Exporter._read_json_dictionary(root.path_join("addressables/cdn/catalog.json"))
	var manifest := Exporter._read_json_dictionary(root.path_join(Exporter.OUTPUT_MANIFEST))
	var project_config := Exporter._read_json_dictionary(root.path_join("project.config.json"))
	var game_config := Exporter._read_json_dictionary(root.path_join("game.json"))
	var group: Dictionary = catalog.get("groups", {}).get("demo_level", {})
	var valid: bool = group.get("sha256") == group_hash and (
		group.get("url") == "https://cdn.example.test/levels/" + filename
		and FileAccess.get_sha256(root.path_join(remote_path)) == group_hash
		and manifest.get("output_artifacts", {}).has(remote_path)
		and project_config.get("packOptions", {}).get("ignore", []).has({
			"type": "folder", "value": "addressables/cdn",
		})
		and game_config.get("subpackages", []).size() == 2
		and catalog.get("addresses", {}).get("level/demo", {}).get("labels") == ["levels"]
	)
	if not valid:
		push_error("CDN export mismatch: expected %s, group %s, Catalog %s, manifest files %s, ignore %s, packages %s" % [
			group_hash, group, catalog, manifest.get("output_artifacts", {}).keys(),
			project_config.get("packOptions", {}), game_config.get("subpackages", []),
		])
	else:
		exporter._rm_rf(root)
	return valid


func _write_settings(contents: String) -> bool:
	var file := FileAccess.open(SETTINGS, FileAccess.WRITE)
	return file != null and file.store_string(contents)
