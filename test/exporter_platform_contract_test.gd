extends SceneTree

const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")

var _failed := false
var _root := OS.get_temp_dir().path_join(
	"godot-mini-game-platform-contract-%d-%d" % [
		OS.get_process_id(), Time.get_ticks_usec(),
	]
)


func _assert_true(value: bool, message: String) -> void:
	if value:
		return
	push_error(message)
	_failed = true


func _write(path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		_assert_true(false, "cannot write fixture: %s" % path)
		return
	file.store_string(content)
	file.close()


func _copy(src: String, dst: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
	var input := FileAccess.open(src, FileAccess.READ)
	if not input:
		_assert_true(false, "cannot read fixture source: %s" % src)
		return
	var data := input.get_buffer(input.get_length())
	input.close()
	var output := FileAccess.open(dst, FileAccess.WRITE)
	if not output:
		_assert_true(false, "cannot copy fixture: %s" % dst)
		return
	output.store_buffer(data)
	output.close()


func _read(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return ""
	var content := file.get_as_text()
	file.close()
	return content


func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(_read(path))
	return parsed if parsed is Dictionary else {}


func _replace_instantiate_wasm_block(source: String, replacement: String) -> String:
	var candidates := [
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{try{Module[\"instantiateWasm\"](info,(mod,inst)=>{receiveInstance(mod,inst);resolve(mod.exports)})}catch(e){err(`Module.instantiateWasm callback failed with error: ${e}`);reject(e)}})}",
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{try{Module[\"instantiateWasm\"](info,(mod,inst)=>{resolve(receiveInstance(mod,inst))})}catch(e){err(`Module.instantiateWasm callback failed with error: ${e}`);reject(e)}})}",
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{Module[\"instantiateWasm\"](info,(mod,inst)=>{receiveInstance(mod,inst);resolve(mod.exports)})})}",
		"if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{Module[\"instantiateWasm\"](info,(mod,inst)=>{resolve(receiveInstance(mod,inst))})})}",
		"var instantiateWasm=Module[\"instantiateWasm\"];if(instantiateWasm){return new Promise(resolve=>{instantiateWasm(info,inst=>resolve(receiveInstance(inst)))})}",
		"var instantiateWasm=Module[\"instantiateWasm\"];if(instantiateWasm){return new Promise(resolve=>{instantiateWasm(info,(inst,mod)=>resolve(receiveInstance(inst,mod)))})}",
	]
	for candidate in candidates:
		if source.contains(candidate):
			return source.replace(candidate, replacement)
	return source


func _init() -> void:
	var exporter := Exporter.new()
	DirAccess.make_dir_recursive_absolute(_root)
	var bridge := _root.path_join("bridge.js")
	_write(bridge, "// bridge")
	Engine.set_meta("build_tools_minigame_files", func(host: String) -> Array:
		return [{"source": bridge, "target": "js/libs/test/" + host + ".js", "import": true}]
	)
	var staged := _root.path_join("with-plugin")
	var result := exporter._copy_platform_templates("wechat", staged, "test-client-key", "landscape")
	Engine.remove_meta("build_tools_minigame_files")
	_assert_true(result == OK, "stage plugin JS")
	_assert_true(FileAccess.get_file_as_string(staged.path_join("js/libs/test/wechat.js")) == "// bridge", "copy bridge")
	var game := FileAccess.get_file_as_string(staged.path_join("game.js"))
	_assert_true(game.contains('import "./adapter";\nimport "./js/libs/test/wechat.js";'), "bridge follows adapter")
	_assert_true(
		Array(Exporter.SUPPORTED_PLATFORMS) == ["wechat", "douyin", "tiktok"],
		"the exporter must expose all three native platforms",
	)
	var expected_contracts := {
		"wechat": {"api_namespace": "wx", "subpackage_field": "subpackages"},
		"douyin": {"api_namespace": "tt", "subpackage_field": "subPackages"},
		"tiktok": {
			"api_namespace": "TTMinis.game",
			"subpackage_field": "subpackages",
		},
	}

	for platform in Exporter.SUPPORTED_PLATFORMS:
		var output := _root.path_join("templates-" + platform)
		var error := exporter._copy_platform_templates(
			platform, output, "test-client-key", "landscape")
		_assert_true(error == OK, "%s templates should render" % platform)
		var runtime := _read(output.path_join("js/platform_runtime.js"))
		var source := _read(Exporter.TEMPLATES + platform + "/platform_runtime.js")
		_assert_true(not runtime.is_empty() and runtime == source, "%s must copy its runtime unchanged" % platform)
		var contract: Dictionary = Exporter.PLATFORM_CONTRACTS[platform]
		var expected_contract: Dictionary = expected_contracts[platform]
		_assert_true(
			str(contract.runtime_type) == "native"
			and str(contract.api_namespace) == str(expected_contract.api_namespace)
			and str(contract.subpackage_field)
			== str(expected_contract.subpackage_field),
			"%s exporter contract must match the certified provider" % platform,
		)
		var entry := _read(output.path_join("game.js"))
		_assert_true(
			entry.contains('PlatformRuntime.requirePlatform("%s"' % platform),
			"%s entrypoint must require its own provider" % platform,
		)
		var game_config := _read_json(output.path_join("game.json"))
		var expected_field := str(contract.subpackage_field)
		var forbidden_field := (
			"subPackages" if expected_field == "subpackages" else "subpackages")
		_assert_true(
			game_config.get(expected_field, null) is Array,
			"%s must use %s" % [platform, expected_field],
		)
		_assert_true(
			not game_config.has(forbidden_field),
			"%s must reject the other subpackage field casing" % platform,
		)
		var project_config := _read_json(output.path_join("project.config.json"))
		_assert_true(
			str(project_config.get("appid", "")) == "test-client-key",
			"%s project config must carry App ID / Client Key" % platform,
		)
		_assert_true(
			FileAccess.file_exists(output.path_join("project.private.config.json"))
			== bool(contract.requires_private_config),
			"%s private config requirement must match its contract" % platform,
		)
		_write(output.path_join("js/libs/godot.js"), "safe engine wrapper\n")
		_assert_true(
			exporter._validate_platform_configuration(output, platform) == OK,
			"%s rendered configuration should validate" % platform,
		)

	var wrong_case := _root.path_join("templates-tiktok/game.json")
	var wrong_config := _read_json(wrong_case)
	wrong_config["subPackages"] = wrong_config.get("subpackages", [])
	wrong_config.erase("subpackages")
	_write(wrong_case, JSON.stringify(wrong_config) + "\n")
	_assert_true(
		exporter._validate_platform_configuration(
			_root.path_join("templates-tiktok"), "tiktok") == ERR_INVALID_DATA,
		"TikTok must fail closed on camel-case subPackages",
	)

	var engine_source := OS.get_environment("GODOT_MINIGAME_TEST_JS")
	if engine_source.is_empty():
		engine_source = str(Exporter.get_template_status().get("template_directory", "")).path_join("godot.js")
	var engine_js := _read(engine_source)
	var import_key := RegEx.new()
	import_key.compile("[A-Za-z0-9_$]+:_godot_js_(eval|wrapper_interface_get|wrapper_create_cb)(?=[,}])")
	var imports := {}
	for entry in import_key.search_all(engine_js):
		imports[entry.get_string(1)] = entry.get_string().get_slice(":", 0)
	if imports.size() != 3:
		push_error("A matching mini-game template with JavaScriptBridge is required")
		quit(1)
		return
	var bridge_free_engine := _root.path_join("bridge-free-engine.js")
	_write(bridge_free_engine, engine_js.replace("GodotJSWrapper", "MissingBridge"))
	var messages: Array[String] = []
	exporter.log_callback = func(message: String) -> void: messages.append(message)
	_assert_true(
		not exporter._warn_if_template_lacks_js_bridge(engine_source),
		"the installed template has JavaScriptBridge and must not warn",
	)
	_assert_true(messages.is_empty(), "a template with JavaScriptBridge must log nothing")
	_assert_true(
		exporter._warn_if_template_lacks_js_bridge(bridge_free_engine),
		"an engine missing JavaScriptBridge must be reported before export",
	)
	_assert_true(
		messages.size() == 1 and messages[0].contains("[color=red]")
		and messages[0].contains("MiniGameSDK") and messages[0].contains("r2")
		and messages[0].contains("javascript_eval=no")
		and messages[0].contains("javascript_eval=yes"),
		"bridge pre-flight must log the build flag and how to replace the template",
	)
	exporter.log_callback = Callable()

	var tiktok_engine := _root.path_join("patched-tiktok.js")
	var eval_neighbor := "function miniGameEvalNeighbor(){return 42}"
	_write(
		tiktok_engine,
		engine_js
		.replace("var IDHandler", eval_neighbor + "var IDHandler")
		.replace(
			"function _godot_js_eval(",
			'Module["_godot_js_eval"]=_godot_js_eval;function _godot_js_eval(',
		),
	)
	var patch_error := exporter._patch_godot_js(tiktok_engine, "tiktok")
	_assert_true(patch_error == OK, "certified godot.js should patch for TikTok")
	var patched := _read(tiktok_engine)
	_assert_true(
		not patched.contains("eval(")
		and patched.contains('Module["_godot_js_eval"]=_godot_js_disabled')
		and not patched.contains('Module["_godot_js_eval"]=_godot_js_eval'),
		"TikTok engine output must strip eval( and redirect Module._godot_js_eval",
	)
	for marker in [
		'Module["copyFSToAdapter"]=',
		'Module["ensureFSDirectory"]=',
		'Module["getPersistentDirtyGeneration"]=',
		'{canOwn:true}',
		'GameGlobal.__adapter&&GameGlobal.__adapter.canvas',
		"copyFSToAdapter: function (adapter, roots)",
		"ensureFSDirectory: function (path)",
		"Engine.prototype['copyFSToAdapter']",
		"Engine.prototype['ensureFSDirectory']",
		"instantiateOperation.catch(reject)",
		"return operation;",
		str(imports.eval) + ":_godot_js_disabled",
		"GodotJSWrapper",
		str(imports.wrapper_interface_get) + ":_godot_js_wrapper_interface_get",
		str(imports.wrapper_create_cb) + ":_godot_js_wrapper_create_cb",
		eval_neighbor,
	]:
		_assert_true(patched.contains(marker), "patched engine missing: %s" % marker)
	_assert_true(
		patched.contains('var instantiateOperation=Module["instantiateWasm"]')
		or patched.contains("var instantiateOperation=instantiateWasm("),
		"patched engine must capture the instantiateWasm operation",
	)
	_assert_true(
		patched.contains("GodotAudio.ctx.audioWorklet?1:0")
		and not patched.contains("function _godot_audio_has_worklet(){return 0}"),
		"TikTok keeps the original audio driver check (ScriptProcessor crashed its client)",
	)
	var syntax_output: Array = []
	var syntax_exit := OS.execute(
		"node", ["--check", tiktok_engine], syntax_output, true)
	_assert_true(
		syntax_exit == 0,
		"patched TikTok engine must remain valid JavaScript: %s"
		% "\n".join(syntax_output),
	)
	_assert_true(
		exporter._patch_godot_js(tiktok_engine, "tiktok") == OK,
		"godot.js patching must be idempotent",
	)

	# Godot 4.7+ minifies wasm import keys; the eval import must still be found.
	var minified_engine := _root.path_join("patched-tiktok-minified.js")
	_write(minified_engine, engine_js.replace(
		str(imports.eval) + ":_godot_js_eval", "Zq:_godot_js_eval"))
	_assert_true(
		exporter._patch_godot_js(minified_engine, "tiktok") == OK,
		"TikTok patching must accept minified wasm import keys",
	)
	var minified_patched := _read(minified_engine)
	_assert_true(
		minified_patched.contains("Zq:_godot_js_disabled")
		and not minified_patched.contains("eval(")
		and minified_patched.contains("GodotJSWrapper"),
		"a minified eval import must be redirected while keeping the bridge",
	)

	# Emscripten 6 (Godot 4.8) probes globalThis for the host environment and
	# passes both instance and module to the instantiateWasm callback.
	var emscripten_6_engine := _root.path_join("patched-emscripten-6.js")
	var emscripten_6_env := "var ENVIRONMENT_IS_WEB=!!globalThis.window;var ENVIRONMENT_IS_WORKER=!!globalThis.WorkerGlobalScope;var ENVIRONMENT_IS_NODE=globalThis.process?.versions?.node&&globalThis.process?.type!=\"renderer\";"
	var emscripten_6_instantiate := "var instantiateWasm=Module[\"instantiateWasm\"];if(instantiateWasm){return new Promise(resolve=>{instantiateWasm(info,(inst,mod)=>resolve(receiveInstance(inst,mod)))})}"
	var emscripten_6_source := _replace_instantiate_wasm_block(
		engine_js.replace(
			"var ENVIRONMENT_IS_WEB=typeof window==\"object\";var ENVIRONMENT_IS_WORKER=typeof WorkerGlobalScope!=\"undefined\";var ENVIRONMENT_IS_NODE=typeof process==\"object\"&&process.versions?.node&&process.type!=\"renderer\";",
			emscripten_6_env,
		),
		emscripten_6_instantiate,
	)
	_assert_true(
		emscripten_6_source.contains(emscripten_6_env)
		and emscripten_6_source.contains(emscripten_6_instantiate),
		"fixture must exercise Emscripten 6 environment and instantiate anchors",
	)
	_write(emscripten_6_engine, emscripten_6_source)
	_assert_true(
		exporter._patch_godot_js(emscripten_6_engine, "wechat") == OK,
		"Emscripten 6 engines should patch",
	)
	var emscripten_6_patched := _read(emscripten_6_engine)
	_assert_true(
		emscripten_6_patched.contains(
			"var ENVIRONMENT_IS_WEB=typeof window==\"object\";"
			+ "var ENVIRONMENT_IS_WORKER=typeof WorkerGlobalScope!=\"undefined\";")
		and emscripten_6_patched.contains(
			"new Promise((resolve,reject)=>{var instantiateOperation="
			+ "instantiateWasm(info,(inst,mod)=>resolve("
			+ "receiveInstance(inst,mod)));"),
		"Emscripten 6 must use the scoped host shim and forward async rejection",
	)
	_assert_true(
		exporter._patch_godot_js(emscripten_6_engine, "wechat") == OK,
		"Emscripten 6 patching must be idempotent",
	)

	var wechat_engine := _root.path_join("patched-wechat.js")
	_copy(engine_source, wechat_engine)
	_assert_true(
		exporter._patch_godot_js(wechat_engine, "wechat") == OK,
		"certified godot.js should patch for WeChat",
	)
	_assert_true(
		_read(wechat_engine).contains("eval("),
		"the TikTok eval restriction must not silently change other platforms",
	)
	_assert_true(
		_read(wechat_engine).contains("function _godot_audio_has_worklet(){return 0}")
		and not _read(wechat_engine).contains("GodotAudio.ctx.audioWorklet?1:0"),
		"WeChat must not report the stubbed AudioWorklet as an audio driver",
	)

	# Godot 4.7 release templates build without Emscripten assertions, so the
	# instantiateWasm path has no try/catch. Rewrite the certified engine into
	# that shape and require the exporter to forward rejections there too.
	var assertion_free_engine := _root.path_join("assertion-free-engine.js")
	var assertion_free_instantiate := "if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{Module[\"instantiateWasm\"](info,(mod,inst)=>{receiveInstance(mod,inst);resolve(mod.exports)})})}"
	var assertion_free := _replace_instantiate_wasm_block(
		engine_js, assertion_free_instantiate)
	_assert_true(
		assertion_free.contains(assertion_free_instantiate)
		and not assertion_free.contains("Module.instantiateWasm callback failed"),
		"fixture must use the assertion-free instantiateWasm shape",
	)
	_write(assertion_free_engine, assertion_free)
	_assert_true(
		exporter._patch_godot_js(assertion_free_engine, "wechat") == OK,
		"assertion-free engines should patch",
	)
	_assert_true(
		_read(assertion_free_engine).contains(
			"var instantiateOperation=Module[\"instantiateWasm\"](info,(mod,inst)=>{receiveInstance(mod,inst);resolve(mod.exports)});if(instantiateOperation&&typeof instantiateOperation.then===\"function\")instantiateOperation.catch(reject)})}"),
		"assertion-free engines must forward instantiate rejections",
	)
	var assertion_free_syntax: Array = []
	_assert_true(
		OS.execute("node", ["--check", assertion_free_engine], assertion_free_syntax, true) == 0,
		"patched assertion-free engine must remain valid JavaScript",
	)
	_assert_true(
		exporter._patch_godot_js(assertion_free_engine, "wechat") == OK,
		"assertion-free patching must be idempotent",
	)

	# Godot 4.6 release templates retain Emscripten assertions while using
	# Godot's direct resolve(receiveInstance(...)) callback shape.
	var asserted_direct_engine := _root.path_join("asserted-direct-engine.js")
	var asserted_direct_instantiate := "if(Module[\"instantiateWasm\"]){return new Promise((resolve,reject)=>{try{Module[\"instantiateWasm\"](info,(mod,inst)=>{resolve(receiveInstance(mod,inst))})}catch(e){err(`Module.instantiateWasm callback failed with error: ${e}`);reject(e)}})}"
	var asserted_direct := _replace_instantiate_wasm_block(
		engine_js, asserted_direct_instantiate)
	_assert_true(
		asserted_direct.contains(asserted_direct_instantiate),
		"fixture must use the asserted direct instantiateWasm shape",
	)
	_write(asserted_direct_engine, asserted_direct)
	_assert_true(
		exporter._patch_godot_js(asserted_direct_engine, "wechat") == OK,
		"asserted direct-receive engines should patch",
	)
	_assert_true(
		_read(asserted_direct_engine).contains(
			"try{var instantiateOperation=Module[\"instantiateWasm\"](info,"
			+ "(mod,inst)=>{resolve(receiveInstance(mod,inst))});"
			+ "if(instantiateOperation&&typeof instantiateOperation.then===\"function\")"
			+ "instantiateOperation.catch(reject)}catch(e)"),
		"asserted direct-receive engines must forward instantiate rejections",
	)
	var asserted_direct_syntax: Array = []
	_assert_true(
		OS.execute("node", ["--check", asserted_direct_engine], asserted_direct_syntax, true) == 0,
		"patched asserted direct-receive engine must remain valid JavaScript",
	)
	_assert_true(
		exporter._patch_godot_js(asserted_direct_engine, "wechat") == OK,
		"asserted direct-receive patching must be idempotent",
	)

	var unknown_engine := _root.path_join("unknown-engine.js")
	_write(unknown_engine, "var Engine = {};\n")
	_assert_true(
		exporter._patch_godot_js(unknown_engine, "tiktok") == ERR_FILE_CORRUPT,
		"unknown engine wrappers must fail closed instead of skipping patches",
	)

	exporter._rm_rf(_root)
	if _failed:
		quit(1)
		return
	print("exporter_platform_contract_test.gd: ok")
	quit(0)
