class_name GodotAddressables
extends RefCounted
## Load resources from a generated address catalog.

const CATALOG_PATH := "res://.addressables/catalog.json"
const EDITOR_CONFIG_PATH := "res://addressables.json"
const NATIVE_CATALOG := "addressables/catalog.json"

class PackLoad extends RefCounted:
	signal completed(error: String)

class Operation extends RefCounted:
	signal completed
	var result: Variant
	var error := ""
	var is_done := false
	var progress := 0.0

	func _finish(value: Variant, failure: String = "") -> void:
		if _released:
			error = "Operation released"
		else:
			result = value
			error = failure
		progress = 1.0
		is_done = true
		completed.emit()

	var _released := false

static var _catalog: Dictionary
static var _mounted := {}
static var _pending := {}
static var _files := {}
static var _pending_files := {}
static var _editor_addresses: Dictionary
static var _native_catalog_dir := ""
static var _pack_provider: Callable
static var _http_provider: Callable
static var _catalog_check: Operation


## An optional host adapter returns a Godot-readable path for a group ID.
static func set_pack_provider(provider: Callable) -> void:
	_pack_provider = provider


static func set_http_provider(provider: Callable) -> void:
	_http_provider = provider


static func has_address(key: Variant) -> bool:
	return not _get_entry(_address(key)).is_empty()


static func load_resource(key: Variant, type_hint: String = "") -> Resource:
	var operation := load_asset_async(key, type_hint)
	await operation.completed
	if not operation.error.is_empty():
		push_warning(operation.error)
	return operation.result as Resource


static func load_asset_async(key: Variant, type_hint: String = "") -> Operation:
	var operation := Operation.new()
	_load_asset.call_deferred(operation, _address(key), type_hint)
	return operation


static func _load_asset(operation: Operation, address: String, type_hint: String) -> void:
	await _initialize_catalog()
	var entry := _get_entry(address)
	if entry.is_empty():
		operation._finish(null, "Unknown resource address: %s" % address)
		return
	if entry.has("group"):
		var error := await _ensure_pack(entry.group)
		if not error.is_empty():
			operation._finish(null, error)
			return
	operation.progress = 0.75
	if operation._released:
		operation._finish(null)
		return
	var resource := ResourceLoader.load(entry.path, type_hint)
	if type_hint == "PackedScene" and not resource is PackedScene:
		operation._finish(null, "Address is not a PackedScene: %s" % address)
		return
	operation._finish(resource, "" if resource else "Unable to load %s" % address)


static func load_scene(key: Variant) -> PackedScene:
	return (await load_resource(key, "PackedScene")) as PackedScene


static func load_scene_async(key: Variant) -> Operation:
	return load_asset_async(key, "PackedScene")


static func activate_scene(operation: Operation) -> Error:
	var tree := Engine.get_main_loop() as SceneTree
	if not operation.is_done or not operation.result is PackedScene or tree == null:
		return ERR_INVALID_PARAMETER
	return tree.change_scene_to_packed(operation.result)


static func instantiate_async(key: Variant, parent: Node = null) -> Operation:
	var operation := Operation.new()
	_instantiate.call_deferred(operation, key, parent, parent != null)
	return operation


static func _instantiate(operation: Operation, key: Variant, parent: Node, has_parent: bool) -> void:
	var load_operation := load_scene_async(key)
	await load_operation.completed
	if operation._released or not load_operation.error.is_empty():
		operation._finish(null, load_operation.error)
		return
	if has_parent and not is_instance_valid(parent):
		operation._finish(null, "Instance parent was freed")
		return
	var scene := load_operation.result as PackedScene
	if not scene:
		operation._finish(null, "Address is not a PackedScene")
		return
	var instance := scene.instantiate()
	if parent:
		parent.add_child(instance)
	operation._finish(instance)


static func release(operation: Operation) -> void:
	operation._released = true
	operation.result = null


static func release_instance(operation: Operation) -> void:
	if operation.result is Node and is_instance_valid(operation.result):
		operation.result.queue_free()
	release(operation)


