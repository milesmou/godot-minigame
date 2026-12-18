import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { runtimeSourceFor } from "./runtime_fixture.mjs";
const projectRoot = path.resolve(import.meta.dirname, "..");
const commonRoot = path.join(projectRoot, "addons/godot-minigame/editor/templates/common");

function read(relativePath) {
  return fs.readFileSync(path.join(commonRoot, relativePath), "utf8");
}

function moduleUrl(source) {
  return `data:text/javascript;charset=utf-8,${encodeURIComponent(source)}#${Date.now()}-${Math.random()}`;
}

function replaceSpecifier(source, specifier, replacement) {
  return source.replaceAll(JSON.stringify(specifier), JSON.stringify(replacement));
}

function makeCanvas() {
  return {
    width: 0,
    height: 0,
    style: {},
    getContext(type) { return { type, canvas: this }; },
  };
}

function installByteDanceGlobals(platform) {
  delete globalThis.wx;
  delete globalThis.tt;
  delete globalThis.TTMinis;
  delete globalThis.__godotMiniGamePlatformRuntime;
  delete globalThis.PlatformRuntime;
  delete globalThis.godotSdk;
  delete globalThis.godotMiniGameBridgeV1;
  delete globalThis.WXWebAssembly;
  delete globalThis.TTWebAssembly;

  const canvas = makeCanvas();
  const callbacks = {};
  let storageInfoCalls = 0;
  let wxAliasStorageInfoCalls = 0;
  let ttAliasStorageInfoCalls = 0;
  let batteryInfoCalls = 0;
  let batteryInfoSyncCalls = 0;
  globalThis.GameGlobal = { canvas };
  globalThis.requestAnimationFrame = (fn) => setTimeout(fn, 0);
  globalThis.cancelAnimationFrame = (id) => clearTimeout(id);
  const api = {
    env: { USER_DATA_PATH: "/tmp" },
    createCanvas: makeCanvas,
    createImage() { return {}; },
    getWindowInfo() {
      return {
        platform: "devtools",
        language: "en",
        windowWidth: 360,
        windowHeight: 780,
        screenWidth: 360,
        screenHeight: 780,
        pixelRatio: 2,
      };
    },
    getSystemInfoSync() { return this.getWindowInfo(); },
    getFileSystemManager() { return { writeFileSync() {} }; },
    getStorageSync() { return null; },
    setStorageSync() {},
    removeStorageSync() {},
    clearStorageSync() {},
    getStorageInfoSync() {
      storageInfoCalls += 1;
      return { keys: ["save"], currentSize: 3, limitSize: 10 };
    },
    getBatteryInfo(options) {
      batteryInfoCalls += 1;
      if (platform === "douyin") {
        options.success({ level: 64, isCharging: true });
      }
    },
    getBatteryInfoSync() {
      batteryInfoSyncCalls += 1;
      return { level: 32, isCharging: false };
    },
    request(options) {
      options.success({ data: "ok", statusCode: 200, errMsg: "request:ok", header: {} });
    },
    onTouchStart(fn) { callbacks.touchStart = fn; },
    onTouchMove(fn) { callbacks.touchMove = fn; },
    onTouchEnd(fn) { callbacks.touchEnd = fn; },
    onTouchCancel(fn) { callbacks.touchCancel = fn; },
    onWindowResize(fn) { callbacks.resize = fn; },
    onShow() {},
    onHide() {},
    loadSubpackage(options) { options.success(); },
  };
  if (platform === "douyin") {
    api.onError = () => {};
    globalThis.tt = api;
  } else {
    globalThis.GameGlobal.TTMinis = { game: api };
    globalThis.wx = {
      getStorageInfoSync() { wxAliasStorageInfoCalls += 1; },
    };
    globalThis.tt = {
      getStorageInfoSync() { ttAliasStorageInfoCalls += 1; },
    };
  }
  return {
    storageInfoCalls: () => storageInfoCalls,
    wxAliasStorageInfoCalls: () => wxAliasStorageInfoCalls,
    ttAliasStorageInfoCalls: () => ttAliasStorageInfoCalls,
    batteryInfoCalls: () => batteryInfoCalls,
    batteryInfoSyncCalls: () => batteryInfoSyncCalls,
  };
}

