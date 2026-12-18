extends SceneTree

const TemplateBundle = preload("res://addons/godot-minigame/editor/template_bundle.gd")
const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")
const COMMIT_A := "abcdef1234567890abcdef1234567890abcdef12"
const COMMIT_B := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

var _failed := false
var _root := OS.get_temp_dir().path_join(
	"godot-mini-game-template-bundle-%d-%d" % [
		OS.get_process_id(), Time.get_ticks_usec(),
	]
)


func _assert_true(value: bool, message: String) -> void:
	if value:
		return
	push_error(message)
	_failed = true


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_error("Cannot write test fixture: %s" % path)
		_failed = true
		return
	file.store_string(text)
	file.close()


func _read_bytes(path: String) -> PackedByteArray:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("Cannot read test fixture: %s" % path)
		_failed = true
		return PackedByteArray()
	var data := file.get_buffer(file.get_length())
	file.close()
	return data


func _pack_bundle(zip_path: String, bundle_root: String) -> void:
	var packer := ZIPPacker.new()
	var err := packer.open(zip_path)
	_assert_true(err == OK, "fixture ZIP should open for writing")
	if err != OK:
		return
	var bundle_files := [
		TemplateBundle.MANIFEST_FILE,
		"godot.js",
		"godot.wasm.br",
	]
	if FileAccess.file_exists(
		bundle_root.path_join(TemplateBundle.DYNAMIC_LINKING_FILE)
	):
		bundle_files.append(TemplateBundle.DYNAMIC_LINKING_FILE)
	for file_name in bundle_files:
		err = packer.start_file(file_name)
		_assert_true(err == OK, "fixture ZIP entry should start: %s" % file_name)
		if err == OK:
			err = packer.write_file(_read_bytes(bundle_root.path_join(file_name)))
			_assert_true(err == OK, "fixture ZIP entry should be writable: %s" % file_name)
			var close_file_err := packer.close_file()
			_assert_true(
				close_file_err == OK,
				"fixture ZIP entry should close: %s" % file_name,
			)
	var close_err := packer.close()
	_assert_true(close_err == OK, "fixture ZIP should close")


func _make_bundle(
	path: String,
	version: String,
	commit: String,
	side_wasm: String = "",
) -> String:
	_assert_true(not path.is_empty(), "bundle fixture path must not be empty")
	if path.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(path)
	_write(path.path_join("godot.js"), "var Engine = {};\n")
	_write(path.path_join("godot.wasm.br"), "brotli-fixture\n")
	var side_path := ""
	if not side_wasm.is_empty():
		side_path = path.path_join(TemplateBundle.DYNAMIC_LINKING_FILE)
		_write(side_path, side_wasm)
	var sha := TemplateBundle.compute_bundle_sha256(
		path.path_join("godot.js"), path.path_join("godot.wasm.br"), side_path)
	var artifacts := {}
	for name in ["godot.js", "godot.wasm.br", TemplateBundle.DYNAMIC_LINKING_FILE]:
		if FileAccess.file_exists(path.path_join(name)):
			artifacts[name] = {"sha256": FileAccess.get_sha256(path.path_join(name))}
	var manifest := {
		"schema_version": 1,
		"engine": {"name": "Godot", "version": version.get_basename(), "status": version.get_extension(), "commit": commit},
		"build": {"platform": "web", "minigame": true, "target": "template_release",
			"threads_enabled": false, "dlink_enabled": not side_path.is_empty(), "emscripten_version": "4.0.11"},
		"third_party_modules": {},
		"artifacts": artifacts,
		"bundle_sha256": sha,
	}
	_write(path.path_join(TemplateBundle.MANIFEST_FILE), JSON.stringify(manifest))
	return sha


func _make_output_fixture(path: String, platform: String) -> void:
	for relative_path in Exporter._required_output_files(platform):
		if relative_path == Exporter.OUTPUT_MANIFEST:
			continue
		var content := "fixture\n"
		if relative_path == "engine/godot.wasm.br":
			content = "brotli-fixture\n"
		elif (
			platform != "tiktok"
			and relative_path in ["engine/game.js", "subpacks/game.js"]
		):
			content = ""
		elif relative_path == "game.json":
			var field := str(Exporter.PLATFORM_CONTRACTS[platform].subpackage_field)
			var game_config := {
				"deviceOrientation": "portrait",
			}
			game_config[field] = [
					{"root": "engine/", "name": "engine"},
					{"root": "subpacks/", "name": "subpacks"},
				]
			content = JSON.stringify(game_config) + "\n"
		elif relative_path == "project.config.json":
			content = JSON.stringify({
				"appid": "test-app",
				"projectname": "fixture",
				"compileType": "game",
			}) + "\n"
		elif relative_path.ends_with(".json"):
			content = "{\"fixture\":true}\n"
		_write(path.path_join(relative_path), content)


