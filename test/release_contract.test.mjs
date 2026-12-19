import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const projectRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const read = (relativePath) => fs.readFileSync(path.join(projectRoot, relativePath), "utf8");
const walkFiles = (directory) => fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
  const entryPath = path.join(directory, entry.name);
  return entry.isDirectory() ? walkFiles(entryPath) : [entryPath];
});

const pluginConfig = read("addons/godot-minigame/plugin.cfg");
const supportMatrix = JSON.parse(read("support-matrix.json"));
const bundledAddonFiles = walkFiles(path.join(projectRoot, "addons", "godot-minigame"))
  .map((file) => path.relative(projectRoot, file).replaceAll("\\", "/"));
for (const bundledFile of bundledAddonFiles) {
  assert.doesNotMatch(
    bundledFile,
    /(?:^|\/)(?:editor\/engine|upstream_templates|external_templates)\//,
    "the plugin source must not contain installed engine templates",
  );
  assert.doesNotMatch(
    bundledFile,
    /(?:^|\/)(?:godot\.js|godot\.wasm|godot\.wasm\.br|godot\.side\.wasm\.br|template\.json|godot_minigame_template_[^/]+\.zip)$/,
    "engine template binaries and bundles must be distributed outside the plugin",
  );
}
assert.ok(
  !fs.existsSync(path.join(projectRoot, "addons", "spine-godot-minigame")),
  "Spine integration must live in godot-minigame",
);
assert.ok(fs.existsSync(path.join(projectRoot, "addons", "godot-minigame", "editor/SPINE_LICENSE.txt")));
assert.ok(fs.existsSync(path.join(projectRoot, "addons", "godot-minigame", "editor/SPINE_LICENSE_4.2.txt")));
const pluginVersion = pluginConfig.match(/^version="([^"]+)"$/m)?.[1];

assert.ok(pluginVersion, "plugin.cfg must declare a version");
assert.equal(
  supportMatrix.pluginVersion,
  pluginVersion,
  "support-matrix.json and plugin.cfg must describe the same release",
);
assert.equal(supportMatrix.requiresExactEngineTemplate, true);
assert.ok(Number.isInteger(supportMatrix.templateSchema) && supportMatrix.templateSchema > 0);
assert.ok(Number.isInteger(supportMatrix.outputManifestSchema) && supportMatrix.outputManifestSchema > 0);
assert.ok(Array.isArray(supportMatrix.certified) && supportMatrix.certified.length > 0);
const expectedPlatforms = ["douyin", "tiktok", "wechat"];
assert.deepEqual(
  Object.keys(supportMatrix.platformContracts || {}).sort(),
  expectedPlatforms,
  "support matrix must define exactly the three exported platforms",
);
const { wechat: wechatContract, douyin: douyinContract, tiktok: tiktokContract } = supportMatrix.platformContracts;
assert.equal(wechatContract.runtimeType, "native");
assert.equal(wechatContract.apiNamespace, "wx");
assert.equal(wechatContract.subpackageField, "subpackages");
assert.equal(douyinContract.runtimeType, "native");
assert.equal(douyinContract.apiNamespace, "tt");
assert.equal(douyinContract.subpackageField, "subPackages");
assert.equal(tiktokContract.runtimeType, "native");
assert.equal(tiktokContract.supportTier, "beta");
assert.equal(tiktokContract.apiNamespace, "TTMinis.game");
assert.equal(tiktokContract.subpackageField, "subpackages");
assert.equal(tiktokContract.devtool, "ttmg");
assert.equal(tiktokContract.devtoolVersion, "0.4.1-beta.wasm1");
assert.match(tiktokContract.minimumClientVersion, /^\d+\.\d+\.\d+$/);
assert.ok(
  tiktokContract.minimumClientVersion.localeCompare(
    "43.4.0", undefined, { numeric: true, sensitivity: "base" },
  ) >= 0,
  "TikTok native WebAssembly support requires client 43.4.0 or newer",
);
for (const target of supportMatrix.certified) {
  assert.match(target.godotVersion, /^\d+\.\d+\.\d+\.[A-Za-z0-9]+$/);
  assert.match(target.godotCommit, /^[0-9a-f]{40}$/i);
  assert.match(target.emscriptenVersion, /^\d+\.\d+\.\d+$/);
  assert.equal(target.profile, "full");
  assert.equal(target.target, "release");
  assert.deepEqual(
    Object.keys(target.platforms || {}).sort(),
    expectedPlatforms,
    "every certification row must classify all exported platforms",
  );
  assert.equal(target.template.source, "release");
  if (target.template.source === "release") {
    assert.match(target.template.releaseTag, /^[0-9A-Za-z._-]+$/);
    assert.match(target.template.asset, /^[0-9A-Za-z._-]+\.zip$/);
  }
  for (const editorCommit of target.godotEditorCommits ?? []) {
    assert.match(editorCommit, /^[0-9a-f]{40}$/, "editor commits must be full lowercase commits");
    assert.notEqual(editorCommit, target.godotCommit, "editor commits list only commits that differ from the source");
  }
}

