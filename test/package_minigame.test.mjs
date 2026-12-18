import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { brotliDecompressSync } from "node:zlib";

const projectRoot = path.resolve(import.meta.dirname, "..");
const packScript = path.join(projectRoot, "scripts", "package_minigame.cjs");
const wasmMagic = [0, 97, 115, 109, 1, 0, 0, 0];

function uleb(value) {
  const bytes = [];
  let remaining = value;
  do {
    let byte = remaining & 0x7f;
    remaining >>>= 7;
    if (remaining) byte |= 0x80;
    bytes.push(byte);
  } while (remaining);
  return bytes;
}

function sized(bytes) {
  return [...uleb(bytes.length), ...bytes];
}

function textBytes(value) {
  return [...Buffer.from(value, "utf8")];
}

function section(id, payload) {
  return [id, ...sized(payload)];
}

function dylinkSection(memorySize, needed = []) {
  const content = [8, ...textBytes("dylink.0")];
  content.push(1, 4, ...uleb(memorySize), 0, 0, 0);
  if (needed.length > 0) {
    const names = [...uleb(needed.length)];
    for (const name of needed) {
      names.push(...sized(textBytes(name)));
    }
    content.push(2, ...sized(names));
  }
  return section(0, content);
}

function makeMainWasm(dynamic = true) {
  const typeSection = section(1, [1, 0x60, 0, 1, 0x7f]);
  const importPayload = [2];
  for (const name of ["a", "b"]) {
    importPayload.push(
      ...sized(textBytes("env")),
      ...sized(textBytes(name)),
      0x00,
      0,
    );
  }
  return Uint8Array.from([
    ...wasmMagic,
    ...(dynamic ? dylinkSection(1, ["engine/godot.side.wasm"]) : []),
    ...typeSection,
    ...section(2, importPayload),
    ...section(3, [1, 0]),
    ...section(7, [1, ...sized(textBytes("main_entry")), 0x00, 2]),
    ...section(10, [1, 4, 0, 0x41, 0, 0x0b]),
  ]);
}

function makeSideWasm({ memorySize = 2, exportName = "side_entry", omitExport = false } = {}) {
  const sections = [
    ...wasmMagic,
    ...dylinkSection(memorySize),
    ...section(1, [1, 0x60, 0, 1, 0x7f]),
    ...section(3, [1, 0]),
  ];
  if (!omitExport) {
    sections.push(...section(7, [1, ...sized(textBytes(exportName)), 0x00, 0]));
  }
  sections.push(...section(10, [1, 4, 0, 0x41, 0, 0x0b]));
  return Uint8Array.from(sections);
}

function makeStage() {
  const stage = fs.mkdtempSync(path.join(os.tmpdir(), "godot-minigame-package-"));
  const glue = [
    'var GodotJSWrapper = { "copyToFS": function () {} };',
    "var wasmImports={a:_godot_js_wrapper_interface_get,b:_godot_js_wrapper_create_cb};",
    "",
  ].join("\n");
  fs.writeFileSync(path.join(stage, "godot.js"), glue);
  fs.writeFileSync(path.join(stage, "godot.wasm"), makeMainWasm());
  fs.writeFileSync(path.join(stage, "godot.side.wasm"), makeSideWasm());
  return stage;
}

function runPackager(stage, ...flags) {
  execFileSync(process.execPath, [packScript, stage, ...flags], {
    cwd: projectRoot,
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  });
}

function readMetadata(glue) {
  const marker = "/* godot-minigame-dlink-meta ";
  const start = glue.indexOf(marker);
  assert.ok(start >= 0, "packaged glue must contain the dlink metadata marker");
  const end = glue.indexOf(" */", start);
  assert.ok(end > start, "dlink metadata marker must be terminated");
  return JSON.parse(glue.slice(start + marker.length, end));
}

function expectedHeader(wasm) {
  let offset = 9;
  let shift = 0;
  let length = 0;
  while (offset < wasm.length) {
    const byte = wasm[offset++];
    length += (byte & 0x7f) * (2 ** shift);
    if ((byte & 0x80) === 0) break;
    shift += 7;
  }
  return Array.from(wasm.subarray(0, offset + length));
}

