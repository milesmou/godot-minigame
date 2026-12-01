@tool
extends RefCounted

const CONFIG_PATH := "res://addressables.json"
const CATALOG_FILE := ".addressables/catalog.json"
const RUNTIME_SCRIPT := "res://addons/godot_addressables/addressables.gd"
const OUTPUT_DIR := "addressables"
const PACK_FILE := "content.zip"
const PROJECT_METADATA := [
	"project.binary",
	".godot/uid_cache.bin",
	".godot/global_script_class_cache.cfg",
	".godot/extension_list.cfg",
]

static func read_config(preset_name: String) -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {}
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if not config is Dictionary or not config.get("profiles") is Dictionary:
		return _failure("addressables.json 必须声明 profiles")
	if not config.profiles.has(preset_name):
		return {}
	var profile: Variant = config.profiles[preset_name]
	var catalog_urls: Variant = config.get("catalog_urls", {})
	if not catalog_urls is Dictionary:
		return _failure("catalog_urls 必须是对象")
	var catalog_url: Variant = catalog_urls.get(preset_name, "")
	if not is_https_url(catalog_url, true) or (
		not catalog_url.is_empty() and not catalog_url.get_file().ends_with(".json")
	):
		return _failure("远程 Catalog 必须使用 HTTPS")
	if not profile is Array or profile.is_empty():
		return _failure("Addressables 必须至少声明一个资源组")
	var groups := {}
	var addresses := {}
	for value in profile:
		if not value is Dictionary:
			return _failure("Addressables 资源组必须是对象")
		var id := str(value.get("id", ""))
		if not is_group_id(id) or id == "cdn" or groups.has(id):
			return _failure("Addressables 资源组 ID 无效或重复：%s" % id)
		var preset: Variant = value.get("preset")
		var entries: Variant = value.get("addresses")
		var dependencies: Variant = value.get("dependencies", [])
		var labels: Variant = value.get("labels", {})
		var cdn: Variant = value.get("cdn_base_url", "")
		if (
			not preset is String or preset.strip_edges().is_empty() or preset == preset_name
			or not entries is Dictionary or entries.is_empty() or not dependencies is Array
			or not labels is Dictionary or not is_https_url(cdn, true)
		):
			return _failure("Addressables 资源组 %s 必须声明独立的导出预设和地址" % id)
		var accessible := {}
		for dependency in dependencies:
			if not dependency is String or not groups.has(dependency) or accessible.has(dependency):
				return _failure("资源组 %s 的直接依赖必须唯一且在前面声明：%s" % [id, dependency])
			accessible[dependency] = true
		for dependency in dependencies:
			accessible.merge(groups[dependency].accessible)
		for address in labels:
			if not entries.has(address) or not labels[address] is Array:
				return _failure("资源组 %s 的标签必须对应已登记地址" % id)
			for label in labels[address]:
				if not label is String or label.strip_edges().is_empty():
					return _failure("资源组 %s 含无效标签" % id)
		for address in entries:
			var path: Variant = entries[address]
			if (
				str(address).strip_edges().is_empty() or addresses.has(address)
				or not path is String or not path.begins_with("res://")
				or not ResourceLoader.exists(path)
			):
				return _failure("资源组 %s 的地址重复或资源无效：%s → %s" % [id, address, path])
			addresses[address] = {"group": id, "path": path, "labels": labels.get(address, [])}
		groups[id] = {
			"preset": preset, "addresses": entries, "dependencies": dependencies,
			"accessible": accessible, "cdn_base_url": cdn,
		}
	return {"groups": groups, "addresses": addresses, "catalog_url": catalog_url, "profile": preset_name}


static func is_https_url(value: Variant, allow_empty := false) -> bool:
	return value is String and ((allow_empty and value.is_empty()) or (
		value.begins_with("https://") and value.get_slice("/", 2).length() > 0
		and not value.contains(" ") and not value.contains("#") and not value.contains("?")
	))


static func is_group_id(id: String) -> bool:
	return id.length() <= 32 and id.is_valid_ascii_identifier() and id == id.to_lower()


