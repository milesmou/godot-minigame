import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

const projectRoot = path.resolve(import.meta.dirname, "..");
const sourcePath = path.join(
  projectRoot,
  "addons/godot-minigame/editor/templates/common/js/idbfs_storage.js",
);
const moduleUrl = `data:text/javascript;charset=utf-8,${encodeURIComponent(
  fs.readFileSync(sourcePath, "utf8"),
)}`;
const { createMiniGameIDBFS } = await import(moduleUrl);

function normalize(value) {
  const parts = [];
  for (const part of String(value).replace(/\\/g, "/").split("/")) {
    if (!part || part === ".") continue;
    if (part === "..") throw new Error("Invalid test path");
    parts.push(part);
  }
  return `/${parts.join("/")}`;
}

function parent(value) {
  const normalized = normalize(value);
  return normalized.slice(0, normalized.lastIndexOf("/")) || "/";
}

function makeHostFs() {
  const directories = new Set(["/"]);
  const files = new Map();
  const descriptors = new Map();
  let nextFd = 1;

  function callback(args, operation) {
    setTimeout(() => {
      try {
        args.success(operation());
      } catch (error) {
        args.fail({ errMsg: error.message });
      }
    }, 0);
  }

  function ensureParents(value) {
    const parts = normalize(value).split("/").filter(Boolean);
    let current = "";
    for (const part of parts) {
      current += `/${part}`;
      directories.add(current);
    }
  }

  return {
    files,
    directories,
    access(options) {
      callback(options, () => {
        const target = normalize(options.path);
        if (directories.has(target) || files.has(target)) return {};
        throw new Error(`ENOENT: no such file ${target}`);
      });
    },
    mkdir(options) {
      callback(options, () => {
        if (options.recursive) ensureParents(options.dirPath);
        else directories.add(normalize(options.dirPath));
        return {};
      });
    },
    open(options) {
      callback(options, () => {
        const target = normalize(options.filePath);
        if (!directories.has(parent(target))) throw new Error("ENOENT parent");
        if (options.flag.includes("w")) files.set(target, new Uint8Array(0));
        const fd = nextFd++;
        descriptors.set(fd, target);
        return { fd };
      });
    },
    close(options) {
      callback(options, () => {
        descriptors.delete(options.fd);
        return {};
      });
    },
    writeFile(options) {
      callback(options, () => {
        const target = normalize(options.filePath);
        if (!directories.has(parent(target))) throw new Error("ENOENT parent");
        const bytes = options.data instanceof ArrayBuffer
          ? new Uint8Array(options.data.slice(0))
          : new Uint8Array(options.data);
        files.set(target, bytes);
        return {};
      });
    },
    rename(options) {
      callback(options, () => {
        const source = normalize(options.oldPath);
        const target = normalize(options.newPath);
        if (!files.has(source)) throw new Error(`ENOENT: no such file ${source}`);
        if (!directories.has(parent(target))) throw new Error("ENOENT parent");
        files.set(target, files.get(source));
        files.delete(source);
        return {};
      });
    },
    readFile(options) {
      callback(options, () => {
        const target = normalize(options.filePath);
        const bytes = files.get(target);
        if (!bytes) throw new Error(`ENOENT: no such file ${target}`);
        if (options.encoding === "base64") {
          return { data: Buffer.from(bytes).toString("base64") };
        }
        return { data: bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) };
      });
    },
    unlink(options) {
      callback(options, () => {
        const target = normalize(options.filePath);
        if (!files.delete(target)) throw new Error(`ENOENT: no such file ${target}`);
        return {};
      });
    },
    rmdir(options) {
      callback(options, () => {
        const target = normalize(options.dirPath);
        for (const file of Array.from(files.keys())) {
          if (file === target || file.startsWith(`${target}/`)) files.delete(file);
        }
        for (const directory of Array.from(directories)) {
          if (directory === target || directory.startsWith(`${target}/`)) directories.delete(directory);
        }
        return {};
      });
    },
  };
}

function deleteDatabaseRequest(factory, name = "/userfs") {
  return new Promise((resolve, reject) => {
    const request = factory.deleteDatabase(name);
    request.onsuccess = () => resolve();
    request.onerror = () => reject(request.error);
  });
}

