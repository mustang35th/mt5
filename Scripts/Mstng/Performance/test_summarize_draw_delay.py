"""描画の同期遅延と再利用率の集計を検証する。"""
import unittest

from SummarizeDrawDelay import summarize


class DrawDelayTest(unittest.TestCase):
    def test_workload_by_build(self):
        line = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,H1)\tTIMING timerMs=1 buildTime=123 Work(sqlRows=7 panelRowUs=6)"
        counts = summarize([line, line])
        self.assertEqual((counts["work_sqlRows"], counts["work_panelRowUs"], counts["buildWindows_123"]), (14, 12, 2))

    def test_owner_find_times_and_fit(self):
        header = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,H1)\t"
        row = "DRAW_SYNC FindWave(count=3 totalUs=50) ViewChange(unchangedViews=9 fitChanges=1)"
        result = summarize([header + row, header + row, header + "M5_OBS_TIMING drawProjectionMs=120"])
        self.assertEqual((result["findWaveCalls"], result["findWaveUs"]), (6, 100))
        self.assertEqual((result["unchangedViews"], result["fitChanges"]), (18, 2))
        self.assertEqual(result["drawProjectionMsAtLeast100"], 1)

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

    def test_observation_thresholds_and_missing_reuse_data(self):
        header = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,H1)\t"
        rows = [header + "M5_OBS_TIMING firstBarMs=100.0 markerCheckMs=99.9 drawMs=101.0 dbMs=0.0",
                header + "DRAW_SYNC SyncPeak(api=ObjectFind us=100000)",
                header + "DRAW_SYNC DrawReuse(frameChecks=0 frameHits=0)"]
        result = summarize(rows)
        self.assertEqual(result["syncWindows"], 2)
        self.assertEqual(result["reuseWindows"], 1)
        self.assertEqual(result["observationSamples"], 1)
        self.assertEqual(result["firstBarMsAtLeast100"], 1)
        self.assertEqual(result["drawMsAtLeast100"], 1)
        self.assertEqual(result["markerCheckMsAtLeast100"], 0)
        self.assertNotIn("frameHitPercent", result)

    def test_time_window_and_weighted_timer_rates(self):
        header = "A\t0\t09:00:00.000\tZigZagElliot (USDJPY,H1)\t"
        first = header + "TIMING timerMs=1 timerBuckets=93,3,2,1,1"
        rows = [first, first.replace("09:00:00", "08:59:59"), first.replace("09:00:00", "09:01:00"),
                header + "TIMING timerMs=1 timerBuckets=100,0,0,0,0",
                header + "DRAW_SYNC ObjectFind(count=7) ChartXYToTimePrice(count=4) DrawReuse(markerFinds=2)"]
        result = summarize(rows, start="09:00:00", end="09:01:00")
        self.assertEqual(result["timerSamples"], 200)
        self.assertEqual(result["timerAtLeast100Percent"], 2)
        self.assertEqual(result["timerAtLeast1000Percent"], 0.5)
        self.assertEqual(result["ObjectFindCalls"], 7)
        self.assertEqual(result["ChartXYToTimePriceCalls"], 4)
        self.assertEqual(result["markerFinds"], 2)

    def test_legacy_and_new_windows_are_separate(self):
        header = "A\t0\t09:00:00.000\tZigZagElliot (USDJPY,H1)\t"
        result = summarize([header + "SLOW_TIMING BidAsk(count=4 maxMs=1000.0 ageMs=1) BidAskDetail(findUs=1000000)",
                            header + "DRAW_SYNC SyncPeak(api=ObjectFind us=1000000) FrameMiss(noFrame=5) DrawBudget(skips=2)",
                            header + "DRAW_SYNC SyncPeak(api=ChartGetInteger us=999999) FrameMiss(noFrame=3)"])
        self.assertEqual(result["bidAskPeakAtLeast1000"], 1)
        self.assertEqual(result["bidAskFindAtLeast1000"], 1)
        self.assertEqual(result["syncPeakAtLeast1000"], 1)
        self.assertEqual(result["syncPeakAtLeast1000_ObjectFind"], 1)
        self.assertEqual(result["noFrame"], 8)
        self.assertEqual(result["skips"], 2)
