#!/usr/bin/env python3
"""Build and manifest full-module Godot Minigame engine templates for GitHub Releases."""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MINIGAME_CONFIG = ROOT / "scripts" / "minigame_templates.json"
PACK_SCRIPT = ROOT / "scripts" / "package_minigame.cjs"
REVISION = 5
WASM_OPT_FLAGS = [
    "--all-features",
    "--disable-simd",
    "--disable-relaxed-simd",
    "--disable-threads",
]


def load_profile() -> dict:
    with MINIGAME_CONFIG.open("r", encoding="utf-8") as f:
        return json.load(f)["minigame"]


def scons_build_flags(profile: dict, *, spine: bool = False) -> list[str]:
    flags = [
        "platform=web",
        "target=template_release",
        "arch=wasm32",
        "optimize=size_extra",
        "lto=full",
        "wasm_simd=no",
        "threads=no",
        "dlink_enabled=no" if spine else "dlink_enabled=yes",
        "javascript_eval=yes",
    ]
    for mod in sorted(profile["disabled"]):
        flags.append(f"module_{mod}_enabled=no")
    return flags


def wasm_opt_flags(version: str) -> list[str]:
    flags = list(WASM_OPT_FLAGS)
    major, minor = (int(part) for part in version.split(".")[:2])
    if (major, minor) < (4, 8):
        flags.append("--disable-exception-handling")
    return flags


def asset_filename(version: str, sdk: str = "") -> str:
    tag = godot_tag(version)
    return f"godot_minigame_template_{tag}_full_release.zip"


def build_params_hash(profile: dict, version: str) -> str:
    spec = profile["versions"][version]
    sdk = emscripten_version(version)
    payload = {
        "godotVersion": manifest_version(version),
        "godotCommit": spec["commit"],
        "editorCommits": sorted(spec.get("editorCommits", [])),
        "emscriptenVersion": sdk,
        "profile": "full",
        "target": "release",
        "templateRevision": REVISION,
        "bridgeAbi": 1,
        "bundleFormat": "version_txt_4files",
        "sconsFlags": scons_build_flags(profile),
        "wasmOptFlags": wasm_opt_flags(version),
        "packScriptSha256": sha256_file(PACK_SCRIPT),
        "asset": asset_filename(version, sdk),
    }
    encoded = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(encoded).hexdigest()


def emscripten_version(godot_version: str) -> str:
    if godot_version.startswith("4.8."):
        return "6.0.12"
    return "4.0.11"


def manifest_version(version: str) -> str:
    if version.count(".") == 2 and version.endswith(".stable"):
        return version[: -len(".stable")] + ".0.stable"
    return version


def godot_tag(version: str) -> str:
    return version[: -len(".stable")] + "-stable" if version.endswith(".stable") else version


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_bundle(*paths: Path) -> str:
    h = hashlib.sha256()
    for path in paths:
        with path.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
    return h.hexdigest()


def cmd_matrix(args: argparse.Namespace) -> None:
    profile = load_profile()
    versions_map: dict = profile["versions"]
    requested = args.versions.strip()
    if not requested or requested.lower() == "all":
        selected = list(versions_map.keys())
    else:
        selected = [v.strip() for v in requested.split(",") if v.strip()]
        unknown = [v for v in selected if v not in versions_map]
        if unknown:
            raise SystemExit(f"Unknown Godot versions in web/minigame.json: {', '.join(unknown)}")

    existing_by_key: dict[tuple[str, str], dict] = {}
    if args.existing and Path(args.existing).is_file():
        existing_data = json.loads(Path(args.existing).read_text(encoding="utf-8"))
        for item in existing_data.get("templates", []):
            key = (str(item.get("godotVersion", "")), str(item.get("godotCommit", "")))
            existing_by_key[key] = item

    existing_assets: set[str] | None = None
    if args.existing_assets and Path(args.existing_assets).is_file():
        lines = [line.strip() for line in Path(args.existing_assets).read_text(encoding="utf-8").splitlines()]
        existing_assets = {line for line in lines if line}

    items = []
    for ver in selected:
        spec = versions_map[ver]
        sdk = emscripten_version(ver)
        m_version = manifest_version(ver)
        asset = asset_filename(ver, sdk)
        params_hash = build_params_hash(profile, ver)
        existing_item = existing_by_key.get((m_version, spec["commit"]))
        if (
            not args.force
            and existing_item is not None
            and existing_item.get("buildParamsHash") == params_hash
            and existing_item.get("asset") == asset
            and (existing_assets is None or asset in existing_assets)
        ):
            print(
                f"Reusing existing template for {ver} (buildParamsHash={params_hash[:12]})",
                file=sys.stderr,
            )
            continue
        print(
            f"Scheduling build for {ver} (buildParamsHash={params_hash[:12]})",
            file=sys.stderr,
        )
        items.append({
            "version": ver,
            "tag": godot_tag(ver),
            "commit": spec["commit"],
            "sdk": sdk,
        })
    print(json.dumps({"include": items}))


