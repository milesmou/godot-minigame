@tool
extends RefCounted
## Core export logic. Nothing in the destination is replaced until a complete
## export has passed validation in a sibling staging directory.

const ADDON_ROOT := "res://addons/godot-minigame/"
const EDITOR_ROOT := ADDON_ROOT + "editor/"
const TEMPLATES  := EDITOR_ROOT + "templates/"
const DEFAULT_GAME_LOGO := TEMPLATES + "common/images/logo.png"
const MINIGAME_PACK_ARG := "--godot-mini-game-pack"
const OMIT_BOOT_SPLASH_ARG := "--godot-mini-game-omit-boot-splash"
const SPINE_EXTENSION := "res://bin/spine_godot_extension.gdextension"
const SPINE_LICENSES := {
	"4.2": "res://addons/godot-minigame/editor/SPINE_LICENSE_4.2.txt",
	"4.3": "res://addons/godot-minigame/editor/SPINE_LICENSE.txt",
}
const SPINE_PACK_ARG := "--godot-mini-game-spine="
const SPINE_EXPORT_META := "godot_minigame_spine_template"
const DLINK_CALLBACKS_FILE := "engine/godot.dlink.callbacks.wasm"
const DLINK_METADATA_BEGIN := "/* godot-minigame-dlink-begin */"
const DLINK_METADATA_MARKER := "/* godot-minigame-dlink-meta "
const DLINK_METADATA_END := "/* godot-minigame-dlink-end */"
const WEB_GDEXTENSION_LIBRARY_KEYS: PackedStringArray = [
	"web.template_release.wasm32.nothreads",
	"web.release.wasm32.nothreads",
	"web.wasm32.nothreads",
	"web.template_release.wasm32",
	"web.release.wasm32",
	"web.wasm32",
	"web.template_debug.wasm32.nothreads",
	"web.debug.wasm32.nothreads",
	"web.template_debug.wasm32",
	"web.web",
	"web",
]
const TemplateBundle = preload("res://addons/godot-minigame/editor/template_bundle.gd")
const OutputGuard = preload("res://addons/godot-minigame/editor/output_guard.gd")
const ProjectBuildStorage = preload("res://addons/godot-minigame/editor/project_build_storage.gd")
const OUTPUT_MANIFEST: String = OutputGuard.OWNERSHIP_FILE
const PUBLISH_JOURNAL := "journal.json"
const PUBLISH_JOURNAL_SCHEMA_VERSION := 1
const DEFAULT_CACHE_MAX_MB := 64
const MIN_CACHE_MAX_MB := 1
const MAX_CACHE_MAX_MB := 4096

const SUPPORTED_PLATFORMS: PackedStringArray = ["wechat", "douyin", "tiktok"]
const SUPPORTED_ORIENTATIONS: PackedStringArray = ["portrait", "landscape"]
const PLATFORM_CONTRACTS := {
	"wechat": {
		"display_name": "微信小游戏",
		"runtime_type": "native",
		"api_namespace": "wx",
		"subpackage_field": "subpackages",
		"requires_private_config": true,
		"forbids_javascript_eval": false,
	},
	"douyin": {
		"display_name": "抖音小游戏",
		"runtime_type": "native",
		"api_namespace": "tt",
		"subpackage_field": "subPackages",
		"requires_private_config": false,
		"forbids_javascript_eval": false,
	},
	"tiktok": {
		"display_name": "TikTok Mini Game",
		"runtime_type": "native",
		"api_namespace": "TTMinis.game",
		"subpackage_field": "subpackages",
		"requires_private_config": false,
		"forbids_javascript_eval": true,
	},
}
const COMMON_TEMPLATE_MAPPINGS := {
	"adapter.js": "adapter.js",
	"audio/demo-tone.wav": "audio/demo-tone.wav",
	"fetch.js": "fetch.js",
	"js/libs/sdk.js": "js/libs/sdk.js",
	"js/cache_config.js": "js/cache_config.js",
	"js/image_loader.js": "js/image_loader.js",
	"js/idbfs_storage.js": "js/idbfs_storage.js",
	"js/loader.js": "js/loader.js",
	"js/platform_provider.js": "js/platform_provider.js",
	"js/worker/position_reporting.js": "js/worker/position_reporting.js",
}

## File / directory names this exporter owns inside the user's output dir.
## The staged export uses these names. Publication replaces the entire output.
const MANAGED_FILES: PackedStringArray = [
	"adapter.js", "fetch.js", "game.js", "game.json",
	"project.config.json", "project.private.config.json",
	OutputGuard.PROJECT_IGNORE_FILE,
	OUTPUT_MANIFEST,
]
const MANAGED_DIRS: PackedStringArray = ["audio", "engine", "images", "js", "subpacks"]

var log_callback: Callable
var template_mode := "auto"
var game_logo_path := ""
var show_game_logo := true
## Maximum size, in MiB, of LRU-evictable files in the mini-game IDBFS cache.
var cache_max_mb: int = DEFAULT_CACHE_MAX_MB
## Upper bound for the separate Godot resource-pack process, in seconds.
var pack_timeout_seconds: float = 600.0
var pack_log_directory := "user://godot-mini-game-export-logs"
var last_pack_log_path := ""
## Optional project root override used when scanning .gdextension libraries
## for dynamic-link exports. Defaults to the active res:// project root.
var gdextension_project_root := ""
var _export_in_progress := false
var _temporary_template_dir := ""
var _cleanup_lock := ""
var _cleanup_output := ""
var _pack_in_progress := false
var _active_pack_pid := -1
var _cancel_requested := false
var _pack_stop_result: Error = OK
var _preserve_failed_stage := false
var _publish_recovery_required := false
var _staged_artifacts: Dictionary = {}
var _dlink_extension_files: PackedStringArray = PackedStringArray()
var _dlink_extension_libs: PackedStringArray = PackedStringArray()
static var _eval_import_regex: RegEx


func cancel_export() -> void:
	# Only the process started by this exporter instance can be cancelled.
	if _active_pack_pid > 0:
		_cancel_requested = true
		# Dock teardown may be the last frame; stopping cannot rely on the
		# SceneTree timer resuming after the editor/plugin has been closed.
		_pack_stop_result = _stop_pack_process(ERR_SKIP)


# ─── Template store ────────────────────────────────────────────────

static func get_godot_version_key() -> String:
	return _editor_version_string()


static func get_godot_legacy_version_key() -> String:
	var v := Engine.get_version_info()
	return "%d.%d" % [v.major, v.minor]


static func get_template_store_dir() -> String:
	return _template_store_root_dir().path_join(get_godot_version_key())


static func _template_store_root_dir() -> String:
	return OS.get_config_dir().path_join("godot-minigame/templates/v1")


static func _template_store_destination(
	store_root: String,
	version: String,
	commit: String,
) -> String:
	var version_key := TemplateBundle.normalize_version(version)
	var commit_key := TemplateBundle.normalize_commit(commit)
	if (
		store_root.is_empty()
		or version_key.is_empty()
		or commit_key.length() != 40
	):
		return ""
	return store_root.simplify_path().path_join(version_key).path_join(commit_key)


static func get_template_store_dirs() -> PackedStringArray:
	var dirs := PackedStringArray()
	for candidate in _versioned_store_candidates():
		dirs.append(str(candidate.root))
	for legacy in _legacy_template_store_dirs():
		if not dirs.has(legacy):
			dirs.append(legacy)
	return dirs


static func _versioned_store_candidates(version_root_override: String = "") -> Array:
	var candidates: Array = []
	var version_root := (
		get_template_store_dir()
		if version_root_override.is_empty()
		else version_root_override.simplify_path()
	)
	if not DirAccess.dir_exists_absolute(version_root):
		return candidates
	for commit_dir in DirAccess.get_directories_at(version_root):
		var normalized_commit := TemplateBundle.normalize_commit(commit_dir)
		if normalized_commit.length() != 40 or commit_dir != normalized_commit:
			continue
		var commit_root := version_root.path_join(commit_dir)
		candidates.append({
			"source": "store",
			"root": commit_root,
			"priority": 1000001,
			"godot_commit": normalized_commit,
		})
	return candidates


static func _legacy_template_store_dirs() -> PackedStringArray:
	var root := OS.get_config_dir().path_join("godot-minigame/templates")
	var dirs := PackedStringArray([root.path_join(get_godot_version_key())])
	var major_minor := root.path_join(get_godot_legacy_version_key())
	if major_minor != dirs[0]:
		dirs.append(major_minor)
	return dirs


static func spine_dependency_error(spine_version: String) -> String:
	if not spine_version.is_empty():
		if not SPINE_LICENSES.has(spine_version) or not _is_nonempty_file(SPINE_LICENSES[spine_version]):
			return "缺少 Spine 许可证文件，请重新安装 godot-minigame 插件。"
		if not GDExtensionManager.is_extension_loaded(SPINE_EXTENSION) or not ClassDB.class_exists("SpineSprite"):
			return "请安装与编辑器匹配的官方 spine-godot %s 扩展到 res://bin/，重启编辑器后再导出。" % spine_version
	return ""


static func get_template_status(mode: String = "auto") -> Dictionary:
	var editor_version := get_godot_version_key()
	var editor_commit := _editor_commit_string()
	var result := {
		"source": "none",
		"has_js": false,
		"has_wasm": false,
		"has_side_wasm": false,
		"dynamic_linking": false,
		"has_spine": false,
		"spine_version": "",
		"third_party_modules": {},
		"bundle_sha256": "",
		"ready": false,
		"editor_version": editor_version,
		"editor_commit": editor_commit,
		"template_version": "",
		"template_commit": "",
		"emscripten_version": "",
		"bridge_abi": 0,
		"profile": "",
		"target": "",
		"template_revision": 0,
		"version_match": false,
		"commit_verified": false,
		"error": "No compatible engine template bundle was found",
	}

	var bundle = _select_template_bundle(
		_template_candidates(mode), editor_version, editor_commit)
	if bundle:
		result.source = bundle.source
		result.has_js = true
		result.has_wasm = true
		result.has_side_wasm = bundle.dynamic_linking
		result.dynamic_linking = bundle.dynamic_linking
		result.has_spine = bundle.has_spine
		result.spine_version = bundle.spine_version
		result.third_party_modules = bundle.manifest.third_party_modules.duplicate(true)
		result.ready = true
		result.template_version = bundle.godot_version
		result.template_directory = bundle.root_dir
		result.template_commit = bundle.godot_commit
		result.bundle_sha256 = bundle.bundle_sha256
		result.emscripten_version = bundle.emscripten_version
		result.bridge_abi = TemplateBundle.BRIDGE_ABI
		result.profile = TemplateBundle.PROFILE
		result.target = str(bundle.manifest.build.target).trim_prefix("template_")
		result.template_revision = int(bundle.manifest.get("revision", 0))
		var disabled_modules: Variant = bundle.manifest.get("disabledModules")
		if disabled_modules is Array:
			result.disabled_modules = disabled_modules
		var disabled_features: Variant = bundle.manifest.get("disabledFeatures")
		if disabled_features is Array:
			result.disabled_features = disabled_features
		result.version_match = bundle.godot_version == editor_version
		result.commit_verified = bundle.commit_verified
		result.error = ""
		return result

	return result


static func _template_candidates(mode: String = "auto") -> Array:
	if mode == "upstream":
		return _project_upstream_candidates()
	var compiled := {
		"source": "compiled",
		"root": _compiled_template_dir(),
		"priority": 2000000002,
	}
	var legacy_compiled := {
		"source": "compiled",
		"root": _compiled_template_dir(_legacy_compiled_template_store()),
		"priority": 2000000001,
	}
	if mode == "compiled":
		return [compiled, legacy_compiled]
	if mode == "external":
		return [
			{"source": "external", "root": _editor_template_dir(_external_template_store()), "priority": 2000000003},
			compiled,
		]
	var candidates := _project_upstream_candidates()
	candidates.append_array(_shared_template_candidates())
	return candidates


static func _project_upstream_candidates() -> Array:
	var store := _upstream_template_store()
	var candidates := _versioned_store_candidates(store.path_join("v1").path_join(get_godot_version_key()))
	candidates.append({"source": "store", "root": _editor_template_dir(store), "priority": 2000000})
	return candidates


static func _shared_template_candidates() -> Array:
	var candidates := _versioned_store_candidates()
	var legacy_priority := 400000
	for legacy in _legacy_template_store_dirs():
		candidates.append({
			"source": "store_legacy",
			"root": legacy,
			"priority": legacy_priority,
		})
		legacy_priority -= 1
	return candidates


static func _select_template_bundle(
	candidates: Array,
	editor_version: String,
	editor_commit: String = "",
):
	return TemplateBundle.select(candidates, editor_version, editor_commit)


## Imports a mini-game compatible engine template zip into the per-version
## template store. The destination directory is keyed by the ZIP's *own*
## required template.json, so users can install a 4.6 template from a 4.3
## editor without it being misfiled under `templates/4.3/`.
func import_template_zip(zip_path: String) -> Error:
	return _import_project_template(zip_path, _upstream_template_store().path_join("v1"), false)


static func _compiled_template_store() -> String:
	return ProjectSettings.globalize_path(ProjectBuildStorage.TEMPLATE_STORE)


static func _external_template_store() -> String:
	return ProjectSettings.globalize_path(ProjectBuildStorage.EXTERNAL_TEMPLATE_STORE)


static func _upstream_template_store() -> String:
	return ProjectSettings.globalize_path(ProjectBuildStorage.UPSTREAM_TEMPLATE_STORE)


static func _legacy_compiled_template_store() -> String:
	var project_id := ProjectSettings.globalize_path("res://").sha256_text()
	return OS.get_config_dir().path_join("godot-minigame/compiled").path_join(project_id)


static func _compiled_template_dir(store: String = "") -> String:
	var root := _compiled_template_store() if store.is_empty() else store
	return _editor_template_dir(root)


static func _editor_template_dir(store: String) -> String:
	return store.path_join(get_godot_version_key()).path_join(_editor_commit_string())


func import_external_template(zip_path: String) -> Error:
	return _import_project_template(zip_path, _external_template_store())


func import_upstream_template(zip_path: String) -> Error:
	return _import_project_template(zip_path, _upstream_template_store())


func import_compiled_template(zip_path: String) -> Error:
	return _import_project_template(zip_path, _compiled_template_store())


func _import_project_template(
	zip_path: String, store: String, require_current_editor: bool = true,
) -> Error:
	var parent_err := ProjectBuildStorage.ensure_directory()
	if parent_err != OK:
		return parent_err
	parent_err = DirAccess.make_dir_recursive_absolute(store.get_base_dir())
	if parent_err != OK:
		return parent_err
	var lock := _output_lock_path(store)
	var lock_err := _acquire_output_lock(lock)
	if lock_err != OK:
		return lock_err
	var result := _import_template_zip_to_store(zip_path, store, require_current_editor)
	_release_output_lock(lock)
	return result


func migrate_compiled_template() -> Error:
	return _migrate_project_template(
		_compiled_template_dir(_legacy_compiled_template_store()), _compiled_template_store())


func migrate_upstream_template() -> Error:
	var store := _upstream_template_store()
	if DirAccess.dir_exists_absolute(_editor_template_dir(store)):
		return ProjectBuildStorage.ensure_directory()
	var legacy = _select_template_bundle(
		_shared_template_candidates(), get_godot_version_key(), _editor_commit_string())
	if not legacy:
		return OK
	return _migrate_project_template(legacy.root_dir, store)


func _migrate_project_template(legacy: String, store: String) -> Error:
	var target := _editor_template_dir(store)
	if DirAccess.dir_exists_absolute(target):
		return ProjectBuildStorage.ensure_directory()
	if not DirAccess.dir_exists_absolute(legacy):
		return OK
	var err := ProjectBuildStorage.ensure_directory()
	if err != OK:
		return err
	var lock := _output_lock_path(store)
	err = _acquire_output_lock(lock)
	if err != OK:
		return err
	if not DirAccess.dir_exists_absolute(target):
		var staging := _make_sibling_temp_path(target, "template-migration")
		err = DirAccess.make_dir_recursive_absolute(staging)
		if err == OK:
			var template_files := [
				"godot.js",
				"godot.wasm.br",
				TemplateBundle.DYNAMIC_LINKING_FILE,
				TemplateBundle.MANIFEST_FILE,
			]
			if not FileAccess.file_exists(
				legacy.path_join(TemplateBundle.DYNAMIC_LINKING_FILE)
			):
				template_files.erase(TemplateBundle.DYNAMIC_LINKING_FILE)
			for filename in template_files:
				err = DirAccess.copy_absolute(legacy.path_join(filename), staging.path_join(filename))
				if err != OK:
					break
		if err == OK:
			var bundle = TemplateBundle.load_from_directory(
				"migration", staging, get_godot_version_key(), _editor_commit_string())
			if not bundle.valid:
				err = ERR_INVALID_DATA
		if err == OK:
			err = _replace_directory_transaction(staging, target)
		if err != OK and DirAccess.dir_exists_absolute(staging):
			_rm_rf(staging)
	_release_output_lock(lock)
	return err