func _init() -> void:
	var exporter := Exporter.new()
	DirAccess.make_dir_recursive_absolute(_root)

	for candidate in Exporter._template_candidates():
		_assert_true(not str(candidate.root).begins_with("res://addons/"), "templates must be external")

	var mismatched := _root.path_join("mismatched-bundled")
	var exact_store := _root.path_join("exact-store")
	_make_bundle(mismatched, "4.6.0.stable", COMMIT_A)
	_make_bundle(exact_store, "4.6.1.stable", COMMIT_A)
	var selected = TemplateBundle.select([
		{"source": "bundled", "root": mismatched, "priority": 400},
		{"source": "store", "root": exact_store, "priority": 300},
	], "4.6.1.stable", "abcdef123")
	_assert_true(selected != null, "an exact template candidate should be selected")
	if selected:
		_assert_true(selected.source == "store", "mismatched high-priority bundle must not shadow exact store")
		_assert_true(selected.javascript_path.get_base_dir() == selected.wasm_path.get_base_dir(), "JS and WASM must resolve from one bundle root")

	var js_only := _root.path_join("js-only")
	var wasm_only := _root.path_join("wasm-only")
	DirAccess.make_dir_recursive_absolute(js_only)
	DirAccess.make_dir_recursive_absolute(wasm_only)
	_make_bundle(js_only, "4.6.1.stable", COMMIT_A)
	_make_bundle(wasm_only, "4.6.1.stable", COMMIT_A)
	DirAccess.remove_absolute(js_only.path_join("godot.wasm.br"))
	DirAccess.remove_absolute(wasm_only.path_join("godot.js"))
	selected = TemplateBundle.select([
		{"source": "js", "root": js_only, "priority": 20},
		{"source": "wasm", "root": wasm_only, "priority": 10},
	], "4.6.1.stable", "abcdef123")
	_assert_true(selected == null, "separate JS-only and WASM-only roots must never be mixed")

	var commit_bundle := _root.path_join("commit")
	_make_bundle(commit_bundle, "4.6.1.stable", COMMIT_A)
	var rejected = TemplateBundle.load_from_directory(
		"commit", commit_bundle, "4.6.1.stable", COMMIT_B.substr(0, 9))
	_assert_true(not rejected.valid, "a different editor commit must reject the template")
	var accepted = TemplateBundle.load_from_directory(
		"commit", commit_bundle, "4.6.1.stable", "abcdef123")
	_assert_true(accepted.valid and accepted.commit_verified, "matching commit prefixes should validate")
	var missing_editor_commit = TemplateBundle.load_from_directory(
		"commit", commit_bundle, "4.6.1.stable", "")
	_assert_true(not missing_editor_commit.valid, "an editor without a verifiable commit must be rejected")

	_write(commit_bundle.path_join("godot.js"), "tampered-after-validation\n")
	var copy_err := exporter._obtain_engine_files(
		_root.path_join("tampered-copy"), accepted)
	_assert_true(
		copy_err == ERR_FILE_CORRUPT,
		"engine files changed after bundle validation must be rejected during copy",
	)

	var uppercase_dir := _root.path_join("uppercase-hashes")
	var sha := _make_bundle(uppercase_dir, "4.6.1.stable", COMMIT_A)
	var uppercase_path := uppercase_dir.path_join(TemplateBundle.MANIFEST_FILE)
	var upper := TemplateBundle.parse_manifest(TemplateBundle._read_text(uppercase_path))
	upper.engine.commit = COMMIT_A.to_upper()
	upper.bundle_sha256 = sha.to_upper()
	_write(uppercase_path, JSON.stringify(upper))
	var uppercase_bundle = TemplateBundle.load_from_directory(
		"uppercase", uppercase_dir, "4.6.1.stable", "abcdef123")
	_assert_true(uppercase_bundle.valid, "commit and SHA-256 hex case must not affect bundle validity")
	var uppercase_output := _root.path_join("uppercase-output")
	_make_output_fixture(uppercase_output, "douyin")
	var output_manifest_err := exporter._write_output_manifest(
		uppercase_output, "douyin", "portrait", uppercase_bundle)
	_assert_true(
		output_manifest_err == OK,
		"uppercase source hashes must not make output manifest generation fail",
	)
	_assert_true(
		exporter._validate_output_manifest(uppercase_output, "douyin") == OK,
		"a generated output manifest should validate its complete template identity",
	)
	var output_manifest := exporter._read_json_dictionary(
		uppercase_output.path_join(Exporter.OUTPUT_MANIFEST))
	var output_template: Dictionary = output_manifest.get("template", {})
	_assert_true(
		str(output_template.get("sha256", "")) == sha,
		"output provenance should record the bundle SHA-256",
	)
	_assert_true(
		int(output_template.get("bridge_abi", 0)) == TemplateBundle.BRIDGE_ABI,
		"output provenance should record the bridge ABI",
	)
	output_template.sha256 = "not-a-sha"
	output_manifest.template = output_template
	_write(
		uppercase_output.path_join(Exporter.OUTPUT_MANIFEST),
		JSON.stringify(output_manifest) + "\n",
	)
	_assert_true(
		exporter._validate_output_manifest(uppercase_output, "douyin") == ERR_INVALID_DATA,
		"output validation should reject an invalid bundle SHA-256",
	)

	# Even a valid legacy bundle must be rejected.
	var old_version := _root.path_join("old-version")
	DirAccess.make_dir_recursive_absolute(old_version)
	_write(old_version.path_join("godot.js"), "// spine-godot-minigame 4.3")
	_write(old_version.path_join("godot.wasm.br"), "wasm")
	var old_sha := TemplateBundle.compute_bundle_sha256(
		old_version.path_join("godot.js"), old_version.path_join("godot.wasm.br"))
	_write(old_version.path_join("version.txt"), "4.6.1.stable %s %s\n" % [COMMIT_A, old_sha])
	var custom = TemplateBundle.load_from_directory(
		"addon", old_version, "4.6.1.stable", "abcdef123")
	_assert_true(not custom.valid, "legacy version.txt and JS markers must be rejected")

	# Import two bundles with different commits into the isolated store.
	var store_root := _root.path_join("isolated-store/v1")
	var import_version := "4.6.1.stable"
	var import_paths: Array[String] = []
	for commit_id in [COMMIT_A, COMMIT_B]:
		var source_dir := _root.path_join("import-source-" + commit_id.substr(0, 8))
		_make_bundle(source_dir, import_version, commit_id)
		var zip_path := _root.path_join("template-%s.zip" % commit_id.substr(0, 8))
		_pack_bundle(zip_path, source_dir)
		var import_err := exporter._import_template_zip_to_store(
			zip_path, store_root)
		_assert_true(import_err == OK, "valid 3-file template ZIP should import")
		var imported_path := Exporter._template_store_destination(
			store_root, import_version, commit_id)
		import_paths.append(imported_path)
		_assert_true(
			FileAccess.file_exists(
				imported_path.path_join(TemplateBundle.MANIFEST_FILE)),
			"imported template should contain template.json",
		)
	_assert_true(
		import_paths.size() == 2 and import_paths[0] != import_paths[1],
		"different commits must never collide in the store",
	)

	var store_candidates := Exporter._versioned_store_candidates(
		store_root.path_join(import_version))
	_assert_true(
		store_candidates.size() == 2,
		"resolver should discover both commit-specific store entries",
	)
	var resolved_store = TemplateBundle.select(
		store_candidates, import_version, COMMIT_A.substr(0, 10))
	_assert_true(
		resolved_store != null
		and resolved_store.valid
		and resolved_store.godot_commit == COMMIT_A,
		"resolver should select the matching commit bundle",
	)

	# Four-file dlink bundles: the hash covers JS, main WASM, then side WASM,
	# and template.json declares the side artifact.
	var dlink_dir := _root.path_join("dlink-bundle")
	var dlink_sha := _make_bundle(
		dlink_dir, "4.7.2.stable", COMMIT_A, "side-brotli-fixture\n")
	var main_sha := TemplateBundle.compute_bundle_sha256(
		dlink_dir.path_join("godot.js"),
		dlink_dir.path_join("godot.wasm.br"),
	)
	_assert_true(
		dlink_sha != main_sha,
		"the dlink bundle hash must cover godot.side.wasm.br",
	)
	var dlink_bundle = TemplateBundle.load_from_directory(
		"dlink", dlink_dir, "4.7.2.stable", "abcdef123")
	_assert_true(
		dlink_bundle.valid
		and dlink_bundle.dynamic_linking
		and dlink_bundle.side_wasm_path.ends_with(
			TemplateBundle.DYNAMIC_LINKING_FILE),
		"four-file dlink bundle should validate and expose the side module",
	)
	_assert_true(dlink_bundle.manifest.artifacts.size() == 3, "dlink manifest must hash all three files")
	_write(dlink_dir.path_join(TemplateBundle.DYNAMIC_LINKING_FILE), "tampered\n")
	var tampered_dlink = TemplateBundle.load_from_directory(
		"dlink", dlink_dir, "4.7.2.stable", "abcdef123")
	_assert_true(
		not tampered_dlink.valid,
		"tampered side WASM must reject the dlink bundle",
	)
	_write(
		dlink_dir.path_join(TemplateBundle.DYNAMIC_LINKING_FILE),
		"side-brotli-fixture\n",
	)

	var side_without_hash := _root.path_join("side-without-hash")
	_make_bundle(side_without_hash, "4.7.2.stable", COMMIT_A)
	_write(
		side_without_hash.path_join(TemplateBundle.DYNAMIC_LINKING_FILE),
		"side-brotli-fixture\n",
	)
	var stale_dlink = TemplateBundle.load_from_directory(
		"stale", side_without_hash, "4.7.2.stable", "abcdef123")
	_assert_true(
		not stale_dlink.valid,
		"a side module missing from the template.json hashes must be rejected",
	)

	var dlink_zip := _root.path_join("template-dlink.zip")
	_pack_bundle(dlink_zip, dlink_dir)
	var dlink_store := _root.path_join("isolated-store/v1")
	var dlink_import_err := exporter._import_template_zip_to_store(
		dlink_zip, dlink_store)
	_assert_true(dlink_import_err == OK, "valid 4-file dlink ZIP should import")
	var dlink_imported := Exporter._template_store_destination(
		dlink_store, "4.7.2.stable", COMMIT_A)
	_assert_true(
		FileAccess.file_exists(
			dlink_imported.path_join(TemplateBundle.DYNAMIC_LINKING_FILE)),
		"imported dlink template should contain godot.side.wasm.br",
	)
	var imported_dlink = TemplateBundle.load_from_directory(
		"store", dlink_imported, "4.7.2.stable", "abcdef123")
	_assert_true(
		imported_dlink.valid and imported_dlink.dynamic_linking,
		"imported dlink template should keep validating its four-file hash",
	)

	var spine_dir := _root.path_join("spine-bundle")
	_make_bundle(spine_dir, "4.7.2.stable", COMMIT_A)
	var manifest_path := spine_dir.path_join(TemplateBundle.MANIFEST_FILE)
	var fixture := TemplateBundle.parse_manifest(TemplateBundle._read_text(manifest_path))
	for key in ["engine", "build", "artifacts", "third_party_modules", "bundle_sha256", "schema_version"]:
		var incomplete := fixture.duplicate(true)
		incomplete.erase(key)
		_assert_true(TemplateBundle.parse_manifest(JSON.stringify(incomplete)).is_empty(), "require " + key)
	var damaged := fixture.duplicate(true)
	damaged.artifacts["godot.js"].sha256 = "0".repeat(64)
	_write(manifest_path, JSON.stringify(damaged))
	_assert_true(not TemplateBundle.load_from_directory(
		"bad", spine_dir, "4.7.2.stable", COMMIT_A).valid, "reject individual hash mismatch")
	for version in ["4.2", "4.3", "3.8", "4.30", ""]:
		fixture.third_party_modules = {"spine": {"version": version}, "future": {"version": "1.0"}}
		_write(manifest_path, JSON.stringify(fixture))
		var spine_bundle = TemplateBundle.load_from_directory(
			"spine", spine_dir, "4.7.2.stable", "abcdef123")
		if version in ["4.2", "4.3"]:
			_assert_true(spine_bundle.valid and spine_bundle.has_spine and spine_bundle.spine_version == version,
				"read exact runtime from template: " + version)
		else:
			_assert_true(not spine_bundle.valid, "reject unsupported runtime versions")
	_assert_true(
		not imported_dlink.has_spine,
		"regular templates must keep Spine handling disabled",
	)

	exporter._rm_rf(_root)
	if _failed:
		quit(1)
		return
	print("exporter_template_bundle_test.gd: ok")
	quit(0)
