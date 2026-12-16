"""Protect Run isolation, immutable evidence and exact statistics in ELFW."""
from pathlib import Path
import json
import sqlite3
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

from elliot_frame_wave_database import initialize,insert,connect_database
from persist_elliot_frame_wave_history import exact_statistics
from replay_elliot_frame_wave_history import load_bundle
from study_h4_from_saved_points import file_hash,POLICY_NAME
from study_elliot_subwaves import POLICY


class FrameStorageTests(unittest.TestCase):
    def setUp(self):
        self.connection = sqlite3.connect(':memory:')
        self.connection.row_factory = sqlite3.Row
        self.connection.execute('PRAGMA foreign_keys=ON')
        initialize(self.connection)
        self.source = insert(self.connection,'frame_sources',dict(source_binding_hash='binding',symbol='USDJPY',
            observation_timeframe=16385,original_collection_id=1,source_hash='hash',period_start=1,period_end_exclusive=200000,
            expected_observations=1,data_quality='READY',registration_status='BUILDING',metadata_json='{}',path_hint='missing'))
        self.observation = insert(self.connection,'frame_source_observations',dict(source_id=self.source,original_observation_id=1,
            sequence_no=1,anchor_time=120000,source_status='OK',validation_status='OK',payload_version=1,payload_hash='payload'))
        self.run = self.new_run('first')
        self.frame = self.new_frame(self.run)
        self.key = insert(self.connection,'frame_parent_keys',dict(run_id=self.run,timeframe=16388,
            legacy_key='H4:UP:3:14400',direction='UP',wave_number=3,start_time=14400))
        self.candidate = insert(self.connection,'frame_parent_candidates',self.candidate_values())

    def tearDown(self):
        self.connection.close()

    def new_run(self,name):
        return insert(self.connection,'frame_tracking_runs',dict(source_id=self.source,run_hash=name,analysis_timeframe=16388,
            status='BUILDING',data_quality='READY',verification_level='INTERNAL',config_json='{}',artifacts_json='{}'))

    def new_frame(self,run):
        return insert(self.connection,'frame_observations',dict(run_id=run,source_id=self.source,observation_id=self.observation,
            status='OK',frame_current_bar_time=115200,base_json='{}',snapshot_hash='snapshot'))

    def candidate_values(self):
        return dict(run_id=self.run,frame_observation_id=self.frame,key_id=self.key,source_interval_no=0,
            start_time=14400,end_time=28800,start_price='100',end_price='101',pip_size='.01',pips='100',
            is_complete=1,leg_json='{}',candidate_json='{}',member_json='{}')

    def test_cross_run_candidate_and_wrong_timeframe_are_rejected(self):
        other = self.new_run('second')
        with self.assertRaises(sqlite3.IntegrityError):
            insert(self.connection,'frame_parent_candidates',dict(self.candidate_values(),run_id=other,frame_observation_id=self.new_frame(other)))
        with self.assertRaises(sqlite3.IntegrityError):
            insert(self.connection,'frame_parent_keys',dict(run_id=self.run,timeframe=16385,
                legacy_key='H1:UP:1:1',direction='UP',wave_number=1,start_time=1))

    def test_first_completion_cannot_be_revised_or_point_to_another_observation(self):
        completion = dict(run_id=self.run,frame_observation_id=self.frame,kind='PARENT',parent_key_id=self.key,
            parent_candidate_id=self.candidate,completion_kind='COMPLETED',detail_json='{}')
        completion_id = insert(self.connection,'frame_first_completions',completion)
        for query in ('UPDATE frame_first_completions SET detail_json=detail_json WHERE id=?',
                      'DELETE FROM frame_first_completions WHERE id=?'):
            with self.assertRaises(sqlite3.IntegrityError):
                self.connection.execute(query,(completion_id,))
        with self.assertRaises(sqlite3.IntegrityError):
            insert(self.connection,'frame_first_completions',dict(completion,frame_observation_id=self.frame+1))

    def test_ready_run_blocks_updates_deletes_and_insertions(self):
        self.connection.execute("UPDATE frame_tracking_runs SET verification_level='SOURCE_REPLAY',verification_json='{}',status='READY' WHERE id=?",(self.run,))
        for query in ('UPDATE frame_parent_candidates SET pips=pips WHERE id=?','DELETE FROM frame_parent_candidates WHERE id=?'):
            with self.assertRaises(sqlite3.IntegrityError):
                self.connection.execute(query,(self.candidate,))
        with self.assertRaises(sqlite3.IntegrityError):
            insert(self.connection,'frame_parent_candidates',dict(self.candidate_values(),source_interval_no=1))
        with self.assertRaises(sqlite3.IntegrityError):
            self.connection.execute("UPDATE frame_tracking_runs SET status='BUILDING' WHERE id=?",(self.run,))

    def test_registration_is_immutable(self):
        self.connection.execute("UPDATE frame_sources SET registration_status='READY' WHERE id=?",(self.source,))
        with self.assertRaises(sqlite3.IntegrityError):
            self.connection.execute('UPDATE frame_source_observations SET payload_hash=? WHERE id=?',('changed',self.observation))

    def test_subwave_can_keep_parent_identity_without_fabricating_parent(self):
        values = dict(run_id=self.run,timeframe=16388,legacy_key='H4:UP:1:1:sub:i:1',parent_key_text='H4:UP:1:1',
            parent_key_id=None,parent_number=1,parent_start_time=1,direction='UP',sub_label='i',start_time=1)
        insert(self.connection,'frame_subwave_keys',values)
        self.assertEqual(self.connection.execute('SELECT COUNT(*) FROM frame_parent_keys').fetchone()[0],1)
        other = self.new_run('other')
        with self.assertRaises(sqlite3.IntegrityError):
            insert(self.connection,'frame_subwave_keys',dict(values,run_id=other,parent_key_id=self.key))

    def test_event_after_candidate_must_belong_to_event_observation(self):
        observation = insert(self.connection,'frame_source_observations',dict(source_id=self.source,original_observation_id=2,
            sequence_no=2,anchor_time=123600,source_status='OK',validation_status='OK',payload_version=1,payload_hash='next'))
        frame = insert(self.connection,'frame_observations',dict(run_id=self.run,source_id=self.source,observation_id=observation,
            status='OK',frame_current_bar_time=115200,base_json='{}',snapshot_hash='next'))
        with self.assertRaises(sqlite3.IntegrityError):
            insert(self.connection,'frame_events',dict(run_id=self.run,frame_observation_id=frame,event_sequence_no=1,
                kind='PARENT',event_type='COMPLETED',parent_key_id=self.key,after_parent_id=self.candidate,detail_json='{}'))

    def test_ready_statistics_cannot_be_extended(self):
        aggregation = insert(self.connection,'frame_aggregation_runs',dict(run_id=self.run,sample_type='PARENT_CONTINUOUS',
            parameters_hash='params',parameters_json='{}',period_start=1,period_end_exclusive=200000,status='BUILDING'))
        self.connection.execute("UPDATE frame_aggregation_runs SET status='READY',summary_json='[]' WHERE id=?",(aggregation,))
        with self.assertRaises(sqlite3.IntegrityError):
            insert(self.connection,'frame_statistics',dict(aggregation_run_id=aggregation,group_json='{}',**exact_statistics([])))

    def test_artifact_modification_is_rejected_before_registration(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            result = dict(status='OK',policy=POLICY_NAME,subwaves=dict(policy=POLICY),
                          scope=dict(timeframe=16388,observation_timeframe=16385,completion_cutoff='SAVED_H4_CURRENT_BAR_OPEN'))
            (path/'result.json').write_text(json.dumps(result),encoding='utf-8')
            (path/'summary.json').write_text('{}',encoding='utf-8')
            (path/'observations.jsonl.gz').write_bytes(b'test artifact hash')
            verification = dict(status='OK',source_database_unchanged=True,
                output_hashes={name:file_hash(path/name) for name in ('result.json','summary.json','observations.jsonl.gz')})
            (path/'verification.json').write_text(json.dumps(verification),encoding='utf-8')
            load_bundle(path)
            (path/'summary.json').write_text('{"changed":true}',encoding='utf-8')
            with self.assertRaisesRegex(ValueError,'hash mismatch'):
                load_bundle(path)

    def test_failed_transaction_leaves_no_partial_candidate(self):
        self.connection.commit()
        with self.assertRaises(RuntimeError):
            with self.connection:
                insert(self.connection,'frame_parent_candidates',dict(self.candidate_values(),source_interval_no=1))
                raise RuntimeError('interruption')
        self.assertEqual(self.connection.execute('SELECT COUNT(*) FROM frame_parent_candidates').fetchone()[0],1)

    def test_decimal_statistics_and_empty_sample(self):
        def record(end,pips):
            return dict(first_completion=dict(values=dict(start_price='1.1',end_price=end,pip_size='.0001',pips=pips)))
        stats = exact_statistics([record('1.1001','1'),record('1.1004','4')])
        self.assertEqual((stats['median'],stats['p75'],stats['p90']),('2.5','3.25','3.7'))
        self.assertEqual(exact_statistics([])['sample_count'],0)
        self.assertIsNone(exact_statistics([])['median'])
        with self.assertRaises(ValueError):
            exact_statistics([record('1.1001','2')])

    def test_foreign_and_modified_schema_are_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)/'foreign.sqlite'
            connection = sqlite3.connect(path);connection.execute('CREATE TABLE foreign_data(id INTEGER)');connection.close()
            with self.assertRaises(ValueError):
                connect_database(path)
            fresh = Path(folder)/'frame.sqlite'
            connection = connect_database(fresh)
            connection.execute('DROP TRIGGER frame_completion_update');connection.close()
            with self.assertRaises(ValueError):
                connect_database(fresh,readonly=True)
            with self.assertRaises(sqlite3.OperationalError):
                connect_database(Path(folder)/'absent.sqlite',readonly=True)
            self.assertFalse((Path(folder)/'absent.sqlite').exists())


if __name__ == '__main__':
    unittest.main()
