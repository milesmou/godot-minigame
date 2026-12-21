import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";

const root = new URL("../", import.meta.url);

function read(relativePath) {
  return readFileSync(new URL(relativePath, root), "utf8");
}

const requiredFiles = [
  ".gdignore",
  "index.html",
  "app.js",
  "build-profile.js",
  "catalog.js",
  "class-editor.js",
  "godot-options.js",
  "style.css",
  "icon.png",
  "classes.json",
  "minigame.json",
  "profile-options.json",
];

for (const file of requiredFiles) {
  assert.ok(existsSync(new URL(`website/${file}`, root)), `website must contain ${file}`);
}

assert.ok(!existsSync(new URL("website/package.json", root)), "retired Next.js website must stay removed");
assert.ok(!existsSync(new URL("website/app", root)), "retired website source must stay removed");
assert.ok(!existsSync(new URL("website/public/screenshots", root)), "retired website screenshots must stay removed");

const html = read("website/index.html");
assert.match(html, /Godot 引擎编译配置/);
assert.match(html, /href="\.\/style\.css"/);
assert.match(html, /src="\.\/app\.js"/);
assert.match(html, /src="\.\/icon\.png"/);
assert.doesNotMatch(html, /AnranS\/godot_for_minigame|anrans\.github\.io|godot_for_minigame/i);

for (const file of requiredFiles.filter((file) => file.endsWith(".js"))) {
  const source = read(`website/${file}`);
  for (const match of source.matchAll(/new URL\("\.\/([^"]+\.json)", import\.meta\.url\)/g)) {
    assert.ok(
      existsSync(new URL(`website/${match[1]}`, root)),
      `${file} references missing ${match[1]}`,
    );
  }
}

// Verify Minigame compile-config treats dlink_enabled as an optional parameter defaulting to "no".
const originalFetch = globalThis.fetch;
globalThis.fetch = async (url) => ({
  json: async () => JSON.parse(readFileSync(url, "utf8")),
});
try {
  const catalog = await import(new URL("website/catalog.js", root));
  const buildProfile = await import(new URL("website/build-profile.js", root));
  const minigamePreset = catalog.platformPresets.minigame;

  assert.ok(
    !minigamePreset.fixedArgs.some((arg) => arg.startsWith("dlink_enabled=")),
    "Minigame fixedArgs must not lock dlink_enabled",
  );
  const dlinkOption = minigamePreset.options.find((opt) => opt.key === "dlink_enabled");
  assert.ok(dlinkOption, "Minigame options must expose dlink_enabled");
  assert.equal(dlinkOption.default("template_release"), "no");
  assert.equal(dlinkOption.default("template_debug"), "no");

  const defaultSettings = catalog.defaultPlatformSettings("minigame", "template_release");
  assert.equal(defaultSettings.dlink_enabled, "no");

  const staticPlan = {
    name: "static-check",
    version: "4.7.2.stable",
    format: "minigame",
    target: "template_release",
    options: defaultSettings,
    disabled: [],
    types: {},
  };
  const staticCmd = buildProfile.buildSconsCommand(staticPlan, []);
  assert.ok(!staticCmd.includes("dlink_enabled=yes"), "default Minigame build must keep dlink disabled");
  const staticSpec = buildProfile.buildAgentSpecText(staticPlan, []);
  assert.match(staticSpec, /"dlink_enabled": false/);
  assert.ok(!staticSpec.includes("godot.side.wasm.br"), "static spec must stay a 3-file template");

  const dlinkPlan = {
    ...staticPlan,
    name: "dlink-check",
    options: catalog.normalizePlatformSettings(
      "minigame",
      { ...defaultSettings, dlink_enabled: "yes", third_party_modules: ["spine"] },
      "template_release",
      "4.7.2.stable",
    ),
  };
  assert.equal(dlinkPlan.options.dlink_enabled, "yes");
  assert.deepEqual(
    dlinkPlan.options.third_party_modules,
    [],
    "static built-in Spine module must be excluded when dlink_enabled=yes",
  );
  const dlinkCmd = buildProfile.buildSconsCommand(dlinkPlan, []);
  assert.ok(dlinkCmd.includes("dlink_enabled=yes"), "enabling dlink must emit dlink_enabled=yes");
  const dlinkSpec = buildProfile.buildAgentSpecText(dlinkPlan, []);
  assert.match(dlinkSpec, /"dlink_enabled": true/);
  assert.ok(dlinkSpec.includes("godot.side.wasm.br"), "dlink spec must describe the 4-file template");
  assert.ok(dlinkSpec.includes("scripts/package_minigame.cjs"));

  const dlink48Spec = buildProfile.buildAgentSpecText({ ...dlinkPlan, version: "4.8.stable" }, []);
  assert.ok(dlink48Spec.includes("--enable-exception-handling"), "Godot 4.8 dlink must keep Wasm exceptions");
} finally {
  globalThis.fetch = originalFetch;
}

console.log("website_static.test.mjs: ok");