function openRequest(factory, name = "/userfs") {
  return new Promise((resolve, reject) => {
    const request = factory.open(name, 21);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

function runTransaction(db, callback) {
  return new Promise((resolve, reject) => {
    const transaction = db.transaction(["FILE_DATA"], "readwrite");
    transaction.oncomplete = resolve;
    transaction.onerror = () => reject(transaction.error || new Error("transaction failed"));
    const request = callback(transaction.objectStore("FILE_DATA"));
    if (request) {
      request.onerror = () => reject(request.error);
    }
  });
}

function makeOptions(host, fsImpl, config = {}) {
  return {
    api: { env: { USER_DATA_PATH: host } },
    fs: fsImpl,
    config,
  };
}

const DIRECTORY_MODE = 0o40755;
const FILE_MODE = 0o100644;
const USER_ROOT = "/userfs/godot/app_userdata/Test";
const CACHE_ROOT = `${USER_ROOT}/.godot-minigame-cache`;

function entry(text) {
  return {
    timestamp: new Date(1_000),
    mode: FILE_MODE,
    contents: new TextEncoder().encode(text),
  };
}

async function testRoundTripAndRestore() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const db = await openRequest(factory);
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(1_000),
    mode: DIRECTORY_MODE,
  }, "/userfs/godot"));
  await runTransaction(db, (store) => store.put(entry("token=roundtrip"), "/userfs/godot/config.cfg"));

  const restoredFactory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const restored = await openRequest(restoredFactory);
  const value = await new Promise((resolve, reject) => {
    const transaction = restored.transaction(["FILE_DATA"], "readonly");
    const request = transaction.objectStore("FILE_DATA").get("/userfs/godot/config.cfg");
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  assert.equal(new TextDecoder().decode(value.contents), "token=roundtrip");
  assert.equal(value.mode, FILE_MODE);
  assert.ok(value.timestamp instanceof Date);
  assert.ok(hostFs.files.has("/host/godot-minigame-idbfs/%2Fuserfs/manifest.json"));
  assert.ok(hostFs.files.has("/host/godot-minigame-idbfs/%2Fuserfs/files/godot/config.cfg"));
}

async function testLruEvictsOnlyUnpinnedCacheFiles() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs, {
    cacheMaxBytes: 1000,
    cacheWarningPercent: 0.9,
    cacheTargetPercent: 0.7,
  }));
  const db = await openRequest(factory);
  const paths = ["a", "b", "c", "d"].map((name) => `${CACHE_ROOT}/${name}.pck`);
  for (let i = 0; i < paths.length; i += 1) {
    await runTransaction(db, (store) => store.put({
      timestamp: new Date(i + 1),
      mode: FILE_MODE,
      contents: new Uint8Array(200),
    }, paths[i]));
    await factory.touch(paths[i], 100 + i);
  }
  await runTransaction(db, (store) => store.put(entry("save"), `${USER_ROOT}/save.cfg`));
  await factory.touch(`${USER_ROOT}/save.cfg`, 1);

  const incoming = `${CACHE_ROOT}/e.pck`;
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(10),
    mode: FILE_MODE,
    contents: new Uint8Array(200),
  }, incoming));

  const filesRoot = "/host/godot-minigame-idbfs/%2Fuserfs/files/godot/app_userdata/Test";
  assert.equal(hostFs.files.has(`${filesRoot}/.godot-minigame-cache/a.pck`), false);
  assert.equal(hostFs.files.has(`${filesRoot}/.godot-minigame-cache/b.pck`), false);
  assert.equal(hostFs.files.has(`${filesRoot}/.godot-minigame-cache/c.pck`), true);
  assert.equal(hostFs.files.has(`${filesRoot}/.godot-minigame-cache/d.pck`), true);
  assert.equal(hostFs.files.has(`${filesRoot}/.godot-minigame-cache/e.pck`), true);
  assert.equal(hostFs.files.has(`${filesRoot}/save.cfg`), true);

  const stats = await factory.getCacheStats();
  assert.equal(stats.totalBytes, 600);
  assert.equal(stats.capacityBytes, 1000);
}

