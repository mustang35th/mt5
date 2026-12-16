"""Reject missing H4 evidence, invalid closure boundaries and incompatible pip data."""
from copy import deepcopy
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Reports"))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from audit_h4_saved_sources import inspect_h4
from aggregate_elliot_wave_history import parse_time
from report_h4_source_audit import complete_month_start
from Aggregate.test_study_h4_from_saved_points import h4_fixture


class SourceAuditTests(unittest.TestCase):
    def test_common_month_keeps_exact_boundary_and_advances_partial_month(self):
        for initial, expected in [('2021-05-01','2021-05-01'),
                                  ('2021-05-03','2021-06-01'),
                                  ('2021-12-31','2022-01-01')]:
            self.assertEqual(complete_month_start(parse_time(initial)),parse_time(expected))

    def setUp(self):
        self.cohort = dict(symbol='USDJPY', tester_period='16385')
        tables = h4_fixture()
        for point in tables['points']:
            point['next_time'] = '0'
        tables['run'] = [dict(self.cohort, status='OK')]
        tables['frames'] = [dict(frame='16388', status='OK', ohlc_audit='MATCH', current_time='115200')]
        self.payload = dict(tables=tables, read_errors=[])

    def test_valid_saved_boundary_and_native_pip(self):
        result = inspect_h4(self.payload,118800,self.cohort)
        self.assertEqual(result['pip_size'],'0.01')

    def test_missing_or_duplicate_h4_is_rejected(self):
        for frames in ([],self.payload['tables']['frames']*2):
            sample = deepcopy(self.payload)
            sample['tables']['frames'] = frames
            with self.assertRaisesRegex(ValueError,'H4 frame'):
                inspect_h4(sample,118800,self.cohort)

    def test_unavailable_points_and_missing_field_are_rejected(self):
        for mode in ('empty','field','sequence'):
            sample = deepcopy(self.payload)
            if mode == 'empty':
                sample['tables']['points'] = []
            elif mode == 'field':
                del sample['tables']['points'][0]['wave_confirmed']
            else:
                sample['tables']['points'][0]['point_index'] = '99'
            with self.assertRaises(ValueError):
                inspect_h4(sample,118800,self.cohort)

    def test_future_and_stale_h4_boundaries_are_rejected(self):
        for anchor in (115199,129600):
            with self.assertRaisesRegex(ValueError,'boundary'):
                inspect_h4(self.payload,anchor,self.cohort)

    def test_cohort_and_pip_conflicts_are_rejected(self):
        sample = deepcopy(self.payload)
        sample['tables']['legs'].append(dict(sample['tables']['legs'][0],pip_size='.0001'))
        with self.assertRaisesRegex(ValueError,'pip size'):
            inspect_h4(sample,118800,self.cohort)
        with self.assertRaisesRegex(ValueError,'cohort'):
            inspect_h4(self.payload,118800,dict(self.cohort,symbol='EURUSD'))


if __name__ == '__main__':
    unittest.main()