def patch_longjmp(source_dir: Path) -> None:
    detect = source_dir / "platform" / "web" / "detect.py"
    scsub = source_dir / "platform" / "web" / "SCsub"
    text = detect.read_text(encoding="utf-8")
    # Godot 4.8's dlink build enables Wasm exceptions, which cannot be
    # combined with Emscripten's longjmp mode. Older dlink builds can still
    # use the mini-game runtime's Emscripten longjmp path.
    if "-fwasm-exceptions" in scsub.read_text(encoding="utf-8"):
        if "SUPPORT_LONGJMP='wasm'" not in text:
            raise RuntimeError(f"Unexpected Web longjmp config with Wasm exceptions in {detect}")
        return
    if "SUPPORT_LONGJMP='wasm'" in text:
        detect.write_text(
            text.replace("SUPPORT_LONGJMP='wasm'", "SUPPORT_LONGJMP='emscripten'"),
            encoding="utf-8",
        )
    elif "SUPPORT_LONGJMP='emscripten'" not in text:
        raise RuntimeError(f"Unrecognized Web longjmp config in {detect}")


def download_godot_source(commit: str, dest_dir: Path) -> Path:
    url = f"https://github.com/godotengine/godot/archive/{commit}.tar.gz"
    archive = dest_dir / f"godot-{commit}.tar.gz"
    print(f"Downloading {url} ...")
    urllib.request.urlretrieve(url, archive)
    subprocess.run(["tar", "-xzf", str(archive), "-C", str(dest_dir)], check=True)
    archive.unlink()
    extracted = dest_dir / f"godot-{commit}"
    if not extracted.is_dir():
        raise RuntimeError(f"Expected extracted Godot source at {extracted}")
    return extracted


def write_template(stage: Path, asset_path: Path, members: tuple[str, ...]) -> None:
    with zipfile.ZipFile(asset_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for member in members:
            archive.write(stage / member, arcname=member)


def cmd_build(args: argparse.Namespace) -> None:
    profile = load_profile()
    version = args.version
    if version not in profile["versions"]:
        raise SystemExit(f"Version {version} is not configured in web/minigame.json")
    spec = profile["versions"][version]
    sdk = emscripten_version(version)
    emsdk = Path(args.emsdk).resolve()
    if args.spine:
        import spine_plugin

        spine_source = Path(args.spine)
        spine_version = spine_plugin.validate_inputs(spine_source)
    out_dir = Path(args.output).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    env = os.environ.copy()
    upstream_em = emsdk / "upstream" / "emscripten"
    upstream_bin = emsdk / "upstream" / "bin"
    env["EMSDK"] = str(emsdk)
    env["EM_CONFIG"] = str(emsdk / ".emscripten")
    env["PATH"] = os.pathsep.join([str(emsdk), str(upstream_em), str(upstream_bin), env.get("PATH", "")])

    with tempfile.TemporaryDirectory(prefix=f"godot-{version}-") as tmp:
        tmp_path = Path(tmp)
        source_dir = download_godot_source(spec["commit"], tmp_path)
        patch_longjmp(source_dir)

        # Spine is linked into the engine. Only the generic release uses a side module.
        spine = bool(args.spine)
        wasm_files = ("godot.wasm",) if spine else ("godot.wasm", "godot.side.wasm")
        scons_cmd = ["scons", f"-j{args.jobs}", *scons_build_flags(profile, spine=spine)]
        if args.spine:
            spine_plugin.prepare_module(source_dir, spine_source, spine_version)
            scons_cmd.append("custom_modules=../spine_godot")

        print("Running:", " ".join(scons_cmd))
        subprocess.run(scons_cmd, cwd=source_dir, env=env, check=True)

        archives = list((source_dir / "bin").glob("godot.web.template_release.wasm32*.zip"))
        if len(archives) != 1:
            raise RuntimeError(f"Expected 1 web template archive, found {archives}")

        stage = tmp_path / "stage"
        stage.mkdir()
        with zipfile.ZipFile(archives[0], "r") as zf:
            for member in ("godot.js", *wasm_files):
                (stage / member).write_bytes(zf.read(member))

        wasm_opt = upstream_bin / ("wasm-opt.exe" if os.name == "nt" else "wasm-opt")
        optimize_flags = wasm_opt_flags(version)
        for member in wasm_files:
            subprocess.run(
                [str(wasm_opt), str(stage / member), *optimize_flags],
                env=env,
                check=True,
            )
        subprocess.run(["node", "--check", str(stage / "godot.js")], check=True)
        pack_cmd = ["node", str(PACK_SCRIPT), str(stage)]
        if spine:
            pack_cmd.append("--static")
        subprocess.run(pack_cmd, check=True)

        m_version = manifest_version(version)
        if args.spine:
            with (stage / "godot.js").open("ab") as glue:
                glue.write(f"\n// spine-godot-minigame {spine_version}\n".encode("ascii"))
        artifacts = ("godot.js", *(name + ".br" for name in wasm_files))
        bundle_sha = sha256_bundle(*(stage / name for name in artifacts))
        (stage / "version.txt").write_text(
            f"{m_version} {spec['commit']} {bundle_sha}\n", encoding="utf-8"
        )

        if args.spine:
            if b"SpineSprite" not in (stage / "godot.wasm").read_bytes():
                raise RuntimeError("SpineSprite missing from WebAssembly")
            asset_name = f"godot_minigame_template_{godot_tag(version)}_spine-{spine_version}_release.zip"
        else:
            asset_name = asset_filename(version, sdk)
        asset_path = out_dir / asset_name
        write_template(stage, asset_path, (*artifacts, "version.txt"))

        if args.spine:
            print(f"Built {asset_path} (sha256={sha256_file(asset_path)})")
            return

        entry = {
            "godotVersion": m_version,
            "godotCommit": spec["commit"],
            "editorCommits": spec.get("editorCommits", []),
            "emscriptenVersion": sdk,
            "profile": "full",
            "target": "release",
            "templateRevision": REVISION,
            "buildParamsHash": build_params_hash(profile, version),
            "asset": asset_name,
            "sha256": sha256_file(asset_path),
        }
        (out_dir / f"{asset_name}.meta.json").write_text(
            json.dumps(entry, indent=2) + "\n", encoding="utf-8"
        )
        print(f"Built {asset_path} (sha256={entry['sha256']})")


def cmd_manifest(args: argparse.Namespace) -> None:
    profile = load_profile()
    active_keys = {
        (manifest_version(ver), spec["commit"])
        for ver, spec in profile["versions"].items()
    }
    by_key: dict[tuple[str, str], dict] = {}
    if args.existing and Path(args.existing).is_file():
        existing_data = json.loads(Path(args.existing).read_text(encoding="utf-8"))
        for item in existing_data.get("templates", []):
            key = (str(item.get("godotVersion", "")), str(item.get("godotCommit", "")))
            if key in active_keys:
                by_key[key] = item

    meta_dir = Path(args.meta_dir)
    if meta_dir.is_dir():
        for meta_file in sorted(meta_dir.rglob("*.meta.json")):
            item = json.loads(meta_file.read_text(encoding="utf-8"))
            key = (str(item["godotVersion"]), str(item["godotCommit"]))
            by_key[key] = item

    templates = sorted(by_key.values(), key=lambda x: str(x.get("godotVersion", "")))
    for item in templates:
        item["releaseTag"] = args.release_tag

    manifest = {
        "schema": 1,
        "repository": args.repo,
        "releaseTag": args.release_tag,
        "bridgeAbi": 1,
        "templates": templates,
    }
    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out_path} with {len(templates)} template entries.")


