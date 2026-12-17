import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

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

function makeWebGl(width = 390, height = 844) {
  const viewportCalls = [];
  let deleteTextureCalls = 0;
  return {
    VERTEX_SHADER: 1,
    FRAGMENT_SHADER: 2,
    ARRAY_BUFFER: 3,
    STATIC_DRAW: 4,
    FLOAT: 5,
    TEXTURE_2D: 6,
    TEXTURE_WRAP_S: 7,
    TEXTURE_WRAP_T: 8,
    TEXTURE_MIN_FILTER: 9,
    TEXTURE_MAG_FILTER: 10,
    CLAMP_TO_EDGE: 11,
    LINEAR: 12,
    RGBA: 13,
    UNSIGNED_BYTE: 14,
    COLOR_BUFFER_BIT: 15,
    DEPTH_BUFFER_BIT: 16,
    STENCIL_BUFFER_BIT: 32,
    TRIANGLES: 17,
    MAX_VERTEX_ATTRIBS: 18,
    RENDERER: 19,
    VERSION: 20,
    FRAMEBUFFER: 21,
    RENDERBUFFER: 22,
    drawingBufferWidth: width,
    drawingBufferHeight: height,
    createShader() { return {}; },
    shaderSource() {},
    compileShader() {},
    createProgram() { return {}; },
    attachShader() {},
    linkProgram() {},
    useProgram() {},
    createBuffer() { return {}; },
    bindBuffer() {},
    bufferData() {},
    getAttribLocation() { return 0; },
    vertexAttribPointer() {},
    enableVertexAttribArray() {},
    disableVertexAttribArray() {},
    createTexture() { return {}; },
    bindTexture() {},
    texParameteri() {},
    viewport(...args) { viewportCalls.push(args); },
    texImage2D() {},
    clearColor() {},
    clear() {},
    drawArrays() {},
    deleteBuffer() {},
    deleteTexture() { deleteTextureCalls += 1; },
    deleteShader() {},
    deleteProgram() {},
    bindFramebuffer() {},
    bindRenderbuffer() {},
    getParameter(name) {
      if (name === this.MAX_VERTEX_ATTRIBS) return 2;
      if (name === this.RENDERER) return "test renderer";
      if (name === this.VERSION) return "WebGL 2 test";
      return 0;
    },
    viewportCalls,
    deleteTextureCalls: () => deleteTextureCalls,
  };
}

function make2dContext() {
  return {
    beginPath() {},
    arc() {},
    fill() {},
    scale() {},
    fillRect() {},
    drawImage() {},
    fillText() {},
    clearRect() {},
  };
}

