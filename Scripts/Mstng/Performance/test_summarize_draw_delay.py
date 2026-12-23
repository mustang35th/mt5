"""描画の同期遅延と再利用率の集計を検証する。"""
import unittest

from SummarizeDrawDelay import summarize


class DrawDelayTest(unittest.TestCase):
    def test_peak_age_and_window_boundaries(self):
        header = "A\t0\t00:00:10.000\tZigZagElliot (USDJPY,H1)\t"
        rows = [header + f"SLOW_TIMING WaveDraw(count=3 maxMs=130.0 ageMs={age}) chart={chart}"
                for chart, age in [(1, 900), (1, 899), (2, 850), (3, 799), (3, 798)]]
        rows.append(header.replace("ZigZagElliot ", "ZigZagElliotMonitor ") + rows[2])
        rows += [header + "DRAW_SYNC DrawReuse(frameChecks=3 frameHits=2 offscreenSkips=10)",
                 header + "DRAW_SYNC DrawReuse(frameChecks=1 frameHits=1 axisFinds=8)"]
        result = summarize(rows)
        self.assertEqual(result["peaks"], 5)
        self.assertEqual(result["sharedPeaks"], 3)
        self.assertEqual(result["frameHitPercent"], 75)
        self.assertEqual(result["offscreenSkips"], 10)
        self.assertEqual(result["axisFinds"], 8)
        self.assertEqual(summarize(rows, 48)["sharedPeaks"], 0)
