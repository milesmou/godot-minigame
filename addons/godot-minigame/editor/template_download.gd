@tool
extends RefCounted
## Finds and downloads the certified engine template for the running editor.
##
## certified_templates.json ships with the plugin and pins every release ZIP by
## SHA-256 (it is generated from support-matrix.json). A download reaches the
## importer only when its hash matches that pin; the importer then applies the
## same four-file template identity checks as a manual import.

const TemplateBundle = preload("res://addons/godot-minigame/editor/template_bundle.gd")
const CATALOG_PATH := "res://addons/godot-minigame/editor/certified_templates.json"
const CATALOG_SCHEMA := 1
const FIRST_MANIFEST_REVISION := 6
const DOWNLOAD_TIMEOUT_SECONDS := 600.0
const CATALOG_TIMEOUT_SECONDS := 30.0
const GITHUB_PROXY_PREFIX := "https://gh-proxy.com/"
const PROXY_TIMEOUT_SECONDS := 3.0
const DEFAULT_REPOSITORY := "milesmou/godot-minigame"
const DEFAULT_RELEASE_TAG := "templates"
const DEFAULT_MANIFEST_ASSET := "templates.json"
const REQUEST_HEADERS := ["User-Agent: godot-minigame"]

## The in-flight request, exposed so the dock can show progress.
var request: HTTPRequest
## A short, user-facing reason for the last failed download.
var last_error := ""


static func load_catalog(path: String = CATALOG_PATH) -> Array[Dictionary]:
	if not FileAccess.file_exists(path):
		return []
	return parse_catalog_text(FileAccess.get_file_as_string(path))