async function loadLoaderFixture(platform = "wechat", renderDpr = 3, options = {}) {
  delete globalThis.wx;
  delete globalThis.tt;
  delete globalThis.TTMinis;
  delete globalThis.GameGlobal;
  delete globalThis.__godotMiniGamePlatformRuntime;
  delete globalThis.PlatformRuntime;
  delete globalThis.godotSdk;
  delete globalThis.godotMiniGameBridgeV1;

  const gl = makeWebGl(390 * renderDpr, 844 * renderDpr);
  const mainCanvas = {
    width: 390 * renderDpr,
    height: 844 * renderDpr,
    getContext(type) { return type === "webgl2" ? gl : null; },
  };
  const loadingCanvas = {
    width: 0,
    height: 0,
    getContext(type) { return type === "2d" ? make2dContext() : null; },
  };
  const clearedTimers = [];
  const windowListeners = new Map();
  let timerCount = 0;
  let intervalHandler = null;
  let hideHandler = null;
  let fileSystemManagerCalls = 0;
  const adapterWindow = {
    innerWidth: 390,
    innerHeight: 844,
    devicePixelRatio: renderDpr,
    setInterval(handler, delay) {
      assert.equal(delay, 5000);
      timerCount += 1;
      intervalHandler = handler;
      return 101;
    },
    clearInterval(id) {
      clearedTimers.push(id);
      intervalHandler = null;
    },
    addEventListener(type, fn) {
      if (!windowListeners.has(type)) windowListeners.set(type, new Set());
      windowListeners.get(type).add(fn);
    },
    removeEventListener(type, fn) { windowListeners.get(type)?.delete(fn); },
  };
  const hostCrypto = { getRandomValues(view) { return view; } };
  const engineCalls = {
    init: 0,
    preload: 0,
    start: 0,
    quit: 0,
    sync: 0,
    forceSync: 0,
    order: [],
    copied: [],
    ensured: [],
  };

  class FakeEngine {
    constructor() {
      this.config = {
        args: [],
        persistentPaths: ["/userfs"],
        update(options) { Object.assign(this, options || {}); },
      };
    }
    async init(executable) {
      this.executable = executable;
      this.rtenv = {
        forcePersistentSync: () => {
          engineCalls.forceSync += 1;
          return Promise.resolve(true);
        },
      };
      engineCalls.init += 1;
      engineCalls.order.push("init");
    }
    async preloadFile(file, target) {
      this.preloaded = [file, target];
      engineCalls.preload += 1;
      engineCalls.order.push("preload");
    }
    ensureFSDirectory(path) {
      engineCalls.ensured.push(path);
      engineCalls.order.push(`ensure:${path}`);
    }
    copyToFS(file, bytes) {
      engineCalls.copied.push([file, [...new Uint8Array(bytes)]]);
      engineCalls.order.push(`copy:${file}`);
    }
    copyFSToAdapter() { engineCalls.sync += 1; return Promise.resolve(); }
    async start() {
      engineCalls.loadingCleanedBeforeStart = gl.deleteTextureCalls() > 0;
      engineCalls.start += 1;
      engineCalls.order.push("start");
      const bridge = globalThis.godotSdk.firstFrameBridge;
      bridge.arm();
      if (!engineCalls.deferFirstFrame) bridge.drawn();
    }
    requestQuit() { engineCalls.quit += 1; }
  }

  globalThis.GameGlobal = {
    __platform: platform,
    __adapter: { canvas: mainCanvas, window: adapterWindow },
    canvas: mainCanvas,
    crypto: hostCrypto,
    Engine: FakeEngine,
  };
  const idbfsCalls = { configure: 0, config: null };
  if (options.withIdbfs) {
    globalThis.GameGlobal.__godotMinigameIDBFS = {
      async configure(config) {
        idbfsCalls.configure += 1;
        idbfsCalls.config = config;
        return { removedFiles: 0, freedBytes: 0, evictedCount: 0 };
      },
    };
  }
  const hostApi = {
    env: { USER_DATA_PATH: "/tmp" },
    createCanvas() { return loadingCanvas; },
    createImage() { return { complete: true, src: "" }; },
    getWindowInfo() {
      return { windowWidth: 390, windowHeight: 844, pixelRatio: 3 };
    },
    getFileSystemManager() {
      fileSystemManagerCalls += 1;
      return {
        access(options) { options.success({}); },
        mkdir(options) { options.success({}); },
        readdir(options) {
          options.success({ files: options.dirPath.endsWith("/userfs") ? ["slot.save"] : [] });
        },
        stat(options) {
          options.success({
            stats: {
              isDirectory() { return false; },
              isFile() { return true; },
            },
          });
        },
        readFile(options) { options.success({ data: new Uint8Array([7, 8, 9]).buffer }); },
      };
    },
    loadSubpackage(options) { options.success(); },
    onShow() {},
    onHide(handler) { hideHandler = handler; },
    offHide(handler) { if (hideHandler === handler) hideHandler = null; },
  };
  if (platform === "wechat") {
    globalThis.wx = hostApi;
  } else if (platform === "douyin") {
    globalThis.tt = hostApi;
  } else {
    globalThis.GameGlobal.TTMinis = { game: hostApi };
  }

  const runtimeUrl = moduleUrl(read("js/platform_runtime.js"));
  const sdkUrl = moduleUrl(
    replaceSpecifier(read("js/libs/sdk.js"), "../platform_runtime", runtimeUrl),
  );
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
  const loaderModule = await import(moduleUrl(loaderSource));

  return {
    Loader: loaderModule.default,
    adapterWindow,
    clearedTimers,
    engineCalls,
    idbfsCalls,
    hostCrypto,
    loadingCanvas,
    mainCanvas,
    gl,
    hostApi,
    fileSystemManagerCalls: () => fileSystemManagerCalls,
    timerCount: () => timerCount,
    triggerWindowResize(width, height) {
      adapterWindow.innerWidth = width;
      adapterWindow.innerHeight = height;
      mainCanvas.width = width * adapterWindow.devicePixelRatio;
      mainCanvas.height = height * adapterWindow.devicePixelRatio;
      gl.drawingBufferWidth = mainCanvas.width;
      gl.drawingBufferHeight = mainCanvas.height;
      for (const fn of windowListeners.get("resize") || []) fn({ type: "resize" });
    },
    windowListenerCount: (type) => windowListeners.get(type)?.size || 0,
    triggerInterval: () => { if (intervalHandler) intervalHandler(); },
    triggerHide: () => { if (hideHandler) hideHandler(); },
  };
}