## The explicit store root keeps import transaction tests isolated from the
## user's real Godot configuration directory.
func _import_template_zip_to_store(
	zip_path: String, store_root: String, require_current_editor: bool = false,
) -> Error:
	if store_root.is_empty():
		return ERR_INVALID_PARAMETER
	var reader := ZIPReader.new()
	if reader.open(zip_path) != OK:
		_log("[color=red]无法打开 ZIP: %s[/color]" % zip_path)
		return ERR_CANT_OPEN

	var archive_files := reader.get_files()
	var version_entry := ""
	for entry in archive_files:
		if entry.get_file() == TemplateBundle.MANIFEST_FILE:
			version_entry = entry
			break
	if version_entry.is_empty():
		reader.close()
		_log("[color=red]模板 ZIP 必须包含 template.json[/color]")
		return ERR_INVALID_DATA

	var version_text := reader.read_file(version_entry).get_string_from_utf8()
	var parsed_version := TemplateBundle.parse_manifest(version_text)
	if parsed_version.is_empty():
		reader.close()
		_log("[color=red]ZIP 中的 template.json 格式无效（需要 schema_version 1）[/color]")
		return ERR_INVALID_DATA

	var zip_version: String = parsed_version.engine.version + "." + parsed_version.engine.status
	var zip_commit := TemplateBundle.normalize_commit(parsed_version.engine.commit)

	var archive_root := version_entry.get_base_dir()
	archive_root = "" if archive_root == "." else archive_root
	var found_js := "godot.js" if archive_root.is_empty() else archive_root.path_join("godot.js")
	var found_wasm_br := "godot.wasm.br" if archive_root.is_empty() else archive_root.path_join("godot.wasm.br")
	var found_side_wasm_br := "" if archive_root.is_empty() else archive_root.path_join(TemplateBundle.DYNAMIC_LINKING_FILE)
	if archive_root.is_empty():
		found_side_wasm_br = TemplateBundle.DYNAMIC_LINKING_FILE
	if not archive_files.has(found_js) or not archive_files.has(found_wasm_br):
		reader.close()
		_log("[color=red]template.json 同目录缺少 godot.js 或 godot.wasm.br[/color]")
		return ERR_FILE_NOT_FOUND
	if not archive_files.has(found_side_wasm_br):
		found_side_wasm_br = ""

	var version_key := _version_key_from_string(zip_version)
	var editor_key := get_godot_version_key()
	if version_key.is_empty():
		reader.close()
		_log("[color=red]模板未声明有效的精确 Godot 版本[/color]")
		return ERR_INVALID_DATA
	if version_key != editor_key:
		if require_current_editor:
			reader.close()
			_log("[color=red]模板版本 %s 与当前编辑器 %s 不匹配。[/color]" % [version_key, editor_key])
			return ERR_INVALID_DATA
		_log("  [color=yellow]⚠ ZIP 版本 (%s) 与当前编辑器 (%s) 不匹配 — 按 ZIP 版本归档，需要切换编辑器版本才能使用[/color]" % [version_key, editor_key])

	var store_dir := _template_store_destination(store_root, version_key, zip_commit)
	if store_dir.is_empty():
		reader.close()
		return ERR_INVALID_DATA
	if require_current_editor:
		store_dir = _editor_template_dir(store_root)
	var global_store := ProjectSettings.globalize_path(store_dir) if store_dir.begins_with("res://") else store_dir
	var staging_dir := _make_sibling_temp_path(global_store, "template-import")
	if DirAccess.dir_exists_absolute(staging_dir):
		_rm_rf(staging_dir)
	var mkdir_err := DirAccess.make_dir_recursive_absolute(staging_dir)
	if mkdir_err != OK:
		reader.close()
		_log("[color=red]无法创建模板暂存目录[/color]")
		return mkdir_err

	var js_data := reader.read_file(found_js)
	var js_path := staging_dir.path_join("godot.js")
	var write_err := _write_buffer(js_path, js_data)
	if write_err != OK or js_data.is_empty():
		reader.close()
		_rm_rf(staging_dir)
		_log("[color=red]无法提取有效的 godot.js[/color]")
		return ERR_CANT_CREATE if write_err == OK else write_err
	_log("  提取 godot.js (%d bytes)" % js_data.size())

	var br_data := reader.read_file(found_wasm_br)
	write_err = _write_buffer(staging_dir.path_join("godot.wasm.br"), br_data)
	if write_err != OK or br_data.is_empty():
		reader.close()
		_rm_rf(staging_dir)
		_log("[color=red]无法提取有效的 godot.wasm.br[/color]")
		return ERR_CANT_CREATE if write_err == OK else write_err
	_log("  提取 godot.wasm.br (%.1f MB)" % [br_data.size() / 1048576.0])

	if not found_side_wasm_br.is_empty():
		var side_data := reader.read_file(found_side_wasm_br)
		write_err = _write_buffer(
			staging_dir.path_join(TemplateBundle.DYNAMIC_LINKING_FILE), side_data)
		if write_err != OK or side_data.is_empty():
			reader.close()
			_rm_rf(staging_dir)
			_log("[color=red]无法提取有效的 godot.side.wasm.br[/color]")
			return ERR_CANT_CREATE if write_err == OK else write_err
		_log("  提取 godot.side.wasm.br (%.1f MB)" % [
			side_data.size() / 1048576.0,
		])

	reader.close()

	write_err = _write_buffer(staging_dir.path_join(TemplateBundle.MANIFEST_FILE), version_text.to_utf8_buffer())
	if write_err != OK:
		_rm_rf(staging_dir)
		_log("[color=red]无法写入 template.json[/color]")
		return write_err

	var imported_bundle = TemplateBundle.load_from_directory(
		"import", staging_dir,
		editor_key if require_current_editor else version_key,
		_editor_commit_string() if require_current_editor else zip_commit)
	if not imported_bundle.valid:
		_rm_rf(staging_dir)
		_log("[color=red]模板完整性校验失败: %s[/color]" % imported_bundle.error)
		return ERR_INVALID_DATA

	var publish_err := _replace_directory_transaction(staging_dir, global_store)
	if publish_err != OK:
		_rm_rf(staging_dir)
		_log("[color=red]无法发布模板: %s[/color]" % error_string(publish_err))
		return publish_err
	_log("[color=green]模板已导入到: %s[/color]" % global_store)
	return OK


## Extracts a normalized version key from strings like "4.6.1-stable" or "4.6.1.stable".
static func _version_key_from_string(s: String) -> String:
	return TemplateBundle.normalize_version(s)


static func _editor_version_string() -> String:
	var v := Engine.get_version_info()
	return "%d.%d.%d.%s" % [v.major, v.minor, v.patch, v.status]


static func _editor_commit_string() -> String:
	var version_info := Engine.get_version_info()
	return str(version_info.get("hash", ""))


# ─── Public entry point ────────────────────────────────────────────

func export_mini_game(
	platform: String,
	appid: String,
	orientation: String,
	preset_name: String,
	output_dir: String,
) -> Error:
	if _export_in_progress or _pack_in_progress:
		return ERR_BUSY
	_export_in_progress = true
	var result := await _export_mini_game_impl(
		platform, appid, orientation, preset_name, output_dir)
	result = _finish_cleanup(result)
	_export_in_progress = false
	return result


## Synchronous export entry point used by native EditorExportPlatformExtension
## presets, where Godot's own save_pack() produces engine/godot.bin in-process.
func export_mini_game_with_pack(
	platform: String,
	appid: String,
	orientation: String,
	output_dir: String,
	export_pck_callback: Callable,
	custom_template_path: String = "",
) -> Error:
	if _export_in_progress or _pack_in_progress:
		return ERR_BUSY
	if not export_pck_callback.is_valid():
		return ERR_INVALID_PARAMETER
	_export_in_progress = true
	var result := _export_mini_game_with_pack_impl(
		platform, appid, orientation, output_dir, export_pck_callback, custom_template_path)
	result = _finish_cleanup(result)
	_export_in_progress = false
	return result


static func resolve_game_logo_path(logo_path: String) -> String:
	var trimmed := logo_path.strip_edges()
	if trimmed.is_empty() or trimmed == DEFAULT_GAME_LOGO:
		return ""
	if trimmed.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(trimmed)
		if uid != ResourceUID.INVALID_ID and ResourceUID.has_id(uid):
			var resolved := ResourceUID.get_id_path(uid)
			return "" if resolved == DEFAULT_GAME_LOGO else resolved
		return trimmed
	return trimmed


func _export_mini_game_with_pack_impl(
	platform: String,
	appid: String,
	orientation: String,
	output_dir: String,
	export_pck_callback: Callable,
	custom_template_path: String = "",
) -> Error:
	if _active_pack_pid > 0:
		return ERR_BUSY
	_cancel_requested = false
	_pack_stop_result = OK
	_preserve_failed_stage = false
	_staged_artifacts.clear()
	_dlink_extension_files = PackedStringArray()
	_dlink_extension_libs = PackedStringArray()
	last_pack_log_path = ""
	_log("平台: %s | AppID: %s | 方向: %s" % [platform, appid, orientation])
	_log("输出目录: %s" % output_dir)

	if not SUPPORTED_PLATFORMS.has(platform):
		_log("[color=red]不支持的平台: %s[/color]" % platform)
		return ERR_INVALID_PARAMETER
	if not SUPPORTED_ORIENTATIONS.has(orientation):
		_log("[color=red]不支持的屏幕方向: %s[/color]" % orientation)
		return ERR_INVALID_PARAMETER
	if platform == "tiktok" and appid.strip_edges().is_empty():
		_log("[color=red]TikTok 导出需要填写 Client Key[/color]")
		return ERR_INVALID_PARAMETER
	if cache_max_mb < MIN_CACHE_MAX_MB or cache_max_mb > MAX_CACHE_MAX_MB:
		_log("[color=red]缓存容量上限必须在 %d 到 %d MiB 之间[/color]" % [
			MIN_CACHE_MAX_MB, MAX_CACHE_MAX_MB,
		])
		return ERR_INVALID_PARAMETER

	var output_check := OutputGuard.inspect(
		output_dir,
		ProjectSettings.globalize_path("res://"),
		MANAGED_FILES,
		MANAGED_DIRS,
		true,
	)
	if not bool(output_check.get("ok", false)):
		_log("[color=red]输出目录预检失败: %s[/color]" % output_check.get("error", ""))
		return ERR_INVALID_PARAMETER
	var output_path := str(output_check.path)

	var logo_data := PackedByteArray()
	var resolved_logo := resolve_game_logo_path(game_logo_path)
	if show_game_logo and not resolved_logo.is_empty():
		logo_data = FileAccess.get_file_as_bytes(resolved_logo)
		if logo_data.is_empty() or Image.new().load_png_from_buffer(logo_data) != OK:
			_log("[color=red]无法读取游戏 Logo，请重新选择有效的 PNG 图片：%s[/color]" % game_logo_path)
			return ERR_INVALID_DATA

	var bundle: Variant = null
	var custom_trimmed := custom_template_path.strip_edges()
	if not custom_trimmed.is_empty():
		var resolved_custom := ProjectSettings.globalize_path(custom_trimmed)
		if DirAccess.dir_exists_absolute(resolved_custom):
			bundle = _select_template_bundle(
				[{"source": "custom", "root": resolved_custom, "priority": 3000000000}],
				get_godot_version_key(),
				_editor_commit_string(),
			)
		elif FileAccess.file_exists(resolved_custom):
			_temporary_template_dir = _make_sibling_temp_path(output_path, "custom-template")
			var extract_err := _import_template_zip_to_store(
				resolved_custom, _temporary_template_dir, true)
			if extract_err != OK:
				return extract_err
			bundle = _select_template_bundle(
				[{"source": "custom", "root": _editor_template_dir(_temporary_template_dir), "priority": 3000000000}],
				get_godot_version_key(),
				_editor_commit_string(),
			)
		else:
			_log("[color=red]自定义模板路径不存在：%s[/color]" % custom_trimmed)
			return ERR_FILE_NOT_FOUND
	else:
		bundle = _select_template_bundle(
			_template_candidates(template_mode), get_godot_version_key(), _editor_commit_string())

	if not bundle:
		_log("[color=red]没有与当前 Godot 版本完全匹配的完整引擎模板束[/color]")
		_log_template_candidate_errors()
		return ERR_FILE_NOT_FOUND

	var err := _validate_spine_template(bundle)
	if err != OK:
		return err
	err = _validate_template_sources(platform)
	if err != OK:
		return err
	_warn_if_template_lacks_js_bridge(bundle.javascript_path)
	_log_default_font()

	err = _prepare_output(output_path)
	if err != OK:
		return err
	var staging_dir := _make_sibling_temp_path(output_path, "export-staging")
	err = DirAccess.make_dir_recursive_absolute(staging_dir)
	if err != OK:
		_log("[color=red]无法创建导出暂存目录: %s[/color]" % staging_dir)
		return err

	if bool(output_check.write_project_ignore):
		err = _write_text(staging_dir.path_join(OutputGuard.PROJECT_IGNORE_FILE), "\n")
		if err != OK:
			_rm_rf(staging_dir)
			return err

	for sub in ["audio", "engine", "js/libs", "js/worker", "images", "subpacks"]:
		err = DirAccess.make_dir_recursive_absolute(staging_dir.path_join(sub))
		if err != OK:
			_rm_rf(staging_dir)
			return err

	_log("步骤 1/7: 导出资源包 (.pck) ...")
	var pck_path := staging_dir.path_join("engine/godot.bin")
	Engine.set_meta(SPINE_EXPORT_META, bundle.spine_version)
	err = int(export_pck_callback.call(pck_path))
	Engine.remove_meta(SPINE_EXPORT_META)
	if err == OK and not _is_nonempty_file(pck_path):
		err = ERR_FILE_CORRUPT
	if err != OK:
		_rm_rf(staging_dir)
		_log("[color=red]导出 PCK 失败: %s[/color]" % error_string(err))
		return err

	_log("步骤 2/7: 获取已校验的引擎模板束 ...")
	err = _obtain_engine_files(staging_dir, bundle, platform)
	if err != OK:
		_rm_rf(staging_dir)
		return err

	_log("步骤 3/7: 复制 JS 运行时模板 ...")
	err = _copy_common_templates(staging_dir)
	if err != OK:
		_rm_rf(staging_dir)
		return err
	err = _write_cache_config(staging_dir)
	if err != OK:
		_rm_rf(staging_dir)
		return err

	_log("步骤 4/7: 生成平台配置 (%s) ..." % platform)
	err = _copy_platform_templates(platform, staging_dir, appid, orientation)
	if err != OK:
		_rm_rf(staging_dir)
		return err

	_log("步骤 5/7: 创建占位文件 ...")
	var subpackage_placeholder := (
		"// Generated subpackage entry.\n" if platform == "tiktok" else "")
	err = _write_text_recorded(staging_dir, "engine/game.js", subpackage_placeholder)
	if err == OK:
		err = _write_text_recorded(staging_dir, "subpacks/game.js", subpackage_placeholder)
	if err == OK:
		err = _generate_placeholder_images(staging_dir, logo_data)
	if err != OK:
		_rm_rf(staging_dir)
		return err

	_log("步骤 6/7: 生成产物校验清单 ...")
	err = _write_output_manifest(staging_dir, platform, orientation, bundle)
	if err != OK:
		_rm_rf(staging_dir)
		_log("[color=red]最终产物校验失败: %s[/color]" % error_string(err))
		return err

	_log("步骤 7/7: 事务发布导出结果 ...")
	err = _publish_staging(
		staging_dir,
		output_path,
		platform,
		str(output_check.get("state_token", "")),
		true,
	)
	if err != OK:
		if not _publish_recovery_required and DirAccess.dir_exists_absolute(staging_dir):
			_rm_rf(staging_dir)
		_log("[color=red]发布失败；请根据上方日志确认原产物或恢复目录: %s[/color]" % error_string(err))
		return err

	_log("[color=green]导出完成！→ %s[/color]" % output_path)
	return OK


func _export_mini_game_impl(
	platform: String,
	appid: String,
	orientation: String,
	preset_name: String,
	output_dir: String,
) -> Error:
	if _active_pack_pid > 0:
		return ERR_BUSY
	_cancel_requested = false
	_pack_stop_result = OK
	_preserve_failed_stage = false
	_staged_artifacts.clear()
	_dlink_extension_files = PackedStringArray()
	_dlink_extension_libs = PackedStringArray()
	last_pack_log_path = ""
	_log("平台: %s | AppID: %s | 方向: %s" % [platform, appid, orientation])
	_log("输出目录: %s" % output_dir)

	if not SUPPORTED_PLATFORMS.has(platform):
		_log("[color=red]不支持的平台: %s[/color]" % platform)
		return ERR_INVALID_PARAMETER
	if not SUPPORTED_ORIENTATIONS.has(orientation):
		_log("[color=red]不支持的屏幕方向: %s[/color]" % orientation)
		return ERR_INVALID_PARAMETER
	if platform == "tiktok" and appid.strip_edges().is_empty():
		_log("[color=red]TikTok 导出需要填写 Client Key[/color]")
		return ERR_INVALID_PARAMETER
	if cache_max_mb < MIN_CACHE_MAX_MB or cache_max_mb > MAX_CACHE_MAX_MB:
		_log("[color=red]缓存容量上限必须在 %d 到 %d MiB 之间[/color]" % [
			MIN_CACHE_MAX_MB, MAX_CACHE_MAX_MB,
		])
		return ERR_INVALID_PARAMETER
	if not is_finite(pack_timeout_seconds) or pack_timeout_seconds <= 0:
		_log("[color=red]资源导出超时必须是大于 0 的秒数[/color]")
		return ERR_INVALID_PARAMETER

	var output_check := OutputGuard.inspect(
		output_dir,
		ProjectSettings.globalize_path("res://"),
		MANAGED_FILES,
		MANAGED_DIRS,
		true,
	)
	if not bool(output_check.get("ok", false)):
		_log("[color=red]输出目录预检失败: %s[/color]" % output_check.get("error", ""))
		return ERR_INVALID_PARAMETER
	var output_path := str(output_check.path)

	var logo_data := PackedByteArray()
	var resolved_logo := resolve_game_logo_path(game_logo_path)
	if show_game_logo and not resolved_logo.is_empty():
		logo_data = FileAccess.get_file_as_bytes(resolved_logo)
		if logo_data.is_empty() or Image.new().load_png_from_buffer(logo_data) != OK:
			_log("[color=red]无法读取游戏 Logo，请重新选择有效的 PNG 图片：%s[/color]" % game_logo_path)
			return ERR_INVALID_DATA

	var err := _validate_export_preset(preset_name)
	if err != OK:
		return err

	var bundle = _select_template_bundle(
		_template_candidates(template_mode), get_godot_version_key(), _editor_commit_string())
	if not bundle:
		_log("[color=red]没有与当前 Godot 版本完全匹配的完整引擎模板束[/color]")
		_log_template_candidate_errors()
		return ERR_FILE_NOT_FOUND

	err = _validate_spine_template(bundle)
	if err != OK:
		return err
	err = _validate_template_sources(platform)
	if err != OK:
		return err
	_warn_if_template_lacks_js_bridge(bundle.javascript_path)
	_log_default_font()

	err = _prepare_output(output_path)
	if err != OK:
		return err
	var staging_dir := _make_sibling_temp_path(output_path, "export-staging")
	err = DirAccess.make_dir_recursive_absolute(staging_dir)
	if err != OK:
		_log("[color=red]无法创建导出暂存目录: %s[/color]" % staging_dir)
		return err

	if bool(output_check.write_project_ignore):
		err = _write_text(staging_dir.path_join(OutputGuard.PROJECT_IGNORE_FILE), "\n")
		if err != OK:
			_rm_rf(staging_dir)
			return err

	for sub in ["audio", "engine", "js/libs", "js/worker", "images", "subpacks"]:
		err = DirAccess.make_dir_recursive_absolute(staging_dir.path_join(sub))
		if err != OK:
			_rm_rf(staging_dir)
			return err

	# Step 1-5: Export .pck in a background Godot child process while preparing
	# the validated engine bundle, runtime JS templates, platform configs, and
	# placeholders concurrently in staging.
	_log("步骤 1/7: 导出资源包 (.pck) 并并行装配模板 ...")
	var staging_prep_error := OK
	var run_staging_steps := func() -> Error:
		_log("步骤 2/7: 获取已校验的引擎模板束 ...")
		var step_err := _obtain_engine_files(staging_dir, bundle, platform)
		if step_err != OK:
			return step_err

		_log("步骤 3/7: 复制 JS 运行时模板 ...")
		step_err = _copy_common_templates(staging_dir)
		if step_err != OK:
			return step_err
		step_err = _write_cache_config(staging_dir)
		if step_err != OK:
			return step_err

		_log("步骤 4/7: 生成平台配置 (%s) ..." % platform)
		step_err = _copy_platform_templates(platform, staging_dir, appid, orientation)
		if step_err != OK:
			return step_err

		# Step 5: Create placeholder files for the subpackage structure declared in game.json.
		# Both /engine and /subpacks are listed under the platform-specific subpackage
		# field in game.json. Every root must contain an entry file. TikTok also rejects
		# zero-byte files at upload, so its generated entry contains a harmless comment.
		_log("步骤 5/7: 创建占位文件 ...")
		var subpackage_placeholder := (
			"// Generated subpackage entry.\n" if platform == "tiktok" else "")
		step_err = _write_text_recorded(
			staging_dir, "engine/game.js", subpackage_placeholder)
		if step_err == OK:
			step_err = _write_text_recorded(
				staging_dir, "subpacks/game.js", subpackage_placeholder)
		if step_err == OK:
			step_err = _generate_placeholder_images(staging_dir, logo_data)
		return step_err

	err = await _export_pck(
		preset_name,
		staging_dir.path_join("engine/godot.bin"),
		func() -> Error:
			staging_prep_error = run_staging_steps.call()
			return staging_prep_error,
		not str(ProjectSettings.get_setting("application/boot_splash/image", "")).is_empty(),
		bundle.spine_version,
	)
	if err != OK:
		if not _preserve_failed_stage:
			_rm_rf(staging_dir)
		else:
			_log("[color=yellow]暂存目录已保留，请确认子进程结束后检查: %s[/color]" % staging_dir)
		if staging_prep_error == OK:
			_log("[color=red]导出 PCK 失败: %s[/color]" % error_string(err))
		return err

	_log("步骤 6/7: 生成产物校验清单 ...")
	err = _write_output_manifest(staging_dir, platform, orientation, bundle)
	# _publish_staging validates the manifest structure, JSON, and platform
	# configuration immediately before taking the lock without re-hashing
	# files whose SHA-256 was just computed in this same staging directory.
	if err != OK:
		_rm_rf(staging_dir)
		_log("[color=red]最终产物校验失败: %s[/color]" % error_string(err))
		return err

	_log("步骤 7/7: 事务发布导出结果 ...")
	err = _publish_staging(
		staging_dir,
		output_path,
		platform,
		str(output_check.get("state_token", "")),
		true,
	)
	if err != OK:
		if not _publish_recovery_required and DirAccess.dir_exists_absolute(staging_dir):
			_rm_rf(staging_dir)
		_log("[color=red]发布失败；请根据上方日志确认原产物或恢复目录: %s[/color]" % error_string(err))
		return err

	_log("[color=green]导出完成！→ %s[/color]" % output_path)
	return OK


