const { readFileSync, writeFileSync } = require("node:fs");
const { join } = require("node:path");
const { brotliCompressSync, constants } = require("node:zlib");

const stage = process.argv[2];
let glue = readFileSync(join(stage, "godot.js"), "utf8");
const MAX_DLINK_GLUE_BYTES = 3 * 1024 * 1024;
const requiredGlue = ["GodotJSWrapper", "copyToFS", "godot_js_wrapper_interface_get", "godot_js_wrapper_create_cb"];
const missingGlue = requiredGlue.filter(marker => !glue.includes(marker));
if (missingGlue.length > 0) {
  throw new Error(`Godot Engine or JavaScriptBridge wrapper missing: ${missingGlue.join(", ")}`);
}

const wasm = readFileSync(join(stage, "godot.wasm"));
const sideWasm = process.argv[3] === "--static" ? null : readFileSync(join(stage, "godot.side.wasm"));
const glueBytes = Buffer.byteLength(glue, "utf8");
if (sideWasm && glueBytes > MAX_DLINK_GLUE_BYTES) {
  throw new Error(
    `Dlink godot.js (${glueBytes} bytes) exceeds ${MAX_DLINK_GLUE_BYTES} bytes; build with use_closure_compiler=yes before packaging`,
  );
}
const mainModule = new WebAssembly.Module(wasm);
const sideModule = sideWasm && new WebAssembly.Module(sideWasm);
const moduleImports = [
  ...WebAssembly.Module.imports(mainModule),
  ...(sideModule ? WebAssembly.Module.imports(sideModule) : []),
];
const functions = new Set(moduleImports.filter(item => item.kind === "function").map(item => item.name));
for (const name of ["godot_js_wrapper_interface_get", "godot_js_wrapper_create_cb"]) {
  const entries = [...glue.matchAll(new RegExp(`(?:[{,])([A-Za-z0-9_$]+):_${name}(?=[,}])`, "g"))];
  if (entries.length !== 1 || !functions.has(entries[0][1])) {
    throw new Error(`JavaScriptBridge import missing: ${name}`);
  }
}

const compressionOptions = {
  params: { [constants.BROTLI_PARAM_QUALITY]: 11 },
};
if (!sideModule && WebAssembly.Module.customSections(mainModule, "dylink.0").length) {
  throw new Error("Static template cannot contain a dynamic-link module");
}
writeFileSync(join(stage, "godot.wasm.br"), brotliCompressSync(wasm, compressionOptions));
if (!sideModule) return;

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
  const expectedName = Buffer.from([8, ...Buffer.from("dylink.0")]);
  for (let index = 0; index < expectedName.length; index++) {
    if (bytes[contentStart + index] !== expectedName[index]) {
      throw new Error("Dynamic-link module is missing the dylink.0 section");
    }
  }
  const end = contentStart + section.value;
  if (end > bytes.length) {
    throw new Error("Dynamic-link header extends past the module");
  }
  return Array.from(bytes.subarray(0, end));
}

const mainHeader = dylinkHeader(wasm);
const sideHeader = dylinkHeader(sideWasm);
if (mainHeader.join(",") === sideHeader.join(",")) {
  throw new Error("Main and side modules have ambiguous dylink headers");
}
const metadata = {
  schema: 1,
  modules: [
    {
      request: "engine/godot.wasm",
      path: "engine/godot.wasm.br",
      header: mainHeader,
    },
    {
      request: "engine/godot.side.wasm",
      path: "engine/godot.side.wasm.br",
      header: sideHeader,
    },
  ],
};
const begin = "/* godot-minigame-dlink-begin */";
const end = "/* godot-minigame-dlink-end */";
const existingStart = glue.indexOf(begin);
if (existingStart >= 0) {
  const existingEnd = glue.indexOf(end, existingStart);
  if (existingEnd < 0) {
    throw new Error("Unterminated dlink metadata block in godot.js");
  }
  glue = glue.slice(0, existingStart) + glue.slice(existingEnd + end.length);
}
if (!glue.endsWith("\n")) glue += "\n";
const metadataJson = JSON.stringify(metadata);
glue += [
  begin,
  `;(function(m){var targets=[];function add(value){if(value&&targets.indexOf(value)<0)targets.push(value);}try{if(typeof GameGlobal!=="undefined")add(GameGlobal);}catch(e){}try{if(typeof globalThis!=="undefined")add(globalThis);}catch(e){}try{if(typeof window!=="undefined")add(window);}catch(e){}for(var i=0;i<targets.length;i++){try{targets[i].__godotDlink=m;}catch(e){}}})(${metadataJson});`,
  `/* godot-minigame-dlink-meta ${metadataJson} */`,
  end,
  "",
].join("\n");
writeFileSync(join(stage, "godot.js"), glue, "utf8");

writeFileSync(join(stage, "godot.side.wasm.br"), brotliCompressSync(sideWasm, compressionOptions));

if (WebAssembly.Module.exports(sideModule).length === 0) {
  throw new Error("Dynamic-link side module exports no symbols");
}