const runtimeSource = read("addons/godot-minigame/editor/templates/common/js/platform_provider.js");
const sdkSource = read("addons/godot-minigame/editor/templates/common/js/libs/sdk.js");
const gdSdkSource = read("addons/godot-minigame/runtime/MiniGameSDK.gd");
const templateBundleSource = read("addons/godot-minigame/editor/template_bundle.gd");
const outputGuardSource = read("addons/godot-minigame/editor/output_guard.gd");
const runtimeAbi = Number(runtimeSource.match(/const BRIDGE_ABI_VERSION = (\d+);/)?.[1]);
const gdAbi = Number(gdSdkSource.match(/const BRIDGE_ABI_VERSION := (\d+)/)?.[1]);
const templateAbi = Number(templateBundleSource.match(/const BRIDGE_ABI := (\d+)/)?.[1]);
const templateSchema = Number(templateBundleSource.match(/const SCHEMA_VERSION := (\d+)/)?.[1]);
const outputManifestSchema = Number(outputGuardSource.match(/const SCHEMA_VERSION := (\d+)/)?.[1]);
assert.ok(Number.isInteger(runtimeAbi) && runtimeAbi > 0, "runtime Bridge ABI must be explicit");
assert.equal(runtimeAbi, supportMatrix.bridgeAbi, "runtime and support matrix Bridge ABI must match");
assert.equal(gdAbi, runtimeAbi, "GDScript consumer and JavaScript Bridge ABI must match");
assert.equal(templateAbi, runtimeAbi, "template contract and runtime Bridge ABI must match");
assert.equal(templateSchema, supportMatrix.templateSchema, "runtime and support matrix template schemas must match");
assert.equal(outputManifestSchema, supportMatrix.outputManifestSchema, "runtime and support matrix output manifest schemas must match");
const expectedBridgeGlobal = `godotMiniGameBridgeV${runtimeAbi}`;
assert.equal(
  sdkSource.match(/const BRIDGE_GLOBAL_NAME = "([^"]+)";/)?.[1],
  expectedBridgeGlobal,
  "JavaScript Bridge namespace must carry its ABI major",
);
assert.equal(
  gdSdkSource.match(/const BRIDGE_GLOBAL_NAME := "([^"]+)"/)?.[1],
  expectedBridgeGlobal,
  "GDScript Bridge namespace must carry its ABI major",
);
assert.ok(gdSdkSource.includes("candidate.validateBridge("), "GDScript must perform an ABI handshake");
assert.ok(gdSdkSource.includes("bridge_initialization_failed.emit"));

const loaderSource = read("addons/godot-minigame/editor/templates/common/js/loader.js");
const adapterSource = read("addons/godot-minigame/editor/templates/common/adapter.js");
assert.ok(loaderSource.includes("this._loadPromise = this._loadOnce()"));
assert.ok(loaderSource.includes("dispose()"));
assert.ok(
  !loaderSource.includes("_canvas.width =") && !loaderSource.includes("_canvas.height ="),
  "the loader must not overwrite the adapter-owned high-DPI backing store",
);
assert.ok(
  adapterSource.includes("_winInfo.pixelRatio ?? _winInfo.devicePixelRatio ?? 1"),
  "the adapter must derive its backing scale from the host-reported DPR",
);
const projectConfig = read("project.godot");
// Validate the committed CI/test fixture, never a developer's ignored preset.
const exportPresets = read("test/fixtures/web_export_presets.cfg");
assert.ok(projectConfig.includes('window/stretch/mode="canvas_items"'));
assert.ok(projectConfig.includes('window/stretch/aspect="keep_width"'));
assert.ok(
  !projectConfig.includes("window/dpi/allow_hidpi=false"),
  "the project must keep Godot's high-DPI default enabled",
);
assert.ok(exportPresets.includes("html/canvas_resize_policy=2"));
for (const [platform, expected] of [
  ["wechat", "wechat"],
  ["douyin", "douyin"],
  ["tiktok", "tiktok"],
]) {
  const entry = read(`addons/godot-minigame/editor/templates/${platform}/game.js`);
  assert.ok(
    entry.includes(`PlatformRuntime.requirePlatform("${expected}"`),
    `${platform} entrypoint must reject the wrong provider`,
  );
}