static func project_default_font_configured(preset: EditorExportPreset = null) -> bool:
	var font := str(preset.get_project_setting("gui/theme/custom_font") if preset else ProjectSettings.get_setting("gui/theme/custom_font", ""))
	if not font.is_empty():
		return true
	var theme_path := str(preset.get_project_setting("gui/theme/custom") if preset else ProjectSettings.get_setting("gui/theme/custom", ""))
	if theme_path.is_empty() or not ResourceLoader.exists(theme_path):
		return false
	var theme := ResourceLoader.load(theme_path) as Theme
	return theme != null and theme.default_font != null


func _log_default_font() -> void:
	if not project_default_font_configured():
		_log("  未配置自定义字体或主题默认字体，小游戏将使用内置字体 MiniGame Sans（常用简体中文子集）。")


func _validate_export_preset(preset_name: String) -> Error:
	if preset_name.strip_edges().is_empty():
		_log("[color=red]导出预设不能为空[/color]")
		return ERR_INVALID_PARAMETER
	var cfg := ConfigFile.new()
	var err := cfg.load("res://export_presets.cfg")
	if err != OK:
		_log("[color=red]无法读取 export_presets.cfg[/color]")
		return err
	for section in cfg.get_sections():
		if (
			section.begins_with("preset.")
			and str(cfg.get_value(section, "name", "")) == preset_name
		):
			if str(cfg.get_value(section, "platform", "")) != "Web":
				_log("[color=red]预设 \"%s\" 不是 Web 导出预设[/color]" % preset_name)
				return ERR_INVALID_PARAMETER
			return OK
	_log("[color=red]未找到导出预设: %s[/color]" % preset_name)
	return ERR_FILE_NOT_FOUND


## Templates built with javascript_eval=no (4.6.3 r1, 4.7.2 r1) lack Godot's
## JavaScriptBridge, so MiniGameSDK can never reach the host APIs. The game
## itself still runs, so warn loudly instead of blocking the export.
func _warn_if_template_lacks_js_bridge(engine_js_path: String) -> bool:
	if _read_text(engine_js_path).contains("GodotJSWrapper"):
		return false
	_log(
		"  [color=red]⚠ 引擎模板的 godot.js 缺少 JavaScriptBridge (GodotJSWrapper)。"
		+ "javascript_eval=no 会移除此接口，MiniGameSDK 将无法调用任何宿主 API（is_mini_game 始终为 false）。"
		+ "请下载并导入匹配的 r2 模板，或用 javascript_eval=yes 重建。\n"
		+ "  The engine template's godot.js is missing JavaScriptBridge (GodotJSWrapper). "
		+ "Building with javascript_eval=no removes the bridge that MiniGameSDK requires, so every host API is unavailable. "
		+ "Download and import the matching r2 template or rebuild with javascript_eval=yes.[/color]"
	)
	return true


func _validate_spine_template(bundle) -> Error:
	if bundle.has_spine:
		_log("模板内置 Spine %s" % bundle.spine_version)
	var problem := spine_dependency_error(bundle.spine_version)
	if not problem.is_empty():
		_log("[color=red]%s[/color]" % problem)
		return ERR_UNCONFIGURED
	return OK


func _validate_template_sources(platform: String) -> Error:
	var required := PackedStringArray()
	for src_rel in COMMON_TEMPLATE_MAPPINGS:
		required.append(TEMPLATES + "common/" + str(src_rel))
	var platform_dir := TEMPLATES + platform + "/"
	for filename in ["game.js", "platform_runtime.js", "game.json.template", "project.config.json.template"]:
		required.append(platform_dir + filename)
	if bool(PLATFORM_CONTRACTS[platform].requires_private_config):
		required.append(platform_dir + "project.private.config.json.template")
	for path in required:
		if not _is_nonempty_file(path):
			_log("[color=red]缺少或为空的运行时模板: %s[/color]" % path)
			return ERR_FILE_NOT_FOUND
	return OK


func _log_template_candidate_errors() -> void:
	for candidate_value in _template_candidates(template_mode):
		var candidate: Dictionary = candidate_value
		var candidate_bundle = TemplateBundle.load_from_directory(
			str(candidate.get("source", "unknown")),
			str(candidate.get("root", "")),
			get_godot_version_key(),
			_editor_commit_string(),
			int(candidate.get("priority", 0)),
		)
		_log("  %s: %s" % [candidate_bundle.source, candidate_bundle.error])


static func _required_output_files(
	platform: String,
	include_logo: bool = true,
	include_dynamic_linking: bool = false,
) -> PackedStringArray:
	var required: PackedStringArray = [
		"adapter.js",
		"audio/demo-tone.wav",
		"engine/game.js",
		"engine/godot.wasm.br",
		"engine/godot.side.wasm.br",
		DLINK_CALLBACKS_FILE,
		"engine/godot.bin",
		"fetch.js",
		"game.js",
		"game.json",
		"images/background.png",
		"js/cache_config.js",
		"js/image_loader.js",
		"js/idbfs_storage.js",
		"js/libs/godot.js",
		"js/libs/sdk.js",
		"js/loader.js",
		"js/platform_provider.js",
		"js/platform_runtime.js",
		"js/worker/position_reporting.js",
		"project.config.json",
		"subpacks/game.js",
		OUTPUT_MANIFEST,
	]
	if not include_dynamic_linking:
		required.erase("engine/godot.side.wasm.br")
		required.erase(DLINK_CALLBACKS_FILE)
	if include_logo:
		required.append("images/logo.png")
	if (
		PLATFORM_CONTRACTS.has(platform)
		and bool(PLATFORM_CONTRACTS[platform].requires_private_config)
	):
		required.append("project.private.config.json")
	return required


func _write_output_manifest(
	output_dir: String,
	platform: String,
	orientation: String,
	bundle,
) -> Error:
	var required_files: Array = []
	for path in _required_output_files(
		platform, show_game_logo, bool(bundle.dynamic_linking)
	):
		required_files.append(path)
	if bundle.dynamic_linking:
		for ext_rel in _dlink_extension_files:
			if not required_files.has(ext_rel):
				required_files.append(ext_rel)
	if FileAccess.file_exists(output_dir.path_join(OutputGuard.PROJECT_IGNORE_FILE)):
		required_files.append(OutputGuard.PROJECT_IGNORE_FILE)
	var output_artifacts := {}
	for relative_path in required_files:
		if relative_path == OUTPUT_MANIFEST:
			continue
		var full_path := output_dir.path_join(relative_path)
		var metadata: Dictionary = {}
		if _staged_artifacts.has(relative_path):
			var cached: Dictionary = _staged_artifacts[relative_path]
			if _file_size(full_path) == int(cached.get("size", -1)):
				metadata = cached
		if metadata.is_empty():
			metadata = _file_metadata(full_path)
		if metadata.is_empty():
			return ERR_FILE_NOT_FOUND
		output_artifacts[relative_path] = metadata
	var source_wasm_sha := FileAccess.get_sha256(bundle.wasm_path).to_lower()
	if (
		source_wasm_sha.length() != 64
		or source_wasm_sha
		!= str(output_artifacts["engine/godot.wasm.br"].get("sha256", "")).to_lower()
	):
		return ERR_FILE_CORRUPT
	var source_js_sha := FileAccess.get_sha256(bundle.javascript_path).to_lower()
	var source_artifacts := {
		"godot.js": {"sha256": source_js_sha},
		"godot.wasm.br": {"sha256": source_wasm_sha},
	}
	if bundle.dynamic_linking:
		var source_side_sha := FileAccess.get_sha256(bundle.side_wasm_path).to_lower()
		if (
			source_side_sha.length() != 64
			or source_side_sha
			!= str(output_artifacts["engine/godot.side.wasm.br"].get("sha256", "")).to_lower()
		):
			return ERR_FILE_CORRUPT
		source_artifacts["godot.side.wasm.br"] = {"sha256": source_side_sha}
	var value := {
		"schema_version": OutputGuard.SCHEMA_VERSION,
		"tool": "godot_mini_game",
		"ownership": "managed-output",
		"platform": platform,
		"platform_contract": {
			"runtime_type": str(PLATFORM_CONTRACTS[platform].runtime_type),
			"api_namespace": str(PLATFORM_CONTRACTS[platform].api_namespace),
			"subpackage_field": str(
				PLATFORM_CONTRACTS[platform].subpackage_field),
		},
		"orientation": orientation,
		"show_game_logo": show_game_logo,
		"generated_at": Time.get_datetime_string_from_system(true),
		"required_files": required_files,
		"output_artifacts": output_artifacts,
		"template": {
			"source": bundle.source,
			"godot_version": bundle.godot_version,
			"godot_commit": bundle.godot_commit,
			"sha256": bundle.bundle_sha256,
			"bridge_abi": TemplateBundle.BRIDGE_ABI,
			"profile": TemplateBundle.PROFILE,
			"target": str(bundle.manifest.build.target).trim_prefix("template_"),
			"dynamic_linking": bundle.dynamic_linking,
			"gdextension_libs": Array(_dlink_extension_libs) if bundle.dynamic_linking else [],
			"spine_version": bundle.spine_version,
			"source_artifacts": source_artifacts,
		},
	}
	return _write_text(
		output_dir.path_join(OUTPUT_MANIFEST), JSON.stringify(value, "\t") + "\n")


func _validate_output_manifest(
	output_dir: String,
	platform: String,
	verify_hashes: bool = true,
) -> Error:
	if not SUPPORTED_PLATFORMS.has(platform):
		return ERR_INVALID_PARAMETER
	var manifest_path := output_dir.path_join(OUTPUT_MANIFEST)
	var manifest_value := _read_json_dictionary(manifest_path)
	if manifest_value.is_empty():
		_log("  [color=red]所有权清单缺失或无效[/color]")
		return ERR_INVALID_DATA
	if (
		int(manifest_value.get("schema_version", 0)) != OutputGuard.SCHEMA_VERSION
		or str(manifest_value.get("tool", "")) != "godot_mini_game"
		or str(manifest_value.get("ownership", "")) != "managed-output"
		or str(manifest_value.get("platform", "")) != platform
	):
		_log("  [color=red]所有权清单元数据不匹配[/color]")
		return ERR_INVALID_DATA
	var platform_contract_value: Variant = manifest_value.get(
		"platform_contract", {})
	if not platform_contract_value is Dictionary:
		return ERR_INVALID_DATA
	var platform_contract: Dictionary = platform_contract_value
	var expected_contract: Dictionary = PLATFORM_CONTRACTS[platform]
	if (
		str(platform_contract.get("runtime_type", ""))
		!= str(expected_contract.runtime_type)
		or str(platform_contract.get("api_namespace", ""))
		!= str(expected_contract.api_namespace)
		or str(platform_contract.get("subpackage_field", ""))
		!= str(expected_contract.subpackage_field)
	):
		_log("  [color=red]所有权清单平台契约不匹配[/color]")
		return ERR_INVALID_DATA

	var template_value: Variant = manifest_value.get("template", {})
	if not template_value is Dictionary:
		_log("  [color=red]所有权清单缺少模板身份[/color]")
		return ERR_INVALID_DATA
	var template: Dictionary = template_value
	var dynamic_linking_value: Variant = template.get("dynamic_linking", false)
	if not dynamic_linking_value is bool:
		_log("  [color=red]所有权清单的 dynamic_linking 字段无效[/color]")
		return ERR_INVALID_DATA
	var dynamic_linking: bool = dynamic_linking_value
	if (
		TemplateBundle.normalize_version(str(template.get("godot_version", ""))).is_empty()
		or TemplateBundle.normalize_commit(
			str(template.get("godot_commit", ""))).length() != 40
		or TemplateBundle.normalize_sha256(str(template.get("sha256", ""))).is_empty()
		or int(template.get("bridge_abi", 0)) != TemplateBundle.BRIDGE_ABI
		or str(template.get("profile", "")) != TemplateBundle.PROFILE
		or str(template.get("target", "")) not in TemplateBundle.TARGETS
	):
		_log("  [color=red]所有权清单模板身份无效[/color]")
		return ERR_INVALID_DATA

	var listed_value: Variant = manifest_value.get("required_files", [])
	if not listed_value is Array:
		return ERR_INVALID_DATA
	var listed: Array = listed_value
	var artifacts_value: Variant = manifest_value.get("output_artifacts", {})
	if not artifacts_value is Dictionary:
		return ERR_INVALID_DATA
	var output_artifacts: Dictionary = artifacts_value
	var zero_byte_allowed: PackedStringArray = (
		PackedStringArray()
		if platform == "tiktok"
		else PackedStringArray(["engine/game.js", "subpacks/game.js"])
	)
	var include_logo: Variant = manifest_value.get("show_game_logo", true)
	if not include_logo is bool:
		return ERR_INVALID_DATA
	var required := _required_output_files(platform, include_logo, dynamic_linking)
	if dynamic_linking:
		for item in listed:
			var rel := str(item)
			if (
				rel.begins_with("engine/")
				and (rel.ends_with(".wasm") or rel.ends_with(".wasm.br"))
				and not required.has(rel)
			):
				required.append(rel)
	if (
		listed.has(OutputGuard.PROJECT_IGNORE_FILE)
		or FileAccess.file_exists(output_dir.path_join(OutputGuard.PROJECT_IGNORE_FILE))
	):
		required.append(OutputGuard.PROJECT_IGNORE_FILE)
	for relative_path in required:
		if not listed.has(relative_path):
			_log("  [color=red]所有权清单未列出: %s[/color]" % relative_path)
			return ERR_INVALID_DATA
		var path := output_dir.path_join(relative_path)
		if not FileAccess.file_exists(path):
			_log("  [color=red]最终产物缺失: %s[/color]" % relative_path)
			return ERR_FILE_NOT_FOUND
		if relative_path == OUTPUT_MANIFEST:
			continue
		if not zero_byte_allowed.has(relative_path) and not _is_nonempty_file(path):
			_log("  [color=red]最终产物为空: %s[/color]" % relative_path)
			return ERR_INVALID_DATA
		var expected_value: Variant = output_artifacts.get(relative_path, {})
		if not expected_value is Dictionary:
			_log("  [color=red]产物清单缺少哈希: %s[/color]" % relative_path)
			return ERR_INVALID_DATA
		var expected: Dictionary = expected_value
		if verify_hashes:
			var actual := _file_metadata(path)
			if (
				actual.is_empty()
				or int(expected.get("size", -1)) != int(actual.get("size", -2))
				or str(expected.get("sha256", "")) != str(actual.get("sha256", ""))
			):
				_log("  [color=red]产物大小或 SHA-256 不匹配: %s[/color]" % relative_path)
				return ERR_FILE_CORRUPT
		else:
			if _file_size(path) != int(expected.get("size", -1)):
				_log("  [color=red]产物大小不匹配: %s[/color]" % relative_path)
				return ERR_FILE_CORRUPT

	var json_files: PackedStringArray = [
		"game.json", "project.config.json", OUTPUT_MANIFEST,
	]
	if bool(PLATFORM_CONTRACTS[platform].requires_private_config):
		json_files.append("project.private.config.json")
	for relative_path in json_files:
		if _read_json_dictionary(output_dir.path_join(relative_path)).is_empty():
			_log("  [color=red]JSON 文件无效: %s[/color]" % relative_path)
			return ERR_INVALID_DATA
	return _validate_platform_configuration(output_dir, platform)


func _validate_platform_configuration(
	output_dir: String, platform: String,
) -> Error:
	if not PLATFORM_CONTRACTS.has(platform):
		return ERR_INVALID_PARAMETER
	var contract: Dictionary = PLATFORM_CONTRACTS[platform]
	var game_config := _read_json_dictionary(output_dir.path_join("game.json"))
	var expected_field := str(contract.subpackage_field)
	var forbidden_field := (
		"subPackages" if expected_field == "subpackages" else "subpackages")
	if game_config.has(forbidden_field):
		_log(
			"  [color=red]%s 的 game.json 不允许字段 %s；必须使用 %s[/color]"
			% [contract.display_name, forbidden_field, expected_field]
		)
		return ERR_INVALID_DATA
	var packages_value: Variant = game_config.get(expected_field, null)
	if not packages_value is Array:
		_log(
			"  [color=red]%s 的 game.json 缺少数组字段 %s[/color]"
			% [contract.display_name, expected_field]
		)
		return ERR_INVALID_DATA
	var packages: Array = packages_value
	var expected_packages := {
		"engine": "engine/",
		"subpacks": "subpacks/",
	}
	var seen := {}
	for package_value in packages:
		if not package_value is Dictionary:
			return ERR_INVALID_DATA
		var package: Dictionary = package_value
		var package_name := str(package.get("name", ""))
		var package_root := str(package.get("root", ""))
		if (
			not expected_packages.has(package_name)
			or str(expected_packages[package_name]) != package_root
			or seen.has(package_name)
		):
			_log("  [color=red]分包配置无效: %s → %s[/color]" % [
				package_name, package_root,
			])
			return ERR_INVALID_DATA
		seen[package_name] = true
	if seen.size() != expected_packages.size():
		_log("  [color=red]game.json 必须声明 engine 和 subpacks 分包[/color]")
		return ERR_INVALID_DATA

	var project_config := _read_json_dictionary(
		output_dir.path_join("project.config.json"))
	if (
		not project_config.has("appid")
		or not project_config.get("appid") is String
		or (
			platform == "tiktok"
			and str(project_config.get("appid", "")).strip_edges().is_empty()
		)
		or str(project_config.get("compileType", "")) != "game"
		or not project_config.get("projectname", "") is String
	):
		_log("  [color=red]project.config.json 缺少小游戏项目身份字段[/color]")
		return ERR_INVALID_DATA

	if bool(contract.forbids_javascript_eval):
		var godot_js := _read_text(output_dir.path_join("js/libs/godot.js"))
		if godot_js.is_empty() or godot_js.contains("eval("):
			_log("  [color=red]TikTok 产物中禁止 JavaScript eval()[/color]")
			return ERR_INVALID_DATA
	return OK





# The lock and its previous/ tree live beside the output. A crash keeps both
# for recovery. Never follow links or overwrite a file during restoration.
func _move_contents(source: String, target: String) -> Error:
	var dir := DirAccess.open(source)
	if dir == null:
		return DirAccess.get_open_error()
	dir.include_hidden = true
	var err := dir.list_dir_begin()
	if err != OK:
		return err
	var entries := PackedStringArray()
	var name := dir.get_next()
	while not name.is_empty():
		if dir.is_link(name):
			return ERR_INVALID_DATA
		entries.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	var target_dir := DirAccess.open(target)
	for entry in entries:
		var src := source.path_join(entry)
		var dst := target.path_join(entry)
		if not target_dir or dir.is_link(entry) or target_dir.is_link(entry):
			return ERR_INVALID_DATA
		if DirAccess.dir_exists_absolute(src):
			if not DirAccess.dir_exists_absolute(dst):
				err = DirAccess.make_dir_absolute(dst)
			if err == OK:
				err = _move_contents(src, dst)
			if err == OK:
				err = DirAccess.remove_absolute(src)
		elif _path_exists(dst):
			return ERR_ALREADY_EXISTS
		else:
			err = DirAccess.rename_absolute(src, dst)
		if err != OK:
			_log("[color=red]无法移动 %s → %s，请检查文件占用和权限：%s[/color]" % [src, dst, error_string(err)])
			return err
	return OK