const stage = makeStage();
try {
  const mainWasm = fs.readFileSync(path.join(stage, "godot.wasm"));
  const sideWasm = fs.readFileSync(path.join(stage, "godot.side.wasm"));
  runPackager(stage);

  const glue = fs.readFileSync(path.join(stage, "godot.js"), "utf8");
  const metadata = readMetadata(glue);
  assert.equal(metadata.schema, 1);
  assert.equal(metadata.modules.length, 2);
  assert.deepEqual(metadata.modules[0], {
    request: "engine/godot.wasm",
    path: "engine/godot.wasm.br",
    header: expectedHeader(mainWasm),
  });
  assert.deepEqual(metadata.modules[1], {
    request: "engine/godot.side.wasm",
    path: "engine/godot.side.wasm.br",
    header: expectedHeader(sideWasm),
  });
  assert.notDeepEqual(metadata.modules[0].header, metadata.modules[1].header);
  assert.match(glue, /__godotDlink=m/);
  assert.ok(glue.includes("GameGlobal"), "dlink metadata must be published to GameGlobal");
  assert.ok(glue.includes("globalThis"), "dlink metadata must be published to globalThis");

  assert.deepEqual(
    Array.from(brotliDecompressSync(fs.readFileSync(path.join(stage, "godot.wasm.br")))),
    Array.from(mainWasm),
    "godot.wasm.br must be the Brotli-compressed main module",
  );
  assert.deepEqual(
    Array.from(brotliDecompressSync(fs.readFileSync(path.join(stage, "godot.side.wasm.br")))),
    Array.from(sideWasm),
    "godot.side.wasm.br must be the Brotli-compressed side module",
  );

  runPackager(stage);
  const repacked = fs.readFileSync(path.join(stage, "godot.js"), "utf8");
  assert.equal(
    repacked.match(/godot-minigame-dlink-begin/g)?.length,
    1,
    "re-packing must replace the previous dlink metadata block",
  );

  const staticStage = makeStage();
  try {
    fs.unlinkSync(path.join(staticStage, "godot.side.wasm"));
    assert.throws(() => runPackager(staticStage, "--static"), /dynamic-link module/);
    const wasm = makeMainWasm(false);
    fs.writeFileSync(path.join(staticStage, "godot.wasm"), wasm);
    runPackager(staticStage, "--static");
    assert.deepEqual(brotliDecompressSync(fs.readFileSync(path.join(staticStage, "godot.wasm.br"))), Buffer.from(wasm));
    assert.ok(!fs.existsSync(path.join(staticStage, "godot.side.wasm.br")));
    assert.ok(!fs.readFileSync(path.join(staticStage, "godot.js"), "utf8").includes("__godotDlink"));
    fs.writeFileSync(path.join(staticStage, "godot.js"), [
      'var GodotJSWrapper = { "copyToFS": function () {} };',
      "var wasmImports={a:_godot_js_wrapper_interface_get,b:_godot_js_wrapper_create_cb};",
      " ".repeat(3 * 1024 * 1024 + 1),
    ].join("\n"));
    runPackager(staticStage, "--static");
    assert.ok(
      fs.readFileSync(path.join(staticStage, "godot.js"), "utf8").includes("GodotJSWrapper"),
      "static templates must not require the dlink Closure size gate",
    );
  } finally {
    fs.rmSync(staticStage, { recursive: true, force: true });
  }

  const brokenStage = makeStage();
  try {
    fs.writeFileSync(path.join(brokenStage, "godot.side.wasm"), makeSideWasm({ omitExport: true }));
    assert.throws(() => runPackager(brokenStage), "a side module without exports must fail");

    fs.writeFileSync(path.join(brokenStage, "godot.wasm"), makeSideWasm());
    fs.writeFileSync(path.join(brokenStage, "godot.side.wasm"), makeSideWasm());
    assert.throws(() => runPackager(brokenStage), "identical main and side dylink headers must fail");

    fs.writeFileSync(path.join(brokenStage, "godot.wasm"), Uint8Array.from(wasmMagic));
    assert.throws(() => runPackager(brokenStage), "a main module without dylink.0 must fail");

    fs.writeFileSync(path.join(brokenStage, "godot.js"), "var Nothing = {};\n");
    assert.throws(() => runPackager(brokenStage), "glue without JavaScriptBridge markers must fail");

    fs.writeFileSync(path.join(brokenStage, "godot.js"), [
      'var GodotJSWrapper = { "copyToFS": function () {} };',
      "var wasmImports={a:_godot_js_wrapper_interface_get,b:_godot_js_wrapper_create_cb};",
      " ".repeat(3 * 1024 * 1024),
    ].join("\n"));
    assert.throws(() => runPackager(brokenStage), /use_closure_compiler=yes/);
  } finally {
    fs.rmSync(brokenStage, { recursive: true, force: true });
  }
} finally {
  fs.rmSync(stage, { recursive: true, force: true });
}

console.log("package_minigame.test.mjs: ok");
