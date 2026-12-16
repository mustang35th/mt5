import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Reports"))

from h1_motive_pips_report import extract_legs, summarize


def point(observed=10000, time=7200, price=101, pips=100, wave=1,
          motive=1, up=1, added=0, peak=1, **kwargs):
    return dict(observationId=observed, runId=1, observedAt=observed,
                pointTime=time, price=price, pips=pips, wave=wave,
                label=str(wave), motive=motive, up=up, added=added,
                peak=peak, corrected=0, pipSize=.01, **kwargs)


class MotivePipsTests(unittest.TestCase):
    def test_repeated_observations_and_moving_endpoint_are_not_multiple_legs(self):
        rows = [point(), point(10300), point(10600, price=101.2, pips=120),
                point(10900, time=10800, price=100.8, pips=40, wave=2, peak=0)]
        legs, excluded = extract_legs(rows)
        self.assertEqual(len(legs), 1)
        self.assertEqual(legs[0]["pips"], 120)
        self.assertEqual(legs[0]["observationId"], 10600)
        self.assertEqual(legs[0]["confirmationId"], 10900)

    def test_virtual_retracement_is_not_confirmation(self):
        rows = [point(), point(10300, time=10000, price=100.7, pips=30, wave=2, peak=0, added=1)]
        legs, excluded = extract_legs(rows)
        self.assertEqual(legs, [])
        self.assertEqual(excluded["pendingAtEnd"], 1)
        self.assertEqual(excluded["virtualPointRows"], 1)

    def test_wrong_preceding_price_missing_pips_and_gap_are_excluded(self):
        for first, second in ((point(), point(10300, time=10000, price=100.7, pips=20, wave=2, peak=0)),
                              (point(pips=None), point(10300, time=10000, price=100.7, pips=30, wave=2, peak=0)),
                              (point(), point(12000, time=10800, price=100.7, pips=30, wave=2, peak=0))):
            with self.subTest(second=second):
                self.assertEqual(extract_legs([first, second])[0], [])

    def test_down_fifth_followed_by_correction(self):
        rows = [point(price=99, up=0, peak=0, wave=5),
                point(10300, time=10000, price=99.3, pips=30, wave=1, motive=0, up=1, peak=1)]
        legs, excluded = extract_legs(rows)
        self.assertEqual(len(legs), 1)
        self.assertEqual(legs[0]["up"], 0)
        self.assertEqual(legs[0]["wave"], 5)

    def test_repeated_confirmations_and_ambiguous_repainting(self):
        first = [point(), point(10300, time=10000, price=100.7, pips=30, wave=2, peak=0)]
        repeated = first + [point(10600), point(10900, time=10800, price=100.7, pips=30, wave=2, peak=0)]
        legs, excluded = extract_legs(repeated)
        self.assertEqual(len(legs), 1)
        self.assertEqual(excluded["duplicateConfirmations"], 1)
        revised = first + [point(10600, time=10000, price=101.2, pips=120),
                           point(10900, time=10800, price=100.7, pips=50, wave=2, peak=0)]
        legs, excluded = extract_legs(revised)
        self.assertEqual(legs, [])
        self.assertEqual(excluded["ambiguousOriginCandidates"], 2)

    def test_statistics_and_empty_sample(self):
        self.assertEqual(summarize([10, 20, 30, 40]), dict(count=4, mean=25, median=25, p75=32.5, p90=37, maximum=40))
        self.assertIsNone(summarize([])["median"])


if __name__ == "__main__":
    unittest.main()
