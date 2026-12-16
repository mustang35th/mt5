"""Check exact candidate identity, confirmation independence and transition safety."""

import copy
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from resolve_elliot_wave_candidates import normalized_value, resolve_candidates
from Probe.test_verify_elliot_asof_probe import fixture
from track_elliot_wave_history import Tracker


def duplicate(tables, copies=2):
    """Keep both raw Wave contexts, with differing confirmation flags."""
    points = [point for point in tables["points"] if point["frame"] == "16385"]
    legs = list(tables["legs"])
    for point in points:
        point["wave_confirmed"] = "true"
    for leg in legs:
        leg["wave_confirmed"] = "true"
    for index in range(1, copies):
        tables["points"].extend(dict(point, wave_index=str(index), wave_confirmed="false") for point in points)
        tables["legs"].extend(dict(leg, wave_index=str(index), wave_confirmed="false") for leg in legs)
    tables["frames"][-1]["waves"] = str(copies)


def copied_points(tables):
    return [point for point in tables["points"] if point["frame"] == "16385" and point["wave_index"] == "1"]


class CandidateIdentityTests(unittest.TestCase):
    def test_mixed_three_sources_have_one_logical_candidate_and_no_mutation(self):
        tables = fixture()
        duplicate(tables, 3)
        before = copy.deepcopy(tables)
        items, resolutions = resolve_candidates(tables, 36000)
        self.assertEqual(tables, before)
        self.assertTrue(all(len(values) == 1 for values in items.values()))
        for resolution in resolutions.values():
            self.assertEqual((resolution['raw_candidate_count'], resolution['logical_candidate_count']), (3, 1))
            self.assertEqual((resolution['resolution_kind'], resolution['confirmed_state']), ('COALESCED', 'MIXED'))
            self.assertEqual(len(resolution['groups'][0]['members']), 3)

    def test_confirmation_never_makes_an_unfinished_fifth_leg_complete(self):
        tables = fixture()
        duplicate(tables)
        items, _ = resolve_candidates(tables, 36000)
        fifth = next(values[0] for key, values in items.items() if ':5:' in key)
        self.assertFalse(fifth['complete'])

    def test_same_confirmation_duplicates_also_coalesce(self):
        for confirmed in ('true', 'false'):
            tables = fixture()
            duplicate(tables)
            for name in ('points', 'legs'):
                for row in tables[name]:
                    row['wave_confirmed'] = confirmed
            _, resolutions = resolve_candidates(tables, 36000)
            self.assertTrue(all(row['resolution_kind'] == 'COALESCED' for row in resolutions.values()))
            self.assertEqual({row['confirmed_state'] for row in resolutions.values()},
                             {'CONFIRMED' if confirmed == 'true' else 'UNCONFIRMED'})

    def test_confirmation_flip_alone_creates_no_transition(self):
        tables = fixture()
        tracker = Tracker()
        tracker.accept(36000, resolve_candidates(tables, 36000)[0], tables)
        before = copy.deepcopy(tracker.events)
        for name in ('points', 'legs'):
            for row in tables[name]:
                row['wave_confirmed'] = 'true'
        tracker.accept(39600, resolve_candidates(tables, 39600)[0], tables)
        self.assertEqual(tracker.events, before)

    def test_fifth_completion_preserves_corrective_origin_evidence(self):
        tables = fixture()
        duplicate(tables)
        end = copied_points(tables)[-1]
        origin = dict(end, wave_index='2', point_index='0', is_motive='false', is_uptrend='false', elliot_index='0')
        following = dict(origin, point_index='1', elliot_index='1', time='32400', price='104', is_peak='false')
        tables['points'].extend((origin, following))
        items, resolutions = resolve_candidates(tables, 36000)
        key = next(key for key in items if ':5:' in key)
        self.assertTrue(items[key][0]['complete'])
        self.assertEqual(resolutions[key]['resolution_kind'], 'COALESCED')
        for member in resolutions[key]['groups'][0]['members']:
            witness = member['completion_evidence']
            self.assertEqual(witness['route'], 'corrective_wave')
            self.assertIsNotNone(witness['corrective_origin_row'])

    def test_origin_incoming_width_and_positions_do_not_split_identity(self):
        tables = fixture()
        duplicate(tables)
        for point in copied_points(tables):
            point['bar_index'] = str(int(point['bar_index']) + 5)
            point['next_time'] = '99999'
        copied_points(tables)[0]['pips'] = '124.600000000000'
        _, resolutions = resolve_candidates(tables, 36000)
        self.assertTrue(all(row['resolution_kind'] == 'COALESCED' for row in resolutions.values()))

    def test_different_price_flag_label_width_or_witness_remains_ambiguous(self):
        changes = (
            lambda tables: copied_points(tables)[1].update(price='102.0000000000001'),
            lambda tables: copied_points(tables)[1].update(is_added='true'),
            lambda tables: copied_points(tables)[1].update(is_correct='true'),
            lambda tables: copied_points(tables)[1].update(sub_label='i'),
            lambda tables: copied_points(tables)[1].update(pips='999'),
            lambda tables: copied_points(tables)[2].update(price='100.5'),
            lambda tables: copied_points(tables)[2].update(time='36000'),
        )
        for change in changes:
            with self.subTest(change=change):
                tables = fixture()
                duplicate(tables)
                change(tables)
                items, resolutions = resolve_candidates(tables, 36000)
                key = 'H1:UP:1:3600'
                self.assertEqual(len(items[key]), 2)
                self.assertEqual(resolutions[key]['resolution_kind'], 'CONFLICT')

    def test_partial_coalescence_preserves_a_conflicting_group(self):
        tables = fixture()
        duplicate(tables, 3)
        next(point for point in tables['points'] if point['frame'] == '16385'
             and point['wave_index'] == '2' and point['point_index'] == '1')['label'] = 'different'
        items, resolutions = resolve_candidates(tables, 36000)
        self.assertEqual(len(items['H1:UP:1:3600']), 2)
        self.assertEqual(resolutions['H1:UP:1:3600']['raw_candidate_count'], 3)

    def test_numeric_spelling_order_and_candidate_count_do_not_break_continuity(self):
        first, second = fixture(), fixture()
        duplicate(first)
        for leg in first['legs']:
            if leg['wave_index'] == '1':
                leg['start_price'] = format(float(leg['start_price']), '.12f')
        first['legs'].reverse()
        first['points'].reverse()
        tracker = Tracker()
        tracker.accept(36000, resolve_candidates(first, 36000)[0], first)
        count = len(tracker.events)
        tracker.accept(39600, resolve_candidates(second, 39600)[0], second)
        self.assertEqual(len(tracker.events), count)
        self.assertTrue(all(state['active'] for state in tracker.states.values()))
        self.assertEqual(normalized_value('price', '102.0000000000001'), '102.0000000000001')


if __name__ == '__main__':
    unittest.main()
