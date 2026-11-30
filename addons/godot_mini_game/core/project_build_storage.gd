@tool
extends RefCounted

const ROOT := "res://godot_mini_game"
const OPTIONS_PATH := ROOT + "/build_options.cfg"
const EXPORT_SETTINGS_PATH := ROOT + "/export_settings.cfg"
const TEMPLATE_STORE := ROOT + "/templates"
const UPSTREAM_TEMPLATE_STORE := ROOT + "/upstream_templates"
const EXTERNAL_TEMPLATE_STORE := ROOT + "/external_templates"


static func ensure_directory() -> Error:
	var err := DirAccess.make_dir_recursive_absolute(ROOT)
	if err != OK:
		return err
	var marker := ROOT.path_join(".gdignore")
	if FileAccess.file_exists(marker):
		return OK
	var file := FileAccess.open(marker, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	file.close()
	return OK


static func save_options(config: ConfigFile) -> Error:
	return save_config(config, OPTIONS_PATH)


static func save_config(config: ConfigFile, path: String) -> Error:
	var err := ensure_directory()
	if err != OK:
		return err
	var temporary := "%s.%d-%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	err = config.save(temporary)
	if err == OK:
		err = DirAccess.rename_absolute(temporary, path)
	if err != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return err
