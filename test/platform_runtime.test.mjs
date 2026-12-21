import assert from "node:assert/strict";
import { runtimeSourceFor } from "./runtime_fixture.mjs";

function moduleUrl(source) {
  return `data:text/javascript;charset=utf-8,${encodeURIComponent(source)}#${Date.now()}-${Math.random()}`;
}

async function loadRuntime({
  wxApi,
  ttApi,
  tiktokApi,
  gameGlobalTiktokApi,
  platform = "wechat",
  cachedRuntime,
  wxWebAssembly,
  ttWebAssembly,
  gameGlobalTtWebAssembly,
} = {}) {
  delete globalThis.wx;
  delete globalThis.tt;
  delete globalThis.TTMinis;
  delete globalThis.WXWebAssembly;
  delete globalThis.TTWebAssembly;
  delete globalThis.__godotMiniGamePlatformRuntime;
  delete globalThis.PlatformRuntime;
  globalThis.GameGlobal = {};
  if (cachedRuntime) {
    globalThis.__godotMiniGamePlatformRuntime = cachedRuntime;
    globalThis.GameGlobal.__godotMiniGamePlatformRuntime = cachedRuntime;
  }
  if (wxApi) globalThis.wx = wxApi;
  if (ttApi) globalThis.tt = ttApi;
  if (tiktokApi) globalThis.TTMinis = { game: tiktokApi };
  if (gameGlobalTiktokApi) globalThis.GameGlobal.TTMinis = { game: gameGlobalTiktokApi };
  if (wxWebAssembly) globalThis.WXWebAssembly = wxWebAssembly;
  if (ttWebAssembly) globalThis.TTWebAssembly = ttWebAssembly;
  if (gameGlobalTtWebAssembly) globalThis.GameGlobal.TTWebAssembly = gameGlobalTtWebAssembly;

  const source = runtimeSourceFor(platform);
  return import(moduleUrl(source));
}

function makeApi() {
  return {
    createCanvas() { return {}; },
    request() {},
    getStorageSync() { return null; },
    setStorageSync() {},
  };
}

async function testWxOnlyDetection() {
  const wxApi = makeApi();
  const { PlatformRuntime } = await loadRuntime({ wxApi });

  assert.equal(PlatformRuntime.platform, "wechat");
  assert.equal(PlatformRuntime.apiPrefix, "wx");
  assert.equal(PlatformRuntime.storageBackend, "files");
  assert.equal(PlatformRuntime.requireApi("test"), wxApi);
  assert.equal(PlatformRuntime.capabilities.canvas, true);
  assert.equal(PlatformRuntime.capabilities.request, true);
  assert.equal(PlatformRuntime.brand, "godot-mini-game-platform-runtime");
  assert.equal(PlatformRuntime.schemaVersion, 1);
  assert.equal(PlatformRuntime.abiVersion, 1);
  assert.equal(PlatformRuntime.requirePlatform("wechat", "test"), wxApi);
  assert.equal(PlatformRuntime.requireCapabilities(["canvas", "request"], "test"), wxApi);
  assert.equal(globalThis.GameGlobal.PlatformRuntime, PlatformRuntime);
  assert.equal(globalThis.__godotMiniGamePlatformRuntime, PlatformRuntime);
}

async function testTtOnlyDetection() {
  const ttApi = makeApi();
  const { PlatformRuntime } = await loadRuntime({ platform: "douyin", ttApi });

  assert.equal(PlatformRuntime.platform, "douyin");
  assert.equal(PlatformRuntime.apiPrefix, "tt");
  assert.equal(PlatformRuntime.storageBackend, "files");
  assert.equal(PlatformRuntime.requireApi("test"), ttApi);
  assert.equal(PlatformRuntime.getBridgeInfo().abiVersion, 1);
  assert.equal(PlatformRuntime.getBridgeInfo().platform, "douyin");
  assert.throws(
    () => PlatformRuntime.requirePlatform("wechat", "WeChat entrypoint"),
    /requires wechat, exported for douyin/,
  );
}