async function testByteDanceAdapterFetchLoaderAndSdkImports(platform) {
  const counters = installByteDanceGlobals(platform);

  const runtimeUrl = moduleUrl(runtimeSourceFor(platform));
  const idbfsUrl = moduleUrl(read("js/idbfs_storage.js"));

  const adapterUrl = moduleUrl(
    replaceSpecifier(
      replaceSpecifier(read("adapter.js"), "./js/platform_runtime", runtimeUrl),
      "./js/idbfs_storage",
      idbfsUrl,
    ),
  );
  await import(adapterUrl);

  const expectedDpr = 2;
  assert.equal(globalThis.GameGlobal.PlatformRuntime.platform, platform);
  assert.equal(globalThis.GameGlobal.__adapter.window.innerWidth, 360);
  assert.equal(globalThis.GameGlobal.__adapter.window.devicePixelRatio, expectedDpr);
  assert.equal(globalThis.GameGlobal.__adapter.canvas.clientWidth, 360);
  assert.equal(globalThis.GameGlobal.__adapter.canvas.width, 360 * expectedDpr);
  assert.equal(globalThis.GameGlobal.__adapter.canvas.height, 780 * expectedDpr);

  const fetchUrl = moduleUrl(
    replaceSpecifier(read("fetch.js"), "./js/platform_runtime", runtimeUrl),
  );
  await import(fetchUrl);
  assert.equal(typeof globalThis.GameGlobal.fetch, "function");

  const sdkUrl = moduleUrl(
    replaceSpecifier(read("js/libs/sdk.js"), "../platform_runtime", runtimeUrl),
  );
  const { GodotSDK } = await import(sdkUrl);
  const standaloneSdk = new GodotSDK();
  assert.equal(JSON.parse(standaloneSdk.getBridgeInfo()).platform, platform);

  const storage = globalThis.GameGlobal.__adapter.window.localStorage;
  const storageInfo = JSON.parse(standaloneSdk.storageGetAll());
  const batteryInfo = await new Promise((resolve) => {
    standaloneSdk.getBatteryInfo((...args) => resolve(args));
  });
  const batteryInfoSync = JSON.parse(standaloneSdk.getBatteryInfoSync());
  if (platform === "tiktok") {
    assert.equal(globalThis.TTMinis, undefined);
    assert.equal(storageInfo.supported, false);
    assert.deepEqual(storageInfo.keys, []);
    assert.match(storageInfo.error, /disabled on TikTok Native.*crash the host process/);
    assert.equal(storage.length, 0);
    assert.equal(storage.key(0), null);
    assert.equal(counters.storageInfoCalls(), 0);
    assert.equal(counters.wxAliasStorageInfoCalls(), 0);
    assert.equal(counters.ttAliasStorageInfoCalls(), 0);
    assert.deepEqual(batteryInfo, [
      0,
      false,
      "",
      "TTMinis.game.getBatteryInfo is not supported on TikTok Native",
    ]);
    assert.deepEqual(batteryInfoSync, {
      supported: false,
      error: "TTMinis.game.getBatteryInfoSync is not supported on TikTok Native",
    });
    assert.equal(counters.batteryInfoCalls(), 0);
    assert.equal(counters.batteryInfoSyncCalls(), 0);
  } else {
    assert.deepEqual(storageInfo, { keys: ["save"], size: 3, limit: 10 });
    assert.equal(storage.length, 1);
    assert.equal(storage.key(0), "save");
    assert.equal(counters.storageInfoCalls(), 3);
    assert.deepEqual(batteryInfo, [64, true, JSON.stringify({ level: 64, isCharging: true }), ""]);
    assert.deepEqual(batteryInfoSync, { level: 32, isCharging: false });
    assert.equal(counters.batteryInfoCalls(), 1);
    assert.equal(counters.batteryInfoSyncCalls(), 1);
  }

  const godotStubUrl = moduleUrl("export {};");
  const imageLoaderStubUrl = moduleUrl(
    "export function waitForImage() { return Promise.resolve(); }",
  );
  const cacheConfigStubUrl = moduleUrl(
    "export default Object.freeze({ cacheMaxMb: 64, cacheWarningPercent: 0.85, cacheTargetPercent: 0.7, cacheDirectories: ['.godot-minigame-cache', 'resource-packs-cache'] });",
  );
  let loaderSource = read("js/loader.js");
  loaderSource = replaceSpecifier(loaderSource, "./libs/godot", godotStubUrl);
  loaderSource = replaceSpecifier(loaderSource, "./libs/sdk", sdkUrl);
  loaderSource = replaceSpecifier(loaderSource, "./image_loader", imageLoaderStubUrl);
  loaderSource = replaceSpecifier(loaderSource, "./cache_config", cacheConfigStubUrl);
  loaderSource = replaceSpecifier(loaderSource, "./platform_runtime", runtimeUrl);
  const { default: Loader } = await import(moduleUrl(loaderSource));

  assert.equal(typeof Loader, "function");
  assert.equal(globalThis.GameGlobal.godotSdk, globalThis.godotSdk);
  assert.equal(globalThis.GameGlobal.__adapter.window.godotSdk, globalThis.godotSdk);
  assert.equal(globalThis.GameGlobal.godotMiniGameBridgeV1, globalThis.godotSdk);
  assert.equal(globalThis.GameGlobal.__adapter.window.godotMiniGameBridgeV1, globalThis.godotSdk);
  assert.equal(JSON.parse(globalThis.godotSdk.getBridgeInfo()).platform, platform);
}

