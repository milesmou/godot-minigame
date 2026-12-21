/**
 * Emscripten IDBFS compatibility layer for mini-game hosts.
 *
 * Implements the small IndexedDB subset used by Emscripten's IDBFS and stores
 * the virtual files in the host's persistent user directory. Ordinary user://
 * data is never evicted. Files below the reserved .godot-minigame-cache
 * directory are eligible for LRU eviction under a configurable budget.
 */

const BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const BASE64_LOOKUP = (() => {
  const table = new Uint8Array(128).fill(255);
  for (let i = 0; i < BASE64.length; i += 1) {
    table[BASE64.charCodeAt(i)] = i;
  }
  return table;
})();
const MANIFEST_VERSION = 1;
const IDBFS_DATABASE_VERSION = 21;
const HOST_ROOT = "/godot-minigame-idbfs";
const CACHE_SEGMENT = ".godot-minigame-cache";
const DEFAULT_CACHE_MAX_BYTES = 64 * 1024 * 1024;
const ACCESS_FLUSH_DELAY_MS = 750;
const CURSOR_YIELD_BATCH = 64;
const ASYNC_YIELD_BUDGET_MS = 8;

const scheduleMicrotask = (callback) => {
  Promise.resolve().then(callback);
};

function clamp(value, minimum, maximum) {
  return Math.min(maximum, Math.max(minimum, value));
}

function normalizedPercent(value, fallback, maximum = 1) {
  const number = Number(value);
  return Number.isFinite(number) ? clamp(number, 0, maximum) : fallback;
}

function normalizeVirtualPath(value) {
  const input = String(value || "").replace(/\\/g, "/");
  if (!input.startsWith("/")) throw new Error(`IDBFS path must be absolute: ${input}`);
  const parts = [];
  for (const part of input.split("/")) {
    if (!part || part === ".") continue;
    if (part === "..") throw new Error(`IDBFS path cannot contain '..': ${input}`);
    parts.push(part);
  }
  return `/${parts.join("/")}`;
}

function normalizeLookupPath(value) {
  const input = String(value || "").replace(/\\/g, "/");
  if (input.startsWith("user://")) return normalizeVirtualPath(`/${input.slice(7)}`);
  return normalizeVirtualPath(input);
}

