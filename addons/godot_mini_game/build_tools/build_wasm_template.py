"""Build and verify a mini-game Web template with native Windows tools."""

import base64
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
import tarfile
import tempfile
from urllib.request import urlopen
import zipfile
import zlib


TOOLS = Path(__file__).resolve().parent
EMSDK_COMMIT = "127ce42cd5f0aabe2d9b5d636041ccef7c66d165"
WABT_URL = "https://registry.npmjs.org/wabt/-/wabt-1.0.37.tgz"
WABT_SHA512 = "2B/TH4ppwtlkUosLtuIimKsTVnqM8aoXxYHnu/WOxiSqa+CGoZXmG+pQyfDQjEKIAc7GqFlJsuCKuK8rIPL1sg=="
FEATURES = {
    "disable_3d", "disable_advanced_gui", "disable_physics_2d", "disable_physics_3d",
    "disable_navigation_2d", "disable_navigation_3d", "disable_xr",
}
REQUIRED_MODULES = {"gdscript", "text_server_fb", "freetype", "regex", "webxr", "webrtc", "openxr"}


def download(url, destination):
    print(f"Downloading {url}")
    curl = shutil.which("curl.exe")
    if curl:
        subprocess.run([
            curl, "--fail", "--location", "--silent", "--show-error",
            "--connect-timeout", "20", "--max-time", "900", "--retry", "2",
            "--retry-max-time", "930", "--output", destination, url,
        ], check=True)
        return
    with urlopen(url, timeout=90) as response, destination.open("wb") as file:
        shutil.copyfileobj(response, file)


def cached_source(cache, name, repository, commit):
    destination = cache / name
    if not destination.is_dir():
        with tempfile.TemporaryDirectory(dir=cache) as work:
            folder = Path(work)
            archive = folder / "source.zip"
            download(f"https://codeload.github.com/{repository}/zip/{commit}", archive)
            with zipfile.ZipFile(archive) as source:
                source.extractall(folder)
            (folder / f"{repository.split('/')[-1]}-{commit}").rename(destination)
    return destination


def validator(cache):
    destination = cache / "wasm-validate-1.0.37.cjs"
    if not destination.is_file():
        with tempfile.TemporaryDirectory(dir=cache) as work:
            archive = Path(work) / "wabt.tgz"
            download(WABT_URL, archive)
            digest = hashlib.sha512(archive.read_bytes()).digest()
            if base64.b64encode(digest).decode() != WABT_SHA512:
                raise ValueError("WABT download did not match its SHA-512 checksum")
            with tarfile.open(archive) as package:
                with package.extractfile("package/bin/wasm-validate") as script:
                    unpacked = Path(work) / destination.name
                    unpacked.write_bytes(script.read())
            unpacked.rename(destination)
    return destination


def module_flags(source, options):
    flags = []
    sconstruct = (source / "SConstruct").read_text(encoding="utf-8")
    for option in options:
        if option in FEATURES and f'BoolVariable("{option}"' in sconstruct:
            flags.append(f"{option}=yes")
        elif (re.fullmatch(r"[a-z][a-z0-9_]*", option) and option not in REQUIRED_MODULES
              and (source / "modules" / option / "config.py").is_file()):
            flags.append(f"module_{option}_enabled=no")
            if option == "text_server_adv":
                flags.append("module_text_server_fb_enabled=yes")
        else:
            raise ValueError(f"Unsupported optional module or feature: {option}")
    return flags


