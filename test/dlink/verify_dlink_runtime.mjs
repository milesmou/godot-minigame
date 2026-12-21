/**
 * Offline Node runtime verifier for an exported dynamic-link mini-game.
 *
 * Exercises the real exported `adapter.js`, `fetch.js`, `js/libs/godot.js`,
 * `engine/godot.dlink.callbacks.wasm`, `engine/godot.wasm.br`,
 * `engine/godot.side.wasm.br`, and the GDExtension side module under a strict
 * path-only `WXWebAssembly` / `TTWebAssembly` host without `WebAssembly.compile`,
 * `WebAssembly.Module`, or `WebAssembly.Instance`.
 *
 * Usage:
 *   node test/dlink/verify_dlink_runtime.mjs <exported-minigame-dir> [--void-grow]
 */

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { brotliDecompressSync } from "node:zlib";

const argv = process.argv.slice(2);
const voidGrow = argv.includes("--void-grow");
const targetArg = argv.find((arg) => !arg.startsWith("--"));
const exportRoot = path.resolve(targetArg || "build/dlink-test/douyin");

const EXT_LIB = "libdlink_probe.web.template_release.wasm32.nothreads.wasm";
const EXT_ENTRY = "dlink_probe_library_init";

if (!fs.existsSync(path.join(exportRoot, "js", "libs", "godot.js"))) {
  throw new Error(`Exported mini-game not found at ${exportRoot}. Run test/dlink/prepare_dlink_test.py first.`);
}

const manifestPath = path.join(exportRoot, ".godot-mini-game-export.json");
const manifest = fs.existsSync(manifestPath)
  ? JSON.parse(fs.readFileSync(manifestPath, "utf8"))
  : { platform: "douyin" };
const platform = manifest.platform || "douyin";

const nativeWasm = globalThis.WebAssembly;
const loadedPaths = [];
let tableSetCalls = 0;
let sawExtensionInitExport = false;

class HostTable extends nativeWasm.Table {
  grow(delta) {
    const previous = super.grow(delta);
    return voidGrow ? undefined : previous;
  }

  set(index, value) {
    if (!Number.isInteger(index)) {
      throw new TypeError("Table.set(): Argument 0 must be convertible to a valid number");
    }
    super.set(index, value);
    tableSetCalls += 1;
  }
}

const allowedWasmPaths = new Set([
  "engine/godot.dlink.callbacks.wasm",
  "engine/godot.wasm.br",
  "engine/godot.side.wasm.br",
  `engine/${EXT_LIB}`,
  `engine/${EXT_LIB}.br`,
]);

const pathOnlyWasmApi = {
  Table: HostTable,
  Memory: nativeWasm.Memory,
  Global: nativeWasm.Global,
  async instantiate(filePath, imports) {
    assert.equal(typeof filePath, "string", `Host WebAssembly.instantiate only accepts paths, got ${typeof filePath}`);
    assert.ok(allowedWasmPaths.has(filePath), `Unexpected WASM path requested: ${filePath}`);
    const fullPath = path.join(exportRoot, filePath);
    const raw = fs.readFileSync(fullPath);
    const wasmBytes = filePath.endsWith(".br") ? brotliDecompressSync(raw) : raw;
    const result = await nativeWasm.instantiate(wasmBytes, imports);
    if (filePath === `engine/${EXT_LIB}` || filePath === `engine/${EXT_LIB}.br`) {
      assert.equal(
        typeof result.instance.exports[EXT_ENTRY],
        "function",
        `GDExtension side module must export ${EXT_ENTRY}`,
      );
      sawExtensionInitExport = true;
    }
    loadedPaths.push(filePath);
    // Deliberately omit `module` (just like WeChat / TikTok native hosts).
    return { instance: result.instance };
  },
};

function makeCanvas() {
  return {
    width: 360,
    height: 640,
    style: {},
    getContext() {
      return {
        getContextAttributes: () => ({
          alpha: false,
          antialias: false,
          depth: true,
          stencil: false,
          premultipliedAlpha: true,
          preserveDrawingBuffer: false,
        }),
      };
    },
    addEventListener() {},
    removeEventListener() {},
  };
}

const hostApi = {
  env: { USER_DATA_PATH: "/tmp" },
  getWindowInfo: () => ({
    platform: "devtools",
    language: "en",
    windowWidth: 360,
    windowHeight: 640,
    screenWidth: 360,
    screenHeight: 640,
    pixelRatio: 2,
  }),
  getSystemInfoSync: () => ({
    platform: "devtools",
    language: "en",
    windowWidth: 360,
    windowHeight: 640,
    screenWidth: 360,
    screenHeight: 640,
    pixelRatio: 2,
  }),
  getFileSystemManager: () => ({
    readFile({ filePath, success, fail }) {
      try {
        const buf = fs.readFileSync(path.join(exportRoot, filePath));
        success({ data: buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength) });
      } catch (err) {
        fail({ errMsg: String(err) });
      }
    },
    writeFileSync() {},
  }),
  createCanvas: makeCanvas,
  createImage: () => ({}),
  getStorageSync: () => null,
  setStorageSync() {},
  removeStorageSync() {},
  clearStorageSync() {},
  getStorageInfoSync: () => ({ keys: [] }),
  onTouchStart() {},
  onTouchMove() {},
  onTouchEnd() {},
  onTouchCancel() {},
  onWindowResize() {},
};