async function testWeChatCanvasSingleLoadAndDispose() {
  const fixture = await loadLoaderFixture();
  const loader = new fixture.Loader();

  assert.equal(fixture.mainCanvas.width, 1170, "WeChat must preserve the physical backing width");
  assert.equal(fixture.mainCanvas.height, 2532, "WeChat must preserve the physical backing height");
  assert.equal(fixture.loadingCanvas.width, 1170, "loading canvas must use physical DPR");
  assert.equal(fixture.loadingCanvas.height, 2532, "loading canvas must use physical DPR");
  assert.deepEqual(fixture.gl.viewportCalls, [[0, 0, 1170, 2532]]);
  assert.equal(globalThis.GameGlobal.crypto, fixture.hostCrypto, "host crypto must not be replaced");

  const first = loader.load();
  const second = loader.load();
  assert.equal(first, second, "load() must return one stable promise");
  const engine = await first;

  assert.ok(fixture.gl.viewportCalls.length >= 4, "each loading blit must refresh the viewport");
  for (const viewport of fixture.gl.viewportCalls) {
    assert.deepEqual(viewport, [0, 0, 1170, 2532]);
  }

  assert.equal(fixture.engineCalls.start, 1);
  assert.equal(
    fixture.engineCalls.loadingCleanedBeforeStart,
    true,
    "the loading renderer must release the shared WebGL context before Godot callMain",
  );
  assert.equal(fixture.engineCalls.init, 1);
  assert.equal(fixture.engineCalls.preload, 1);
  assert.deepEqual(fixture.engineCalls.ensured, ["/userfs"]);
  assert.deepEqual(fixture.engineCalls.copied, [["/userfs/slot.save", [7, 8, 9]]]);
  assert.ok(
    fixture.engineCalls.order.indexOf("copy:/userfs/slot.save")
      < fixture.engineCalls.order.indexOf("start"),
    "host saves must be restored before Engine.start() invokes callMain",
  );
  assert.equal(fixture.timerCount(), 1);
  assert.equal(loader.state, "running");
  assertLoadingSurfaceReleased(loader, fixture);
  assert.equal(engine.config.canvas, fixture.mainCanvas);
  assert.equal(engine.config.experimentalVK, true);
  assert.deepEqual(engine.config.persistentPaths, []);
  assert.deepEqual(engine.config.args, ["--main-pack", "engine/godot.pck"]);
  assert.equal(globalThis.GameGlobal.godotMiniGameBridgeV1, globalThis.godotSdk);

  fixture.triggerHide();
  await loader._syncPromise;
  assert.equal(fixture.engineCalls.sync, 1, "app hide must flush user:// immediately");

  loader.dispose();
  loader.dispose();
  assert.equal(loader.state, "disposed");
  assertLoadingSurfaceReleased(loader, fixture);
  assert.deepEqual(fixture.clearedTimers, [101]);
  assert.equal(fixture.engineCalls.quit, 1);
  fixture.triggerHide();
  assert.equal(fixture.engineCalls.sync, 1, "dispose must detach the hide flush listener");
  await assert.rejects(loader.load(), /Cannot load after dispose/);
}

