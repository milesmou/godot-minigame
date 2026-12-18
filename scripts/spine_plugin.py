import shutil
import subprocess
from pathlib import Path

SPINE_DIR = "bin"
DESCRIPTOR = "spine_godot_extension.gdextension"
REVISION = "1ca7201c3649668686c5a091423cdf6d726fc49d"


def validate_inputs(runtime: Path) -> None:
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=runtime, text=True).strip()
    if commit != REVISION:
        raise ValueError(f"Expected Spine 4.3 commit {REVISION}, got {commit}")


def prepare_module(source: Path, runtime: Path) -> None:
    module = source.parent / "spine_godot"
    shutil.copytree(runtime / "spine-godot/spine_godot", module)
    shutil.copytree(runtime / "spine-cpp", module / "spine-cpp")
    manager = source / "core/extension/gdextension_manager.cpp"
    content = manager.read_text(encoding="utf-8")
    call = "LoadStatus err = load_extension(s);"
    if content.count(call) != 1:
        raise ValueError("Unexpected Godot extension startup code")
    guard = f'if (s == "res://{SPINE_DIR}/{DESCRIPTOR}") {{ continue; }}'
    manager.write_text(content.replace(call, guard + "\n\t\t\t" + call), encoding="utf-8")
