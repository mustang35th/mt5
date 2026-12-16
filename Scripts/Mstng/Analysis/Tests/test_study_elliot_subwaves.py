"""Check internal-wave extraction, completion evidence and conservative pilot sampling."""

from copy import deepcopy
from decimal import Decimal
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from study_elliot_subwaves import extract, intersects, PilotTracker, POLICY_V1, POLICY_V2


def fixture(parent=3, length=5):
    """Supply a real parent span with independently measurable internal legs."""
    prices = ['100.00', '100.60', '100.20', '101.00', '100.70', '101.50', '101.10']
    labels = ['', 'i', 'ii', 'iii', 'iv', 'v', '']
    points = []
    for index in range(length + 2):
        label = labels[index] if index <= length else ''
        price = prices[index]
        pips = str(abs(Decimal(price) - Decimal(prices[max(0, index - 1)])) / Decimal('.01'))
        points.append(dict(frame='16385', wave_index='0', point_index=str(index),
                           elliot_index=str(parent if label else parent - 1 if index == 0 else parent + 1),
                           label=str(parent), sub_label=label, time=str((index + 1) * 3600),
                           bar_index=str(20 - index), price=price, pips=pips, is_peak=str(index % 2 == 1).lower(),
                           is_added='false', is_correct='false', is_motive='true', is_uptrend='true', wave_confirmed='false'))
    leg = dict(wave_index='0', elliot_index=str(parent), start_point_index='0',
               end_point_index=str(length), start_time='3600', is_uptrend='true', pip_size='.01')
    return dict(points=points, legs=[leg])


def candidate(complete=False):
    """Build one stable candidate whose next reversal is optionally observed."""
    tables = fixture()
    if not complete:
        tables['points'][2]['is_added'] = 'true'
    return extract(tables, 36000)[0][0]


class ExtractionTest(unittest.TestCase):
    def test_adjacent_pips_and_successors(self):
        rows, ignored = extract(fixture(), 36000)
        self.assertEqual([(row['label'], row['pips']) for row in rows], [('i', '60'), ('iii', '80'), ('v', '80')])
        self.assertEqual([row['successor_kind'] for row in rows], ['INTERNAL', 'INTERNAL', 'NEXT_PARENT_LEG'])
        self.assertTrue(all(row['complete'] for row in rows))
        self.assertEqual(ignored, {})

    def test_three_point_run_finishes_at_next_parent(self):
        rows, _ = extract(fixture(length=3), 36000)
        self.assertEqual([row['label'] for row in rows], ['i', 'iii'])
        self.assertEqual(rows[-1]['successor_kind'], 'NEXT_PARENT_LEG')

    def test_virtual_corrected_or_current_successor_cannot_complete(self):
        for field in ('is_added', 'is_correct'):
            tables = fixture()
            tables['points'][2][field] = 'true'
            self.assertFalse(extract(tables, 36000)[0][0]['complete'])
        self.assertFalse(extract(fixture(), 10800)[0][0]['complete'])

    def test_bad_sequences_and_point_pips_are_excluded(self):
        tables = fixture()
        tables['points'][1]['sub_label'] = 'v'
        rows, _ = extract(tables, 36000)
        self.assertTrue(all(row['status'] == 'INVALID_LABEL_SEQUENCE' and not row['complete'] for row in rows))
        tables = fixture()
        tables['points'][1]['pips'] = '999'
        self.assertEqual(extract(tables, 36000)[0][0]['status'], 'POINT_PIPS_MISMATCH')

    def test_parent7_is_counted_but_not_extracted(self):
        rows, ignored = extract(fixture(parent=7), 36000)
        self.assertEqual(rows, [])
        self.assertEqual(sum(ignored.values()), 3)

    def test_unfinished_parent_can_have_completed_child(self):
        tables = fixture()
        tables['points'][5]['is_added'] = 'true'
        rows, _ = extract(tables, 36000)
        self.assertTrue(rows[0]['complete'])
        self.assertFalse(rows[-1]['complete'])
        tables['points'][0]['is_correct'] = 'true'
        self.assertEqual(extract(tables, 36000)[0][0]['status'], 'UNSTABLE_PARENT_ORIGIN')

    def test_corrective_successor_for_parent5(self):
        tables = fixture(parent=5, length=3)
        origin = dict(tables['points'][3], wave_index='1', point_index='0', elliot_index='0', is_motive='false', is_uptrend='false')
        following = dict(tables['points'][4], wave_index='1', point_index='1', elliot_index='1', is_motive='false', is_uptrend='false')
        tables['points'] = tables['points'][:4] + [origin, following]
        self.assertEqual(extract(tables, 36000, POLICY_V1)[0][-1]['successor_kind'], 'CORRECTIVE_WAVE')
        self.assertEqual(extract(tables, 36000)[0][-1]['successor_kind'], 'OTHER_WAVE')


