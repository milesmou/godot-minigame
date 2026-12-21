extends SceneTree
## Verifies that the exporter natively supports both static (dlink_enabled=false)
## and dynamic-linking (dlink_enabled=true) templates, including automatic
## Web GDExtension discovery, dylink.0 header extraction, callback WASM
## synthesis, and manifest ownership validation.

const Exporter = preload("res://addons/godot-minigame/editor/exporter.gd")
const OutputGuard = preload("res://addons/godot-minigame/editor/output_guard.gd")
const TemplateBundle = preload("res://addons/godot-minigame/editor/template_bundle.gd")

var _failed := false
var _root := OS.get_temp_dir().path_join(
	"godot-mini-game-dlink-test-%d-%d" % [
		OS.get_process_id(), Time.get_ticks_usec(),
	]
)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		return
	push_error("ASSERT FAILED: " + msg)
	_failed = true


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		_assert(false, "Cannot write fixture: %s" % path)
		return
	file.store_string(text)
	file.close()


func _write_bytes(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		_assert(false, "Cannot write binary fixture: %s" % path)
		return
	file.store_buffer(bytes)
	file.close()


func _make_dylink_wasm(memory_size: int) -> PackedByteArray:
	var dylink_name := PackedByteArray([8])
	dylink_name.append_array("dylink.0".to_utf8_buffer())
	var mem_info := PackedByteArray([1, 4])
	mem_info.append_array(Exporter._wasm_uleb(memory_size))
	mem_info.append_array(PackedByteArray([0, 0, 0]))
	var custom_payload := PackedByteArray()
	custom_payload.append_array(dylink_name)
	custom_payload.append_array(mem_info)
	var wasm := PackedByteArray([0, 97, 115, 109, 1, 0, 0, 0])
	wasm.append_array(Exporter._wasm_section(0, custom_payload))
	return wasm


func _init() -> void:
	var exporter := Exporter.new()
	DirAccess.make_dir_recursive_absolute(_root)

	# 1. Verify pure-GDScript dylink.0 header extraction and rejection of invalid binaries.
	var valid_wasm := _root.path_join("valid.wasm")
	var valid_bytes := _make_dylink_wasm(16)
	_write_bytes(valid_wasm, valid_bytes)
	var extracted := Exporter._extract_wasm_dylink_header(valid_wasm)
	_assert(extracted.size() == valid_bytes.size(), "dylink.0 header length must match full custom section")
	_assert(extracted.slice(0, 8) == [0, 97, 115, 109, 1, 0, 0, 0], "dylink.0 header must start with WASM magic")

	var static_wasm := _root.path_join("static.wasm")
	_write_bytes(static_wasm, PackedByteArray([0, 97, 115, 109, 1, 0, 0, 0, 1, 1, 0]))
	_assert(
		Exporter._extract_wasm_dylink_header(static_wasm).is_empty(),
		"non-dlink WASM without dylink.0 section must be rejected",
	)

	# 2. Verify callback WASM binary synthesis compiles and runs in Node WebAssembly.
	var glue_sigs := 'foo.sig="vi";bar.sig="iii";baz.sig="pjp";qux.sig="df";'
	var counts := Exporter._collect_dlink_callback_counts(glue_sigs)
	_assert(int(counts.get("vi", 0)) == 4, "vi signature should reserve 4 slots")
	_assert(int(counts.get("iii", 0)) == 4, "iii signature should reserve 4 slots")
	_assert(int(counts.get("iji", 0)) == 4, "p pointer signature must normalize to i")
	_assert(int(counts.get("df", 0)) == 4, "df signature should reserve 4 slots")
	var cb_wasm_path := _root.path_join("callbacks.wasm")
	var cb_bytes := Exporter._build_dlink_callbacks_wasm(counts)
	_assert(cb_bytes.size() > 32, "synthesized callback WASM must be non-empty")
	_write_bytes(cb_wasm_path, cb_bytes)
	var cb_verify_script := _root.path_join("verify_callbacks.cjs")
	_write_text(cb_verify_script, """const fs = require('node:fs');
const bytes = fs.readFileSync(process.argv[2]);
const mod = new WebAssembly.Module(bytes);
const imports = {};
for (const imp of WebAssembly.Module.imports(mod)) {
  if (imp.name.startsWith('iii_')) imports[imp.name] = (a, b) => a + b;
  else if (imp.name.startsWith('iji_')) imports[imp.name] = (a, b) => Number(a) + b;
  else if (imp.name.startsWith('df_')) imports[imp.name] = (f) => f * 2.0;
  else imports[imp.name] = () => {};
}
const inst = new WebAssembly.Instance(mod, { e: imports });
if (inst.exports.iii_0(19, 23) !== 42) throw new Error('iii_0 failed');
if (inst.exports.iji_0(10n, 5) !== 15) throw new Error('iji_0 failed');
if (Math.abs(inst.exports.df_0(2.5) - 5.0) > 1e-6) throw new Error('df_0 failed');
inst.exports.vi_0(1);
""")
	var node_out: Array = []
	var node_exit := OS.execute("node", [cb_verify_script, cb_wasm_path], node_out, true)
	_assert(node_exit == 0, "synthesized callback WASM must instantiate and dispatch in WebAssembly: %s" % "\n".join(node_out))

	# 3. Verify project Web GDExtension discovery (plain .wasm and sibling .wasm.br).
	var ext_project := _root.path_join("ext-project")
	var probe_wasm_bytes := _make_dylink_wasm(32)
	_write_bytes(ext_project.path_join("bin/web/libprobe.wasm"), probe_wasm_bytes)
	_write_text(ext_project.path_join("bin/probe.gdextension"), """[configuration]
entry_symbol = "probe_init"
[libraries]
web.template_release.wasm32.nothreads = "res://bin/web/libprobe.wasm"
""")
	_write_text(ext_project.path_join(".godot/extension_list.cfg"), "res://bin/probe.gdextension\n")
	var discovered := Exporter._collect_project_web_gdextensions(ext_project, false)
	_assert(discovered.size() == 1, "should discover 1 Web GDExtension")
	if discovered.size() == 1:
		_assert(str(discovered[0].request) == "libprobe.wasm", "request must use basename")
		_assert(str(discovered[0].source_path).ends_with("libprobe.wasm"), "without .br sibling, source should be .wasm")

	_write_bytes(ext_project.path_join("bin/web/libprobe.wasm.br"), PackedByteArray([1, 2, 3, 4]))
	var discovered_br := Exporter._collect_project_web_gdextensions(ext_project, false)
	_assert(
		discovered_br.size() == 1 and str(discovered_br[0].source_path).ends_with("libprobe.wasm.br"),
		"when a sibling .wasm.br exists, exporter should prefer the compressed artifact",
	)

	# 4. Verify _prepare_dlink_runtime stages the GDExtension, updates __godotDlink,
	#    synthesizes callbacks.wasm, passes node --check, and stays idempotent.
	var dlink_stage := _root.path_join("dlink-stage")
	var main_header := Array(_make_dylink_wasm(4))
	var side_header := Array(_make_dylink_wasm(8))
	var initial_meta := {
		"schema": 1,
		"modules": [
			{"request": "engine/godot.wasm", "path": "engine/godot.wasm.br", "header": main_header},
			{"request": "engine/godot.side.wasm", "path": "engine/godot.side.wasm.br", "header": side_header},
		],
	}
	var meta_json := JSON.stringify(initial_meta)
	var sample_dlink_glue := "\n".join([
		"async function Godot(moduleArg={}){var Module=moduleArg;",
		'var fn={};fn.sig="vi";',
		"var convertJsFunctionToWasm=(func,sig)=>{var wrappedFunc=func;return wrappedFunc;};",
		"function allocSlot(){if(!(err instanceof TypeError)){throw err}var wrapped=convertJsFunctionToWasm(func,sig);return wasmTable.grow(1);}",
		"function mapAll(){updateTableMap(0,wasmTable.length);}",
		"function loadSide(metadata){var base=metadata.tableSize?wasmTable.length:0;wasmTable.grow(metadata.tableSize);return base;}",
		"return Module;}",
		Exporter.DLINK_METADATA_BEGIN,
		";(function(m){GameGlobal.__godotDlink=m;})(%s);" % meta_json,
		"%s%s */" % [Exporter.DLINK_METADATA_MARKER, meta_json],
		Exporter.DLINK_METADATA_END,
		"",
	])
	var glue_path := dlink_stage.path_join("js/libs/godot.js")
	_write_text(glue_path, sample_dlink_glue)
	exporter.gdextension_project_root = ext_project
	var prep_err := exporter._prepare_dlink_runtime(dlink_stage, glue_path)
	_assert(prep_err == OK, "_prepare_dlink_runtime should succeed on valid dlink fixture: %s" % error_string(prep_err))
	_assert(
		FileAccess.file_exists(dlink_stage.path_join(Exporter.DLINK_CALLBACKS_FILE)),
		"dlink runtime prep must emit engine/godot.dlink.callbacks.wasm",
	)
	_assert(
		FileAccess.file_exists(dlink_stage.path_join("engine/libprobe.wasm.br")),
		"dlink runtime prep must stage project GDExtension into engine/",
	)
	var patched_glue := FileAccess.get_file_as_string(glue_path)
	var updated_meta := Exporter._extract_dlink_metadata(patched_glue)
	_assert(
		updated_meta.get("modules", []).size() == 3,
		"dlink metadata must contain main, side, and project GDExtension modules",
	)
	_assert(
		updated_meta.get("gdextensionLibs", []) == ["libprobe.wasm"],
		"dlink metadata must list staged GDExtension request names in gdextensionLibs",
	)
	var syntax_out: Array = []
	_assert(
		OS.execute("node", ["--check", glue_path], syntax_out, true) == 0,
		"patched dlink godot.js must pass node --check: %s" % "\n".join(syntax_out),
	)
	_assert(
		exporter._prepare_dlink_runtime(dlink_stage, glue_path) == OK,
		"_prepare_dlink_runtime must remain idempotent",
	)

	# 5. Verify static template warns when the project contains a Web GDExtension.
	var warnings: Array[String] = []
	exporter.log_callback = func(message: String) -> void: warnings.append(message)
	var static_bundle := TemplateBundle.new()
	static_bundle.dynamic_linking = false
	static_bundle.spine_version = ""
	exporter._warn_if_static_export_has_web_gdextensions(static_bundle)
	_assert(
		warnings.size() == 1 and warnings[0].contains("dlink_enabled=yes") and warnings[0].contains("libprobe.wasm"),
		"static export should warn when Web GDExtensions are present",
	)
	exporter.log_callback = Callable()

	exporter._rm_rf(_root)
	if _failed:
		quit(1)
		return
	print("exporter_dlink_test.gd: ok")
	quit(0)
