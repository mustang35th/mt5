"""Exercise immutable subwave history, atomic resume and replay against real source payloads."""

from decimal import Decimal
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from import_elliot_wave_history import import_collection
from persist_elliot_subwave_history import connect_database, register_source
import persist_elliot_subwave_tracking as writer
from Persistence.test_track_elliot_wave_history import write_rows
from Probe.test_verify_elliot_asof_probe import fixture
from verify_elliot_asof_probe import HEADERS


def source_collection(folder, steps):
    """Write validated parent snapshots with a three-point internal third wave."""
    index_rows = []
    for offset, step in enumerate(steps):
        anchor = 36000 + offset * 3600
        tables = fixture()
        run = tables['run'][0]
        run.update(requested_time=str(anchor), evaluated_time=str(anchor), tick_msc=str(anchor * 1000))
        for frame in tables['frames']:
            frame.update(current_time=str(anchor), previous_time=str(anchor - 3600))
        points = [point for point in tables['points'] if point['frame'] == '16385']
        for point in tables['points']:
            point['sub_label'] = ''
        for position, label, pips in ((3,'i','200'),(4,'ii','100'),(5,'iii','200')):
            points[position].update(sub_label=label,pips=pips)
        for leg in tables['legs']:
            leg['endpoint_segment_pips'] = points[int(leg['end_point_index'])]['pips']
        if step == 'incomplete':
            points[4]['is_correct'] = 'true'
        elif step == 'updated':
            points[3].update(price='103.5',pips='250')
            points[4]['pips']='150'
        elif step == 'lost':
            for point in points:
                point['sub_label']=''
        elif step == 'failed':
            run['status']='TARGET_MISSED'
        elif step == 'ambiguous':
            tables['frames'][-1]['waves']='2'
            for point in points:
                tables['points'].append(dict(point,wave_index='1'))
            tables['legs'].extend(dict(leg,wave_index='1') for leg in list(tables['legs']))
        prefix = f'sub-{anchor}-'
        for name, rows in tables.items():
            write_rows(folder/(prefix+name+'.csv'), HEADERS[name], rows)
        index_rows.append(dict(anchor_time=anchor,closed_bar_time=anchor-3600,evaluated_time=anchor,
                               status=run['status'],run_file=prefix+'run.csv'))
    path=folder/'sub-index.csv'
    write_rows(path,'anchor_time closed_bar_time evaluated_time status run_file'.split(),index_rows)
    write_rows(folder/'sub-collection.csv','status start_time end_time last_anchor snapshots failures'.split(),
               [dict(status='FINISHED',start_time=36000,end_time=anchor+3600,last_anchor=anchor,snapshots=len(steps),failures=steps.count('failed'))])
    return path


class TrackingPersistenceTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.source=self.root/'parent.sqlite'
        self.database=self.root/'subwave.sqlite'

    def prepare(self, steps):
        folder=self.root/'csv'
        folder.mkdir()
        import_collection(source_collection(folder,steps),self.source)
        return register_source(self.source,self.database)['source_id']

    def track(self, **kwargs):
        return writer.persist_tracking(self.database,1,self.source,**kwargs)

    def connect(self):
        connection=connect_database(self.database)
        self.addCleanup(connection.close)
        return connection

    def test_first_completion_updates_loss_and_reappearance_match_replay(self):
        self.prepare(['incomplete','complete','updated','lost','complete'])
        source_before=self.source.read_bytes()
        result=self.track()
        self.assertEqual((result['status'],result['processed_observations']),('READY',5))
        counts=result['saved_counts']
        self.assertEqual(counts['subwave_candidate_observations'],8)
        self.assertEqual(counts['subwave_keys'],2)
        self.assertEqual(counts['subwave_first_completions'],2)
        self.assertEqual(counts['subwave_geometry_links'],3)
        first=next(row for row in result['tracking_result']['records'] if row['label']=='i')['first_completion']
        self.assertEqual((first['kind'],first['sequence_no']),('OBSERVED_TRANSITION',2))
        self.assertEqual(Decimal(first['values']['pips']),Decimal('200'))
        self.assertEqual(result['tracking_result']['event_counts']['LOST'],2)
        self.assertEqual(result['tracking_result']['event_counts']['REAPPEARED'],2)
        checked=writer.verify_tracking(self.database,result['tracking_run_id'],self.source)
        self.assertEqual(result['tracking_result'],checked['tracking_result'])
        before=self.database.read_bytes()
        repeated=self.track()
        self.assertEqual((repeated['tracking_run_id'],repeated['inserted_observations']),(result['tracking_run_id'],0))
        self.assertEqual(self.database.read_bytes(),before)
        self.assertEqual(self.source.read_bytes(),source_before)
        connection=self.connect()
        for table in ('subwave_aggregation_runs','subwave_shape_items','subwave_shape_members','subwave_tracking_items'):
            self.assertEqual(connection.execute(f'SELECT count(*) FROM {table}').fetchone()[0],0)

    def test_bounded_resume_equals_uninterrupted_rows(self):
        self.prepare(['incomplete','complete','updated','lost','complete'])
        first=self.track(max_new_observations=2)
        self.assertEqual((first['status'],first['processed_observations']),('BUILDING',2))
        prefix=writer.verify_tracking(self.database,first['tracking_run_id'],self.source)
        self.assertEqual(prefix['status'],'BUILDING')
        resumed=self.track()
        self.assertEqual((resumed['reused_observations'],resumed['inserted_observations']),(2,3))
        other=self.root/'uninterrupted.sqlite'
        register_source(self.source,other)
        full=writer.persist_tracking(other,1,self.source)
        self.assertEqual(resumed['tracking_result'],full['tracking_result'])
        left=self.connect()
        right=connect_database(other,readonly=True)
        try:
            for table in writer.TRACKING_TABLES:
                self.assertEqual([tuple(row) for row in left.execute(f'SELECT * FROM {table} ORDER BY id')],
                                 [tuple(row) for row in right.execute(f'SELECT * FROM {table} ORDER BY id')],table)
        finally:
            right.close()

    def test_failure_rolls_back_candidates_events_and_checkpoint_then_resumes(self):
        self.prepare(['incomplete','complete','updated'])
        save_step=writer.TrackingStore.save_step
        def fail_after_writes(store, metadata, *args):
            save_step(store,metadata,*args)
            if metadata['sequence_no']==2:
                raise RuntimeError('interrupted observation')
        with patch.object(writer.TrackingStore,'save_step',new=fail_after_writes):
            with self.assertRaisesRegex(RuntimeError,'interrupted'):
                self.track()
        connection=self.connect()
        run=connection.execute('SELECT * FROM subwave_tracking_runs').fetchone()
        self.assertEqual((run['status'],run['last_committed_sequence_no']),('FAILED',1))
        self.assertEqual(connection.execute('SELECT count(*) FROM subwave_candidate_observations').fetchone()[0],2)
        checked=writer.verify_tracking(self.database,run['id'],self.source)
        self.assertEqual(checked['processed_observations'],1)
        resumed=self.track()
        self.assertEqual((resumed['status'],resumed['inserted_observations']),('READY',2))
        self.assertEqual(resumed['saved_counts']['subwave_first_completions'],2)

    def test_failed_snapshot_is_gap_and_not_loss(self):
        self.prepare(['incomplete','failed','complete'])
        result=self.track()
        core=result['tracking_result']
        self.assertEqual(result['data_quality'],'PARTIAL')
        self.assertEqual(result['saved_counts']['subwave_gaps'],1)
        self.assertNotIn('LOST',core['event_counts'])
        row=next(row for row in core['records'] if row['label']=='i')
        self.assertEqual(row['first_completion']['kind'],'AFTER_GAP')
        self.assertEqual(len(row['first_completion']['gap_evidence']),1)
        self.assertEqual(writer.verify_tracking(self.database,1,self.source)['tracking_result'],core)

    def test_ambiguous_candidates_are_all_saved_before_first_acceptance(self):
        self.prepare(['ambiguous','complete'])
        result=self.track()
        self.assertEqual(result['saved_counts']['subwave_candidate_observations'],6)
        self.assertEqual(result['tracking_result']['event_counts']['AMBIGUOUS'],2)
        self.assertEqual(result['saved_counts']['subwave_first_completions'],2)
        connection=self.connect()
        self.assertEqual([row[0] for row in connection.execute('SELECT first_accepted_sequence_no FROM subwave_keys')],[2,2])
        self.assertTrue(all('AMBIGUOUS_IDENTITY' in row['exclusion_reasons'] for row in result['tracking_result']['records']))
        self.assertEqual(writer.verify_tracking(self.database,1,self.source)['tracking_result'],result['tracking_result'])

    def test_corrupt_ready_candidate_is_rejected_without_modifying_ready_run(self):
        self.prepare(['incomplete','complete'])
        self.track()
        connection=self.connect()
        with connection:
            connection.execute("UPDATE subwave_candidate_observations SET pips='999' WHERE id=1")
        before=self.database.read_bytes()
        for action in (lambda:writer.verify_tracking(self.database,1,self.source),self.track):
            with self.assertRaisesRegex(ValueError,'candidate_observations differs'):
                action()
        self.assertEqual(self.database.read_bytes(),before)
        self.assertEqual(connection.execute('SELECT status FROM subwave_tracking_runs').fetchone()[0],'READY')

    def test_corrupt_prefix_is_not_extended_or_repaired(self):
        self.prepare(['complete','complete'])
        self.track(max_new_observations=1)
        connection=self.connect()
        with connection:
            connection.execute("UPDATE subwave_events SET detail_json='{}'")
        before=self.database.read_bytes()
        with self.assertRaisesRegex(ValueError,'events differs'):
            self.track()
        self.assertEqual(self.database.read_bytes(),before)

    def test_extra_rows_after_checkpoint_and_changed_implementation_are_rejected(self):
        self.prepare(['incomplete','complete'])
        self.track()
        connection=self.connect()
        with connection:
            connection.execute("UPDATE subwave_tracking_runs SET status='BUILDING',last_committed_sequence_no=1")
        with self.assertRaisesRegex(ValueError,'unexpected rows'):
            self.track()
        with connection:
            connection.execute("UPDATE subwave_tracking_runs SET implementation_hash='different'")
        before=self.database.read_bytes()
        with self.assertRaisesRegex(ValueError,'implementation/configuration differs'):
            writer.verify_tracking(self.database,1,self.source)
        self.assertEqual(self.database.read_bytes(),before)

    def test_trailing_failure_keeps_gap_and_last_success_cutoff_separate(self):
        self.prepare(['complete','failed'])
        result=self.track()
        self.assertEqual(result['processed_observations'],2)
        self.assertEqual(result['tracking_result']['classification_cutoff']['sequence_no'],1)
        self.assertEqual(len(result['tracking_result']['gaps']),1)
        checked=writer.verify_tracking(self.database,1,self.source)
        self.assertEqual(result['tracking_result'],checked['tracking_result'])

    def test_verification_does_not_publish_failed_run_even_if_checkpoint_is_complete(self):
        self.prepare(['complete','complete'])
        self.track()
        connection=self.connect()
        with connection:
            connection.execute("UPDATE subwave_tracking_runs SET status='FAILED',error_detail='finalization interrupted'")
        before=self.database.read_bytes()
        checked=writer.verify_tracking(self.database,1,self.source)
        self.assertEqual((checked['status'],checked['calculated_status']),('FAILED','READY'))
        self.assertEqual(self.database.read_bytes(),before)
        self.assertEqual(self.track()['status'],'READY')


if __name__ == '__main__':
    unittest.main()
