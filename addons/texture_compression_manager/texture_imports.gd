@tool
extends RefCounted

enum Mode { LOSSLESS, LOSSY, VRAM_COMPRESSED, VRAM_UNCOMPRESSED, BASIS_UNIVERSAL }

const PARAMS := "params"
const COMPRESSION_MODE := "compress/mode"
const LOSSY_QUALITY := "compress/lossy_quality"
const HIGH_QUALITY := "compress/high_quality"
const DETECT_3D := "detect_3d/compress_to"


static func find_textures(directory: EditorFileSystemDirectory) -> PackedStringArray:
	var paths := PackedStringArray()
	for index in directory.get_file_count():
		if directory.get_file_type(index) == "CompressedTexture2D":
			paths.append(directory.get_file_path(index))
	for index in directory.get_subdir_count():
		paths.append_array(find_textures(directory.get_subdir(index)))
	return paths


static func parse_exclusions(source: String) -> PackedStringArray:
	var rules := PackedStringArray()
	for line in source.split("\n", false):
		var rule := line.strip_edges().replace("\\", "/").to_lower()
		if not rule.is_empty() and not rule.begins_with("#"):
			rules.append(rule)
	return rules


static func is_excluded(path: String, rules: PackedStringArray) -> bool:
	var relative := path.trim_prefix("res://").to_lower()
	for rule in rules:
		var pattern := rule.trim_prefix("res://")
		if rule.ends_with("/"):
			if relative.begins_with(pattern):
				return true
		elif rule.begins_with("res://") or pattern.contains("/"):
			if relative.match(pattern):
				return true
		elif relative.get_file().match(pattern):
			return true
	return false


static func desired_settings(mode: int, quality: float, high_quality: bool,
			lock_mode: bool) -> Dictionary:
	var settings := {COMPRESSION_MODE: mode}
	if mode == Mode.LOSSY:
		settings[LOSSY_QUALITY] = quality
	if mode == Mode.VRAM_COMPRESSED:
		settings[HIGH_QUALITY] = high_quality
	if lock_mode:
		settings[DETECT_3D] = 0
	return settings


static func changes_needed(config: ConfigFile, settings: Dictionary) -> bool:
	for key in settings:
		var wanted: Variant = settings[key]
		if not config.has_section_key(PARAMS, key):
			return true
		var existing: Variant = config.get_value(PARAMS, key)
		if typeof(existing) == TYPE_FLOAT and typeof(wanted) == TYPE_FLOAT:
			if not is_equal_approx(existing, wanted):
				return true
		elif existing != wanted:
			return true
	return false


static func preview(paths: PackedStringArray, rules: PackedStringArray,
			settings: Dictionary) -> Dictionary:
	var result := {
		"changes": PackedStringArray(),
		"excluded": PackedStringArray(),
		"unchanged": PackedStringArray(),
		"errors": PackedStringArray(),
	}
	for path in paths:
		var import_path := path + ".import"
		if not FileAccess.file_exists(import_path):
			continue
		var config := ConfigFile.new()
		var error := config.load(import_path)
		if error != OK:
			result.errors.append("%s（读取导入设置失败，%s）" % [path, error_string(error)])
		elif config.get_value("remap", "importer", "") == "texture":
			if is_excluded(path, rules):
				result.excluded.append(path)
			elif not config.get_value("remap", "valid", true) or changes_needed(config, settings):
				result.changes.append(path)
			else:
				result.unchanged.append(path)
	return result


static func update_import(path: String, settings: Dictionary) -> Error:
	var config := ConfigFile.new()
	var import_path := path + ".import"
	var error := config.load(import_path)
	if error != OK:
		return error
	if config.get_value("remap", "importer", "") != "texture":
		return ERR_INVALID_DATA
	for key in settings:
		config.set_value(PARAMS, key, settings[key])
	return save_config(config, import_path)


static func import_matches(path: String, settings: Dictionary) -> bool:
	var config := ConfigFile.new()
	return config.load(path + ".import") == OK \
		and config.get_value("remap", "importer", "") == "texture" \
		and config.get_value("remap", "valid", true) \
		and not changes_needed(config, settings)


static func save_config(config: ConfigFile, path: String) -> Error:
	var temporary := "%s.%d.%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var error := config.save(temporary)
	if error == OK:
		error = DirAccess.rename_absolute(temporary, path)
	if error != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return error
