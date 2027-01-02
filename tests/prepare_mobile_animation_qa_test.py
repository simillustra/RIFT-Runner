"""RR-004 D7.6: private QA prep tests use tiny synthetic files, not owner assets."""
from __future__ import annotations

import importlib.util
import json
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

MODULE = Path(__file__).resolve().parents[1] / "scripts/qa/prepare_mobile_animation_qa.py"
spec = importlib.util.spec_from_file_location("prepare_qa", MODULE)
assert spec and spec.loader
qa = importlib.util.module_from_spec(spec)
spec.loader.exec_module(qa)


class PreparationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "repo"
        self.root.mkdir()
        self.project = self.root / "project.godot"
        self.project.write_text(
            '[application]\nconfig/name="RIFT RUNNERS"\nrun/main_scene="res://game/scenes/bootstrap.tscn"\n'
            '[display]\nwindow/size/viewport_width=1280\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',
            encoding="utf-8",
        )
        scene = self.root / qa.SCENE.removeprefix("res://")
        scene.parent.mkdir(parents=True)
        scene.write_text("fixture", encoding="utf-8")
        self.git("init", "-q")
        self.git("add", ".")
        self.git("-c", "user.name=Test", "-c", "user.email=test@local", "commit", "-qm", "fixture")
        for hero, (idle, ability) in qa.HEROES.items():
            base = self.root / qa.ASSETS / hero
            names = [f"model/{hero}.fbx", f"animations/locomotion/{idle}"]
            names += [f"animations/locomotion/{name}.fbx" for name in qa.MOTION]
            names += [f"animations/traversal/{name}.fbx" for name in qa.TRAVERSAL]
            names += [f"animations/combat/{name}.fbx" for name in qa.COMBAT + [ability]]
            for name in names:
                path = base / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(f"{hero}:{name}".encode())
        self.output = Path(self.temp.name) / "stage"

    def git(self, *args: str) -> str:
        return subprocess.check_output(["git", "-C", str(self.root), *args], text=True).strip()

    def test_exact_commit_and_owner_sources_only(self) -> None:
        original = self.project.read_text()
        self.project.write_text(original + "\n# uncommitted edit")
        (self.root / "private.keystore").write_text("not a real secret")
        sidecar = self.root / qa.ASSETS / "cipher/model/cipher.fbx.import"
        sidecar.write_text("generated")
        extra = self.root / qa.ASSETS / "cipher/animations/combat/ability_phase_shift.fbx"
        extra.write_text("unrelated")
        qa.prepare(self.root, self.output, "HEAD")
        staged = (self.output / "project.godot").read_text()
        self.assertIn(f'run/main_scene="{qa.SCENE}"', staged)
        self.assertIn(f'config/icon="{qa.QA_ICON}"', staged)
        self.assertTrue((self.output / qa.QA_ICON.removeprefix("res://")).is_file())
        self.assertIn('build_commit="' + self.git("rev-parse", "HEAD"), staged)
        self.assertNotIn("uncommitted edit", staged)
        self.assertEqual(self.project.read_text(), original + "\n# uncommitted edit")
        self.assertFalse((self.output / "private.keystore").exists())
        self.assertFalse((self.output / sidecar.relative_to(self.root)).exists())
        self.assertFalse((self.output / extra.relative_to(self.root)).exists())
        manifest = json.loads((self.output / "qa_asset_manifest.json").read_text())
        self.assertEqual(len(manifest["files"]), 69)
        self.assertIn(manifest["sha256"], staged)
        self.assertTrue((self.output / "export_presets.cfg").is_file())
        second = Path(self.temp.name) / "stage2"
        qa.prepare(self.root, second, "HEAD")
        self.assertEqual(manifest, json.loads((second / "qa_asset_manifest.json").read_text()))

    def test_qa_icon_is_staged_and_resolves(self) -> None:
        original = self.project.read_text()
        self.project.write_text(original.replace("[application]\n", '[application]\nconfig/icon="res://old_icon.png"\n'))
        self.git("add", "project.godot")
        self.git("-c", "user.name=Test", "-c", "user.email=test@local", "commit", "-qm", "existing icon")
        qa.prepare(self.root, self.output, "HEAD")
        staged = (self.output / "project.godot").read_text()
        self.assertEqual(staged.count("config/icon="), 1)
        self.assertIn(f'config/icon="{qa.QA_ICON}"', staged)
        icon = self.output / qa.QA_ICON.removeprefix("res://")
        svg = ET.parse(icon).getroot()
        self.assertEqual(svg.tag, "{http://www.w3.org/2000/svg}svg")
        self.assertEqual(svg.attrib["width"], "192")
        self.assertIn('config/icon="res://old_icon.png"', self.project.read_text())
        self.assertFalse((self.root / qa.QA_ICON.removeprefix("res://")).exists())
        manifest = json.loads((self.output / "qa_asset_manifest.json").read_text())
        self.assertTrue(all(item["path"] != qa.QA_ICON.removeprefix("res://") for item in manifest["files"]))

    def test_missing_asset_fails_without_stage(self) -> None:
        (self.root / qa.ASSETS / "phantom/model/phantom.fbx").unlink()
        with self.assertRaisesRegex(ValueError, "Missing/unsafe required source"):
            qa.prepare(self.root, self.output, "HEAD")
        self.assertFalse(self.output.exists())

    def test_existing_output_and_repository_path_rejected(self) -> None:
        self.output.mkdir()
        sentinel = self.output / "keep"
        sentinel.write_text("keep")
        with self.assertRaisesRegex(ValueError, "Output must be new"):
            qa.prepare(self.root, self.output, "HEAD")
        with self.assertRaisesRegex(ValueError, "outside the repository"):
            qa.prepare(self.root, self.root / "stage", "HEAD")
        self.assertEqual(sentinel.read_text(), "keep")

    def test_symlink_source_rejected(self) -> None:
        outside = Path(self.temp.name) / "external"
        outside.write_bytes(b"outside")
        asset = self.root / qa.ASSETS / "vanguard/model/vanguard.fbx"
        asset.unlink()
        try:
            asset.symlink_to(outside)
        except OSError:
            self.skipTest("symlink creation unavailable")
        with self.assertRaisesRegex(ValueError, "Missing/unsafe required source"):
            qa.prepare(self.root, self.output, "HEAD")
        self.assertFalse(self.output.exists())

    def test_optional_sources_manifest_diff(self) -> None:
        qa.prepare(self.root, self.output, "HEAD")
        before = json.loads((self.output / "qa_asset_manifest.json").read_text())
        optional = self.root / qa.ASSETS / "phantom/animations/locomotion/change_direction.fbx"
        optional.write_bytes(b"optional")
        second = Path(self.temp.name) / "stage2"
        qa.prepare(self.root, second, "HEAD")
        after = json.loads((second / "qa_asset_manifest.json").read_text())
        self.assertEqual(len(after["files"]), len(before["files"]) + 1)
        self.assertNotEqual(before["sha256"], after["sha256"])


if __name__ == "__main__":
    unittest.main()
