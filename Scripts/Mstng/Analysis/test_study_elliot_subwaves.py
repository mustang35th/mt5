"""Check internal-wave extraction, completion evidence and conservative pilot sampling."""

from copy import deepcopy
from decimal import Decimal
import unittest

from study_elliot_subwaves import extract, intersects, PilotTracker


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
        self.assertEqual(extract(tables, 36000)[0][-1]['successor_kind'], 'CORRECTIVE_WAVE')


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


if __name__ == '__main__':
    unittest.main()
