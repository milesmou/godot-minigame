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
	for file_name in [
		TemplateBundle.VERSION_FILE,
		"godot.js",
		"godot.wasm.br",
	]:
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
) -> String:
	_assert_true(not path.is_empty(), "bundle fixture path must not be empty")
	if path.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(path)
	_write(path.path_join("godot.js"), "var Engine = {};\n")
	_write(path.path_join("godot.wasm.br"), "brotli-fixture\n")
	var sha := TemplateBundle.compute_bundle_sha256(
		path.path_join("godot.js"), path.path_join("godot.wasm.br"))
	var err := TemplateBundle.write_version_file(
		path.path_join(TemplateBundle.VERSION_FILE), version, commit, sha)
	_assert_true(err == OK, "fixture version.txt should be writable")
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

	# Bundled engine directory must validate against its own version.txt.
	var bundled_text := TemplateBundle._read_text(
		Exporter.ENGINE_DIR.path_join(TemplateBundle.VERSION_FILE))
	var bundled_parsed := TemplateBundle.parse_version_file(bundled_text)
	_assert_true(not bundled_parsed.is_empty(), "bundled engine/version.txt must have 3 space-separated values")
	if not bundled_parsed.is_empty():
		var bundled_loaded = TemplateBundle.load_from_directory(
			"bundled",
			Exporter.ENGINE_DIR,
			str(bundled_parsed.version),
			str(bundled_parsed.commit),
		)
		_assert_true(bundled_loaded.valid, "bundled engine/version.txt should validate against bundled engine files")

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
	_write(js_only.path_join("godot.js"), "js")
	_write(js_only.path_join("version.txt"), "4.6.1.stable %s %s\n" % [COMMIT_A, "0".repeat(64)])
	_write(wasm_only.path_join("godot.wasm.br"), "wasm")
	_write(wasm_only.path_join("version.txt"), "4.6.1.stable %s %s\n" % [COMMIT_A, "0".repeat(64)])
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
	_write(
		uppercase_dir.path_join(TemplateBundle.VERSION_FILE),
		"4.6.1.stable %s %s\n" % [COMMIT_A.to_upper(), sha.to_upper()],
	)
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

	# Old single-value version.txt (without commit and sha256) must be rejected.
	var old_version := _root.path_join("old-version")
	DirAccess.make_dir_recursive_absolute(old_version)
	_write(old_version.path_join("godot.js"), "js")
	_write(old_version.path_join("godot.wasm.br"), "wasm")
	_write(old_version.path_join("version.txt"), "4.6.1.stable\n")
	var custom = TemplateBundle.load_from_directory(
		"addon", old_version, "4.6.1.stable", "abcdef123")
	_assert_true(not custom.valid, "version.txt without commit and sha256 must be rejected")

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
				imported_path.path_join(TemplateBundle.VERSION_FILE)),
			"imported template should contain version.txt",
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

	exporter._rm_rf(_root)
	if _failed:
		quit(1)
		return
	print("exporter_template_bundle_test.gd: ok")
	quit(0)