function normalizeCacheDirectories(value) {
  const entries = Array.isArray(value)
    ? value
    : value !== undefined && value !== null
      ? [value]
      : [CACHE_SEGMENT];
  const directories = [];
  for (const entry of entries) {
    const text = String(entry || "")
      .replace(/\\/g, "/")
      .replace(/^user:\/\//, "")
      .replace(/^\/+|\/+$/g, "");
    const parts = text.split("/").filter((part) => part && part !== ".");
    if (parts.length > 0 && !parts.includes("..")) directories.push(parts);
  }
  return directories.length > 0 ? directories : [CACHE_SEGMENT.split("/")];
}

function isDirectory(mode) {
  return (Number(mode) & 0o170000) === 0o040000;
}

function bytesFrom(value) {
  if (ArrayBuffer.isView(value)) {
    return new Uint8Array(value.buffer.slice(value.byteOffset, value.byteOffset + value.byteLength));
  }
  if (value instanceof ArrayBuffer) return new Uint8Array(value.slice(0));
  if (Object.prototype.toString.call(value) === "[object ArrayBuffer]") {
    try { return new Uint8Array(new Uint8Array(value)); } catch (_) {}
  }
  return new Uint8Array(value || 0);
}

function decodeBase64(text) {
  const raw = String(text || "");
  const clean = /\s/.test(raw) ? raw.replace(/\s+/g, "") : raw;
  if (clean.length % 4 !== 0) throw new Error("Truncated IDBFS base64 payload");
  if (clean.length === 0) return new Uint8Array(0);
  const padding = clean.endsWith("==") ? 2 : clean.endsWith("=") ? 1 : 0;
  const output = new Uint8Array((clean.length / 4) * 3 - padding);
  let offset = 0;
  for (let i = 0; i < clean.length; i += 4) {
    const c0 = clean.charCodeAt(i);
    const c1 = clean.charCodeAt(i + 1);
    const c2 = clean.charCodeAt(i + 2);
    const c3 = clean.charCodeAt(i + 3);
    const a = c0 < 128 ? BASE64_LOOKUP[c0] : 255;
    const b = c1 < 128 ? BASE64_LOOKUP[c1] : 255;
    const c = c2 === 61 ? 0 : (c2 < 128 ? BASE64_LOOKUP[c2] : 255);
    const d = c3 === 61 ? 0 : (c3 < 128 ? BASE64_LOOKUP[c3] : 255);
    if (a === 255 || b === 255 || c === 255 || d === 255) throw new Error("Invalid IDBFS base64 payload");
    output[offset++] = (a << 2) | (b >> 4);
    if (offset < output.length) output[offset++] = ((b & 15) << 4) | (c >> 2);
    if (offset < output.length) output[offset++] = ((c & 3) << 6) | d;
  }
  return output;
}

function binaryBytesFromHost(value) {
  if (value instanceof ArrayBuffer) return new Uint8Array(value);
  if (ArrayBuffer.isView(value)) {
    return new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
  }
  if (Object.prototype.toString.call(value) === "[object ArrayBuffer]") {
    try { return new Uint8Array(value); } catch (_) {}
  }
  return null;
}

function toError(value) {
  if (value instanceof Error) return value;
  const error = new Error(
    value && (value.errMsg || value.message) ? String(value.errMsg || value.message) : String(value || "IDBFS host failure"),
  );
  if (value && value.errCode !== undefined) error.code = value.errCode;
  return error;
}

function isMissingError(error) {
  return /\bENOENT\b|no such file|(?:file|directory)(?: does)? not exist|not exist/i.test(
    String(error && (error.errMsg || error.message) || error),
  );
}

function cloneEntry(value) {
  if (!value || typeof value !== "object") throw new TypeError("IDBFS entry must be an object");
  const timestamp = value.timestamp instanceof Date
    ? value.timestamp.getTime()
    : Number(value.timestamp);
  if (!Number.isFinite(timestamp)) throw new TypeError("IDBFS timestamp is invalid");
  const entry = { timestamp, mode: Number(value.mode) };
  if (Object.prototype.hasOwnProperty.call(value, "contents")) {
    entry.contents = bytesFrom(value.contents);
  }
  return entry;
}

function request() {
  let success = null;
  let error = null;
  const req = {
    readyState: "pending",
    result: undefined,
    error: null,
    transaction: null,
  };
  Object.defineProperty(req, "onsuccess", {
    configurable: true,
    get: () => success,
    set: (value) => { success = value; },
  });
  Object.defineProperty(req, "onerror", {
    configurable: true,
    get: () => error,
    set: (value) => { error = value; },
  });
  req._succeed = (value) => {
    if (req.readyState !== "pending") return;
    req.result = value;
    req.readyState = "done";
    if (success) success({ target: req });
  };
  req._fail = (failure) => {
    if (req.readyState !== "pending") return;
    req.error = failure;
    req.readyState = "done";
    if (error) error({ target: req, preventDefault() {} });
  };
  return req;
}

function createCursor(entries, indexName) {
  entries.sort((left, right) => {
    if (indexName === "timestamp") {
      const age = left[1].timestamp - right[1].timestamp;
      if (age) return age;
    }
    return left[0] < right[0] ? -1 : left[0] > right[0] ? 1 : 0;
  });
  let cursorRequest = null;
  let offset = 0;
  let batchStarted = Date.now();
  let stepsInBatch = 0;

  function scheduleNext() {
    const shouldYield = stepsInBatch >= CURSOR_YIELD_BATCH
      || (stepsInBatch > 0 && Date.now() - batchStarted >= ASYNC_YIELD_BUDGET_MS);
    const dispatch = () => {
      if (shouldYield) {
        batchStarted = Date.now();
        stepsInBatch = 0;
      }
      if (offset >= entries.length) {
        if (cursorRequest && !cursorRequest._finished) {
          cursorRequest._finished = true;
          cursorRequest._succeed(null);
        }
        return;
      }
      stepsInBatch += 1;
      const [path, entry] = entries[offset++];
      const cursor = {
        key: indexName === "timestamp" ? new Date(entry.timestamp) : path,
        primaryKey: path,
        continue() {
          if (!cursorRequest || cursorRequest._finished) return;
          cursorRequest.readyState = "pending";
          cursorRequest.result = undefined;
          scheduleNext();
        },
      };
      if (cursorRequest && !cursorRequest._finished) cursorRequest._succeed(cursor);
    };
    if (shouldYield) setTimeout(dispatch, 0);
    else scheduleMicrotask(dispatch);
  }

  return function openKeyCursor() {
    cursorRequest = request();
    cursorRequest._finished = false;
    scheduleNext();
    return cursorRequest;
  };
}

export function createMiniGameIDBFS(options = {}) {
  const api = options.api || null;
  const fs = options.fs || null;
  let evictHook = typeof options.onEvict === "function" ? options.onEvict : null;
  const configuration = Object.assign(
    {},
    typeof globalThis !== "undefined"
      && (globalThis.GameGlobal?.__godotMinigameIdbConfig
        || globalThis.__godotMinigameIdbConfig) || {},
    options.config || {},
  );
  const configuredMax = Number(
    configuration.cacheMaxBytes !== undefined
      ? configuration.cacheMaxBytes
      : configuration.cacheMaxMb !== undefined
        ? Number(configuration.cacheMaxMb) * 1024 * 1024
        : DEFAULT_CACHE_MAX_BYTES,
  );
  let cacheMaxBytes = Number.isFinite(configuredMax) && configuredMax >= 0
    ? Math.floor(configuredMax)
    : DEFAULT_CACHE_MAX_BYTES;
  let cacheWarning = normalizedPercent(configuration.cacheWarningPercent, 0.85);
  let cacheTarget = normalizedPercent(
    configuration.cacheTargetPercent,
    Math.min(0.70, cacheWarning),
    cacheWarning,
  );
  let cacheDirectories = normalizeCacheDirectories(
    configuration.cacheDirectories ?? configuration.cachePaths ?? configuration.cachePathSegment,
  );
  const pinnedPaths = new Set(
    Array.isArray(configuration.protectedPaths) ? configuration.protectedPaths.map(normalizeVirtualPath) : [],
  );
  const sessionPinned = new Set();
  const databasePromises = new Map();
  const resolvedStates = new Map();

  function hostBasePath() {
    const env = api && api.env;
    const base = env && env.USER_DATA_PATH ? String(env.USER_DATA_PATH) : options.userDataPath;
    if (!base) throw new Error("IDBFS storage requires USER_DATA_PATH");
    return String(base).replace(/[\\/]+$/, "");
  }

  function databaseDirectory(name) {
    return `${hostBasePath()}${HOST_ROOT}/${encodeURIComponent(name)}`;
  }

  function hostPathFor(state, virtualPath) {
    const normalized = normalizeVirtualPath(virtualPath);
    if (normalized !== state.name && !normalized.startsWith(`${state.name}/`)) {
      throw new Error(`IDBFS path ${normalized} is outside database ${state.name}`);
    }
    const relative = normalized.slice(state.name.length).replace(/^\/+/, "");
    return relative ? `${state.dataRoot}/${relative}` : state.dataRoot;
  }

  function isCachePath(path) {
    const parts = normalizeVirtualPath(path).split("/").filter(Boolean);
    return cacheDirectories.some((directory) => {
      if (directory.length > parts.length) return false;
      for (let start = 0; start <= parts.length - directory.length; start += 1) {
        let matched = true;
        for (let offset = 0; offset < directory.length; offset += 1) {
          if (parts[start + offset] !== directory[offset]) {
            matched = false;
            break;
          }
        }
        if (matched) return true;
      }
      return false;
    });
  }

  function isSessionPinned(path) {
    for (const pinned of sessionPinned) {
      if (path === pinned || path.endsWith(pinned)) return true;
    }
    return false;
  }

  function fsCall(method, values) {
    return new Promise((resolve, reject) => {
      const fn = fs && fs[method];
      if (typeof fn !== "function") {
        reject(new Error(`FileSystemManager.${method} is not supported`));
        return;
      }
      try {
        fn.call(fs, Object.assign({}, values || {}, {
          success: (result) => resolve(result || {}),
          fail: (failure) => reject(toError(failure)),
        }));
      } catch (error) {
        reject(toError(error));
      }
    });
  }

  async function ensureDirectory(path) {
    try {
      await fsCall("access", { path });
    } catch (_) {
      await fsCall("mkdir", { dirPath: path, recursive: true });
    }
  }

  async function writeHostFileDirect(path, bytes) {
    if (bytes.byteLength === 0) {
      const opened = await fsCall("open", { filePath: path, flag: "w+" });
      try {
        await fsCall("close", { fd: opened.fd });
      } catch (error) {
        try { await fsCall("close", { fd: opened.fd }); } catch (_) {}
        throw error;
      }
      return;
    }
    const data = (bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength)
      ? bytes.buffer
      : bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    await fsCall("writeFile", { filePath: path, data });
  }

  async function writeHostFile(path, bytes) {
    await ensureDirectory(path.slice(0, path.lastIndexOf("/")));
    if (!fs || typeof fs.rename !== "function") {
      await writeHostFileDirect(path, bytes);
      return;
    }
    const temporaryPath = `${path}.tmp`;
    await writeHostFileDirect(temporaryPath, bytes);
    try {
      await fsCall("rename", { oldPath: temporaryPath, newPath: path });
    } catch (error) {
      try { await fsCall("unlink", { filePath: temporaryPath }); } catch (_) {}
      throw error;
    }
  }

  async function readHostFile(path, expectedSize = null) {
    const expected = expectedSize !== null && expectedSize !== undefined && Number.isFinite(Number(expectedSize))
      ? Math.max(0, Number(expectedSize))
      : null;
    if (expected === 0) return new Uint8Array(0);
    try {
      const binaryResult = await fsCall("readFile", { filePath: path });
      const raw = binaryResult && binaryResult.data;
      const bytes = binaryBytesFromHost(raw);
      if (bytes && (expected === null || bytes.byteLength === expected)) return bytes;
      if (expected === null && raw === "") return new Uint8Array(0);
    } catch (error) {
      if (isMissingError(error)) throw error;
    }
    const result = await fsCall("readFile", { filePath: path, encoding: "base64" });
    const payload = result && result.data;
    if (payload === undefined || payload === null) return new Uint8Array(0);
    if (typeof payload !== "string") throw new Error(`Unexpected IDBFS read result for ${path}`);
    return decodeBase64(payload);
  }

  async function readManifest(state) {
    await ensureDirectory(state.dataRoot);
    try {
      const text = new TextDecoder().decode(await readHostFile(state.manifestPath));
      if (!text) return;
      const parsed = JSON.parse(text);
      if (!parsed || parsed.version !== MANIFEST_VERSION || !parsed.entries || typeof parsed.entries !== "object") {
        throw new Error(`Unsupported IDBFS manifest in ${state.manifestPath}`);
      }
      for (const [path, entry] of Object.entries(parsed.entries)) {
        state.entries.set(path, {
          timestamp: Number(entry.timestamp),
          mode: Number(entry.mode),
          size: Math.max(0, Number(entry.size) || 0),
          lastUsed: Number(entry.lastUsed ?? entry.timestamp) || 0,
          pinned: pinnedPaths.has(path),
        });
      }
    } catch (error) {
      if (!isMissingError(error)) throw error;
    }
  }

  function markManifestDirty(state) {
    state.manifestGeneration += 1;
    state.manifestDirty = true;
  }

  async function persistManifest(state) {
    const snapshotAccessGeneration = state.accessGeneration;
    const snapshotManifestGeneration = state.manifestGeneration;
    const entries = {};
    for (const [path, entry] of state.entries.entries()) {
      entries[path] = {
        timestamp: entry.timestamp,
        mode: entry.mode,
        size: entry.size,
        lastUsed: entry.lastUsed,
      };
    }
    const snapshot = JSON.stringify({ version: MANIFEST_VERSION, entries });
    await writeHostFile(state.manifestPath, new TextEncoder().encode(snapshot));
    if (state.accessGeneration === snapshotAccessGeneration) {
      state.accessDirty = false;
    }
    if (state.manifestGeneration === snapshotManifestGeneration) {
      state.manifestDirty = false;
    }
  }

  function scheduleAccessPersist(state) {
    state.accessDirty = true;
    if (state.accessFlushTimer !== null) return;
    state.accessFlushTimer = setTimeout(() => {
      state.accessFlushTimer = null;
      flushAccessDirty(state).catch(() => {});
    }, ACCESS_FLUSH_DELAY_MS);
  }

  async function flushAccessDirty(state) {
    if (state.deleted || !state.accessDirty) return false;
    return withLock(state, async () => {
      if (state.deleted || !state.accessDirty) return false;
      try {
        await persistManifest(state);
      } catch (error) {
        state.accessDirty = true;
        throw error;
      }
      return true;
    });
  }

  async function removeHostEntry(state, path, entry) {
    const hostPath = hostPathFor(state, path);
    try {
      if (isDirectory(entry.mode)) {
        await fsCall("rmdir", { dirPath: hostPath, recursive: true });
      } else {
        await fsCall("unlink", { filePath: hostPath });
      }
    } catch (error) {
      if (!isMissingError(error)) throw error;
    }
  }

  function cacheEntries(state) {
    const output = [];
    for (const [path, entry] of state.entries.entries()) {
      if (!isCachePath(path) || isDirectory(entry.mode)) continue;
      if (/\.(?:partial|tmp)$/i.test(path)) continue;
      output.push({ path, entry });
    }
    return output;
  }

  function cacheTotalBytes(state) {
    return cacheEntries(state).reduce(
      (sum, item) => sum + Math.max(0, Number(item.entry.size) || 0),
      0,
    );
  }

  async function pruneCacheState(
    state,
    maxBytes,
    replacementDelta = 0,
    incomingPath = "",
    projectedBytes = null,
    deferPersist = false,
  ) {
    if (!(maxBytes > 0) || cacheWarning <= 0) {
      return { removedFiles: 0, freedBytes: 0, evictedCount: 0 };
    }
    const all = cacheEntries(state);
    const total = all.reduce((sum, item) => sum + Math.max(0, Number(item.entry.size) || 0), 0);
    const projected = projectedBytes === null
      ? total + replacementDelta
      : Math.max(0, Number(projectedBytes) || 0);
    const result = { removedFiles: 0, freedBytes: 0, evictedCount: 0 };
    if (projected / maxBytes < cacheWarning) return result;
    const targetExisting = Math.max(0, Math.floor(maxBytes * cacheTarget) - replacementDelta);
    const candidates = all
      .filter((item) => !item.entry.pinned && item.path !== incomingPath)
      .sort((left, right) => {
        const age = (left.entry.lastUsed || left.entry.timestamp) - (right.entry.lastUsed || right.entry.timestamp);
        return age || (left.path < right.path ? -1 : left.path > right.path ? 1 : 0);
      });
    let remaining = total;
    for (const item of candidates) {
      if (remaining <= targetExisting) break;
      await removeHostEntry(state, item.path, item.entry);
      const size = Math.max(0, Number(item.entry.size) || 0);
      state.entries.delete(item.path);
      if (evictHook) {
        try { evictHook(item.path); } catch (_) {}
      }
      remaining -= size;
      result.removedFiles += 1;
      result.evictedCount += 1;
      result.freedBytes += size;
    }
    if (result.removedFiles > 0) {
      markManifestDirty(state);
      if (!deferPersist) await persistManifest(state);
    }
    return result;
  }

  function withLock(state, operation) {
    const next = state.lock.catch(() => {}).then(() => operation());
    state.lock = next;
    return next;
  }

  async function createState(name) {
    const state = {
      name,
      directory: databaseDirectory(name),
      dataRoot: `${databaseDirectory(name)}/files`,
      manifestPath: `${databaseDirectory(name)}/manifest.json`,
      entries: new Map(),
      lock: Promise.resolve(),
      accessDirty: false,
      accessFlushTimer: null,
      accessGeneration: 0,
      manifestDirty: false,
      manifestGeneration: 0,
      deleted: false,
    };
    await readManifest(state);
    await withLock(state, async () => {
      if (cacheMaxBytes > 0) await pruneCacheState(state, cacheMaxBytes, 0);
    });
    resolvedStates.set(name, state);
    return state;
  }

  function getState(name) {
    if (!databasePromises.has(name)) {
      const promise = createState(name).catch((error) => {
        databasePromises.delete(name);
        throw error;
      });
      databasePromises.set(name, promise);
    }
    return databasePromises.get(name);
  }

  function resolveStoredPath(state, value) {
    let normalized;
    try { normalized = normalizeLookupPath(value); } catch (_) { return null; }
    if (state.entries.has(normalized)) return normalized;
    if (!isCachePath(normalized)) return null;
    const matches = [];
    for (const path of state.entries.keys()) {
      if (path.endsWith(normalized)) matches.push(path);
    }
    return matches.length === 1 ? matches[0] : null;
  }

  function createTransaction(state, storeNames) {
    let completeHandler = null;
    let errorHandler = null;
    let abortHandler = null;
    let pending = 0;
    let finished = false;
    let completionRequested = false;
    let completionScheduled = false;
    let committing = false;
    let hasMutation = false;
    let queue = Promise.resolve();

    async function flushTransactionManifest() {
      if (!hasMutation && !state.manifestDirty) return;
      await withLock(state, async () => {
        if (!state.deleted && state.manifestDirty) {
          await persistManifest(state);
        }
      });
      hasMutation = false;
    }

    function failTransaction(error, targetReq = null) {
      const normalized = toError(error);
      transaction.error = normalized;
      if (targetReq) targetReq._fail(normalized);
      if (errorHandler) errorHandler({ target: targetReq || transaction, preventDefault() {} });
      if (abortHandler) abortHandler({ target: transaction });
      finished = true;
    }

    function fireComplete() {
      if (finished || committing || pending > 0) return;
      if (!hasMutation && !state.manifestDirty) {
        if (!completionRequested) return;
        finished = true;
        if (completeHandler) completeHandler({ target: transaction });
        return;
      }
      committing = true;
      flushTransactionManifest().then(() => {
        committing = false;
        if (finished) return;
        if (pending > 0) return;
        if (!completionRequested) return;
        finished = true;
        if (completeHandler) completeHandler({ target: transaction });
      }, (error) => {
        committing = false;
        if (finished) return;
        failTransaction(error);
      });
    }

    function scheduleCompletion() {
      if (finished || completionScheduled || committing) return;
      completionScheduled = true;
      scheduleMicrotask(() => {
        completionScheduled = false;
        fireComplete();
      });
    }

    const transaction = {
      error: null,
      abort() {
        if (finished) return;
        finished = true;
        if (abortHandler) abortHandler({ target: transaction });
      },
      objectStore(storeName) {
        if (!storeNames.includes(storeName)) throw new Error(`Object store ${storeName} is not in this transaction`);
        return createStore(state, transaction);
      },
    };
    Object.defineProperty(transaction, "oncomplete", {
      configurable: true,
      get: () => completeHandler,
      set: (callback) => {
        completeHandler = callback;
        completionRequested = true;
        scheduleCompletion();
      },
    });
    Object.defineProperty(transaction, "onerror", {
      configurable: true,
      get: () => errorHandler,
      set: (callback) => { errorHandler = callback; },
    });
    Object.defineProperty(transaction, "onabort", {
      configurable: true,
      get: () => abortHandler,
      set: (callback) => { abortHandler = callback; },
    });
    transaction._markMutated = () => {
      hasMutation = true;
    };
    transaction._enqueue = (operation) => {
      const req = request();
      req.transaction = transaction;
      pending += 1;
      queue = queue.then(async () => {
        if (finished) {
          pending -= 1;
          return;
        }
        try {
          const value = await operation();
          await new Promise((resolveStep) => scheduleMicrotask(() => {
            req._succeed(value);
            pending -= 1;
            if (pending === 0 && (completionRequested || hasMutation || state.manifestDirty)) {
              scheduleCompletion();
            }
            resolveStep();
          }));
        } catch (error) {
          if (hasMutation || state.manifestDirty) {
            try { await flushTransactionManifest(); } catch (_) {}
          }
          await new Promise((resolveStep) => scheduleMicrotask(() => {
            pending -= 1;
            failTransaction(error, req);
            resolveStep();
          }));
        }
      });
      return req;
    };
    return transaction;
  }

  function createStore(state, transaction, indexName = null) {
    const openCursor = () => createCursor(
      Array.from(state.entries.entries()).filter(([, entry]) => !indexName || entry.timestamp !== undefined),
      indexName,
    )();
    return {
      name: "FILE_DATA",
      indexNames: {
        contains(index) { return index === "timestamp"; },
        get length() { return 1; },
      },
      createIndex(index) { return this; },
      index(index) {
        if (index !== "timestamp") throw new Error(`Unknown IDBFS index: ${index}`);
        return createStore(state, transaction, index);
      },
      get(path) {
        return transaction._enqueue(async () => {
          const meta = state.entries.get(path);
          if (!meta) return undefined;
          const entry = {
            timestamp: new Date(meta.timestamp),
            mode: meta.mode,
          };
          if (!isDirectory(meta.mode)) {
            entry.contents = await readHostFile(hostPathFor(state, path), meta.size);
          }
          return entry;
        });
      },
      put(value, path) {
        return transaction._enqueue(async () => withLock(state, async () => {
          const key = String(path);
          const hostPath = hostPathFor(state, key);
          const entry = cloneEntry(value);
          const directory = isDirectory(entry.mode);
          const size = directory ? 0 : entry.contents.byteLength;
          const existing = state.entries.get(key);
          if (!directory && isCachePath(key)) {
            const existingSize = Math.max(0, Number(existing?.size) || 0);
            const replacementDelta = size - existingSize;
            const currentTotal = cacheTotalBytes(state);
            await pruneCacheState(
              state,
              cacheMaxBytes,
              replacementDelta,
              key,
              currentTotal + replacementDelta,
              true,
            );
            const remainingTotal = cacheTotalBytes(state) - existingSize;
            if (cacheMaxBytes > 0 && remainingTotal + size > cacheMaxBytes) {
              const error = new Error(
                `IDBFS cache capacity exceeded (${remainingTotal + size} > ${cacheMaxBytes})`,
              );
              error.name = "QuotaExceededError";
              throw error;
            }
          }
          if (directory) await ensureDirectory(hostPath);
          else await writeHostFile(hostPath, entry.contents);
          state.entries.set(key, {
            timestamp: entry.timestamp,
            mode: entry.mode,
            size,
            lastUsed: isCachePath(key) ? Date.now() : entry.timestamp,
            pinned: !!existing?.pinned || pinnedPaths.has(key) || isSessionPinned(key),
          });
          markManifestDirty(state);
          transaction._markMutated();
          return key;
        }));
      },
      delete(path) {
        return transaction._enqueue(async () => withLock(state, async () => {
          const key = String(path);
          const meta = state.entries.get(key);
          if (meta) await removeHostEntry(state, key, meta);
          if (state.entries.delete(key)) {
            markManifestDirty(state);
            transaction._markMutated();
          }
          return undefined;
        }));
      },
      clear() {
        return transaction._enqueue(async () => withLock(state, async () => {
          const hadEntries = state.entries.size > 0;
          for (const [path, meta] of Array.from(state.entries.entries())) {
            await removeHostEntry(state, path, meta);
          }
          state.entries.clear();
          if (hadEntries) {
            markManifestDirty(state);
            transaction._markMutated();
          }
          return undefined;
        }));
      },
      openKeyCursor() {
        return openCursor();
      },
    };
  }

  function createDatabase(state) {
    const storeNames = new Set(["FILE_DATA"]);
    return {
      name: state.name,
      version: IDBFS_DATABASE_VERSION,
      objectStoreNames: {
        contains(name) { return storeNames.has(name); },
        get length() { return storeNames.size; },
      },
      createObjectStore(name) {
        storeNames.add(name);
        return createStore(state, createTransaction(state, [name]));
      },
      deleteObjectStore(name) {
        storeNames.delete(name);
      },
      transaction(names) {
        const selected = typeof names === "string" ? [names] : Array.from(names || []);
        if (selected.length === 0) selected.push("FILE_DATA");
        return createTransaction(state, selected);
      },
      close() {},
    };
  }

  const factory = {
    async prepare(name) {
      await getState(name);
    },
    open(name) {
      const req = request();
      scheduleMicrotask(async () => {
        try {
          const state = await getState(String(name));
          req._succeed(createDatabase(state));
        } catch (error) {
          req._fail(toError(error));
        }
      });
      return req;
    },
    deleteDatabase(name) {
      const req = request();
      scheduleMicrotask(async () => {
        try {
          const key = String(name);
          const state = await getState(key);
          await withLock(state, async () => {
            if (state.accessFlushTimer !== null) {
              clearTimeout(state.accessFlushTimer);
              state.accessFlushTimer = null;
            }
            state.accessDirty = false;
            state.manifestDirty = false;
            try {
              await fsCall("rmdir", { dirPath: state.directory, recursive: true });
            } catch (error) {
              if (!isMissingError(error)) throw error;
            }
            state.entries.clear();
            state.deleted = true;
          });
          databasePromises.delete(key);
          resolvedStates.delete(key);
          req._succeed(undefined);
        } catch (error) {
          req._fail(toError(error));
        }
      });
      return req;
    },
    setEvictHook(hook) {
      evictHook = typeof hook === "function" ? hook : null;
    },
    async touch(path, timestamp = Date.now()) {
      for (const promise of databasePromises.values()) {
        let state;
        try { state = await promise; } catch (_) { continue; }
        const normalized = resolveStoredPath(state, path);
        if (!normalized) continue;
        if (!isCachePath(normalized)) return false;
        return withLock(state, async () => {
          const meta = state.entries.get(normalized);
          if (!meta) return false;
          meta.lastUsed = Number(timestamp) || Date.now();
          state.accessGeneration += 1;
          scheduleAccessPersist(state);
          return true;
        });
      }
      return false;
    },
    async pin(path, pinned = true) {
      let lookup = null;
      try { lookup = normalizeLookupPath(path); } catch (_) {}
      for (const promise of databasePromises.values()) {
        let state;
        try { state = await promise; } catch (_) { continue; }
        const normalized = resolveStoredPath(state, path);
        if (!normalized) continue;
        return withLock(state, async () => {
          const meta = state.entries.get(normalized);
          if (meta) meta.pinned = !!pinned;
          if (pinned && lookup) sessionPinned.add(lookup);
          else if (!pinned && lookup) sessionPinned.delete(lookup);
          return true;
        });
      }
      if (pinned && lookup && isCachePath(lookup)) {
        sessionPinned.add(lookup);
        return true;
      }
      if (!pinned && lookup) sessionPinned.delete(lookup);
      return false;
    },
    track(path, pinPack = true) {
      let normalized;
      try { normalized = normalizeLookupPath(path); } catch (_) { return Promise.resolve(false); }
      if (!isCachePath(normalized)) return Promise.resolve(false);
      return factory.touch(normalized)
        .catch(() => false)
        .then((touched) => {
          if (pinPack && /\.(?:pck|bin)$/i.test(normalized)) {
            return factory.pin(normalized, true).then((pinned) => touched || pinned);
          }
          return touched;
        })
        .catch(() => false);
    },
    async pruneCache(maxBytes = cacheMaxBytes) {
      const result = { removedFiles: 0, freedBytes: 0, evictedCount: 0 };
      for (const promise of databasePromises.values()) {
        let state;
        try { state = await promise; } catch (_) { continue; }
        const partial = await withLock(state, () => pruneCacheState(state, Number(maxBytes), 0));
        result.removedFiles += partial.removedFiles;
        result.freedBytes += partial.freedBytes;
        result.evictedCount += partial.evictedCount;
      }
      return result;
    },
    async configure(nextConfiguration = {}) {
      if (
        nextConfiguration.cacheDirectories !== undefined
        || nextConfiguration.cachePaths !== undefined
        || nextConfiguration.cachePathSegment !== undefined
      ) {
        cacheDirectories = normalizeCacheDirectories(
          nextConfiguration.cacheDirectories
            ?? nextConfiguration.cachePaths
            ?? nextConfiguration.cachePathSegment,
        );
      }
      const configured = Number(
        nextConfiguration.cacheMaxBytes !== undefined
          ? nextConfiguration.cacheMaxBytes
          : nextConfiguration.cacheMaxMb !== undefined
            ? Number(nextConfiguration.cacheMaxMb) * 1024 * 1024
            : cacheMaxBytes,
      );
      if (Number.isFinite(configured) && configured >= 0) cacheMaxBytes = Math.floor(configured);
      if (nextConfiguration.cacheWarningPercent !== undefined) {
        cacheWarning = normalizedPercent(nextConfiguration.cacheWarningPercent, cacheWarning);
      }
      if (nextConfiguration.cacheTargetPercent !== undefined) {
        cacheTarget = normalizedPercent(nextConfiguration.cacheTargetPercent, cacheTarget, cacheWarning);
      } else if (cacheTarget > cacheWarning) {
        cacheTarget = cacheWarning;
      }
      const result = { removedFiles: 0, freedBytes: 0, evictedCount: 0 };
      if (cacheMaxBytes > 0) {
        for (const promise of databasePromises.values()) {
          let state;
          try { state = await promise; } catch (_) { continue; }
          const partial = await withLock(state, () => pruneCacheState(state, cacheMaxBytes));
          result.removedFiles += partial.removedFiles;
          result.freedBytes += partial.freedBytes;
          result.evictedCount += partial.evictedCount;
        }
      }
      return result;
    },
    async getCacheStats() {
      for (const promise of databasePromises.values()) {
        try { await promise; } catch (_) {}
      }
      return factory.getCacheStatsSync();
    },
    getCacheStatsSync() {
      let totalBytes = 0;
      let activeBytes = 0;
      let unusedBytes = 0;
      let activeCount = 0;
      let unusedCount = 0;
      for (const state of resolvedStates.values()) {
        for (const item of cacheEntries(state)) {
          const size = Math.max(0, Number(item.entry.size) || 0);
          totalBytes += size;
          if (item.entry.pinned) {
            activeBytes += size;
            activeCount += 1;
          } else {
            unusedBytes += size;
            unusedCount += 1;
          }
        }
      }
      return {
        totalBytes,
        activeBytes,
        unusedBytes,
        activeCount,
        unusedCount,
        capacityBytes: cacheMaxBytes,
        warningPercent: cacheWarning,
        targetPercent: cacheTarget,
        freeBytes: cacheMaxBytes > 0 ? Math.max(0, cacheMaxBytes - totalBytes) : 0,
        usagePercent: cacheMaxBytes > 0 ? Math.min(1, totalBytes / cacheMaxBytes) : 0,
      };
    },
    async flush() {
      let flushed = false;
      for (const promise of databasePromises.values()) {
        let state;
        try { state = await promise; } catch (_) { continue; }
        if (state.accessFlushTimer !== null) {
          clearTimeout(state.accessFlushTimer);
          state.accessFlushTimer = null;
        }
        const didWrite = await withLock(state, async () => {
          if (state.deleted || (!state.manifestDirty && !state.accessDirty)) return false;
          await persistManifest(state);
          return true;
        });
        if (didWrite) flushed = true;
      }
      return flushed;
    },
  };
  return factory;
}