async function testPinnedCacheFileSurvives() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs, {
    cacheMaxBytes: 600,
    cacheWarningPercent: 0.8,
    cacheTargetPercent: 0.5,
  }));
  const db = await openRequest(factory);
  const oldest = `${CACHE_ROOT}/mounted.pck`;
  const next = `${CACHE_ROOT}/next.pck`;
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(1),
    mode: FILE_MODE,
    contents: new Uint8Array(200),
  }, oldest));
  await factory.touch(oldest, 10);
  await factory.pin(oldest, true);
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(2),
    mode: FILE_MODE,
    contents: new Uint8Array(200),
  }, next));
  await factory.touch(next, 20);
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(3),
    mode: FILE_MODE,
    contents: new Uint8Array(200),
  }, `${CACHE_ROOT}/third.pck`));

  const filesRoot = "/host/godot-minigame-idbfs/%2Fuserfs/files/godot/app_userdata/Test/.godot-minigame-cache";
  assert.equal(hostFs.files.has(`${filesRoot}/mounted.pck`), true);
  assert.equal(hostFs.files.has(`${filesRoot}/next.pck`), false);
  assert.equal(hostFs.files.has(`${filesRoot}/third.pck`), true);
  const stats = await factory.getCacheStats();
  assert.equal(stats.activeCount, 1);
}

async function testTimestampCursorMatchesEmscriptenIdbfs() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const db = await openRequest(factory);
  for (const [name, timestamp] of [["second.cfg", 2_000], ["first.cfg", 1_000]]) {
    await runTransaction(db, (store) => store.put({
      timestamp: new Date(timestamp),
      mode: FILE_MODE,
      contents: new TextEncoder().encode(name),
    }, `/userfs/${name}`));
  }
  const seen = await new Promise((resolve, reject) => {
    const transaction = db.transaction(["FILE_DATA"], "readonly");
    const request = transaction.objectStore("FILE_DATA").index("timestamp").openKeyCursor();
    const entries = [];
    request.onerror = () => reject(request.error);
    request.onsuccess = () => {
      const cursor = request.result;
      if (!cursor) {
        resolve(entries);
        return;
      }
      entries.push([cursor.primaryKey, cursor.key.getTime()]);
      cursor.continue();
    };
  });
  assert.deepEqual(seen, [
    ["/userfs/first.cfg", 1_000],
    ["/userfs/second.cfg", 2_000],
  ]);
}

async function testPinnedCacheRejectsCapacityOverflow() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs, {
    cacheMaxBytes: 500,
    cacheWarningPercent: 0.8,
    cacheTargetPercent: 0.5,
  }));
  const db = await openRequest(factory);
  const pinned = `${CACHE_ROOT}/mounted.pck`;
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(1),
    mode: FILE_MODE,
    contents: new Uint8Array(400),
  }, pinned));
  await factory.pin(pinned, true);
  await assert.rejects(
    runTransaction(db, (store) => store.put({
      timestamp: new Date(2),
      mode: FILE_MODE,
      contents: new Uint8Array(200),
    }, `${CACHE_ROOT}/new.pck`)),
    /capacity exceeded/i,
  );
  const stats = await factory.getCacheStats();
  assert.equal(stats.totalBytes, 400);
  assert.equal(stats.activeBytes, 400);
}

async function testConfigureTightensExistingBudget() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs, {
    cacheMaxBytes: 2_000,
    cacheWarningPercent: 0.9,
    cacheTargetPercent: 0.5,
  }));
  const db = await openRequest(factory);
  for (let index = 0; index < 3; index += 1) {
    const path = `${CACHE_ROOT}/${index}.pck`;
    await runTransaction(db, (store) => store.put({
      timestamp: new Date(index + 1),
      mode: FILE_MODE,
      contents: new Uint8Array(300),
    }, path));
    await factory.touch(path, 100 + index);
  }
  const result = await factory.configure({
    cacheMaxBytes: 600,
    cacheWarningPercent: 0.8,
    cacheTargetPercent: 0.5,
  });
  assert.equal(result.removedFiles, 2);
  const stats = await factory.getCacheStats();
  assert.equal(stats.totalBytes, 300);
  assert.equal(stats.capacityBytes, 600);
}

async function testInvalidCachePercentagesKeepDefaults() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs, {
    cacheMaxBytes: 1_000,
    cacheWarningPercent: Number.NaN,
    cacheTargetPercent: Number.POSITIVE_INFINITY,
  }));
  const db = await openRequest(factory);
  for (let index = 0; index < 3; index += 1) {
    const path = `${CACHE_ROOT}/invalid-${index}.pck`;
    await runTransaction(db, (store) => store.put({
      timestamp: new Date(index + 1),
      mode: FILE_MODE,
      contents: new Uint8Array(300),
    }, path));
    await factory.touch(path, 100 + index);
  }
  let stats = await factory.getCacheStats();
  assert.equal(stats.totalBytes, 600);
  assert.equal(stats.warningPercent, 0.85);
  assert.equal(stats.targetPercent, 0.7);

  const result = await factory.configure({
    cacheWarningPercent: "not-a-number",
    cacheTargetPercent: Number.NaN,
  });
  assert.equal(result.removedFiles, 0);
  stats = await factory.getCacheStats();
  assert.equal(stats.totalBytes, 600);
  assert.equal(stats.warningPercent, 0.85);
  assert.equal(stats.targetPercent, 0.7);
}

