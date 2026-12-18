@tool
extends RefCounted
## A validated, indivisible Godot JavaScript/WASM engine template.
##
## A template bundle directory contains either three files or the dynamic-link
## four-file form:
## - godot.js
## - godot.wasm.br
## - godot.side.wasm.br (optional)
## - version.txt  ("<godot_version> <godot_commit> <sha256>\n")
##
## The sha256 is the lowercase 64-char SHA-256 of the concatenated bytes of
## godot.js, godot.wasm.br, and godot.side.wasm.br when present.

const VERSION_FILE := "version.txt"
const DYNAMIC_LINKING_FILE := "godot.side.wasm.br"
const SPINE_VERSIONS := ["4.2", "4.3"]
const SCHEMA_VERSION := 1
const BRIDGE_ABI := 1
const PROFILE := "2d_full"
const TARGET := "release"

static var _emscripten_version_regex: RegEx
static var _emscripten_compare_regex: RegEx

var source: String = "none"
var root_dir: String = ""
var version_path: String = ""
var manifest: Dictionary = {}
var godot_version: String = ""
var godot_commit: String = ""
var bundle_sha256: String = ""
var emscripten_version: String = ""
var javascript_path: String = ""
var wasm_path: String = ""
var side_wasm_path: String = ""
var wasm_encoding: String = ""
var dynamic_linking := false
var spine_version := ""
var has_spine: bool:
	get: return not spine_version.is_empty()
var commit_verified := false
var valid := false
var error: String = ""
var priority := 0


static func normalize_version(value: String) -> String:
	var text := value.strip_edges().replace("-", ".")
	var parts := text.split(".", false)
	if parts.size() != 4:
		return ""
	if (
		not parts[0].is_valid_int()
		or not parts[1].is_valid_int()
		or not parts[2].is_valid_int()
	):
		return ""
	var status := str(parts[3])
	if status.is_empty():
		return ""
	for character in status:
		if "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".find(
			str(character)) == -1:
			return ""
	return "%s.%s.%s.%s" % [parts[0], parts[1], parts[2], status]


static func normalize_commit(value: String) -> String:
	var text := value.strip_edges().to_lower()
	if text.begins_with("0x"):
		text = text.substr(2)
	for character in text:
		if "0123456789abcdef".find(str(character)) == -1:
			return ""
	return text if text.length() >= 7 else ""


static func normalize_sha256(value: String) -> String:
	var text := value.strip_edges().to_lower()
	if text.length() != 64:
		return ""
	for character in text:
		if "0123456789abcdef".find(str(character)) == -1:
			return ""
	return text


func _read_spine_version() -> bool:
	var js := FileAccess.get_file_as_string(javascript_path)
	if not js.contains("// spine-godot-minigame"):
		return true
	var marker := RegEx.new()
	marker.compile("(?m)^[ \\t]*// spine-godot-minigame([^\\r\\n]*)")
	for match_result in marker.search_all(js):
		var version := match_result.get_string(1).strip_edges()
		if not SPINE_VERSIONS.has(version):
			error = "Unsupported Spine template version: " + version
			return false
		if has_spine and spine_version != version:
			error = "Conflicting Spine template versions"
			return false
		spine_version = version
	return true


static func normalize_emscripten_version(value: String) -> String:
	if _emscripten_version_regex == null:
		_emscripten_version_regex = RegEx.new()
		if _emscripten_version_regex.compile(
			"^[0-9]+\\.[0-9]+\\.[0-9]+([.-][0-9A-Za-z][0-9A-Za-z.-]*)?$"
		) != OK:
			_emscripten_version_regex = null
			return ""
	return value if _emscripten_version_regex.search(value) != null else ""


static func commits_match(template_commit: String, editor_commit: String) -> bool:
	var template_key := normalize_commit(template_commit)
	var editor_key := normalize_commit(editor_commit)
	if template_key.is_empty() or editor_key.is_empty():
		return false
	if template_key.length() != 40:
		return false
	return template_key.begins_with(editor_key)


static func matches_certified_editor(version: String, commit: String, editor_commit: String) -> bool:
	if commits_match(commit, editor_commit):
		return true
	var catalog := JSON.new()
	if catalog.parse(_read_text("res://addons/godot-minigame/editor/certified_templates.json")) != OK:
		return false
	if not catalog.data is Dictionary:
		return false
	for entry in catalog.data.get("templates", []):
		if entry.get("godotVersion") == version and entry.get("godotCommit") == commit:
			for alias in entry.get("editorCommits", []):
				if commits_match(alias, editor_commit):
					return true
	return false