static func assemble(
	base_path: String, staging_dir: String, config: Dictionary, group_sources: Dictionary,
	embed_catalog := true,
) -> Dictionary:
	var base := ZIPReader.new()
	var err := base.open(base_path)
	if err != OK:
		return _failure("无法打开 Addressables 启动 ZIP：%s" % error_string(err), err)
	var owners := {}
	var readers := {"": base}
	var resources := {}
	for file in base.get_files():
		owners[file] = ""
		_record_resource(file, "", resources)
	if not resources.has(RUNTIME_SCRIPT):
		return _failure("启动预设必须包含 Addressables 运行时脚本：%s" % RUNTIME_SCRIPT)
	if owners.has(CATALOG_FILE):
		return _failure("启动 ZIP 已包含保留路径 %s" % CATALOG_FILE)

	var catalog := {
		"version": 1, "addresses": config.addresses, "groups": {},
		"catalog_url": config.get("catalog_url", ""),
		"compatibility": "%s:%s:%s:%s" % [
			ProjectSettings.get_setting("application/config/name", ""),
			ProjectSettings.get_setting("application/config/version", ""),
			Engine.get_version_info().get("hex", 0),
			config.get("profile", ""),
		],
	}
	for id in config.groups:
		var group: Dictionary = config.groups[id]
		var reader := ZIPReader.new()
		err = reader.open(group_sources[id])
		if err != OK:
			return _failure("无法打开资源组 %s：%s" % [id, error_string(err)], err)
		readers[id] = reader
		var entries := PackedStringArray()
		var group_resources := {}
		for file in reader.get_files():
			if file.ends_with("/") or file in PROJECT_METADATA:
				continue
			if owners.has(file):
				var previous: String = owners[file]
				if (
					(not previous.is_empty() and not group.accessible.has(previous))
					or readers[previous].read_file(file) != reader.read_file(file)
				):
					return _failure("资源组 %s 的包内容与 %s 冲突：%s" % [
						id, "启动包" if previous.is_empty() else previous, file,
					])
				continue
			if file == CATALOG_FILE:
				return _failure("资源组 %s 包含保留路径 %s" % [id, CATALOG_FILE])
			owners[file] = id
			entries.append(file)
			_record_resource(file, id, group_resources)
		for path in group.addresses.values():
			if not group_resources.has(path) or resources.has(path):
				return _failure("地址资源必须由资源组 %s 独占，检查 Web 预设过滤：%s" % [id, path])
		for path in group_resources:
			if resources.has(path):
				return _failure("资源以不同导出格式出现在多个包：%s" % path)
		resources.merge(group_resources)
		var uid_paths := {}
		for path in group_resources:
			var uid := ResourceLoader.get_resource_uid(path)
			if uid != ResourceUID.INVALID_ID:
				var uid_text := ResourceUID.id_to_text(uid)
				if uid_paths.has(uid_text) and uid_paths[uid_text] != path:
					return _failure("资源组 %s 含重复 UID：%s" % [id, uid_text])
				uid_paths[uid_text] = path
		var cdn: String = group.cdn_base_url
		var directory := staging_dir.path_join(OUTPUT_DIR).path_join(id if cdn.is_empty() else "cdn")
		var pack_path := directory.path_join(PACK_FILE if cdn.is_empty() else id + ".zip")
		err = DirAccess.make_dir_recursive_absolute(directory)
		if err == OK:
			err = _write_zip(pack_path, reader, entries)
		if err == OK:
			err = _normalize_zip_dates(pack_path)
		if err != OK:
			return _failure("无法生成资源组 %s：%s" % [id, error_string(err)], err)
		var hash := FileAccess.get_sha256(pack_path)
		var pack_file := FileAccess.open(pack_path, FileAccess.READ)
		var size := pack_file.get_length() if pack_file else 0
		if pack_file:
			pack_file.close()
		if hash.is_empty() or size <= 0:
			return _failure("无法读取资源组元数据：%s" % id)
		var url := ""
		if not cdn.is_empty():
			var filename := "%s-%s.zip" % [id, hash]
			err = DirAccess.rename_absolute(pack_path, directory.path_join(filename))
			if err != OK:
				return _failure("无法生成 CDN 文件：%s" % filename, err)
			url = cdn.trim_suffix("/") + "/" + filename
		catalog.groups[id] = {
			"dependencies": group.dependencies, "uids": uid_paths, "size": size,
			"sha256": hash, "url": url,
		}

	var dependency_error := _check_dependencies(config.groups, resources)
	if not dependency_error.is_empty():
		return _failure(dependency_error)
	for reader in readers.values():
		reader.close()
	if embed_catalog:
		err = _append_catalog(base_path, catalog)
	else:
		var file := FileAccess.open(staging_dir.path_join(OUTPUT_DIR).path_join("catalog.json"), FileAccess.WRITE)
		if not file:
			err = FileAccess.get_open_error()
		elif not file.store_string(JSON.stringify(catalog, "\t") + "\n"):
			err = file.get_error()
	if err != OK:
		return _failure("无法写入 Addressables 目录：%s" % error_string(err), err)
	if not catalog.catalog_url.is_empty():
		var directory := staging_dir.path_join(OUTPUT_DIR).path_join("cdn")
		err = DirAccess.make_dir_recursive_absolute(directory)
		if err != OK:
			return _failure("无法创建 CDN 目录", err)
		var file := FileAccess.open(directory.path_join(str(catalog.catalog_url).get_file()), FileAccess.WRITE)
		if not file:
			return _failure("无法写入 CDN Catalog", FileAccess.get_open_error())
		if not file.store_string(JSON.stringify(catalog, "\t") + "\n"):
			return _failure("无法写入 CDN Catalog", file.get_error())
	return {}


