"""Exercise immutable imports, restoration, interrupted writes and database boundaries."""

import base64
from pathlib import Path
import shutil
import sqlite3
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import import_elliot_wave_history as importer
from import_elliot_wave_history import (
    APPLICATION_ID, TABLES, connect_database, import_collection, read_observations,
    restore_collection, verify_collection,
)
from Persistence.test_track_elliot_wave_history import collection
from verify_elliot_asof_probe import load


class ImportTests(unittest.TestCase):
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

    def test_roundtrip_preserves_every_field_and_order(self):
        index = collection(self.source)
        result = import_collection(index, self.database)
        self.assertEqual((result["status"], result["inserted"]), ("READY", 2))
        report = verify_collection(self.database, result["collection_id"])
        self.assertEqual(report["successful"], 2)
        connection = self.connect()
        self.assertEqual({row[0] for row in connection.execute("SELECT name FROM sqlite_master WHERE type='table'")}, TABLES)
        for row, payload in read_observations(connection, result["collection_id"]):
            self.assertEqual(payload["tables"], load(self.source / payload["index"]["run_file"]))
            self.assertEqual(row["validation_status"], "OK")
        destination = self.root / "restored"
        restored = restore_collection(self.database, result["collection_id"], destination)
        self.assertTrue(Path(restored["index"]).exists())
        for anchor in (36000, 39600):
            name = f"series-{anchor}-run.csv"
            self.assertEqual(load(self.source / name), load(destination / name))
        with self.assertRaises(FileExistsError):
            restore_collection(self.database, result["collection_id"], destination)

    def test_repeat_and_relocated_sources_do_not_duplicate(self):
        index = collection(self.source)
        first = import_collection(index, self.database)
        moved = self.root / "moved"
        shutil.copytree(self.source, moved)
        again = import_collection(moved / index.name, self.database)
        self.assertEqual(first["source_hash"], again["source_hash"])
        self.assertEqual(first["collection_id"], again["collection_id"])
        self.assertEqual((again["inserted"], again["reused"], again["observations"]), (0, 2, 2))

    def test_bounded_import_resumes_and_preserves_ids(self):
        index = collection(self.source)
        first = import_collection(index, self.database, max_new_observations=1)
        self.assertEqual((first["status"], first["observations"]), ("IMPORTING", 1))
        connection = self.connect()
        saved = tuple(connection.execute("SELECT * FROM wave_observations").fetchone())
        again = import_collection(index, self.database)
        self.assertEqual((again["status"], again["inserted"], again["reused"]), ("READY", 1, 1))
        self.assertEqual(tuple(connection.execute("SELECT * FROM wave_observations ORDER BY id").fetchone()), saved)

    def test_missing_and_empty_tables_remain_distinct(self):
        index = collection(self.source, "missing")
        missing = import_collection(index, self.database)
        self.assertEqual((missing["status"], missing["failed"]), ("PARTIAL", 1))
        connection = self.connect()
        payload = list(read_observations(connection, missing["collection_id"]))[-1][1]
        self.assertIsNone(payload["tables"]["points"])
        self.assertEqual(payload["read_errors"][0]["code"], "MISSING")
        with self.assertRaisesRegex(ValueError, "READY"):
            restore_collection(self.database, missing["collection_id"], self.root / "bad-export")
        header = (self.source / "series-36000-points.csv").read_bytes().splitlines()[0]
        (self.source / "series-39600-points.csv").write_bytes(header + b"\r\n")
        empty = import_collection(index, self.database)
        self.assertNotEqual(empty["collection_id"], missing["collection_id"])
        payload = list(read_observations(connection, empty["collection_id"]))[-1][1]
        self.assertEqual(payload["tables"]["points"], [])
        self.assertEqual(empty["failed"], 1)

    def test_malformed_bytes_are_retained(self):
        index = collection(self.source)
        broken = b"\xff\xfe\x00broken"
        (self.source / "series-39600-points.csv").write_bytes(broken)
        result = import_collection(index, self.database)
        payload = list(read_observations(self.connect(), result["collection_id"]))[-1][1]
        self.assertEqual(result["status"], "PARTIAL")
        self.assertIsNone(payload["tables"]["points"])
        self.assertEqual(base64.b64decode(payload["invalid_csv_base64"]["points"]), broken)

    def test_analysis_failure_and_gap_are_not_successes(self):
        for variant in ("failed", "gap", "invalid_closed_bar"):
            with self.subTest(variant=variant):
                index = collection(self.source, variant)
                result = import_collection(index, self.database)
                self.assertEqual((result["status"], result["failed"]), ("PARTIAL", 1))
                self.assertEqual(verify_collection(self.database, result["collection_id"])["failed"], 1)

    def test_mixed_analysis_settings_fail_collection(self):
        index = collection(self.source, "mixed")
        with self.assertRaisesRegex(ValueError, "mixes"):
            import_collection(index, self.database)
        connection = self.connect()
        self.assertEqual(connection.execute("SELECT import_status FROM wave_collections").fetchone()[0], "FAILED")
        self.assertEqual(connection.execute("SELECT error_code FROM wave_observations ORDER BY sequence_no DESC").fetchone()[0], "MIXED_COHORT")

    def test_duplicate_anchor_marks_failed_without_observations(self):
        index = collection(self.source)
        text = index.read_text(encoding="utf-8").replace("39600", "36000")
        index.write_text(text, encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate"):
            import_collection(index, self.database)
        connection = self.connect()
        self.assertEqual(connection.execute("SELECT import_status FROM wave_collections").fetchone()[0], "FAILED")
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_observations").fetchone()[0], 0)

    def test_unsafe_filename_fails_preflight(self):
        index = collection(self.source)
        index.write_text(index.read_text().replace("series-36000-run.csv", "../series-36000-run.csv"))
        with self.assertRaisesRegex(ValueError, "unsafe"):
            import_collection(index, self.database)
        self.assertFalse(self.database.exists())

    def test_foreign_future_and_missing_databases_are_not_modified(self):
        connection = sqlite3.connect(self.database)
        try:
            connection.execute("CREATE TABLE operational_data (id INTEGER)")
            connection.commit()
        finally:
            connection.close()
        original = self.database.read_bytes()
        with self.assertRaisesRegex(ValueError, "unsupported"):
            connect_database(self.database)
        self.assertEqual(self.database.read_bytes(), original)
        future = self.root / "future.sqlite"
        connection = connect_database(future)
        connection.execute("PRAGMA user_version=2")
        connection.close()
        original = future.read_bytes()
        with self.assertRaisesRegex(ValueError, "unsupported"):
            connect_database(future)
        self.assertEqual(future.read_bytes(), original)
        with self.assertRaises(sqlite3.OperationalError):
            connect_database(self.root / "absent.sqlite", readonly=True)
        self.assertFalse((self.root / "absent.sqlite").exists())

    def test_corrupted_payload_is_never_overwritten(self):
        index = collection(self.source)
        result = import_collection(index, self.database)
        connection = self.connect()
        with connection:
            connection.execute("UPDATE wave_observations SET payload_json='{}' WHERE sequence_no=1")
        with self.assertRaisesRegex(ValueError, "hash mismatch"):
            verify_collection(self.database, result["collection_id"])
        with self.assertRaisesRegex(ValueError, "refusing overwrite"):
            import_collection(index, self.database)
        self.assertEqual(connection.execute("SELECT payload_json FROM wave_observations WHERE sequence_no=1").fetchone()[0], "{}")

    def test_transaction_failure_leaves_resumable_prefix(self):
        index = collection(self.source)
        connection = self.connect()
        connection.execute("""CREATE TRIGGER reject_second BEFORE INSERT ON wave_observations
            WHEN NEW.sequence_no=2 BEGIN SELECT RAISE(ABORT,'simulated write failure'); END""")
        with self.assertRaisesRegex(sqlite3.IntegrityError, "simulated"):
            import_collection(index, self.database)
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_observations").fetchone()[0], 1)
        self.assertEqual(connection.execute("SELECT import_status FROM wave_collections").fetchone()[0], "FAILED")
        connection.execute("DROP TRIGGER reject_second")
        resumed = import_collection(index, self.database)
        self.assertEqual((resumed["status"], resumed["inserted"], resumed["reused"]), ("READY", 1, 1))

    def test_source_changes_during_import_are_rejected(self):
        index = collection(self.source)
        original_reader = importer.read_payload

        def change_next_source(root, item):
            payload = original_reader(root, item)
            if item["index"]["anchor_time"] == "36000":
                target = self.source / "series-39600-points.csv"
                target.write_bytes(target.read_bytes() + b"\r\n")

            return payload

        with patch.object(importer, "read_payload", side_effect=change_next_source):
            with self.assertRaisesRegex(ValueError, "source changed"):
                import_collection(index, self.database)
        connection = self.connect()
        self.assertEqual(connection.execute("SELECT import_status FROM wave_collections").fetchone()[0], "FAILED")
        self.assertEqual(connection.execute("SELECT count(*) FROM wave_observations").fetchone()[0], 1)

    def test_changed_importer_provenance_does_not_reclassify_saved_data(self):
        index = collection(self.source)
        import_collection(index, self.database)
        connection = self.connect()
        with connection:
            connection.execute("UPDATE wave_collections SET provenance_json='{}'")
        with self.assertRaisesRegex(ValueError, "importer/validator changed"):
            import_collection(index, self.database)
        self.assertEqual(connection.execute("SELECT import_status FROM wave_collections").fetchone()[0], "READY")

    def test_read_verification_checks_metadata_in_addition_to_payload_hash(self):
        result = import_collection(collection(self.source), self.database)
        connection = self.connect()
        with connection:
            connection.execute("UPDATE wave_observations SET evaluated_time=evaluated_time+1 WHERE sequence_no=1")
        with self.assertRaisesRegex(ValueError, "metadata mismatch"):
            verify_collection(self.database, result["collection_id"])

    def test_cross_collection_and_cross_tracking_references_rejected(self):
        index = collection(self.source)
        first = import_collection(index, self.database)
        second = import_collection(collection(self.source, "renumbered"), self.database)
        connection = self.connect()
        with connection:
            for identifier in (first["collection_id"], second["collection_id"]):
                connection.execute("""INSERT INTO wave_tracking_runs
                    (collection_id,tracker_version,tracker_source_hash,tracking_config_hash,completion_policy_version,status)
                    VALUES (?,'1','source','config','complete','BUILDING')""", (identifier,))
            runs = connection.execute("SELECT id,collection_id FROM wave_tracking_runs ORDER BY id").fetchall()
            leg_id = connection.execute("""INSERT INTO wave_legs (tracking_run_id,timeframe,direction,wave_number,start_time,legacy_key)
                VALUES (?,16385,'UP',1,3600,'H1:UP:1:3600')""", (runs[1]["id"],)).lastrowid
        other_observation = connection.execute("SELECT id FROM wave_observations WHERE collection_id=? LIMIT 1", (runs[1]["collection_id"],)).fetchone()[0]
        this_observation = connection.execute("SELECT id FROM wave_observations WHERE collection_id=? LIMIT 1", (runs[0]["collection_id"],)).fetchone()[0]
        with self.assertRaises(sqlite3.IntegrityError), connection:
            connection.execute("""INSERT INTO wave_events (collection_id,tracking_run_id,event_sequence_no,observation_id,event_type,detail_version,detail_json)
                VALUES (?,?,1,?,'GAP',1,'{}')""", (runs[0]["collection_id"], runs[0]["id"], other_observation))
        with self.assertRaises(sqlite3.IntegrityError), connection:
            connection.execute("""INSERT INTO wave_events (collection_id,tracking_run_id,event_sequence_no,observation_id,leg_id,event_type,detail_version,detail_json)
                VALUES (?,?,1,?,?,'DISCOVERED',1,'{}')""", (runs[0]["collection_id"], runs[0]["id"], this_observation, leg_id))
        with self.assertRaises(sqlite3.IntegrityError), connection:
            connection.execute("DELETE FROM wave_collections WHERE id=?", (first["collection_id"],))
        self.assertEqual(connection.execute("PRAGMA foreign_key_check").fetchall(), [])
        self.assertEqual(connection.execute("PRAGMA application_id").fetchone()[0], APPLICATION_ID)


if __name__ == "__main__":
    unittest.main()
