// Shared by local builds, release builds and the CI verifier.
const fs = require("node:fs");
const path = require("node:path");
const { createHash } = require("node:crypto");
const assert = require("node:assert/strict");

function hashes(root, dlink) {
  const names = ["godot.js", "godot.wasm.br"];
  if (dlink) names.push("godot.side.wasm.br");
  const combined = createHash("sha256");
  const artifacts = {};
  for (const name of names) {
    const data = fs.readFileSync(path.join(root, name));
    assert(data.length, "Empty " + name);
    combined.update(data);
    artifacts[name] = { sha256: createHash("sha256").update(data).digest("hex") };
  }
  return { artifacts, bundle_sha256: combined.digest("hex") };
}

function main(action, root, godot, commit, sdk, variant, revision) {
  const file = path.join(root, "template.json");
  const dlink = fs.existsSync(path.join(root, "godot.side.wasm.br"));
  const checksums = hashes(root, dlink);
  let data;
  if (action === "write") {
    assert.equal(dlink, variant === "dlink", "Unexpected side WASM");
    const [, version, status] = godot.match(/^(\d+\.\d+\.\d+)\.([a-zA-Z0-9]+)$/) || [];
    data = {
      schema_version: 1,
      engine: { name: "Godot", version, status, commit },
      build: {
        platform: "web", target: "template_release", minigame: true,
        threads_enabled: false, dlink_enabled: dlink, emscripten_version: sdk,
      },
      revision: Number(revision),
      third_party_modules: dlink || variant === "static" ? {} : { spine: { version: variant } },
      ...checksums,
    };
  } else {
    assert.equal(action, "verify");
    data = JSON.parse(fs.readFileSync(file, "utf8"));
    assert.deepEqual(data.artifacts, checksums.artifacts);
    assert.equal(data.bundle_sha256, checksums.bundle_sha256);
  }
  const { engine, build, third_party_modules: modules } = data;
  assert.equal(data.schema_version, 1);
  assert.equal(engine.name, "Godot");
  assert.match(engine.version, /^\d+\.\d+\.\d+$/);
  assert.match(engine.status, /^[a-zA-Z0-9]+$/);
  assert.match(engine.commit, /^[a-f0-9]{40}$/);
  assert.equal(build.platform, "web");
  assert.equal(build.target, "template_release");
  assert.equal(build.minigame, true);
  assert.equal(build.threads_enabled, false);
  assert.equal(build.dlink_enabled, dlink);
  assert.match(build.emscripten_version, /^\d+\.\d+\.\d+([.-][0-9A-Za-z][0-9A-Za-z.-]*)?$/);
  assert(modules && typeof modules === "object" && !Array.isArray(modules));
  for (const mod of Object.values(modules)) assert.match(mod.version, /\S/);
  if (modules.spine) assert(!dlink && ["4.2", "4.3"].includes(modules.spine.version));
  if (action === "write") {
    assert(Number.isInteger(data.revision) && data.revision >= 0);
    fs.writeFileSync(file, JSON.stringify(data, null, 2) + "\n");
    console.log(data.bundle_sha256);
  } else {
    console.log(engine.version + "." + engine.status, engine.commit);
  }
}

main(...process.argv.slice(2));