def split_fixture(parent=3, motive='true'):
    """End a parent at iii and start an opposite Wave at exactly that boundary."""
    tables = fixture(parent=parent, length=3)
    origin = dict(tables['points'][3], wave_index='1', point_index='0', elliot_index='0',
                  sub_label='', is_motive=motive, is_uptrend='false')
    following = dict(tables['points'][4], wave_index='1', point_index='1', elliot_index='1',
                     is_motive=motive, is_uptrend='false')
    tables['points'] = tables['points'][:4] + [origin, following]
    return tables


class OtherWaveTest(unittest.TestCase):
    def test_all_parent_numbers_and_both_wave_types(self):
        for parent in (1, 3, 5):
            for motive in ('true', 'false'):
                with self.subTest(parent=parent, motive=motive):
                    row = extract(split_fixture(parent, motive), 36000)[0][-1]
                    self.assertTrue(row['complete'])
                    self.assertEqual(row['successor_kind'], 'OTHER_WAVE')
                    self.assertEqual(row['successor_origin']['time'], row['end']['time'])

    def test_downward_parent(self):
        tables = split_fixture()
        tables['legs'][0]['is_uptrend'] = 'false'
        for point in tables['points']:
            point['price'] = str(Decimal('200') - Decimal(point['price']))
            point['is_peak'] = 'false' if point['is_peak'] == 'true' else 'true'
            point['is_uptrend'] = 'false' if point['is_uptrend'] == 'true' else 'true'
        self.assertTrue(extract(tables, 36000)[0][-1]['complete'])

    def test_bad_boundary_and_reversal_rejected(self):
        cases = [(4, 'price', '101.001'), (4, 'time', '14000'), (4, 'is_peak', 'false'),
                 (4, 'is_uptrend', 'true'), (4, 'is_added', 'true'), (4, 'is_correct', 'true'),
                 (4, 'frame', '16388'), (4, 'point_index', '2'), (4, 'elliot_index', '2'),
                 (5, 'is_added', 'true'), (5, 'is_correct', 'true'), (5, 'time', '36000'),
                 (5, 'is_uptrend', 'true'), (5, 'is_motive', 'false'), (5, 'is_peak', 'true'),
                 (5, 'price', '102'), (5, 'elliot_index', '2'), (5, 'bar_index', '20')]
        for index, field, value in cases:
            with self.subTest(index=index, field=field, value=value):
                tables = split_fixture()
                tables['points'][index][field] = value
                self.assertFalse(extract(tables, 36000)[0][-1]['complete'])

    def test_multiple_boundary_candidates_are_rejected(self):
        tables = split_fixture()
        tables['points'] += [dict(point, wave_index='2') for point in tables['points'][-2:]]
        row = extract(tables, 36000)[0][-1]
        self.assertFalse(row['complete'])
        self.assertEqual(row['completion_reason'], 'AMBIGUOUS_OTHER_WAVE')

    def test_split_preserves_completion_and_records_evidence_change(self):
        tracker = PilotTracker(3600, 100000)
        original = extract(fixture(length=3), 36000)[0][-1]
        split = extract(split_fixture(), 39600)[0][-1]
        tracker.observe(1, 36000, 1, 'one', [original])
        tracker.observe(2, 39600, 2, 'two', [split])
        result = tracker.result()
        self.assertEqual(result['records'][0]['reopenings'], 0)
        self.assertEqual(result['event_counts']['COMPLETION_EVIDENCE_CHANGED'], 1)
        self.assertEqual(result['shape_summary']['overall']['count'], 1)
        self.assertEqual(extract(split_fixture(), 39600, POLICY_V1)[0][-1]['complete'], False)


