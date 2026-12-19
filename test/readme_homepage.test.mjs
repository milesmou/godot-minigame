import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = new URL("../", import.meta.url);

function read(relativePath) {
  return readFileSync(new URL(relativePath, root), "utf8");
}

function readBinary(relativePath) {
  return readFileSync(new URL(relativePath, root));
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

function pngChunks(png, sourceName) {
  const chunks = [];
  let offset = 8;
  while (offset < png.length) {
    assert.ok(offset + 12 <= png.length, `${sourceName} has a truncated PNG chunk`);
    const length = png.readUInt32BE(offset);
    const type = png.toString("ascii", offset + 4, offset + 8);
    const next = offset + 12 + length;
    assert.ok(next <= png.length, `${sourceName} has an invalid ${type} chunk length`);
    chunks.push(type);
    offset = next;
    if (type === "IEND") break;
  }
  assert.equal(offset, png.length, `${sourceName} must end after IEND`);
  return chunks;
}

function assertSafePng(png, sourceName, expectedSize, expectedColorType, maxBytes = 600_000) {
  const signature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  assert.ok(png.subarray(0, 8).equals(signature), `${sourceName} must be a real PNG`);
  assert.ok(png.byteLength < maxBytes, `${sourceName} should stay below ${maxBytes} bytes`);
  assert.equal(png.toString("ascii", 12, 16), "IHDR");
  assert.equal(png.readUInt32BE(16), expectedSize.width);
  assert.equal(png.readUInt32BE(20), expectedSize.height);
  assert.equal(png[24], 8, `${sourceName} must use 8-bit channels`);
  assert.equal(png[25], expectedColorType, `${sourceName} has an unexpected PNG color type`);
  assert.equal(png[28], 0, `${sourceName} must be non-interlaced`);

  const chunks = pngChunks(png, sourceName);
  assert.equal(chunks[0], "IHDR");
  assert.ok(chunks.includes("IDAT"), `${sourceName} must contain image data`);
  assert.equal(chunks.at(-1), "IEND");
  for (const metadata of ["acTL", "eXIf", "tEXt", "zTXt", "iTXt"]) {
    assert.ok(!chunks.includes(metadata), `${sourceName} must not contain ${metadata} metadata`);
  }
}

const readme = read("README.md");
const bannerDark = readBinary("assets/banner-dark-v2.png");
const bannerLight = readBinary("assets/banner-light.png");
const architectureChinese = readBinary("assets/export-architecture-zh-v3.png");
const architectureChineseMobile = readBinary("assets/export-architecture-zh-mobile-v3.png");
const sdkSource = read("addons/godot-minigame/runtime/MiniGameSDK.gd");
const matrix = JSON.parse(read("support-matrix.json"));
const reference = matrix.certified[0];
const generatedApi = read("website/app/api/api-data.generated.ts");
const methods = generatedArray(generatedApi, "apiMethods");
const signals = generatedArray(generatedApi, "apiSignals");

assert.ok(!existsSync(new URL("README_zh.md", root)), "the legacy Chinese README must stay removed");
assert.ok(readme.split("\n").length <= 240, "Chinese homepage should stay concise");
assert.match(readme, /^# Godot Mini Game$/m);
assert.match(readme, /将同一个 Godot 4 工程导出为微信、抖音和 TikTok Native 小游戏/);
assert.doesNotMatch(readme, /README_zh\.md|\[English\]|>\s*English\s*</i);

assert.match(readme, /assets\/banner-dark-v2\.png/);
assert.match(readme, /assets\/banner-light\.png/);
assert.doesNotMatch(readme, /assets\/banner(?:-light)?\.svg/);
assert.match(readme, /releases\/tag\/templates/);
assert.doesNotMatch(
  readme,
  /godot_mini_game_v|Download v|下载 v|v0\.3\.6/,
  "README must not present removed plugin releases or tags as a download channel",
);
assert.match(readme, /唯一 Release/);
assert.match(readme, /不再保留插件版本标签/);
assert.match(readme, /不包含引擎模板二进制/);
assert.match(readme, /scripts\/package_plugin\.sh/);
assert.match(readme, /smoke-test-export\.yml/);
assert.doesNotMatch(readme, /```mermaid/);
assert.match(readme, /docs\/ARCHITECTURE\.md/);
assert.match(readme, /docs\/RELEASING\.md/);

assert.match(readme, new RegExp(`\`${matrix.pluginVersion.replaceAll(".", "\\.")}\``));
assert.match(readme, new RegExp(reference.godotVersion.replaceAll(".", "\\.")));
assert.match(readme, new RegExp(reference.godotCommit.slice(0, 12)));
assert.match(readme, new RegExp(reference.emscriptenVersion.replaceAll(".", "\\.")));
assert.match(readme, new RegExp(`\`${reference.profile}\``));
assert.match(readme, new RegExp(`\`${reference.target}\``));
assert.match(readme, /revision 7 静态模板/);
assert.match(readme, /`dlink` 关闭/);
assert.match(readme, /`template\.json`、`godot\.js` 与 `godot\.wasm\.br`/);
assert.match(readme, new RegExp(`Bridge ABI 为 \`${matrix.bridgeAbi}\``));
assert.match(readme, new RegExp(`template schema 与 output schema 均为 \`${matrix.outputManifestSchema}\``));

assert.match(readme, /`wx`/);
assert.match(readme, /`tt`/);
assert.match(readme, /`TTMinis\.game`/);
assert.match(readme, /TikTok Mini Game Native/);
assert.match(readme, /43\.4\.0/);
assert.match(readme, /`ttmg`/);
assert.match(readme, /`ttmg init`/);
assert.match(readme, /Missing clientKey/);
assert.match(readme, /`subPackages`/);
assert.match(readme, /`subpackages`/);
assert.doesNotMatch(
  readme,
  /Full API Reference|完整 API 参考|Real-device ready|ready for submission|所有方法均受支持/,
);

assert.match(readme, /<source media="\(max-width: 600px\)" srcset="assets\/export-architecture-zh-mobile-v3\.png"/);
assert.match(readme, /<img src="assets\/export-architecture-zh-v3\.png" width="720"/);
assert.doesNotMatch(readme, /assets\/export-architecture-v3\.png/);
assert.match(readme, /每次事务只选择微信、抖音或 TikTok Native 之一/);
assert.match(readme, /导出器按目标平台复制适配脚本/);
assert.match(readme, /不是跨文件系统的 crash-atomic 原语/);

const sourceMethodCount = sdkSource.match(/^func\s+[a-z][A-Za-z0-9_]*\(/gm)?.length ?? 0;
const sourceSignalCount = sdkSource.match(/^signal\s+[A-Za-z0-9_]+\(/gm)?.length ?? 0;
assert.equal(methods.length, sourceMethodCount, "generated API method count must match MiniGameSDK.gd");
assert.equal(signals.length, sourceSignalCount, "generated API signal count must match MiniGameSDK.gd");
assert.ok(readme.includes(`${methods.length} 个公开方法与 ${signals.length} 个信号`));

assertSafePng(bannerDark, "assets/banner-dark-v2.png", { width: 1440, height: 360 }, 6);
assertSafePng(bannerLight, "assets/banner-light.png", { width: 1440, height: 360 }, 2);
assertSafePng(
  architectureChinese,
  "assets/export-architecture-zh-v3.png",
  { width: 1440, height: 960 },
  2,
  1_350_000,
);
assertSafePng(
  architectureChineseMobile,
  "assets/export-architecture-zh-mobile-v3.png",
  { width: 720, height: 1280 },
  2,
  950_000,
);

assertRelativeLinksExist(readme, "README.md");

console.log("readme_homepage.test.mjs: ok");