static func _record_resource(file: String, owner: String, resources: Dictionary) -> void:
	if file.begins_with(".godot/"):
		return
	var path := "res://" + file.trim_suffix(".import").trim_suffix(".remap")
	if ResourceLoader.exists(path):
		resources[path] = owner


static func _check_dependencies(groups: Dictionary, resources: Dictionary) -> String:
	for path in resources:
		var owner: String = resources[path]
		var accessible: Dictionary = groups[owner].accessible if not owner.is_empty() else {}
		for dependency in ResourceLoader.get_dependencies(path):
			var target := dependency.get_slice("::", 0)
			if target.begins_with("uid://"):
				var id := ResourceUID.text_to_id(target)
				target = ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else dependency.get_slice("::", 2)
			var target_owner: String = resources.get(target, "")
			if not target_owner.is_empty() and target_owner != owner and not accessible.has(target_owner):
				return "%s 引用了尚未挂载的资源组 %s：%s" % [path, target_owner, target]
	return ""


static func _write_zip(path: String, reader: ZIPReader, entries: PackedStringArray) -> Error:
	var zip := ZIPPacker.new()
	var err := zip.open(path)
	if err != OK:
		return err
	entries.sort()
	for file in entries:
		err = _write_entry(zip, file, reader.read_file(file))
		if err != OK:
			break
	var close_err := zip.close()
	return close_err if err == OK else err


# ZIPPacker embeds the current time. Normalize both header copies so an
# unchanged group keeps its content hash and CDN filename across builds.
static func _normalize_zip_dates(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if not file:
		return FileAccess.get_open_error()
	var end := file.get_length() - 22
	if end < 0:
		return ERR_FILE_CORRUPT
	file.seek(end)
	if file.get_32() != 0x06054b50:
		return ERR_FILE_CORRUPT
	file.seek(end + 12)
	var directory_size := file.get_32()
	var entry := file.get_32()
	if entry + directory_size != end:
		return ERR_UNAVAILABLE
	while entry < end:
		file.seek(entry)
		if file.get_32() != 0x02014b50:
			return ERR_FILE_CORRUPT
		file.seek(entry + 28)
		var next_entry := entry + 46 + file.get_16() + file.get_16() + file.get_16()
		file.seek(entry + 42)
		var local := file.get_32()
		file.seek(local)
		if local >= entry or file.get_32() != 0x04034b50 or next_entry > end:
			return ERR_FILE_CORRUPT
		file.seek(local + 10)
		if not file.store_32(0x00210000):
			return file.get_error()
		file.seek(entry + 12)
		if not file.store_32(0x00210000):
			return file.get_error()
		entry = next_entry
	return OK


static func _append_catalog(path: String, catalog: Dictionary) -> Error:
	var zip := ZIPPacker.new()
	var err := zip.open(path, ZIPPacker.APPEND_ADDINZIP)
	if err != OK:
		return err
	err = _write_entry(zip, CATALOG_FILE, JSON.stringify(catalog).to_utf8_buffer())
	var close_err := zip.close()
	return close_err if err == OK else err


static func _write_entry(zip: ZIPPacker, path: String, bytes: PackedByteArray) -> Error:
	var err := zip.start_file(path)
	if err != OK:
		return err
	err = zip.write_file(bytes)
	var close_err := zip.close_file()
	return close_err if err == OK else err


static func _failure(message: String, err: Error = ERR_INVALID_DATA) -> Dictionary:
	return {"error": message, "code": err}
