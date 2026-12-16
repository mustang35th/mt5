"""Exercise cutoff-bound decisions, first-completion sampling, atomic publication and verification."""

from pathlib import Path
import sqlite3
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from aggregate_elliot_wave_history import aggregate, parse_time, statistics, verify_aggregation
from import_elliot_wave_history import COLLECTION_FIELDS, INDEX_FIELDS, connect_database, import_collection
from persist_elliot_wave_history import persist_tracking
from Persistence.test_track_elliot_wave_history import collection, write_rows
from Probe.test_verify_elliot_asof_probe import fixture
from verify_elliot_asof_probe import HEADERS


def observed_collection(folder, variant="normal"):
    """A wave ends at 36000 and first completes at 43200; no future point exists earlier."""
    anchors = [36000, 39600, 43200]
    if variant in ("linked", "recomplete"):
        anchors += [46800, 50400]
    index_rows = []
    for anchor in anchors:
        tables = fixture()
        tables["run"][0].update(requested_time=str(anchor), evaluated_time=str(anchor), tick_msc=str(anchor * 1000))
        for frame in tables["frames"]:
            frame.update(current_time=str(anchor), previous_time=str(anchor - 3600))
        point = tables["points"][-1]
        points = []
        wave = 1
        if variant == "linked" and anchor < 46800:
            wave = 3
        for position, (stamp, price) in enumerate(((32400, "100"), (36000, "102"), (39600, "101"))):
            if position == 2 and anchor == 36000:
                continue
            peak = "false"
            if position == 1:
                peak = "true"
            points.append(dict(point, wave_index="0", point_index=str(position), elliot_index=str(wave - 1 + position),
                               time=str(stamp), price=price, is_peak=peak, is_uptrend="true", bar_index=str(3 - position)))
        if variant == "reappeared" and anchor == 39600:
            points = points[:2]
            for item in points:
                item["time"] = str(int(item["time"]) + 3600)
        if variant == "recomplete" and anchor == 46800:
            points[-1]["is_added"] = "true"
        tables["points"] = [item for item in tables["points"] if item["frame"] != "16385"] + points
        leg = dict(tables["legs"][0], elliot_index=str(wave), start_time=points[0]["time"], end_time=points[1]["time"],
                   start_price="100", end_price="102", bars="1", elapsed_seconds="3600")
        tables["legs"] = [leg]
        prefix = f"series-{anchor}-"
        for name, rows in tables.items():
            write_rows(folder / (prefix + name + ".csv"), HEADERS[name], rows)
        index_rows.append(dict(anchor_time=anchor,closed_bar_time=anchor-3600,evaluated_time=anchor,status="OK",run_file=prefix+"run.csv"))
    index = folder / "series-index.csv"
    write_rows(index, INDEX_FIELDS, index_rows)
    write_rows(folder / "series-collection.csv", COLLECTION_FIELDS,
               [dict(status="FINISHED",start_time=36000,end_time=anchors[-1]+3600,last_anchor=anchors[-1],snapshots=len(anchors),failures=0)])

    return index


class AggregationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "source"
        self.source.mkdir()
        self.database = self.root / "study.sqlite"

    def connect(self):
        connection = connect_database(self.database)
        self.addCleanup(connection.close)

        return connection

    def prepare(self, variant="normal"):
        index = observed_collection(self.source, variant)
        imported = import_collection(index, self.database)
        self.assertEqual(imported["status"], "READY")
        tracked = persist_tracking(self.database, imported["collection_id"])
        self.assertEqual(tracked["status"], "READY")

        return tracked["tracking_run_id"]

    def test_first_completion_values_and_all_references_are_saved(self):
        run_id = self.prepare()
        report = aggregate(self.database, run_id)
        self.assertEqual(report["disposition_counts"], {"ADOPTED": 1})
        self.assertEqual(report["summary"]["overall"]["first_pips"]["median"], 200)
        self.assertEqual(report["summary"]["overall"]["first_elapsed_hours"]["median"], 1)
        self.assertEqual(report["summary"]["overall"]["completion_delay_hours"]["median"], 2)
        connection = self.connect()
        row = connection.execute("SELECT * FROM wave_aggregation_items").fetchone()
        self.assertEqual(row["first_completion_kind"], "COMPLETED")
        self.assertIsNotNone(row["first_completion_event_id"])
        self.assertEqual(row["last_presence_status"], "PRESENT")
        checked = verify_aggregation(self.database, report["aggregation_run_id"])
        self.assertEqual(checked["summary"], report["summary"])
        self.assertEqual(checked["adopted_waves"], report["adopted_waves"])
        self.assertEqual(connection.execute("PRAGMA foreign_key_check").fetchall(), [])

    def test_repeat_reuses_run_and_preserves_every_item(self):
        run_id = self.prepare()
        first = aggregate(self.database, run_id)
        connection = self.connect()
        saved = [tuple(row) for row in connection.execute("SELECT * FROM wave_aggregation_items")]
        repeated = aggregate(self.database, run_id)
        self.assertTrue(repeated["reused"])
        self.assertEqual(first["aggregation_run_id"], repeated["aggregation_run_id"])
        self.assertEqual(saved, [tuple(row) for row in connection.execute("SELECT * FROM wave_aggregation_items")])

    def test_cutoff_does_not_use_future_completions_or_future_keys(self):
        run_id = self.prepare("linked")
        early = aggregate(self.database, run_id, cutoff_sequence=2)
        self.assertEqual(early["disposition_counts"], {"NEVER_COMPLETE": 1})
        self.assertIsNone(early["summary"]["overall"]["first_pips"]["median"])
        before_link = aggregate(self.database, run_id, cutoff_sequence=3)
        self.assertEqual(before_link["disposition_counts"], {"ADOPTED": 1})
        final = aggregate(self.database, run_id)
        self.assertEqual(final["disposition_counts"], {"WAVE_NUMBER_LINK_CANDIDATE": 1, "BASELINE_COMPLETE": 1})
        self.assertEqual(final["summary"]["overall"]["count"], 0)
        self.assertNotEqual(before_link["aggregation_run_id"], final["aggregation_run_id"])
        self.assertEqual(verify_aggregation(self.database, before_link["aggregation_run_id"])["disposition_counts"], {"ADOPTED": 1})

    def test_half_open_endpoint_and_completion_periods(self):
        run_id = self.prepare()
        outside_completion = aggregate(self.database, run_id, end=43200)
        self.assertEqual(outside_completion["disposition_counts"], {"COMPLETION_OUTSIDE_PERIOD": 1})
        outside_endpoint = aggregate(self.database, run_id, start=39600)
        self.assertEqual(outside_endpoint["disposition_counts"], {"END_OUTSIDE_PERIOD": 1})
        with self.assertRaisesRegex(ValueError, "period outside"):
            aggregate(self.database, run_id, start=1)
        with self.assertRaisesRegex(ValueError, "cutoff"):
            aggregate(self.database, run_id, cutoff_sequence=4)

    def test_reappearance_completion_remains_reference(self):
        run_id = self.prepare("reappeared")
        report = aggregate(self.database, run_id)
        self.assertEqual(report["disposition_counts"], {"COMPLETE_AFTER_GAP": 1, "NEVER_COMPLETE": 1})
        self.assertEqual(report["summary"]["overall"]["count"], 0)
        self.assertEqual(report["reference_summary"]["COMPLETE_AFTER_GAP"]["endpoint_in_period"]["count"], 1)

    def test_recompletion_counts_once_and_keeps_reopened_count(self):
        run_id = self.prepare("recomplete")
        report = aggregate(self.database, run_id)
        self.assertEqual(report["summary"]["overall"]["count"], 1)
        wave = report["adopted_waves"][0]
        self.assertEqual(wave["continuous_completion_count"], 2)
        self.assertEqual(wave["first_completion_at"], 43200)
        self.assertEqual(wave["reopen_event_count"], 1)
        self.assertEqual(wave["first"]["pips"], 200)

    def test_failed_publication_rolls_back_all_items_and_retries(self):
        index = collection(self.source)
        imported = import_collection(index, self.database)
        run_id = persist_tracking(self.database, imported["collection_id"])["tracking_run_id"]
        connection = self.connect()
        connection.execute("""CREATE TRIGGER fail_decision BEFORE INSERT ON wave_aggregation_items
            WHEN NEW.leg_id=(SELECT max(id) FROM wave_legs) BEGIN SELECT RAISE(ABORT,'simulated aggregation failure'); END""")
        with self.assertRaisesRegex(sqlite3.IntegrityError, "simulated"):
            aggregate(self.database, run_id)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_aggregation_items").fetchone()[0], 0)
        self.assertEqual(connection.execute("SELECT status FROM wave_aggregation_runs").fetchone()[0], "FAILED")
        connection.execute("DROP TRIGGER fail_decision")
        report = aggregate(self.database, run_id)
        self.assertEqual(report["status"], "READY")
        self.assertEqual(report["saved_items"], 3)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_aggregation_runs").fetchone()[0], 1)

    def test_corrupted_saved_summary_is_rejected_not_replaced(self):
        run_id = self.prepare()
        result = aggregate(self.database, run_id)
        connection = self.connect()
        with connection:
            connection.execute("UPDATE wave_aggregation_runs SET summary_json='{}'")
        with self.assertRaisesRegex(ValueError, "summary differs"):
            verify_aggregation(self.database, result["aggregation_run_id"])
        with self.assertRaisesRegex(ValueError, "summary differs"):
            aggregate(self.database, run_id)
        self.assertEqual(connection.execute("SELECT summary_json FROM wave_aggregation_runs").fetchone()[0], "{}")

    def test_missing_saved_decision_is_not_recreated(self):
        run_id = self.prepare()
        result = aggregate(self.database, run_id)
        connection = self.connect()
        with connection:
            connection.execute("DELETE FROM wave_aggregation_items")
        with self.assertRaisesRegex(ValueError, "missing committed"):
            aggregate(self.database, run_id)
        with self.assertRaisesRegex(ValueError, "missing committed"):
            verify_aggregation(self.database, result["aggregation_run_id"])
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_aggregation_items").fetchone()[0], 0)

    def test_partial_tracking_cannot_be_used_for_main_aggregation(self):
        index = collection(self.source, "failed")
        imported = import_collection(index, self.database)
        tracked = persist_tracking(self.database, imported["collection_id"])
        with self.assertRaisesRegex(ValueError, "READY"):
            aggregate(self.database, tracked["tracking_run_id"])
        self.assertEqual(self.connect().execute("SELECT count(*) FROM wave_aggregation_runs").fetchone()[0], 0)

    def test_percentiles_empty_single_and_interpolated(self):
        self.assertEqual(statistics([])["count"], 0)
        self.assertIsNone(statistics([])["mean"])
        self.assertEqual(statistics([7])["p90"], 7)
        result = statistics([10, 20, 40, 50])
        self.assertEqual((result["p25"], result["median"], result["p75"], result["p90"]), (17.5, 30, 42.5, 47))

    def test_period_arguments_use_server_clock_without_timezone_conversion(self):
        self.assertEqual(parse_time("2026-07-01"), 1782864000)
        self.assertEqual(parse_time("2026-10-01T00:00:00"), 1790812800)
        with self.assertRaisesRegex(ValueError, "without a timezone"):
            parse_time("2026-07-01T00:00:00+09:00")


if __name__ == "__main__":
    unittest.main()