func _prepare_output(output: String) -> Error:
	_publish_recovery_required = false
	if not DirAccess.dir_exists_absolute(output):
		return OK
	if not FileAccess.file_exists(output.path_join(OUTPUT_MANIFEST)):
		var check := OutputGuard.inspect(output, ProjectSettings.globalize_path("res://"), MANAGED_FILES, MANAGED_DIRS)
		if not check.ok:
			_log("[color=red]无法确认旧导出目录，保留原文件：%s[/color]" % output)
			return ERR_INVALID_PARAMETER
	var lock := _output_lock_path(output)
	var err := _acquire_output_lock(lock)
	if err != OK:
		_log_existing_publish_journal(lock)
		return err
	var previous := lock.path_join("previous")
	err = DirAccess.make_dir_absolute(previous)
	if err != OK:
		_release_output_lock(lock)
		return err
	_cleanup_lock = lock
	_cleanup_output = output
	_log("清空旧导出目录，暂存旧产物：%s" % previous)
	return _move_contents(output, previous)


func _finish_cleanup(result: Error) -> Error:
	if not _temporary_template_dir.is_empty():
		_rm_rf(_temporary_template_dir)
		_temporary_template_dir = ""
	if _cleanup_lock.is_empty():
		return result
	var lock := _cleanup_lock
	var previous := lock.path_join("previous")
	var output := _cleanup_output
	_cleanup_lock = ""
	_cleanup_output = ""
	if result == OK:
		_rm_rf(previous)
	elif _publish_recovery_required or _move_contents(previous, output) != OK:
		_log("[color=red]无法自动恢复全部旧产物，请保留恢复目录：%s[/color]" % previous)
		return result
	else:
		DirAccess.remove_absolute(previous)
		_log("已恢复旧导出目录：%s" % output)
	_release_output_lock(lock)
	return result


func _publish_staging(
	staging_dir: String,
	output_dir: String,
	platform: String,
	expected_state_token: String,
	skip_staged_rehash: bool = false,
) -> Error:
	_publish_recovery_required = false
	if expected_state_token.is_empty():
		return ERR_INVALID_PARAMETER
	var validation_err := _validate_output_manifest(
		staging_dir, platform, not skip_staged_rehash)
	if validation_err != OK:
		return validation_err

	var lock_path := _output_lock_path(output_dir)
	var lock_err := OK if _cleanup_lock == lock_path else _acquire_output_lock(lock_path)
	if lock_err != OK:
		_log_existing_publish_journal(lock_path)
		return lock_err

	var journal_path := lock_path.path_join(PUBLISH_JOURNAL)
	var journal := {
		"schema_version": PUBLISH_JOURNAL_SCHEMA_VERSION,
		"tool": "godot_mini_game",
		"phase": "locked",
		"output_dir": output_dir,
		"staging_dir": staging_dir,
		"backup_dir": "",
		"platform": platform,
		"old_moved": [],
		"new_moved": [],
	}
	var journal_err := _write_publish_journal(journal_path, journal)
	if journal_err != OK:
		if _cleanup_lock.is_empty():
			_release_output_lock(lock_path)
		return journal_err

	var publish_err := _publish_staging_locked(
		staging_dir,
		output_dir,
		platform,
		expected_state_token,
		journal_path,
		journal,
	)
	if not _publish_recovery_required:
		if FileAccess.file_exists(journal_path):
			DirAccess.remove_absolute(journal_path)
		if _cleanup_lock.is_empty():
			_release_output_lock(lock_path)
	else:
		_log("[color=red]发布锁与恢复日志已保留: %s[/color]" % lock_path)
	return publish_err


func _publish_staging_locked(
	staging_dir: String,
	output_dir: String,
	platform: String,
	expected_state_token: String,
	journal_path: String,
	journal: Dictionary,
) -> Error:
	var current_state := OutputGuard.inspect(
		output_dir,
		ProjectSettings.globalize_path("res://"),
		MANAGED_FILES,
		MANAGED_DIRS,
		true,
	)
	if (
		not bool(current_state.get("ok", false))
		or str(current_state.get("state_token", "")) != expected_state_token
	):
		_log("[color=red]导出期间输出目录发生变化，拒绝覆盖[/color]")
		return ERR_BUSY
	if FileAccess.file_exists(output_dir):
		return ERR_ALREADY_EXISTS

	var output_existed := DirAccess.dir_exists_absolute(output_dir)
	var mkdir_err := DirAccess.make_dir_recursive_absolute(output_dir)
	if mkdir_err != OK:
		return mkdir_err
	var old_directory := DirAccess.open(output_dir)
	if not old_directory:
		return DirAccess.get_open_error()
	old_directory.include_hidden = true
	old_directory.list_dir_begin()
	var old_paths := PackedStringArray()
	var entry := old_directory.get_next()
	while not entry.is_empty():
		old_paths.append(entry)
		entry = old_directory.get_next()
	old_directory.list_dir_end()
	old_directory = null
	if not _cleanup_lock.is_empty() and not old_paths.is_empty():
		_log("[color=red]清空后出现新文件，停止发布并保留现场。[/color]")
		return ERR_BUSY

	var backup_dir := _make_sibling_temp_path(output_dir, "export-backup")
	mkdir_err = DirAccess.make_dir_recursive_absolute(backup_dir)
	if mkdir_err != OK:
		if not output_existed and _directory_is_empty(output_dir):
			DirAccess.remove_absolute(output_dir)
		return mkdir_err
	var journal_err := _update_publish_journal(
		journal_path, journal, "backup_ready", backup_dir, [], [])
	if journal_err != OK:
		_rm_rf(backup_dir)
		if not output_existed and _directory_is_empty(output_dir):
			DirAccess.remove_absolute(output_dir)
		return journal_err

	var old_moved: Array[String] = []
	var new_moved: Array[String] = []
	journal_err = _update_publish_journal(
		journal_path, journal, "backing_up", backup_dir, old_moved, new_moved)
	if journal_err != OK:
		_rm_rf(backup_dir)
		return journal_err
	for relative_path in old_paths:
		var old_path := output_dir.path_join(relative_path)
		var err := DirAccess.rename_absolute(old_path, backup_dir.path_join(relative_path))
		if err != OK:
			_log("[color=red]无法备份 %s，请检查占用或目录权限：%s[/color]" % [old_path, error_string(err)])
			var rollback_err := _rollback_publish(
				output_dir, backup_dir, old_moved, new_moved, output_existed)
			return rollback_err if rollback_err != OK else err
		old_moved.append(relative_path)
		journal_err = _update_publish_journal(
			journal_path, journal, "backing_up", backup_dir, old_moved, new_moved)
		if journal_err != OK:
			var rollback_err := _rollback_publish(
				output_dir, backup_dir, old_moved, new_moved, output_existed)
			return rollback_err if rollback_err != OK else journal_err

	journal_err = _update_publish_journal(
		journal_path, journal, "publishing", backup_dir, old_moved, new_moved)
	if journal_err != OK:
		var rollback_err := _rollback_publish(
			output_dir, backup_dir, old_moved, new_moved, output_existed)
		return rollback_err if rollback_err != OK else journal_err
	for relative_path in _managed_top_level_paths():
		var staged_path := staging_dir.path_join(relative_path)
		if not _path_exists(staged_path):
			continue
		var target := output_dir.path_join(relative_path)
		var err := ERR_ALREADY_EXISTS if _path_exists(target) else DirAccess.rename_absolute(staged_path, target)
		if err != OK:
			_log("[color=red]无法发布到 %s，请检查占用或目录权限：%s[/color]" % [target, error_string(err)])
			var rollback_err := _rollback_publish(
				output_dir, backup_dir, old_moved, new_moved, output_existed)
			return rollback_err if rollback_err != OK else err
		new_moved.append(relative_path)
		journal_err = _update_publish_journal(
			journal_path, journal, "publishing", backup_dir, old_moved, new_moved)
		if journal_err != OK:
			var rollback_err := _rollback_publish(
				output_dir, backup_dir, old_moved, new_moved, output_existed)
			return rollback_err if rollback_err != OK else journal_err

	journal_err = _update_publish_journal(
		journal_path, journal, "committed", backup_dir, old_moved, new_moved)
	if journal_err != OK:
		var rollback_err := _rollback_publish(
			output_dir, backup_dir, old_moved, new_moved, output_existed)
		return rollback_err if rollback_err != OK else journal_err

	_rm_rf(backup_dir)
	_rm_rf(staging_dir)
	return OK


func _rollback_publish(
	output_dir: String,
	backup_dir: String,
	old_moved: Array[String],
	new_moved: Array[String],
	output_existed: bool,
) -> Error:
	var rollback_error := OK
	for relative_path in new_moved:
		var published_path := output_dir.path_join(relative_path)
		_remove_path(published_path)
		if _path_exists(published_path) and rollback_error == OK:
			rollback_error = ERR_CANT_CREATE
	for relative_path in old_moved:
		var backup_path := backup_dir.path_join(relative_path)
		var restore_err := DirAccess.rename_absolute(
			backup_path, output_dir.path_join(relative_path))
		if restore_err != OK and rollback_error == OK:
			rollback_error = restore_err
	if rollback_error == OK:
		_rm_rf(backup_dir)
		if not output_existed and _directory_is_empty(output_dir):
			DirAccess.remove_absolute(output_dir)
	else:
		_publish_recovery_required = true
		_log("[color=red]自动回滚未完成；旧产物保留在恢复目录: %s[/color]" % backup_dir)
	return rollback_error


func _replace_directory_transaction(staging_dir: String, target_dir: String) -> Error:
	if not DirAccess.dir_exists_absolute(staging_dir):
		return ERR_FILE_NOT_FOUND
	if FileAccess.file_exists(target_dir):
		return ERR_ALREADY_EXISTS
	var parent_err := DirAccess.make_dir_recursive_absolute(target_dir.get_base_dir())
	if parent_err != OK:
		return parent_err
	var backup_dir := _make_sibling_temp_path(target_dir, "directory-backup")
	var had_target := DirAccess.dir_exists_absolute(target_dir)
	if had_target:
		var backup_err := DirAccess.rename_absolute(target_dir, backup_dir)
		if backup_err != OK:
			return backup_err
	var publish_err := DirAccess.rename_absolute(staging_dir, target_dir)
	if publish_err != OK:
		if had_target and DirAccess.dir_exists_absolute(backup_dir):
			var restore_err := DirAccess.rename_absolute(backup_dir, target_dir)
			if restore_err != OK:
				_log("[color=red]模板目录回滚失败；旧模板保留在恢复目录: %s[/color]" % backup_dir)
				return restore_err
		return publish_err
	if had_target:
		_rm_rf(backup_dir)
	return OK


static func _managed_top_level_paths() -> Array[String]:
	var paths: Array[String] = []
	for filename in MANAGED_FILES:
		paths.append(filename)
	for dirname in MANAGED_DIRS:
		paths.append(dirname)
	return paths


static func _make_sibling_temp_path(target_path: String, label: String) -> String:
	var target := target_path.simplify_path().trim_suffix("/")
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	return target.get_base_dir().path_join(
		".%s.%s-%s" % [target.get_file(), label, token])


static func _output_lock_path(output_path: String) -> String:
	var target := output_path.simplify_path().trim_suffix("/")
	return target.get_base_dir().path_join(
		".%s.godot-mini-game.lock" % target.get_file())


static func _acquire_output_lock(lock_path: String) -> Error:
	return DirAccess.make_dir_absolute(lock_path)


static func _release_output_lock(lock_path: String) -> void:
	if DirAccess.dir_exists_absolute(lock_path):
		DirAccess.remove_absolute(lock_path)


func _write_publish_journal(path: String, journal: Dictionary) -> Error:
	return _write_text(path, JSON.stringify(journal, "\t") + "\n")


func _update_publish_journal(
	path: String,
	journal: Dictionary,
	phase: String,
	backup_dir: String,
	old_moved: Array,
	new_moved: Array,
) -> Error:
	journal.phase = phase
	journal.backup_dir = backup_dir
	journal.old_moved = old_moved.duplicate()
	journal.new_moved = new_moved.duplicate()
	journal.updated_at = Time.get_datetime_string_from_system(true)
	return _write_publish_journal(path, journal)


func _log_existing_publish_journal(lock_path: String) -> void:
	var journal_path := lock_path.path_join(PUBLISH_JOURNAL)
	var journal := _read_json_dictionary(journal_path)
	if journal.is_empty():
		_log("[color=red]另一个发布正在进行，或存在无效的遗留发布锁: %s[/color]" % lock_path)
		return
	_log("[color=red]检测到未完成发布（阶段: %s）。恢复日志: %s[/color]" % [
		str(journal.get("phase", "unknown")), journal_path,
	])
	for key in ["output_dir", "staging_dir", "backup_dir"]:
		var value := str(journal.get(key, ""))
		if not value.is_empty():
			_log("  %s: %s" % [key, value])


static func _path_exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)


static func _is_nonempty_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return false
	var has_content := file.get_length() > 0
	file.close()
	return has_content


