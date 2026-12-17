/**
 * Godot engine loader for mini games.
 *
 * Handles: loading screen → engine subpackage → boot Godot → FS restore → auto-sync.
 */

import "./libs/godot";
import { BRIDGE_GLOBAL_NAME, GodotSDK } from "./libs/sdk";
import { waitForImage } from "./image_loader";
import { PlatformRuntime } from "./platform_runtime";
import cacheConfig from "./cache_config";

const _api = PlatformRuntime.requireCapabilities(
  ["canvas", "fileSystem", "image", "lifecycle", "subpackage", "windowInfo"],
  "engine loader",
);
const _global = PlatformRuntime.global;
const _DEBUG = !!_global.__godotDebug;
function _debugLog(...args) {
  if (_DEBUG) console.log(...args);
}

const LoaderConfig = {
  logo: "images/logo.png",
  background: "images/background.png",
  iconWidth: 128,
  iconHeight: 128,
  backgroundColor: "#282c34",
  loadingBarHeight: 7,
  loadingBarColor: "#509aff",
  loadingBarEndColor: "#62e5e0",
  loadingBarBgColor: "rgba(159,187,222,0.24)",
};

const fallbackCrypto = {
  // Compatibility fallback only. Preserve a native crypto implementation
  // whenever the host provides one.
  getRandomValues(view) {
    for (let i = 0; i < view.length; i++) view[i] = Math.floor(Math.random() * 256);
    return view;
  },
};

class FakeBlob {
  constructor(data, opts) {
    this.data = data || [];
    this.type = opts?.type || "";
    this.size = this.data.reduce((t, i) => t + (i.length || 0), 0);
  }
}

const godotSdk = new GodotSDK();
const _persistentWritebackEnabled = godotSdk.platform !== "tiktok";
const _idbfsEnabled = godotSdk.platform !== "tiktok"
  && !!(PlatformRuntime.global && PlatformRuntime.global.__godotMinigameIDBFS);

function _safeSet(obj, key, value) {
  if (!obj) return false;
  try {
    const desc = Object.getOwnPropertyDescriptor(obj, key);
    if (desc && !desc.writable && !desc.configurable) return obj[key] === value;
    Object.defineProperty(obj, key, { value, configurable: true, writable: true });
  } catch (_) { /* read-only in this runtime — skip */ }
  return obj[key] === value;
}

if (!_global.crypto || typeof _global.crypto.getRandomValues !== "function") {
  _safeSet(_global, "crypto", fallbackCrypto);
}
if (!globalThis.crypto || typeof globalThis.crypto.getRandomValues !== "function") {
  _safeSet(globalThis, "crypto", fallbackCrypto);
}
_safeSet(_global, "Blob", FakeBlob);
const _bridgeTargets = [_global, globalThis];
if (_global.__adapter && _global.__adapter.window) {
  _bridgeTargets.push(_global.__adapter.window);
}
for (const target of [...new Set(_bridgeTargets)]) {
  if (!_safeSet(target, BRIDGE_GLOBAL_NAME, godotSdk)) {
    throw new Error(`[Loader] Cannot register versioned bridge ${BRIDGE_GLOBAL_NAME}`);
  }
  // Backward-compatible alias for projects that access the JavaScript object
  // directly. GDScript uses the versioned name and performs an ABI handshake.
  _safeSet(target, "godotSdk", godotSdk);
}
if (_global.__adapter && _global.__adapter.window) {
  const adapterWindow = _global.__adapter.window;
  if (!adapterWindow.GameGlobal) _safeSet(adapterWindow, "GameGlobal", _global);
  if (typeof tt !== "undefined" && !adapterWindow.tt) _safeSet(adapterWindow, "tt", tt);
  if (typeof wx !== "undefined" && !adapterWindow.wx) _safeSet(adapterWindow, "wx", wx);
  if (typeof TTMinis !== "undefined" && !adapterWindow.TTMinis) _safeSet(adapterWindow, "TTMinis", TTMinis);
}

// Use __adapter.canvas which has properly wrapped addEventListener/getContext,
// even when GameGlobal.canvas is a non-configurable native getter that we can't replace.
const _canvas = (_global.__adapter && _global.__adapter.canvas) || _global.canvas || _api.createCanvas();
const _window = (_global.__adapter && _global.__adapter.window) || _global.window || globalThis;
_debugLog("[Loader] canvas source:", _global.__adapter?.canvas ? "__adapter.canvas" : "GameGlobal.canvas");
_debugLog("[Loader] canvas.addEventListener:", typeof _canvas.addEventListener);