const buildWorkflow = read(".github/workflows/build-template.yml");
const templateBuildScript = read("addons/godot-minigame/editor/build_tools/build_wasm_template.sh");
const verifier = read("addons/godot-minigame/editor/build_tools/verify_wasm_template.sh");
const bridgeVerifier = read("addons/godot-minigame/editor/build_tools/verify_wasm_bridge.cjs");
const templateReleaseScript = read("scripts/build_minigame_release.py");
const templateReleaseWorkflow = read(".github/workflows/release-templates.yml");
const packageMinigameScript = read("scripts/package_minigame.cjs");
for (const requiredFlag of [
  "optimize=size_extra",
  "lto=full",
  "wasm_simd=no",
  "threads=no",
  "dlink_enabled=no",
  "javascript_eval=yes",
]) {
  assert.ok(buildWorkflow.includes(requiredFlag), `template build must include ${requiredFlag}`);
  assert.ok(templateBuildScript.includes(requiredFlag), `local template build must include ${requiredFlag}`);
}
assert.ok(
  !buildWorkflow.includes("dlink_enabled=yes") && !templateBuildScript.includes("dlink_enabled=yes"),
  "official template builds must keep dynamic linking disabled",
);
assert.ok(
  !buildWorkflow.includes("use_closure_compiler") && !templateBuildScript.includes("use_closure_compiler"),
  "static template builds must not depend on the dlink Closure workaround",
);
assert.ok(!buildWorkflow.includes("use_exceptions=yes"), "unsupported pseudo-profile flags must not return");
assert.ok(
  verifier.includes("VALIDATE_FLAGS=(--disable-simd)"),
  "the shared template verifier must reject SIMD",
);
assert.ok(
  !buildWorkflow.includes("--disable-threads") && !buildWorkflow.includes("--disable-exceptions"),
  "WABT keeps threads/exceptions disabled by default and has no disable flags for them",
);
assert.ok(
  buildWorkflow.includes("scripts/verify_wasm_template.sh"),
  "CI and local builds must use the same template verifier",
);
assert.ok(buildWorkflow.includes(".bridgeAbi"), "bridge ABI must come from support-matrix.json");
assert.ok(buildWorkflow.includes(".templateSchema"), "template schema must come from support-matrix.json");
assert.ok(buildWorkflow.includes("Template revision must be a positive integer"));
assert.ok(
  buildWorkflow.includes(
    "template-${GODOT_TAG}-emsdk-${EMSDK_VERSION}-2d-full-release-abi-${bridge_abi}-r${TEMPLATE_REVISION}",
  ),
  "immutable release tags must cover every independent build input",
);
assert.ok(buildWorkflow.includes("git ls-remote --tags origin"));
assert.ok(buildWorkflow.includes("touch -t 198001010000"));
assert.ok(buildWorkflow.includes("pip install scons==4.9.1"));
assert.ok(!buildWorkflow.includes("head -1"), "CI must reject ambiguous stale build artifacts");
for (const requiredStaticFile of [
  "godot.js",
  "godot.wasm.br",
  "template.json",
]) {
  assert.ok(
    buildWorkflow.includes(requiredStaticFile),
    `built template bundle must include ${requiredStaticFile}`,
  );
  assert.ok(
    verifier.includes(requiredStaticFile),
    `shared template verifier must support ${requiredStaticFile}`,
  );
}
assert.ok(
  !buildWorkflow.includes("godot.side.wasm"),
  "CI must not extract or ship a dynamic-link side module for official templates",
);
assert.ok(
  buildWorkflow.includes("scripts/package_minigame.cjs template-package --static"),
  "CI template builds must use the shared static packager",
);
assert.ok(
  !buildWorkflow.includes("version.txt") && !buildWorkflow.includes("GODOT_COPYRIGHT.txt"),
  "the three-file static bundle carries identity in template.json only",
);
const spineWorkflow = read(".github/workflows/build-spine.yml");
assert.ok(!templateReleaseScript.includes('args.version != "4.7.2.stable"'));
assert.ok(templateReleaseScript.includes("patch_longjmp(source_dir)"));
assert.ok(
  templateReleaseWorkflow.includes("force_rebuild:"),
  "template release workflow must expose a full-rebuild switch",
);
assert.ok(
  templateReleaseWorkflow.includes("matrix_args+=(--force)"),
  "full-rebuild switch must force every configured template into the build matrix",
);
assert.ok(
  templateReleaseWorkflow.includes("cancel-in-progress: false"),
  "template releases must not publish concurrently",
);
assert.ok(spineWorkflow.includes('default: "4.8.stable"'));
assert.ok(spineWorkflow.includes('matrix --versions "$GODOT_VERSION"'));
assert.ok(spineWorkflow.includes('build --version "$GODOT_VERSION"'));
assert.ok(spineWorkflow.includes('emsdk install "$sdk"'));
for (const requiredStaticContract of [
  'REVISION = 7',
  '"optimize=size_extra"',
  '"lto=full"',
  '"dlink_enabled=no"',
  '"bundleFormat": "template_json_v1"',
  'def patch_longjmp',
  '"--disable-exception-handling"',
  'wasm_files = ("godot.wasm",)',
  '["node", str(PACK_SCRIPT), str(stage), "--static"]',
  'spine_version if args.spine else "static"',
  'name + ".br" for name in wasm_files',
]) {
  assert.ok(
    templateReleaseScript.includes(requiredStaticContract),
    `release builder must enforce ${requiredStaticContract}`,
  );
}
assert.ok(
  !templateReleaseScript.includes("use_closure_compiler=yes")
  && !templateReleaseScript.includes("godot.side.wasm"),
  "official release builds must not enable Closure or produce a dlink side module",
);
assert.ok(
  !buildWorkflow.includes("-fwasm-exceptions") && !templateBuildScript.includes("-fwasm-exceptions"),
  "static builds must always enforce Emscripten longjmp instead of preserving dlink Wasm exceptions",
);
assert.ok(
  verifier.includes('if [ "$DLINK" = true ]') && verifier.includes("--enable-exception-handling"),
  "the shared verifier may keep optional dlink compatibility without affecting static bundles",
);
for (const requiredPackagerContract of [
  "dylink.0",
  "godot.wasm.br",
  "godot.side.wasm.br",
  "__godotDlink",
]) {
  assert.ok(
    packageMinigameScript.includes(requiredPackagerContract),
    `dlink packager must enforce ${requiredPackagerContract}`,
  );
}
assert.ok(
  templateBundleSource.includes("DYNAMIC_LINKING_FILE"),
  "template bundles must resolve the optional side WASM artifact",
);
assert.ok(
  outputGuardSource.includes("dynamic_linking"),
  "output ownership must record dynamic-linking provenance",
);
for (const source of [buildWorkflow, templateBuildScript]) {
  assert.ok(
    source.includes("javascript_eval=yes") && !source.includes("javascript_eval=no"),
    "template builds must enable JavaScriptBridge for MiniGameSDK; TikTok strips eval at export time",
  );
  assert.ok(
    source.includes("godot.web.template_release.wasm32*.zip"),
    "templates must take godot.js from Godot's packaged web template, not the raw Emscripten module",
  );
}
assert.ok(
  buildWorkflow.includes("--latest=true"),
  "validated engine-template releases must be eligible for releases/latest",
);
assert.ok(
  !fs.existsSync(path.join(projectRoot, ".github", "workflows", "release-plugin.yml")),
  "GitHub Releases must publish engine templates, never the plugin itself",
);
assert.ok(
  buildWorkflow.includes("scripts/official_editor_commit.sh"),
  "CI must read editor commits from the verified official editor build",
);
assert.ok(
  bridgeVerifier.includes('engine.includes("Engine.prototype")')
  && bridgeVerifier.includes('engine.includes("copyToFS")')
  && bridgeVerifier.includes('engine.includes("GodotJSWrapper")'),
  "the shared verifier must reject a godot.js without the Engine and JavaScriptBridge wrappers",
);
assert.match(
  buildWorkflow,
  /template_revision:[\s\S]*?default: "7"/,
  "CI must default to revision 7 so the static rebuild gets new immutable tags",
);

