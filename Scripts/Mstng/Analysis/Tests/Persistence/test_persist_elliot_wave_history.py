"""Verify atomic tracking persistence, immutable replay, evidence and ambiguous links."""

import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from import_elliot_wave_history import connect_database, import_collection
import persist_elliot_wave_history as persistence
from Persistence.test_track_elliot_wave_history import collection, write_rows
from track_elliot_wave_history import track
from verify_elliot_asof_probe import HEADERS, load


class PersistenceTests(unittest.TestCase):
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
        index = collection(self.source, variant)
        result = import_collection(index, self.database)

        return index, result["collection_id"]

    def assert_matches_csv(self, report, index):
        expected = track(index)
        for field in ("states", "events", "wave_number_links", "event_counts", "lost_reason_counts", "reappearance_type_counts"):
            self.assertEqual(report[field], expected[field], field)

    def rewrite(self, anchor, transform):
        prefix = f"series-{anchor}-"
        tables = load(self.source / (prefix + "run.csv"))
        transform(tables)
        for name, rows in tables.items():
            write_rows(self.source / (prefix + name + ".csv"), HEADERS[name], rows)

    def test_all_observations_and_same_version_repeated_rows_are_preserved(self):
        index, identifier = self.prepare()
        report = persistence.persist_tracking(self.database, identifier)
        self.assertEqual(report["status"], "READY")
        self.assert_matches_csv(report, index)
        connection = self.connect()
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_leg_observations").fetchone()[0], 6)
        self.assertEqual(connection.execute("SELECT count(DISTINCT tracker_version_no) FROM wave_leg_observations").fetchone()[0], 1)
        for event in connection.execute("SELECT * FROM wave_events"):
            detail = json.loads(event["detail_json"])
            self.assertEqual(detail["event"], event["event_type"])
            self.assertIsNotNone(event["after_leg_observation_id"])
        verified = persistence.verify_tracking(self.database, report["tracking_run_id"])
        self.assert_matches_csv(verified, index)
        self.assertEqual(connection.execute("PRAGMA foreign_key_check").fetchall(), [])

    def test_resume_and_repeat_preserve_row_ids(self):
        index, identifier = self.prepare("reappeared")
        first = persistence.persist_tracking(self.database, identifier, max_new_observations=1)
        self.assertEqual((first["status"], first["observations"]), ("BUILDING", 1))
        connection = self.connect()
        before = [tuple(row) for row in connection.execute("SELECT * FROM wave_events ORDER BY id")]
        resumed = persistence.persist_tracking(self.database, identifier)
        self.assertEqual((resumed["inserted"], resumed["replayed"]), (2, 1))
        self.assert_matches_csv(resumed, index)
        self.assertEqual([tuple(row) for row in connection.execute("SELECT * FROM wave_events ORDER BY id LIMIT ?", (len(before),))], before)
        repeated = persistence.persist_tracking(self.database, identifier)
        self.assertEqual((repeated["inserted"], repeated["replayed"]), (0, 3))
        self.assertEqual(repeated["stored_counts"], resumed["stored_counts"])

    def test_renumbering_links_reference_before_after_and_lost_event(self):
        index, identifier = self.prepare("renumbered")
        report = persistence.persist_tracking(self.database, identifier)
        self.assert_matches_csv(report, index)
        connection = self.connect()
        row = connection.execute("""SELECT e.event_type,e.before_leg_observation_id,l.from_leg_observation_id,
            e.observation_id,a.observation_id AS target_observation FROM wave_number_links l
            JOIN wave_events e ON e.id=l.lost_event_id JOIN wave_leg_observations a ON a.id=l.to_leg_observation_id""").fetchone()
        self.assertEqual(row["event_type"], "LOST")
        self.assertEqual(row["before_leg_observation_id"], row["from_leg_observation_id"])
        self.assertEqual(row["observation_id"], row["target_observation"])
        self.assertEqual(report["wave_number_link_count"], 1)

    def test_ambiguous_identical_targets_keep_two_distinct_links(self):
        index = collection(self.source, "renumbered")

        def duplicate_h1(tables):
            points = [dict(point, wave_index="1") for point in tables["points"] if point["frame"] == "16385"]
            tables["points"].extend(points)
            tables["legs"].extend([dict(leg, wave_index="1") for leg in list(tables["legs"])])
            tables["frames"][-1]["waves"] = "2"

        self.rewrite(39600, duplicate_h1)
        identifier = import_collection(index, self.database)["collection_id"]
        report = persistence.persist_tracking(self.database, identifier)
        self.assertEqual(report["status"], "PARTIAL")
        self.assert_matches_csv(report, index)
        self.assertEqual(report["wave_number_link_count"], 2)
        connection = self.connect()
        self.assertEqual(connection.execute("SELECT count(DISTINCT to_leg_observation_id) FROM wave_number_links").fetchone()[0], 2)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_leg_observations WHERE identity_status='AMBIGUOUS' AND tracker_version_no IS NULL").fetchone()[0], 6)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_events WHERE event_type='AMBIGUOUS' AND after_leg_observation_id IS NOT NULL").fetchone()[0], 0)
        self.assert_matches_csv(persistence.verify_tracking(self.database, report["tracking_run_id"]), index)

    def test_fifth_wave_stores_corrective_witness_and_rejects_virtual_successor(self):
        index = collection(self.source)

        def add_corrective(tables):
            end = tables["points"][-1]
            origin = dict(end, wave_index="1", point_index="0", elliot_index="0", is_motive="false", is_uptrend="false")
            successor = dict(origin, point_index="1", elliot_index="1", time="32400", price="104", is_peak="false")
            tables["points"].extend([origin, successor])
            tables["frames"][-1]["waves"] = "2"

        self.rewrite(36000, add_corrective)
        self.rewrite(39600, add_corrective)
        self.rewrite(39600, lambda tables: tables["points"][-1].update(is_added="true"))
        identifier = import_collection(index, self.database)["collection_id"]
        report = persistence.persist_tracking(self.database, identifier)
        self.assert_matches_csv(report, index)
        records = self.connect().execute("""SELECT o.is_complete,o.completion_evidence_json FROM wave_leg_observations o
            JOIN wave_legs l ON l.id=o.leg_id WHERE l.wave_number=5 ORDER BY observation_id""").fetchall()
        evidence = json.loads(records[0]["completion_evidence_json"])
        self.assertEqual(evidence["route"], "corrective_wave")
        self.assertIsNotNone(evidence["corrective_origin_row"])
        self.assertEqual(records[1]["is_complete"], 0)
        self.assertIsNone(records[1]["completion_evidence_json"])

    def test_gap_does_not_create_loss_and_missing_rows_do_not_invent_prices(self):
        for variant in ("failed", "gap", "missing"):
            with self.subTest(variant=variant):
                self.source = self.root / variant
                self.source.mkdir()
                index, identifier = self.prepare(variant)
                report = persistence.persist_tracking(self.database, identifier)
                self.assertEqual(report["status"], "PARTIAL")
                self.assertNotIn("LOST", report["event_counts"])
                self.assertIn("GAP", report["event_counts"])
                if variant != "missing":
                    self.assert_matches_csv(report, index)
                if variant != "gap":
                    self.assertEqual(report["stored_counts"]["wave_leg_observations"], 3)
                persistence.verify_tracking(self.database, report["tracking_run_id"])

    def test_write_failure_rolls_back_entire_observation_and_progress(self):
        index, identifier = self.prepare("renumbered")
        connection = self.connect()
        connection.execute("""CREATE TRIGGER fail_leg BEFORE INSERT ON wave_leg_observations
            WHEN NEW.source_leg_row_no=1 AND NEW.observation_id=(SELECT max(id) FROM wave_observations)
            BEGIN SELECT RAISE(ABORT,'simulated tracking failure'); END""")
        with self.assertRaisesRegex(sqlite3.IntegrityError, "simulated"):
            persistence.persist_tracking(self.database, identifier)
        self.assertEqual(tuple(connection.execute("SELECT status,last_committed_sequence_no FROM wave_tracking_runs").fetchone()), ("FAILED", 1))
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_legs").fetchone()[0], 3)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_leg_observations").fetchone()[0], 3)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_number_links").fetchone()[0], 0)
        connection.execute("DROP TRIGGER fail_leg")
        report = persistence.persist_tracking(self.database, identifier)
        self.assertEqual((report["inserted"], report["replayed"]), (1, 1))
        self.assert_matches_csv(report, index)

    def test_stored_event_corruption_is_detected_not_replaced(self):
        index, identifier = self.prepare()
        report = persistence.persist_tracking(self.database, identifier)
        connection = self.connect()
        with connection:
            connection.execute("UPDATE wave_events SET detail_json='{}' WHERE event_sequence_no=1")
        with self.assertRaisesRegex(ValueError, "refusing overwrite"):
            persistence.verify_tracking(self.database, report["tracking_run_id"])
        with self.assertRaisesRegex(ValueError, "refusing overwrite"):
            persistence.persist_tracking(self.database, identifier)
        self.assertEqual(connection.execute("SELECT detail_json FROM wave_events WHERE event_sequence_no=1").fetchone()[0], "{}")

    def test_missing_committed_history_is_not_recreated(self):
        index, identifier = self.prepare()
        report = persistence.persist_tracking(self.database, identifier)
        connection = self.connect()
        with connection:
            connection.execute("DELETE FROM wave_leg_observations WHERE observation_id=(SELECT max(id) FROM wave_observations)")
        with self.assertRaisesRegex(ValueError, "missing committed"):
            persistence.persist_tracking(self.database, identifier)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_leg_observations").fetchone()[0], 3)

    def test_new_tracker_version_coexists_without_modifying_prior_run(self):
        index, identifier = self.prepare("renumbered")
        first = persistence.persist_tracking(self.database, identifier)
        with patch.object(persistence, "TRACKER_VERSION", "WAVE_HISTORY_DB_TEST_V2"):
            second = persistence.persist_tracking(self.database, identifier)
        self.assertNotEqual(first["tracking_run_id"], second["tracking_run_id"])
        self.assertEqual(first["states"], second["states"])
        connection = self.connect()
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_tracking_runs").fetchone()[0], 2)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_number_links").fetchone()[0], 2)
        self.assert_matches_csv(persistence.verify_tracking(self.database, first["tracking_run_id"]), index)

    def test_incomplete_import_is_rejected(self):
        index = collection(self.source)
        identifier = import_collection(index, self.database, max_new_observations=1)["collection_id"]
        with self.assertRaisesRegex(ValueError, "not complete"):
            persistence.persist_tracking(self.database, identifier)
        self.assertEqual(self.connect().execute("SELECT count(*) FROM wave_tracking_runs").fetchone()[0], 0)


if __name__ == "__main__":
    unittest.main()
