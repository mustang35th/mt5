"""Verify period boundaries, immutable baselines and atomic H4 reaggregation."""
from copy import deepcopy
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import aggregate_elliot_frame_wave_history as aggregate
from elliot_frame_wave_database import connect_database,insert
from import_elliot_wave_history import canonical
from persist_elliot_frame_wave_history import initial_aggregations,restore_result,save_aggregations
from Persistence.test_persist_elliot_frame_wave_history import FrameStorageTests
from study_h4_from_saved_points import file_hash


def seed_database(path,with_gap=False):
    """Use a tiny parent/subwave history, including a genuine shape-member FK."""
    fixture = FrameStorageTests()
    fixture.setUp()
    connection = fixture.connection
    parent_key = 'H4:UP:3:14400'
    child_key = parent_key+':sub:iii:15000'
    parent_values = dict(start_time='14400',end_time='28800',start_price='100',end_price='101',pip_size='.01',pips='100',
                         elliot_index='3',is_uptrend='true')
    child_values = dict(start_time='15000',end_time='30000',start_price='100',end_price='100.5',pip_size='.01',pips='50')
    parent_first = dict(observed_at=120000,event='COMPLETED',values=parent_values)
    child_first = dict(anchor_time=120000,kind='OBSERVED_TRANSITION',values=child_values)
    child_id = insert(connection,'frame_subwave_keys',dict(run_id=fixture.run,timeframe=16388,legacy_key=child_key,
        parent_key_text=parent_key,parent_key_id=fixture.key,parent_number=3,parent_start_time=14400,direction='UP',sub_label='iii',start_time=15000))
    child_candidate = insert(connection,'frame_subwave_candidates',dict(run_id=fixture.run,frame_observation_id=fixture.frame,
        key_id=child_id,ordinal=0,**child_values,is_complete=1,candidate_json=canonical(child_values)))
    completions = {}
    for kind,key,key_id,candidate,detail in [('parent',parent_key,fixture.key,fixture.candidate,parent_first),
                                          ('subwave',child_key,child_id,child_candidate,child_first)]:
        completions[key] = insert(connection,'frame_first_completions',dict(run_id=fixture.run,frame_observation_id=fixture.frame,
            kind=kind.upper(),completion_kind=detail.get('event',detail.get('kind')),detail_json=canonical(detail),
            **{kind+'_key_id':key_id,kind+'_candidate_id':candidate}))
    parent = dict(key=parent_key,first_completion=parent_first,state=dict(values=parent_values),disposition='ADOPTED',exclusion_reasons=[])
    child = dict(key=child_key,first_completion=child_first,label='iii',parent_number=3,direction='UP',disposition='ADOPTED',exclusion_reasons=[])
    shape = dict(child,segment_id='shape',first_completion_key=child_key,related_keys=[child_key],source_keys=[child_key],
                 interpretation_sources={child_key:dict(anchor_time=120000)})
    result = dict(policy='test-parent',period_start=1,period_end_exclusive=200000,
        parents=dict(records=[parent],events=[],gaps=[],wave_number_links=[]),
        subwaves=dict(policy='test-subwave',classification_cutoff=120000,records=[child],shape_records=[shape],events=[],gaps=[],identity_change_candidates=[]))
    if with_gap:
        gap = dict(lower=20000,upper=21000,lower_inclusive=False,upper_inclusive=False,reason='MISSING_H1_OBSERVATION')
        for kind,section in [('PARENT','parents'),('SUBWAVE','subwaves')]:
            result[section]['gaps'] = [gap]
            insert(connection,'frame_gaps',dict(run_id=fixture.run,frame_observation_id=fixture.frame,kind=kind,ordinal=0,
                lower_time=gap['lower'],upper_time=gap['upper'],lower_inclusive=0,upper_inclusive=0,
                reason=gap['reason'],detail_json=canonical(gap)))
        for item in (parent,child):
            item.update(disposition='EXCLUDED',exclusion_reasons=['GAP_BEFORE_COMPLETION'])
    config = dict(result_header={key:value for key,value in result.items() if key not in ('parents','subwaves')},parent_header={},
                  subwave_header=dict(policy='test-subwave',classification_cutoff=120000))
    connection.execute('UPDATE frame_tracking_runs SET config_json=?,last_committed_sequence_no=1 WHERE id=?',(canonical(config),fixture.run))
    base = dict(observation_id=1,sequence_no=1,payload_hash='payload',anchor_time=120000,h4_current_bar=115200)
    connection.execute('UPDATE frame_observations SET base_json=? WHERE id=?',(canonical(base),fixture.frame))
    save_aggregations(connection,fixture.run,result,dict(parent={parent_key:fixture.key},subwave={child_key:child_id}),completions,{120000:fixture.frame})
    connection.execute("UPDATE frame_aggregation_runs SET status='READY'")
    connection.execute("UPDATE frame_sources SET registration_status='READY'")
    connection.execute("UPDATE frame_tracking_runs SET status='READY',verification_level='SOURCE_REPLAY',verification_json=?",
                       (canonical(dict(status='OK',readback=dict(status='MATCH'))),))
    connection.commit()
    destination = connect_database(path)
    connection.backup(destination)
    destination.close()
    fixture.tearDown()


class PeriodAggregationTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.path = Path(self.folder.name)/'history.sqlite'
        seed_database(self.path)

    def tearDown(self):
        self.folder.cleanup()

    def test_both_endpoint_and_observation_use_inclusive_start_exclusive_end(self):
        connection = connect_database(self.path,readonly=True)
        try:
            for initial in initial_aggregations(connection,1):
                item = aggregate.load_base(connection,initial)['items'][0]
                for endpoint,observed,reasons in [(100,100,[]),(199,199,[]),
                        (99,100,['END_OUTSIDE_AGGREGATION_PERIOD']),
                        (200,100,['END_OUTSIDE_AGGREGATION_PERIOD']),
                        (100,99,['COMPLETION_OUTSIDE_AGGREGATION_PERIOD']),
                        (100,200,['COMPLETION_OUTSIDE_AGGREGATION_PERIOD'])]:
                    detail = json.loads(item['detail_json'])
                    detail['first_completion']['values']['end_time'] = str(endpoint)
                    clock = 'observed_at' if initial['sample_type']=='PARENT_CONTINUOUS' else 'anchor_time'
                    detail['first_completion'][clock] = observed
                    changed = dict(item,detail_json=canonical(detail))
                    selected = aggregate.select_item(changed,initial['sample_type'],100,200,'NONE')
                    self.assertEqual(json.loads(selected['exclusion_reasons_json']),reasons)
                    self.assertEqual(json.loads(selected['detail_json'])['first_completion'],detail['first_completion'])
        finally:
            connection.close()

    def test_gap_filter_and_original_exclusions_are_preserved(self):
        detail = dict(first_completion=dict(anchor_time=150,values=dict(end_time='120')),
                      disposition='EXCLUDED',exclusion_reasons=['IDENTITY_CHANGED'],label='CHANGED',parent_number=0)
        item = dict(id=1,aggregation_run_id=1,detail_json=canonical(detail),gap_exposed=1)
        original = deepcopy(item)
        selected = aggregate.select_item(item,'SUBWAVE_SHAPE',100,200,'EXCLUDE')
        self.assertEqual(json.loads(selected['exclusion_reasons_json']),['IDENTITY_CHANGED','GAP_EXPOSED_AGGREGATION_FILTER'])
        self.assertEqual(json.loads(selected['detail_json'])['label'],'CHANGED')
        self.assertEqual(item,original)
        detail.update(first_completion=None,exclusion_reasons=['NEVER_COMPLETE'])
        selected = aggregate.select_item(dict(item,detail_json=canonical(detail),gap_exposed=0),'SUBWAVE_CONTINUOUS',100,200,'NONE')
        self.assertEqual(selected['disposition'],'EXCLUDED')
        self.assertEqual(json.loads(selected['exclusion_reasons_json']),['NEVER_COMPLETE'])

    def test_additional_conditions_reuse_without_changing_initial_readback(self):
        connection = connect_database(self.path,readonly=True)
        original = restore_result(connection,1)
        connection.close()
        first = aggregate.run_aggregation(self.path,1,28800,130000)
        self.assertEqual([row['adopted'] for row in first['aggregations']],[1,1,1])
        second = aggregate.run_aggregation(self.path,1,28800,130000,'EXCLUDE')
        self.assertTrue(set(row['aggregation_id'] for row in first['aggregations']).isdisjoint(
            row['aggregation_id'] for row in second['aggregations']))
        before = file_hash(self.path)
        reused = aggregate.run_aggregation(self.path,1,28800,130000)
        self.assertTrue(all(row['reused'] for row in reused['aggregations']))
        self.assertEqual(file_hash(self.path),before)
        connection = connect_database(self.path,readonly=True)
        self.assertEqual(restore_result(connection,1),original)
        self.assertEqual(connection.execute('SELECT COUNT(*) FROM frame_aggregation_runs').fetchone()[0],9)
        self.assertEqual(connection.execute('SELECT COUNT(*) FROM frame_shape_members').fetchone()[0],3)
        self.assertEqual(connection.execute('PRAGMA integrity_check').fetchone()[0],'ok')
        connection.close()

    def test_period_exclusion_produces_null_statistics(self):
        report = aggregate.run_aggregation(self.path,1,120001,150000)
        for row in report['aggregations']:
            self.assertEqual(row['adopted'],0)
            self.assertIsNone(row['statistics'][0]['median'])

    def test_gap_exposed_shape_is_only_removed_in_separate_filter_aggregate(self):
        path = self.path.with_name('gaps.sqlite')
        seed_database(path,with_gap=True)
        main = aggregate.run_aggregation(path,1,28800,130000,'NONE')
        filtered = aggregate.run_aggregation(path,1,28800,130000,'EXCLUDE')
        self.assertEqual([row['adopted'] for row in main['aggregations']],[0,1,0])
        self.assertEqual([row['adopted'] for row in filtered['aggregations']],[0,0,0])
        connection = connect_database(path,readonly=True)
        self.assertEqual(restore_result(connection,1)['subwaves']['shape_records'][0]['disposition'],'ADOPTED')
        connection.close()

    def test_unverified_tracking_run_is_not_accepted(self):
        connection = connect_database(self.path)
        run = dict(connection.execute('SELECT * FROM frame_tracking_runs WHERE id=1').fetchone())
        run.pop('id')
        run.update(run_hash='unverified',status='BUILDING',verification_level='INTERNAL',verification_json=None)
        other = insert(connection,'frame_tracking_runs',run)
        connection.commit()
        connection.close()
        before = file_hash(self.path)
        with self.assertRaisesRegex(ValueError,'not verified READY'):
            aggregate.run_aggregation(self.path,other,28800,130000)
        self.assertEqual(file_hash(self.path),before)

    def test_failure_in_second_sample_type_rolls_back_all_new_rows(self):
        original = aggregate.verify_saved
        def failing(connection,aggregation,items,base):
            if aggregation['sample_type']=='SUBWAVE_SHAPE':
                raise RuntimeError('injected interruption')
            return original(connection,aggregation,items,base)
        before = file_hash(self.path)
        with patch.object(aggregate,'verify_saved',side_effect=failing):
            with self.assertRaisesRegex(RuntimeError,'interruption'):
                aggregate.run_aggregation(self.path,1,28800,130000)
        self.assertEqual(file_hash(self.path),before)

    def test_invalid_period_run_and_filter_are_rejected_without_writes(self):
        before = file_hash(self.path)
        for run,start,end,mode in [(1,0,100,'NONE'),(1,100,200001,'NONE'),(1,100,100,'NONE'),
                                   (999,100,200,'NONE'),(1,100,200,'invalid')]:
            with self.assertRaises(ValueError):
                aggregate.run_aggregation(self.path,run,start,end,mode)
        self.assertEqual(file_hash(self.path),before)
        missing = self.path.with_name('absent.sqlite')
        with self.assertRaises(ValueError):
            aggregate.run_aggregation(missing,1,100,200)
        self.assertFalse(missing.exists())


if __name__=='__main__':
    unittest.main()