async function testAtomicWriteKeepsPreviousFileOnRenameFailure() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const db = await openRequest(factory);
  const path = "/userfs/save.cfg";
  await runTransaction(db, (store) => store.put(entry("old"), path));

  hostFs.rename = (options) => {
    setTimeout(() => options.fail({ errMsg: "rename failed" }), 0);
  };
  await assert.rejects(
    runTransaction(db, (store) => store.put(entry("new"), path)),
    /rename failed/,
  );

  const hostPath = "/host/godot-minigame-idbfs/%2Fuserfs/files/save.cfg";
  assert.equal(new TextDecoder().decode(hostFs.files.get(hostPath)), "old");
  assert.equal(hostFs.files.has(`${hostPath}.tmp`), false);
  const value = await new Promise((resolve, reject) => {
    const transaction = db.transaction(["FILE_DATA"], "readonly");
    const request = transaction.objectStore("FILE_DATA").get(path);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  assert.equal(new TextDecoder().decode(value.contents), "old");
}

async function testDeleteDatabaseCancelsPendingAccessFlush() {
  const hostFs = makeHostFs();
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const db = await openRequest(factory);
  const path = `${CACHE_ROOT}/delete-me.pck`;
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(1),
    mode: FILE_MODE,
    contents: new Uint8Array(100),
  }, path));
  assert.equal(await factory.touch(path, 100), true);

  await deleteDatabaseRequest(factory);
  await new Promise((resolve) => setTimeout(resolve, 850));
  assert.equal(hostFs.files.size, 0);
  assert.equal(hostFs.directories.has("/host/godot-minigame-idbfs/%2Fuserfs"), false);
}