def sdk_environment(cache, version):
    sdk = cached_source(cache, "emsdk", "emscripten-core/emsdk", EMSDK_COMMIT)
    config = sdk / ".emscripten"
    os.environ["EM_CONFIG"] = str(config)
    env = os.environ.copy()
    manager = sdk / "emsdk.py"
    cmd = [sys.executable, manager]
    # Keep the SDK manager's version resolution and installation, but use the
    # Windows HTTP client with bounded network retries for its large downloads.
    install = """
from pathlib import Path
import runpy
import socket
import sys

socket.setdefaulttimeout(90)
manager = runpy.run_path(sys.argv[1])["main"]
download = runpy.run_path(sys.argv[3])["download"]
manager.__globals__["download_with_urllib"] = lambda url, filename: download(url, Path(filename))
sys.exit(manager(["install", sys.argv[2]]))
"""
    subprocess.run([sys.executable, "-c", install, manager, version, __file__], cwd=sdk, env=env, check=True)
    subprocess.run([*cmd, "activate", version], cwd=sdk, env=env, check=True)
    settings = runpy.run_path(str(config))
    node = settings["NODE_JS"]
    if isinstance(node, list):
        node = node[0]
    node = Path(node)
    env["EMSDK_NODE"] = str(node)
    env["PATH"] = os.pathsep.join(
        (str(Path(sys.executable).parent), str(settings["EMSCRIPTEN_ROOT"]),
         str(node.parent), env["PATH"])
    )
    return env, node


def compile_source(source, env, flags, compiler_cache):
    detect = source / "platform" / "web" / "detect.py"
    original = detect.read_bytes()
    desired = b"SUPPORT_LONGJMP='emscripten'"
    patched = original.replace(b"SUPPORT_LONGJMP='wasm'", desired)
    if desired not in patched:
        raise ValueError("Godot source has an unknown SUPPORT_LONGJMP configuration")
    detect.write_bytes(patched)
    try:
        jobs = os.cpu_count() or 1
        print(f"Compiling the Windows-hosted mini-game Web template with {jobs} jobs...")
        subprocess.run([
            sys.executable, "-c", "import SCons.Script; SCons.Script.main()",
            "platform=web", "target=template_release", "arch=wasm32", "optimize=size",
            "wasm_simd=no", "threads=no", "dlink_enabled=no", "javascript_eval=yes",
            "module_webrtc_enabled=no", "module_webxr_enabled=no", "module_openxr_enabled=no",
            "import_env_vars=EM_CONFIG,EMSDK_NODE",
            f"-j{jobs}", f"cache_path={compiler_cache}", "cache_limit=3", *flags,
        ], cwd=source, env=env, check=True)
    finally:
        detect.write_bytes(original)
    archives = list((source / "bin").glob("godot.web.template_release.wasm32*.zip"))
    if len(archives) != 1:
        raise ValueError(f"Expected one packaged Godot Web template, found {len(archives)}")
    return archives[0]


def package_template(cache, job, archive, source, node, tag, version, emsdk, editor, commit, options):
    contract = json.loads((TOOLS.parent / "engine" / "template.json").read_text(encoding="utf-8"))
    identity = {"version": version, "commit": commit}
    if editor != commit:
        identity["editorCommits"] = [editor]
    manifest = {
        "schema": contract["schema"], "godot": identity, "emscriptenVersion": emsdk,
        "profile": "2d_full", "target": "release", "revision": 2, "bridgeAbi": contract["bridgeAbi"],
        "features": {"simd": False, "threads": False, "wasmExceptions": False},
        "disabledModules": sorted(set(options) - FEATURES),
        "disabledFeatures": sorted(set(options) & FEATURES),
    }
    with tempfile.TemporaryDirectory(dir=cache) as work:
        folder = Path(work)
        with zipfile.ZipFile(archive) as web:
            web.extract("godot.js", folder)
            web.extract("godot.wasm", folder)
        engine = folder / "godot.js"
        wasm = folder / "godot.wasm"
        compressed = folder / "godot.wasm.br"
        print("Validating WebAssembly and compressing the template...")
        subprocess.run([node, "--check", engine], check=True)
        subprocess.run([node, validator(cache), "--disable-simd", wasm], check=True)
        subprocess.run([node, TOOLS / "verify_wasm_bridge.cjs", wasm, engine], check=True)
        subprocess.run([node, "-e", r"""
const fs = require("node:fs");
const zlib = require("node:zlib");
const [input, output] = process.argv.slice(1);
const wasm = fs.readFileSync(input);
const packed = zlib.brotliCompressSync(wasm, {
    params: {[zlib.constants.BROTLI_PARAM_QUALITY]: 11},
});
if (!zlib.brotliDecompressSync(packed).equals(wasm)) throw new Error("Brotli round trip failed");
fs.writeFileSync(output, packed);
""", wasm, compressed], check=True)
        artifacts = {file.name: file.read_bytes() for file in (engine, compressed)}
        manifest["artifacts"] = {
            name: {"sha256": hashlib.sha256(data).hexdigest()} for name, data in artifacts.items()
        }
        files = {
            **artifacts,
            "version.txt": f"{version}\n".encode(),
            "template.json": (json.dumps(manifest, indent=2) + "\n").encode(),
            "GODOT_COPYRIGHT.txt": (source / "COPYRIGHT.txt").read_bytes(),
        }
        name = f"godot_minigame_template_{tag}_emsdk-{emsdk}_2d-full_release_abi-{contract['bridgeAbi']}_r2.zip"
        bundle = job / name
        partial = job / f"{name}.partial"
        with zipfile.ZipFile(partial, "w") as output:
            for filename, data in files.items():
                entry = zipfile.ZipInfo(filename)
                entry.external_attr = 0o644 << 16
                output.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        partial.replace(bundle)
        print(f"Validated template bundle: {bundle}")
        return bundle


