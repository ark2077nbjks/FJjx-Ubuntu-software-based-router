#!/usr/bin/env python3
"""版本号格式规则回归（2026-12-27 新规，2027-01-01 启用）。"""
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_versions as cv


class VersionFormatTest(unittest.TestCase):
    def test_new_era_valid(self):
        for v in ("27.1.1.0", "27.1.1.9", "27.1.2.0", "27.12.10.9", "30.2.1.0", "99.1.1.0"):
            with self.subTest(v=v):
                self.assertIsNone(cv.version_format_error(v))

    def test_new_era_invalid(self):
        for v in ("27.1.1", "27.1.1.10", "27.1.0.0", "27.13.1.0", "27.01.1.0", "27.1.01.0", "27.1.1.00", "27.1.1.-1"):
            with self.subTest(v=v):
                self.assertIsNotNone(cv.version_format_error(v))
                self.assertIn("27", cv.version_format_error(v))

    def test_old_era_valid(self):
        for v in ("1.55.6", "1.59.0", "0.8.4.1", "1.55.7"):
            with self.subTest(v=v):
                self.assertIsNone(cv.version_format_error(v))

    def test_old_era_invalid(self):
        for v in ("1.55", "1.55.6.7.8", "1.55.x"):
            with self.subTest(v=v):
                self.assertIsNotNone(cv.version_format_error(v))


class CheckUbuntuNewEraTest(unittest.TestCase):
    def _run(self, pubspec="27.1.1", dart="27.1.1.0", changelog="27.1.1.0", tag="v27.1.1.0", scriptpack="27.1.1.0"):
        def fake_read(rel):
            if rel.endswith("VERSION"):
                return scriptpack + "\n"
            return f"SCRIPT_PACK_VERSION: '{scriptpack}'\n"

        with mock.patch.object(cv, "pubspec_version", return_value=pubspec), \
             mock.patch.object(cv, "dart_kappversion", return_value=dart), \
             mock.patch.object(cv, "first_changelog_version", return_value=changelog), \
             mock.patch.object(cv, "latest_tag", return_value=tag), \
             mock.patch.object(cv, "read_text", side_effect=fake_read):
            res = cv.Result()
            cv.check_ubuntu(res, tag)
            return res

    def test_new_era_ok(self):
        res = self._run()
        self.assertEqual(res.fails, [])

    def test_new_era_bad_patch_ten_rejected(self):
        res = self._run(dart="27.1.1.10", pubspec="27.1.1")
        self.assertTrue(any("新规则" in f for f in res.fails), res.fails)

    def test_new_era_pubspec_prefix_required(self):
        res = self._run(pubspec="27.1.2", dart="27.1.1.0")
        self.assertTrue(any("pubspec" in f and "前三段" in f for f in res.fails), res.fails)

    def test_old_era_still_ok(self):
        res = self._run(pubspec="1.55.6", dart="1.55.6", changelog="1.55.6", tag="v1.55.6", scriptpack="1.59.0")
        self.assertEqual(res.fails, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
