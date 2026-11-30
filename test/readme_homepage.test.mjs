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
const architectureEnglish = readBinary("assets/export-architecture.png");
const architectureEnglishMobile = readBinary("assets/export-architecture-mobile.png");
const architectureChinese = readBinary("assets/export-architecture-zh.png");
const architectureChineseMobile = readBinary("assets/export-architecture-zh-mobile.png");
const sdkSource = read("addons/godot_mini_game/MiniGameSDK.gd");
const matrix = JSON.parse(read("support-matrix.json"));
const generatedApi = read("website/app/api/api-data.generated.ts");
const methods = generatedArray(generatedApi, "apiMethods");
const signals = generatedArray(generatedApi, "apiSignals");

assert.match(readme, /^# Godot 小游戏导出插件分支$/m);
assert.ok(readme.includes(`releases/tag/v${matrix.pluginVersion}`));
assert.match(readme, /仅记录本分支的改动/);
assert.doesNotMatch(readme, /README_zh\.md/);
assertRelativeLinksExist(readme, "README.md");

const sourceMethodCount = sdkSource.match(/^func\s+[a-z][A-Za-z0-9_]*\(/gm)?.length ?? 0;
const sourceSignalCount = sdkSource.match(/^signal\s+[A-Za-z0-9_]+\(/gm)?.length ?? 0;
assert.equal(methods.length, sourceMethodCount, "generated API method count must match MiniGameSDK.gd");
assert.equal(signals.length, sourceSignalCount, "generated API signal count must match MiniGameSDK.gd");
assertSafePng(bannerDark, "assets/banner-dark-v2.png", { width: 1440, height: 360 }, 6);
assertSafePng(bannerLight, "assets/banner-light.png", { width: 1440, height: 360 }, 2);
assertSafePng(architectureEnglish, "assets/export-architecture.png", { width: 1440, height: 960 }, 2, 1_350_000);
assertSafePng(architectureEnglishMobile, "assets/export-architecture-mobile.png", { width: 720, height: 1280 }, 2, 950_000);
assertSafePng(architectureChinese, "assets/export-architecture-zh.png", { width: 1440, height: 960 }, 2, 1_350_000);
assertSafePng(architectureChineseMobile, "assets/export-architecture-zh-mobile.png", { width: 720, height: 1280 }, 2, 950_000);

console.log("readme_homepage.test.mjs: ok");
