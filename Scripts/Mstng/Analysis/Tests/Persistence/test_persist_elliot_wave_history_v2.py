"""Regress identity V2 persistence, provenance, legacy protection and V3 aggregation."""

import json
import csv
from pathlib import Path
import shutil
import sqlite3
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import aggregate_elliot_wave_history_v2 as old_aggregate
import aggregate_elliot_wave_history_v3 as aggregate
from import_elliot_wave_history import INDEX_FIELDS, import_collection
from elliot_wave_identity_database import connect_database
import persist_elliot_wave_history as old_tracking
import persist_elliot_wave_history_v2 as tracking
from Aggregate.test_aggregate_elliot_wave_history import observed_collection
from Aggregate.test_resolve_elliot_wave_candidates import copied_points, duplicate
from Persistence.test_track_elliot_wave_history import collection, write_rows
from verify_elliot_asof_probe import HEADERS, load


class IdentityPersistenceTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.source = self.root / 'source'
        self.source.mkdir()
        self.database = self.root / 'new.sqlite'
        self.index = observed_collection(self.source)

    def connect(self, database=None):
        connection = connect_database(database or self.database)
        self.addCleanup(connection.close)
        return connection

    def edit(self, anchor, change):
        tables = load(self.source / f'series-{anchor}-run.csv')
        change(tables)
        for role, rows in tables.items():
            write_rows(self.source / f'series-{anchor}-{role}.csv', HEADERS[role], rows)

    def imported(self, expected_status='READY'):
        result = import_collection(self.index, self.database)
        self.assertEqual(result['status'], expected_status)
        return result['collection_id']

    def test_mixed_then_single_completes_once_and_preserves_all_sources(self):
        self.edit(36000, duplicate)
        self.edit(39600, lambda tables: duplicate(tables, 3))
        identifier = self.imported()
        saved = tracking.persist_tracking(self.database, identifier)
        self.assertEqual(saved['event_counts'], {'DISCOVERED': 1, 'COMPLETED': 1})
        self.assertEqual(saved['resolution_counts'], {'COALESCED': 2, 'SINGLE': 1})
        db = self.connect()
        rows = list(db.execute('SELECT * FROM wave_candidate_resolutions ORDER BY observation_id'))
        self.assertEqual([row['raw_candidate_count'] for row in rows], [2, 3, 1])
        self.assertEqual([row['confirmed_state'] for row in rows], ['MIXED', 'MIXED', 'UNCONFIRMED'])
        for row in rows:
            members = json.loads(row['members_json'])
            self.assertEqual(len(members), row['raw_candidate_count'])
            self.assertEqual(len({member['logical_leg_observation_id'] for member in members}), 1)
            self.assertEqual(len({member['source_leg_row_no'] for member in members}), len(members))
        checked = tracking.verify_tracking(self.database, saved['tracking_run_id'])
        self.assertEqual(checked['events'], saved['events'])
        result = aggregate.aggregate(self.database, saved['tracking_run_id'])
        self.assertEqual(result['disposition_counts'], {'ADOPTED': 1})
        self.assertEqual(result['adopted_waves'][0]['first_completion_at'], 43200)
        self.assertEqual(aggregate.verify_aggregation(self.database, result['aggregation_run_id'])['summary'], result['summary'])
        self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(), [])

    def test_complete_equivalent_candidates_preserve_each_witness(self):
        self.edit(43200, duplicate)
        tracked = tracking.persist_tracking(self.database, self.imported())
        row = self.connect().execute("SELECT * FROM wave_candidate_resolutions WHERE resolution_kind='COALESCED'").fetchone()
        witnesses = [member['completion_evidence'] for member in json.loads(row['members_json'])]
        self.assertTrue(all(witness is not None for witness in witnesses))
        self.assertNotEqual(witnesses[0]['successor_row'], witnesses[1]['successor_row'])
        self.assertEqual(aggregate.aggregate(self.database, tracked['tracking_run_id'])['summary']['overall']['count'], 1)

    def test_resume_and_repeat_preserve_ids_and_provenance(self):
        self.edit(36000, duplicate)
        identifier = self.imported()
        tracking.persist_tracking(self.database, identifier, max_new_observations=1)
        db = self.connect()
        first = [tuple(row) for row in db.execute('SELECT * FROM wave_candidate_resolutions')]
        result = tracking.persist_tracking(self.database, identifier)
        self.assertEqual((result['inserted'], result['replayed']), (2, 1))
        self.assertEqual([tuple(row) for row in db.execute('SELECT * FROM wave_candidate_resolutions LIMIT 1')], first)
        repeat = tracking.persist_tracking(self.database, identifier)
        self.assertEqual((repeat['inserted'], repeat['replayed']), (0, 3))
        self.assertTrue(aggregate.aggregate(self.database, result['tracking_run_id'])['status'] == 'READY')

    def test_provenance_failure_rolls_back_whole_observation(self):
        identifier = self.imported()
        tracking.persist_tracking(self.database, identifier, max_new_observations=1)
        db = self.connect()
        db.execute("CREATE TRIGGER fail_resolution BEFORE INSERT ON wave_candidate_resolutions BEGIN SELECT RAISE(ABORT,'simulated provenance failure'); END")
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'simulated'):
            tracking.persist_tracking(self.database, identifier)
        self.assertEqual(tuple(db.execute('SELECT status,last_committed_sequence_no FROM wave_tracking_runs').fetchone()), ('FAILED', 1))
        self.assertEqual(db.execute('SELECT count(*) FROM wave_leg_observations').fetchone()[0], 1)
        db.execute('DROP TRIGGER fail_resolution')
        self.assertEqual(tracking.persist_tracking(self.database, identifier)['status'], 'READY')

    def test_tampered_provenance_blocks_verification_and_aggregation(self):
        self.edit(36000, duplicate)
        tracked = tracking.persist_tracking(self.database, self.imported())
        db = self.connect()
        with db:
            db.execute("UPDATE wave_candidate_resolutions SET members_json='[]' WHERE id=1")
        for action in (lambda: tracking.verify_tracking(self.database, tracked['tracking_run_id']),
                       lambda: aggregate.aggregate(self.database, tracked['tracking_run_id'])):
            with self.assertRaisesRegex(ValueError, 'refusing overwrite'):
                action()

    def test_conflicting_completion_or_label_still_blocks_aggregation(self):
        def conflict(tables):
            duplicate(tables)
            copied_points(tables)[1]['sub_label'] = 'different'
        self.edit(39600, conflict)
        tracked = tracking.persist_tracking(self.database, self.imported())
        self.assertEqual(tracked['event_counts']['AMBIGUOUS'], 1)
        self.assertEqual(tracking.verify_tracking(self.database, tracked['tracking_run_id'])['verification_status'], 'OK')
        with self.assertRaisesRegex(ValueError, 'ambiguous'):
            aggregate.aggregate(self.database, tracked['tracking_run_id'])

    def test_existing_tracking_database_is_not_migrated(self):
        identifier = self.imported()
        old = old_tracking.persist_tracking(self.database, identifier)
        before = self.database.read_bytes()
        with self.assertRaisesRegex(ValueError, 'raw-only'):
            tracking.persist_tracking(self.database, identifier)
        self.assertEqual(self.database.read_bytes(), before)
        self.assertEqual(old_tracking.verify_tracking(self.database, old['tracking_run_id'])['verification_status'], 'OK')

    def test_unaffected_aggregation_matches_legacy_and_old_verifier_still_works(self):
        identifier = self.imported()
        old_db = self.root / 'old.sqlite'
        shutil.copyfile(self.database, old_db)
        old = old_tracking.persist_tracking(old_db, identifier)
        previous = old_aggregate.aggregate(old_db, old['tracking_run_id'])
        new = tracking.persist_tracking(self.database, identifier)
        current = aggregate.aggregate(self.database, new['tracking_run_id'])
        for field in ('summary', 'reference_summary', 'adopted_waves', 'quality'):
            self.assertEqual(current[field], previous[field], field)
        self.assertEqual(old_aggregate.verify_aggregation(old_db, previous['aggregation_run_id'])['summary'], previous['summary'])

    def test_renumbering_targets_keep_source_members(self):
        # Use a separate source so observed_collection's files cannot leak in.
        self.source = self.root / 'renumbered'
        self.source.mkdir()
        self.index = collection(self.source, 'renumbered')
        self.edit(39600, duplicate)
        tracked = tracking.persist_tracking(self.database, self.imported())
        self.assertEqual(tracked['wave_number_link_count'], 1)
        self.assertNotIn('AMBIGUOUS', tracked['event_counts'])
        self.assertEqual(tracking.verify_tracking(self.database, tracked['tracking_run_id'])['verification_status'], 'OK')
        self.assertEqual(self.connect().execute("SELECT count(*) FROM wave_candidate_resolutions WHERE resolution_kind='COALESCED'").fetchone()[0], 3)

    def test_gap_between_equivalent_candidates_does_not_promote_completion(self):
        self.edit(36000, duplicate)
        self.edit(43200, duplicate)
        def late(tables):
            tables['run'][0].update(evaluated_time='39690', delay_seconds='90', tick_msc='39690000')
        self.edit(39600, late)
        with self.index.open(encoding='utf-8', newline='') as stream:
            entries = list(csv.DictReader(stream))
        entries[1]['evaluated_time'] = '39690'
        write_rows(self.index, INDEX_FIELDS, entries)
        tracked = tracking.persist_tracking(self.database, self.imported('PARTIAL'))
        self.assertEqual(tracked['event_counts'].get('COMPLETED', 0), 0)
        self.assertEqual(tracked['event_counts']['COMPLETE_AFTER_GAP'], 1)
        result = aggregate.aggregate(self.database, tracked['tracking_run_id'])
        self.assertEqual(result['disposition_counts'], {'COMPLETE_AFTER_GAP': 1})
        self.assertEqual(aggregate.verify_aggregation(self.database, result['aggregation_run_id'])['quality'], result['quality'])

    def test_cutoff_does_not_use_future_completion(self):
        self.edit(36000, duplicate)
        tracked = tracking.persist_tracking(self.database, self.imported())
        before = aggregate.aggregate(self.database, tracked['tracking_run_id'], cutoff_sequence=2)
        after = aggregate.aggregate(self.database, tracked['tracking_run_id'], cutoff_sequence=3)
        self.assertEqual(before['disposition_counts'], {'NEVER_COMPLETE': 1})
        self.assertEqual(after['disposition_counts'], {'ADOPTED': 1})

    def test_unknown_extension_table_is_rejected(self):
        tracked = tracking.persist_tracking(self.database, self.imported())
        self.connect().execute('CREATE TABLE foreign_table(value TEXT)')
        with self.assertRaisesRegex(ValueError, 'unsupported database schema'):
            tracking.verify_tracking(self.database, tracked['tracking_run_id'])


if __name__ == '__main__':
    unittest.main()