async function testLoadingBlitTracksDrawingBufferResize() {
  // Give the destination a different scale from the loading texture.
  const fixture = await loadLoaderFixture("wechat", 1);
  const loader = new fixture.Loader();

  assert.equal(fixture.windowListenerCount("resize"), 1);
  fixture.triggerWindowResize(430, 932);

  assert.deepEqual(
    fixture.gl.viewportCalls.at(-1),
    [0, 0, 430, 932],
    "loading blit must use the current destination framebuffer size",
  );
  assert.equal(fixture.loadingCanvas.width, 1290);
  assert.equal(fixture.loadingCanvas.height, 2796);
  loader.dispose();
  assert.equal(fixture.windowListenerCount("resize"), 0);
}

async function testLoadFailureIsObservableAndStable() {
  const fixture = await loadLoaderFixture();
  const failure = new Error("engine start failed");
  globalThis.GameGlobal.Engine = class FailingEngine {
    constructor() {
      this.config = {
        args: [],
        update(options) { Object.assign(this, options || {}); },
      };
    }
    init() { this.rtenv = {}; return Promise.resolve(); }
    preloadFile() { return Promise.resolve(); }
    ensureFSDirectory() {}
    copyToFS() {}
    start() { return Promise.reject(failure); }
  };
  const loader = new fixture.Loader();
  const first = loader.load();
  const second = loader.load();

  assert.equal(first, second);
  const originalConsoleError = console.error;
  console.error = () => {};
  try {
    await assert.rejects(first, (error) => error === failure);
  } finally {
    console.error = originalConsoleError;
  }
  assert.equal(loader.state, "failed");
  assert.equal(fixture.timerCount(), 0);
  assertLoadingSurfaceReleased(loader, fixture);
}

function assertLoadingSurfaceReleased(loader, fixture) {
  assert.equal(fixture.loadingCanvas.width, 1);
  assert.equal(fixture.loadingCanvas.height, 1);
  for (const field of ["loadingCanvas", "loadingCtx", "bgImage", "logoImage", "screenTexture", "screenCtx", "cleanWebgl"]) {
    assert.equal(loader[field], null, `${field} must not retain loading resources`);
  }
  assert.equal(fixture.mainCanvas.width, 1170, "cleanup must not resize the engine canvas");
  assert.equal(fixture.mainCanvas.height, 2532);
  assert.equal(fixture.mainCanvas.getContext("webgl2"), fixture.gl, "the engine keeps its WebGL context");
  assert.equal(fixture.gl.deleteTextureCalls(), 1, "cleanup must release each loading texture once");
}

async function testDisposeBeforeLoadReleasesLoadingSurface() {
  const fixture = await loadLoaderFixture();
  const loader = new fixture.Loader();
  loader.dispose();
  loader.dispose();
  assertLoadingSurfaceReleased(loader, fixture);
  assert.equal(fixture.engineCalls.start, 0);
  assert.equal(fixture.windowListenerCount("resize"), 0);
}

async function testDisposedLoaderIgnoresLateSubpackageSuccess() {
  const fixture = await loadLoaderFixture();
  let finishSubpackage;
  fixture.hostApi.loadSubpackage = (options) => { finishSubpackage = options.success; };
  const loader = new fixture.Loader();
  const pending = loader.load();
  while (!finishSubpackage) await Promise.resolve();
  loader.dispose();
  const originalConsoleError = console.error;
  console.error = () => {};
  try {
    finishSubpackage();
    await assert.rejects(pending, /Load was disposed/);
  } finally {
    console.error = originalConsoleError;
  }
  assertLoadingSurfaceReleased(loader, fixture);
  assert.equal(fixture.engineCalls.start, 0);
  assert.equal(loader.state, "disposed");
}

async function testHideQueuesLatestSaveBehindInflightWrite() {
  const fixture = await loadLoaderFixture();
  const loader = new fixture.Loader();
  const engine = await loader.load();
  let gameFile = new Uint8Array([1]);
  let hostFile;
  let finishFirstWrite;
  let writes = 0;
  engine.copyFSToAdapter = () => {
    const snapshot = gameFile.slice();
    writes++;
    if (writes === 1) {
      return new Promise((resolve) => {
        finishFirstWrite = () => { hostFile = snapshot; resolve(); };
      });
    }
    hostFile = snapshot;
    return Promise.resolve();
  };
  fixture.triggerInterval();
  const pending = loader._syncPromise;
  assert.ok(pending, "the five-second timer must start a flush");
  while (!finishFirstWrite) await Promise.resolve();
  gameFile = new Uint8Array([2]);
  fixture.triggerHide();
  fixture.triggerHide();
  assert.equal(loader._syncPromise, pending, "the shared promise covers the follow-up write");
  assert.equal(loader._flushPersistentFiles("interval"), pending);
  finishFirstWrite();
  await pending;
  assert.equal(writes, 2, "multiple hide events coalesce into one latest-state follow-up");
  assert.deepEqual([...hostFile], [2]);
  assert.equal(loader._syncPromise, null);
  loader.dispose();
}