def cmd_reused(args: argparse.Namespace) -> None:
    profile = load_profile()
    active_keys = {
        (manifest_version(ver), spec["commit"])
        for ver, spec in profile["versions"].items()
    }
    rebuilt_keys: set[tuple[str, str]] = set()
    meta_dir = Path(args.meta_dir)
    if meta_dir.is_dir():
        for meta_file in sorted(meta_dir.rglob("*.meta.json")):
            item = json.loads(meta_file.read_text(encoding="utf-8"))
            rebuilt_keys.add((str(item["godotVersion"]), str(item["godotCommit"])))

    if not args.existing or not Path(args.existing).is_file():
        return
    existing_data = json.loads(Path(args.existing).read_text(encoding="utf-8"))
    default_tag = str(existing_data.get("releaseTag", ""))
    for item in existing_data.get("templates", []):
        key = (str(item.get("godotVersion", "")), str(item.get("godotCommit", "")))
        if key in active_keys and key not in rebuilt_keys:
            tag = str(item.get("releaseTag") or default_tag)
            asset = str(item.get("asset", ""))
            if tag and asset:
                print(f"{tag}\t{asset}")


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_matrix = sub.add_parser("matrix")
    p_matrix.add_argument("--versions", default="all")
    p_matrix.add_argument("--existing", default="")
    p_matrix.add_argument("--existing-assets", default="")
    p_matrix.add_argument("--force", action="store_true")
    p_matrix.set_defaults(func=cmd_matrix)

    p_build = sub.add_parser("build")
    p_build.add_argument("--version", required=True)
    p_build.add_argument("--emsdk", required=True)
    p_build.add_argument("--output", required=True)
    p_build.add_argument("--spine", help="Pinned spine-runtimes checkout for the mini-game engine module")
    p_build.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p_build.set_defaults(func=cmd_build)

    p_manifest = sub.add_parser("manifest")
    p_manifest.add_argument("--repo", required=True)
    p_manifest.add_argument("--release-tag", required=True)
    p_manifest.add_argument("--existing", default="")
    p_manifest.add_argument("--meta-dir", required=True)
    p_manifest.add_argument("--output", required=True)
    p_manifest.set_defaults(func=cmd_manifest)

    p_reused = sub.add_parser("reused")
    p_reused.add_argument("--existing", default="")
    p_reused.add_argument("--meta-dir", required=True)
    p_reused.set_defaults(func=cmd_reused)

    args = parser.parse_args()
    if args.cmd == "build" and args.spine and args.version != "4.7.2.stable":
        parser.error("Spine builds require --version 4.7.2.stable")
    args.func(args)


if __name__ == "__main__":
    main()