globalThis.GameGlobal = {
  canvas: makeCanvas(),
  crypto: { getRandomValues: (view) => view },
};
globalThis.requestAnimationFrame = (fn) => setTimeout(fn, 0);
globalThis.cancelAnimationFrame = (id) => clearTimeout(id);

if (platform === "douyin") {
  globalThis.tt = hostApi;
  globalThis.TTWebAssembly = pathOnlyWasmApi;
} else if (platform === "tiktok") {
  globalThis.TTMinis = { game: hostApi };
  globalThis.TTWebAssembly = pathOnlyWasmApi;
} else {
  globalThis.wx = hostApi;
  globalThis.WXWebAssembly = pathOnlyWasmApi;
}

// Hide standard WebAssembly so adapter.js cannot fall back to WebAssembly.Module/Instance/compile.
globalThis.WebAssembly = undefined;

function dataUrl(source) {
  return `data:text/javascript;charset=utf-8,${encodeURIComponent(source)}`;
}

async function importExportedRuntime() {
  const runtimeSrc = fs.readFileSync(path.join(exportRoot, "js", "platform_runtime.js"), "utf8");
  const providerSrc = fs.readFileSync(path.join(exportRoot, "js", "platform_provider.js"), "utf8");
  const idbfsSrc = fs.readFileSync(path.join(exportRoot, "js", "idbfs_storage.js"), "utf8");
  const providerUrl = dataUrl(providerSrc);
  const runtimeUrl = dataUrl(runtimeSrc.replaceAll('"./platform_provider"', JSON.stringify(providerUrl)));
  const idbfsUrl = dataUrl(idbfsSrc);

  const adapterSrc = fs.readFileSync(path.join(exportRoot, "adapter.js"), "utf8")
    .replaceAll('"./js/platform_runtime"', JSON.stringify(runtimeUrl))
    .replaceAll('"./js/idbfs_storage"', JSON.stringify(idbfsUrl));
  await import(dataUrl(adapterSrc));

  const fetchSrc = fs.readFileSync(path.join(exportRoot, "fetch.js"), "utf8")
    .replaceAll('"./js/platform_runtime"', JSON.stringify(runtimeUrl));
  await import(dataUrl(fetchSrc));
  // On real mini-game hosts GameGlobal IS the global scope, so fetch.js replaces
  // global fetch; in Node we mirror that onto globalThis.
  globalThis.fetch = globalThis.GameGlobal.fetch;
}

async function main() {
  await importExportedRuntime();

  assert.equal(typeof globalThis.WebAssembly.instantiate, "function");
  assert.equal(globalThis.WebAssembly.compile, undefined, "Host must not expose WebAssembly.compile");
  assert.equal(globalThis.WebAssembly.Instance, undefined, "Host must not expose WebAssembly.Instance");
  assert.equal(new Uint8Array([0, 97, 115, 109]) instanceof globalThis.WebAssembly.Module, false);
  assert.throws(() => new globalThis.WebAssembly.Module(), TypeError, "Host must not allow new WebAssembly.Module()");

  const req = createRequire(import.meta.url);
  req(path.join(exportRoot, "js", "libs", "godot.js"));

  const dlinkMeta = globalThis.GameGlobal.__godotDlink;
  assert.ok(dlinkMeta && Array.isArray(dlinkMeta.modules), "__godotDlink metadata must be registered");
  assert.deepEqual(
    dlinkMeta.gdextensionLibs,
    [EXT_LIB],
    "__godotDlink.gdextensionLibs must declare the probe GDExtension",
  );

  const GodotFactory = globalThis.GameGlobal.Godot;
  assert.equal(typeof GodotFactory, "function", "GameGlobal.Godot must be defined");

  const runtime = await GodotFactory({
    noInitialRun: true,
    dynamicLibraries: ["engine/godot.side.wasm", ...dlinkMeta.gdextensionLibs],
    instantiateWasm(imports, onSuccess) {
      globalThis.WebAssembly.instantiate("engine/godot.wasm.br", imports).then((res) => {
        onSuccess(res.instance, res.module);
      });
      return {};
    },
  });

  assert.equal(typeof runtime.loadDynamicLibrary, "function", "runtime must expose loadDynamicLibrary");
  assert.equal(sawExtensionInitExport, true, "GDExtension library must be instantiated and export its init symbol");
  assert.equal(
    new Set(loadedPaths).size,
    4,
    `Expected all 4 WASM modules to load (callbacks, main, side, extension), got: ${loadedPaths.join(", ")}`,
  );
  assert.ok(tableSetCalls > 0, "Expected dynamic callback table allocations via Table.set");

  console.log(
    "DLINK_RUNTIME_VERIFY_PASS",
    JSON.stringify({ platform, voidGrow, tableSetCalls, loadedPaths }),
  );
}

const timer = setTimeout(() => {
  console.error("DLINK_RUNTIME_VERIFY_TIMEOUT");
  process.exit(1);
}, 30000);

main()
  .catch((err) => {
    console.error(err?.stack || err);
    process.exitCode = 1;
  })
  .finally(() => clearTimeout(timer));
