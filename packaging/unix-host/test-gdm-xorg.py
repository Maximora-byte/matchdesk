#!/usr/bin/env python3
"""Test the Ubuntu greeter change against temporary configuration files."""

import importlib.util
from pathlib import Path
import stat
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "gdm_xorg", Path(__file__).with_name("gdm-xorg.py")
)
gdm_xorg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gdm_xorg)


class GreeterTest(unittest.TestCase):
    def test_only_changes_daemon_and_keeps_exact_backup(self):
        original = (
            b"# administrator notes\n[daemon]\n#WaylandEnable=false\n"
            b"AutomaticLoginEnable=false\n"
            b"[debug]\nWaylandEnable=true\n"
        )
        with tempfile.TemporaryDirectory() as folder:
            config = Path(folder) / "custom.conf"
            config.write_bytes(original)
            config.chmod(0o640)
            self.assertEqual(gdm_xorg.update_file(config), (False, None))
            self.assertEqual(config.read_bytes(), original)

            configured, backup = gdm_xorg.update_file(config, apply=True)
            self.assertTrue(configured)
            self.assertEqual(backup.read_bytes(), original)
            self.assertEqual(stat.S_IMODE(backup.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(config.stat().st_mode), 0o640)
            self.assertEqual(
                config.read_bytes(),
                original.replace(b"[daemon]\n", b"[daemon]\nWaylandEnable=false\n"),
            )
            self.assertEqual(gdm_xorg.update_file(config, apply=True), (True, None))
            self.assertEqual(len(list(config.parent.glob("custom.conf.matchdesk-backup-*"))), 1)

    def test_rejects_ambiguous_or_malformed_settings_without_writes(self):
        with tempfile.TemporaryDirectory() as folder:
            config = Path(folder) / "custom.conf"
            for original in (
                "[daemon]\nWaylandEnable=true\nWaylandEnable=false\n",
                "[daemon]\nWaylandEnable=invalid value\n",
                "[daemon]\n[daemon]\n",
                "[debug]\nWaylandEnable=false\n",
            ):
                with self.subTest(original=original):
                    config.write_text(original)
                    with self.assertRaises(ValueError):
                        gdm_xorg.update_file(config, apply=True)
                    self.assertEqual(config.read_text(), original)
                    self.assertEqual(list(config.parent.iterdir()), [config])

    def test_existing_active_flag_is_replaced_and_keeps_line_endings(self):
        config = "[daemon]\r\nWaylandEnable = true  \r\n[security]\r\n"
        self.assertEqual(
            gdm_xorg.change_to_xorg(config),
            (False, "[daemon]\r\nWaylandEnable = false  \r\n[security]\r\n"),
        )


if __name__ == "__main__":
    unittest.main()
