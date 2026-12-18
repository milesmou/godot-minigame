const { readFileSync } = require("node:fs");
const wasmBytes = readFileSync(process.argv[2]);
const engine = readFileSync(process.argv[3], "utf8");
const sideWasmBytes = process.argv[4] ? readFileSync(process.argv[4]) : null;
const wasm = new WebAssembly.Module(wasmBytes);
const sideWasm = sideWasmBytes ? new WebAssembly.Module(sideWasmBytes) : null;
const functionImports = new Set([
    ...WebAssembly.Module.imports(wasm),
    ...(sideWasm ? WebAssembly.Module.imports(sideWasm) : []),
]
    .filter(({ kind }) => kind === "function")
    .map(({ name }) => name));

if (!engine.includes("Engine.prototype['copyToFS'] = Engine.prototype.copyToFS;")
    || !engine.includes("GodotJSWrapper")) {
    throw new Error("Packaged godot.js must contain the Engine and JavaScriptBridge wrappers.");
}
if (sideWasm) {
    if (!engine.includes("getDylinkMetadata") || !engine.includes("dynamicLibraries")) {
        throw new Error("Packaged godot.js must contain the Emscripten dynamic-link loader.");
    }
} else if (WebAssembly.Module.customSections(wasm, "dylink.0").length > 0) {
    throw new Error("Static template must not contain a dylink.0 section");
}

// Recent Godot releases minify WASM import names. Resolve each through the JS table.
for (const name of ["godot_js_wrapper_interface_get", "godot_js_wrapper_create_cb"]) {
    const entries = [...engine.matchAll(new RegExp(`(?<=[{,])([A-Za-z0-9_$]+):_${name}(?=[,}])`, "g"))];
    if (entries.length !== 1 || !functionImports.has(entries[0][1])) {
        throw new Error(`Missing JavaScriptBridge function import: ${name}`);
    }
}

if (!sideWasm) process.exit(0);

function readUleb(bytes, start) {
  let value = 0;
  let shift = 0;
  let offset = start;
  while (offset < bytes.length && shift <= 35) {
    const byte = bytes[offset++];
    value += (byte & 0x7f) * (2 ** shift);
    if ((byte & 0x80) === 0) return { value, offset };
    shift += 7;
  }
  throw new Error("Invalid WebAssembly LEB128 length");
}

function dylinkHeader(bytes) {
  const magic = [0, 97, 115, 109, 1, 0, 0, 0];
  for (let index = 0; index < magic.length; index++) {
    if (bytes[index] !== magic[index]) {
      throw new Error("Dynamic-link module is not a WebAssembly binary");
    }
  }
  if (bytes[8] !== 0) {
    throw new Error("Dynamic-link module must start with a custom section");
  }
  const section = readUleb(bytes, 9);
  const contentStart = section.offset;
  const expectedName = [8, 100, 121, 108, 105, 110, 107, 46, 48];
  for (let index = 0; index < expectedName.length; index++) {
    if (bytes[contentStart + index] !== expectedName[index]) {
      throw new Error("Dynamic-link module is missing the dylink.0 section");
    }
  }
  return Array.from(bytes.subarray(0, contentStart + section.value));
}

const marker = "/* godot-minigame-dlink-meta ";
const markerStart = engine.indexOf(marker);
const markerEnd = markerStart < 0 ? -1 : engine.indexOf(" */", markerStart + marker.length);
if (markerStart < 0 || markerEnd < 0) {
  throw new Error("Packaged godot.js is missing dlink runtime metadata");
}
const metadata = JSON.parse(engine.slice(markerStart + marker.length, markerEnd));
if (metadata.schema !== 1 || !Array.isArray(metadata.modules)) {
  throw new Error("Packaged godot.js has invalid dlink runtime metadata");
}
const expected = new Map([
  ["engine/godot.wasm.br", dylinkHeader(wasmBytes)],
  ["engine/godot.side.wasm.br", dylinkHeader(sideWasmBytes)],
]);
for (const [modulePath, header] of expected) {
  const entry = metadata.modules.find((module) => module.path === modulePath);
  if (!entry || !Array.isArray(entry.header)
      || entry.header.length !== header.length
      || entry.header.some((value, index) => value !== header[index])) {
    throw new Error(`Dlink metadata header mismatch for ${modulePath}`);
  }
}
if (WebAssembly.Module.exports(sideWasm).length === 0) {
  throw new Error("Dynamic-link side module exports no symbols");
}
