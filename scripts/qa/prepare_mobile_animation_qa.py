#!/usr/bin/env python3
"""Prepare a private, isolated D7.6 QA project from an exact Git commit + local owner assets.

No SDK/signing credentials are accepted, read, generated, or copied.
The output must be a new directory outside the repository. No build is published.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HEROES = {
    "vanguard": ("Idle.fbx", "ability_bulwark"),
    "phantom": ("idle.fbx", "ability_phase_shift"),
    "cipher": ("idle.fbx", "ability_overclock"),
}
MOTION = ["walk", "move_forward", "move_backward", "move_left", "move_right", "sprint"]
TRAVERSAL = ["jump_start", "rising", "falling", "falling_low", "landing", "slide", "dodge"]
COMBAT = ["combat_idle", "attack_light", "attack_heavy", "attack_combo", "hit_react", "stagger", "death"]
SCENE = "res://game/scenes/qa/mobile_animation_qa.tscn"
ASSETS = Path("game/assets/characters")
# Internal QA placeholder; no production brand or user asset is modified.
QA_ICON = "res://game/assets/qa/animation_qa_icon.svg"
QA_ICON_SVG = """<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="0 0 192 192">
  <rect width="192" height="192" rx="28" fill="#101827"/>
  <path d="M104 15 45 107h47l-4 70 59-92h-47z" fill="#60a5fa"/>
  <path d="M48 157h24" stroke="#e2e8f0" stroke-width="8" stroke-linecap="round"/>
  <path d="M120 35h24" stroke="#e2e8f0" stroke-width="8" stroke-linecap="round"/>
</svg>
"""
PRESETS = """[preset.0]
name="Android QA"
platform="Android"
runnable=true
dedicated_server=false
export_filter="all_resources"
include_filter=""
exclude_filter="tests/*,docs/*"
export_path=""
script_export_mode=2

[preset.0.options]
gradle_build/use_gradle_build=false
architectures/armeabi-v7a=true
architectures/arm64-v8a=true
package/unique_name="org.riftrunners.animationqa"
package/name="RIFT RUNNERS Animation QA"
package/signed=true
version/code=1
version/name="0.0.1-qa"
permissions/internet=false

[preset.1]
name="QA Pack"
platform="Linux"
runnable=false
dedicated_server=false
export_filter="all_resources"
include_filter=""
exclude_filter="tests/*,docs/*"
export_path=""
script_export_mode=2