static func download_dependencies_async(key: Variant) -> Operation:
	var operation := Operation.new()
	_prepare.call_deferred(operation, key, false)
	return operation


static func get_download_size_async(key: Variant) -> Operation:
	var operation := Operation.new()
	_prepare.call_deferred(operation, key, true)
	return operation


static func _prepare(operation: Operation, key: Variant, size_only: bool) -> void:
	await _initialize_catalog()
	var query := _groups_for_key(key)
	if query.has("error"):
		operation._finish(null, query.error)
		return
	var groups: Array = query.groups
	var bytes := 0
	for index in groups.size():
		if operation._released:
			break
		var id: String = groups[index]
		var group: Dictionary = _catalog.groups[id]
		if size_only:
			if not _files.has(id) and not group.get("url", "").is_empty() and not _has_cached_pack(group):
				bytes += int(group.get("size", 0))
		else:
			var error := await _ensure_file(id)
			if not error.is_empty():
				operation._finish(null, error)
				return
		operation.progress = float(index + 1) / groups.size()
	operation._finish(bytes if size_only else true)


static func _groups_for_key(key: Variant) -> Dictionary:
	var address := _address(key)
	var direct := _get_entry(address)
	var groups := {}
	if not direct.is_empty():
		if direct.has("group"):
			_collect_groups(direct.group, groups)
		return {"groups": groups.keys()}
	var entries: Dictionary = _catalog.get("addresses", _editor_addresses)
	var found := false
	for entry in entries.values():
		if entry.get("labels", []).has(address):
			found = true
			if entry.has("group"):
				_collect_groups(entry.group, groups)
	return {"groups": groups.keys()} if found else {"error": "Unknown address or label: %s" % address}


static func _collect_groups(id: String, groups: Dictionary) -> void:
	if groups.has(id):
		return
	for dependency in _catalog.groups[id].dependencies:
		_collect_groups(dependency, groups)
	groups[id] = true


static func _address(key: Variant) -> String:
	if key is Resource and key.has_method("get_address"):
		return key.get_address()
	return str(key) if key is String or key is StringName else ""


static func _get_entry(address: String) -> Dictionary:
	if _catalog.is_empty():
		_read_catalog()
	if not _catalog.is_empty():
		var addresses: Dictionary = _catalog.get("addresses", {})
		return addresses.get(address, {})
	if not OS.has_feature("editor") or not FileAccess.file_exists(EDITOR_CONFIG_PATH):
		return {}
	if _editor_addresses.is_empty():
		var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(EDITOR_CONFIG_PATH))
		if config is Dictionary and config.get("profiles") is Dictionary:
			for groups in config.profiles.values():
				if groups is Array:
					for group in groups:
						if group is Dictionary and group.get("addresses") is Dictionary:
							var labels: Dictionary = group.get("labels", {})
							for item in group.addresses:
								if not _editor_addresses.has(item):
									_editor_addresses[item] = {"path": group.addresses[item], "labels": labels.get(item, [])}
	return _editor_addresses.get(address, {})


static func _read_catalog() -> void:
	var paths := [CATALOG_PATH]
	if not OS.has_feature("web"):
		paths.append("user://" + NATIVE_CATALOG)
		paths.append(OS.get_executable_path().get_base_dir().path_join(NATIVE_CATALOG))
	for path in paths:
		if not FileAccess.file_exists(path):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if _valid_catalog(parsed):
			_catalog = parsed
			if path != CATALOG_PATH:
				_native_catalog_dir = path.get_base_dir()
			return


static func initialize_async() -> Operation:
	if _catalog_check == null:
		_catalog_check = Operation.new()
		_check_catalog.call_deferred(_catalog_check)
	return _catalog_check


static func _initialize_catalog() -> void:
	var operation := initialize_async()
	if not operation.is_done:
		await operation.completed