class Loader {
  constructor(config) {
    this.config = { ...LoaderConfig, ...config };
    const info = PlatformRuntime.getSystemInfo();
    const loadingDpr = Math.max(
      1,
      Number(info.pixelRatio ?? info.devicePixelRatio)
        || Number(_window.devicePixelRatio)
        || 1,
    );
    this.downloadPercent = null;
    this._taskProgress = null;
    this._loadingFrame = null;
    this._shownProgress = 0;
    this._lastFrameTime = null;
    this._firstFrame = null;
    this._splashFrame = null;
    this._finishPresentation = null;
    this._english = godotSdk.platform === "tiktok";
    this.state = "idle";
    this.engine = null;
    this._loadPromise = null;
    this._syncTimer = null;
    this._syncPromise = null;
    this._hideSyncPending = false;
    this._hideSyncHandler = null;
    this._loadingResizeHandler = null;
    this._loadingSurfaceCleaned = false;

    this.screenCtx = _canvas.getContext("webgl2");
    this.loadingCanvas = _api.createCanvas();
    this.loadingCtx = this.loadingCanvas.getContext("2d");
    if (!this.screenCtx || !this.loadingCtx) {
      throw new Error("[Loader] WebGL2 and 2D canvas contexts are required");
    }
    this.loadingDpr = loadingDpr;
    this._syncLoadingSurfaceSize();
    // The adapter owns the main canvas backing size. Do not rewrite it after
    // creating WebGL: collapsing it to logical pixels would discard the real
    // DPR and make Godot's entire framebuffer blurry on high-DPI devices.
    this.bgImage = _api.createImage();
    this.bgImage.src = this.config.background;
    this.logoImage = this.config.logo ? _api.createImage() : null;
    if (this.logoImage) this.logoImage.src = this.config.logo;

    const [tex, clean] = this._initWebgl();
    this.screenTexture = tex;
    this.cleanWebgl = clean;
    if (typeof _window.addEventListener === "function") {
      this._loadingResizeHandler = () => {
        if (!this._loadingSurfaceCleaned && this.state !== "disposed") {
          this._drawLoading();
        }
      };
      _window.addEventListener("resize", this._loadingResizeHandler);
    }
  }

  async loadSubpackages() {
    _debugLog("[Loader] await loadSubpackage('engine')...");
    let active = true;
    const report = (data) => {
      if (!active || !data || this._loadingSurfaceCleaned) return;
      const total = data.totalBytesExpectedToWrite;
      const written = data.totalBytesWritten;
      const percent = Number.isFinite(total) && total > 0 && Number.isFinite(written)
        ? written / total * 100 : data.progress;
      if (!Number.isFinite(percent) || percent < 0 || percent > 100) return;
      const value = Math.floor(percent);
      if (this.downloadPercent !== null && value <= this.downloadPercent) return;
      this.downloadPercent = value;
      this._requestLoadingFrame();
    };
    let task;
    try {
      await new Promise((resolve, reject) => {
        task = _api.loadSubpackage({ name: "engine", success: resolve, fail: reject });
        // Some hosts only implement the success/failure callbacks.
        try { task?.onProgressUpdate?.(report); } catch (_) {}
      });
    } finally {
      active = false;
      try { task?.offProgressUpdate?.(report); } catch (_) {}
    }
    _debugLog("[Loader] await loadSubpackage('engine') done");
  }

