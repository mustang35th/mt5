"""Verify safe relocation, content preservation, resumability and collisions."""
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Probe"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from relocate_elliot_probe_files import apply, connect, digest, plan
from Persistence.test_track_elliot_wave_history import collection


class RelocationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "Common"
        self.root.mkdir()
        self.journal = Path(self.temp.name) / "journal.sqlite"
        self.prefix = "elliot-series-USDJPY-36000-123-"
        collection(self.root)
        for path in list(self.root.iterdir()):
            data = path.read_text(encoding="utf-8").replace("series-", self.prefix)
            path.rename(path.with_name(path.name.replace("series-", self.prefix)))
            (self.root / path.name.replace("series-", self.prefix)).write_text(data, encoding="utf-8")

    def test_roundtrip_and_repeat_preserve_content(self):
        original = {p.name: digest(p) for p in self.root.iterdir()}
        report = plan(self.root, self.journal)
        self.assertEqual(report["runs"], 1)
        result = apply(self.journal)
        self.assertEqual(result["status"], "VERIFIED")
        target = Path(result["destinations"][self.prefix])
        self.assertEqual({p.name: digest(p) for p in target.iterdir()}, original)
        self.assertEqual(apply(self.journal)["files"], len(original))
        self.assertFalse(any(p.is_file() for p in self.root.iterdir()))

    def test_unfinished_run_excluded(self):
        (self.root / (self.prefix + "collection.csv")).write_text("status\n", encoding="utf-8")
        report = plan(self.root, self.journal)
        self.assertEqual(report["files"], 0)
        self.assertEqual(report["skipped"][0]["reason"], "NOT_FINISHED")

    def test_missing_snapshot_rejected(self):
        (self.root / (self.prefix + "36000-points.csv")).unlink()
        with self.assertRaisesRegex(ValueError, "missing/extra"):
            plan(self.root, self.journal)

    def test_collision_does_not_overwrite(self):
        plan(self.root, self.journal)
        target = self.root / "ElliotAsOfProbe" / self.prefix
        target.mkdir(parents=True)
        dest = target / (self.prefix + "36000-frames.csv")
        dest.write_text("keep", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "collision"):
            apply(self.journal)
        self.assertEqual(dest.read_text(), "keep")
        self.assertTrue((self.root / dest.name).exists())

    def test_resume_after_rename_before_commit(self):
        plan(self.root, self.journal)
        database = connect(self.journal)
        name = self.prefix + "36000-points.csv"
        source = self.root / name
        stat = source.stat()
        with database:
            database.execute("UPDATE files SET status='HASHED',size=?,mtime=?,sha256=? WHERE name=?",
                             (stat.st_size, stat.st_mtime_ns, digest(source), name))
        database.close()
        target = self.root / "ElliotAsOfProbe" / self.prefix
        target.mkdir(parents=True)
        source.rename(target / name)
        self.assertEqual(apply(self.journal)["status"], "VERIFIED")


if __name__ == "__main__":
    unittest.main()