static func _check_catalog(operation: Operation) -> void:
	if _catalog.is_empty():
		_read_catalog()
	var url: String = _catalog.get("catalog_url", "")
	if url.is_empty():
		operation._finish(false)
		return
	var response := await _http_get(url, "", 1024 * 1024)
	if response.has("error"):
		operation._finish(false, response.error)
		return
	var remote: Variant = JSON.parse_string(response.body.get_string_from_utf8())
	if not _valid_catalog(remote) or not _compatible_update(remote):
		operation._finish(false, "Remote catalog is invalid or incompatible")
		return
	remote.catalog_url = url
	_catalog = remote
	operation._finish(true)


static func _compatible_update(remote: Dictionary) -> bool:
	if remote.get("compatibility", "") != _catalog.get("compatibility", ""):
		return false
	for id in _catalog.groups:
		var old_group: Dictionary = _catalog.groups[id]
		if old_group.get("url", "").is_empty() and remote.groups.get(id) != old_group:
			return false
	for id in remote.groups:
		if remote.groups[id].get("url", "").is_empty() and remote.groups[id] != _catalog.groups.get(id):
			return false
	for address in _catalog.addresses:
		var entry: Dictionary = _catalog.addresses[address]
		if _catalog.groups[entry.group].get("url", "").is_empty() and remote.addresses.get(address) != entry:
			return false
	for address in remote.addresses:
		var entry: Dictionary = remote.addresses[address]
		if remote.groups[entry.group].get("url", "").is_empty() and not _catalog.addresses.has(address):
			return false
	return true


static func _valid_catalog(value: Variant) -> bool:
	if not value is Dictionary or value.get("version") != 1:
		return false
	if not value.get("groups") is Dictionary or not value.get("addresses") is Dictionary:
		return false
	for id in value.groups:
		var group: Variant = value.groups[id]
		if not id.is_valid_ascii_identifier() or id.length() > 32 or id != id.to_lower() or not group is Dictionary:
			return false
		if not group.get("dependencies") is Array or not group.get("uids") is Dictionary:
			return false
		for dependency in group.dependencies:
			if not dependency is String or not value.groups.has(dependency):
				return false
		var url: Variant = group.get("url", "")
		var hash: Variant = group.get("sha256", "")
		var size: Variant = group.get("size", 0)
		if not url is String or not hash is String or not (size is int or size is float):
			return false
		if not url.is_empty() and (not url.begins_with("https://") or hash.is_empty()):
			return false
		if group.has("sha256") and (hash.length() != 64 or hash != hash.to_lower()
				or not hash.is_valid_hex_number() or size <= 0 or size != floor(size)):
			return false
		for uid in group.uids:
			if not group.uids[uid] is String or not group.uids[uid].begins_with("res://"):
				return false
	var ordered := {}
	while ordered.size() < value.groups.size():
		var before := ordered.size()
		for id in value.groups:
			if ordered.has_all(value.groups[id].dependencies):
				ordered[id] = true
		if before == ordered.size():
			return false
	for entry in value.addresses.values():
		if not entry is Dictionary or not value.groups.has(entry.get("group")):
			return false
		if not entry.get("path") is String or not entry.path.begins_with("res://") or not entry.get("labels", []) is Array:
			return false
	var catalog_url: Variant = value.get("catalog_url", "")
	return catalog_url is String and (catalog_url.is_empty() or catalog_url.begins_with("https://"))


static func _http_get(url: String, destination: String, size_limit: int) -> Dictionary:
	if _http_provider.is_valid():
		return await _http_provider.call(url, destination, size_limit)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return {"error": "Addressables HTTP requires a SceneTree"}
	var request := HTTPRequest.new()
	request.timeout = 15.0
	request.download_file = destination
	request.body_size_limit = size_limit
	tree.root.add_child(request)
	var headers := PackedStringArray(["Accept: application/octet-stream"])
	if destination.is_empty():
		headers = PackedStringArray(["Accept: application/json", "Cache-Control: no-cache"])
	var error := request.request(url, headers)
	if error != OK:
		request.queue_free()
		return {"error": error_string(error)}
	var response: Array = await request.request_completed
	request.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] < 200 or response[1] >= 300:
		return {"error": "Request failed (%d, HTTP %d): %s" % [response[0], response[1], url]}
	return {"body": response[3]}