async function testTransactionBatchesManifestWrites() {
  const hostFs = makeHostFs();
  let manifestWrites = 0;
  const origWrite = hostFs.writeFile;
  hostFs.writeFile = (options) => {
    if (String(options.filePath).includes("manifest.json")) manifestWrites += 1;
    return origWrite(options);
  };
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const db = await openRequest(factory);
  await new Promise((resolve, reject) => {
    const transaction = db.transaction(["FILE_DATA"], "readwrite");
    transaction.oncomplete = resolve;
    transaction.onerror = () => reject(transaction.error || new Error("batch failed"));
    const store = transaction.objectStore("FILE_DATA");
    for (let i = 0; i < 5; i += 1) {
      store.put(entry(`payload-${i}`), `/userfs/batch-${i}.cfg`);
    }
  });
  assert.equal(manifestWrites, 1, "a multi-put transaction must write manifest.json only once");
  const restored = await openRequest(createMiniGameIDBFS(makeOptions("/host", hostFs)));
  const read = (path) => new Promise((resolve, reject) => {
    const req = restored.transaction(["FILE_DATA"], "readonly").objectStore("FILE_DATA").get(path);
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  assert.equal(new TextDecoder().decode((await read("/userfs/batch-4.cfg")).contents), "payload-4");
}

async function testBinaryFirstReadAndBase64Fallback() {
  const hostFs = makeHostFs();
  const readCalls = [];
  const origRead = hostFs.readFile;
  let corruptBinaryForFallback = false;
  hostFs.readFile = (options) => {
    readCalls.push({ path: options.filePath, encoding: options.encoding || "binary" });
    if (corruptBinaryForFallback && !options.encoding && String(options.filePath).endsWith("/fallback.bin")) {
      setTimeout(() => options.success({ data: "corrupted-text-decode" }), 0);
      return;
    }
    return origRead(options);
  };
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const db = await openRequest(factory);
  const rawBytes = new Uint8Array([0, 1, 2, 127, 128, 254, 255]);
  await runTransaction(db, (store) => {
    store.put({ timestamp: new Date(10), mode: FILE_MODE, contents: rawBytes }, "/userfs/binary.bin");
    store.put({ timestamp: new Date(11), mode: FILE_MODE, contents: new Uint8Array(0) }, "/userfs/empty.bin");
    store.put({ timestamp: new Date(12), mode: FILE_MODE, contents: rawBytes }, "/userfs/fallback.bin");
  });

  readCalls.length = 0;
  const getEntry = (path) => new Promise((resolve, reject) => {
    const req = db.transaction(["FILE_DATA"], "readonly").objectStore("FILE_DATA").get(path);
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });

  const binary = await getEntry("/userfs/binary.bin");
  assert.deepEqual([...binary.contents], [...rawBytes]);
  assert.equal(readCalls.length, 1);
  assert.equal(readCalls[0].encoding, "binary");

  readCalls.length = 0;
  const empty = await getEntry("/userfs/empty.bin");
  assert.equal(empty.contents.byteLength, 0);
  assert.equal(readCalls.length, 0, "0-byte files must skip host readFile");

  readCalls.length = 0;
  corruptBinaryForFallback = true;
  const fallback = await getEntry("/userfs/fallback.bin");
  assert.deepEqual([...fallback.contents], [...rawBytes]);
  assert.deepEqual(readCalls.map((call) => call.encoding), ["binary", "base64"]);
}

async function testEvictionHookNotifiesVirtualFilesystem() {
  const hostFs = makeHostFs();
  const evicted = [];
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs, {
    cacheMaxBytes: 500,
    cacheWarningPercent: 0.8,
    cacheTargetPercent: 0.5,
  }));
  factory.setEvictHook((evictedPath) => {
    evicted.push(evictedPath);
    if (evicted.length === 1) throw new Error("ignore hook failure");
  });
  const db = await openRequest(factory);
  const first = `${CACHE_ROOT}/old1.pck`;
  const second = `${CACHE_ROOT}/old2.pck`;
  const incoming = `${CACHE_ROOT}/new.pck`;
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(1), mode: FILE_MODE, contents: new Uint8Array(200),
  }, first));
  await factory.touch(first, 10);
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(2), mode: FILE_MODE, contents: new Uint8Array(200),
  }, second));
  await factory.touch(second, 20);
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(3), mode: FILE_MODE, contents: new Uint8Array(200),
  }, incoming));
  assert.deepEqual(evicted, [first, second]);
}

async function testFlushSkipsCleanStateAndFlushesPendingAccess() {
  const hostFs = makeHostFs();
  let manifestWrites = 0;
  const origWrite = hostFs.writeFile;
  hostFs.writeFile = (options) => {
    if (String(options.filePath).includes("manifest.json")) manifestWrites += 1;
    return origWrite(options);
  };
  const factory = createMiniGameIDBFS(makeOptions("/host", hostFs));
  const db = await openRequest(factory);
  const path = `${CACHE_ROOT}/touched.pck`;
  await runTransaction(db, (store) => store.put({
    timestamp: new Date(1), mode: FILE_MODE, contents: new Uint8Array(100),
  }, path));
  manifestWrites = 0;

  assert.equal(await factory.flush(), false, "flush on clean state must be a no-op");
  assert.equal(manifestWrites, 0);

  assert.equal(await factory.touch(path, 9999), true);
  assert.equal(await factory.flush(), true, "flush must persist pending accessDirty immediately");
  assert.equal(manifestWrites, 1);

  const manifest = JSON.parse(new TextDecoder().decode(
    hostFs.files.get("/host/godot-minigame-idbfs/%2Fuserfs/manifest.json"),
  ));
  assert.equal(manifest.entries[path].lastUsed, 9999);
}

await testRoundTripAndRestore();
await testLruEvictsOnlyUnpinnedCacheFiles();
await testPinnedCacheFileSurvives();
await testTimestampCursorMatchesEmscriptenIdbfs();
await testPinnedCacheRejectsCapacityOverflow();
await testConfigureTightensExistingBudget();
await testInvalidCachePercentagesKeepDefaults();
await testAtomicWriteKeepsPreviousFileOnRenameFailure();
await testDeleteDatabaseCancelsPendingAccessFlush();
await testTransactionBatchesManifestWrites();
await testBinaryFirstReadAndBase64Fallback();
await testEvictionHookNotifiesVirtualFilesystem();
await testFlushSkipsCleanStateAndFlushesPendingAccess();
console.log("idbfs storage tests: ok");