async function testEmptyPersistentDirectoryExistsBeforeMain() {
  const fixture = await loadLoaderFixture();
  globalThis.wx.getFileSystemManager = () => ({
    access(options) { options.success({}); },
    mkdir(options) { options.success({}); },
    readdir(options) { options.success({ files: [] }); },
  });
  const loader = new fixture.Loader();
  await loader.load();

  assert.deepEqual(fixture.engineCalls.ensured, ["/userfs"]);
  assert.deepEqual(fixture.engineCalls.copied, []);
  assert.ok(
    fixture.engineCalls.order.indexOf("ensure:/userfs")
      < fixture.engineCalls.order.indexOf("start"),
    "an empty /userfs must still be created before Engine.start() invokes callMain",
  );
  loader.dispose();
}

async function testDouyinRestoreAndWritebackRemainEnabled() {
  const fixture = await loadLoaderFixture("douyin");
  const loader = new fixture.Loader();
  await loader.load();

  assert.equal(fixture.fileSystemManagerCalls(), 1);
  assert.deepEqual(fixture.engineCalls.ensured, ["/userfs"]);
  assert.deepEqual(fixture.engineCalls.copied, [["/userfs/slot.save", [7, 8, 9]]]);
  assert.equal(fixture.timerCount(), 1);
  fixture.triggerHide();
  await loader._syncPromise;
  assert.equal(fixture.engineCalls.sync, 1);
  loader.dispose();
}

async function testIdbfsUsesEnginePersistenceAndForceSync() {
  const fixture = await loadLoaderFixture("wechat", 3, { withIdbfs: true });
  const loader = new fixture.Loader();
  const engine = await loader.load();

  assert.equal(fixture.idbfsCalls.configure, 1, "the template cache policy must be applied before Engine.init");
  assert.equal(fixture.idbfsCalls.config.cacheMaxMb, 64);
  assert.deepEqual(engine.config.persistentPaths, ["/userfs"], "Godot must mount /userfs through IDBFS");
  assert.equal(fixture.engineCalls.copied.length, 0, "IDBFS must not preload host storage into MEMFS");
  assert.deepEqual(fixture.engineCalls.ensured, []);
  assert.equal(fixture.timerCount(), 0, "IDBFS must not run the legacy five-second full sync");

  fixture.triggerHide();
  await loader._syncPromise;
  assert.equal(fixture.engineCalls.forceSync, 1, "app hide must call the engine IDBFS sync hook");
  assert.equal(fixture.engineCalls.sync, 0);
  loader.dispose();
}

async function testTikTokKeepsReadOnlyRestoreAndSkipsWriteback() {
  const fixture = await loadLoaderFixture("tiktok");
  const loader = new fixture.Loader();

  assert.equal(fixture.mainCanvas.width, 1170, "TikTok must preserve the physical backing width");
  assert.equal(fixture.mainCanvas.height, 2532, "TikTok must preserve the physical backing height");
  assert.equal(fixture.loadingCanvas.width, 1170);
  assert.equal(fixture.loadingCanvas.height, 2532);
  assert.deepEqual(fixture.gl.viewportCalls, [[0, 0, 1170, 2532]]);

  fixture.triggerWindowResize(430, 932);
  assert.equal(fixture.mainCanvas.width, 1290);
  assert.equal(fixture.mainCanvas.height, 2796);
  assert.equal(fixture.loadingCanvas.width, 1290);
  assert.equal(fixture.loadingCanvas.height, 2796);
  assert.deepEqual(fixture.gl.viewportCalls.at(-1), [0, 0, 1290, 2796]);

  await loader.load();

  assert.equal(loader.state, "running");
  assert.equal(fixture.engineCalls.start, 1);
  assert.equal(fixture.fileSystemManagerCalls(), 1, "TikTok startup must retain the proven-safe read path");
  assert.deepEqual(fixture.engineCalls.ensured, ["/userfs"]);
  assert.deepEqual(fixture.engineCalls.copied, [["/userfs/slot.save", [7, 8, 9]]]);
  assert.equal(fixture.timerCount(), 0, "TikTok must not schedule persistent writes");
  fixture.triggerHide();
  assert.equal(loader._syncPromise, null);
  assert.equal(fixture.engineCalls.sync, 0, "TikTok hide must not write persistent files");
  loader.dispose();
  assert.deepEqual(fixture.clearedTimers, []);
}

