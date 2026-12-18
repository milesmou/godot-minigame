import shutil
import subprocess
from pathlib import Path

SPINE_DIR = "bin"
DESCRIPTOR = "spine_godot_extension.gdextension"
REVISIONS = {
    "4.2": "0cc0803ea7003a51a1939b87262c8bedb4986494",
    "4.3": "1ca7201c3649668686c5a091423cdf6d726fc49d",
}


def validate_inputs(runtime: Path) -> str:
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=runtime, text=True).strip()
    for version, revision in REVISIONS.items():
        if commit == revision:
            return version
    raise ValueError(f"Expected a pinned Spine 4.2 or 4.3 checkout, got {commit}")


def prepare_module(source: Path, runtime: Path, version: str) -> None:
    module = source.parent / "spine_godot"
    cpp = runtime / ("spine-cpp/spine-cpp" if version == "4.2" else "spine-cpp")
    shutil.copytree(runtime / "spine-godot/spine_godot", module)
    shutil.copytree(cpp, module / "spine-cpp")
    manager = source / "core/extension/gdextension_manager.cpp"
    content = manager.read_text(encoding="utf-8")
    call = "LoadStatus err = load_extension(s);"
    if content.count(call) != 1:
        raise ValueError("Unexpected Godot extension startup code")
    guard = f'if (s == "res://{SPINE_DIR}/{DESCRIPTOR}") {{ continue; }}'
    manager.write_text(content.replace(call, guard + "\n\t\t\t" + call), encoding="utf-8")
