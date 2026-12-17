"""Generate an isolated Douyin or WeChat smoke test for the experimental dlink template.

Run from the project root. Supply a clean stock target platform export as the loader
scaffold, the official Spine 4.3 extension ZIP and its runtime license.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import zipfile

repo = Path(__file__).resolve().parent.parent
fixture = repo / "test/dlink"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--godot", required=True)
parser.add_argument("--platform", choices=("douyin", "wechat"), default="douyin")
parser.add_argument("--esbuild", default=os.getenv("ESBUILD") or shutil.which("esbuild"),
                    help="esbuild executable for WeChat preview (tested with 0.25.12)")
parser.add_argument("--base", type=Path, required=True)
parser.add_argument("--extension", type=Path, required=True)
parser.add_argument("--license", type=Path, required=True)
parser.add_argument("--work", type=Path, default=repo / "build/spine-check/dlink")
parser.add_argument("--template", type=Path, default=repo / "dist/experimental/godot_minigame_4.7.2-stable_dlink_experimental.zip")
args = parser.parse_args()
if args.platform == "wechat" and not args.esbuild:
    parser.error("WeChat preview requires --esbuild or ESBUILD. See test/dlink/README.md")
root = args.work.resolve()
stage = root / "stage"
base = args.base.resolve()
out = root / args.platform
if f'requirePlatform("{args.platform}"' not in (base / "game.js").read_text(encoding="utf8"):
    raise ValueError("Use a clean --base export matching --platform")
lib = "libspine_godot.web.template_release.wasm32.nothreads.wasm"
project = root / "project"
spine = project / "bin/web" / lib
if base == out or base in out.parents or out in base.parents:
    raise ValueError("The source export and the experiment must be separate directories.")
if hashlib.sha256(args.extension.read_bytes()).hexdigest() != "64a69a70f57a088fcaac0504890eb3821d3472c805f8ccb7ca9101907b0789ae":
    raise ValueError("Expected official Spine 4.3 GDExtension ZIP for Godot 4.7.2")
stage.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(args.template) as archive:
    names = ["godot.js", "godot.wasm.br", "godot.side.wasm.br"]
    version, commit, digest = archive.read("version.txt").decode().split()
    if version != "4.7.2.stable" or commit != "ed1daf0bf001b61586d9930840f2f1394092c079":
        raise ValueError("The probe requires the Godot 4.7.2 dlink build")
    if hashlib.sha256(b"".join(archive.read(name) for name in names)).hexdigest() != digest:
        raise ValueError("Dlink template checksum mismatch")
    archive.extractall(stage, members=names)
subprocess.run(["node", "-e", """
const fs = require("node:fs"), z = require("node:zlib");
for (const name of ["godot.wasm", "godot.side.wasm"]) {
  fs.writeFileSync(name, z.brotliDecompressSync(fs.readFileSync(name + ".br")));
}
"""], cwd=stage, check=True)
project.mkdir(parents=True, exist_ok=True)
for name in ["project.godot", "main.tscn", "probe.gd", "spineboy-data-res.tres"]:
    shutil.copyfile(fixture / name, project / name)
shutil.copytree(fixture / "spineboy", project / "assets/spineboy", dirs_exist_ok=True)
preset = (repo / "test/fixtures/web_export_presets.cfg").read_text(encoding="utf8")
if 'name="MiniGame"' not in preset:
    raise ValueError("Web export preset fixture changed")
(project / "export_presets.cfg").write_text(
    preset.replace('name="MiniGame"', 'name="Dlink"', 1), encoding="utf8", newline="\n"
)
shutil.copyfile(repo / "addons/godot-minigame/runtime/MiniGameSDK.gd", project / "MiniGameSDK.gd")
with (project / "project.godot").open("a", encoding="utf8") as config:
    config.write('\n[autoload]\nMiniGameSDK="*res://MiniGameSDK.gd"\n')
with zipfile.ZipFile(args.extension) as ext:
    ext.extractall(project, members=[n for n in ext.namelist() if n.startswith("bin/")])
for action in [["--import"], ["--export-pack", "Dlink", str(root / "probe.pck")]]:
    subprocess.run([args.godot, "--headless", "--path", str(project), *action], check=True)


def change(file, old, new):
    src = file.read_text(encoding="utf8")
    if src.count(old) != 1:
        raise ValueError((file, old))
    file.write_text(src.replace(old,new),encoding="utf8",newline="\n")


def header(file):
    # Emscripten reads only the first custom section before instantiation.
    # Native TTWebAssembly accepts package paths and lacks Module.customSections.
    with file.open("rb") as f:
        if f.read(9) != b"\0asm\x01\0\0\0\0":
            raise ValueError(f"Invalid dlink header in {file}")
        size = 0
        for shift in range(0,35,7):
            b = f.read(1)[0]
            size |= (b & 127) << shift
            if b < 128:
                break
        else:
            raise ValueError(f"Invalid custom section length in {file}")
        n = f.tell() + size
        if f.read(9) != b"\x08dylink.0":
            raise ValueError(f"Missing dylink.0 section in {file}")
        f.seek(0)
        return list(f.read(n))


assets = {lib: header(spine), "godot.side.wasm": header(stage / "godot.side.wasm")}
if assets[lib] == assets["godot.side.wasm"]:
    raise ValueError("Ambiguous module metadata")
out.mkdir(exist_ok=True)
local_config = out / "project.config.json"
local_appid = json.loads(local_config.read_text(encoding="utf-8-sig")).get("appid", "") if local_config.exists() else ""
shutil.copyfile(args.license, out / "SPINE_LICENSE.txt")
shutil.copyfile(repo / "addons/godot-minigame/GODOT_COPYRIGHT.txt", out / "GODOT_COPYRIGHT.txt")
for name in ["engine","images","js","audio","subpacks"]:
    if (base/name).exists():
        shutil.copytree(base/name,out/name,dirs_exist_ok=True)
for name in ["adapter.js","fetch.js","project.config.json","game.json"]:
    shutil.copyfile(base/name,out/name)
shutil.copyfile(root/"probe.pck",out/"engine/godot.bin")
for name in ["godot.wasm.br","godot.side.wasm.br"]:
    shutil.copyfile(stage/name,out/"engine"/name)
subprocess.run(["node","-e","""
const z=require('node:zlib'), fs=require('node:fs');
const b=fs.readFileSync(process.argv[1]);
const c=z.brotliCompressSync(b);
if (!z.brotliDecompressSync(c).equals(b)) throw Error('Spine file changed');
fs.writeFileSync(process.argv[2],c);
""",str(spine),str(out/"engine"/(lib+".br"))],check=True)
shutil.copyfile(stage/"godot.js",out/"js/libs/godot.js")
subprocess.run([args.godot,"--headless","--path",str(repo),"--script",str(fixture/"patch.gd"),"--",str(out/"js/libs/godot.js"),args.platform],check=True)
cfg = json.loads((out/"project.config.json").read_text(encoding="utf8"))
cfg["appid"] = ""
if args.platform == "wechat":
    cfg["appid"] = local_appid
cfg["projectname"]="DlinkSpineProbe"
cfg["setting"]["minified"]=False
(out/"project.config.json").write_text(json.dumps(cfg),encoding="utf8")
(out/"js/dlink.js").write_text("const headers = "+json.dumps(assets)+";\n"+"""
export function getHeader(url) {
  const key = url.split('/').pop();
  const bytes = headers[key];
  if (!bytes) return new ArrayBuffer(0);
  console.log("DLINK_DATA " + key);
  return new Uint8Array(bytes).buffer;
}
export function modulePath(source) {
  if (!source || !source.byteLength) return null;
  const b = source instanceof Uint8Array ? source : new Uint8Array(source);
  for (const name of Object.keys(headers)) {
    const h = headers[name];
    if (b.length === h.length && h.every((x,i)=>x===b[i])) return 'engine/'+ name +'.br';
  }
  throw Error('Unknown WASM payload');
}
""", encoding="utf8")
change(out/"js/libs/godot.js","getDylinkMetadata(module)",
       "getDylinkMetadata(new Uint8Array("+json.dumps(header(stage/"godot.wasm"))+"))")
# Emscripten normally compiles JS function table adapters from byte arrays at
# runtime. TTWebAssembly only accepts modules compiled from a packaged path.
glue = out/"js/libs/godot.js"
if args.platform == "wechat":
    # WXWebAssembly can throw a TypeError from another JS realm.
    change(glue, "if(!(err instanceof TypeError)){throw err}var wrapped=convertJsFunctionToWasm(func,sig);",
           "if(!(err instanceof TypeError)&&err.name!=='TypeError'){throw err}var wrapped=convertJsFunctionToWasm(func,sig);")
    import wechat_dlink
    wechat_dlink.prepare(glue, out / "engine", change)
else:
    sigs = sorted({sig.replace("p","i") for sig in re.findall(r'\.sig="([ipjfdve]+)"',glue.read_text(encoding="utf8"))})
    types = dict(i=127, j=126, f=125, d=124, e=111)
    for sig in sigs:
        returns = [] if sig[0]=="v" else [types[sig[0]]]
        block = [1,96,len(sig)-1,*(types[s] for s in sig[1:]),len(returns),*returns]
        data = bytes([0,97,115,109,1,0,0,0,1,len(block),*block,2,7,1,1,101,1,102,0,0,7,5,1,1,102,0,0])
        (out/"engine"/("wrap_"+sig+".wasm")).write_bytes(data)
    change(glue, "var module=new WebAssembly.Module(bytes);var instance=new WebAssembly.Instance(module,{e:{f:func}});",
           """var module=GameGlobal.__dlinkWrappers[sig.replace(/p/g,'i')];if(!module)throw Error('Missing wrapper '+sig);var instance=new WebAssembly.Instance(module,{e:{f:func}});""")
    change(glue, "var Module=moduleArg;", """var Module=moduleArg;
    GameGlobal.__dlinkWrappers=Object.create(null);
    const dlinkApi=TTWebAssembly;
    console.log("DLINK_API compile="+typeof dlinkApi.compile+" table="+typeof dlinkApi.Table+" global="+typeof dlinkApi.Global);
    await Promise.all("""+json.dumps(sigs)+""".map(async function(sig){
      GameGlobal.__dlinkWrappers[sig]=await dlinkApi.compile('engine/wrap_'+sig+'.wasm');
    }));
    console.log('DLINK_WRAPPERS_READY');""")
if args.platform == "wechat":
    # The preview parser sees the oversized glue without the IDE's ES transforms.
    # Lower syntax after applying all Emscripten patches, preserving exported names.
    result = subprocess.run(
        [args.esbuild, "--target=es2017", "--minify-whitespace", "--legal-comments=inline"],
        input=glue.read_bytes(), stdout=subprocess.PIPE, check=True,
    )
    subprocess.run(["node", "--check"], input=result.stdout, check=True)
    glue.write_bytes(result.stdout)
change(out/"adapter.js","return _tryLoad(native, _wasmCandidates, imports, 0);","""const side = modulePath(source);
      if (side) {
        console.log('DLINK_INSTANTIATE ' + side);
        return _orig.call(native, side, imports).then(result=>{
          console.log('DLINK_INSTANCE ' + side);
          return result;
        }).catch(e=>{ console.error('DLINK_LINK_ERROR ' + side + ' ' + String(e)); throw e; });
      }
      return _tryLoad(native, _wasmCandidates, imports, 0);""")
for name, symbol in [("adapter.js","modulePath"),("fetch.js","getHeader")]:
    file = out / name
    file.write_text('import { '+symbol+' } from "./js/dlink";\n'+file.read_text(encoding="utf8"),encoding="utf8")
change(out/"fetch.js","new Response(new ArrayBuffer(0), { status: 200", "new Response(getHeader(url), { status: 200")
change(out/"js/loader.js","const engineConfig = {","const engineConfig = {\n        gdextensionLibs: ["+json.dumps(lib)+"],")
change(out/"js/loader.js","await engine.start();","console.log('DLINK_INIT_OK');\n      await engine.start();")
if args.platform == "wechat":
    shutil.copyfile(base / "game.js", out / "android_start.js")
    shutil.copyfile(fixture / "android_gate.js", out / "game.js")
else:
    shutil.copyfile(base/"game.js",out/"game.js")
print("Created",out)