def long_fixture(length=7, parent=3, up=True):
    """Keep the original five sublegs and append alternating higher-numbered points."""
    tables = fixture(parent=parent)
    tables['points'] = tables['points'][:6]
    labels = ('', 'i', 'ii', 'iii', 'iv', 'v', 'vi', 'vii', 'viii', 'ix', 'x', 'xi')
    for index in range(6, length + 1):
        price = Decimal('101.10') + Decimal(index - 6) / 10
        if index % 2:
            price += Decimal('.60')
        previous = tables['points'][-1]
        tables['points'].append(dict(previous, point_index=str(index), elliot_index=str(parent),
                                    sub_label=labels[index], time=str((index + 1) * 3600),
                                    bar_index=str(20 - index), price=str(price),
                                    pips=str(abs(price - Decimal(previous['price'])) / Decimal('.01')),
                                    is_peak=str(index % 2 == 1).lower()))
    tables['legs'][0].update(end_point_index=str(length), constituent_points=str(length))
    if not up:
        tables['legs'][0]['is_uptrend'] = 'false'
        for point in tables['points']:
            point['price'] = str(Decimal('200') - Decimal(point['price']))
            point['is_peak'] = 'false' if point['is_peak'] == 'true' else 'true'
            point['is_uptrend'] = 'false'
    return tables


class LongSequenceTest(unittest.TestCase):
    def test_seven_and_nine_points_only_extract_i_iii_v(self):
        for length in (7, 9):
            for parent in (1, 3, 5):
                for up in (True, False):
                    with self.subTest(length=length, parent=parent, up=up):
                        rows, _ = extract(long_fixture(length, parent, up), 100000)
                        self.assertEqual([row['label'] for row in rows], ['i', 'iii', 'v'])
                        self.assertEqual([row['successor']['sub_label'] for row in rows], ['ii', 'iv', 'vi'])
                        self.assertTrue(all(row['complete'] for row in rows))
                        self.assertEqual([row['pips'] for row in rows], ['60', '80', '80'])

    def test_later_virtual_tail_does_not_invalidate_earlier_legs(self):
        for flag in ('is_added', 'is_correct'):
            tables = long_fixture()
            tables['points'][-1][flag] = 'true'
            rows, _ = extract(tables, 28800)
            self.assertTrue(all(row['complete'] for row in rows))

    def test_invalid_vi_does_not_complete_v(self):
        for flag in ('is_added', 'is_correct'):
            tables = long_fixture()
            tables['points'][6][flag] = 'true'
            rows, _ = extract(tables, 100000)
            self.assertTrue(rows[0]['complete'] and rows[1]['complete'])
            self.assertFalse(rows[2]['complete'])
        self.assertFalse(extract(long_fixture(), 25200)[0][-1]['complete'])

    def test_label_gaps_duplicates_order_and_unknown_length_rejected(self):
        for value in ('', 'iv', 'vii', 'unknown'):
            tables = long_fixture()
            tables['points'][6]['sub_label'] = value
            rows, _ = extract(tables, 100000)
            self.assertTrue(all(row['status'] == 'INVALID_LABEL_SEQUENCE' and not row['complete'] for row in rows))
        for length in (6, 8, 11):
            rows, _ = extract(long_fixture(length), 100000)
            self.assertTrue(all(row['status'] == 'INVALID_LABEL_SEQUENCE' for row in rows))

    def test_long_parent_membership_and_order_checked(self):
        for field, value, status in [('elliot_index', '5', 'INVALID_PARENT_CONTEXT'),
                                     ('is_motive', 'false', 'INVALID_PARENT_CONTEXT'),
                                     ('is_uptrend', 'false', 'INVALID_PARENT_CONTEXT'),
                                     ('point_index', '9', 'INVALID_PARENT_CONTEXT'),
                                     ('time', '1000', 'INVALID_POINT_ORDER'),
                                     ('bar_index', '20', 'INVALID_POINT_ORDER'),
                                     ('is_peak', 'false', 'INVALID_POINT_ORDER')]:
            with self.subTest(field=field):
                tables = long_fixture()
                tables['points'][7][field] = value
                self.assertTrue(all(row['status'] == status and not row['complete'] for row in extract(tables, 100000)[0]))
        tables = long_fixture()
        tables['legs'][0]['constituent_points'] = '9'
        self.assertTrue(all(row['status'] == 'INVALID_PARENT_CONTEXT' for row in extract(tables, 100000)[0]))

    def test_invalid_origin_or_leg_endpoints_remain_rejected(self):
        for index in (0, 4, 5):
            tables = long_fixture()
            tables['points'][index]['is_added'] = 'true'
            self.assertFalse(extract(tables, 100000)[0][-1]['complete'])
        tables = long_fixture()
        tables['points'][5]['pips'] = '999'
        self.assertEqual(extract(tables, 100000)[0][-1]['status'], 'POINT_PIPS_MISMATCH')

    def test_legacy_policies_keep_long_sequences_excluded(self):
        for policy in (POLICY_V1, POLICY_V2):
            rows, _ = extract(long_fixture(), 100000, policy)
            self.assertTrue(all(row['status'] == 'INVALID_LABEL_SEQUENCE' for row in rows))

    def test_extension_does_not_reopen_or_replace_first_completion(self):
        tracker = PilotTracker(3600, 200000)
        short, _ = extract(fixture(), 100000)
        extended, _ = extract(long_fixture(), 103600)
        tracker.observe(1, 100000, 1, 'short', short)
        tracker.observe(2, 103600, 2, 'long', extended)
        result = tracker.result()
        self.assertEqual(result['event_counts'].get('REOPENED', 0), 0)
        self.assertEqual(result['shape_summary']['overall']['count'], 3)
        self.assertTrue(all(row['first_completion']['observation_id'] == 1 for row in result['records']))


