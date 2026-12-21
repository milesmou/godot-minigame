"""Build and export the lightweight GDExtension dynamic-linking test project.

Compiles `test/dlink/extension/dlink_probe.c` into a minimal WebAssembly side
module (`libdlink_probe.web.template_release.wasm32.nothreads.wasm`), exports
the standalone probe project through the official `godot-minigame` Exporter
using a four-file dlink engine template (the exporter natively discovers the
project's `.gdextension`, extracts its `dylink.0` header, packages the library
into `engine/`, and registers `__godotDlink.gdextensionLibs`).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile


REPO_ROOT = Path(__file__).resolve().parent.parent.parent
FIXTURE_DIR = Path(__file__).resolve().parent
EXTENSION_SOURCE = FIXTURE_DIR / "extension" / "dlink_probe.c"
EXTENSION_LIB_NAME = "libdlink_probe.web.template_release.wasm32.nothreads.wasm"
EXTENSION_ENTRY_SYMBOL = "dlink_probe_library_init"


def find_emcc(emsdk: Path | None) -> Path:
    candidates: list[Path] = []
    if emsdk is not None:
        base = emsdk.resolve()
        if os.name == "nt":
            candidates.extend([
                base / "upstream" / "emscripten" / "emcc.bat",
                base / "upstream" / "emscripten" / "emcc.py",
                base / "emcc.bat",
            ])
        else:
            candidates.extend([
                base / "upstream" / "emscripten" / "emcc",
                base / "emcc",
            ])
    which = shutil.which("emcc")
    if which:
        candidates.append(Path(which))
    local_emsdk = REPO_ROOT / "build" / "spine-check" / "emsdk"
    if local_emsdk.exists():
        if os.name == "nt":
            candidates.append(local_emsdk / "upstream" / "emscripten" / "emcc.bat")
        else:
            candidates.append(local_emsdk / "upstream" / "emscripten" / "emcc")
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    raise FileNotFoundError(
        "Could not locate emcc. Pass --emsdk <path-to-emsdk> or add emcc to PATH."
    )


def find_godot(explicit: str | None) -> str:
    if explicit:
        return explicit
    for candidate in [
        REPO_ROOT / "build" / "spine-check" / "editor" / "Godot_v4.7.2-stable_win64_console.exe",
        REPO_ROOT / "build" / "spine-check" / "editor" / "Godot_v4.7.2-stable_win64.exe",
    ]:
        if candidate.is_file():
            return str(candidate)
    which = shutil.which("godot")
    if which:
        return which
    raise FileNotFoundError(
        "Could not locate Godot executable. Pass --godot <path-to-godot>."
    )


def build_extension_wasm(emcc: Path, emsdk: Path | None, output_wasm: Path) -> None:
    output_wasm.parent.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    if emsdk is not None:
        sdk = emsdk.resolve()
        env["EMSDK"] = str(sdk)
        if (sdk / ".emscripten").is_file():
            env["EM_CONFIG"] = str(sdk / ".emscripten")
        env["PATH"] = os.pathsep.join([
            str(sdk),
            str(sdk / "upstream" / "emscripten"),
            str(sdk / "upstream" / "bin"),
            env.get("PATH", ""),
        ])
    elif (emcc.parent.parent.parent / ".emscripten").is_file():
        sdk = emcc.parent.parent.parent
        env["EMSDK"] = str(sdk)
        env["EM_CONFIG"] = str(sdk / ".emscripten")

    cmd = [
        str(emcc),
        str(EXTENSION_SOURCE),
        "-O2",
        "-sSIDE_MODULE=2",
        "-sSUPPORT_LONGJMP=emscripten",
        "-fno-exceptions",
        "-mno-simd128",
        f"-sEXPORTED_FUNCTIONS=['_{EXTENSION_ENTRY_SYMBOL}']",
        "-o",
        str(output_wasm),
    ]
    print("Compiling GDExtension:", " ".join(cmd), flush=True)
    subprocess.run(cmd, env=env, check=True)

    verify_js = (
        "const fs = require('node:fs');"
        "const bytes = fs.readFileSync(process.argv[1]);"
        "const mod = new WebAssembly.Module(bytes);"
        "const dylink = WebAssembly.Module.customSections(mod, 'dylink.0');"
        "if (dylink.length === 0) throw new Error('Compiled extension missing dylink.0 section');"
        "const exports = new Set(WebAssembly.Module.exports(mod).map(e => e.name));"
        f"if (!exports.has({json.dumps(EXTENSION_ENTRY_SYMBOL)})) "
        f"throw new Error('Compiled extension missing export {EXTENSION_ENTRY_SYMBOL}');"
        "console.log('Extension verified:', bytes.length, 'bytes, exports:', [...exports].join(', '));"
    )
    subprocess.run(["node", "-e", verify_js, str(output_wasm)], check=True)


def prepare_template_dir(template_path: Path, work_dir: Path, emsdk_version: str) -> Path:
    """Ensure the template is in the current template.json + __godotDlink 4-file layout."""
    resolved = template_path.resolve()
    if resolved.is_dir():
        if (resolved / "template.json").is_file():
            return resolved
        raise ValueError(f"Template directory is missing template.json: {resolved}")

    if not resolved.is_file():
        raise FileNotFoundError(f"Template archive not found: {resolved}")

    with zipfile.ZipFile(resolved) as archive:
        names = set(archive.namelist())
        if "template.json" in names:
            return resolved

        if "version.txt" not in names or "godot.side.wasm.br" not in names:
            raise ValueError(
                f"Template ZIP must contain template.json (or legacy 4-file dlink version.txt): {resolved}"
            )

        version, commit, digest = archive.read("version.txt").decode("utf-8").split()
        stage = work_dir / "dlink-template"
        if stage.exists():
            shutil.rmtree(stage)
        stage.mkdir(parents=True, exist_ok=True)
        bundle_members = ["godot.js", "godot.wasm.br", "godot.side.wasm.br"]
        if hashlib.sha256(b"".join(archive.read(name) for name in bundle_members)).hexdigest() != digest:
            raise ValueError(f"Legacy dlink template checksum mismatch: {resolved}")
        archive.extractall(stage, members=bundle_members)

    subprocess.run(
        [
            "node",
            "-e",
            (
                "const fs = require('node:fs'), z = require('node:zlib');"
                "for (const name of ['godot.wasm', 'godot.side.wasm']) {"
                "  fs.writeFileSync(name, z.brotliDecompressSync(fs.readFileSync(name + '.br')));"
                "}"
            ),
        ],
        cwd=stage,
        check=True,
    )
    subprocess.run(
        ["node", str(REPO_ROOT / "scripts" / "package_minigame.cjs"), str(stage)],
        cwd=REPO_ROOT,
        check=True,
    )
    for raw_wasm in ["godot.wasm", "godot.side.wasm"]:
        (stage / raw_wasm).unlink(missing_ok=True)

    subprocess.run(
        [
            "node",
            str(REPO_ROOT / "addons" / "godot-minigame" / "editor" / "build_tools" / "template_manifest.cjs"),
            "write",
            str(stage),
            version,
            commit,
            emsdk_version,
            "dlink",
            "0",
        ],
        cwd=REPO_ROOT,
        check=True,
    )
    return stage


def stage_and_export_pck(
    godot_bin: str,
    extension_wasm: Path,
    work_dir: Path,
    compress_extension: bool = True,
) -> tuple[Path, Path]:
    project_dir = work_dir / "project"
    if project_dir.exists():
        shutil.rmtree(project_dir)
    project_dir.mkdir(parents=True, exist_ok=True)

    for rel in ["project.godot", "main.tscn", "probe.gd"]:
        shutil.copyfile(FIXTURE_DIR / rel, project_dir / rel)

    ext_dir = project_dir / "bin" / "web"
    ext_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(
        FIXTURE_DIR / "bin" / "dlink_probe.gdextension",
        project_dir / "bin" / "dlink_probe.gdextension",
    )
    project_wasm = ext_dir / EXTENSION_LIB_NAME
    shutil.copyfile(extension_wasm, project_wasm)
    if compress_extension:
        # Optional sibling .br: exporter.gd automatically prefers .wasm.br when present.
        subprocess.run(
            [
                "node",
                "-e",
                (
                    "const fs = require('node:fs'), z = require('node:zlib');"
                    "fs.writeFileSync(process.argv[2], z.brotliCompressSync(fs.readFileSync(process.argv[1]), {"
                    "  params: { [z.constants.BROTLI_PARAM_QUALITY]: 11 },"
                    "}));"
                ),
                str(project_wasm),
                str(project_wasm) + ".br",
            ],
            check=True,
        )

    shutil.copyfile(
        REPO_ROOT / "addons" / "godot-minigame" / "runtime" / "MiniGameSDK.gd",
        project_dir / "MiniGameSDK.gd",
    )

    font_src = REPO_ROOT / "addons" / "godot-minigame" / "editor" / "fonts" / "MiniGameSans.ttf"
    ofl_src = REPO_ROOT / "addons" / "godot-minigame" / "editor" / "fonts" / "OFL.txt"
    (project_dir / "fonts").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(font_src, project_dir / "fonts" / "MiniGameSans.ttf")
    shutil.copyfile(ofl_src, project_dir / "fonts" / "OFL.txt")

    with (project_dir / "project.godot").open("a", encoding="utf-8", newline="\n") as cfg:
        cfg.write('\n[autoload]\nMiniGameSDK="*res://MiniGameSDK.gd"\n')
        cfg.write('\n[gui]\ntheme/custom_font="res://fonts/MiniGameSans.ttf"\n')

    shutil.copyfile(FIXTURE_DIR / "export_presets.cfg", project_dir / "export_presets.cfg")

    pck_path = work_dir / "probe.pck"
    pck_path.unlink(missing_ok=True)
    for action in [
        ["--import", "--quit"],
        ["--export-pack", "Dlink", str(pck_path)],
    ]:
        subprocess.run([godot_bin, "--headless", "--path", str(project_dir), *action], check=True)

    if not pck_path.is_file() or pck_path.stat().st_size < 64:
        raise RuntimeError(f"Failed to export probe PCK: {pck_path}")
    return project_dir, pck_path


def lower_godot_js_if_requested(output_dir: Path, esbuild_bin: str | None) -> None:
    if not esbuild_bin:
        return
    godot_js_path = output_dir / "js" / "libs" / "godot.js"
    print(f"Lowering godot.js to ES2017 via {esbuild_bin} ...", flush=True)
    res = subprocess.run(
        [esbuild_bin, "--target=es2017", "--minify-whitespace", "--legal-comments=inline"],
        input=godot_js_path.read_bytes(),
        stdout=subprocess.PIPE,
        check=True,
    )
    godot_js_path.write_bytes(res.stdout)
    subprocess.run(["node", "--check", str(godot_js_path)], check=True)

    manifest_path = output_dir / ".godot-mini-game-export.json"
    if manifest_path.is_file():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest.setdefault("output_artifacts", {})["js/libs/godot.js"] = {
            "size": len(res.stdout),
            "sha256": hashlib.sha256(res.stdout).hexdigest(),
        }
        manifest_path.write_text(
            json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
            newline="\n",
        )


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--platform",
        choices=("douyin", "wechat", "tiktok"),
        default="douyin",
        help="Target mini-game platform (default: douyin)",
    )
    parser.add_argument(
        "--appid",
        default="",
        help="AppID (WeChat/Douyin) or Client Key (required for TikTok)",
    )
    parser.add_argument(
        "--orientation",
        choices=("portrait", "landscape"),
        default="portrait",
        help="Screen orientation (default: portrait)",
    )
    parser.add_argument("--godot", default=None, help="Path to Godot editor matching the dlink template")
    parser.add_argument("--emsdk", type=Path, default=None, help="Path to Emscripten SDK root")
    parser.add_argument("--emsdk-version", default="4.0.11", help="Emscripten version recorded for legacy templates")
    parser.add_argument(
        "--template",
        type=Path,
        default=REPO_ROOT / "dist" / "experimental" / "godot_minigame_4.7.2-stable_dlink_experimental.zip",
        help="4-file dlink engine template directory or ZIP",
    )
    parser.add_argument(
        "--work",
        type=Path,
        default=REPO_ROOT / "build" / "dlink-test",
        help="Working directory for intermediate artifacts (default: build/dlink-test)",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=None,
        help="Exported mini-game output directory (default: <work>/<platform>)",
    )
    parser.add_argument(
        "--no-brotli-extension",
        action="store_true",
        help="Package the GDExtension as plain .wasm instead of pre-compressing a sibling .wasm.br",
    )
    parser.add_argument(
        "--esbuild",
        default=os.getenv("ESBUILD") or shutil.which("esbuild"),
        help="Optional esbuild executable to lower godot.js to ES2017 for WeChat DevTools preview",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    appid = args.appid
    if args.platform == "tiktok" and not appid.strip():
        appid = "dlink-test-client-key"

    work_dir = args.work.resolve()
    work_dir.mkdir(parents=True, exist_ok=True)
    output_dir = args.out.resolve() if args.out else (work_dir / args.platform)

    godot_bin = find_godot(args.godot)
    emcc = find_emcc(args.emsdk)

    extension_wasm = work_dir / "extension" / EXTENSION_LIB_NAME
    build_extension_wasm(emcc, args.emsdk, extension_wasm)

    template_for_export = prepare_template_dir(args.template, work_dir, args.emsdk_version)
    project_dir, pck_path = stage_and_export_pck(
        godot_bin,
        extension_wasm,
        work_dir,
        compress_extension=not args.no_brotli_extension,
    )

    export_cmd = [
        godot_bin,
        "--headless",
        "--path",
        str(REPO_ROOT),
        "--script",
        "res://test/dlink/export_dlink.gd",
        "--",
        args.platform,
        appid,
        args.orientation,
        str(output_dir),
        str(pck_path),
        str(template_for_export),
        str(project_dir),
    ]
    print("Exporting mini-game via official Exporter:", " ".join(export_cmd), flush=True)
    subprocess.run(export_cmd, cwd=REPO_ROOT, check=True)

    subprocess.run(["node", "--check", str(output_dir / "js" / "libs" / "godot.js")], check=True)
    if args.platform == "wechat":
        lower_godot_js_if_requested(output_dir, args.esbuild)

    print("\nDynamic-link test mini-game exported to:", output_dir)
    print(f"  Offline verify: node test/dlink/verify_dlink_runtime.mjs \"{output_dir}\"")
    print(f"  Void-grow test: node test/dlink/verify_dlink_runtime.mjs \"{output_dir}\" --void-grow")
    return 0


if __name__ == "__main__":
    sys.exit(main())
