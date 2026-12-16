"""Guard H4 boundaries, frame isolation, native pips and stable tracking identities."""
from copy import deepcopy
from decimal import Decimal
import json
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from study_h4_from_saved_points import (
    H1, H4, derive_legs, frame_view, publish_evidence, parent_result, failed_observation_gap, validate_source_collection,
)
from resolve_elliot_wave_candidates import resolve_candidates
from study_elliot_subwaves import extract, intersects
from Aggregate.test_study_elliot_subwaves import fixture
from track_elliot_wave_history import Tracker
from aggregate_elliot_wave_history import parse_time
from report_h4_saved_points import annual


def h4_fixture():
    tables = fixture()
    for index, point in enumerate(tables['points']):
        point['frame'] = H4
        point['time'] = str((index + 1) * 14400)
    tables['legs'] = derive_legs(tables['points'], H4, '.01')
    return tables


class H4SavedPointTests(unittest.TestCase):
    def test_non_jpy_prices_use_saved_native_pip_size(self):
        tables = h4_fixture()
        for point in tables['points']:
            point['price'] = str(Decimal(point['price']) / 100)
        legs = derive_legs(tables['points'], H4, '.0001')
        self.assertEqual(legs[0]['pips'], '150.000000000000')
        view, _ = frame_view(tables, H4, legs)
        self.assertEqual([Decimal(row['pips']) for row in extract(view, 120000)[0]], [Decimal('60'),Decimal('80'),Decimal('80')])

    def test_source_scope_requires_finished_h1_and_matching_symbol(self):
        collection = dict(symbol_name='EURUSD', cohort_json=json.dumps(dict(symbol='EURUSD', tester_period=H1)),
                          source_collection_json=json.dumps([dict(status='FINISHED')]))
        validate_source_collection(collection)
        for changes in (dict(symbol_name='GBPJPY'),
                        dict(cohort_json=json.dumps(dict(symbol='EURUSD', tester_period=H4))),
                        dict(source_collection_json=json.dumps([dict(status='RUNNING')]))):
            with self.assertRaises(ValueError):
                validate_source_collection(dict(collection, **changes))

    def test_annual_summary_keeps_year_crossing_completion_in_endpoint_year(self):
        record = dict(first_completion=dict(observed_at=parse_time('2022-01-04'),
                      values=dict(end_time=parse_time('2021-12-31'), elliot_index='5', pips='100')))
        output = annual([record], ('1','3','5'), 'elliot_index', parse_time('2021-01-01'), parse_time('2023-01-01'))
        self.assertEqual(output['2021']['5']['count'], 1)
        self.assertEqual(output['2022']['5']['count'], 0)

    def test_failure_gap_includes_failed_anchor_but_not_last_good_observation(self):
        gap = failed_observation_gap(100, 1, 200, 'FAILED_SOURCE_OBSERVATION')
        self.assertFalse(intersects(gap, 50, 100))
        self.assertTrue(intersects(gap, 100, 200))
        self.assertTrue(intersects(gap, 200, 250))
        self.assertFalse(intersects(gap, 201, 250))
        initial = failed_observation_gap(None, 1, 200, 'FAILED_SOURCE_OBSERVATION')
        self.assertTrue(intersects(initial, 1, 1))

    def test_completion_after_source_failure_is_excluded(self):
        tables = h4_fixture()
        view, rows = frame_view(tables, H4, tables['legs'])
        tracker = Tracker()
        tracker.accept(100800, publish_evidence(resolve_candidates(view, 100800)[0], rows), view)
        gap = failed_observation_gap(100800, 1, 104400, 'FAILED_SOURCE_OBSERVATION')
        tracker.gap(104400, gap['reason'])
        tracker.accept(120000, publish_evidence(resolve_candidates(view, 120000)[0], rows), view)
        result = parent_result(tracker, 1, 200000, [gap])
        self.assertEqual(result['summary']['count'], 0)
        self.assertIn('COMPLETE_AFTER_GAP', result['records'][0]['exclusion_reasons'])
        self.assertIn('GAP_BEFORE_COMPLETION', result['records'][0]['exclusion_reasons'])

    def test_parent_is_net_interval_and_children_keep_adjacent_native_pips(self):
        tables = h4_fixture()
        leg = tables['legs'][0]
        self.assertEqual((leg['elliot_index'], leg['pips'], leg['constituent_points']), ('3', '150.000000000000', '5'))
        view, _ = frame_view(tables, H4, tables['legs'])
        children, _ = extract(view, 120000)
        self.assertEqual([(row['label'], row['pips']) for row in children], [('i','60'), ('iii','80'), ('v','80')])
        self.assertNotEqual(float(leg['pips']), sum(float(row['pips']) for row in children))

    def test_current_h4_successor_is_not_closed_at_later_h1_observation(self):
        tables = h4_fixture()
        view, _ = frame_view(tables, H4, tables['legs'])
        current_h4 = int(view['points'][-1]['time'])
        h1_observation = current_h4 + 3600
        closed_items, _ = resolve_candidates(view, current_h4)
        unsafe_items, _ = resolve_candidates(view, h1_observation)
        self.assertFalse(next(iter(closed_items.values()))[0]['complete'])
        self.assertTrue(next(iter(unsafe_items.values()))[0]['complete'])
        self.assertFalse(extract(view, current_h4)[0][-1]['complete'])
        self.assertTrue(extract(view, h1_observation)[0][-1]['complete'])
        self.assertTrue(next(iter(resolve_candidates(view, current_h4 + 14400)[0].values()))[0]['complete'])

    def test_virtual_and_corrected_endpoints_remain_excluded(self):
        for field, expected in [('is_added','VIRTUAL_ENDPOINT'), ('is_correct','CORRECTED_ENDPOINT')]:
            tables = h4_fixture()
            tables['points'][5][field] = 'true'
            legs = derive_legs(tables['points'], H4, '.01')
            self.assertEqual(legs[0]['status'], expected)
            view, _ = frame_view(tables, H4, legs)
            self.assertFalse(next(iter(resolve_candidates(view, 120000)[0].values()))[0]['complete'])

    def test_projection_keeps_raw_data_and_restores_frame_keys_and_row_references(self):
        tables = h4_fixture()
        other = dict(tables['points'][0], frame=H1)
        tables['points'].insert(0, other)
        before = deepcopy(tables)
        view, row_map = frame_view(tables, H4, tables['legs'])
        children, _ = extract(view, 120000)
        output = publish_evidence(children, row_map)
        self.assertEqual(tables, before)
        self.assertTrue(all(row['key'].startswith('H4:') for row in output))
        self.assertEqual(output[0]['start']['row'], 1)
        self.assertEqual(output[0]['start']['frame'], H4)
        self.assertEqual(output[0]['successor']['row'], 3)
        self.assertEqual(tables['points'][0]['frame'], H1)
        resolved = publish_evidence(resolve_candidates(view,120000)[1], row_map)
        member = next(iter(resolved.values()))['groups'][0]['members'][0]
        self.assertEqual(member['completion_evidence']['start_row'], member['point_rows'][0])
        self.assertEqual(member['completion_evidence']['end_row'], member['point_rows'][-1])

    def test_confirmation_duplicates_coalesce_and_repeat_observations_do_not_add_waves(self):
        tables = h4_fixture()
        tables['points'] += [dict(point, wave_index='1', wave_confirmed='true') for point in tables['points']]
        tables['legs'] = derive_legs(tables['points'], H4, '.01')
        view, row_map = frame_view(tables, H4, tables['legs'])
        items, resolutions = resolve_candidates(view, 120000)
        self.assertEqual(next(iter(resolutions.values()))['resolution_kind'], 'COALESCED')
        items = publish_evidence(items, row_map)
        tracker = Tracker()
        tracker.accept(120000, items, view)
        count = len(tracker.events)
        for time in (123600,127200,130800):
            tracker.accept(time, items, view)
        self.assertEqual(len(tracker.events), count)
        self.assertEqual(len(tracker.states), 1)
        result = parent_result(tracker, 1, 200000, [])
        self.assertEqual(result['summary']['count'], 0)  # First-seen complete is baseline.

    def test_disappearance_reappearance_and_renumbering_are_not_automatic_merges(self):
        tables = h4_fixture()
        view, row_map = frame_view(tables, H4, tables['legs'])
        items = publish_evidence(resolve_candidates(view, 120000)[0], row_map)
        tracker = Tracker()
        tracker.accept(120000, items, view)
        tracker.accept(123600, {}, None)
        tracker.accept(127200, items, view)
        self.assertEqual([event['event'] for event in tracker.events].count('LOST'), 1)
        reappeared = next(event for event in tracker.events if event['event']=='REAPPEARED')
        self.assertEqual(reappeared['reappearance_type'], 'SAME_GEOMETRY')
        key = next(iter(items))
        renamed = {key.replace(':3:', ':5:'): [dict(items[key][0], elliot_index='5')]}
        tracker.accept(130800, renamed, None)
        self.assertEqual(len(tracker.states), 2)
        self.assertEqual(len(tracker.wave_number_links), 1)
        self.assertEqual(tracker.wave_number_links[0]['from_wave_number'], 3)
        self.assertEqual(tracker.wave_number_links[0]['to_wave_number'], 5)


if __name__ == '__main__':
    unittest.main()
