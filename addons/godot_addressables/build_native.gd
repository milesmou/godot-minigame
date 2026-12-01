extends SceneTree

const Builder = preload("res://addons/godot_addressables/pack_builder.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0].is_empty() or args[1].is_empty():
		_finish("Usage: --script res://addons/godot_addressables/build_native.gd -- <base preset> <new output directory>")
		return
	var config := Builder.read_config(args[0])
	if config.is_empty() or config.has("error"):
		_finish(str(config.get("error", "No Addressables profile for %s" % args[0])))
		return
	var presets := _read_preset_platforms()
	var platform := str(presets.get(args[0], ""))
	if platform.is_empty() or platform == "Web":
		_finish("Use a native export preset as the profile's base.")
		return
	for group in config.groups.values():
		if presets.get(group.preset) != platform:
			_finish("Resource group preset must target %s: %s" % [platform, group.preset])
			return

	var target := args[1].replace("\\", "/")
	if not target.is_absolute_path():
		target = ProjectSettings.globalize_path("res://").path_join(target)
	target = target.simplify_path()
	if FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
		_finish("Choose a new output directory: %s" % target)
		return
	var staging := target.get_base_dir().path_join(".addressables-build-%d-%d" % [
		OS.get_process_id(), Time.get_ticks_usec(),
	])
	var err := DirAccess.make_dir_recursive_absolute(staging)
	if err != OK:
		_finish("Cannot create staging directory: %s" % error_string(err))
		return
	var ignore := FileAccess.open(staging.path_join(".gdignore"), FileAccess.WRITE)
	if not ignore:
		_finish("Cannot exclude staging from project imports: %s" % staging)
		return
	ignore.close()

	var base_zip := staging.path_join("base.zip")
	var generated := PackedStringArray([base_zip, staging.path_join(".gdignore")])
	var sources := {}
	if not _export_zip(args[0], base_zip):
		_finish("Base pack export failed. Files retained in %s" % staging)
		return
	for id in config.groups:
		var path := staging.path_join("group-%s.zip" % id)
		if not _export_zip(config.groups[id].preset, path):
			_finish("Group %s export failed. Files retained in %s" % [id, staging])
			return
		sources[id] = path
		generated.append(path)
	var result := Builder.assemble(base_zip, staging, config, sources, false)
	if result.has("error"):
		_finish("%s\nFiles retained in %s" % [result.error, staging])
		return
	for path in generated:
		if DirAccess.remove_absolute(path) != OK:
			_finish("Could not remove generated intermediate: %s" % path)
			return
	if DirAccess.rename_absolute(staging, target) != OK:
		_finish("Could not publish output. Completed packs retained in %s" % staging)
		return
	print("Addressable packs built: %s" % target.path_join("addressables"))
	quit()


func _export_zip(preset: String, path: String) -> bool:
	var output := []
	var args := PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "--export-pack", preset, path,
	])
	var code := OS.execute(OS.get_executable_path(), args, output, true)
	for line in output:
		print(line)
	return code == 0 and FileAccess.file_exists(path)


func _read_preset_platforms() -> Dictionary:
	var config := ConfigFile.new()
	if config.load("res://export_presets.cfg") != OK:
		return {}
	var presets := {}
	for section in config.get_sections():
		if section.begins_with("preset.") and config.has_section_key(section, "name"):
			presets[config.get_value(section, "name")] = config.get_value(section, "platform", "")
	return presets


func _finish(message: String) -> void:
	push_error(message)
	quit(1)