async function testTiktokOnlyDetection() {
  const tiktokApi = {
    ...makeApi(),
    onShow() {},
    onHide() {},
  };
  const ttWebAssembly = { instantiate() {} };
  const { PlatformRuntime } = await loadRuntime({ platform: "tiktok", tiktokApi, ttWebAssembly });

  assert.equal(PlatformRuntime.platform, "tiktok");
  assert.equal(PlatformRuntime.apiPrefix, "TTMinis.game");
  assert.equal(PlatformRuntime.storageBackend, "files");
  assert.equal(PlatformRuntime.requireApi("test"), tiktokApi);
  assert.equal(PlatformRuntime.requirePlatform("tiktok", "TikTok entrypoint"), tiktokApi);
  assert.deepEqual(PlatformRuntime.getNativeWebAssemblyApis(), [ttWebAssembly]);
  assert.equal(PlatformRuntime.capabilities.lifecycle, true);
  assert.equal(PlatformRuntime.capabilities.runtimeError, false);
}

async function testGameGlobalTiktokDetection() {
  const gameGlobalTiktokApi = makeApi();
  const wxApi = makeApi();
  const ttApi = makeApi();
  const { PlatformRuntime } = await loadRuntime({
    platform: "tiktok", wxApi,
    ttApi,
    gameGlobalTiktokApi,
  });

  assert.equal(globalThis.TTMinis, undefined);
  assert.equal(PlatformRuntime.platform, "tiktok");
  assert.equal(PlatformRuntime.apiPrefix, "TTMinis.game");
  assert.equal(PlatformRuntime.storageBackend, "files");
  assert.equal(PlatformRuntime.api, gameGlobalTiktokApi);
  assert.notEqual(PlatformRuntime.api, wxApi);
  assert.notEqual(PlatformRuntime.api, ttApi);
}

async function testNeitherProviderHasADescriptiveFailure() {
  const { PlatformRuntime } = await loadRuntime();

  assert.equal(PlatformRuntime.available, false);
  assert.equal(PlatformRuntime.platform, "wechat");
  assert.equal(PlatformRuntime.apiPrefix, "wx");
  assert.equal(PlatformRuntime.storageBackend, "files");
  assert.equal(PlatformRuntime.capabilities.canvas, false);
  assert.throws(
    () => PlatformRuntime.requireApi("adapter"),
    (error) => error instanceof Error
      && !(error instanceof ReferenceError)
      && error.message.includes("requires wx on wechat"),
  );
}

async function testOnlyExportedHostIsRead() {
  const hosts = { wechat: "wx", douyin: "tt", tiktok: "TTMinis" };
  for (const [platform, name] of Object.entries(hosts)) {
    const api = makeApi();
    const other = Object.keys(hosts).find(key => key !== platform);
    globalThis.GameGlobal = { __platform: other };
    try {
      for (const key of [...Object.values(hosts), "WXWebAssembly", "TTWebAssembly"]) {
        const expected = key === name || key === (platform === "wechat" ? "WXWebAssembly" : "TTWebAssembly");
        Object.defineProperty(globalThis, key, {
          configurable: true,
          get() {
            assert.ok(expected, "unexpected host access: " + key);
            return key === "TTMinis" ? { game: api } : api;
          },
        });
      }
      const { PlatformRuntime } = await import(moduleUrl(runtimeSourceFor(platform)));
      assert.equal(PlatformRuntime.platform, platform);
      assert.equal(PlatformRuntime.api, api);
      assert.deepEqual(PlatformRuntime.getNativeWebAssemblyApis(), [api]);
    } finally {
      for (const key of [...Object.values(hosts), "WXWebAssembly", "TTWebAssembly"]) delete globalThis[key];
    }
  }
}

