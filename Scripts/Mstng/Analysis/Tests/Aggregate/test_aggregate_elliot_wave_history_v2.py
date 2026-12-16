"""Check V2 gap windows, bounded PARTIAL eligibility and reproducible publication."""

import csv
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import aggregate_elliot_wave_history as legacy
from aggregate_elliot_wave_history_v2 import aggregate, intersects, verify_aggregation
from import_elliot_wave_history import COLLECTION_FIELDS, INDEX_FIELDS, connect_database, import_collection
from persist_elliot_wave_history import persist_tracking
from Aggregate.test_aggregate_elliot_wave_history import observed_collection
from Persistence.test_track_elliot_wave_history import write_rows
from verify_elliot_asof_probe import HEADERS, load


def rows(path):
    with path.open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream))


class GapAggregationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "source"
        self.source.mkdir()
        self.database = self.root / "study.sqlite"
        self.index = observed_collection(self.source, "recomplete")

    def connect(self):
        connection = connect_database(self.database)
        self.addCleanup(connection.close)
        return connection

    def edit(self, anchor, change):
        tables = load(self.source / f"series-{anchor}-run.csv")
        change(tables)
        for name, data in tables.items():
            write_rows(self.source / f"series-{anchor}-{name}.csv", HEADERS[name], data)

    def late(self, anchor):
        def change(tables):
            tables["run"][0].update(evaluated_time=str(anchor + 90), delay_seconds="90", tick_msc=str((anchor + 90) * 1000))
        self.edit(anchor, change)
        entries = rows(self.index)
        for item in entries:
            if int(item["anchor_time"]) == anchor:
                item["evaluated_time"] = str(anchor + 90)
        write_rows(self.index, INDEX_FIELDS, entries)

    def incomplete(self, anchor):
        def change(tables):
            tables["points"][-1]["is_added"] = "true"
        self.edit(anchor, change)

    def prepare(self, max_new=None):
        imported = import_collection(self.index, self.database)
        return persist_tracking(self.database, imported["collection_id"], max_new)["tracking_run_id"]

    def test_late_gap_then_incomplete_reappearance_then_completion_is_excluded(self):
        self.late(39600)
        self.incomplete(43200)
        report = aggregate(self.database, self.prepare())
        self.assertEqual(report["disposition_counts"], {"COMPLETE_AFTER_GAP": 1})
        self.assertEqual(report["quality"]["additional_gap_exclusions"], 1)
        wave = report["reference_waves"]["COMPLETE_AFTER_GAP"][0]
        self.assertEqual(wave["first_completion_kind"], "COMPLETED")
        self.assertEqual(wave["gap_evidence"][0]["lower"], 39600)
        decision = self.connect().execute("SELECT * FROM wave_aggregation_items").fetchone()
        self.assertEqual(json.loads(decision["exclusion_detail_json"])["matching_reasons"], ["GAP_BEFORE_FIRST_COMPLETION"])
        checked = verify_aggregation(self.database, report["aggregation_run_id"])
        self.assertEqual(checked["quality"], report["quality"])

    def test_gap_after_first_completion_keeps_first_sample(self):
        self.late(46800)
        report = aggregate(self.database, self.prepare())
        self.assertEqual(report["disposition_counts"], {"ADOPTED": 1})
        self.assertEqual(report["adopted_waves"][0]["first_completion_at"], 43200)
        self.assertEqual(report["adopted_waves"][0]["first"]["pips"], 200)
        self.assertEqual(report["quality"]["completed_keys_intersecting_gap"], 0)

    def test_completion_immediately_after_gap_is_not_promoted(self):
        self.late(39600)
        report = aggregate(self.database, self.prepare())
        self.assertEqual(report["disposition_counts"], {"COMPLETE_AFTER_GAP": 1})
        self.assertEqual(report["quality"]["additional_gap_exclusions"], 0)
        self.assertEqual(report["quality"]["completed_keys_intersecting_gap"], 1)

    def test_cutoff_ignores_future_gap_and_completion(self):
        self.late(46800)
        run_id = self.prepare()
        report = aggregate(self.database, run_id, cutoff_sequence=3)
        self.assertEqual(report["disposition_counts"], {"ADOPTED": 1})
        self.assertEqual(report["quality"]["gap_event_count"], 0)
        before = aggregate(self.database, run_id, cutoff_sequence=2)
        self.assertEqual(before["disposition_counts"], {"NEVER_COMPLETE": 1})
        self.assertEqual(verify_aggregation(self.database, report["aggregation_run_id"])["summary"], report["summary"])

    def test_missing_snapshot_interval_does_not_include_recovery_anchor(self):
        self.incomplete(43200)
        entries = [item for item in rows(self.index) if item["anchor_time"] != "39600"]
        write_rows(self.index, INDEX_FIELDS, entries)
        completion = rows(self.source / "series-collection.csv")
        completion[0]["snapshots"] = "4"
        write_rows(self.source / "series-collection.csv", COLLECTION_FIELDS, completion)
        report = aggregate(self.database, self.prepare())
        gap = report["quality"]["gap_intervals"][0]
        self.assertEqual((gap["lower"], gap["upper"], gap["detected_at"]), (36000, 39600, 43200))
        self.assertFalse(gap["lower_inclusive"])
        self.assertEqual(report["quality"]["additional_gap_exclusions"], 1)
        self.assertFalse(intersects(gap, 43200, 50400))

    def insert_early_gap(self, anchor):
        tables = load(self.source / "series-36000-run.csv")
        tables["run"][0].update(requested_time=str(anchor), evaluated_time=str(anchor + 90), delay_seconds="90", tick_msc=str((anchor + 90) * 1000))
        for name, data in tables.items():
            write_rows(self.source / f"series-{anchor}-{name}.csv", HEADERS[name], data)
        entries = rows(self.index)
        entries[0]["closed_bar_time"] = str(anchor)
        entries.insert(0, dict(anchor_time=anchor, closed_bar_time=anchor-3600, evaluated_time=anchor+90, status="OK", run_file=f"series-{anchor}-run.csv"))
        write_rows(self.index, INDEX_FIELDS, entries)
        def change(tables):
            tables["frames"][-1]["previous_time"] = str(anchor)
        self.edit(36000, change)
        completion = rows(self.source / "series-collection.csv")
        completion[0].update(start_time=str(anchor), snapshots="6")
        write_rows(self.source / "series-collection.csv", COLLECTION_FIELDS, completion)

    def test_gap_before_origin_does_not_exclude_new_wave(self):
        self.insert_early_gap(28800)
        report = aggregate(self.database, self.prepare())
        self.assertEqual(report["disposition_counts"], {"ADOPTED": 1})
        self.assertEqual(report["quality"]["gap_event_count"], 1)

    def test_gap_at_origin_is_inclusive(self):
        self.insert_early_gap(32400)
        report = aggregate(self.database, self.prepare())
        self.assertEqual(report["quality"]["additional_gap_exclusions"], 1)
        self.assertEqual(report["disposition_counts"], {"COMPLETE_AFTER_GAP": 1})

    def test_weekend_bar_continuity_is_not_a_gap(self):
        entries = rows(self.index)
        entries[1]["closed_bar_time"] = "36000"
        for item in entries[1:]:
            old = int(item["anchor_time"])
            anchor = old + 172800
            tables = load(self.source / f"series-{old}-run.csv")
            tables["run"][0].update(requested_time=str(anchor), evaluated_time=str(anchor), tick_msc=str(anchor * 1000))
            previous = 36000 if old == 39600 else anchor - 3600
            for frame in tables["frames"]:
                frame.update(current_time=str(anchor), previous_time=str(previous))
            for name, data in tables.items():
                write_rows(self.source / f"series-{anchor}-{name}.csv", HEADERS[name], data)
            item.update(anchor_time=anchor, closed_bar_time=previous, evaluated_time=anchor, run_file=f"series-{anchor}-run.csv")
        write_rows(self.index, INDEX_FIELDS, entries)
        completion = rows(self.source / "series-collection.csv")
        completion[0].update(last_anchor=223200, end_time=226800)
        write_rows(self.source / "series-collection.csv", COLLECTION_FIELDS, completion)
        report = aggregate(self.database, self.prepare())
        self.assertEqual(report["quality"]["gap_event_count"], 0)
        self.assertEqual(report["disposition_counts"], {"ADOPTED": 1})

    def test_interval_boundary_semantics(self):
        gap = dict(lower=10, upper=10, lower_inclusive=True, upper_inclusive=True)
        self.assertTrue(intersects(gap, 1, 10))
        self.assertTrue(intersects(gap, 10, 20))
        self.assertFalse(intersects(gap, 11, 20))
        gap.update(lower=5, upper=10, upper_inclusive=False)
        self.assertFalse(intersects(gap, 10, 20))
        self.assertTrue(intersects(gap, 5, 6))

    def test_stopped_source_is_rejected(self):
        path = self.source / "series-collection.csv"
        completion = rows(path)
        completion[0]["status"] = "STOPPED"
        write_rows(path, COLLECTION_FIELDS, completion)
        with self.assertRaisesRegex(ValueError, "FINISHED"):
            aggregate(self.database, self.prepare())

    def test_unfinished_tracking_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "fully verified"):
            aggregate(self.database, self.prepare(max_new=2))

    def test_ambiguous_history_is_rejected(self):
        def duplicate(tables):
            tables["points"].extend([dict(item, wave_index="1") for item in list(tables["points"]) if item["frame"] == "16385"])
            tables["legs"].extend([dict(item, wave_index="1") for item in list(tables["legs"])])
            tables["frames"][-1]["waves"] = "2"
        self.edit(39600, duplicate)
        with self.assertRaisesRegex(ValueError, "ambiguous"):
            aggregate(self.database, self.prepare())

    def test_no_valid_observations_is_rejected(self):
        for anchor in (36000, 39600, 43200, 46800, 50400):
            self.late(anchor)
        with self.assertRaisesRegex(ValueError, "empty"):
            aggregate(self.database, self.prepare())

    def test_missing_start_is_recorded_as_interval(self):
        path = self.source / "series-collection.csv"
        completion = rows(path)
        completion[0]["start_time"] = "28800"
        write_rows(path, COLLECTION_FIELDS, completion)
        report = aggregate(self.database, self.prepare())
        gap = report["quality"]["gap_intervals"][0]
        self.assertEqual((gap["lower"], gap["upper"]), (28800, 36000))
        self.assertFalse(gap["upper_inclusive"])
        self.assertEqual(report["quality"]["additional_gap_exclusions"], 1)

    def test_gap_before_requested_period_still_excludes_crossing_wave(self):
        self.late(39600)
        self.incomplete(43200)
        report = aggregate(self.database, self.prepare(), start=43200)
        detail = report["dispositions"][0]
        self.assertIn("GAP_BEFORE_FIRST_COMPLETION", detail["matching_reasons"])
        self.assertEqual(detail["reason"], "END_OUTSIDE_PERIOD")
        self.assertEqual(len(detail["gap_event_ids"]), 1)

    def test_legacy_still_rejects_partial_and_gap_free_results_agree(self):
        run_id = self.prepare()
        old = legacy.aggregate(self.database, run_id)
        new = aggregate(self.database, run_id)
        self.assertEqual(old["summary"], new["summary"])
        self.assertEqual(old["disposition_counts"], new["disposition_counts"])
        self.assertEqual(legacy.verify_aggregation(self.database, old["aggregation_run_id"])["summary"], old["summary"])

    def test_reuse_and_tampered_detail_detection(self):
        self.late(39600)
        run_id = self.prepare()
        first = aggregate(self.database, run_id)
        self.assertTrue(aggregate(self.database, run_id)["reused"])
        with self.assertRaisesRegex(ValueError, "READY"):
            legacy.aggregate(self.database, run_id)
        connection = self.connect()
        with connection:
            connection.execute("UPDATE wave_aggregation_items SET exclusion_detail_json='{}'")
        with self.assertRaises(ValueError):
            verify_aggregation(self.database, first["aggregation_run_id"])
        with self.assertRaises(ValueError):
            aggregate(self.database, run_id)

    def test_failed_publication_is_atomic_and_retryable(self):
        run_id = self.prepare()
        connection = self.connect()
        connection.execute("CREATE TRIGGER reject_item BEFORE INSERT ON wave_aggregation_items BEGIN SELECT RAISE(ABORT,'test failure'); END")
        with self.assertRaisesRegex(sqlite3.IntegrityError, "test failure"):
            aggregate(self.database, run_id)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_aggregation_items").fetchone()[0], 0)
        self.assertEqual(connection.execute("SELECT status FROM wave_aggregation_runs").fetchone()[0], "FAILED")
        connection.execute("DROP TRIGGER reject_item")
        self.assertEqual(aggregate(self.database, run_id)["saved_items"], 1)


if __name__ == "__main__":
    unittest.main()
