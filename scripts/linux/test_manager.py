from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import manager


class ManagerTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        data = Path(work.name) / "my apps"
        self.root = data / "khonager-core"
        self.enterContext(patch.multiple(manager, DATA=data, ROOT=self.root))
        self.enterContext(patch.object(manager, "run"))
        self.refresh = self.enterContext(patch.object(manager, "refresh_launcher"))
        self.rev = self.enterContext(patch.object(manager.sp, "check_output", return_value="a" * 40))
        self.build = self.enterContext(patch.object(manager, "build", side_effect=self.fake_build))

    def fake_build(self, app, source, dest):
        (dest / "demo").touch(mode=0o755)
        return ["demo"]

    def test_self_update(self):
        manager.install("core")
        current = self.root / "core/current"
        old = current.resolve()
        self.assertIn('Exec=python3 "', (manager.DATA / "applications/khonager-core-core.desktop").read_text())
        manager.install("core")
        self.assertEqual(self.build.call_count, 1)
        self.refresh.assert_called_once()
        self.rev.return_value = "b" * 40
        self.build.side_effect = RuntimeError("failed")
        with self.assertRaises(RuntimeError):
            manager.install("core")
        self.assertEqual(current.resolve(), old)
        self.assertEqual(list(current.parent.glob("version-*")), [old])
        self.build.side_effect = self.fake_build
        manager.install("core")
        self.assertNotEqual(current.resolve(), old)
        self.assertTrue(old.exists())
        self.assertEqual((current / "revision").read_text(), "b" * 40)

    def test_missing_executable(self):
        self.build.side_effect = None
        self.build.return_value = ["missing"]
        with self.assertRaises(RuntimeError):
            manager.install("trace")
        self.assertFalse((self.root / "trace/current").exists())

    def test_unknown_app_never_runs_git(self):
        with self.assertRaises(KeyError):
            manager.install("unsupported")
        manager.run.assert_not_called()

    def test_desktop_registration(self):
        manager.install("unai")
        entry = manager.DATA / "applications/khonager-core-unai.desktop"
        self.assertIn("open unai", entry.read_text())
        self.refresh.assert_called_once()

    @patch.object(manager.shutil, "which", return_value="/nix/store/hash-tipstroke-unstable-abc/bin/tipstroke")
    def test_existing_nix_install(self, which):
        self.assertIsNotNone(manager.nix_package("tipstroke"))
        self.assertEqual(manager.tipstroke_channel(), "unstable")
        self.assertIsNone(manager.nix_package("trace"))
        which.return_value = "/usr/bin/typesync"
        self.assertIsNone(manager.nix_package("typesync"))