static func _read_json_dictionary(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


static func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return ""
	var content := file.get_as_text()
	var read_error := file.get_error()
	file.close()
	return content if read_error == OK else ""


static func _file_metadata(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var size := file.get_length()
	file.close()
	return {
		"size": size,
		"sha256": FileAccess.get_sha256(path).to_lower(),
	}


static func _file_size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return -1
	var size := file.get_length()
	file.close()
	return size


func _remove_path(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		_rm_rf(path)
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _directory_is_empty(path: String) -> bool:
	var directory := DirAccess.open(path)
	if not directory:
		return true
	directory.list_dir_begin()
	var entry := directory.get_next()
	directory.list_dir_end()
	return entry.is_empty()


## Recursive directory delete. Stays inside the directory we were given —
## DirAccess refuses to escape, so this can't accidentally walk up.
func _rm_rf(global_path: String) -> void:
	var da := DirAccess.open(global_path)
	if not da:
		return
	da.include_hidden = true
	da.list_dir_begin()
	var entry := da.get_next()
	while entry != "":
		var child := global_path.path_join(entry)
		if da.is_link(entry):
			DirAccess.remove_absolute(child)
		elif da.current_is_dir():
			_rm_rf(child)
		else:
			DirAccess.remove_absolute(child)
		entry = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(global_path)


# ─── Step 1: Export PCK ────────────────────────────────────────────

## Spawns a separate headless Godot process to write the `.pck` and awaits
## its completion without freezing the editor.
##
## Previous implementation called `OS.execute(..., true)` which blocks the
## main thread; large projects pinned the editor for tens of seconds at a
## time. `OS.create_process` returns immediately and we poll via SceneTree
## timer, yielding to the editor so the dock stays responsive.
##
## Failed, cancelled, and timed-out jobs retain their full child log. Once
## termination is confirmed, archive that log outside staging before cleanup.
func _export_pck(
	preset_name: String,
	pck_path: String,
	on_process_started: Callable = Callable(),
	omit_boot_splash: bool = false,
	spine_version: String = "",
) -> Error:
	if _pack_in_progress or _active_pack_pid > 0:
		return ERR_BUSY
	_pack_in_progress = true
	_cancel_requested = false
	_pack_stop_result = OK
	_preserve_failed_stage = false
	last_pack_log_path = ""
	var result := await _export_pck_impl(
		preset_name, pck_path, on_process_started, omit_boot_splash, spine_version)
	_pack_in_progress = false
	return result


func _export_pck_impl(
	preset_name: String,
	pck_path: String,
	on_process_started: Callable,
	omit_boot_splash: bool,
	spine_version: String = "",
) -> Error:
	if _active_pack_pid > 0:
		return ERR_BUSY
	if not is_finite(pack_timeout_seconds) or pack_timeout_seconds <= 0:
		return ERR_INVALID_PARAMETER
	var godot_path := OS.get_executable_path()
	var project_path := ProjectSettings.globalize_path("res://")
	var global_pck := ProjectSettings.globalize_path(pck_path)
	# Mini-game platforms disallow uploading .pck files directly, while Godot
	# chooses native PCK format based on the .pck extension. When the caller
	# requests a .bin destination, export as a sibling .pck and rename to .bin.
	var export_pck_path := pck_path
	if pck_path.to_lower().ends_with(".bin"):
		export_pck_path = pck_path.substr(0, pck_path.length() - 4) + ".pck"
	var global_export_pck := ProjectSettings.globalize_path(export_pck_path)
	var child_log := pck_path.get_base_dir().path_join(".godot-pack-export.log")
	var global_child_log := ProjectSettings.globalize_path(child_log)

	var args: PackedStringArray = [
		"--headless",
		"--quiet",
		"--log-file", global_child_log,
		"--path", project_path,
		"--export-pack", preset_name,
		global_export_pck,
	]
	args.append_array(["--", MINIGAME_PACK_ARG])
	if not spine_version.is_empty():
		args.append(SPINE_PACK_ARG + spine_version)
	if omit_boot_splash:
		args.append(OMIT_BOOT_SPLASH_ARG)

	_log("  执行: %s %s" % [godot_path, " ".join(args)])

	var pid := _create_pack_process(godot_path, args)
	if pid <= 0:
		_log("  [color=red]无法启动 Godot 子进程[/color]")
		return ERR_CANT_FORK

	_active_pack_pid = pid
	_pack_stop_result = OK
	var started_ms := Time.get_ticks_msec()
	if on_process_started.is_valid():
		var parallel_err: Error = on_process_started.call()
		if parallel_err != OK:
			_stop_pack_process(parallel_err)
			if FileAccess.file_exists(child_log):
				DirAccess.remove_absolute(global_child_log)
			return parallel_err
	var wait_error := await _wait_for_pack_process()
	if wait_error != OK:
		_log_child_process_tail(child_log)
		_preserve_pack_failure_log(child_log)
		return wait_error

	var exit_code := OS.get_process_exit_code(pid)
	if exit_code != 0:
		_log_child_process_tail(child_log)
		_preserve_pack_failure_log(child_log)
		_log("  [color=red]导出 PCK 失败 (exit=%d)，请在终端手动重跑命令查看详细错误[/color]" % exit_code)
		return ERR_COMPILATION_FAILED

	if not FileAccess.file_exists(export_pck_path):
		_log_child_process_tail(child_log)
		_preserve_pack_failure_log(child_log)
		_log("  [color=red]PCK 文件未生成[/color]")
		return ERR_FILE_NOT_FOUND

	if export_pck_path != pck_path:
		if FileAccess.file_exists(pck_path):
			DirAccess.remove_absolute(global_pck)
		var rename_err := DirAccess.rename_absolute(global_export_pck, global_pck)
		if rename_err != OK or not FileAccess.file_exists(pck_path):
			_log_child_process_tail(child_log)
			_preserve_pack_failure_log(child_log)
			_log("  [color=red]重命名 PCK 为 %s 失败: %s[/color]" % [pck_path.get_file(), error_string(rename_err)])
			return rename_err if rename_err != OK else ERR_FILE_CANT_WRITE

	if FileAccess.file_exists(child_log):
		DirAccess.remove_absolute(global_child_log)
	_log("  PCK 已导出 → engine/%s (耗时 %.1fs)" % [
		pck_path.get_file(),
		(Time.get_ticks_msec() - started_ms) / 1000.0,
	])
	return OK


func _create_pack_process(executable: String, args: PackedStringArray) -> int:
	return OS.create_process(executable, args)


func _wait_for_pack_process() -> Error:
	var tree := Engine.get_main_loop() as SceneTree
	var started_ms := Time.get_ticks_msec()
	var next_heartbeat_ms := started_ms + 4000
	while _active_pack_pid > 0 and _pack_stop_result == OK and OS.is_process_running(_active_pack_pid):
		var now := Time.get_ticks_msec()
		if _cancel_requested or now - started_ms >= pack_timeout_seconds * 1000.0:
			var stop_error := ERR_SKIP if _cancel_requested else ERR_TIMEOUT
			_log("  正在取消资源导出 ..." if _cancel_requested else "  [color=red]资源导出超时，正在停止子进程[/color]")
			_pack_stop_result = _stop_pack_process(stop_error)
			return _pack_stop_result
		if tree:
			await tree.create_timer(0.1).timeout
		else:
			OS.delay_msec(100)
		if now >= next_heartbeat_ms:
			_log("  ...导出中 (%ds)" % ((now - started_ms) / 1000))
			next_heartbeat_ms = now + 4000
	if _pack_stop_result != OK:
		return _pack_stop_result
	_active_pack_pid = -1
	return ERR_SKIP if _cancel_requested else OK


func _stop_pack_process(reason: Error) -> Error:
	if _active_pack_pid <= 0:
		return reason
	if not OS.is_process_running(_active_pack_pid):
		_active_pack_pid = -1
		return reason
	var kill_error := OS.kill(_active_pack_pid)
	if kill_error != OK:
		_preserve_failed_stage = true
		_log("  [color=red]无法停止导出子进程 %d: %s[/color]" % [
			_active_pack_pid, error_string(kill_error)])
		return kill_error
	# Godot's Unix kill waits for the child and reaps it. Polling that PID
	# again causes ECHILD errors. Windows requests termination but drops the
	# process handle immediately; retain staging rather than race pending I/O.
	if OS.get_name() == "Windows":
		_preserve_failed_stage = true
	_active_pack_pid = -1
	return reason


func _preserve_pack_failure_log(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	if _preserve_failed_stage:
		last_pack_log_path = ProjectSettings.globalize_path(path)
	else:
		var log_name := "export-%d-%d.log" % [OS.get_process_id(), Time.get_ticks_usec()]
		var target := ProjectSettings.globalize_path(pack_log_directory.path_join(log_name))
		if _copy_file(path, target) == OK:
			last_pack_log_path = target
		else:
			# Retain the original if archiving fails (for example, disk full).
			_preserve_failed_stage = true
			last_pack_log_path = ProjectSettings.globalize_path(path)
	_log("  完整导出日志: %s" % last_pack_log_path)


func _log_child_process_tail(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return
	# Bound diagnostic reads even when a failing importer produces a huge log.
	var start := maxi(0, file.get_length() - 65536)
	file.seek(start)
	var lines := file.get_buffer(file.get_length() - start).get_string_from_utf8().split("\n", false)
	file.close()
	var first := maxi(0, lines.size() - 20)
	for index in range(first, lines.size()):
		_log("    Godot: %s" % str(lines[index]))


# ─── Step 2: Obtain engine files ──────────────────────────────────

func _obtain_engine_files(
	output_dir: String, bundle, platform: String = "wechat",
) -> Error:
	if not SUPPORTED_PLATFORMS.has(platform):
		return ERR_INVALID_PARAMETER
	if not bundle or not bundle.valid:
		_log("[color=red]引擎模板束无效[/color]")
		return ERR_INVALID_DATA
	var js_dst := output_dir.path_join("js/libs/godot.js")
	var wasm_dst := output_dir.path_join("engine/godot.wasm.br")
	var side_wasm_dst := output_dir.path_join("engine/godot.side.wasm.br")
	var js_copy := _copy_file_with_sha256(bundle.javascript_path, js_dst)
	var err: Error = int(js_copy.get("error", ERR_CANT_CREATE))
	var wasm_copy := {}
	var side_wasm_copy := {}
	if err == OK:
		wasm_copy = _copy_file_with_sha256(bundle.wasm_path, wasm_dst)
		err = int(wasm_copy.get("error", ERR_CANT_CREATE))
	if err == OK and bundle.dynamic_linking:
		side_wasm_copy = _copy_file_with_sha256(bundle.side_wasm_path, side_wasm_dst)
		err = int(side_wasm_copy.get("error", ERR_CANT_CREATE))
	if (
		err == OK
		and TemplateBundle.compute_bundle_sha256(
			js_dst,
			wasm_dst,
			side_wasm_dst if bundle.dynamic_linking else "",
		) != bundle.bundle_sha256
	):
		err = ERR_FILE_CORRUPT
	if err != OK:
		_log("[color=red]复制引擎模板束失败: %s[/color]" % error_string(err))
		return err
	_staged_artifacts["engine/godot.wasm.br"] = {
		"size": int(wasm_copy.size),
		"sha256": str(wasm_copy.sha256),
	}
	if bundle.dynamic_linking:
		_staged_artifacts["engine/godot.side.wasm.br"] = {
			"size": int(side_wasm_copy.size),
			"sha256": str(side_wasm_copy.sha256),
		}
	_log("  已使用 %s 模板束 (%s, %s)" % [
		bundle.source,
		bundle.godot_version,
		"dlink" if bundle.dynamic_linking else "static",
	])
	err = _patch_godot_js(js_dst, platform)
	if err != OK:
		return err
	if not bundle.dynamic_linking:
		_warn_if_static_export_has_web_gdextensions(bundle)
		return OK
	return _prepare_dlink_runtime(output_dir, js_dst)


func _patch_godot_js(path: String, platform: String = "wechat") -> Error:
	if not SUPPORTED_PLATFORMS.has(platform):
		return ERR_INVALID_PARAMETER
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return FileAccess.get_open_error()
	var content := f.get_as_text()
	var read_error := f.get_error()
	f.close()
	if read_error != OK:
		return read_error

	# Prepend scope-level vars so bare `document`/`window`/`indexedDB` inside the Emscripten
	# IIFE resolve to our adapter polyfills instead of the devtools' native objects.
	var preamble := "if(typeof GameGlobal!==\"undefined\"&&GameGlobal.__adapter){var document=GameGlobal.__adapter.document;var window=GameGlobal.__adapter.window||GameGlobal;var navigator=GameGlobal.__adapter.navigator;var indexedDB=window.indexedDB;}\n"

	var postamble := "\nif(typeof Engine!==\"undefined\")GameGlobal.Engine=Engine;if(typeof Godot!==\"undefined\")GameGlobal.Godot=Godot;\n"

	var modified := false
	if not content.begins_with("if(typeof GameGlobal"):
		content = preamble + content
		modified = true
	if content.find("GameGlobal.Engine=Engine") == -1:
		content = content + postamble
		modified = true

	# Emscripten 6 probes globalThis instead of the scoped window/document
	# shim above. Mini-game globals may live on GameGlobal with a separate
	# globalThis (notably TikTok), which would leave readAsync uninitialized.
	var _emscripten_6_env_old := (
		"var ENVIRONMENT_IS_WEB=!!globalThis.window;"
		+ "var ENVIRONMENT_IS_WORKER=!!globalThis.WorkerGlobalScope;"
		+ "var ENVIRONMENT_IS_NODE=globalThis.process?.versions?.node&&"
		+ "globalThis.process?.type!=\"renderer\";"
	)
	var _emscripten_6_env_new := (
		"var ENVIRONMENT_IS_WEB=typeof window==\"object\";"
		+ "var ENVIRONMENT_IS_WORKER=typeof WorkerGlobalScope!=\"undefined\";"
		+ "var ENVIRONMENT_IS_NODE=typeof process==\"object\"&&"
		+ "process.versions?.node&&process.type!=\"renderer\";"
	)
	if content.find(_emscripten_6_env_old) != -1:
		content = content.replace(_emscripten_6_env_old, _emscripten_6_env_new)
		modified = true

	# Godot's post-run GL.getSource override assumes TextDecoder is available.
	# On WeChat devices use Emscripten's bounded UTF-8 reader when it is absent.
	var shader_decode := "source+=UTF8Decoder.decode(slice)"
	if content.contains(shader_decode):
		content = content.replace(shader_decode,
			"source+=(UTF8Decoder&&typeof UTF8Decoder.decode==='function'?UTF8Decoder.decode(slice):UTF8ArrayToString(slice,0,slice.length))")
		modified = true

	# Mini-game canvas parentElement is a non-configurable native getter
	# returning null. Patch direct accesses to use a safe fallback.
	var _pe := "GodotConfig.canvas.parentElement.appendChild("
	var _pe_patched := "(GodotConfig.canvas.parentElement||document.body).appendChild("
	if content.find(_pe) != -1:
		content = content.replace(_pe, _pe_patched)
		modified = true
	elif content.find(_pe_patched) == -1:
		_log("  [color=red]godot.js 缺少 canvas parentElement 兼容补丁锚点[/color]")
		return ERR_FILE_CORRUPT

	# Replace GL.createContext to handle mini-game quirks:
	# 1) canvas may be null if findCanvasEventTarget fails (no DOM IDs)
	# 2) getContext may fail on second call (context limit)
	# 3) Fall back to cached context or GameGlobal.canvas
	var _gl_create_old := "createContext:(canvas,webGLContextAttributes)=>{if(webGLContextAttributes.renderViaOffscreenBackBuffer)webGLContextAttributes[\"preserveDrawingBuffer\"]=true;var ctx=webGLContextAttributes.majorVersion>1?canvas.getContext(\"webgl2\",webGLContextAttributes):canvas.getContext(\"webgl\",webGLContextAttributes);if(!ctx)return 0;var handle=GL.registerContext(ctx,webGLContextAttributes);return handle}"
	var _gl_create_new := "createContext:(canvas,webGLContextAttributes)=>{if(!canvas&&typeof GameGlobal!==\"undefined\")canvas=GameGlobal.canvas;if(!canvas){console.error(\"[GL] no canvas\");return 0}var type=webGLContextAttributes.majorVersion>1?\"webgl2\":\"webgl\";var dbg=typeof GameGlobal!==\"undefined\"&&!!GameGlobal.__godotDebug;if(dbg)console.log(\"[GL.createContext] type=\"+type);var ctx=canvas.getContext(type,webGLContextAttributes);if(!ctx)ctx=canvas.getContext(type);if(!ctx&&canvas.__glctx)ctx=canvas.__glctx;if(!ctx&&typeof GameGlobal!==\"undefined\"&&GameGlobal.canvas&&GameGlobal.canvas!==canvas){ctx=GameGlobal.canvas.getContext(type,webGLContextAttributes)||GameGlobal.canvas.getContext(type);canvas=GameGlobal.canvas}if(!ctx){console.error(\"[GL] getContext failed\");return 0}canvas.__glctx=ctx;if(dbg)console.log(\"[GL.createContext] OK\");var handle=GL.registerContext(ctx,webGLContextAttributes);return handle}"
	if content.find(_gl_create_old) != -1:
		content = content.replace(_gl_create_old, _gl_create_new)
		modified = true
	elif content.find(_gl_create_new) == -1:
		_log("  [color=red]godot.js 缺少 GL.createContext 兼容补丁锚点[/color]")
		return ERR_FILE_CORRUPT

	# Avoid copying multi-megabyte buffers (e.g. engine/godot.zip) inside
	# MEMFS.write when GodotFS.copy_to_fs installs preloaded or restored files.
	# Emscripten's MEMFS.write still forces a copy whenever buffer.buffer === HEAP8.buffer.
	var _copy_to_fs_old := "FS.writeFile(path,new Uint8Array(buffer))"
	var _copy_to_fs_new := "FS.writeFile(path,ArrayBuffer.isView(buffer)?new Uint8Array(buffer.buffer,buffer.byteOffset,buffer.byteLength):new Uint8Array(buffer),{canOwn:true})"
	if content.find(_copy_to_fs_old) != -1:
		content = content.replace(_copy_to_fs_old, _copy_to_fs_new)
		modified = true

	# Neutralize position-reporting AudioWorkletNode — it cannot be connected
	# to real native AudioNodes in mini-game runtimes. Audio playback still
	# works; only per-sample position tracking is lost.
	var _cpw_old := "async connectPositionWorklet(start){await GodotAudio.audioPositionWorkletPromise;if(this.isCanceled){return}this._source.connect(this.getPositionWorklet());if(start){this.start()}}"
	var _cpw_new := "async connectPositionWorklet(start){if(start){this.start()}}"
	var _cpw_48_old := "let audioPositionWorkletPromise=ctx.audioWorklet?ctx.audioWorklet.addModule(positionWorkletPath):null;"
	var _cpw_48_new := "let audioPositionWorkletPromise=null;"
	if content.find(_cpw_old) != -1:
		content = content.replace(_cpw_old, _cpw_new)
		modified = true
	elif content.find(_cpw_48_old) != -1:
		content = content.replace(_cpw_48_old, _cpw_48_new)
		modified = true
	elif content.find(_cpw_new) == -1 and content.find(_cpw_48_new) == -1:
		_log("  [color=red]godot.js 缺少 AudioWorklet 兼容补丁锚点[/color]")
		return ERR_FILE_CORRUPT

	# Mini-game hosts have no AudioWorklet. The adapter only stubs
	# audioWorklet.addModule() because GodotAudio.init() loads the position
	# worklet unconditionally. Reporting the worklet as available made Godot
	# pick the AudioWorklet driver, whose processor is a no-op stub, so the
	# mixer never ran: AudioStreamGenerator, Stream playback and bus effects
	# were silent. Report it unavailable so Godot uses the ScriptProcessor driver.
	#
	# TikTok Native keeps the original check: its WebAudio context has no
	# createScriptProcessor(), and driving the mixer through emulated
	# ScriptProcessor buffers crashed the TikTok client on a real device. Its
	# mixer therefore stays on the stub, exactly as in v0.3.0.
	var _has_worklet_old := "function _godot_audio_has_worklet(){return GodotAudio.ctx&&GodotAudio.ctx.audioWorklet?1:0}"
	var _has_worklet_new := "function _godot_audio_has_worklet(){return 0}"
	if platform == "tiktok":
		if content.find(_has_worklet_old) == -1:
			_log("  [color=red]godot.js 缺少音频驱动选择补丁锚点[/color]")
			return ERR_FILE_CORRUPT
	elif content.find(_has_worklet_old) != -1:
		content = content.replace(_has_worklet_old, _has_worklet_new)
		modified = true
	elif content.find(_has_worklet_new) == -1:
		_log("  [color=red]godot.js 缺少音频驱动选择补丁锚点[/color]")
		return ERR_FILE_CORRUPT

	# Also patch isWebGLAvailable to reuse the already-created main canvas context
	# instead of creating and leaking a second offscreen WebGL2 context.
	var _webgl_check := "return !!document.createElement('canvas').getContext(['webgl', 'webgl2'][majorVersion - 1]);"
	var _webgl_check_48 := "const canvas = /** @type {!HTMLCanvasElement} */ (document.createElement('canvas'));\n\t\t\treturn !!canvas.getContext(['webgl', 'webgl2'][majorVersion - 1]);"
	var _webgl_check_48_crlf := "const canvas = /** @type {!HTMLCanvasElement} */ (document.createElement('canvas'));\r\n\t\t\treturn !!canvas.getContext(['webgl', 'webgl2'][majorVersion - 1]);"
	var _webgl_check_patched := "try{var _c=(typeof GameGlobal!==\"undefined\"&&GameGlobal.__adapter&&GameGlobal.__adapter.canvas)||document.getElementById('canvas')||document.createElement('canvas');var _r=_c.getContext(['webgl','webgl2'][majorVersion-1]);if(typeof GameGlobal!==\"undefined\"&&GameGlobal.__godotDebug)console.log('[isWebGLAvailable] v='+majorVersion+' r='+!!_r);return !!_r}catch(e){return true;}"
	if content.find(_webgl_check) != -1:
		content = content.replace(_webgl_check, _webgl_check_patched)
		modified = true
	elif content.find(_webgl_check_48) != -1:
		content = content.replace(_webgl_check_48, _webgl_check_patched)
		modified = true
	elif content.find(_webgl_check_48_crlf) != -1:
		content = content.replace(_webgl_check_48_crlf, _webgl_check_patched)
		modified = true
	elif content.find(_webgl_check_patched) == -1:
		_log("  [color=red]godot.js 缺少 WebGL 能力检测补丁锚点[/color]")
		return ERR_FILE_CORRUPT

	# Godot's wrapper starts WebAssembly instantiation asynchronously but returns
	# an empty object, while Emscripten ignores that async operation entirely.
	# A native mini-game instantiate rejection therefore leaves the permanent
	# `wasm-instantiate` run dependency seen on real devices. Return the operation
	# and make Emscripten observe its rejection so Engine.init() can fail normally.
	var _instantiate_wrapper_old := (
		"\t\t\t'instantiateWasm': function (imports, onSuccess) {\n"
		+ "\t\t\t\tfunction done(result) {\n"
		+ "\t\t\t\t\tonSuccess(result['instance'], result['module']);\n"
		+ "\t\t\t\t}\n"
		+ "\t\t\t\tif (typeof (WebAssembly.instantiateStreaming) !== 'undefined') {\n"
		+ "\t\t\t\t\tWebAssembly.instantiateStreaming(Promise.resolve(r), imports).then(done);\n"
		+ "\t\t\t\t} else {\n"
		+ "\t\t\t\t\tr.arrayBuffer().then(function (buffer) {\n"
		+ "\t\t\t\t\t\tWebAssembly.instantiate(buffer, imports).then(done);\n"
		+ "\t\t\t\t\t});\n"
		+ "\t\t\t\t}\n"
		+ "\t\t\t\tr = null;\n"
		+ "\t\t\t\treturn {};\n"
		+ "\t\t\t},"
	)
	var _instantiate_wrapper_new := (
		"\t\t\t'instantiateWasm': function (imports, onSuccess) {\n"
		+ "\t\t\t\tfunction done(result) {\n"
		+ "\t\t\t\t\tonSuccess(result['instance'], result['module']);\n"
		+ "\t\t\t\t}\n"
		+ "\t\t\t\tlet operation;\n"
		+ "\t\t\t\tif (typeof (WebAssembly.instantiateStreaming) !== 'undefined') {\n"
		+ "\t\t\t\t\toperation = WebAssembly.instantiateStreaming(Promise.resolve(r), imports).then(done);\n"
		+ "\t\t\t\t} else {\n"
		+ "\t\t\t\t\toperation = r.arrayBuffer().then(function (buffer) {\n"
		+ "\t\t\t\t\t\treturn WebAssembly.instantiate(buffer, imports);\n"
		+ "\t\t\t\t\t}).then(done);\n"
		+ "\t\t\t\t}\n"
		+ "\t\t\t\tr = null;\n"
		+ "\t\t\t\treturn operation;\n"
		+ "\t\t\t},"
	)
	if content.find(_instantiate_wrapper_old) != -1:
		content = content.replace(_instantiate_wrapper_old, _instantiate_wrapper_new)
		modified = true
	elif content.find(_instantiate_wrapper_new) == -1:
		_log("  [color=red]godot.js 缺少 WebAssembly wrapper 补丁锚点[/color]")
		return ERR_FILE_CORRUPT

	var _emscripten_instantiate_old := (
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{try{"
		+ "Module[\"instantiateWasm\"](info,(mod,inst)=>{receiveInstance(mod,inst);"
		+ "resolve(mod.exports)})}catch(e){err(`Module.instantiateWasm callback failed "
		+ "with error: ${e}`);reject(e)}})}"
	)
	var _emscripten_instantiate_new := (
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{try{"
		+ "var instantiateOperation=Module[\"instantiateWasm\"](info,(mod,inst)=>{"
		+ "receiveInstance(mod,inst);resolve(mod.exports)});if(instantiateOperation&&"
		+ "typeof instantiateOperation.then===\"function\")instantiateOperation.catch(reject)"
		+ "}catch(e){err(`Module.instantiateWasm callback failed with error: ${e}`);"
		+ "reject(e)}})}"
	)
	# Godot 4.7 release templates build without Emscripten assertions, which
	# drops the try/catch. A throw in the Promise executor still rejects, so
	# only the asynchronous rejection needs to be forwarded.
	var _emscripten_instantiate_plain_old := (
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{"
		+ "Module[\"instantiateWasm\"](info,(mod,inst)=>{receiveInstance(mod,inst);"
		+ "resolve(mod.exports)})})}"
	)
	var _emscripten_instantiate_plain_new := (
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{"
		+ "var instantiateOperation=Module[\"instantiateWasm\"](info,(mod,inst)=>{"
		+ "receiveInstance(mod,inst);resolve(mod.exports)});if(instantiateOperation&&"
		+ "typeof instantiateOperation.then===\"function\")instantiateOperation.catch(reject)"
		+ "})}"
	)
	# Emscripten 6.0+ (Godot 4.8) binds Module["instantiateWasm"] to a local
	# variable and resolves directly with receiveInstance(inst).
	var _emscripten_instantiate_6_old := (
		"var instantiateWasm=Module[\"instantiateWasm\"];if(instantiateWasm){"
		+ "return new Promise(resolve=>{instantiateWasm(info,inst=>resolve("
		+ "receiveInstance(inst)))})}"
	)
	var _emscripten_instantiate_6_new := (
		"var instantiateWasm=Module[\"instantiateWasm\"];if(instantiateWasm){"
		+ "return new Promise((resolve,reject)=>{var instantiateOperation="
		+ "instantiateWasm(info,inst=>resolve(receiveInstance(inst)));"
		+ "if(instantiateOperation&&typeof instantiateOperation.then===\"function\")"
		+ "instantiateOperation.catch(reject)})}"
	)
	var _emscripten_instantiate_6_pair_old := (
		"var instantiateWasm=Module[\"instantiateWasm\"];if(instantiateWasm){"
		+ "return new Promise(resolve=>{instantiateWasm(info,(inst,mod)=>resolve("
		+ "receiveInstance(inst,mod)))})}"
	)
	var _emscripten_instantiate_6_pair_new := (
		"var instantiateWasm=Module[\"instantiateWasm\"];if(instantiateWasm){"
		+ "return new Promise((resolve,reject)=>{var instantiateOperation="
		+ "instantiateWasm(info,(inst,mod)=>resolve(receiveInstance(inst,mod)));"
		+ "if(instantiateOperation&&typeof instantiateOperation.then===\"function\")"
		+ "instantiateOperation.catch(reject)})}"
	)
	var old_callback := "receiveInstance(mod,inst);resolve(mod.exports)"
	var direct_callback := "resolve(receiveInstance(mod,inst))"
	var direct_old := _emscripten_instantiate_plain_old.replace(old_callback, direct_callback)
	var direct_new := _emscripten_instantiate_plain_new.replace(old_callback, direct_callback)
	# Godot 4.6 release templates keep Emscripten's assertions while using
	# Godot's direct receiveInstance callback shape.
	var asserted_direct_old := _emscripten_instantiate_old.replace(old_callback, direct_callback)
	var asserted_direct_new := _emscripten_instantiate_new.replace(old_callback, direct_callback)
	if content.find(asserted_direct_old) != -1:
		content = content.replace(asserted_direct_old, asserted_direct_new)
		modified = true
	elif content.find(direct_old) != -1:
		content = content.replace(direct_old, direct_new)
		modified = true
	elif content.find(_emscripten_instantiate_old) != -1:
		content = content.replace(_emscripten_instantiate_old, _emscripten_instantiate_new)
		modified = true
	elif content.find(_emscripten_instantiate_plain_old) != -1:
		content = content.replace(
			_emscripten_instantiate_plain_old, _emscripten_instantiate_plain_new)
		modified = true
	elif content.find(_emscripten_instantiate_6_old) != -1:
		content = content.replace(
			_emscripten_instantiate_6_old, _emscripten_instantiate_6_new)
		modified = true
	elif content.find(_emscripten_instantiate_6_pair_old) != -1:
		content = content.replace(
			_emscripten_instantiate_6_pair_old,
			_emscripten_instantiate_6_pair_new,
		)
		modified = true
	elif (
		content.find(asserted_direct_new) == -1
		and content.find(direct_new) == -1
		and content.find(_emscripten_instantiate_new) == -1
		and content.find(_emscripten_instantiate_plain_new) == -1
		and content.find(_emscripten_instantiate_6_new) == -1
		and content.find(_emscripten_instantiate_6_pair_new) == -1
	):
		_log("  [color=red]godot.js 缺少 Emscripten instantiate rejection 补丁锚点[/color]")
		return ERR_FILE_CORRUPT

	# Expose a controlled Emscripten FS walk so the SDK can persist user:// to
	# each host's FileSystemManager. The roots are supplied by the loader; this
	# keeps the engine wrapper platform-neutral and avoids exposing raw FS.
	var _module_copy_anchor := "Module[\"copyToFS\"]=GodotFS.copy_to_fs;"
	var _module_copy_marker := "Module[\"copyFSToAdapter\"]="
	var _module_copy_legacy := "Module[\"copyFSToAdapter\"]=async function(adapter,roots){if(!adapter||typeof adapter.writeFile!==\"function\")throw new Error(\"Persistent adapter must provide writeFile(path, data)\");var scan=async function(path){var entries;try{entries=FS.readdir(path)}catch(error){if(error&&error.errno===GodotFS.ENOENT)return;throw error}for(const name of entries){if(name===\".\"||name===\"..\")continue;const child=path.replace(/\\/$/,\"\")+\"/\"+name;const stat=FS.stat(child);if(FS.isDir(stat.mode))await scan(child);else if(FS.isFile(stat.mode))await adapter.writeFile(child,FS.readFile(child))}};for(const root of(Array.isArray(roots)?roots:GodotFS._mount_points))await scan(root)};"
	var _module_copy_patch := "var _mgEnsureDirty=function(){if(FS.__mgDirty)return FS.__mgDirty;if(typeof FS.open!==\"function\"||typeof FS.write!==\"function\"||typeof FS.writeFile!==\"function\"||typeof FS.unlink!==\"function\"||typeof FS.rename!==\"function\")return null;var d=FS.__mgDirty={tracked:true,generation:0,fullRescanGen:0,dirtyGenByPath:new Map()};var norm=function(p){if(typeof p!==\"string\"||!p)return \"\";var s=p.replace(/\\\\/g,\"/\");return s[0]===\"/\"?s:\"/\"+s};var pathOf=function(p){if(typeof p===\"string\")return p;if(p&&typeof FS.getPath===\"function\"){try{return FS.getPath(p)}catch(_){}}return \"\"};var mark=function(p,full){var np=norm(p);if(!full&&np&&(np===\"/dev\"||np.indexOf(\"/dev/\")===0||np===\"/proc\"||np.indexOf(\"/proc/\")===0))return;d.generation++;if(np){if(d.dirtyGenByPath.size>=4096&&!d.dirtyGenByPath.has(np)){d.dirtyGenByPath.clear();d.fullRescanGen=d.generation}else{d.dirtyGenByPath.set(np,d.generation)}}if(full)d.fullRescanGen=d.generation};var wO=FS.open;FS.open=function(p,f){var st=wO.apply(FS,arguments);if((typeof f===\"number\"&&((f&3)!==0||(f&64)!==0||(f&512)!==0))||(typeof f===\"string\"&&/[wa+]/.test(f)))mark((st&&st.path)||pathOf(p),false);return st};var wW=FS.write;FS.write=function(st){var r=wW.apply(FS,arguments);if(r>0){var sp=st&&st.path;mark(sp,!sp)}return r};var wWF=FS.writeFile;FS.writeFile=function(p){var r=wWF.apply(FS,arguments);mark(pathOf(p),false);return r};var wU=FS.unlink;FS.unlink=function(p){var r=wU.apply(FS,arguments);mark(pathOf(p),false);return r};var wR=FS.rename;FS.rename=function(o,n){var r=wR.apply(FS,arguments);mark(pathOf(o),false);mark(pathOf(n),true);return r};if(typeof FS.truncate===\"function\"){var wT=FS.truncate;FS.truncate=function(p){var r=wT.apply(FS,arguments);var tp=pathOf(p);mark(tp,!tp);return r}}if(typeof FS.ftruncate===\"function\"){var wFT=FS.ftruncate;FS.ftruncate=function(fd){var r=wFT.apply(FS,arguments);var st=typeof FS.getStream===\"function\"?FS.getStream(fd):null;var sp=st&&st.path;mark(sp,!sp);return r}}if(typeof FS.mkdir===\"function\"){var wM=FS.mkdir;FS.mkdir=function(p){var r=wM.apply(FS,arguments);mark(pathOf(p),false);return r}}if(typeof FS.mkdirTree===\"function\"){var wMT=FS.mkdirTree;FS.mkdirTree=function(p){var r=wMT.apply(FS,arguments);mark(pathOf(p),false);return r}}if(typeof FS.rmdir===\"function\"){var wRM=FS.rmdir;FS.rmdir=function(p){var r=wRM.apply(FS,arguments);mark(pathOf(p),false);return r}}return d};Module[\"getPersistentDirtyGeneration\"]=function(){var d=_mgEnsureDirty();return d?d.generation:0};Module[\"copyFSToAdapter\"]=function(adapter,roots){if(!adapter||typeof adapter.syncPersistentFiles!==\"function\")throw new Error(\"Persistent adapter must provide syncPersistentFiles(roots, visitFiles)\");var d=_mgEnsureDirty();var paths=Array.isArray(roots)?roots:GodotFS._mount_points;var readNode=typeof FS.lookupPath===\"function\"?function(p){var n=FS.lookupPath(p,{follow:true}).node;if(n&&n.contents&&n.contents.subarray)return n.contents.subarray(0,n.usedBytes||0);return FS.readFile(p)}:function(p){return FS.readFile(p)};return adapter.syncPersistentFiles(paths,function(visit){var scan=function(path){var entries;try{entries=FS.readdir(path)}catch(error){if(error&&error.errno===GodotFS.ENOENT)return;throw error}visit(path,null);for(const name of entries){if(name===\".\"||name===\"..\")continue;const child=path.replace(/\\/$/,\"\")+\"/\"+name;const stat=FS.stat(child);if(FS.isDir(stat.mode))scan(child);else if(FS.isFile(stat.mode))visit(child,function(){return readNode(child)})}};for(const root of paths)scan(root)},d||null)};"
	if content.find(_module_copy_legacy) != -1:
		content = content.replace(_module_copy_legacy, _module_copy_patch)
		modified = true
	elif content.find(_module_copy_marker) != -1 and content.find(_module_copy_patch) == -1:
		_log("  [color=red]godot.js 包含无法识别的持久化同步补丁[/color]")
		return ERR_FILE_CORRUPT
	if content.find(_module_copy_marker) == -1:
		if content.count(_module_copy_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 Module.copyToFS 补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		content = content.replace(
			_module_copy_anchor, _module_copy_anchor + _module_copy_patch)
		modified = true
	var _module_ensure_marker := "Module[\"ensureFSDirectory\"]="
	var _module_ensure_patch := (
		"Module[\"ensureFSDirectory\"]=function(path){FS.mkdirTree(path)};")
	if content.find(_module_ensure_marker) == -1:
		if content.count(_module_copy_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 FS 目录补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		content = content.replace(
			_module_copy_anchor, _module_copy_anchor + _module_ensure_patch)
		modified = true
	var _module_idbfs_marker := "Module[\"forcePersistentSync\"]="
	var _module_idbfs_patch := (
		"Module[\"forcePersistentSync\"]=function(){"
		+ "if(!GodotFS._idbfs)return Promise.resolve(false);"
		+ "return GodotFS.sync().then(function(error){return !error});};"
		+ "(function(){var h=globalThis.__godotMinigameIDBFS||(typeof GameGlobal!==\"undefined\"&&GameGlobal&&GameGlobal.__godotMinigameIDBFS);"
		+ "if(h&&typeof h.setEvictHook===\"function\"&&typeof FS.unlink===\"function\"){"
		+ "h.setEvictHook(function(ep){try{FS.unlink(ep);}catch(_){}});}"
		+ "})();"
		+ "if(typeof FS.open===\"function\"&&!FS.__mgIDBFSReadTouch){"
		+ "FS.__mgIDBFSReadTouch=true;var _mgIdbOpen=FS.open;"
		+ "FS.open=function(p,f){var st=_mgIdbOpen.apply(FS,arguments);"
		+ "try{var np=st&&typeof st.path===\"string\"?st.path:(typeof p===\"string\"?p:\"\");"
		+ "if(np){var h=globalThis.__godotMinigameIDBFS||(typeof GameGlobal!==\"undefined\"&&GameGlobal&&GameGlobal.__godotMinigameIDBFS);"
		+ "if(h&&typeof h.track===\"function\"){var r=h.track(np,true);"
		+ "if(r&&typeof r.catch===\"function\")r.catch(function(){});}}"
		+ "}catch(_){}return st;};}"
	)
	if content.find(_module_idbfs_marker) == -1:
		if content.count(_module_copy_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 IDBFS 补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		content = content.replace(
			_module_copy_anchor, _module_copy_anchor + _module_idbfs_patch)
		modified = true

	var _engine_copy_marker := "copyFSToAdapter: function (adapter, roots)"
	if content.find(_engine_copy_marker) == -1:
		var _engine_copy_anchor := (
			"\n\t\t\t/**\n"
			+ "\t\t\t * Request that the current instance quit."
		)
		if content.count(_engine_copy_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 Engine FS 方法补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		var _engine_copy_method := (
			"\n\t\t\t/** Persist configured Emscripten FS roots through the host adapter. */\n"
			+ "\t\t\tcopyFSToAdapter: function (adapter, roots) {\n"
			+ "\t\t\t\tif (this.rtenv == null) {\n"
			+ "\t\t\t\t\treturn Promise.reject(new Error('Engine must be inited before copying files'));\n"
			+ "\t\t\t\t}\n"
			+ "\t\t\t\treturn this.rtenv['copyFSToAdapter'](adapter, roots || this.config.persistentPaths);\n"
			+ "\t\t\t},\n"
		)
		content = content.replace(
			_engine_copy_anchor, _engine_copy_method + _engine_copy_anchor)
		modified = true

	var _engine_ensure_marker := "ensureFSDirectory: function (path)"
	if content.find(_engine_ensure_marker) == -1:
		var _engine_ensure_anchor := (
			"\n\t\t\t/**\n"
			+ "\t\t\t * Request that the current instance quit."
		)
		if content.count(_engine_ensure_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 Engine 目录方法补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		var _engine_ensure_method := (
			"\n\t\t\t/** Ensure a directory exists inside the Emscripten FS. */\n"
			+ "\t\t\tensureFSDirectory: function (path) {\n"
			+ "\t\t\t\tif (this.rtenv == null) {\n"
			+ "\t\t\t\t\tthrow new Error('Engine must be inited before creating directories');\n"
			+ "\t\t\t\t}\n"
			+ "\t\t\t\tthis.rtenv['ensureFSDirectory'](path);\n"
			+ "\t\t\t},\n"
		)
		content = content.replace(
			_engine_ensure_anchor, _engine_ensure_method + _engine_ensure_anchor)
		modified = true
	var _engine_idbfs_marker := "forcePersistentSync: function ()"
	if content.find(_engine_idbfs_marker) == -1:
		var _engine_idbfs_anchor := (
			"\n\t\t\t/**\n"
			+ "\t\t\t * Request that the current instance quit."
		)
		if content.count(_engine_idbfs_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 Engine IDBFS 方法补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		var _engine_idbfs_method := (
			"\n\t\t\t/** Flush the mounted IDBFS immediately. */\n"
			+ "\t\t\tforcePersistentSync: function () {\n"
			+ "\t\t\t\tif (this.rtenv == null) {\n"
			+ "\t\t\t\t\treturn Promise.reject(new Error('Engine must be inited before syncing files'));\n"
			+ "\t\t\t\t}\n"
			+ "\t\t\t\treturn this.rtenv['forcePersistentSync']();\n"
			+ "\t\t\t},\n"
		)
		content = content.replace(
			_engine_idbfs_anchor, _engine_idbfs_method + _engine_idbfs_anchor)
		modified = true

	var _prototype_copy_anchor := (
		"\t\tEngine.prototype['copyToFS'] = Engine.prototype.copyToFS;")
	if content.count(_prototype_copy_anchor) != 1 and content.count("\t\tEngine.prototype = proto;") == 1:
		_prototype_copy_anchor = "\t\tEngine.prototype = proto;"
	var _prototype_copy_patch := (
		"\t\tEngine.prototype['copyFSToAdapter'] = Engine.prototype.copyFSToAdapter;")
	if content.find(_prototype_copy_patch) == -1:
		if content.count(_prototype_copy_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 Engine.prototype 补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		content = content.replace(
			_prototype_copy_anchor,
			_prototype_copy_anchor + "\n" + _prototype_copy_patch,
		)
		modified = true
	var _prototype_ensure_patch := (
		"\t\tEngine.prototype['ensureFSDirectory'] = Engine.prototype.ensureFSDirectory;")
	if content.find(_prototype_ensure_patch) == -1:
		if content.count(_prototype_copy_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 Engine.prototype 目录补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		content = content.replace(
			_prototype_copy_anchor,
			_prototype_copy_anchor + "\n" + _prototype_ensure_patch,
		)
		modified = true
	var _prototype_idbfs_patch := (
		"\t\tEngine.prototype['forcePersistentSync'] = Engine.prototype.forcePersistentSync;")
	if content.find(_prototype_idbfs_patch) == -1:
		if content.count(_prototype_copy_anchor) != 1:
			_log("  [color=red]godot.js 缺少唯一的 Engine.prototype IDBFS 补丁锚点[/color]")
			return ERR_FILE_CORRUPT
		content = content.replace(
			_prototype_copy_anchor,
			_prototype_copy_anchor + "\n" + _prototype_idbfs_patch,
		)
		modified = true

	# TikTok's package scan forbids eval( tokens. Stub the eval function and
	# redirect its import while preserving the JavaScriptBridge object interface.
	if bool(PLATFORM_CONTRACTS[platform].forbids_javascript_eval):
		if content.contains("eval("):
			var eval_start := content.find("function _godot_js_eval(")
			var eval_tail := "break}return 0}"
			var eval_tail_start := content.find(eval_tail, eval_start)
			# Godot 4.7+ minifies wasm import keys (e.g. "Ab:_godot_js_eval"),
			# so match the import entry by its value, not by its key.
			if _eval_import_regex == null:
				_eval_import_regex = RegEx.create_from_string(
					"(?<=[{,])[A-Za-z0-9_$]+:_godot_js_eval(?=[,}])")
			var eval_imports := _eval_import_regex.search_all(content)
			if (
				eval_start < 0
				or eval_tail_start <= eval_start
				or eval_tail_start - eval_start > 4096
				or not content.substr(
					eval_start, eval_tail_start - eval_start
				).contains("switch(typeof eval_ret)")
				or eval_imports.size() != 1
			):
				_log("  [color=red]godot.js 的 JavaScript eval 实现不符合已认证结构[/color]")
				return ERR_FILE_CORRUPT
			var disabled_eval := (
				"function _godot_js_disabled(){GodotRuntime.error("
				+ "\"JavaScript eval is disabled for TikTok Mini Games\");return 0}"
			)
			var import_match: RegExMatch = eval_imports[0]
			var import_entry := import_match.get_string()
			var import_start := import_match.get_start()
			content = (
				content.substr(0, import_start)
				+ import_entry.trim_suffix("_godot_js_eval") + "_godot_js_disabled"
				+ content.substr(import_start + import_entry.length())
			)
			# Re-locate the body: the import rename may precede it.
			eval_start = content.find("function _godot_js_eval(")
			eval_tail_start = content.find(eval_tail, eval_start)
			content = (
				content.substr(0, eval_start)
				+ disabled_eval
				+ content.substr(eval_tail_start + eval_tail.length())
			)
			# Dynamic-link glue carries Emscripten .sig metadata for library
			# functions; keep it attached to the replacement function.
			content = content.replace(
				"_godot_js_eval.sig=", "_godot_js_disabled.sig=")
			content = content.replace(
				'Module["_godot_js_eval"]=_godot_js_eval',
				'Module["_godot_js_eval"]=_godot_js_disabled',
			)
			# The full dynamic-link runtime also includes Emscripten's generic
			# eval helpers, which Godot does not use. Remove their eval() tokens.
			content = _strip_emscripten_eval_helpers(content)
			modified = true
		if content.contains("eval("):
			_log("  [color=red]TikTok godot.js 仍包含禁止的 eval()[/color]")
			return ERR_FILE_CORRUPT

	if modified:
		var utf8_bytes := content.to_utf8_buffer()
		var out := FileAccess.open(path, FileAccess.WRITE)
		if not out:
			return FileAccess.get_open_error()
		out.store_buffer(utf8_bytes)
		var write_error := out.get_error()
		out.close()
		if write_error != OK:
			return write_error
		if _file_size(path) != utf8_bytes.size():
			return ERR_FILE_CORRUPT
		if path.ends_with("js/libs/godot.js"):
			_staged_artifacts["js/libs/godot.js"] = {
				"size": utf8_bytes.size(),
				"sha256": _sha256_bytes(utf8_bytes),
			}
		_log("  已注入 mini-game 兼容补丁到 godot.js")
	return OK


static func _strip_emscripten_eval_helpers(content: String) -> String:
	var replacements := [
		[
			"ASM_CONSTS\\[start\\]\\s*=\\s*eval\\(func\\)",
			"ASM_CONSTS[start]=(function(){return function(){return 0}})()",
		],
		[
			"moduleExports\\[name\\]\\s*=\\s*eval\\(func\\)",
			"moduleExports[name]=(function(){return function(){return 0}})()",
		],
		[
			"var\\s+_emscripten_run_script_int\\s*=\\s*ptr\\s*=>\\s*eval\\(UTF8ToString\\(ptr\\)\\)\\s*\\|\\s*0\\s*;?",
			"var _emscripten_run_script_int=ptr=>0;",
		],
		[
			"(?s)var\\s+_emscripten_run_script_string\\s*=\\s*ptr\\s*=>\\s*\\{.*?return me\\.buffer\\s*;?\\s*\\}\\s*;?",
			"var _emscripten_run_script_string=ptr=>0;",
		],
		[
			"var\\s+_emscripten_run_script\\s*=\\s*ptr\\s*=>\\s*\\{\\s*eval\\(UTF8ToString\\(ptr\\)\\)\\s*;?\\s*\\}\\s*;?",
			"var _emscripten_run_script=ptr=>{};",
		],
	]
	for entry in replacements:
		var regex := RegEx.new()
		if regex.compile(str(entry[0])) != OK:
			return ""
		content = regex.sub(content, str(entry[1]), true)
	return content


func _resolved_gdextension_project_root() -> String:
	var root := gdextension_project_root.strip_edges()
	if root.is_empty():
		root = ProjectSettings.globalize_path("res://")
	elif root.begins_with("res://") or root.begins_with("user://"):
		root = ProjectSettings.globalize_path(root)
	return root.simplify_path()


func _warn_if_static_export_has_web_gdextensions(bundle) -> void:
	var extensions := _collect_project_web_gdextensions(
		_resolved_gdextension_project_root(),
		bool(bundle.has_spine),
	)
	if extensions.is_empty():
		return
	var names := PackedStringArray()
	for entry in extensions:
		names.append(str(entry.get("request", "")))
	_log(
		"  [color=yellow]⚠ 检测到工程包含 Web GDExtension (%s)，当前模板未开启动态链接 (dlink_enabled=no)；如需运行期加载扩展，请改用开启 dlink_enabled=yes 的四文件模板。[/color]"
		% ", ".join(names)
	)


func _prepare_dlink_runtime(output_dir: String, js_path: String) -> Error:
	_dlink_extension_files = PackedStringArray()
	_dlink_extension_libs = PackedStringArray()
	var content := _read_text(js_path)
	if content.is_empty():
		return ERR_FILE_CORRUPT
	var metadata := _extract_dlink_metadata(content)
	if not _is_valid_dlink_metadata(metadata):
		_log("[color=red]四文件 dlink 模板缺少有效的运行时模块元数据，请使用当前模板构建脚本重新生成[/color]")
		return ERR_FILE_CORRUPT
	var counts := _collect_dlink_callback_counts(content)
	if counts.is_empty():
		_log("[color=red]dlink 模板中没有可用的 Emscripten 回调签名[/color]")
		return ERR_FILE_CORRUPT
	var callback_bytes := _build_dlink_callbacks_wasm(counts)
	if callback_bytes.is_empty():
		return ERR_CANT_CREATE
	var callback_path := output_dir.path_join(DLINK_CALLBACKS_FILE)
	var mkdir_err := DirAccess.make_dir_recursive_absolute(callback_path.get_base_dir())
	if mkdir_err != OK:
		return mkdir_err
	var callback_err := _write_buffer(callback_path, callback_bytes)
	if callback_err != OK:
		return callback_err
	_staged_artifacts[DLINK_CALLBACKS_FILE] = {
		"size": callback_bytes.size(),
		"sha256": _sha256_bytes(callback_bytes),
	}
	var ext_err := _stage_dlink_gdextensions(output_dir, metadata)
	if ext_err != OK:
		return ext_err
	if not _dlink_extension_libs.is_empty():
		content = _update_dlink_metadata_block(content, metadata)
		if content.is_empty():
			_log("[color=red]无法更新 dlink godot.js 的 GDExtension 元数据块[/color]")
			return ERR_FILE_CORRUPT
	var patched := _patch_dlink_glue(content, counts)
	if patched.is_empty():
		return ERR_FILE_CORRUPT
	var utf8_bytes := patched.to_utf8_buffer()
	var out := FileAccess.open(js_path, FileAccess.WRITE)
	if not out:
		return FileAccess.get_open_error()
	out.store_buffer(utf8_bytes)
	var write_error := out.get_error()
	out.close()
	if write_error != OK:
		return write_error
	if _file_size(js_path) != utf8_bytes.size():
		return ERR_FILE_CORRUPT
	_staged_artifacts["js/libs/godot.js"] = {
		"size": utf8_bytes.size(),
		"sha256": _sha256_bytes(utf8_bytes),
	}
	_log("  已注入 dlink 运行时兼容补丁和回调表")
	return OK


func _stage_dlink_gdextensions(output_dir: String, metadata: Dictionary) -> Error:
	var extensions := _collect_project_web_gdextensions(
		_resolved_gdextension_project_root(),
		false,
	)
	if extensions.is_empty():
		return OK
	var modules: Array = metadata.get("modules", []).duplicate(true)
	var seen_headers := {}
	var seen_paths := {}
	for existing_value in modules:
		if not existing_value is Dictionary:
			continue
		var existing: Dictionary = existing_value
		seen_paths[str(existing.get("path", ""))] = true
		var existing_header := PackedByteArray()
		for byte_value in existing.get("header", []):
			existing_header.append(int(byte_value))
		if not existing_header.is_empty():
			seen_headers[existing_header.hex_encode()] = true

	var gdext_libs: Array = []
	for entry in extensions:
		var request_name := str(entry.get("request", ""))
		var wasm_path := str(entry.get("wasm_path", ""))
		var source_path := str(entry.get("source_path", wasm_path))
		var target_name := source_path.get_file()
		var target_rel := "engine/" + target_name
		if request_name.is_empty() or wasm_path.is_empty() or seen_paths.has(target_rel):
			continue
		var header := _extract_wasm_dylink_header(wasm_path)
		if header.is_empty():
			_log("[color=red]GDExtension 动态库缺少有效的 dylink.0 头: %s[/color]" % wasm_path)
			return ERR_FILE_CORRUPT
		var header_bytes := PackedByteArray()
		for byte_value in header:
			header_bytes.append(int(byte_value))
		var header_key := header_bytes.hex_encode()
		if seen_headers.has(header_key):
			_log("[color=red]GDExtension 动态库的 dylink.0 头与现有模块冲突: %s[/color]" % request_name)
			return ERR_INVALID_DATA
		var copy := _copy_file_with_sha256(source_path, output_dir.path_join(target_rel))
		if int(copy.get("error", ERR_CANT_CREATE)) != OK:
			_log("[color=red]复制 GDExtension 动态库失败: %s[/color]" % source_path)
			return int(copy.get("error", ERR_CANT_CREATE))
		_staged_artifacts[target_rel] = {
			"size": int(copy.size),
			"sha256": str(copy.sha256),
		}
		_dlink_extension_files.append(target_rel)
		_dlink_extension_libs.append(request_name)
		gdext_libs.append(request_name)
		modules.append({
			"request": request_name,
			"path": target_rel,
			"header": header,
		})
		seen_paths[target_rel] = true
		seen_headers[header_key] = true
		_log("  已打包 GDExtension 动态库: %s → %s" % [request_name, target_rel])

	metadata["modules"] = modules
	metadata["gdextensionLibs"] = gdext_libs
	return OK


static func _update_dlink_metadata_block(content: String, metadata: Dictionary) -> String:
	var begin_idx := content.find(DLINK_METADATA_BEGIN)
	if begin_idx < 0:
		return ""
	var end_idx := content.find(DLINK_METADATA_END, begin_idx)
	if end_idx < 0:
		return ""
	var metadata_json := JSON.stringify(metadata)
	var block := "\n".join([
		DLINK_METADATA_BEGIN,
		";(function(m){var targets=[];function add(value){if(value&&targets.indexOf(value)<0)targets.push(value);}try{if(typeof GameGlobal!==\"undefined\")add(GameGlobal);}catch(e){}try{if(typeof globalThis!==\"undefined\")add(globalThis);}catch(e){}try{if(typeof window!==\"undefined\")add(window);}catch(e){}for(var i=0;i<targets.length;i++){try{targets[i].__godotDlink=m;}catch(e){}}})(%s);" % metadata_json,
		"%s%s */" % [DLINK_METADATA_MARKER, metadata_json],
		DLINK_METADATA_END,
	])
	return (
		content.substr(0, begin_idx)
		+ block
		+ content.substr(end_idx + DLINK_METADATA_END.length())
	)


static func _collect_project_web_gdextensions(
	project_root: String,
	skip_spine_extension: bool = false,
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if project_root.is_empty() or not DirAccess.dir_exists_absolute(project_root):
		return results
	var ext_files := _discover_gdextension_files(project_root)
	var seen_requests := {}
	for ext_path in ext_files:
		if skip_spine_extension and ext_path.to_lower().ends_with("/spine_godot_extension.gdextension"):
			continue
		var resolved := _resolve_web_gdextension_entry(project_root, ext_path)
		if resolved.is_empty():
			continue
		var request_name := str(resolved.get("request", ""))
		if seen_requests.has(request_name):
			continue
		seen_requests[request_name] = true
		results.append(resolved)
	return results


static func _discover_gdextension_files(project_root: String) -> PackedStringArray:
	var found := PackedStringArray()
	var list_cfg := project_root.path_join(".godot/extension_list.cfg")
	if FileAccess.file_exists(list_cfg):
		for raw_line in _read_text(list_cfg).split("\n", false):
			var line := raw_line.strip_edges()
			if line.is_empty() or line.begins_with("#") or line.begins_with(";"):
				continue
			var abs_path := _resolve_project_relative_path(project_root, "", line)
			if not abs_path.is_empty() and FileAccess.file_exists(abs_path) and not found.has(abs_path):
				found.append(abs_path)
	if not found.is_empty():
		return found
	_scan_gdextension_files(project_root, project_root, found)
	found.sort()
	return found


static func _scan_gdextension_files(
	project_root: String,
	current_dir: String,
	out: PackedStringArray,
) -> void:
	if current_dir != project_root and FileAccess.file_exists(current_dir.path_join(".gdignore")):
		return
	var dir := DirAccess.open(current_dir)
	if not dir:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full := current_dir.path_join(entry)
			if dir.current_is_dir():
				var rel := full.trim_prefix(project_root + "/")
				if rel != "addons/godot-minigame":
					_scan_gdextension_files(project_root, full, out)
			elif entry.ends_with(".gdextension"):
				if not out.has(full):
					out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()


static func _resolve_web_gdextension_entry(
	project_root: String,
	ext_abs_path: String,
) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(ext_abs_path) != OK or not cfg.has_section("libraries"):
		return {}
	var chosen_value := ""
	for key in WEB_GDEXTENSION_LIBRARY_KEYS:
		if cfg.has_section_key("libraries", key):
			var candidate := str(cfg.get_value("libraries", key, "")).strip_edges()
			if not candidate.is_empty():
				chosen_value = candidate
				break
	if chosen_value.is_empty():
		for key in cfg.get_section_keys("libraries"):
			var lowered := str(key).to_lower()
			var parts := lowered.split(".")
			if not parts.has("web"):
				continue
			if parts.has("threads") and not parts.has("nothreads"):
				continue
			var candidate := str(cfg.get_value("libraries", key, "")).strip_edges()
			if not candidate.is_empty():
				chosen_value = candidate
				break
	if chosen_value.is_empty():
		return {}
	var wasm_path := _resolve_project_relative_path(
		project_root, ext_abs_path.get_base_dir(), chosen_value)
	if wasm_path.is_empty() or not FileAccess.file_exists(wasm_path):
		return {}
	if not wasm_path.to_lower().ends_with(".wasm"):
		return {}
	var compressed_path := wasm_path + ".br"
	var source_path := compressed_path if FileAccess.file_exists(compressed_path) else wasm_path
	return {
		"extension_path": ext_abs_path,
		"wasm_path": wasm_path,
		"source_path": source_path,
		"request": wasm_path.get_file(),
	}


static func _resolve_project_relative_path(
	project_root: String,
	base_dir: String,
	raw_path: String,
) -> String:
	var value := raw_path.strip_edges().replace("\\", "/")
	if value.is_empty():
		return ""
	if value.begins_with("res://"):
		return project_root.path_join(value.trim_prefix("res://")).simplify_path()
	if value.is_absolute_path():
		return value.simplify_path()
	if not base_dir.is_empty():
		return base_dir.path_join(value).simplify_path()
	return project_root.path_join(value).simplify_path()


static func _extract_wasm_dylink_header(wasm_path: String) -> Array:
	var data := FileAccess.get_file_as_bytes(wasm_path)
	if data.size() < 18:
		return []
	if data.slice(0, 8) != PackedByteArray([0, 97, 115, 109, 1, 0, 0, 0]):
		return []
	if data[8] != 0:
		return []
	var length := 0
	var shift := 0
	var offset := 9
	var finished := false
	while offset < data.size() and shift <= 35:
		var byte_val := int(data[offset])
		offset += 1
		length += (byte_val & 0x7f) << shift
		if (byte_val & 0x80) == 0:
			finished = true
			break
		shift += 7
	if not finished:
		return []
	var expected_name := PackedByteArray([8])
	expected_name.append_array("dylink.0".to_utf8_buffer())
	if offset + expected_name.size() > data.size():
		return []
	if data.slice(offset, offset + expected_name.size()) != expected_name:
		return []
	var end := offset + length
	if end > data.size():
		return []
	var header: Array = []
	for index in range(end):
		header.append(int(data[index]))
	return header


static func _extract_dlink_metadata(content: String) -> Dictionary:
	var marker_start := content.find(DLINK_METADATA_MARKER)
	if marker_start < 0:
		return {}
	var json_start := marker_start + DLINK_METADATA_MARKER.length()
	var json_end := content.find(" */", json_start)
	if json_end < 0:
		return {}
	var parsed: Variant = JSON.parse_string(
		content.substr(json_start, json_end - json_start))
	if not parsed is Dictionary:
		return {}
	var metadata: Dictionary = parsed
	return metadata if int(metadata.get("schema", 0)) == 1 else {}


static func _is_valid_dlink_metadata(metadata: Dictionary) -> bool:
	var modules_value: Variant = metadata.get("modules", null)
	if not modules_value is Array:
		return false
	var required := {
		"engine/godot.wasm.br": false,
		"engine/godot.side.wasm.br": false,
	}
	var seen_paths := {}
	var seen_headers := {}
	for module_value in modules_value:
		if not module_value is Dictionary:
			return false
		var module: Dictionary = module_value
		var request := str(module.get("request", ""))
		var path := str(module.get("path", ""))
		var header_value: Variant = module.get("header", null)
		if request.is_empty() or path.is_empty():
			return false
		if not header_value is Array:
			return false
		var header: Array = header_value
		if header.size() < 9 or seen_paths.has(path):
			return false
		var normalized := PackedByteArray()
		for byte_value in header:
			if (
				not byte_value is int
				and not byte_value is float
			):
				return false
			var byte_number := float(byte_value)
			if byte_number < 0.0 or byte_number > 255.0 or byte_number != floor(byte_number):
				return false
			normalized.append(int(byte_number))
		if normalized.slice(0, 8) != PackedByteArray([0, 97, 115, 109, 1, 0, 0, 0]):
			return false
		if normalized[8] != 0:
			return false
		var header_key := normalized.hex_encode()
		if seen_headers.has(header_key):
			return false
		seen_headers[header_key] = true
		seen_paths[path] = true
		if required.has(path) and not str(module.get("request", "")).is_empty():
			required[path] = true
	for path in required:
		if not bool(required[path]):
			return false
	return true


static func _collect_dlink_callback_counts(content: String) -> Dictionary:
	var signature_regex := RegEx.new()
	if signature_regex.compile("\\.sig=\"([ipjfdve]+)\"") != OK:
		return {}
	var counts := {}
	for matched in signature_regex.search_all(content):
		var signature := matched.get_string(1).replace("p", "i")
		counts[signature] = int(counts.get(signature, 0)) + 4
	return counts


static func _build_dlink_callbacks_wasm(counts: Dictionary) -> PackedByteArray:
	if counts.is_empty():
		return PackedByteArray()
	var signatures: Array = counts.keys()
	signatures.sort()
	var type_payload := _wasm_uleb(signatures.size())
	for signature_value in signatures:
		var signature := str(signature_value)
		var parameters := PackedByteArray()
		for index in range(1, signature.length()):
			parameters.append(_wasm_valtype(signature.substr(index, 1)))
		var results := PackedByteArray()
		if signature.substr(0, 1) != "v":
			results.append(_wasm_valtype(signature.substr(0, 1)))
		var type_entry := PackedByteArray([0x60])
		type_entry.append_array(_wasm_sized(parameters))
		type_entry.append_array(_wasm_sized(results))
		type_payload.append_array(type_entry)

	var total_functions := 0
	for signature_value in signatures:
		total_functions += int(counts[signature_value])
	var import_payload := _wasm_uleb(total_functions)
	var function_payload := _wasm_uleb(total_functions)
	var export_payload := _wasm_uleb(total_functions)
	var code_payload := _wasm_uleb(total_functions)
	var import_index := 0
	for type_index in range(signatures.size()):
		var signature := str(signatures[type_index])
		var argument_count := signature.length() - 1
		for slot in range(int(counts[signature])):
			var name := "%s_%d" % [signature, slot]
			var import_entry := _wasm_sized("e".to_utf8_buffer())
			import_entry.append_array(_wasm_sized(name.to_utf8_buffer()))
			import_entry.append(0x00)
			import_entry.append_array(_wasm_uleb(type_index))
			import_payload.append_array(import_entry)

			function_payload.append_array(_wasm_uleb(type_index))
			var export_entry := _wasm_sized(name.to_utf8_buffer())
			export_entry.append(0x00)
			export_entry.append_array(_wasm_uleb(total_functions + import_index))
			export_payload.append_array(export_entry)

			var body := PackedByteArray([0x00])
			for argument_index in range(argument_count):
				body.append(0x20)
				body.append_array(_wasm_uleb(argument_index))
			body.append(0x10)
			body.append_array(_wasm_uleb(import_index))
			body.append(0x0b)
			code_payload.append_array(_wasm_sized(body))
			import_index += 1

	var result := PackedByteArray([0, 97, 115, 109, 1, 0, 0, 0])
	result.append_array(_wasm_section(1, type_payload))
	result.append_array(_wasm_section(2, import_payload))
	result.append_array(_wasm_section(3, function_payload))
	result.append_array(_wasm_section(7, export_payload))
	result.append_array(_wasm_section(10, code_payload))
	return result


static func _wasm_valtype(code: String) -> int:
	match code:
		"i", "p":
			return 0x7f
		"j":
			return 0x7e
		"f":
			return 0x7d
		"d":
			return 0x7c
		"e":
			return 0x6f
		_:
			return -1


static func _wasm_uleb(value: int) -> PackedByteArray:
	var result := PackedByteArray()
	var remaining := maxi(0, value)
	while remaining >= 128:
		result.append((remaining & 0x7f) | 0x80)
		remaining >>= 7
	result.append(remaining & 0x7f)
	return result


static func _wasm_sized(data: PackedByteArray) -> PackedByteArray:
	var result := _wasm_uleb(data.size())
	result.append_array(data)
	return result


static func _wasm_section(section_id: int, payload: PackedByteArray) -> PackedByteArray:
	var result := PackedByteArray([section_id])
	result.append_array(_wasm_sized(payload))
	return result


func _patch_dlink_glue(content: String, counts: Dictionary) -> String:
	if content.contains("__mgDlinkCallbackExports"):
		return content
	var module_anchor := "var Module=moduleArg;"
	if content.count(module_anchor) != 1:
		_log("[color=red]dlink godot.js 缺少唯一的 Module 初始化锚点[/color]")
		return ""
	var ordered_counts := {}
	var signatures: Array = counts.keys()
	signatures.sort()
	for signature in signatures:
		ordered_counts[signature] = int(counts[signature])
	var bootstrap := (
		"var __mgDlinkCallbackCounts=" + JSON.stringify(ordered_counts) + ";"
		+ "var __mgDlinkCallbacks=Object.create(null),__mgDlinkCallbackImports=Object.create(null),__mgDlinkUsed=Object.create(null);"
		+ "var __mgDlinkTableSize=-1;"
		+ "function __mgDlinkSyncTableSize(){"
		+ "if(__mgDlinkTableSize<0)__mgDlinkTableSize=wasmTable.length;"
		+ "return __mgDlinkTableSize;"
		+ "}"
		+ "function __mgDlinkReserveTableSlots(count){"
		+ "var base=__mgDlinkSyncTableSize();"
		+ "var old=wasmTable.grow(count);"
		+ "var end=base+count;"
		+ "var actual=wasmTable.length;"
		+ "if(old===-1||(Number.isInteger(actual)&&actual!==end)){"
		+ "throw Error('DLINK_TABLE_SIZE expected='+end+' actual='+actual+' grow='+old);"
		+ "}"
		+ "__mgDlinkTableSize=end;"
		+ "return base;"
		+ "}"
		+ "var __mgDlinkSignatures=Object.keys(__mgDlinkCallbackCounts);"
		+ "for(var __mgDlinkSigIndex=0;__mgDlinkSigIndex<__mgDlinkSignatures.length;__mgDlinkSigIndex++){"
		+ "var __mgDlinkSig=__mgDlinkSignatures[__mgDlinkSigIndex];"
		+ "__mgDlinkUsed[__mgDlinkSig]=0;"
		+ "for(var __mgDlinkSlot=0;__mgDlinkSlot<__mgDlinkCallbackCounts[__mgDlinkSig];__mgDlinkSlot++){"
		+ "var __mgDlinkKey=__mgDlinkSig+'_'+__mgDlinkSlot;"
		+ "__mgDlinkCallbackImports[__mgDlinkKey]=(function(__mgDlinkBoundKey){return function(){"
		+ "var __mgDlinkFn=__mgDlinkCallbacks[__mgDlinkBoundKey];"
		+ "if(typeof __mgDlinkFn!=='function')throw Error('Missing WASM callback '+__mgDlinkBoundKey);"
		+ "return __mgDlinkFn.apply(null,arguments);};})(__mgDlinkKey);"
		+ "}}"
		+ "var __mgDlinkCallbackResult=await WebAssembly.instantiate('engine/godot.dlink.callbacks.wasm',{e:__mgDlinkCallbackImports});"
		+ "var __mgDlinkCallbackExports=(__mgDlinkCallbackResult.instance||__mgDlinkCallbackResult).exports;"
	)
	content = content.replace(module_anchor, module_anchor + bootstrap)

	var convert_regex := RegEx.new()
	if convert_regex.compile(
		"var\\s+convertJsFunctionToWasm\\s*=\\s*\\(\\s*func\\s*,\\s*sig\\s*\\)\\s*=>\\s*\\{"
	) != OK:
		return ""
	var convert_match := convert_regex.search(content)
	if convert_match == null:
		_log("[color=red]dlink godot.js 缺少 convertJsFunctionToWasm 锚点[/color]")
		return ""
	var convert_end_regex := RegEx.new()
	if convert_end_regex.compile("return\\s+wrappedFunc\\s*;?\\s*\\};") != OK:
		return ""
	var convert_end := convert_end_regex.search(
		content, convert_match.get_start())
	if convert_end == null:
		_log("[color=red]dlink godot.js 的 convertJsFunctionToWasm 结构无法识别[/color]")
		return ""
	var converted := (
		"var convertJsFunctionToWasm=(func,sig)=>{"
		+ "var type=sig.replace(/p/g,'i');"
		+ "var key=type+'_'+__mgDlinkUsed[type]++;"
		+ "var target=__mgDlinkCallbackExports[key];"
		+ "if(typeof target!=='function')throw Error('Missing WASM callback slot '+key);"
		+ "__mgDlinkCallbacks[key]=func;"
		+ "return target;"
		+ "};"
	)
	content = (
		content.substr(0, convert_match.get_start())
		+ converted
		+ content.substr(convert_end.get_end())
	)

	var realm_error_old := (
		"if(!(err instanceof TypeError)){throw err}"
		+ "var wrapped=convertJsFunctionToWasm(func,sig);"
	)
	var realm_error_new := (
		"if(!(err instanceof TypeError)&&err.name!=='TypeError'){throw err}"
		+ "var wrapped=convertJsFunctionToWasm(func,sig);"
	)
	if content.contains(realm_error_old):
		content = content.replace(realm_error_old, realm_error_new)

	var grew_slot := false
	for old_grow in [
		"return wasmTable[\"grow\"](1)",
		"return wasmTable['grow'](1)",
		"return wasmTable.grow(1)",
	]:
		if content.contains(old_grow):
			content = content.replace(old_grow, "return __mgDlinkReserveTableSlots(1)")
			grew_slot = true
	if not grew_slot and not content.contains("return __mgDlinkReserveTableSlots(1)"):
		_log("[color=red]dlink godot.js 缺少函数表扩容锚点[/color]")
		return ""

	var table_map_old := "updateTableMap(0,wasmTable.length)"
	if content.contains(table_map_old):
		content = content.replace(
			table_map_old, "updateTableMap(0,__mgDlinkSyncTableSize())")
	elif not content.contains("updateTableMap(0,__mgDlinkSyncTableSize())"):
		_log("[color=red]dlink godot.js 缺少函数表映射锚点[/color]")
		return ""

	var table_base_old := "metadata.tableSize?wasmTable.length:0"
	if content.contains(table_base_old):
		content = content.replace(
			table_base_old, "metadata.tableSize?__mgDlinkSyncTableSize():0")
	elif not content.contains("metadata.tableSize?__mgDlinkSyncTableSize():0"):
		_log("[color=red]dlink godot.js 缺少 side 模块函数表基址锚点[/color]")
		return ""

	var dylink_grow := false
	for old_grow in [
		"wasmTable.grow(metadata.tableSize)",
		"wasmTable[\"grow\"](metadata.tableSize)",
		"wasmTable['grow'](metadata.tableSize)",
	]:
		if content.contains(old_grow):
			content = content.replace(
				old_grow, "__mgDlinkReserveTableSlots(metadata.tableSize)")
			dylink_grow = true
	if not dylink_grow and not content.contains(
		"__mgDlinkReserveTableSlots(metadata.tableSize)"
	):
		_log("[color=red]dlink godot.js 缺少 side 模块函数表扩容锚点[/color]")
		return ""
	return content


# ─── Step 3: Copy common JS templates ─────────────────────────────

func _copy_common_templates(output_dir: String) -> Error:
	var common := TEMPLATES + "common/"
	for src_rel in COMMON_TEMPLATE_MAPPINGS:
		var dst_rel: String = str(COMMON_TEMPLATE_MAPPINGS[src_rel])
		var err := _copy_runtime_script(common + src_rel, output_dir, dst_rel)
		if err != OK:
			return err
	return OK


func _copy_runtime_script(source: String, output_dir: String, target: String) -> Error:
	var copy := _copy_file_with_sha256(source, output_dir.path_join(target))
	if copy.error != OK:
		return copy.error
	_staged_artifacts[target] = {"size": copy.size, "sha256": copy.sha256}
	return OK


func _write_cache_config(output_dir: String) -> Error:
	var template_path := TEMPLATES + "common/js/cache_config.js"
	var text := FileAccess.get_file_as_string(template_path)
	if text.is_empty():
		return ERR_FILE_CANT_READ
	var marker := "cacheMaxMb: %d," % DEFAULT_CACHE_MAX_MB
	if not text.contains(marker):
		return ERR_INVALID_DATA
	text = text.replace(marker, "cacheMaxMb: %d," % cache_max_mb)
	return _write_text_recorded(output_dir, "js/cache_config.js", text)


# ─── Step 4: Platform-specific templates ──────────────────────────

func _copy_platform_templates(
	platform: String,
	output_dir: String,
	appid: String,
	orientation: String,
) -> Error:
	if not SUPPORTED_PLATFORMS.has(platform):
		return ERR_INVALID_PARAMETER
	var plat_dir := TEMPLATES + platform + "/"
	var project_name := ProjectSettings.get_setting("application/config/name", "MiniGame")

	var entry := FileAccess.get_file_as_string(plat_dir + "game.js")
	if entry.is_empty():
		return ERR_FILE_CANT_READ
	if not show_game_logo:
		var loader_call := "new Loader()"
		if not entry.contains(loader_call):
			return ERR_INVALID_DATA
		entry = entry.replace(loader_call, "new Loader({ logo: null })")
	# Optional build-tools provider. Plain PCK exports cannot supply host scripts.
	if Engine.has_meta("build_tools_minigame_files"):
		var provider: Callable = Engine.get_meta("build_tools_minigame_files")
		var imports := PackedStringArray()
		for item in provider.call(platform):
			var target: String = item["target"]
			if not target.begins_with("js/libs/") or target.simplify_path() != target or target.contains("\\"):
				return ERR_INVALID_DATA
			var dst := output_dir.path_join(target)
			if FileAccess.file_exists(dst):
				return ERR_ALREADY_EXISTS
			var copy := _copy_file_with_sha256(item["source"], dst)
			if copy.error != OK:
				return int(copy.error)
			_staged_artifacts[target] = {"size": copy.size, "sha256": copy.sha256}
			if item["import"]:
				imports.append("import " + JSON.stringify("./" + target) + ";")
		if not imports.is_empty():
			var anchor := 'import "./adapter";'
			if entry.count(anchor) != 1:
				return ERR_INVALID_DATA
			entry = entry.replace(anchor, anchor + "\n" + "\n".join(imports))
	var err := _copy_runtime_script(plat_dir + "platform_runtime.js", output_dir, "js/platform_runtime.js")
	if err != OK:
		return err
	err = _write_text_recorded(output_dir, "game.js", entry)
	if err != OK:
		return err

	err = _copy_template(
		plat_dir + "game.json.template",
		output_dir.path_join("game.json"),
		appid, orientation, project_name,
		"game.json",
	)
	if err != OK:
		return err

	err = _copy_template(
		plat_dir + "project.config.json.template",
		output_dir.path_join("project.config.json"),
		appid, orientation, project_name,
		"project.config.json",
	)
	if err != OK:
		return err

	if bool(PLATFORM_CONTRACTS[platform].requires_private_config):
		err = _copy_template(
			plat_dir + "project.private.config.json.template",
			output_dir.path_join("project.private.config.json"),
			appid, orientation, project_name,
			"project.private.config.json",
		)
		if err != OK:
			return err
	return OK


# ─── File utilities ────────────────────────────────────────────────

static func _sha256_bytes(data: PackedByteArray) -> String:
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	if not data.is_empty():
		hasher.update(data)
	return hasher.finish().hex_encode().to_lower()


func _copy_file_with_sha256(src: String, dst: String) -> Dictionary:
	var file := FileAccess.open(src, FileAccess.READ)
	if not file:
		_log("  [color=red]无法读取: %s[/color]" % src)
		return {"error": FileAccess.get_open_error()}
	var source_size := file.get_length()

	var dir := dst.get_base_dir()
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if err != OK:
		file.close()
		return {"error": err}

	var out := FileAccess.open(dst, FileAccess.WRITE)
	if not out:
		var open_error := FileAccess.get_open_error()
		file.close()
		return {"error": open_error}
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	var copied: int = 0
	while copied < source_size:
		var chunk_size := mini(1024 * 1024, source_size - copied)
		var chunk := file.get_buffer(chunk_size)
		if chunk.size() != chunk_size:
			file.close()
			out.close()
			return {"error": ERR_FILE_CORRUPT}
		hasher.update(chunk)
		out.store_buffer(chunk)
		if out.get_error() != OK:
			var chunk_error := out.get_error()
			file.close()
			out.close()
			return {"error": chunk_error}
		copied += chunk.size()
	file.close()
	out.flush()
	var write_error := out.get_error()
	out.close()
	if write_error != OK:
		return {"error": write_error}
	if _file_size(dst) != source_size:
		return {"error": ERR_FILE_CORRUPT}
	return {
		"error": OK,
		"size": source_size,
		"sha256": hasher.finish().hex_encode().to_lower(),
	}


func _copy_file(src: String, dst: String) -> Error:
	return int(_copy_file_with_sha256(src, dst).get("error", ERR_CANT_CREATE))


func _copy_template(
	src: String,
	dst: String,
	appid: String,
	orientation: String,
	project_name: String,
	staged_key: String = "",
) -> Error:
	var file := FileAccess.open(src, FileAccess.READ)
	if not file:
		_log("  [color=red]无法读取模板: %s[/color]" % src)
		return FileAccess.get_open_error()
	var text := file.get_as_text()
	file.close()

	text = text.replace("{{APPID}}", _json_string_contents(appid))
	text = text.replace("{{ORIENTATION}}", _json_string_contents(orientation))
	text = text.replace("{{NAME}}", _json_string_contents(project_name))

	if not staged_key.is_empty():
		return _write_text_recorded(dst.get_base_dir(), staged_key, text)
	return _write_text(dst, text)


func _write_text_recorded(base_dir: String, relative_path: String, text: String) -> Error:
	var path := base_dir.path_join(relative_path)
	var dir := path.get_base_dir()
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if err != OK:
		return err
	var utf8 := text.to_utf8_buffer()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return FileAccess.get_open_error()
	f.store_buffer(utf8)
	var write_error := f.get_error()
	f.close()
	if write_error != OK:
		return write_error
	if _file_size(path) != utf8.size():
		return ERR_FILE_CORRUPT
	_staged_artifacts[relative_path] = {
		"size": utf8.size(),
		"sha256": _sha256_bytes(utf8),
	}
	return OK


func _write_text(path: String, text: String) -> Error:
	var dir := path.get_base_dir()
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if err != OK:
		return err
	var utf8 := text.to_utf8_buffer()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return FileAccess.get_open_error()
	f.store_buffer(utf8)
	var write_error := f.get_error()
	f.close()
	if write_error != OK:
		return write_error
	return OK if _file_size(path) == utf8.size() else ERR_FILE_CORRUPT


func _generate_placeholder_images(output_dir: String, logo_data: PackedByteArray = PackedByteArray()) -> Error:
	var images_dir := output_dir.path_join("images")
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(images_dir))
	if err != OK:
		return err

	if show_game_logo:
		var logo_dst := images_dir.path_join("logo.png")
		if not logo_data.is_empty():
			err = _write_buffer(logo_dst, logo_data)
			if err != OK:
				_log("[color=red]无法写入游戏 Logo：%s[/color]" % error_string(err))
				return err
			_staged_artifacts["images/logo.png"] = {
				"size": logo_data.size(),
				"sha256": _sha256_bytes(logo_data),
			}
			_log("  已写入自定义游戏 Logo → images/logo.png")
		elif not FileAccess.file_exists(logo_dst):
			var bundled := DEFAULT_GAME_LOGO
			if FileAccess.file_exists(bundled):
				var logo_copy := _copy_file_with_sha256(bundled, logo_dst)
				err = int(logo_copy.get("error", ERR_CANT_CREATE))
				if err != OK:
					return err
				_staged_artifacts["images/logo.png"] = {
					"size": int(logo_copy.size),
					"sha256": str(logo_copy.sha256),
				}
				_log("  已复制 Godot 图标 → logo.png")
			else:
				var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
				img.fill(Color(0.278, 0.549, 0.749))
				err = img.save_png(ProjectSettings.globalize_path(logo_dst))
				if err != OK:
					return err
				_log("  生成占位 logo.png")

	var bg_dst := images_dir.path_join("background.png")
	var splash_setting := str(ProjectSettings.get_setting("application/boot_splash/image", ""))
	if not splash_setting.is_empty():
		var splash_path := ResourceUID.ensure_path(splash_setting)
		var splash_data := FileAccess.get_file_as_bytes(splash_path) if not splash_path.is_empty() else PackedByteArray()
		if splash_data.is_empty() or Image.new().load_png_from_buffer(splash_data) != OK:
			_log("[color=red]无法读取工程启动图，请在项目设置中重新选择有效的 PNG：%s[/color]" % splash_setting)
			return ERR_INVALID_DATA
		err = _write_buffer(bg_dst, splash_data)
		if err != OK:
			_log("[color=red]无法写入小游戏加载背景：%s[/color]" % error_string(err))
			return err
		_staged_artifacts["images/background.png"] = {
			"size": splash_data.size(),
			"sha256": _sha256_bytes(splash_data),
		}
		_log("  已复制工程启动图 → images/background.png")
		return OK

	if not FileAccess.file_exists(bg_dst):
		var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.157, 0.173, 0.204))
		err = img.save_png(ProjectSettings.globalize_path(bg_dst))
		if err != OK:
			return err
		_log("  生成占位 background.png")
	return OK


func _write_buffer(path: String, data: PackedByteArray) -> Error:
	var dir := path.get_base_dir()
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if err != OK:
		return err
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return FileAccess.get_open_error()
	f.store_buffer(data)
	var write_error := f.get_error()
	f.close()
	if write_error != OK:
		return write_error
	return OK if _file_size(path) == data.size() else ERR_FILE_CORRUPT


static func _json_string_contents(value: String) -> String:
	var encoded := JSON.stringify(value)
	return encoded.substr(1, encoded.length() - 2) if encoded.length() >= 2 else ""


func _log(msg: String) -> void:
	if log_callback.is_valid():
		log_callback.call(msg)
	else:
		print("[MiniGame] ", msg)
