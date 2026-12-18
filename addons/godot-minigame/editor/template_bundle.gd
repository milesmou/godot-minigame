@tool
extends RefCounted
## A validated, indivisible Godot JavaScript/WASM engine template.
##
## template.json is the only source of build identity and module versions.
const MANIFEST_FILE := "template.json"
const DYNAMIC_LINKING_FILE := "godot.side.wasm.br"
const SPINE_VERSIONS := ["4.2", "4.3"]
const SCHEMA_VERSION := 1
const BRIDGE_ABI := 1
const PROFILE := "2d_full"
const TARGETS := ["release", "debug"]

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


## Verify individual hashes while streaming the combined hash in contract order.
static func compute_bundle_sha256(
	js_path: String, wasm_path: String, side_wasm_path: String = "",
	artifacts: Dictionary = {},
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
		var digest := HashingContext.new()
		if not artifacts.is_empty() and digest.start(HashingContext.HASH_SHA256) != OK:
			file.close()
			return ""
		var chunk_size := 1024 * 1024
		while file.get_position() < file.get_length():
			var remaining := file.get_length() - file.get_position()
			var chunk := file.get_buffer(mini(chunk_size, remaining))
			if chunk.is_empty():
				file.close()
				return ""
			if ctx.update(chunk) != OK or (not artifacts.is_empty() and digest.update(chunk) != OK):
				file.close()
				return ""
		var err := file.get_error()
		file.close()
		if err != OK and err != ERR_FILE_EOF:
			return ""
		if not artifacts.is_empty() and digest.finish().hex_encode() != normalize_sha256(
			artifacts[path.get_file()].sha256):
			return ""
	return ctx.finish().hex_encode().to_lower()


static func parse_manifest(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	if data.get("schema_version") != SCHEMA_VERSION:
		return {}
	if data.has("revision") and (typeof(data.revision) not in [TYPE_INT, TYPE_FLOAT]
			or data.revision < 0 or data.revision != int(data.revision)):
		return {}
	for key in ["engine", "build", "third_party_modules", "artifacts"]:
		if not data.get(key) is Dictionary:
			return {}
	var engine: Dictionary = data.engine
	if engine.get("name") != "Godot":
		return {}
	for key in ["version", "status", "commit"]:
		if not engine.get(key) is String:
			return {}
	if engine.version.split(".").size() != 3 or engine.status.is_empty():
		return {}
	for part in engine.version.split("."):
		if not part.is_valid_int() or part.begins_with("+") or part.begins_with("-"):
			return {}
	var version := normalize_version(engine.version + "." + engine.status)
	var commit := normalize_commit(engine.commit)
	if version.is_empty() or version != engine.version + "." + engine.status or commit.length() != 40 or engine.commit.length() != 40:
		return {}
	var build: Dictionary = data.build
	if (build.get("platform") != "web" or build.get("minigame") != true
			or build.get("target") not in ["template_release", "template_debug"]
			or build.get("threads_enabled") != false or not build.get("dlink_enabled") is bool
			or not build.get("emscripten_version") is String
			or normalize_emscripten_version(build.emscripten_version).is_empty()):
		return {}
	if not data.get("bundle_sha256") is String or normalize_sha256(data.bundle_sha256).is_empty():
		return {}
	var names := ["godot.js", "godot.wasm.br"]
	if build.dlink_enabled:
		names.append(DYNAMIC_LINKING_FILE)
	if data.artifacts.size() != names.size():
		return {}
	for name in names:
		var entry: Variant = data.artifacts.get(name)
		if not entry is Dictionary or not entry.get("sha256") is String or normalize_sha256(entry.sha256).is_empty():
			return {}
	for module in data.third_party_modules.values():
		if not module is Dictionary or not module.get("version") is String or module.version.strip_edges().is_empty():
			return {}
	return data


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
	bundle.version_path = bundle.root_dir.path_join(MANIFEST_FILE)
	bundle.priority = source_priority

	if not FileAccess.file_exists(bundle.version_path):
		bundle.error = "Missing required %s: %s" % [MANIFEST_FILE, bundle.version_path]
		return bundle

	bundle.manifest = parse_manifest(_read_text(bundle.version_path))
	if bundle.manifest.is_empty():
		bundle.error = "Invalid template.json (expected schema_version 1): " + bundle.version_path
		return bundle
	var engine: Dictionary = bundle.manifest.engine
	bundle.godot_version = engine.version + "." + engine.status
	bundle.godot_commit = normalize_commit(engine.commit)
	bundle.bundle_sha256 = normalize_sha256(bundle.manifest.bundle_sha256)
	bundle.emscripten_version = bundle.manifest.build.emscripten_version
	bundle.dynamic_linking = bundle.manifest.build.dlink_enabled
	if bundle.manifest.third_party_modules.has("spine"):
		bundle.spine_version = bundle.manifest.third_party_modules.spine.version
		if bundle.spine_version not in SPINE_VERSIONS or bundle.dynamic_linking:
			bundle.error = "Expected statically linked Spine 4.2 or 4.3, got " + bundle.spine_version
			return bundle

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
	if dynamic_linking != FileAccess.file_exists(side_wasm_path):
		error = "template.json dlink_enabled does not match godot.side.wasm.br"
		return
	if not dynamic_linking:
		side_wasm_path = ""
	wasm_encoding = "br"
	if not FileAccess.file_exists(javascript_path) or not FileAccess.file_exists(wasm_path):
		error = "Template directory is missing godot.js or godot.wasm.br"
		return

	if verify_hashes and not _verify_artifact_hashes():
		return

	valid = true
	error = ""


func _verify_artifact_hashes() -> bool:
	var actual := compute_bundle_sha256(javascript_path, wasm_path, side_wasm_path, manifest.artifacts)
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
