import { readFileSync } from "node:fs";

const templates = new URL("../addons/godot-minigame/editor/templates/", import.meta.url);
const provider = readFileSync(new URL("common/js/platform_provider.js", templates), "utf8");
const providerUrl = "data:text/javascript;charset=utf-8," + encodeURIComponent(provider);

export function runtimeSourceFor(platform) {
  const source = readFileSync(new URL(platform + "/platform_runtime.js", templates), "utf8");
  return source.replaceAll('"./platform_provider"', JSON.stringify(providerUrl));
}