static func compare_emscripten_versions(left: String, right: String) -> int:
	var left_value := normalize_emscripten_version(left)
	var right_value := normalize_emscripten_version(right)
	if left_value == right_value:
		return 0
	if left_value.is_empty():
		return -1
	if right_value.is_empty():
		return 1
	if _emscripten_compare_regex == null:
		_emscripten_compare_regex = RegEx.new()
		if _emscripten_compare_regex.compile("^([0-9]+)\\.([0-9]+)\\.([0-9]+)(.*)$") != OK:
			_emscripten_compare_regex = null
			return 0
	var left_match := _emscripten_compare_regex.search(left_value)
	var right_match := _emscripten_compare_regex.search(right_value)
	if left_match == null or right_match == null:
		return 1 if left_value > right_value else -1
	for group in range(1, 4):
		var left_number := int(left_match.get_string(group))
		var right_number := int(right_match.get_string(group))
		if left_number != right_number:
			return 1 if left_number > right_number else -1
	var left_suffix := left_match.get_string(4)
	var right_suffix := right_match.get_string(4)
	if left_suffix.is_empty() != right_suffix.is_empty():
		return 1 if left_suffix.is_empty() else -1
	return 1 if left_suffix > right_suffix else -1


## Computes the combined SHA-256 of the bundle files in their contract order.
static func compute_bundle_sha256(
	js_path: String, wasm_path: String, side_wasm_path: String = "",
) -> String:
	if not FileAccess.file_exists(js_path) or not FileAccess.file_exists(wasm_path):
		return ""
	var paths := [js_path, wasm_path]
	if not side_wasm_path.is_empty():
		if not FileAccess.file_exists(side_wasm_path):
			return ""
		paths.append(side_wasm_path)
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	for path in paths:
		var file := FileAccess.open(path, FileAccess.READ)
		if not file:
			return ""
		var chunk_size := 1024 * 1024
		while file.get_position() < file.get_length():
			var remaining := file.get_length() - file.get_position()
			var chunk := file.get_buffer(mini(chunk_size, remaining))
			if chunk.is_empty():
				file.close()
				return ""
			if ctx.update(chunk) != OK:
				file.close()
				return ""
		var err := file.get_error()
		file.close()
		if err != OK and err != ERR_FILE_EOF:
			return ""
	return ctx.finish().hex_encode().to_lower()


## Parses version.txt in the exact three-token space-separated format:
##   <godot_version> <godot_commit> <sha256>
static func parse_version_file(text: String) -> Dictionary:
	var stripped := text.strip_edges()
	if stripped.is_empty() or stripped.find("\n") != -1 or stripped.find("\r") != -1:
		return {}
	var tokens := stripped.split(" ", false)
	if tokens.size() != 3:
		return {}
	var version := normalize_version(tokens[0])
	var commit := normalize_commit(tokens[1])
	var sha256 := normalize_sha256(tokens[2])
	if version.is_empty() or commit.length() != 40 or sha256.is_empty():
		return {}
	return {
		"version": version,
		"commit": commit,
		"sha256": sha256,
	}


static func format_version_file(version: String, commit: String, sha256: String) -> String:
	var normalized_version := normalize_version(version)
	var normalized_commit := normalize_commit(commit)
	var normalized_sha := normalize_sha256(sha256)
	if normalized_version.is_empty() or normalized_commit.length() != 40 or normalized_sha.is_empty():
		return ""
	return "%s %s %s\n" % [normalized_version, normalized_commit, normalized_sha]


static func build_version_file(root: String, version: String, commit: String) -> String:
	var js_path := root.path_join("godot.js")
	var br_path := root.path_join("godot.wasm.br")
	var side_path := root.path_join(DYNAMIC_LINKING_FILE)
	if not FileAccess.file_exists(side_path):
		side_path = ""
	var sha := compute_bundle_sha256(js_path, br_path, side_path)
	if sha.is_empty():
		return ""
	return format_version_file(version, commit, sha)


static func write_version_file(
	path: String, version: String, commit: String, sha256: String,
) -> Error:
	var content := format_version_file(version, commit, sha256)
	if content.is_empty():
		return ERR_INVALID_DATA
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	file.store_string(content)
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return write_error
	var verification := FileAccess.open(path, FileAccess.READ)
	if not verification:
		return ERR_CANT_CREATE
	var size_ok := verification.get_length() == content.to_utf8_buffer().size()
	verification.close()
	return OK if size_ok else ERR_FILE_CORRUPT