async function testReportedDownloadAndPreparationProgress() {
  const fixture = await loadLoaderFixture();
  let finish, report, removed;
  fixture.hostApi.loadSubpackage = (options) => {
    finish = options.success;
    return {
      onProgressUpdate(fn) { report = fn; },
      offProgressUpdate(fn) { removed = fn; },
    };
  };
  const loader = new fixture.Loader();
  const text = [];
  loader.loadingCtx.fillText = (value) => text.push(value);
  const pending = loader.load();
  assert.equal(text.at(-1), "…");
  report({ totalBytesWritten: 1, totalBytesExpectedToWrite: 4, progress: 30 });
  assert.equal(text.at(-1), "8%");
  report({ progress: 61 });
  report({ progress: 43 });
  report({ progress: 101 });
  assert.equal(text.at(-1), "20%");
  finish();
  await pending;
  assert.equal(removed, report);
  assert.deepEqual(text.filter(t => t.startsWith("正在")), [
    ...Array(3).fill("正在加载游戏分包"), "正在初始化引擎", ...Array(2).fill("正在加载游戏资源"),
  ]);
  assert.deepEqual(text.filter(t => t.endsWith("%")), ["8%", "20%", "33%", "66%", "100%"]);
  report({ progress: 100 });
  assert.equal(loader.downloadPercent, 61);
  loader.dispose();
}


async function testIndependentTaskProgress() {
  const fixture = await loadLoaderFixture();
  let frame = null, now = 0;
  fixture.adapterWindow.requestAnimationFrame = fn => {
    assert.equal(frame, null);
    frame = fn;
    return 1;
  };
  fixture.adapterWindow.cancelAnimationFrame = () => { frame = null; };
  const loader = new fixture.Loader();
  loader._taskProgress = [null, null];
  loader._showCompletedProgress();
  const finish = [];
  const start = index => loader._trackTask(index, () => new Promise(resolve => { finish[index] = resolve; }));
  function tick() {
    const fn = frame;
    frame = null;
    fn(now += 40);
  }
  const first = start(0);
  tick();
  const second = start(1);
  tick();
  assert.ok(loader._taskProgress[0] > loader._taskProgress[1] && loader._taskProgress[1] > 0);
  const before = loader._shownProgress;
  finish[0]();
  await first;
  assert.ok(loader._shownProgress > before);
  assert.equal(loader._taskProgress[0], 1);
  for (let i = 0; frame && i < 60; i++) tick();
  assert.deepEqual(loader._taskProgress, [1, 0.9]);
  assert.ok(loader._shownProgress > 0.9 && loader._shownProgress < 1);
  finish[1]();
  await second;
  assert.equal(loader._shownProgress, 1);
  assert.equal(frame, null);
  loader.dispose();
}