static func _ensure_pack(id: String) -> String:
	if _mounted.has(id):
		return ""
	if _pending.has(id):
		return await _pending[id].completed
	var operation := PackLoad.new()
	_pending[id] = operation
	var error := await _mount_pack(id)
	if error.is_empty():
		_mounted[id] = true
	_pending.erase(id)
	operation.completed.emit(error)
	return error


static func _ensure_file(id: String) -> String:
	if _files.has(id):
		return ""
	if _pending_files.has(id):
		return await _pending_files[id].completed
	var operation := PackLoad.new()
	_pending_files[id] = operation
	var error := await _fetch_file(id)
	_pending_files.erase(id)
	operation.completed.emit(error)
	return error


static func _fetch_file(id: String) -> String:
	var group: Dictionary = _catalog.groups[id]
	var pack_path := ""
	if not group.get("url", "").is_empty():
		pack_path = _cache_path(group)
		if not _has_cached_pack(group):
			var err := DirAccess.make_dir_recursive_absolute(pack_path.get_base_dir())
			if err != OK:
				return "Cannot create resource cache: %s" % error_string(err)
			var partial := "%s.partial-%d-%s" % [pack_path, OS.get_process_id(), id]
			var response := await _http_get(group.url, partial, int(group.size))
			if not response.has("error") and _matches_pack(partial, group):
				err = (DirAccess.remove_absolute(partial) if _has_cached_pack(group)
					else DirAccess.rename_absolute(partial, pack_path))
				if err != OK:
					response.error = "Cannot publish resource cache: %s" % error_string(err)
			elif not response.has("error"):
				response.error = "Resource pack integrity check failed: %s" % id
			if response.has("error"):
				DirAccess.remove_absolute(partial)
				return response.error
	elif _pack_provider.is_valid():
		pack_path = await _pack_provider.call(id)
	elif not _native_catalog_dir.is_empty():
		pack_path = _native_catalog_dir.path_join(id).path_join("content.zip")
	if not _matches_pack(pack_path, group):
		return "Resource pack is unavailable or invalid: %s" % id
	_files[id] = pack_path
	return ""


static func _cache_path(group: Dictionary) -> String:
	var directory := "/minigame-addressables" if OS.has_feature("web") else "user://addressables-cache"
	return directory.path_join(str(group.sha256) + ".zip")


static func _has_cached_pack(group: Dictionary) -> bool:
	return _matches_pack(_cache_path(group), group)


static func _matches_pack(path: String, group: Dictionary) -> bool:
	if path.is_empty():
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	return file != null and (not group.has("sha256") or (
		file.get_length() == int(group.size) and FileAccess.get_sha256(path) == group.sha256
	))


static func _mount_pack(id: String) -> String:
	var groups: Dictionary = _catalog.get("groups", {})
	if not id.is_valid_ascii_identifier() or not groups.has(id):
		return "Unknown resource group: %s" % id
	var group: Dictionary = groups[id]
	for dependency in group.dependencies:
		var error := await _ensure_pack(dependency)
		if not error.is_empty():
			return error

	var mappings := {}
	for uid_text in group.uids:
		var uid := ResourceUID.text_to_id(uid_text)
		var path: String = group.uids[uid_text]
		if uid == ResourceUID.INVALID_ID or (
			ResourceUID.has_id(uid) and ResourceUID.get_id_path(uid) != path
		):
			return "Resource UID conflict: %s (%s)" % [uid_text, path]
		mappings[uid] = path

	var file_error := await _ensure_file(id)
	if not file_error.is_empty():
		return file_error
	# Another dependency may have completed while this group was downloading.
	for uid in mappings:
		if ResourceUID.has_id(uid) and ResourceUID.get_id_path(uid) != mappings[uid]:
			return "Resource UID conflict: %s" % ResourceUID.id_to_text(uid)
	if not ProjectSettings.load_resource_pack(_files[id], false):
		_files.erase(id)
		return "Godot could not mount resource group: %s" % id
	for uid in mappings:
		if not ResourceUID.has_id(uid):
			ResourceUID.add_id(uid, mappings[uid])
	return ""
