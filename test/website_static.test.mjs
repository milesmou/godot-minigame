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

console.log("website_static.test.mjs: ok");
