"""Year rollover, panel paths and integrity checks on isolated databases."""
import calendar
from contextlib import closing
from pathlib import Path
import runpy
import sqlite3
import tempfile
import unittest


split_year = runpy.run_path(str(Path(__file__).resolve().parents[4] /
                                "Analysis/EA/split_m5_observation_year.py"))["split_year"]


class YearArchiveTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.obs = self.root / "obs.sqlite"
        self.fix = self.root / "fix.sqlite"
        midnight = calendar.timegm((2027, 1, 1, 0, 0, 0))
        with closing(sqlite3.connect(self.obs)) as db:
            db.executescript("""
                CREATE TABLE zigzag_elliot_alert_runs (id INTEGER PRIMARY KEY,run_uid);
                CREATE TABLE zigzag_elliot_observations (id INTEGER PRIMARY KEY,run_id,anchor_bar_time,
                    symbol_name,anchor_time_frame,source_mode,source_server,snapshot_hash);
                CREATE INDEX by_time ON zigzag_elliot_observations(anchor_bar_time);
                CREATE TABLE zigzag_elliot_observation_capture_metrics (observation_id INTEGER PRIMARY KEY);
                CREATE TABLE zigzag_elliot_observation_timeframes (observation_id,time_frame);
                INSERT INTO zigzag_elliot_alert_runs VALUES (7,'uid');
            """)
            for key, bar in ((11, midnight-300), (12, midnight)):
                db.execute("INSERT INTO zigzag_elliot_observations VALUES (?,7,?,'USDJPY',5,'LIVE','srv','abc')",
                           (key, bar))
                db.execute("INSERT INTO zigzag_elliot_observation_capture_metrics VALUES (?)", (key,))
                db.executemany("INSERT INTO zigzag_elliot_observation_timeframes VALUES (?,?)",
                               [(key, frame) for frame in (5, 15, 16385, 16388, 16408, 32769, 49153)])
            db.commit()
        with closing(sqlite3.connect(self.fix)) as db:
            db.executescript("""
                CREATE TABLE elliot_correction_runs (id INTEGER PRIMARY KEY,source_mode,source_server);
                CREATE TABLE elliot_correction_observations (id INTEGER PRIMARY KEY,run_id,symbol_name,time_frame,bar_time);
                CREATE TABLE elliot_correction_observation_links (correction_id INTEGER PRIMARY KEY,
                    observation_database,observation_common,observation_run_uid,observation_run_id,observation_id,snapshot_hash);
                CREATE TABLE elliot_correction_double_observations (correction_id INTEGER PRIMARY KEY);
                INSERT INTO elliot_correction_runs VALUES (1,'LIVE','srv');
                INSERT INTO elliot_correction_observation_links VALUES (25,'obs.sqlite',1,'uid',7,11,'abc');
                INSERT INTO elliot_correction_observation_links VALUES (26,'other.sqlite',1,'uid',7,11,'abc');
                INSERT INTO elliot_correction_double_observations VALUES (25);
            """)
            for key in (25, 26):
                db.execute("INSERT INTO elliot_correction_observations VALUES (?,1,'USDJPY',5,?)",
                           (key, midnight-300))
            db.commit()

    def test_year_boundary_and_identity(self):
        original = (self.obs.read_bytes(), self.fix.read_bytes())
        self.assertEqual(split_year(self.obs, self.fix, 2026)["corrections"], 1)
        self.assertFalse((self.root / "2026").exists())
        for year, expected in ((2026, 11), (2027, 12)):
            result = split_year(self.obs, self.fix, year, self.root)
            self.assertEqual(result["observations"], 1)
            self.assertEqual(result["doubles"], int(year == 2026))
            with closing(sqlite3.connect(self.root / str(year) / "obs.sqlite")) as db:
                self.assertEqual(db.execute("SELECT id FROM zigzag_elliot_observations").fetchall(), [(expected,)])
                self.assertTrue(db.execute("SELECT 1 FROM sqlite_master WHERE name='by_time'").fetchone())
        with closing(sqlite3.connect(self.root / "2026/fix.sqlite")) as db:
            self.assertEqual(db.execute("SELECT * FROM elliot_correction_observation_links").fetchall(),
                             [(25, r"2026\obs.sqlite", 1, "uid", 7, 11, "abc")])
        with self.assertRaises(FileExistsError):
            split_year(self.obs, self.fix, 2026, self.root)
        self.assertEqual(original, (self.obs.read_bytes(), self.fix.read_bytes()))

    def test_invalid_hash_or_partial_rows_do_not_publish(self):
        with closing(sqlite3.connect(self.fix)) as db:
            db.execute("UPDATE elliot_correction_observation_links SET snapshot_hash='bad'")
            db.commit()
        with self.assertRaisesRegex(ValueError, "Invalid correction links"):
            split_year(self.obs, self.fix, 2026, self.root)
        with closing(sqlite3.connect(self.obs)) as db:
            db.execute("DELETE FROM zigzag_elliot_observation_timeframes WHERE observation_id=12")
            db.commit()
        with self.assertRaisesRegex(ValueError, "Unexpected row count"):
            split_year(self.obs, self.fix, 2027, self.root)
        self.assertEqual(set(self.root.iterdir()), {self.obs, self.fix})
