"""Prebuild typed callbacks for hosts with path-only WXWebAssembly.instantiate."""
from collections import Counter
import json
import re


def uleb(value):
    data = bytearray()
    while value >= 128:
        data.append((value & 127) | 128)
        value >>= 7
    data.append(value)
    return bytes(data)


def sized(data):
    return uleb(len(data)) + data


def section(kind, entries):
    return bytes([kind]) + sized(uleb(len(entries)) + b"".join(entries))


def callback_module(counts):
    """Import JS dispatchers and export typed WASM functions for Table.set."""
    codes = dict(i=127, j=126, f=125, d=124, e=111)
    types, imports, functions, exports, bodies = [], [], [], [], []
    total = sum(counts.values())
    for type_index, (sig, count) in enumerate(counts.items()):
        result = b"" if sig[0] == "v" else bytes([codes[sig[0]]])
        args = bytes(codes[c] for c in sig[1:])
        types.append(b"\x60" + sized(args) + sized(result))
        for slot in range(count):
            index = len(imports)
            name = sized(f"{sig}_{slot}".encode())
            imports.append(sized(b"e") + name + b"\0" + uleb(type_index))
            functions.append(uleb(type_index))
            exports.append(name + b"\0" + uleb(total + index))
            params = b"".join(b"\x20" + uleb(i) for i in range(len(args)))
            bodies.append(sized(b"\0" + params + b"\x10" + uleb(index) + b"\x0b"))
    return (b"\0asm\x01\0\0\0" + section(1, types) + section(2, imports)
            + section(3, functions) + section(7, exports) + section(10, bodies))


def prepare(glue, engine, change):
    source = glue.read_text(encoding="utf8")
    # Emscripten uses grow(1)'s return value as the next Table.set index.
    # Track both individual callback slots and entire side-module ranges.
    table = re.search(r'var wasmTable=new WebAssembly\.Table\(\{initial:(\d+),element:"anyfunc"\}\);', source)
    if not table:
        raise ValueError("Cannot identify the initial function table size")
    change(glue, table[0], table[0] + """
var wxTableSize=""" + table[1] + """;
var wxFirstGrow=true;
function wxReserveSlots(count) {
  const base=wxTableSize;
  const old=wasmTable.grow(count);
  const end=base+count;
  const actual=wasmTable.length;
  if(wxFirstGrow || count>1) {
    console.log('DLINK_WX_TABLE_V2 base='+base+' count='+count+' grow='+old+' length='+actual);
    wxFirstGrow=false;
  }
  if(old===-1 || (Number.isInteger(actual) && actual!==end)) {
    throw Error('DLINK_TABLE_SIZE expected='+end+' actual='+actual+' grow='+old);
  }
  wxTableSize=end;
  return base;
}
""")
    change(glue, 'return wasmTable["grow"](1)', 'return wxReserveSlots(1)')
    change(glue, "updateTableMap(0,wasmTable.length)", "updateTableMap(0,wxTableSize)")
    change(glue, "metadata.tableSize?wasmTable.length:0", "metadata.tableSize?wxTableSize:0")
    change(glue, "wasmTable.grow(metadata.tableSize)", "wxReserveSlots(metadata.tableSize)")
    signatures = re.findall(r'\.sig="([ipjfdve]+)"', source)
    counts = Counter(sig.replace("p", "i") for sig in signatures)
    if not counts:
        raise ValueError("No Emscripten callback signatures found")
    # Reserve slots for callbacks registered later by the runtime.
    counts = {sig: n + 4 for sig, n in sorted(counts.items())}
    (engine / "callbacks.wasm").write_bytes(callback_module(counts))
    change(glue, "var Module=moduleArg;", """var Module=moduleArg;
const dlinkApi=WXWebAssembly;
const callbackCounts=""" + json.dumps(counts) + """;
const callbackImports=Object.create(null), callbacks=Object.create(null), used=Object.create(null);
for (const sig of Object.keys(callbackCounts)) {
  used[sig]=0;
  for (let i=0;i<callbackCounts[sig];i++) {
    const key=sig+'_'+i;
    callbackImports[key]=(...args)=>callbacks[key](...args);
  }
}
console.log('DLINK_WX_INSTANTIATE_ONLY v2 table='+typeof dlinkApi.Table+' global='+typeof dlinkApi.Global);
const callbackResult=await dlinkApi.instantiate('engine/callbacks.wasm',{e:callbackImports});
const callbackExports=(callbackResult.instance||callbackResult).exports;
console.log('DLINK_CALLBACKS_READY');
""")
    start = source.index("var convertJsFunctionToWasm=(func,sig)=>{")
    end = source.index("return wrappedFunc};", start) + len("return wrappedFunc};")
    change(glue, source[start:end], """var convertJsFunctionToWasm=(func,sig)=>{
  const type=sig.replace(/p/g,'i');
  const key=type+'_'+used[type]++;
  if(!callbackExports[key])throw Error('Missing WASM callback slot '+key);
  callbacks[key]=func;
  return callbackExports[key];
};""")
    # With this loader the side modules are always async and metadata is bytes.
    # Some iOS implementations do not expose a Module constructor either.
    text = glue.read_text(encoding="utf8").replace(
        "binary instanceof WebAssembly.Module",
        "(typeof WebAssembly.Module==='function' && binary instanceof WebAssembly.Module)",
    )
    glue.write_text(text, encoding="utf8", newline="\n")