const smokeWorkflow = read(".github/workflows/smoke-test-export.yml");
assert.ok(smokeWorkflow.includes("js/libs/godot.js"));
assert.ok(!smokeWorkflow.includes("engine/godot.js"));
assert.ok(smokeWorkflow.includes("test/*.test.mjs"), "CI must execute every JavaScript test file");
assert.ok(smokeWorkflow.includes("test/*_test.gd"), "CI must execute every GDScript test file");
assert.ok(
  smokeWorkflow.includes("--retry 5 --retry-delay 5 --retry-all-errors")
  && !smokeWorkflow.includes("curl -fsSL -o"),
  "CI downloads must retry transient network failures with bounded timeouts",
);
assert.ok(smokeWorkflow.includes("validate_flags=(--disable-simd)"));
assert.ok(
  !smokeWorkflow.includes("--enable-exception-handling"),
  "the smoke matrix must validate the static template without dlink Wasm exceptions",
);
assert.ok(smokeWorkflow.includes('(.required_files | index("engine/godot.side.wasm.br") == null)'));
assert.ok(smokeWorkflow.includes('(.required_files | index("engine/godot.dlink.callbacks.wasm") == null)'));
assert.ok(smokeWorkflow.includes('EXPECTED_DYNAMIC_LINKING: "false"'));
assert.ok(smokeWorkflow.includes(".template.dynamic_linking == false"));
assert.ok(
  smokeWorkflow.includes('if [ "$main_size" -le 0 ] || [ "$main_size" -lt 1048576 ] || [ "$main_size" -gt 15728640 ]'),
  "the static size gate must evaluate the single compressed engine module",
);
assert.ok(smokeWorkflow.includes("fromJSON(needs.matrix.outputs.export_matrix)"));
assert.ok(smokeWorkflow.includes(".certified[] as $target"));
assert.ok(smokeWorkflow.includes("Install certified release template"));
for (const identityField of [
  "godotCommit",
  "emscriptenVersion",
  "templateRevision",
  "bridgeAbi",
  "templateSchema",
  "outputManifestSchema",
  "devtoolVersion",
]) {
  assert.ok(smokeWorkflow.includes(identityField), `smoke matrix must carry ${identityField}`);
}
assert.ok(smokeWorkflow.includes("Verify selected certified template identity"));
assert.ok(
  smokeWorkflow.includes("res://test/ci_verify_template_identity.gd"),
  "CI must run the checked-in template identity verifier",
);
assert.ok(smokeWorkflow.includes("Verify exported certified identity"));
assert.ok(smokeWorkflow.includes("ttmg-pack"), "TikTok exports must run the pinned DevTool package checks");
assert.ok(
  smokeWorkflow.includes('require("/tmp/ttmg-cli/node_modules/@ttmg/cli/package.json").version'),
  "Linux CI must validate the pinned CLI package without loading its macOS/Windows-only entry",
);
assert.ok(
  !smokeWorkflow.includes("node_modules/.bin/ttmg --version"),
  "Linux CI must not execute the platform-restricted ttmg CLI",
);
assert.ok(smokeWorkflow.includes('actual_pack_version" = "0.4.8"'));
assert.ok(smokeWorkflow.includes("level === 'error'"));
assert.ok(
  smokeWorkflow.includes('".github/workflows/*.yml"'),
  "changes to any release workflow must exercise the smoke suite",
);

