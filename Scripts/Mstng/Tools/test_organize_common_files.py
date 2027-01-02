"""Temporary local fixtures for the Common/Files organizer."""
import json
import os
from datetime import date
from pathlib import Path
import tempfile
import unittest

from organize_common_files import execute, plan


class CommonFilesTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "Files"
        self.root.mkdir()
        self.report = self.root.parent / "report"
        self.source = self.root / "StrengthLog20251113 - コピー.csv"
        self.target = self.root / "Archive/StrengthLog/2025" / self.source.name
        self.write(self.source, "copy")

    def write(self, path, text):
        path.write_text(text, encoding="utf-8")
        os.utime(path, (1700000000, 1700000000))

    def test_scope(self):
        for name in ("live.sqlite", "live.sqlite-wal", "live.lock", "other.csv"):
            self.write(self.root / name, "keep")
        for run, status in ((1, ""), (2, "FINISHED\n")):
            prefix = f"elliot-series-EURJPY-123-{run}-"
            self.write(self.root / (prefix + "index.csv"), "index")
            self.write(self.root / (prefix + "collection.csv"),
                       "status,start_time,end_time,last_anchor,snapshots,failures\n" + status)
        (self.root / "StrengthLog20260101.csv").touch()
        plan(self.root, self.report, date(2025, 1, 1))
        data = json.loads((self.report / "plan.json").read_text(encoding="utf-8"))
        self.assertEqual((10, 3), (data["files"], data["planned"]))
        self.assertEqual(2, sum("Incomplete/EURJPY" in r["target"] for r in data["records"]))

    @unittest.skipUnless(os.name == "nt", "Windows rename semantics")
    def test_move_resume_and_restore(self):
        plan(self.root, self.report, date.today())
        for action in ("apply", "apply", "verify"):
            execute(self.root, self.report, action)
        self.assertEqual("copy", self.target.read_text())
        execute(self.root, self.report, "undo")
        self.assertEqual("copy", self.source.read_text())

    @unittest.skipUnless(os.name == "nt", "Windows rename semantics")
    def test_collision_and_changed_source(self):
        plan(self.root, self.report, date.today())
        self.write(self.source, "edit")
        with self.assertRaisesRegex(ValueError, "Changed"):
            execute(self.root, self.report, "apply")
        self.target.parent.mkdir(parents=True)
        self.write(self.target, "existing")
        with self.assertRaisesRegex(ValueError, "collision"):
            execute(self.root, self.report, "apply")
        self.assertEqual("existing", self.target.read_text())
        self.assertTrue(self.source.exists())
