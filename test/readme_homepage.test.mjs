import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = new URL("../", import.meta.url);

function read(relativePath) {
  return readFileSync(new URL(relativePath, root), "utf8");
}

function readJson(relativePath) {
  return JSON.parse(read(relativePath));
}

function generatedArray(source, name) {
  const prefix = `export const ${name} = `;
  const start = source.indexOf(prefix);
  assert.notEqual(start, -1, `missing generated ${name}`);
  const valueStart = start + prefix.length;
  const end = source.indexOf(" as const;", valueStart);
  assert.notEqual(end, -1, `unterminated generated ${name}`);
  return JSON.parse(source.slice(valueStart, end));
}

function assertRelativeLinksExist(markdown, sourceName) {
  const references = [
    ...Array.from(markdown.matchAll(/\[[^\]]*\]\(([^)]+)\)/g), (match) => match[1]),
    ...Array.from(markdown.matchAll(/(?:href|src|srcset)="([^"]+)"/g), (match) => match[1]),
  ];

  for (const reference of references) {
    if (/^(?:https?:|mailto:|#)/.test(reference)) continue;
    const relativePath = reference.split("#", 1)[0];
    assert.ok(
      existsSync(fileURLToPath(new URL(relativePath, root))),
      `${sourceName} links to missing ${reference}`,
    );
  }
}

function workflowName(relativePath) {
  const match = read(relativePath).match(/^name:\s*(.*?)\s*$/m);
  assert.ok(match, `${relativePath} must declare a workflow name`);
  return match[1];
}

const readme = read("README.md");
const matrix = readJson("support-matrix.json");
const certified = readJson("addons/godot-minigame/editor/certified_templates.json");
const exportPlatformSource = read("addons/godot-minigame/editor/export_platform.gd");
const exporterSource = read("addons/godot-minigame/editor/exporter.gd");
const sdkSource = read("addons/godot-minigame/runtime/MiniGameSDK.gd");
const generatedApi = read("website/app/api/api-data.generated.ts");
const methods = generatedArray(generatedApi, "apiMethods");
const signals = generatedArray(generatedApi, "apiSignals");

assert.ok(!existsSync(new URL("README_zh.md", root)), "the legacy README_zh.md must stay removed");
assert.ok(readme.split("\n").length <= 240, "Chinese homepage should stay concise");
assert.match(readme, /^# Godot Mini Game$/m);
assert.match(readme, /当前源码版本为 `0\.3\.6`/);
assert.doesNotMatch(readme, /README_zh\.md|\[English\]|>\s*English\s*</i);
assert.doesNotMatch(
  readme,
  /AnranS\/godot_for_minigame|anrans\.github\.io/i,
  "README must not point readers at an upstream repository overview",
);
assert.doesNotMatch(
  readme,
  /Mini Game Export|Web 导出预设|godot-editor-dock\.webp|wechat-simulator\.webp|## 实际界面/,
  "README must describe the current native export platforms, not the retired dock screenshots",
);
assert.doesNotMatch(readme, /website\/public\/screenshots/);

assert.match(readme, /GitHub Releases 只发布引擎模板/);
assert.match(readme, /不再保留插件版本 Release 或标签/);
assert.match(readme, /当前唯一 Release 和 Git 标签都是/);
assert.match(readme, /不包含引擎二进制/);
assert.match(readme, /scripts\/package_plugin\.sh/);
assert.match(readme, /releases\/tag\/templates/);
assert.doesNotMatch(readme, /godot_mini_game_v|Download v|下载 v|v0\.3\.6/);

for (const platformName of ["WeChat Mini Game", "Douyin Mini Game", "TikTok Mini Game"]) {
  assert.ok(exportPlatformSource.includes(`"name": "${platformName}"`));
  assert.ok(readme.includes(platformName), `README must name current export platform ${platformName}`);
}

for (const optionName of [
  "application/appid",
  "application/client_key",
  "display/orientation",
  "splash/show_game_logo",
  "splash/game_logo",
  "template/source",
  "custom_template/release",
  "cache/max_mb",
]) {
  assert.ok(exportPlatformSource.includes(`"${optionName}"`));
  assert.ok(readme.includes(`\`${optionName}\``), `README must document current export option ${optionName}`);
}

const defaultCache = Number(exporterSource.match(/const DEFAULT_CACHE_MAX_MB := (\d+)/)?.[1]);
const minCache = Number(exporterSource.match(/const MIN_CACHE_MAX_MB := (\d+)/)?.[1]);
const maxCache = Number(exporterSource.match(/const MAX_CACHE_MAX_MB := (\d+)/)?.[1]);
assert.ok(Number.isInteger(defaultCache) && Number.isInteger(minCache) && Number.isInteger(maxCache));
assert.ok(readme.includes(`\`${minCache}-${maxCache} MiB\``));
assert.ok(readme.includes(`默认 \`${defaultCache} MiB\``));

assert.ok(readme.includes(`\`${matrix.pluginVersion}\``));
assert.ok(readme.includes(`Bridge ABI \`${matrix.bridgeAbi}\``));
assert.ok(readme.includes(`template schema \`${matrix.templateSchema}\``));
assert.ok(readme.includes(`output schema \`${matrix.outputManifestSchema}\``));
assert.match(readme, /`dlink` 关闭/);
assert.match(readme, /`template\.json`、`godot\.js` 和\s+`godot\.wasm\.br`/);

assert.equal(certified.templates.length, matrix.certified.length);
for (const entry of certified.templates) {
  assert.ok(readme.includes(`\`${entry.godotVersion}\``));
  assert.ok(readme.includes(entry.godotCommit.slice(0, 12)));
  assert.ok(readme.includes(`revision ${entry.templateRevision}`));
  assert.ok(readme.includes(`Emscripten \`${entry.emscriptenVersion}\``));
  assert.ok(readme.includes(`\`${entry.target}\``));
}

const tiktokContract = matrix.platformContracts.tiktok;
assert.match(readme, /`wx`/);
assert.match(readme, /`tt`/);
assert.match(readme, /`TTMinis\.game`/);
assert.match(readme, /`subPackages`/);
assert.match(readme, /`subpackages`/);
assert.ok(readme.includes(tiktokContract.minimumClientVersion));
assert.ok(readme.includes(tiktokContract.devtoolVersion));
assert.match(readme, /`30 MiB`/);
assert.match(readme, /`4 MiB`/);
assert.match(readme, /`ttmg init`/);
assert.match(readme, /Missing clientKey/);

for (const workflow of [
  ".github/workflows/smoke-test-export.yml",
  ".github/workflows/release-templates.yml",
  ".github/workflows/build-template.yml",
  ".github/workflows/build-spine.yml",
]) {
  assert.ok(readme.includes(workflowName(workflow)), `README must describe ${workflow}`);
}
assert.match(readme, /`templates-vX\.Y\.Z`/);
assert.match(readme, /GitHub Actions/);

const sourceMethodCount = sdkSource.match(/^func\s+[a-z][A-Za-z0-9_]*\(/gm)?.length ?? 0;
const sourceSignalCount = sdkSource.match(/^signal\s+[A-Za-z0-9_]+\(/gm)?.length ?? 0;
assert.equal(methods.length, sourceMethodCount, "generated API method count must match MiniGameSDK.gd");
assert.equal(signals.length, sourceSignalCount, "generated API signal count must match MiniGameSDK.gd");
assert.ok(readme.includes(`${methods.length} 个公开方法和`));
assert.ok(readme.includes(`${signals.length} 个信号`));
for (const identifier of ["login_completed", "login", "storage_set", "storage_get", "show_toast"]) {
  assert.ok(sdkSource.includes(identifier));
  assert.ok(readme.includes(identifier));
}

for (const reference of [
  "docs/USAGE_zh.md",
  "docs/ARCHITECTURE.md",
  "docs/RELEASING.md",
  "docs/spine.md",
  "support-matrix.json",
  "scripts/test.sh",
  "build_minigame_release.py",
]) {
  assert.ok(readme.includes(reference), `README must link or name ${reference}`);
}

assertRelativeLinksExist(readme, "README.md");

console.log("readme_homepage.test.mjs: ok");