for (const platform of ["douyin", "tiktok"]) {
  await testByteDanceAdapterFetchLoaderAndSdkImports(platform);
}

// Verify Douyin game.json.template enables iOS High Performance+ mode.
{
  const douyinGameJson = JSON.parse(
    fs.readFileSync(
      path.join(projectRoot, "addons/godot-minigame/editor/templates/douyin/game.json.template"),
      "utf8",
    ),
  );
  assert.equal(douyinGameJson.enableIOSHighPerformanceMode, true);
  assert.equal(douyinGameJson.enableIOSHighPerformanceModePlus, true);
}

// Verify GodotDisplayVK (<input>/<textarea>) bridges to Douyin virtual keyboard
// and partial native AudioContext degrades safely without throwing.
{
  installByteDanceGlobals("douyin");
  const kbEvents = { input: [], confirm: [], complete: [] };
  const kbCalls = { show: [], hide: 0 };
  globalThis.tt.showKeyboard = (opts) => { kbCalls.show.push(opts); };
  globalThis.tt.hideKeyboard = () => { kbCalls.hide += 1; };
  globalThis.tt.onKeyboardInput = (fn) => { kbEvents.input.push(fn); };
  globalThis.tt.offKeyboardInput = (fn) => { kbEvents.input = kbEvents.input.filter((x) => x !== fn); };
  globalThis.tt.onKeyboardConfirm = (fn) => { kbEvents.confirm.push(fn); };
  globalThis.tt.offKeyboardConfirm = (fn) => { kbEvents.confirm = kbEvents.confirm.filter((x) => x !== fn); };
  globalThis.tt.onKeyboardComplete = (fn) => { kbEvents.complete.push(fn); };
  globalThis.tt.offKeyboardComplete = (fn) => { kbEvents.complete = kbEvents.complete.filter((x) => x !== fn); };
  // Partial AudioContext (simulating older iOS Douyin missing some WebAudio node factories)
  globalThis.tt.getAudioContext = () => ({
    sampleRate: 44100,
    state: "running",
    currentTime: 0,
    destination: { connect() {}, disconnect() {} },
    listener: {},
  });

  const runtimeUrl = moduleUrl(runtimeSourceFor("douyin"));
  const idbfsUrl = moduleUrl(read("js/idbfs_storage.js"));
  const adapterSource = replaceSpecifier(
    replaceSpecifier(read("adapter.js"), "./js/platform_runtime", runtimeUrl),
    "./js/idbfs_storage",
    idbfsUrl,
  );
  await import(moduleUrl(adapterSource));

  const adapter = globalThis.GameGlobal.__adapter;
  assert.equal(typeof adapter.canvas.insertAdjacentElement, "function");
  assert.equal("ontouchstart" in adapter.window, true);

  const inputEl = adapter.document.createElement("input");
  const receivedInputs = [];
  const receivedKeys = [];
  let blurCount = 0;
  inputEl.addEventListener("input", () => receivedInputs.push([inputEl.value, inputEl.selectionEnd]));
  inputEl.addEventListener("keydown", (e) => receivedKeys.push(["keydown", e.key]));
  inputEl.addEventListener("keyup", (e) => receivedKeys.push(["keyup", e.key]));
  inputEl.addEventListener("blur", () => { blurCount += 1; });

  inputEl.value = "init";
  inputEl.focus();
  assert.equal(kbCalls.show.length, 1);
  assert.equal(kbCalls.show[0].defaultValue, "init");
  assert.equal(kbCalls.show[0].multiple, false);

  for (const fn of kbEvents.input.slice()) fn({ value: "hello" });
  assert.deepEqual(receivedInputs, [["hello", 5]]);

  for (const fn of kbEvents.confirm.slice()) fn({ value: "hello!" });
  assert.deepEqual(receivedInputs, [["hello", 5], ["hello!", 6]]);
  assert.deepEqual(receivedKeys, [["keydown", "Enter"], ["keyup", "Enter"]]);

  inputEl.blur();
  assert.equal(kbCalls.hide, 1);
  assert.equal(blurCount, 1);
  assert.equal(kbEvents.input.length, 0);

  // Partial native AudioContext should not throw when Godot calls missing factories.
  const audioCtx = new adapter.window.AudioContext();
  assert.ok(audioCtx.createGain());
  assert.ok(audioCtx.createChannelSplitter(2));
  assert.ok(audioCtx.createDynamicsCompressor());
  assert.ok(audioCtx.createBufferSource());
  await audioCtx.resume();
}

console.log("tt_platform_smoke.test.mjs: ok");
