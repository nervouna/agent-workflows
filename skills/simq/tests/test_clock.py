import os
import runpy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4


class ClockIdentifiers(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        root = Path(home.name).resolve()
        env = patch.dict(os.environ, HOME=str(root), XDG_STATE_HOME=str(root))
        env.start()
        self.addCleanup(env.stop)
        script = Path(__file__).resolve().parents[1] / "bin/simq"
        self.check = runpy.run_path(str(script))["restore_clock_identifiers"]
        self.state = patch.dict(self.check.__globals__, device_state=lambda _: "Shutdown")
        self.state.start()
        self.addCleanup(self.state.stop)
        (root / "simq").mkdir()
        self.device = {"udid": str(uuid4()).upper(), "runtime": "iOS 27.0"}
        device = root / "Library/Developer/CoreSimulator/Devices" / self.device["udid"]
        store = device / "data/Library/Application Support/PRBPosterExtensionDataStore/61/Extensions"
        configs = store / "com.apple.ClockPoster.ClockPosterExtension/configurations"
        self.paths = {}
        for style in ("analog", "digital", "play", "solar", "world"):
            folder = configs / str(uuid4()).upper()
            folder.mkdir(parents=True)
            path = folder / "com.apple.posterkit.provider.descriptor.identifier"
            path.write_text(style)
            self.paths[style] = path

    def test_recover_all_after_complete_snapshot(self):
        self.check(self.device)
        for path in self.paths.values():
            path.unlink()
        self.check(self.device)
        for style, path in self.paths.items():
            self.assertEqual(path.read_text(), style)

    def test_partial_and_conflicting_data(self):
        missing = self.paths["play"]
        missing.unlink()
        self.check(self.device)
        self.assertFalse(missing.exists())
        missing.write_text("play")
        self.check(self.device)
        missing.unlink()
        self.paths["world"].write_text("solar")
        self.check(self.device)
        self.assertFalse(missing.exists())
        self.assertEqual(self.paths["world"].read_text(), "solar")
        self.paths["world"].write_text("world")
        self.check(self.device)
        self.assertEqual(missing.read_text(), "play")

    def test_changed_device_state_or_configuration(self):
        self.check(self.device)
        path = self.paths["analog"]
        path.unlink()
        with patch.dict(self.check.__globals__, device_state=lambda _: "Booted"):
            with self.assertRaises(SystemExit):
                self.check(self.device)
        self.assertFalse(path.exists())
        folder = path.parent.rename(path.parent.with_name(str(uuid4()).upper()))
        self.check(self.device)
        self.assertFalse((folder / path.name).exists())

    def test_skip_link(self):
        self.check(self.device)
        path = self.paths["analog"]
        path.unlink()
        target = path.with_name("outside")
        path.symlink_to(target)
        self.check(self.device)
        self.assertFalse(target.exists())


if __name__ == "__main__":
    unittest.main()
