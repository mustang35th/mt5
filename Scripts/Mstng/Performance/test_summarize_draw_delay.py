"""描画の同期遅延と再利用率の集計を検証する。"""
import unittest

from SummarizeDrawDelay import summarize


class DrawDelayTest(unittest.TestCase):
    def test_workload_by_build(self):
        line = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,H1)\tTIMING timerMs=1 buildTime=123 Work(sqlRows=7 panelRowUs=6)"
        counts = summarize([line, line])
        self.assertEqual((counts["work_sqlRows"], counts["work_panelRowUs"], counts["buildWindows_123"]), (14, 12, 2))

    def test_view_errors_are_window_samples_not_failed_points(self):
        header = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,M5)\t"
        counts = summarize([
            header + "TIMING timerMs=1 Work(viewApiShiftSize=3 viewInvalidRange=1) ViewError(field=viewApiShiftSize code=4101)",
            header + "M5_OBS_TIMING MarkerPos(view=301)",
        ])
        self.assertEqual(counts["work_viewApiShiftSize"], 3)
        self.assertEqual(counts["work_viewInvalidRange"], 1)
        self.assertEqual(counts["viewErrorWindows_viewApiShiftSize_4101"], 1)
        self.assertEqual(counts["markerPeak_view"], 301)

    def test_window_and_split_peaks_are_not_summed(self):
        header = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,M5)\tTIMING timerMs=1 "
        counts = summarize([header + "maxTimerMs=880.0 windowMaxMs=50.2 Work(markerProjectMaxMs=160 auditAxisUs=11)",
                            header + "maxTimerMs=880.0 windowMaxMs=10.0 Work(markerProjectMaxMs=290 auditAxisUs=13)",
                            header + "maxTimerMs=881.0"])
        self.assertEqual((counts["windowMaxMs"], counts["work_markerProjectMaxMs"], counts["work_auditAxisUs"]),
                         (50.2, 290, 24))

    def test_marker_timer_passes_and_view_failure_streak(self):
        prefix = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,M5)\tTIMING timerMs=1 Work("
        counts = summarize([prefix + "markerDrawPass=2 markerDrawRepeat=1 markerViewFailMax=7)",
                            prefix + "markerDrawPass=3 markerDrawRepeat=1 markerViewFailMax=3)"])
        self.assertEqual((counts["work_markerDrawPass"], counts["work_markerDrawRepeat"], counts["work_markerViewFailMax"]),
                         (5, 2, 7))

    def test_wave_decisions_and_correction_lookup_totals(self):
        prefix = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,M5)\tTIMING timerMs=1 Work("
        counts = summarize([prefix + "waveRenderAnalysis=1 waveRenderSkipped=4 correctionDetailOpens=1 correctionDetailReads=1)",
                            prefix + "waveRenderSkipped=2 waveRenderRepair=1 correctionDetailReuses=3 correctionDetailHits=2 correctionDetailReads=1)"])
        self.assertEqual([counts["work_" + name] for name in
                          ("waveRenderAnalysis", "waveRenderSkipped", "waveRenderRepair", "correctionDetailOpens",
                           "correctionDetailReuses", "correctionDetailHits", "correctionDetailReads")], [1, 6, 1, 1, 3, 2, 2])

    def test_idle_peaks_are_not_summed_across_windows(self):
        prefix = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,M1)\tTIMING timerMs=1 Work("
        counts = summarize([prefix + "idleMaxBars=57245 idleH4Bars=25830 idleMaxBytes=3900000 idleMissCapture=1)",
                            prefix + "idleMaxBars=70000 idleH4Bars=20300 idleMaxBytes=0 idleMissCapture=2)"])
        self.assertEqual([counts["work_" + name] for name in
                          ("idleMaxBars", "idleH4Bars", "idleMaxBytes", "idleMissCapture")], [70000, 25830, 3900000, 3])

    def test_find_retry_peaks_and_copy_totals(self):
        prefix = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,M5)\tTIMING timerMs=1 Work("
        counts = summarize([prefix + "findMaxUs=300 auditFindMaxUs=100 alertRetryMaxUs=70 pointCopyCount=200 infoMaxUs=123 nameIndexMoves=5)",
                            prefix + "findMaxUs=200 auditFindMaxUs=120 alertRetryMaxUs=45 pointCopyCount=50 infoMaxUs=100 nameIndexMoves=3)"])
        self.assertEqual([counts["work_" + name] for name in
                          ("findMaxUs", "auditFindMaxUs", "alertRetryMaxUs", "pointCopyCount")], [300, 120, 70, 250])
        self.assertEqual((counts["work_infoMaxUs"], counts["work_nameIndexMoves"]), (123, 8))

    def test_resume_and_final_marker_application_are_separate_from_regular_timer_samples(self):
        prefix = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,M5)\tTIMING timerMs=1 timerBuckets=5,0,0,0,0 Work("
        counts = summarize([
            prefix + "markerResumeCalls=2 markerResumeUs=130000 markerResumeMaxUs=110000 markerResumeAtLeast100=1 "
                     "markerApplyCalls=1 markerApplyUs=1100 markerApplyMaxUs=1100)",
            prefix + "markerResumeCalls=1 markerResumeUs=21000 markerResumeMaxUs=21000 "
                     "markerApplyCalls=2 markerApplyUs=3100 markerApplyMaxUs=1800)",
        ])
        self.assertEqual((counts["timerSamples"], counts["timerAtLeast100"]), (10, 0))
        self.assertEqual((counts["work_markerResumeCalls"], counts["work_markerResumeUs"],
                          counts["work_markerResumeMaxUs"], counts["work_markerResumeAtLeast100"]), (3, 151000, 110000, 1))
        self.assertEqual((counts["work_markerApplyCalls"], counts["work_markerApplyUs"],
                          counts["work_markerApplyMaxUs"]), (3, 4200, 1800))

    def test_chart_change_and_marker_peaks_stay_separate_from_timer_totals(self):
        header = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,H4)\t"
        counts = summarize([
            header + "EVENT_TIMING TimerDetail(chartMs=40.0) ChartChangeDetail(viewMs=1.2 fitMs=8.5 layersMs=4.5)",
            header + "EVENT_TIMING ChartChangeDetail(viewMs=2.1 fitMs=0.5 layersMs=3.3)",
            header + "M5_OBS_TIMING MarkerPos( direct=20 shape=3 low=1)",
            header + "M5_OBS_TIMING MarkerPos( direct=3 cold=2)",
            header + "M5_OBS_TIMING drawProjectionMs=59.0",
            header + "TIMING timerMs=2 timerBuckets=90,6,1,2,1",
        ])
        self.assertEqual((counts["chartChangePeaks"], counts["chartPeak_fitUs"], counts["chartPeak_viewUs"]), (2, 9000, 3300))
        self.assertEqual((counts["markerPositionPeaks"], counts["markerPeak_direct"], counts["markerPeak_shape"]), (2, 23, 3))
        self.assertEqual((counts["timerSamples"], counts["timerAtLeast500Percent"]), (100, 3.0))

    def test_legacy_observation_metrics_do_not_mix_with_click_strength(self):
        header = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,H1)\t"
        counts = summarize([
            header + "M5_OBS_TIMING markerCheckMs=100.0 drawProjectionMs=105.2 drawMs=125.0",
            header + "M5_OBS_TIMING strengthMs=101.0 drawMs=102.0",
            header + "M5_OBS_CLICK strengthMs=100.0 drawMs=10.0",
            header + "M5_OBS_CLICK strengthMs=99.9 drawMs=10.0",
        ])
        self.assertEqual(counts["markerCheckMsAtLeast100"], 1)
        self.assertEqual(counts["drawProjectionMsAtLeast100"], 1)
        self.assertEqual(counts["drawMsAtLeast100"], 2)
        self.assertEqual(counts["click_strengthMsAtLeast100"], 1)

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

    def test_observation_clicks_are_separate_from_periodic_checks(self):
        header = "A\t0\t09:00:10.000\tZigZagElliot (USDJPY,H1)\t"
        result = summarize([header + "M5_OBS_CLICK bar=10:00 selected=1 totalMs=223.0 dbMs=100.0 selectMs=99.9 drawMs=10.0",
                            header + "M5_OBS_TIMING totalMs=1100.0 drawMs=1010.0",
                            header + "DRAW_SYNC DrawReuse(statusFinds=3)"])
        self.assertEqual(result["observationClicks"], 1)
        self.assertEqual(result["observationSamples"], 1)
        self.assertEqual(result["click_dbMsAtLeast100"], 1)
        self.assertEqual(result["click_selectMsAtLeast100"], 0)
        self.assertEqual(result["dbMsAtLeast100"], 0)
        self.assertEqual(result["statusFinds"], 3)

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