  _requestLoadingFrame() {
    if (this._loadingSurfaceCleaned || this._loadingFrame !== null) return;
    if (typeof _window.requestAnimationFrame !== "function") {
      this._shownProgress = this._targetProgress();
      this._drawLoading();
      return;
    }
    this._loadingFrame = _window.requestAnimationFrame((timestamp) => {
      this._loadingFrame = null;
      if (this._loadingSurfaceCleaned) return;
      const now = Number.isFinite(timestamp) ? timestamp : Date.now();
      // Limit catch-up after a long synchronous WASM operation or app resume.
      const elapsed = this._lastFrameTime === null ? 16 : Math.max(1, Math.min(50, now - this._lastFrameTime));
      if (this._taskProgress) {
        // Each running task eases independently. Reserve its final 10% for completion.
        let running = false;
        for (let i = 0; i < this._taskProgress.length; i++) {
          const value = this._taskProgress[i];
          if (value === null || value >= 0.9) continue;
          const next = Math.min(0.9, 1 - (1 - value) * Math.exp(-elapsed / 650));
          this._taskProgress[i] = next;
          if (next < 0.9) running = true;
        }
        this._shownProgress = this._targetProgress();
        this._drawLoading();
        this._lastFrameTime = running ? now : null;
        if (running) this._requestLoadingFrame();
        return;
      }
      const target = this._targetProgress();
      const remaining = target - this._shownProgress;
      const speed = Math.max(0.35, Math.min(1.6, remaining * 9));
      this._shownProgress = Math.min(target, this._shownProgress + speed * elapsed / 1000);
      this._drawLoading();
      this._lastFrameTime = this._shownProgress < target ? now : null;
      if (this._shownProgress < target) this._requestLoadingFrame();
    });
  }

  _targetProgress() {
    // Package download, engine initialization and resource preparation.
    if (!this._taskProgress) return this.downloadPercent / 300;
    return this._taskProgress.reduce((sum, value) => sum + (value || 0), 1) / 3;
  }

  _showCompletedProgress() {
    if (this._loadingSurfaceCleaned) return;
    if (this._loadingFrame !== null) _window.cancelAnimationFrame?.(this._loadingFrame);
    this._loadingFrame = null;
    this._lastFrameTime = null;
    this._shownProgress = this._targetProgress();
    this._drawLoading();
    if (this._taskProgress.some(value => value !== null && value < 0.9)
        && typeof _window.requestAnimationFrame === "function") this._requestLoadingFrame();
  }

  async _trackTask(index, start) {
    this._taskProgress[index] = 0;
    if (typeof _window.requestAnimationFrame === "function") this._requestLoadingFrame();
    const result = await start();
    this._taskProgress[index] = 1;
    this._showCompletedProgress();
    return result;
  }

  _syncLoadingSurfaceSize() {
    const width = Math.max(1, Number(_window.innerWidth) || 1);
    const height = Math.max(1, Number(_window.innerHeight) || 1);
    const pixelWidth = Math.max(1, Math.round(width * this.loadingDpr));
    const pixelHeight = Math.max(1, Math.round(height * this.loadingDpr));
    if (this.loadingCanvas.width !== pixelWidth || this.loadingCanvas.height !== pixelHeight) {
      this.loadingCanvas.width = pixelWidth;
      this.loadingCanvas.height = pixelHeight;
      if (typeof this.loadingCtx.setTransform === "function") {
        this.loadingCtx.setTransform(this.loadingDpr, 0, 0, this.loadingDpr, 0, 0);
      } else {
        this.loadingCtx.scale(this.loadingDpr, this.loadingDpr);
      }
    }
    return { width, height };
  }

  _drawLoading() {
    if (this._loadingSurfaceCleaned || this.state === "disposed") return;
    const ctx = this.loadingCtx;
    const size = this._syncLoadingSurfaceSize();
    const w = size.width, h = size.height;

    ctx.fillStyle = this.config.backgroundColor;
    ctx.fillRect(0, 0, w, h);
    if (this.bgImage.complete) ctx.drawImage(this.bgImage, 0, 0, w, h);
    if (this.logoImage?.complete) {
      const iw = this.config.iconWidth, ih = this.config.iconHeight;
      ctx.drawImage(this.logoImage, (w - iw) / 2, h / 3 - ih / 3, iw, ih);
    }

    this._drawProgress(ctx, w, h);
    this._blit();
  }

