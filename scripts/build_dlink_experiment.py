"""Isolated Web dlink build. Never replace the normal or static Spine templates."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import zipfile

import build_minigame_release as release


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--emsdk", required=True, type=Path)
    parser.add_argument("--jobs", type=int, default=5)
    parser.add_argument("--work", type=Path, default=release.ROOT / "build/spine-check/dlink")
    args = parser.parse_args()
    work = args.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    sdk = args.emsdk.resolve()
    profile = release.load_profile()
    version = "4.7.2.stable"
    commit = profile["versions"][version]["commit"]
    source = work / f"godot-{commit}"
    if not (source / "SConstruct").exists():
        source = release.download_godot_source(commit, work)
    release.patch_longjmp(source)
    env = os.environ.copy()
    env.update(EMSDK=str(sdk), EM_CONFIG=str(sdk / ".emscripten"))
    env["PATH"] = os.pathsep.join([str(sdk), str(sdk / "upstream/emscripten"),
                                 str(sdk / "upstream/bin"), env["PATH"]])
    flags = release.scons_build_flags(profile)
    cmd = ["scons", f"-j{args.jobs}", *flags]
    print("Running:", *cmd, flush=True)
    subprocess.run(cmd, cwd=source, env=env, check=True)
    archives = list((source / "bin").glob("godot.web.template_release.wasm32*.zip"))
    if len(archives) != 1:
        raise RuntimeError(f"Expected one archive, found {archives}")
    stage = work / "stage"
    stage.mkdir(exist_ok=True)
    with zipfile.ZipFile(archives[0]) as z:
        for name in ["godot.js", "godot.wasm", "godot.side.wasm"]:
            (stage / name).write_bytes(z.read(name))
    wasm_opt = sdk / "upstream/bin" / ("wasm-opt.exe" if os.name == "nt" else "wasm-opt")
    optimize_flags = release.wasm_opt_flags(version)
    for name in ["godot.wasm", "godot.side.wasm"]:
        subprocess.run(
            [str(wasm_opt), str(stage / name), *optimize_flags],
            env=env,
            check=True,
        )
    subprocess.run(["node", "--check", str(stage / "godot.js")], check=True)
    subprocess.run(["node", "-e", """
const fs = require('fs'), z = require('zlib');
for (const file of ['godot.wasm','godot.side.wasm']) {
  const data = fs.readFileSync(file);
  new WebAssembly.Module(data);
  fs.writeFileSync(file + '.br', z.brotliCompressSync(data));
}
"""], cwd=stage, check=True)
    names = ["godot.js", "godot.wasm.br", "godot.side.wasm.br"]
    digest = hashlib.sha256(b"".join((stage / name).read_bytes() for name in names)).hexdigest()
    (stage / "version.txt").write_bytes(f"{version} {commit} {digest}\n".encode())
    out = release.ROOT / "dist/experimental"
    out.mkdir(parents=True, exist_ok=True)
    target = out / "godot_minigame_4.7.2-stable_dlink_experimental.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
        for name in [*names, "version.txt"]:
            z.write(stage / name, name)
    print("Built", target)


if __name__ == "__main__":
    main()
