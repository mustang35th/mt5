"""Verify reproducible alert mapping generation without writing into the MT5 tree."""
import csv
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Mapping"))
import generate_alert_mappings as gen


class AlertMappingGenerationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.spec = shutil.copytree(gen.SPECS, Path(temp.name) / "spec")
        self.output = Path(temp.name) / "output"

    def edit(self, table, original_field, **changes):
        path = self.spec / (table + ".csv")
        with path.open(encoding="utf-8-sig", newline="") as file:
            rows = list(csv.DictReader(file))
        row, = [row for row in rows if row["field"] == original_field]
        row.update(changes)
        with path.open("w", encoding="utf-8-sig", newline="") as file:
            writer = csv.DictWriter(file, fieldnames=rows[0].keys())
            writer.writeheader()
            writer.writerows(rows)

    def test_checked_in_sources_match_generation(self):
        self.assertEqual(gen.generate(check=True), [])
        self.assertEqual(len(gen.render()), 14)

    def test_fresh_generation_and_read_only_drift_check(self):
        files = gen.generate(False, self.spec, self.output)
        self.assertEqual(len(files), 14)
        for relative in files:
            data = (self.output / relative).read_bytes()
            self.assertTrue(data.startswith(b"\xef\xbb\xbf"))
            text = data.decode("utf-8-sig")
            self.assertEqual(text.count(relative.name), 1)
            lines = text.splitlines()
            self.assertEqual(len(set(map(len, lines[:5]))), 1)
            self.assertIn(relative.name, lines[1])
            self.assertIn("Copyright", lines[2])
            self.assertIn("https://www.mql5.com", lines[3])
            self.assertEqual(lines[5], "")
        self.assertEqual(gen.generate(False, self.spec, self.output), [])
        target = self.output / files[0]
        target.write_bytes(b"changed")
        self.assertEqual(gen.generate(True, self.spec, self.output), [files[0]])
        self.assertEqual(target.read_bytes(), b"changed")
        self.assertEqual(gen.generate(False, self.spec, self.output), [files[0]])
        self.assertEqual(gen.generate(True, self.spec, self.output), [])

    def test_duplicate_or_invalid_definitions_fail_before_writing(self):
        for changes in ({"column": "run_uid"}, {"field": "runUid"}, {"selectOrder": "1"},
                        {"selectOrder": "99"}, {"bind": "parent"}, {"reader": "flag"},
                        {"type": "unknown"}, {"comment": "*/"}):
            with self.subTest(changes=changes):
                shutil.copy(gen.SPECS / "AlertRun.csv", self.spec)
                self.edit("AlertRun", "programName", **changes)
                with self.assertRaises(ValueError):
                    gen.generate(False, self.spec, self.output)
                self.assertFalse(self.output.exists())

    def test_timeframe_manual_readers_must_cover_their_own_columns(self):
        self.edit("AlertTimeFrame", "parentInfoStatus", reader="movement")
        with self.assertRaisesRegex(ValueError, "TimeFrameReaders"):
            gen.render(self.spec)

    def test_price_movement_projection_must_be_consecutive(self):
        self.edit("AlertTimeFrame", "isEma200Sell", selectOrder="45")
        self.edit("AlertTimeFrame", "isPriceMovementValid", selectOrder="44")
        with self.assertRaisesRegex(ValueError, "8 consecutive price movement columns"):
            gen.render(self.spec)

    def test_migration_checks_follow_column_names(self):
        self.edit("AlertTimeFrame", "parentIsUptrend", column="parent_trend")
        self.edit("AlertTimeFrame", "priceMovementLevel", column="movement_level")
        fields = gen.load_fields("AlertTimeFrame", self.spec)
        parent = gen.migration_columns("ParentWave", [f for f in fields if f.reader == "parent"])
        movement = gen.migration_columns("PriceMovement", [f for f in fields if f.reader == "movement"])
        self.assertIn("INTEGER CHECK(parent_trend IS NULL OR parent_trend IN (-1, 0, 1))", parent)
        self.assertIn("INTEGER NOT NULL DEFAULT 0 CHECK(movement_level IN (0, 1, 2, 3))", movement)

    def test_column_order_changes_follow_the_spec(self):
        self.edit("AlertRun", "programName", selectOrder="7")
        self.edit("AlertRun", "programVersion", selectOrder="6")
        files = gen.render(self.spec)
        text = files[Path("Mapper/Alert/ZigZagElliotAlertRunMapper.mqh")].decode("utf-8-sig")
        self.assertIn("ZZE_ALERT_RUN_COL_PROGRAM_NAME = 7,", text)
        self.assertIn("ZZE_ALERT_RUN_COL_PROGRAM_VERSION = 6,", text)
        self.assertIn("ZZE_ALERT_RUN_COL_PROGRAM_NAME, fromEntity.programName)", text)
        self.assertIn("ZZE_ALERT_RUN_COL_PROGRAM_VERSION, fromEntity.programVersion)", text)