[preset.1.options]
binary_format/architecture="x86_64"
"""


def run_git(root: Path, *args: str) -> str:
    return subprocess.check_output(["git", "-C", str(root), *args], text=True).strip()


def collect_assets(root: Path) -> list[Path]:
    files: list[Path] = []
    for hero, (idle, ability) in HEROES.items():
        base = root / ASSETS / hero
        if base.is_symlink() or not base.resolve().is_relative_to(root):
            raise ValueError(f"Unsafe asset directory: {base}")
        required = [f"model/{hero}.fbx", f"animations/locomotion/{idle}"]
        required += [f"animations/locomotion/{clip}.fbx" for clip in MOTION]
        required += [f"animations/traversal/{clip}.fbx" for clip in TRAVERSAL]
        required += [f"animations/combat/{clip}.fbx" for clip in COMBAT + [ability]]
        for rel in required:
            path = base / rel
            if not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(base.resolve()):
                raise ValueError(f"Missing/unsafe required source: {path.relative_to(root)}")
            files.append(path)
        if hero != "vanguard":
            for rel in ("animations/locomotion/change_direction.fbx", "animations/locomotion/jump_start.fbx"):
                path = base / rel
                if path.exists():
                    if not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(base.resolve()):
                        raise ValueError(f"Unsafe optional source: {path.relative_to(root)}")
                    files.append(path)
        # External/embedded extracted textures if present; skip generated .import files
        # and unrelated animation files (e.g. Phantom-only Phase Shift in Cipher).
        for path in sorted((base / "model").rglob("*.png")):
            if path.is_file() and not path.is_symlink() and path.resolve().is_relative_to(base.resolve()):
                files.append(path)
    return sorted(set(files))


def prepare(root: Path, output: Path, commit: str) -> None:
    if output.exists() or output.is_relative_to(root):
        raise ValueError("Output must be new and outside the repository.")
    sha = run_git(root, "rev-parse", "--verify", commit + "^{commit}")
    if not re.fullmatch(r"[0-9a-f]{40}", sha):
        raise ValueError("Could not resolve exact commit.")
    sources = collect_assets(root)
    # Stage only committed source; imported FBX and textures come exclusively
    # from the supplied owner asset directories. Never copy editor/credential files.
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="rift-qa-", dir=output.parent) as tmp:
        stage = Path(tmp) / "project"
        stage.mkdir()
        archive = Path(tmp) / "source.tar"
        subprocess.run(["git", "-C", str(root), "archive", "--format=tar", "-o", str(archive), sha], check=True)
        # Git archive generated locally from the exact selected repo commit.
        shutil.unpack_archive(str(archive), str(stage), "tar", filter="data")
        manifest = []
        for source in sources:
            relative = source.relative_to(root)
            destination = stage / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, destination)
            manifest.append({"path": relative.as_posix(), "sha256": hashlib.sha256(destination.read_bytes()).hexdigest()})
        encoded = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
        digest = hashlib.sha256(encoded).hexdigest()
        project = stage / "project.godot"
        text = project.read_text(encoding="utf-8")
        if 'run/main_scene="res://game/scenes/bootstrap.tscn"' not in text or not (stage / SCENE.removeprefix("res://")).is_file():
            raise ValueError("Selected commit does not contain the expected D7.6 project/QA scene.")
        text = text.replace('run/main_scene="res://game/scenes/bootstrap.tscn"', f'run/main_scene="{SCENE}"', 1)
        text = text.replace('config/name="RIFT RUNNERS"', 'config/name="RIFT RUNNERS Animation QA"', 1)
        # A deterministic QA-only icon avoids Android's missing-project-icon diagnostic.
        # Replace any existing application icon without changing the source project.
        application, sep, tail = text.partition("[application]\n")
        if not sep:
            raise ValueError("Selected commit has no application section.")
        section, next_sep, remainder = tail.partition("\n[")
        section = re.sub(r"(?m)^config/icon=.*\n?", "", section)
        text = application + sep + f'config/icon="{QA_ICON}"\n' + section + next_sep + remainder
        icon = stage / QA_ICON.removeprefix("res://")
        icon.parent.mkdir(parents=True, exist_ok=True)
        icon.write_text(QA_ICON_SVG, encoding="utf-8")
        # Explicit landscape and touch-to-mouse for the debug QA UI only.
        text = text.replace("[display]\n", "[display]\nwindow/handheld/orientation=0\n", 1)
        if "textures/vram_compression/import_etc2_astc" not in text:
            text = text.replace("[rendering]\n", "[rendering]\ntextures/vram_compression/import_etc2_astc=true\n", 1)
        if "[input_devices]" not in text:
            text += '\n[input_devices]\npointing/emulate_mouse_from_touch=true\n'
        else:
            raise ValueError("Existing input_devices section requires manual QA touch setting review.")
        text += f'\n[qa]\nbuild_commit="{sha}"\nasset_manifest_sha256="{digest}"\n'
        project.write_text(text, encoding="utf-8")
        (stage / "export_presets.cfg").write_text(PRESETS, encoding="utf-8")
        (stage / "qa_asset_manifest.json").write_text(json.dumps({"commit": sha, "sha256": digest, "files": manifest}, indent=2), encoding="utf-8")
        stage.rename(output)
    print(f"D76 QA project prepared: {output}\ncommit={sha}\nasset_manifest_sha256={digest}\nsource_files={len(manifest)}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--commit", default="HEAD")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--internal-qa", action="store_true", help="Confirm private testing with owner-provided assets; not distribution or licensing approval.")
    args = parser.parse_args()
    if not args.internal_qa:
        parser.error("--internal-qa required; owner source asset rights/release approval remain unverified")
    try:
        prepare(args.repo.resolve(), args.output.resolve(), args.commit)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"D76 preparation failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
