extends SceneTree

const Addressables = preload("res://addons/godot_addressables/addressables.gd")
const Reference = preload("res://addons/godot_addressables/asset_reference.gd")
const RESOURCE_PATH := "res://addressables_runtime_fixture.tscn"

var _fetches := 0
var _pack_path := ""
var _failures := 0
var _http_fetches := 0
var _remote_catalog: Dictionary
var _remote_bytes: PackedByteArray


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_pack_path = "user://addressables-test-%d.zip" % OS.get_process_id()
	var zip := ZIPPacker.new()
	if (zip.open(_pack_path) != OK or zip.start_file(RESOURCE_PATH.trim_prefix("res://")) != OK
		or zip.write_file('[gd_scene format=3]\n[node name="OptionalLevel" type="Node"]\n'.to_utf8_buffer()) != OK
		or zip.close_file() != OK or zip.close() != OK):
		push_error("Cannot create runtime resource pack")
		quit(1)
		return
	Addressables._catalog = {
		"version": 1,
		"groups": {"levels": {"dependencies": [], "uids": {}, "url": ""}},
		"addresses": {"level/test": {"group": "levels", "path": RESOURCE_PATH, "labels": ["levels"]}},
	}
	Addressables.set_pack_provider(_fetch)
	var reference := Reference.new()
	reference.address = "level/test"

	var failed := Addressables.download_dependencies_async("levels")
	await failed.completed
	_expect(not failed.error.is_empty(), "Download failure must reach the operation")
	var first := Addressables.download_dependencies_async("levels")
	var second := Addressables.download_dependencies_async(reference)
	await first.completed
	if not second.is_done:
		await second.completed
	_expect(first.result == true and second.result == true and _fetches == 2, "Concurrent retry should fetch once")
	_expect(not ResourceLoader.exists(RESOURCE_PATH), "Preload must leave the pack unmounted")

	var size := Addressables.get_download_size_async("levels")
	await size.completed
	_expect(size.result == 0, "Preloaded group must not count toward download size")
	var instance := Addressables.instantiate_async(reference, root)
	await instance.completed
	_expect(instance.error.is_empty() and instance.result is Node and _fetches == 2, "Instantiation must reuse and mount the preloaded pack")
	var child := instance.result as Node
	Addressables.release_instance(instance)
	await process_frame
	_expect(instance.result == null and not is_instance_valid(child), "Release must free the instance and clear the handle")

	var updated := Addressables._catalog.duplicate(true)
	updated.groups.levels.dependencies.append("levels")
	_expect(not Addressables._valid_catalog(updated), "Catalog must reject cyclic groups")
	await _verify_remote_catalog()
	DirAccess.remove_absolute(_pack_path)
	quit(_failures)


func _fetch(_id: String) -> String:
	_fetches += 1
	await process_frame
	return _pack_path if _fetches > 1 else ""


func _verify_remote_catalog() -> void:
	_remote_bytes = FileAccess.get_file_as_bytes(_pack_path)
	var group := {
		"dependencies": [], "uids": {}, "url": "https://cdn.example.test/optional.zip",
		"size": _remote_bytes.size(), "sha256": FileAccess.get_sha256(_pack_path),
	}
	var cache := Addressables._cache_path(group)
	if FileAccess.file_exists(cache):
		DirAccess.remove_absolute(cache)
	Addressables._catalog.catalog_url = "https://cdn.example.test/catalog.json"
	Addressables._catalog.compatibility = "test-profile"
	_remote_catalog = Addressables._catalog.duplicate(true)
	_remote_catalog.groups.optional = group
	_remote_catalog.addresses["level/remote"] = {
		"path": RESOURCE_PATH, "group": "optional", "labels": ["remote_levels"],
	}
	var incompatible := _remote_catalog.duplicate(true)
	incompatible.compatibility = "different-profile"
	_expect(not Addressables._compatible_update(incompatible), "Catalog must reject a different profile")
	Addressables._catalog_check = null
	Addressables.set_http_provider(_fetch_remote)
	var size := Addressables.get_download_size_async("remote_levels")
	await size.completed
	_expect(size.result == _remote_bytes.size() and Addressables.has_address("level/remote"),
		"Remote Catalog must resolve a new label and report its size")

	var invalid := Addressables.download_dependencies_async("remote_levels")
	await invalid.completed
	_expect(not invalid.error.is_empty() and not FileAccess.file_exists(cache),
		"Corrupt downloads must stay out of the cache")
	var retry := Addressables.download_dependencies_async("remote_levels")
	await retry.completed
	_expect(retry.result == true and FileAccess.get_sha256(cache) == group.sha256,
		"Retry must publish the verified pack")
	var cached := Addressables.get_download_size_async("remote_levels")
	await cached.completed
	_expect(cached.result == 0 and _http_fetches == 2, "Cached download must not be requested again")
	DirAccess.remove_absolute(cache)


func _fetch_remote(_url: String, destination: String, _size: int) -> Dictionary:
	await process_frame
	if destination.is_empty():
		return {"body": JSON.stringify(_remote_catalog).to_utf8_buffer()}
	_http_fetches += 1
	var file := FileAccess.open(destination, FileAccess.WRITE)
	if not file:
		return {"error": "Cannot write the fixture pack"}
	var bytes := _remote_bytes.duplicate()
	if _http_fetches == 1:
		bytes[0] ^= 1
	file.store_buffer(bytes)
	file.close()
	return {}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failures += 1