const deployWorkflow = read(".github/workflows/deploy-pages.yml");
assert.ok(deployWorkflow.includes("pull_request:"), "website changes must be tested on pull requests");
assert.ok(deployWorkflow.includes('"website/**"'), "static website changes must trigger validation");
assert.ok(!deployWorkflow.includes("MiniGameSDK.gd"), "Pages deployment must not depend on plugin source");
assert.ok(deployWorkflow.includes("test -s"), "the static website files must be validated before deployment");
assert.ok(deployWorkflow.includes("path: website"), "Pages must publish the static website root directly");
assert.ok(!deployWorkflow.includes("npm "), "the migrated website must remain a zero-build deployment");
assert.ok(
  deployWorkflow.includes("if: github.event_name != 'pull_request'"),
  "pull requests may validate but must not deploy Pages",
);

assert.ok(
  !fs.existsSync(path.join(projectRoot, "scripts", "release_plugin.sh")),
  "the repository must not retain a plugin release publisher",
);

assert.ok(
  templateBuildScript.includes('TEMPLATE_REVISION="${TEMPLATE_REVISION:-7}"'),
  "local builds must default to revision 7 for the static templates",
);
assert.ok(templateBuildScript.includes("Bundle revision (default: 7)"));

const aggregateTemplateReleaseWorkflow = read(".github/workflows/release-templates.yml");
assert.ok(
  aggregateTemplateReleaseWorkflow.includes("gh release edit templates")
  && aggregateTemplateReleaseWorkflow.includes("--latest=true"),
  "the aggregate engine-template release must remain releases/latest",
);
assert.ok(
  aggregateTemplateReleaseWorkflow.includes("manifest") && aggregateTemplateReleaseWorkflow.includes("templates.json"),
  "the aggregate release must publish its engine-template manifest",
);

