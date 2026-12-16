"""Check source binding, atomic registration and cross-run constraints of the subwave DB."""

import json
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

import persist_elliot_subwave_history as store
from import_elliot_wave_history import import_collection, connect_database as connect_parent
from Persistence.test_track_elliot_wave_history import collection


class SubwaveSourceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.csv = self.root / 'csv'
        self.csv.mkdir()
        self.source = self.root / 'parent.sqlite'
        self.database = self.root / 'subwave.sqlite'

    def prepare(self, variant='normal'):
        return import_collection(collection(self.csv, variant), self.source)['collection_id']

    def connect(self, readonly=False):
        connection = store.connect_database(self.database, readonly=readonly)
        self.addCleanup(connection.close)
        return connection

    def test_register_roundtrip_preserves_references_without_payload_copy(self):
        source_id = self.prepare()
        before = self.source.read_bytes()
        result = store.register_source(self.source, self.database, source_id)
        self.assertEqual((result['status'], result['data_quality'], result['inserted']), ('READY','READY',2))
        connection = self.connect()
        tables = {row[0] for row in connection.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        self.assertEqual(tables, store.TABLES)
        self.assertEqual(connection.execute('PRAGMA application_id').fetchone()[0], 0x454C5357)
        self.assertEqual(connection.execute('PRAGMA user_version').fetchone()[0], 1)
        columns = {row['name'] for row in connection.execute('PRAGMA table_info(subwave_source_observations)')}
        self.assertNotIn('payload_json', columns)
        for table in tables - {'subwave_sources','subwave_source_observations'}:
            self.assertEqual(connection.execute(f'SELECT count(*) FROM {table}').fetchone()[0], 0)
        expected, observations = store.read_source(self.source, source_id)
        saved, actual = store.check_internal(connection, result['source_id'])
        store.compare_source(saved, actual, expected, observations)
        verified = store.verify_source(self.database, result['source_id'], self.source)
        self.assertEqual(verified['verification_scope'], 'SOURCE_REPLAY')
        self.assertEqual(self.source.read_bytes(), before)
        with self.assertRaisesRegex(ValueError, 'unsupported'):
            connect_parent(self.database, readonly=True)

    def test_repeat_and_relocation_preserve_all_saved_ids_and_bytes(self):
        self.prepare()
        first = store.register_source(self.source, self.database)
        saved = self.database.read_bytes()
        relocated = self.root/'relocated.sqlite'
        shutil.copyfile(self.source, relocated)
        repeated = store.register_source(relocated, self.database)
        self.assertEqual((repeated['inserted'],repeated['reused']), (0,2))
        self.assertEqual(repeated['source_id'], first['source_id'])
        self.assertEqual(repeated['source_binding_hash'], first['source_binding_hash'])
        self.assertEqual(self.database.read_bytes(), saved)

    def test_partial_sources_retain_error_metadata_and_success_is_not_gap_free(self):
        self.prepare('failed')
        result = store.register_source(self.source, self.database)
        self.assertEqual((result['status'],result['data_quality'],result['successful'],result['failed']), ('READY','PARTIAL',1,1))
        connection = self.connect()
        row = connection.execute('SELECT * FROM subwave_source_observations WHERE sequence_no=2').fetchone()
        self.assertEqual(row['validation_status'],'ERROR')
        self.assertIn('ANALYSIS_FAILED',row['error_detail'])
        self.assertEqual(store.verify_source(self.database,result['source_id'],self.source)['failed'],1)

    def test_internal_check_does_not_claim_source_replay(self):
        self.prepare()
        result = store.register_source(self.source, self.database)
        self.source.unlink()
        self.assertEqual(store.verify_source(self.database,result['source_id'])['verification_scope'],'INTERNAL')
        with self.assertRaises(sqlite3.OperationalError):
            store.verify_source(self.database,result['source_id'],self.source)
        self.assertFalse(self.source.exists())
        reader = self.connect(readonly=True)
        with self.assertRaises(sqlite3.OperationalError):
            reader.execute("UPDATE subwave_sources SET original_path_hint='changed'")

    def test_metadata_tampering_and_missing_rows_are_rejected_without_repair(self):
        self.prepare()
        result = store.register_source(self.source,self.database)
        connection = self.connect()
        with connection:
            connection.execute('UPDATE subwave_source_observations SET closed_bar_time=1 WHERE sequence_no=2')
        before = self.database.read_bytes()
        for action in (lambda:store.verify_source(self.database,result['source_id']),
                       lambda:store.register_source(self.source,self.database)):
            with self.assertRaisesRegex(ValueError,'binding hash mismatch'):
                action()
        self.assertEqual(self.database.read_bytes(),before)
        with connection:
            connection.execute('DELETE FROM subwave_source_observations WHERE sequence_no=2')
        with self.assertRaisesRegex(ValueError,'count differs'):
            store.verify_source(self.database,result['source_id'])

    def test_corrupted_binding_is_not_hidden_by_a_new_registration(self):
        self.prepare()
        store.register_source(self.source,self.database)
        connection = self.connect()
        with connection:
            connection.execute("UPDATE subwave_sources SET source_binding_hash='corrupt'")
        before = self.database.read_bytes()
        with self.assertRaisesRegex(ValueError,'binding hash mismatch'):
            store.register_source(self.source,self.database)
        self.assertEqual(self.database.read_bytes(),before)

    def test_different_original_observation_ids_create_distinct_binding(self):
        self.prepare()
        first = store.register_source(self.source,self.database)
        relocated = self.root/'reimported.sqlite'
        shutil.copyfile(self.source,relocated)
        connection = sqlite3.connect(relocated)
        with connection:
            connection.execute('UPDATE wave_observations SET id=id+100')
        connection.close()
        second = store.register_source(relocated,self.database)
        self.assertNotEqual(first['source_id'],second['source_id'])
        self.assertNotEqual(first['source_binding_hash'],second['source_binding_hash'])
        self.assertEqual(second['inserted'],2)
        with self.assertRaisesRegex(ValueError,'source differs'):
            store.verify_source(self.database,first['source_id'],relocated)

    def test_registration_failure_rolls_back_every_reference_and_can_retry(self):
        self.prepare()
        insert = store.insert_observation
        def interrupt(connection, source_id, observation):
            if observation['sequence_no']==2:
                raise RuntimeError('simulated interruption')
            insert(connection, source_id, observation)
        with patch.object(store,'insert_observation',side_effect=interrupt):
            with self.assertRaisesRegex(RuntimeError,'simulated'):
                store.register_source(self.source,self.database)
        connection = self.connect()
        self.assertEqual(connection.execute('SELECT count(*) FROM subwave_sources').fetchone()[0],0)
        self.assertEqual(connection.execute('SELECT count(*) FROM subwave_source_observations').fetchone()[0],0)
        self.assertEqual(store.register_source(self.source,self.database)['inserted'],2)

    def test_corrupt_source_fails_before_destination_creation(self):
        self.prepare()
        connection = sqlite3.connect(self.source)
        with connection:
            connection.execute("UPDATE wave_observations SET payload_json='{}' WHERE sequence_no=1")
        connection.close()
        before = self.source.read_bytes()
        with self.assertRaisesRegex(ValueError,'hash mismatch'):
            store.register_source(self.source,self.database)
        self.assertEqual(self.source.read_bytes(),before)
        self.assertFalse(self.database.exists())

    def test_source_failure_reason_must_match_validator(self):
        self.prepare('failed')
        connection = sqlite3.connect(self.source)
        with connection:
            connection.execute("UPDATE wave_observations SET error_detail='[]' WHERE sequence_no=2")
        connection.close()
        with self.assertRaisesRegex(ValueError,'stored error differs'):
            store.register_source(self.source,self.database)
        self.assertFalse(self.database.exists())

    def test_incomplete_and_non_h1_sources_are_rejected(self):
        self.prepare()
        connection = sqlite3.connect(self.source)
        with connection:
            connection.execute("UPDATE wave_collections SET import_status='IMPORTING'")
        with self.assertRaisesRegex(ValueError,'not complete'):
            store.register_source(self.source,self.database)
        with connection:
            connection.execute("UPDATE wave_collections SET import_status='READY'")
            cohort = json.loads(connection.execute('SELECT cohort_json FROM wave_collections').fetchone()[0])
            cohort['tester_period']='5'
            connection.execute('UPDATE wave_collections SET cohort_json=?',(json.dumps(cohort),))
        connection.close()
        with self.assertRaisesRegex(ValueError,'H1 source'):
            store.register_source(self.source,self.database)
        self.assertFalse(self.database.exists())

    def test_same_file_aliases_foreign_future_and_absent_databases_are_safe(self):
        self.prepare()
        before = self.source.read_bytes()
        with self.assertRaisesRegex(ValueError,'must be different'):
            store.register_source(self.source,self.source)
        with self.assertRaisesRegex(ValueError,'unsupported'):
            store.connect_database(self.source)
        self.assertEqual(self.source.read_bytes(),before)
        alias = self.root/'alias.sqlite'
        try:
            alias.hardlink_to(self.source)
        except OSError:
            pass
        else:
            with self.assertRaisesRegex(ValueError,'must be different'):
                store.register_source(self.source,alias)
            self.assertEqual(self.source.read_bytes(),before)
        connection = self.connect()
        connection.execute('PRAGMA user_version=2')
        saved = self.database.read_bytes()
        with self.assertRaisesRegex(ValueError,'unsupported'):
            store.connect_database(self.database)
        self.assertEqual(self.database.read_bytes(),saved)
        missing = self.root/'absent.sqlite'
        with self.assertRaises(sqlite3.OperationalError):
            store.connect_database(missing,readonly=True)
        self.assertFalse(missing.exists())


    def test_cross_source_and_cross_run_references_are_rejected(self):
        self.prepare()
        first = store.register_source(self.source,self.database)['source_id']
        other = self.root/'other.sqlite'
        shutil.copyfile(self.source,other)
        raw = sqlite3.connect(other)
        with raw:
            raw.execute('UPDATE wave_observations SET id=id+100')
        raw.close()
        second = store.register_source(other,self.database)['source_id']
        connection = self.connect()
        def insert(table, **values):
            return connection.execute(f"INSERT INTO {table} ({','.join(values)}) VALUES ({','.join('?' for _ in values)})",tuple(values.values())).lastrowid
        def run(source, config):
            return insert('subwave_tracking_runs',source_id=source,policy_version='V3',implementation_hash='test',implementation_json='{}',config_hash=config,config_json='{}',status='BUILDING',data_quality='READY')
        def key(run_id):
            return insert('subwave_keys',tracking_run_id=run_id,timeframe=16385,direction='UP',parent_number=1,parent_start_time=1,sub_label='i',sub_start_time=1,legacy_key='H1:UP:1:1:sub:i:1')
        run1, run2 = run(first,'one'), run(first,'two')
        key1, key2 = key(run1), key(run2)
        obs1 = connection.execute('SELECT id FROM subwave_source_observations WHERE source_id=? ORDER BY sequence_no',(first,)).fetchone()[0]
        obs2 = connection.execute('SELECT id FROM subwave_source_observations WHERE source_id=? ORDER BY sequence_no',(second,)).fetchone()[0]
        candidate = dict(source_id=first,tracking_run_id=run1,observation_id=obs1,key_id=key1,candidate_ordinal=0,key_candidate_ordinal=0,key_candidate_count=1,
                         start_time=1,end_time=2,start_price='1',end_price='2',pip_size='0.01',pips='100',parent_sequence_json='["i","ii","iii"]',
                         candidate_status='OBSERVED',is_complete=1,completion_reason='INTERNAL',successor_kind='INTERNAL',start_point_row=0,end_point_row=1,
                         successor_point_row=2,candidate_json='{}',candidate_hash='test')
        for changes in ({'observation_id':obs2},{'key_id':key2},{'source_id':second}):
            with self.assertRaises(sqlite3.IntegrityError):
                insert('subwave_candidate_observations',**dict(candidate,**changes))
        candidate_id = insert('subwave_candidate_observations',**candidate)
        with self.assertRaises(sqlite3.IntegrityError):
            insert('subwave_candidate_observations',**candidate)
        first_id = insert('subwave_first_completions',source_id=first,tracking_run_id=run1,key_id=key1,observation_id=obs1,candidate_id=candidate_id,
                          completion_kind='OBSERVED_TRANSITION',first_values_json='{}')
        with self.assertRaisesRegex(sqlite3.IntegrityError,'immutable'):
            connection.execute("UPDATE subwave_first_completions SET first_values_json='changed' WHERE id=?",(first_id,))
        with self.assertRaises(sqlite3.IntegrityError):
            insert('subwave_geometry_links',tracking_run_id=run2,key_id=key2,geometry_key='[]',first_candidate_id=candidate_id)
        with self.assertRaises(sqlite3.IntegrityError):
            insert('subwave_events',source_id=first,tracking_run_id=run1,observation_id=obs2,key_id=key1,event_sequence_no=1,event_type='UPDATED',detail_json='{}')
        with self.assertRaises(sqlite3.IntegrityError):
            insert('subwave_gaps',source_id=first,tracking_run_id=run1,detected_observation_id=obs2,gap_sequence_no=1,lower_time=1,upper_time=2,lower_inclusive=1,upper_inclusive=1,reason='test')
        self.assertFalse(connection.execute('PRAGMA foreign_key_check').fetchall())
        connection.rollback()


if __name__ == '__main__':
    unittest.main()