def bundle_cache_key(tag, emsdk, editor, commit, options):
    identity = [tag, emsdk, editor, commit, sorted(set(options))]
    digest = hashlib.sha256(json.dumps(identity).encode())
    for path in (Path(__file__), TOOLS / "verify_wasm_bridge.cjs", TOOLS.parent / "engine" / "template.json"):
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def restore_cached_bundle(cached, job):
    if not cached.is_file():
        return False
    try:
        with zipfile.ZipFile(cached) as bundle:
            if bundle.testzip() is not None:
                return False
        cached.touch()
        partial = job / "cached_template.partial"
        shutil.copyfile(cached, partial)
        partial.replace(job / "cached_template.zip")
    except (OSError, RuntimeError, zipfile.BadZipFile, zlib.error) as error:
        print(f"Could not reuse cached template bundle: {error}")
        return False
    print("Reusing validated template bundle for the same build options.")
    return True


def remember_bundle(bundle, cached):
    partial = cached.with_suffix(".partial")
    try:
        cached.parent.mkdir(exist_ok=True)
        shutil.copyfile(bundle, partial)
        partial.replace(cached)
        recent = sorted(cached.parent.glob("*.zip"), key=lambda path: path.stat().st_mtime, reverse=True)
        for old_bundle in recent[4:]:
            old_bundle.unlink()
    except OSError as error:
        print(f"Could not save template bundle to cache: {error}")


def main():
    cache, job, tag, emsdk, editor, commit, *options = sys.argv[1:]
    cache, job = Path(cache), Path(job)
    match = re.fullmatch(r"(\d+\.\d+)(\.\d+)?-([A-Za-z0-9]+)", tag)
    if not match or not all(re.fullmatch(r"[0-9a-f]{40}", value) for value in (editor, commit)):
        raise ValueError("An exact Godot tag and full editor/source commits are required")
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:[.-][A-Za-z0-9][A-Za-z0-9.-]*)?", emsdk):
        raise ValueError("An exact Emscripten SDK version is required")
    version = f"{match[1]}{match[2] or '.0'}.{match[3]}"
    with (cache / "build.lock").open("a+b") as lock:
        import msvcrt
        lock.seek(0)
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError as error:
            raise ValueError("Another template build is using the Windows compiler cache") from error
        cached = cache / "validated-bundles" / f"{bundle_cache_key(tag, emsdk, editor, commit, options)}.zip"
        if restore_cached_bundle(cached, job):
            return
        source = cached_source(cache, f"godot-{commit[:12]}", "godotengine/godot", commit)
        flags = module_flags(source, options)
        env, node = sdk_environment(cache, emsdk)
        archive = compile_source(source, env, flags, cache / f"scons-emsdk-{emsdk}")
        bundle = package_template(cache, job, archive, source, node, tag, version, emsdk, editor, commit, options)
        remember_bundle(bundle, cached)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Build failed: {error}")
