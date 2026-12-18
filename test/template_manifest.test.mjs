import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

const cli = fileURLToPath(new URL(
  "../addons/godot-minigame/editor/build_tools/template_manifest.cjs", import.meta.url,
));
const hash = value => createHash("sha256").update(value).digest("hex");

for (const variant of ["static", "4.2", "4.3", "dlink"]) {
  test("template.json for " + variant, t => {
    const dir = mkdtempSync(join(tmpdir(), "template-manifest-"));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    const run = (action, ...args) => execFileSync(process.execPath,
      [cli, action, dir, ...args], { encoding: "utf8", stdio: "pipe" });
    const dlink = variant === "dlink";
    const names = ["godot.js", "godot.wasm.br"];
    if (dlink) names.push("godot.side.wasm.br");
    for (const name of names) writeFileSync(join(dir, name), name);
    const commit = "a".repeat(40);
    run("write", "4.7.2.stable", commit, "4.0.11", variant, "6");
    const data = JSON.parse(readFileSync(join(dir, "template.json"), "utf8"));
    assert.equal(data.schema_version, 1);
    assert.equal(data.build.dlink_enabled, dlink);
    assert.deepEqual(data.third_party_modules,
      variant.startsWith("4.") ? { spine: { version: variant } } : {});
    assert.equal(data.bundle_sha256, hash(names.join("")));
    for (const name of names) assert.equal(data.artifacts[name].sha256, hash(name));
    assert.equal(run("verify").trim(), "4.7.2.stable " + commit);
    writeFileSync(join(dir, "godot.js"), "modified");
    assert.throws(() => run("verify"));
  });
}
