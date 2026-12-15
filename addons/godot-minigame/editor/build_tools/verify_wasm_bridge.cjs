const { readFileSync } = require("node:fs");
const wasm = new WebAssembly.Module(readFileSync(process.argv[2]));
const engine = readFileSync(process.argv[3], "utf8");
const functionImports = new Set(WebAssembly.Module.imports(wasm)
    .filter(({ kind }) => kind === "function")
    .map(({ name }) => name));

if (!engine.includes("Engine.prototype['copyToFS'] = Engine.prototype.copyToFS;")
    || !engine.includes("GodotJSWrapper")) {
    throw new Error("Packaged godot.js must contain the Engine and JavaScriptBridge wrappers.");
}

// Recent Godot releases minify WASM import names. Resolve each through the JS table.
for (const name of ["godot_js_wrapper_interface_get", "godot_js_wrapper_create_cb"]) {
    const entries = [...engine.matchAll(new RegExp(`(?<=[{,])([A-Za-z0-9_$]+):_${name}(?=[,}])`, "g"))];
    if (entries.length !== 1 || !functionImports.has(entries[0][1])) {
        throw new Error(`Missing JavaScriptBridge function import: ${name}`);
    }
}