static func parse_catalog_text(text: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var json := JSON.new()
	if json.parse(text) != OK:
		return entries
	var parsed: Variant = json.data
	if not parsed is Dictionary or int(parsed.get("schema", 0)) != CATALOG_SCHEMA:
		return entries
	var repository := str(parsed.get("repository", ""))
	var default_tag := str(parsed.get("releaseTag", ""))
	var templates: Variant = parsed.get("templates", [])
	if not templates is Array:
		return entries
	for value in templates:
		if not value is Dictionary:
			continue
		var entry: Dictionary = (value as Dictionary).duplicate(true)
		if str(entry.get("repository", "")).is_empty():
			entry["repository"] = repository
		if str(entry.get("releaseTag", "")).is_empty() and not default_tag.is_empty():
			entry["releaseTag"] = default_tag
		if is_valid_entry(entry):
			entries.append(entry)
	return entries


static func remote_catalog_url(
	repository: String = DEFAULT_REPOSITORY,
	release_tag: String = DEFAULT_RELEASE_TAG,
	asset: String = DEFAULT_MANIFEST_ASSET,
) -> String:
	if release_tag.is_empty() or release_tag == "latest":
		return "https://github.com/%s/releases/latest/download/%s" % [repository, asset]
	return "https://github.com/%s/releases/download/%s/%s" % [repository, release_tag, asset]


static func proxied_url(url: String) -> String:
	if url.begins_with("https://github.com/") or url.begins_with("https://raw.githubusercontent.com/"):
		return GITHUB_PROXY_PREFIX + url
	return ""


func fetch_remote_catalog(host: Node, url: String = remote_catalog_url()) -> Array[Dictionary]:
	last_error = ""
	if not host.is_inside_tree():
		last_error = "获取默认模板清单需要一个已加入场景树的节点"
		return []
	return await _fetch_catalog_once(host, url, CATALOG_TIMEOUT_SECONDS)


func _fetch_catalog_once(host: Node, url: String, timeout_sec: float) -> Array[Dictionary]:
	last_error = ""
	request = HTTPRequest.new()
	request.timeout = timeout_sec
	request.max_redirects = 8
	request.use_threads = true
	host.add_child(request)
	var headers := PackedStringArray(REQUEST_HEADERS)
	headers.append("Accept: application/json, application/octet-stream, */*")
	var error := request.request(url, headers)
	if error != OK:
		last_error = "无法发起默认模板清单请求（错误 %d）" % error
		_finish("", false)
		return []
	var response: Array = await request.request_completed
	var result: int = response[0]
	var status_code: int = response[1]
	var body: PackedByteArray = response[3]
	_finish("", true)
	if result != HTTPRequest.RESULT_SUCCESS:
		last_error = "获取默认模板清单失败（HTTPRequest 结果 %d）" % result
		return []
	if status_code != 200:
		last_error = "默认模板源返回 HTTP %d（%s）" % [status_code, url]
		return []
	var entries := parse_catalog_text(body.get_string_from_utf8())
	if entries.is_empty():
		last_error = "默认模板清单格式无效或为空"
	return entries


static func is_valid_entry(entry: Dictionary) -> bool:
	if not _matches("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", str(entry.get("repository", ""))):
		return false
	if TemplateBundle.normalize_version(str(entry.get("godotVersion", ""))).is_empty():
		return false
	if not _is_full_commit(str(entry.get("godotCommit", ""))):
		return false
	var editor_commits: Variant = entry.get("editorCommits", [])
	if not editor_commits is Array:
		return false
	for commit in editor_commits:
		if not _is_full_commit(str(commit)):
			return false
	return (
		_matches("^[0-9A-Za-z._-]+$", str(entry.get("releaseTag", "")))
		and _matches("^[0-9A-Za-z._-]+\\.zip$", str(entry.get("asset", "")))
		and _matches("^[0-9a-f]{64}$", str(entry.get("sha256", "")))
	)


## Returns the catalog entry certified for this exact editor build, or an
## empty dictionary. Both the version and the commit must match, because the
## exporter rejects a template built for a different commit anyway.
static func find_for_editor(
	catalog: Array[Dictionary],
	editor_version: String,
	editor_commit: String,
	spine_version: String = "",
) -> Dictionary:
	var version := TemplateBundle.normalize_version(editor_version)
	if version.is_empty():
		return {}
	for entry in catalog:
		# Earlier certified archives contain only version.txt. Keep their editor aliases.
		if int(entry.get("templateRevision", 0)) < FIRST_MANIFEST_REVISION:
			continue
		var asset := str(entry.asset)
		if spine_version.is_empty():
			if asset.contains("_spine-"):
				continue
		elif not asset.contains("_spine-%s_" % spine_version):
			continue
		if TemplateBundle.normalize_version(str(entry.godotVersion)) != version:
			continue
		var accepted := TemplateBundle.commits_match(str(entry.godotCommit), editor_commit)
		for listed in entry.get("editorCommits", []):
			accepted = accepted or TemplateBundle.commits_match(str(listed), editor_commit)
		if accepted:
			return entry
	return {}


static func download_url(entry: Dictionary) -> String:
	return "https://github.com/%s/releases/download/%s/%s" % [
		entry.repository, entry.releaseTag, entry.asset,
	]


static func release_url(entry: Dictionary) -> String:
	return "https://github.com/%s/releases/tag/%s" % [entry.repository, entry.releaseTag]


static func download_path(entry: Dictionary) -> String:
	return OS.get_cache_dir().path_join("godot-minigame/downloads").path_join(str(entry.asset))


static func verify_sha256(path: String, expected: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	return FileAccess.get_sha256(path).to_lower() == expected.to_lower()


## Downloads `entry` to `destination` through an HTTPRequest parented to
## `host`. Returns OK only for a complete HTTP 200 body whose SHA-256 matches
## the pin; any other outcome deletes the partial file and sets last_error.
func download(host: Node, entry: Dictionary, destination: String) -> Error:
	last_error = ""
	if not host.is_inside_tree():
		last_error = "下载需要一个已加入场景树的节点"
		return ERR_UNCONFIGURED
	DirAccess.make_dir_recursive_absolute(destination.get_base_dir())
	if verify_sha256(destination, str(entry.sha256)):
		return OK
	var direct_url := download_url(entry)
	var proxy := proxied_url(direct_url)
	var attempts: Array[Dictionary] = []
	if not proxy.is_empty():
		attempts.append({"url": proxy, "proxy": true})
	attempts.append({"url": direct_url, "proxy": false})
	var last_code: Error = ERR_CANT_CONNECT
	for attempt in attempts:
		last_code = await _download_once(host, str(attempt.url), str(entry.sha256), destination, bool(attempt.proxy))
		if last_code == OK or last_code == ERR_SKIP:
			return last_code
		if bool(attempt.proxy):
			print("[godot-minigame] 加速源下载失败（%s），回退直连：%s" % [last_error, direct_url])
	return last_code


func _download_once(
	host: Node,
	url: String,
	expected_sha256: String,
	destination: String,
	is_proxy: bool,
) -> Error:
	last_error = ""
	_remove(destination)
	request = HTTPRequest.new()
	request.download_file = destination
	request.timeout = DOWNLOAD_TIMEOUT_SECONDS
	request.max_redirects = 8
	request.use_threads = true
	host.add_child(request)
	var headers := PackedStringArray(REQUEST_HEADERS)
	headers.append("Accept: application/octet-stream")
	var error := request.request(url, headers)
	if error != OK:
		last_error = "无法发起下载请求（错误 %d）" % error
		_finish(destination, false)
		return error
	var state := {"done": false, "timed_out": false, "response": []}
	var req := request
	req.request_completed.connect(func(res: int, code: int, _hdrs: PackedStringArray, _body: PackedByteArray) -> void:
		state.done = true
		state.response = [res, code], CONNECT_ONE_SHOT)
	var started_ms := Time.get_ticks_msec()
	var tree := host.get_tree()
	while not state.done:
		if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(req):
			_finish(destination, false)
			return ERR_SKIP
		if is_proxy and req.get_downloaded_bytes() <= 0 and Time.get_ticks_msec() - started_ms >= int(PROXY_TIMEOUT_SECONDS * 1000.0):
			state.timed_out = true
			req.cancel_request()
			break
		await tree.process_frame
	if state.timed_out:
		last_error = "加速源 3 秒无响应"
		_finish(destination, false)
		return ERR_TIMEOUT
	var result: int = state.response[0]
	var status_code: int = state.response[1]
	if result != HTTPRequest.RESULT_SUCCESS:
		last_error = "网络请求失败（HTTPRequest 结果 %d）" % result
		_finish(destination, false)
		return ERR_CANT_CONNECT
	if status_code != 200:
		last_error = "服务器返回 HTTP %d" % status_code
		_finish(destination, false)
		return ERR_FILE_NOT_FOUND
	if not verify_sha256(destination, expected_sha256):
		last_error = "下载文件的 SHA-256 与清单校验值不一致"
		_finish(destination, false)
		return ERR_FILE_CORRUPT
	_finish(destination, true)
	return OK


## Bytes received so far and the expected total (-1 while unknown).
func progress() -> Vector2i:
	if not is_instance_valid(request):
		return Vector2i(0, -1)
	return Vector2i(request.get_downloaded_bytes(), request.get_body_size())


func _finish(destination: String, keep_file: bool) -> void:
	if is_instance_valid(request):
		request.queue_free()
	request = null
	if not keep_file:
		_remove(destination)


static func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _is_full_commit(value: String) -> bool:
	return _matches("^[0-9a-f]{40}$", value)


static var _regex_cache: Dictionary = {}

static func _matches(pattern: String, value: String) -> bool:
	var regex: RegEx = _regex_cache.get(pattern)
	if regex == null:
		regex = RegEx.new()
		if regex.compile(pattern) != OK:
			return false
		_regex_cache[pattern] = regex
	return regex.search(value) != null