class TrackingTest(unittest.TestCase):
    def tracker(self):
        return PilotTracker(3600, 100000)

    def observe(self, tracker, sequence, item):
        tracker.observe(sequence, 36000 + sequence * 3600, sequence, 'hash', [item] if item else [])

    def test_first_seen_complete_is_reference_only(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate(True))
        self.observe(tracker, 2, candidate(True))
        result = tracker.result()
        self.assertEqual(result['adopted_summary']['overall']['count'], 0)
        self.assertEqual(result['observed_completion_reference_summary']['overall']['count'], 1)
        self.assertEqual(result['reason_counts'], {'FIRST_SEEN_COMPLETE': 1})

    def test_continuous_completion_deduplicated_and_immutable(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate())
        self.observe(tracker, 2, candidate(True))
        updated = deepcopy(candidate(True))
        updated.update(parent_wave_index='4', end_price='100.90', pips='90')
        self.observe(tracker, 3, updated)
        self.observe(tracker, 4, candidate())
        result = tracker.result()
        self.assertEqual(result['adopted_summary']['overall']['count'], 1)
        self.assertEqual(result['records'][0]['first_completion']['values']['pips'], '60')
        self.assertEqual(result['records'][0]['reopenings'], 1)

    def test_disappearance_and_gap_not_continuous(self):
        for gap in (False, True):
            tracker = self.tracker()
            self.observe(tracker, 1, candidate())
            if gap:
                tracker.gap(2, 43200, 43200, 'FAILED')
            else:
                self.observe(tracker, 2, None)
            self.observe(tracker, 3, candidate(True))
            reasons = tracker.result()['records'][0]['exclusion_reasons']
            self.assertIn('AFTER_GAP' if gap else 'AFTER_DISAPPEARANCE', reasons)
            self.assertEqual('GAP_BEFORE_COMPLETION' in reasons, gap)

    def test_geometry_with_changed_identity_is_not_merged(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate())
        self.observe(tracker, 2, candidate(True))
        changed = candidate(True)
        changed.update(key='different-parent', parent_key='different', parent_number=1)
        self.observe(tracker, 3, changed)
        result = tracker.result()
        self.assertEqual(len(result['records']), 2)
        self.assertEqual(len(result['identity_change_candidates']), 1)
        self.assertEqual(result['reason_counts']['IDENTITY_CHANGE_CANDIDATE'], 2)
        self.assertEqual(result['adopted_summary']['overall']['count'], 0)
        self.assertEqual(result['observed_completion_reference_summary']['overall']['count'], 2)
        self.assertEqual(result['identity_filtered_reference_summary']['overall']['count'], 0)

    def test_duplicate_identity_is_not_arbitrarily_selected(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate())
        tracker.observe(2, 43200, 2, 'hash', [candidate(True), candidate(True)])
        self.observe(tracker, 3, candidate(True))
        self.assertIn('AMBIGUOUS_IDENTITY', tracker.result()['records'][0]['exclusion_reasons'])

    def test_gap_open_boundary(self):
        gap = dict(lower=100, upper=200, lower_inclusive=False, upper_inclusive=False)
        self.assertFalse(intersects(gap, 0, 100))
        self.assertFalse(intersects(gap, 200, 300))
        self.assertTrue(intersects(gap, 101, 199))

    def test_first_seen_is_primary_shape_but_not_tracking(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate(True))
        result = tracker.result()
        self.assertEqual(result['shape_summary']['overall']['count'], 1)
        self.assertEqual(result['tracking_summary']['overall']['count'], 0)
        self.assertEqual(result['classification_cutoff']['sequence_no'], 1)

    def test_same_interval_new_label_counted_once_as_changed(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate(True))
        changed = candidate(True)
        changed.update(key='new-label', label='iii', parent_key='different-parent')
        self.observe(tracker, 2, changed)
        result = tracker.result()
        self.assertEqual(len(result['records']), 2)
        self.assertEqual(result['shape_summary']['overall']['count'], 1)
        self.assertEqual(result['shape_summary']['by_label']['CHANGED']['count'], 1)
        self.assertEqual(result['shape_summary']['by_label']['i']['count'], 0)
        self.assertEqual(result['shape_records'][0]['first_completion']['observation_id'], 1)

    def test_later_incomplete_label_change_is_retained(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate(True))
        changed = candidate()
        changed.update(key='new-label', label='iii')
        self.observe(tracker, 2, changed)
        self.assertEqual(tracker.result()['shape_summary']['by_label']['CHANGED']['count'], 1)

    def test_shape_keeps_first_geometry_after_extension(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate(True))
        changed = candidate(True)
        changed.update(end_price='101.00', pips='100', end_time=9000)
        self.observe(tracker, 2, changed)
        result = tracker.result()
        self.assertEqual(result['shape_summary']['overall']['count'], 1)
        self.assertEqual(result['shape_records'][0]['first_completion']['values']['pips'], '60')

    def test_shared_key_with_different_first_geometries_is_not_joined(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate(True))
        changed = candidate(True)
        changed.update(end_price='101.00', pips='100', end_time=9000)
        self.observe(tracker, 2, changed)
        changed.update(key='new-key')
        self.observe(tracker, 3, changed)
        result = tracker.result()
        self.assertEqual(len(result['shape_records']), 2)
        self.assertEqual(result['shape_reason_counts']['CROSS_GEOMETRY_IDENTITY'], 1)

    def test_gap_and_disappearance_are_historical_only(self):
        tracker = self.tracker()
        self.observe(tracker, 1, candidate())
        tracker.gap(2, 43200, 43200, 'FAILED')
        self.observe(tracker, 3, candidate(True))
        result = tracker.result()
        self.assertEqual(result['shape_summary']['overall']['count'], 1)
        self.assertEqual(result['tracking_summary']['overall']['count'], 0)
        self.assertTrue(result['shape_records'][0]['first_completion']['gap_evidence'])

    def test_out_of_period_first_completion_is_not_replaced(self):
        tracker = PilotTracker(45000, 100000)
        self.observe(tracker, 1, candidate(True))
        changed = candidate(True)
        changed.update(start_time=46000, end_time=47000)
        self.observe(tracker, 4, changed)
        result = tracker.result()
        self.assertEqual(result['shape_summary']['overall']['count'], 0)
        self.assertIn('COMPLETION_OUTSIDE_PERIOD', result['shape_records'][0]['exclusion_reasons'])

    def test_ambiguous_identity_excludes_shape(self):
        tracker = self.tracker()
        tracker.observe(1, 39600, 1, 'hash', [candidate(True), candidate(True)])
        self.observe(tracker, 2, candidate(True))
        result = tracker.result()
        self.assertEqual(result['shape_summary']['overall']['count'], 0)
        self.assertEqual(result['shape_reason_counts'], {'AMBIGUOUS_IDENTITY': 1})

    def test_ambiguous_evidence_does_not_establish_continuity(self):
        tracker = self.tracker()
        ambiguous = candidate()
        ambiguous['completion_reason'] = 'AMBIGUOUS_OTHER_WAVE'
        self.observe(tracker, 1, ambiguous)
        self.observe(tracker, 2, candidate(True))
        result = tracker.result()
        self.assertEqual(result['shape_summary']['overall']['count'], 1)
        self.assertEqual(result['tracking_summary']['overall']['count'], 0)
        self.assertEqual(result['records'][0]['first_completion']['kind'], 'AFTER_AMBIGUOUS_EVIDENCE')


if __name__ == '__main__':
    unittest.main()