const packageScript = read("scripts/package_plugin.sh");
for (const excludedTemplateArtifact of [
  "*/upstream_templates/*",
  "*/external_templates/*",
  "godot.js",
  "godot.wasm.br",
  "godot.side.wasm.br",
  "template.json",
  "godot_minigame_template_*.zip",
]) {
  assert.ok(
    packageScript.includes(excludedTemplateArtifact),
    `plugin packaging must exclude ${excludedTemplateArtifact}`,
  );
}
assert.ok(packageScript.includes("THIRD_PARTY_NOTICES.md"));
assert.ok(packageScript.includes("SPINE_LICENSE.txt"));
assert.ok(packageScript.includes("LICENSE"));
assert.ok(packageScript.includes("GODOT_COPYRIGHT.txt"));
assert.ok(packageScript.includes("touch -t 198001010000"));
assert.ok(packageScript.includes('OUTPUT_BASENAME="$(basename "$OUTPUT_ZIP")"'));
assert.ok(
  !packageScript.includes('shasum -a 256 "$OUTPUT_ZIP"'),
  "published checksum files must not expose an absolute build path",
);

assert.ok(templateBuildScript.includes("status --porcelain --untracked-files=all"));
assert.ok(templateBuildScript.includes("Expected exactly one packaged web template archive"));
assert.ok(!templateBuildScript.includes("head -1"), "local builds must reject stale ambiguous artifacts");

for (const requiredContract of [
  "template.json",
  "template_manifest.cjs",
  "godot.wasm.br",
  "godot.side.wasm.br",
  "GodotJSWrapper",
  "WebAssembly.Module.imports",
  "godot_js_wrapper_interface_get",
  "godot_js_wrapper_create_cb",
]) {
  assert.ok((verifier + bridgeVerifier).includes(requiredContract), `shared verifier must enforce ${requiredContract}`);
}
assert.ok(
  bridgeVerifier.includes("Static template must not contain a dylink.0 section"),
  "the shared verifier must reject dynamic-link instructions in a static template",
);

const identityVerifier = read("test/ci_verify_template_identity.gd");
for (const requiredIdentity of [
  "EXPECTED_GODOT_VERSION",
  "EXPECTED_GODOT_COMMIT",
  "EXPECTED_BUNDLE_SHA",
  "EXPECTED_DYNAMIC_LINKING",
  "EXPECTED_BRIDGE_ABI",
  "EXPECTED_TEMPLATE_SCHEMA",
]) {
  assert.ok(
    identityVerifier.includes(requiredIdentity),
    `selected-template verifier must enforce ${requiredIdentity}`,
  );
}

assert.match(read(".gitignore"), /^\.cursor\/$/m, "local Cursor state must never block a release");

console.log("release_contract.test.mjs: ok");
