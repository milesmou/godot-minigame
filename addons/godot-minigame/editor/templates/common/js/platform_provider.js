const BRIDGE_ABI_VERSION = 1;
const RUNTIME_SCHEMA_VERSION = 1;
const RUNTIME_BRAND = "godot-mini-game-platform-runtime";
const RUNTIME_KEY = "__godotMiniGamePlatformRuntime";
const EMPTY_API = Object.freeze({});

function _safeSet(target, key, value) {
  if (!target) return;
  try {
    Object.defineProperty(target, key, {
      value,
      configurable: true,
      writable: true,
    });
  } catch (_) {
    try { target[key] = value; } catch (_2) {}
  }
}

function _objectOrNull(value) {
  return value && (typeof value === "object" || typeof value === "function")
    ? value
    : null;
}

function _callObject(api, methodName) {
  if (!api || typeof api[methodName] !== "function") return null;
  try {
    return _objectOrNull(api[methodName].call(api));
  } catch (_) {
    return null;
  }
}

class PlatformProvider {
  constructor({ platform, apiPrefix, host, api, wasmName, paymentMethod, storageBackend }) {
    this.scope = globalThis;
    this.global = _objectOrNull(globalThis.GameGlobal) || globalThis;
    this.brand = RUNTIME_BRAND;
    this.schemaVersion = RUNTIME_SCHEMA_VERSION;
    this.abiVersion = BRIDGE_ABI_VERSION;
    this.platform = platform;
    this.apiPrefix = apiPrefix;
    this.host = host;
    this.api = _objectOrNull(api) || EMPTY_API;
    this.wasmName = wasmName;
    this.paymentMethod = paymentMethod;
    this.storageBackend = storageBackend;
    this.available = this.api !== EMPTY_API;
    this._cachedSystemInfo = null;
    this._cachedFileSystemManager = null;
    this._cachedFsGetter = null;
    this.capabilities = Object.freeze(this._detectCapabilities());
    this.bridgeInfo = Object.freeze({
      brand: RUNTIME_BRAND,
      runtimeSchemaVersion: RUNTIME_SCHEMA_VERSION,
      abiVersion: BRIDGE_ABI_VERSION,
      platform: this.platform,
      capabilities: this.capabilities,
    });
  }

  has(apiName) {
    return typeof this.api[apiName] === "function";
  }

  hasAll(apiNames) {
    return apiNames.every((name) => this.has(name));
  }

  requireApi(consumer = "mini-game runtime") {
    if (this.available) return this.api;
    throw new Error(`[PlatformRuntime] ${consumer} requires ${this.apiPrefix} on ${this.platform}`);
  }

  requirePlatform(expected, consumer = "mini-game runtime") {
    if (this.platform !== expected) {
      throw new Error(`[PlatformRuntime] ${consumer} requires ${expected}, exported for ${this.platform}`);
    }
    return this.requireApi(consumer);
  }

  requireCapabilities(capabilityNames, consumer = "mini-game runtime") {
    this.requireApi(consumer);
    const requested = Array.isArray(capabilityNames) ? capabilityNames : [capabilityNames];
    const missing = requested.filter((name) => this.capabilities[name] !== true);
    if (missing.length > 0) {
      throw new Error(
        `[PlatformRuntime] ${consumer} is missing required capabilities: ${missing.join(", ")}`,
      );
    }
    return this.api;
  }

  getSystemInfo(forceRefresh = false) {
    if (!forceRefresh && this._cachedSystemInfo) {
      return this._cachedSystemInfo;
    }
    const modernWindow = _callObject(this.api, "getWindowInfo");
    const modernDevice = _callObject(this.api, "getDeviceInfo");
    const modernApp = _callObject(this.api, "getAppBaseInfo");
    let info;
    if (modernWindow && (modernDevice || modernApp)) {
      info = Object.assign({}, modernDevice || {}, modernApp || {}, modernWindow);
    } else {
      const legacy = _callObject(this.api, "getSystemInfoSync") || {};
      info = modernWindow ? Object.assign({}, legacy, modernWindow) : legacy;
    }
    this._cachedSystemInfo = info;
    return info;
  }

  invalidateSystemInfo() {
    this._cachedSystemInfo = null;
  }

  getFileSystemManager() {
    const getter = this.api.getFileSystemManager;
    if (typeof getter !== "function") return null;
    if (this._cachedFileSystemManager && this._cachedFsGetter === getter) {
      return this._cachedFileSystemManager;
    }
    const manager = getter.call(this.api);
    if (manager) {
      this._cachedFileSystemManager = manager;
      this._cachedFsGetter = getter;
    }
    return manager || null;
  }

  getBridgeInfo() {
    return this.bridgeInfo;
  }

  getNativeWebAssemblyApis() {
    const native = _objectOrNull(this.scope[this.wasmName]) || _objectOrNull(this.global[this.wasmName]);
    return native ? [native] : [];
  }

  getStandardWebAssembly() {
    return _objectOrNull(this.scope.WebAssembly);
  }

  _detectCapabilities() {
    return {
      canvas: this.has("createCanvas"),
      image: this.has("createImage"),
      request: this.has("request"),
      fileSystem: this.has("getFileSystemManager"),
      storage: this.hasAll(["getStorageSync", "setStorageSync"]),
      touch: this.hasAll(["onTouchStart", "onTouchMove", "onTouchEnd"]),
      touchCancel: this.has("onTouchCancel"),
      windowInfo: this.has("getWindowInfo") || this.has("getSystemInfoSync"),
      windowResize: this.has("onWindowResize"),
      subpackage: this.has("loadSubpackage"),
      updateManager: this.has("getUpdateManager"),
      // TikTok Native exposes the show/hide lifecycle but does not guarantee a
      // global onError hook. Engine startup must not depend on that optional API.
      lifecycle: this.hasAll(["onShow", "onHide"]),
      runtimeError: this.has("onError"),
      webAudio: this.has("createWebAudioContext") || this.has("getAudioContext"),
      innerAudio: this.has("createInnerAudioContext"),
      webAssembly: this.getNativeWebAssemblyApis().length > 0
        || this.getStandardWebAssembly() !== null,
    };
  }
}

function createPlatformRuntime(options) {
  const runtime = new PlatformProvider(options);
  _safeSet(runtime.scope, RUNTIME_KEY, runtime);
  _safeSet(runtime.global, RUNTIME_KEY, runtime);
  _safeSet(runtime.global, "PlatformRuntime", runtime);
  return runtime;
}

export { BRIDGE_ABI_VERSION, PlatformProvider, RUNTIME_BRAND, RUNTIME_SCHEMA_VERSION, createPlatformRuntime };
