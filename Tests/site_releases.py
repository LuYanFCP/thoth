import json
import runpy
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SITE = runpy.run_path(str(ROOT / "scripts/site.py"))


class ReleaseLinks(unittest.TestCase):
    def test_first_thoth_release_and_cicada_archive(self):
        entries = json.loads((ROOT / "site/changelog.json").read_text(encoding="utf-8"))
        archived = next(r for r in entries if r["version"] == "1.11.0" and r["date"])
        first = {"version": "0.0.1", "date": "2026-12-09", "title": "Thoth", "summary": "", "items": []}
        packages = SITE["downloads"]([first, archived])
        base = "https://github.com/LuYanFCP/thoth/releases"
        self.assertIn("mac", packages)
        self.assertEqual(packages["mac"][1]["dmg"], base + "/download/v0.0.1/Thoth-0.0.1-macOS-AppleSilicon.dmg")
        self.assertEqual(packages["linux"][1]["tar"], base + "/download/v0.0.1/Thoth-0.0.1-Linux.tar.gz")
        self.assertIn(base + "/tag/v0.0.1", SITE["release_html"](first, "0.0.1"))
        self.assertEqual(SITE["downloads"]([archived]), {})
        self.assertIn("https://github.com/wquguru/cicada/releases/tag/v1.11.0", SITE["release_html"](archived, "0.0.1"))


if __name__ == "__main__":
    unittest.main()