  _drawProgress(ctx, w, h) {
    const width = Math.min(420, w * 0.8);
    const x = (w - width) / 2, y = h - Math.min(108, h * 0.14);
    const height = this.config.loadingBarHeight;
    const ratio = this._shownProgress;
    // Preparation runs in parallel. Keep captions in visual order as the bar catches up.
    const label = !this._taskProgress ? (this._english ? "Loading game package" : "正在加载游戏分包")
      : this._taskProgress[0] !== 1 ? (this._english ? "Initializing engine" : "正在初始化引擎")
      : (this._english ? "Loading game assets" : "正在加载游戏资源");
    const detail = !this._taskProgress && this.downloadPercent === null ? "…" : `${Math.floor(ratio * 100)}%`;
    ctx.shadowColor = "rgba(0,0,0,0.75)";
    ctx.shadowBlur = 4 * this.loadingDpr;
    ctx.fillStyle = "#f1f6ff";
    ctx.font = "13px sans-serif";
    ctx.textAlign = "left";
    ctx.fillText(label, x, y - 12, width * 0.74);
    ctx.textAlign = "right";
    ctx.font = "bold 13px sans-serif";
    ctx.fillText(detail, x + width, y - 12);
    ctx.shadowBlur = 0;

    let fill = this.config.loadingBarColor;
    if (ctx.createLinearGradient) {
      fill = ctx.createLinearGradient(x, y, x + width, y);
      fill.addColorStop(0, this.config.loadingBarColor);
      fill.addColorStop(1, this.config.loadingBarEndColor);
    }
    const pill = (left, length, color) => {
      if (length <= 0) return;
      ctx.fillStyle = color;
      const r = Math.min(height, length) / 2;
      ctx.beginPath();
      ctx.arc(left + length - r, y + height / 2, r, -Math.PI / 2, Math.PI / 2);
      ctx.arc(left + r, y + height / 2, r, Math.PI / 2, 1.5 * Math.PI);
      ctx.fill();
    };
    pill(x, width, this.config.loadingBarBgColor);
    pill(x, width * ratio, fill);
  }

