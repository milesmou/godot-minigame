// Exercise the generated glue with only the path-based subset of WXWebAssembly.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const assert = require('node:assert/strict');
const root = path.resolve(process.argv.slice(2).find(arg => !arg.startsWith('--')) || 'build/spine-check/dlink/wechat');
const lib = 'libspine_godot.web.template_release.wasm32.nothreads.wasm';
const native = WebAssembly;
const loaded = [];
const noGrowResult = process.argv.includes('--void-grow');
let allocations = 0;
class HostTable extends native.Table {
  grow(n) {
    const previous = super.grow(n);
    return noGrowResult ? undefined : previous;
  }
  set(index, value) {
    if (!Number.isInteger(index)) throw Error('Table.set(): Argument 0 must be convertible to a valid number');
    super.set(index, value);
    allocations++;
  }
}
global.GameGlobal = { __adapter: { document: {}, window: { location: {href: 'http://localhost/'} } } };
global.WXWebAssembly = {
  Table: HostTable, Memory: native.Memory, Global: native.Global,
  async instantiate(file, imports) {
    assert.ok(['engine/callbacks.wasm', 'engine/godot.wasm.br', 'engine/godot.side.wasm.br',
      'engine/' + lib + '.br'].includes(file));
    const bytes = fs.readFileSync(path.join(root, file));
    const result = await native.instantiate(file.endsWith('.br') ? zlib.brotliDecompressSync(bytes) : bytes, imports);
    if (file.endsWith(lib + '.br')) assert.equal(typeof result.instance.exports.spine_godot_library_init, 'function');
    loaded.push(file);
    return {instance: result.instance};
  },
};

async function run() {
  const src = fs.readFileSync(path.join(root, 'js/dlink.js'));
  const routing = await import('data:text/javascript;base64,' + src.toString('base64'));
  global.fetch = async url => ({ok: true, arrayBuffer: async () => routing.getHeader(url)});
  global.WebAssembly = {...WXWebAssembly, instantiate: (bytes, imports) =>
    WXWebAssembly.instantiate(routing.modulePath(bytes), imports)};
  require(path.join(root, 'js/libs/godot.js'));
  const runtime = await GameGlobal.Godot({
    noInitialRun: true, dynamicLibraries: ['engine/godot.side.wasm', lib],
    instantiateWasm: (imports, ok) =>
      WXWebAssembly.instantiate('engine/godot.wasm.br', imports).then(r => ok(r.instance)),
  });
  assert.equal(typeof runtime.loadDynamicLibrary, 'function');
  assert.equal(new Set(loaded).size, 4);
  assert.ok(allocations > 0);
  console.log('WX_NO_COMPILE_PASS', {noGrowResult, allocations}, loaded);
}
const timeout = setTimeout(() => { throw Error('Dlink startup timed out'); }, 30000);
run().catch(e => {console.error(e.stack); process.exitCode = 1;}).finally(() => clearTimeout(timeout));