async function testNativeWebAssemblySelectionSupportsBothByteDanceIdentities() {
  const ttWebAssembly = { instantiate() {} };
  const douyin = await loadRuntime({ platform: "douyin", ttApi: makeApi(), ttWebAssembly });
  assert.deepEqual(douyin.PlatformRuntime.getNativeWebAssemblyApis(), [ttWebAssembly]);

  const tiktok = await loadRuntime({ platform: "tiktok", tiktokApi: makeApi(), ttWebAssembly });
  assert.deepEqual(tiktok.PlatformRuntime.getNativeWebAssemblyApis(), [ttWebAssembly]);

  const gameGlobalTtWebAssembly = { instantiate() {} };
  const nested = await loadRuntime({ platform: "tiktok", tiktokApi: makeApi(), gameGlobalTtWebAssembly });
  assert.deepEqual(nested.PlatformRuntime.getNativeWebAssemblyApis(), [gameGlobalTtWebAssembly]);
}

async function testCapabilityFailureListsEveryMissingRequirement() {
  const { PlatformRuntime } = await loadRuntime({ wxApi: {} });

  assert.throws(
    () => PlatformRuntime.requireCapabilities(["canvas", "fileSystem", "touch"], "adapter"),
    /adapter is missing required capabilities: canvas, fileSystem, touch/,
  );
}

async function testSystemInfoSupportsEitherPlatformApi() {
  const modern = await loadRuntime({
    wxApi: { getWindowInfo() { return { windowWidth: 320, pixelRatio: 2 }; } },
  });
  assert.equal(modern.PlatformRuntime.capabilities.windowInfo, true);
  assert.deepEqual(modern.PlatformRuntime.getSystemInfo(), { windowWidth: 320, pixelRatio: 2 });

  const legacy = await loadRuntime({
    platform: "douyin",
    ttApi: { getSystemInfoSync() { return { platform: "devtools", windowHeight: 700 }; } },
  });
  assert.equal(legacy.PlatformRuntime.capabilities.windowInfo, true);
  assert.deepEqual(legacy.PlatformRuntime.getSystemInfo(), {
    platform: "devtools",
    windowHeight: 700,
  });
}

async function testForeignCachedRuntimeIsRejected() {
  const staleRuntime = {
    getBridgeInfo() { return { abiVersion: 0 }; },
  };
  const { PlatformRuntime } = await loadRuntime({
    wxApi: makeApi(),
    cachedRuntime: staleRuntime,
  });

  assert.notEqual(PlatformRuntime, staleRuntime);
  assert.equal(PlatformRuntime.abiVersion, 1);
  assert.equal(globalThis.__godotMiniGamePlatformRuntime, PlatformRuntime);
}

async function testSystemInfoAndFileSystemManagerCaching() {
  let infoCalls = 0;
  let fsCalls = 0;
  const fsInstance = { readFile() {} };
  const { PlatformRuntime } = await loadRuntime({
    wxApi: {
      getWindowInfo() { infoCalls += 1; return { windowWidth: 320 + infoCalls, pixelRatio: 2 }; },
      getFileSystemManager() { fsCalls += 1; return fsInstance; },
    },
  });

  const first = PlatformRuntime.getSystemInfo();
  const second = PlatformRuntime.getSystemInfo();
  assert.equal(first, second, "getSystemInfo must return cached object between resizes");
  assert.equal(infoCalls, 1);

  PlatformRuntime.invalidateSystemInfo();
  const refreshed = PlatformRuntime.getSystemInfo();
  assert.equal(infoCalls, 2);
  assert.equal(refreshed.windowWidth, 322);

  assert.equal(PlatformRuntime.getFileSystemManager(), fsInstance);
  assert.equal(PlatformRuntime.getFileSystemManager(), fsInstance);
  assert.equal(fsCalls, 1, "getFileSystemManager must cache the host singleton");
}

await testWxOnlyDetection();
await testTtOnlyDetection();
await testTiktokOnlyDetection();
await testGameGlobalTiktokDetection();
await testNeitherProviderHasADescriptiveFailure();
await testOnlyExportedHostIsRead();
await testNativeWebAssemblySelectionSupportsBothByteDanceIdentities();
await testCapabilityFailureListsEveryMissingRequirement();
await testSystemInfoSupportsEitherPlatformApi();
await testForeignCachedRuntimeIsRejected();
await testSystemInfoAndFileSystemManagerCaching();

console.log("platform_runtime.test.mjs: ok");