static func load_from_directory(
	source_name: String,
	root: String,
	editor_version: String,
	editor_commit: String = "",
	source_priority: int = 0,
	verify_hashes: bool = true,
):
	var bundle := new()
	bundle.source = source_name
	bundle.root_dir = root.simplify_path()
	bundle.version_path = bundle.root_dir.path_join(VERSION_FILE)
	bundle.priority = source_priority

	if not FileAccess.file_exists(bundle.version_path):
		bundle.error = "Missing required %s: %s" % [VERSION_FILE, bundle.version_path]
		return bundle

	var raw_text := _read_text(bundle.version_path)
	var parsed := parse_version_file(raw_text)
	if parsed.is_empty():
		bundle.error = "Invalid %s format (expected '<version> <commit> <sha256>'): %s" % [
			VERSION_FILE, bundle.version_path,
		]
		return bundle

	bundle.godot_version = str(parsed.version)
	bundle.godot_commit = str(parsed.commit)
	bundle.bundle_sha256 = str(parsed.sha256)
	bundle.side_wasm_path = bundle.root_dir.path_join(DYNAMIC_LINKING_FILE)
	bundle.dynamic_linking = FileAccess.file_exists(bundle.side_wasm_path)
	if not bundle.dynamic_linking:
		bundle.side_wasm_path = ""
	bundle.manifest = {
		"schema": SCHEMA_VERSION,
		"godot": {
			"version": bundle.godot_version,
			"commit": bundle.godot_commit,
		},
		"profile": PROFILE,
		"target": TARGET,
		"bridgeAbi": BRIDGE_ABI,
		"sha256": bundle.bundle_sha256,
		"dynamicLinking": bundle.dynamic_linking,
	}

	bundle._validate(editor_version, editor_commit, verify_hashes)
	return bundle


static func select(
	candidates: Array,
	editor_version: String,
	editor_commit: String = "",
):
	var metadata_valid: Array = []
	for candidate_value in candidates:
		if not candidate_value is Dictionary:
			continue
		var candidate: Dictionary = candidate_value
		var bundle = load_from_directory(
			str(candidate.get("source", "unknown")),
			str(candidate.get("root", "")),
			editor_version,
			editor_commit,
			int(candidate.get("priority", 0)),
			false,
		)
		if not bundle.valid:
			continue
		if (
			candidate.has("godot_commit")
			and bundle.godot_commit != str(candidate.godot_commit)
		):
			continue
		metadata_valid.append(bundle)

	metadata_valid.sort_custom(func(a, b) -> bool:
		if int(a.priority) != int(b.priority):
			return int(a.priority) > int(b.priority)
		return str(a.root_dir) < str(b.root_dir)
	)
	for bundle in metadata_valid:
		if bundle._verify_artifact_hashes():
			return bundle
	return null


func describe() -> Dictionary:
	return {
		"source": source,
		"root_dir": root_dir,
		"version_path": version_path,
		"manifest": manifest.duplicate(true),
		"godot_version": godot_version,
		"godot_commit": godot_commit,
		"bundle_sha256": bundle_sha256,
		"emscripten_version": emscripten_version,
		"javascript_path": javascript_path,
		"wasm_path": wasm_path,
		"side_wasm_path": side_wasm_path,
		"wasm_encoding": wasm_encoding,
		"dynamic_linking": dynamic_linking,
		"has_spine": has_spine,
		"spine_version": spine_version,
		"commit_verified": commit_verified,
		"valid": valid,
		"error": error,
		"priority": priority,
	}


func _validate(editor_version: String, editor_commit: String, verify_hashes: bool = true) -> void:
	var expected_version := normalize_version(editor_version)
	if expected_version.is_empty() or godot_version != expected_version:
		error = "Template Godot version %s does not match editor %s" % [godot_version, expected_version]
		return

	var expected_commit := normalize_commit(editor_commit)
	if not matches_certified_editor(godot_version, godot_commit, expected_commit):
		error = "Template Godot commit %s does not match editor %s" % [godot_commit, expected_commit]
		return
	commit_verified = true

	javascript_path = root_dir.path_join("godot.js")
	wasm_path = root_dir.path_join("godot.wasm.br")
	side_wasm_path = root_dir.path_join(DYNAMIC_LINKING_FILE)
	dynamic_linking = FileAccess.file_exists(side_wasm_path)
	if not dynamic_linking:
		side_wasm_path = ""
	wasm_encoding = "br"
	if not FileAccess.file_exists(javascript_path) or not FileAccess.file_exists(wasm_path):
		error = "Template directory is missing godot.js or godot.wasm.br"
		return

	if not _read_spine_version():
		return

	if verify_hashes and not _verify_artifact_hashes():
		return

	valid = true
	error = ""


func _verify_artifact_hashes() -> bool:
	var actual := compute_bundle_sha256(javascript_path, wasm_path, side_wasm_path)
	if actual.is_empty() or actual != bundle_sha256:
		valid = false
		error = "Template bundle SHA-256 mismatch"
		return false
	valid = true
	error = ""
	return true


static func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return ""
	var text := file.get_as_text().strip_edges()
	file.close()
	return text


static func _sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_sha256(path).to_lower()