  _initWebgl() {
    const gl = this.screenCtx;
    const vsSrc = `attribute vec4 a_position; attribute vec2 a_texCoord; varying vec2 v_texCoord;
      void main() { gl_Position = a_position; v_texCoord = a_texCoord; }`;
    const fsSrc = `precision mediump float; varying vec2 v_texCoord; uniform sampler2D u_texture;
      void main() { gl_FragColor = texture2D(u_texture, v_texCoord); }`;
    const compile = (type, src) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); return s; };
    const vs = compile(gl.VERTEX_SHADER, vsSrc), fs = compile(gl.FRAGMENT_SHADER, fsSrc);
    const prog = gl.createProgram(); gl.attachShader(prog, vs); gl.attachShader(prog, fs); gl.linkProgram(prog); gl.useProgram(prog);

    const verts = new Float32Array([-1,1,0,0, -1,-1,0,1, 1,-1,1,1, -1,1,0,0, 1,-1,1,1, 1,1,1,0]);
    const buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.bufferData(gl.ARRAY_BUFFER, verts, gl.STATIC_DRAW);
    const posL = gl.getAttribLocation(prog, "a_position");
    const texL = gl.getAttribLocation(prog, "a_texCoord");
    if (posL < 0 || texL < 0) throw new Error("[Loader] loading shader attributes are unavailable");
    gl.vertexAttribPointer(posL, 2, gl.FLOAT, false, 16, 0); gl.enableVertexAttribArray(posL);
    gl.vertexAttribPointer(texL, 2, gl.FLOAT, false, 16, 8); gl.enableVertexAttribArray(texL);

    const tex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    // The viewport belongs to the destination framebuffer. Read its actual
    // size instead of assuming that either canvas has a particular DPR.
    gl.viewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight);

    const clean = (retainTexture) => {
      gl.disableVertexAttribArray(posL);
      if (texL !== posL) gl.disableVertexAttribArray(texL);
      gl.bindBuffer(gl.ARRAY_BUFFER, null); gl.bindTexture(gl.TEXTURE_2D, null);
      gl.useProgram(null);
      gl.deleteBuffer(buf);
      if (!retainTexture) gl.deleteTexture(tex);
      gl.deleteShader(vs); gl.deleteShader(fs); gl.deleteProgram(prog);
    };
    return [tex, clean];
  }

  _blit() {
    const gl = this.screenCtx;
    // The host may resize the visible canvas while subpackages are loading.
    // Always bind the blit to the current destination size.
    gl.viewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight);
    gl.bindTexture(gl.TEXTURE_2D, this.screenTexture);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, this.loadingCanvas);
    gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT);
    gl.drawArrays(gl.TRIANGLES, 0, 6);
  }

  load() {
    if (this.state === "disposed") {
      return Promise.reject(new Error("[Loader] Cannot load after dispose()"));
    }
    if (!this._loadPromise) {
      this.state = "loading";
      this._loadPromise = this._loadOnce();
    }
    return this._loadPromise;
  }

  async _loadOnce() {
    try {
      _debugLog("[Loader] ▶ 开始加载流程");

      // Do not block engine subpackage download on splash image decoding.
      // Repaint the loading screen only if at least one splash image finishes
      // decoding asynchronously after the initial draw.
      const needImageRepaint = !this.bgImage.complete || (this.logoImage && !this.logoImage.complete);
      const imagesPromise = needImageRepaint
        ? Promise.all([
            waitForImage(this.bgImage),
            this.logoImage && waitForImage(this.logoImage),
          ]).then(() => {
            if (!this._loadingSurfaceCleaned && this.state !== "disposed") {
              this._drawLoading();
            }
          })
        : Promise.resolve();

      _debugLog("[Loader] 1/6 并行加载启动图与引擎子包...");
      this._drawLoading();
      await this.loadSubpackages();
      this._assertNotDisposed();

      _debugLog("[Loader] 2/6 子包加载完成，初始化引擎...");
      this._taskProgress = [null, null];
      this._showCompletedProgress();
      if (_idbfsEnabled && typeof _global.__godotMinigameIDBFS?.configure === "function") {
        await _global.__godotMinigameIDBFS.configure(cacheConfig);
        this._assertNotDisposed();
      }
      const _Engine = _global.Engine || globalThis.Engine || null;
      _debugLog("[Loader]     Engine 类:", _Engine ? "已找到" : "未找到!");
      if (!_Engine) throw new Error("Engine not found – godot.js may not have loaded correctly");
      const engine = new _Engine();
      _global.engine = engine;
      this.engine = engine;
      godotSdk.set_engine(engine);

      const executable = "engine/godot";
      // Mini-game packages disallow .pck uploads; store the native PCK as .bin
      // on disk and mount it as .pck inside Emscripten MEMFS so Godot uses its
      // native PackSourcePCK reader without ZIP decompression overhead.
      const mainPackFile = "engine/godot.bin";
      const mainPack = "engine/godot.pck";
      const persistentPaths = ["/userfs"];
      const engineConfig = {
        canvas: _canvas,
        executable,
        mainPack,
        experimentalVK: true,
        args: [],
        // Godot mounts IDBFS before callMain. The mini-game adapter supplies
        // IndexedDB through the host persistent file API.
        persistentPaths: _idbfsEnabled ? persistentPaths : [],
      };
      if (!engine.config || typeof engine.config.update !== "function"
          || typeof engine.init !== "function"
          || typeof engine.preloadFile !== "function"
          || typeof engine.start !== "function") {
        throw new Error("Engine does not expose the staged init/preload/start API required for persistent files");
      }
      engine.config.update(engineConfig);
      const configuredArgs = Array.isArray(engine.config.args) ? engine.config.args.slice() : [];
      engine.config.args = ["--main-pack", mainPack, ...configuredArgs];

      _debugLog("[Loader] 3/6 并行初始化引擎、预加载主包与准备持久文件...");
      const engineReady = this._trackTask(0, () => engine.init(executable));
      await this._trackTask(1, async () => {
        if (_idbfsEnabled) {
          await Promise.all([
            engineReady,
            engine.preloadFile(mainPackFile, mainPack),
          ]);
          return { entries: 0 };
        }
        const [, , preloadedPersistent] = await Promise.all([
          engineReady,
          engine.preloadFile(mainPackFile, mainPack),
          godotSdk.preloadPersistentPaths(persistentPaths),
        ]);
        this._assertNotDisposed();
        _debugLog("[Loader] 4/6 写入 /userfs 持久文件系统条目...");
        return godotSdk.applyPreloadedPersistentPaths(preloadedPersistent);
      });
      _debugLog(_idbfsEnabled
        ? "[Loader]     IDBFS 已在 Engine.init() 中完成 /userfs 恢复"
        : "[Loader]     已恢复兼容模式下的 /userfs 条目");
      this._assertNotDisposed();

      _debugLog("[Loader] 5/6 启动 Godot...");
      _debugLog("[Loader]     canvas:", _canvas ? `${_canvas.width}x${_canvas.height}` : "null");
      if (_DEBUG) {
        const ctx = _canvas.getContext("webgl2");
        _debugLog("[Loader]     WebGL2 context:", ctx ? "OK" : "FAILED (null)");
        if (ctx) {
          _debugLog("[Loader]     GL_RENDERER:", ctx.getParameter?.(ctx.RENDERER));
          _debugLog("[Loader]     GL_VERSION:", ctx.getParameter?.(ctx.VERSION));
        }
      }

      // Engine.start() copies preloaded files and immediately invokes callMain.
      // Release the loading renderer before callMain lets Godot take ownership
      // of this same cached WebGL context. Cleaning it afterwards can invalidate
      // state that Godot has already cached for its first frame.
      await this._presentCompletion();
      this._assertNotDisposed();
      const first = this._watchFirstFrame();
      this._releaseLoadingRenderer(first);
      // Restoring above therefore guarantees user:// is ready before GDScript.
      await engine.start();
      this._assertNotDisposed();
      if (!first.armed) {
        throw new Error("[Loader] MiniGameSDK did not register frame_post_draw. Check the autoload and re-export the game.");
      }
      // callMain may already have drawn synchronously.
      if (!first.done) {
        this._keepSplashVisible(first);
        await first.ready;
        this._assertNotDisposed();
      }
      this._closeSplash();
      void imagesPromise;

      _debugLog("[Loader] 6/6 engine.start() 完成");
      if (_idbfsEnabled) {
        this._hideSyncHandler = () => { void this._flushPersistentFiles("hide"); };
        _api.onHide(this._hideSyncHandler);
      } else if (_persistentWritebackEnabled) {
        this._syncTimer = _window.setInterval(() => {
          this._flushPersistentFiles("interval");
        }, 5000);
        this._hideSyncHandler = () => { this._flushPersistentFiles("hide"); };
        _api.onHide(this._hideSyncHandler);
      } else {
        _debugLog("[Loader]     TikTok Native persistent writeback disabled; read-only restore remains enabled");
      }
      this.state = "running";
      _debugLog("[Loader] ✓ 加载完成，游戏已启动");
      return engine;
    } catch (err) {
      if (this.state !== "disposed") this.state = "failed";
      this._cleanupLoadingSurface();
      console.error("[Loader] ✗ 加载失败:", err);
      if (err && err.stack) console.error("[Loader] Stack:", err.stack);
      throw err;
    }
  }

  _assertNotDisposed() {
    if (this.state === "disposed") throw new Error("[Loader] Load was disposed");
  }

  _flushPersistentFiles(reason) {
    if (this._syncPromise) {
      // A hide event may arrive after the current snapshot was captured. Keep
      // one pending follow-up so the returned promise includes the latest save.
      if (reason === "hide") this._hideSyncPending = true;
      return this._syncPromise;
    }
    const flush = async () => {
      let result = false;
      let currentReason = reason;
      do {
        this._hideSyncPending = false;
        try {
          if (_idbfsEnabled) {
            const forceSync = this.engine?.rtenv?.forcePersistentSync;
            result = typeof forceSync === "function"
              ? await forceSync.call(this.engine.rtenv)
              : false;
          } else {
            result = await godotSdk.syncfs();
          }
        }
        catch (error) { console.error(`[sync:${currentReason}]`, error); result = false; }
        currentReason = "hide";
      } while (this._hideSyncPending && this.state !== "disposed");
      return result;
    };
    const operation = flush();
    this._syncPromise = operation.then((result) => {
      this._syncPromise = null;
      return result;
    }, (error) => {
      this._syncPromise = null;
      throw error;
    });
    return this._syncPromise;
  }

  _presentCompletion() {
    if (typeof _window.requestAnimationFrame !== "function") return;
    // callMain can draw before the host presents the last loading blit.
    // Draw 100% in one refresh and transfer the canvas on the next.
    return new Promise((resolve, reject) => {
      this._finishPresentation = resolve;
      this._splashFrame = _window.requestAnimationFrame(() => {
        if (this._loadingSurfaceCleaned) return;
        try {
          this._drawLoading();
          this._splashFrame = _window.requestAnimationFrame(() => {
            this._splashFrame = null;
            this._finishPresentation = null;
            resolve();
          });
        } catch (error) {
          reject(error);
        }
      });
    });
  }

  _watchFirstFrame() {
    const first = { armed: false, done: false, frame: null, buffer: null };
    first.ready = new Promise(resolve => {
      first.drawn = () => {
        first.done = true;
        resolve();
      };
    });
    first.arm = () => { first.armed = true; };
    this._firstFrame = first;
    godotSdk.firstFrameBridge = first;
    return first;
  }

  _keepSplashVisible(first) {
    if (!first.texture) return;
    const gl = first.gl;
    const buffer = gl.createFramebuffer();
    if (!buffer) return;
    first.buffer = buffer;
    const present = () => {
      if (first.done) return;
      const read = gl.getParameter(gl.READ_FRAMEBUFFER_BINDING);
      const draw = gl.getParameter(gl.DRAW_FRAMEBUFFER_BINDING);
      const scissor = gl.isEnabled(gl.SCISSOR_TEST);
      try {
        gl.bindFramebuffer(gl.READ_FRAMEBUFFER, buffer);
        if (!first.attached) {
          gl.framebufferTexture2D(gl.READ_FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, first.texture, 0);
          if (gl.checkFramebufferStatus(gl.READ_FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) return;
          first.attached = true;
        }
        gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, null);
        if (scissor) gl.disable(gl.SCISSOR_TEST);
        gl.blitFramebuffer(0, first.height, first.width, 0, 0, 0, gl.drawingBufferWidth,
          gl.drawingBufferHeight, gl.COLOR_BUFFER_BIT, gl.NEAREST);
      } finally {
        gl.bindFramebuffer(gl.READ_FRAMEBUFFER, read);
        gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, draw);
        if (scissor) gl.enable(gl.SCISSOR_TEST);
      }
      first.frame = _window.requestAnimationFrame?.(present);
    };
    present();
  }

  _closeSplash() {
    const first = this._firstFrame;
    if (!first) return;
    first.drawn();
    if (godotSdk.firstFrameBridge === first) godotSdk.firstFrameBridge = null;
    if (first.frame != null) _window.cancelAnimationFrame?.(first.frame);
    if (first.buffer) first.gl.deleteFramebuffer(first.buffer);
    if (first.texture) first.gl.deleteTexture(first.texture);
    this._firstFrame = null;
  }

  _cleanupLoadingSurface() {
    this._closeSplash();
    this._releaseLoadingRenderer();
  }

  _releaseLoadingRenderer(first) {
    if (this._loadingSurfaceCleaned) return;
    this._loadingSurfaceCleaned = true;
    if (this._splashFrame !== null) _window.cancelAnimationFrame?.(this._splashFrame);
    this._splashFrame = null;
    if (this._finishPresentation) this._finishPresentation();
    this._finishPresentation = null;
    const gl = this.screenCtx;
    if (first && gl.createFramebuffer && gl.blitFramebuffer && gl.isEnabled) {
      first.gl = gl;
      first.texture = this.screenTexture;
      first.width = this.loadingCanvas.width;
      first.height = this.loadingCanvas.height;
    }
    if (this._loadingFrame !== null) _window.cancelAnimationFrame?.(this._loadingFrame);
    this._loadingFrame = null;
    if (this._loadingResizeHandler !== null && typeof _window.removeEventListener === "function") {
      try { _window.removeEventListener("resize", this._loadingResizeHandler); } catch (_) {}
    }
    this._loadingResizeHandler = null;
    try { this.cleanWebgl(!!first?.texture); } catch (_) {}
    // clearRect only clears pixels; it keeps the high-DPR backing store alive.
    // Release the loading-only surface without resizing Godot's main canvas.
    if (this.loadingCanvas && this.loadingCanvas !== _canvas) {
      try { this.loadingCanvas.width = 1; this.loadingCanvas.height = 1; } catch (_) {}
    }
    this.loadingCanvas = null;
    this.loadingCtx = null;
    this.bgImage = null;
    this.logoImage = null;
    this.screenTexture = null;
    this.screenCtx = null;
    this.cleanWebgl = null;
  }

  dispose() {
    if (this.state === "disposed") return;
    if (this._syncTimer !== null) {
      _window.clearInterval(this._syncTimer);
      this._syncTimer = null;
    }
    if (this._hideSyncHandler !== null && typeof _api.offHide === "function") {
      try { _api.offHide(this._hideSyncHandler); } catch (_) {}
    }
    this._hideSyncHandler = null;
    if (this.engine && typeof this.engine.requestQuit === "function") {
      try { this.engine.requestQuit(); } catch (_) {}
    }
    if (_global.engine === this.engine) _safeSet(_global, "engine", null);
    this._cleanupLoadingSurface();
    this.state = "disposed";
  }
}

export default Loader;