async function testSmoothHandoff(disposeEarly) {
  const fixture = await loadLoaderFixture();
  const gl = fixture.gl;
  const bindings = { read: "gameRead", draw: "gameDraw" };
  let scissor = true, blits = 0, deleted = 0;
  const buffer = {};
  Object.assign(gl, {
    READ_FRAMEBUFFER: "read", DRAW_FRAMEBUFFER: "draw",
    READ_FRAMEBUFFER_BINDING: "read", DRAW_FRAMEBUFFER_BINDING: "draw",
    FRAMEBUFFER_COMPLETE: 1,
    createFramebuffer: () => buffer,
    getParameter: key => bindings[key],
    isEnabled: () => scissor,
    enable() { scissor = true; },
    disable() { scissor = false; },
    bindFramebuffer(key, value) { bindings[key] = value; },
    framebufferTexture2D() {},
    checkFramebufferStatus: () => 1,
    blitFramebuffer() {
      assert.equal(bindings.read, buffer);
      assert.equal(bindings.draw, null);
      assert.equal(scissor, false);
      blits++;
    },
    deleteFramebuffer() { deleted++; },
  });
  fixture.engineCalls.deferFirstFrame = true;
  let frame = null;
  fixture.adapterWindow.requestAnimationFrame = (fn) => {
    assert.equal(frame, null);
    frame = fn;
    return 1;
  };
  fixture.adapterWindow.cancelAnimationFrame = () => { frame = null; };
  let finishDownload;
  fixture.hostApi.loadSubpackage = ({ success }) => {
    finishDownload = success;
    return { onProgressUpdate(report) { report({ progress: 95 }); } };
  };
  const loader = new fixture.Loader();
  const values = [];
  loader.loadingCtx.fillText = (value) => {
    if (value.endsWith("%")) values.push(parseInt(value));
  };
  const pending = loader.load();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(fixture.engineCalls.start, 0);
  function tick(time) {
    const fn = frame;
    frame = null;
    fn(time);
  }
  tick(0);
  tick(1000);
  assert.ok(values[0] > 0 && values[0] < values[1] && values[1] < 19);
  finishDownload();
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(values.slice(2), [33, 66, 100]);
  assert.equal(fixture.engineCalls.start, 0);
  tick(1016);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(values.at(-1), 100);
  assert.equal(fixture.engineCalls.start, 0, "100% must have a refresh to itself");
  tick(1032);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(fixture.engineCalls.start, 1);
  assert.equal(blits, 1);
  tick(1048);
  assert.equal(blits, 2);
  assert.deepEqual(bindings, { read: "gameRead", draw: "gameDraw" });
  assert.equal(scissor, true);
  assert.equal(gl.deleteTextureCalls(), 0);
  assert.equal(loader.state, "loading");
  if (disposeEarly) {
    loader.dispose();
    const originalConsoleError = console.error;
    try {
      console.error = () => {};
      await assert.rejects(pending, /disposed/);
    } finally {
      console.error = originalConsoleError;
    }
  } else {
    const bridge = globalThis.godotSdk.firstFrameBridge;
    bridge.drawn();
    tick(1064);
    assert.equal(blits, 2, "a queued splash repaint must not overwrite the first game frame");
    await pending;
    assert.equal(loader.state, "running");
  }
  assert.equal(globalThis.godotSdk.firstFrameBridge, null);
  assert.equal(frame, null);
  assert.equal(gl.deleteTextureCalls(), 1);
  assert.equal(deleted, 1);
  loader.dispose();
}

async function testMissingFirstFrameRegistration() {
  const fixture = await loadLoaderFixture();
  globalThis.GameGlobal.Engine.prototype.start = async () => {};
  const loader = new fixture.Loader();
  const original = console.error;
  console.error = () => {};
  try {
    await assert.rejects(loader.load(), /did not register frame_post_draw/);
    assert.equal(loader.state, "failed");
    assert.equal(globalThis.godotSdk.firstFrameBridge, null);
    assertLoadingSurfaceReleased(loader, fixture);
  } finally {
    console.error = original;
    loader.dispose();
  }
}

await testMissingFirstFrameRegistration();
await testIndependentTaskProgress();
await testSmoothHandoff(false);
await testSmoothHandoff(true);
await testReportedDownloadAndPreparationProgress();
await testWeChatCanvasSingleLoadAndDispose();
await testLoadingBlitTracksDrawingBufferResize();
await testLoadFailureIsObservableAndStable();
await testDisposeBeforeLoadReleasesLoadingSurface();
await testDisposedLoaderIgnoresLateSubpackageSuccess();
await testHideQueuesLatestSaveBehindInflightWrite();
await testEmptyPersistentDirectoryExistsBeforeMain();
await testDouyinRestoreAndWritebackRemainEnabled();
await testIdbfsUsesEnginePersistenceAndForceSync();
await testTikTokKeepsReadOnlyRestoreAndSkipsWriteback();

console.log("loader_runtime.test.mjs: ok");
