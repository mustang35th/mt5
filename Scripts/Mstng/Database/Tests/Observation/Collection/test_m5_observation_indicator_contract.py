"""M5 indicator input and status-display contracts (not a visual/runtime test)."""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[6]


def body(source, signature):
    start = source.index("{", source.index(signature)) + 1
    position, depth = start, 1
    while depth:
        depth += (source[position] == "{") - (source[position] == "}")
        position += 1
    return source[start:position - 1]


class ObservationIndicatorContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.indicator = (ROOT / "Indicators/ZigZagElliotM5ObservationAll.mq5").read_text(encoding="utf-8-sig")
        cls.initializer = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/ElliotObservationInitializer.mqh").read_text(encoding="utf-8-sig")
        cls.events = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/ElliotObservationEvents.mqh").read_text(encoding="utf-8-sig")
        cls.h1 = (ROOT / "Indicators/ZigZagElliotH1ObservationAll.mq5").read_text(encoding="utf-8-sig")
        cls.draw = (ROOT / "Include/Mstng/Draw/Observation/DrawH1ElliotObservationAllStatus.mqh").read_text(encoding="utf-8-sig")

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_live_timer_fallback_has_threshold_and_rate_limit(self):
        source = body(self.events, "bool shouldRunObservationFallback(").replace("this.", "")
        source = source.replace("ulong interval", "let interval").replace("(ulong)", "")
        harness = """
        let lastObservationTimer = 1000, lastObservationFallback = 0, timerSeconds = 2;
        let logs = 0;
        function PrintFormat() { logs++; }
        function due(fromNow) {""" + source + """}
        const result = [6999,7000,7001,8999,9000].map(due);
        lastObservationTimer = 9100;
        lastObservationFallback = 0;
        result.push(due(15100), logs);
        console.log(JSON.stringify(result));
        """
        self.assertEqual(json.loads(subprocess.check_output(["node", "-e", harness], timeout=10)),
                         [False, True, False, False, True, True, 2])
        self.assertIn("else if (this.isM5 && this.shouldRunObservationFallback(", body(self.events, "int onCalculate("))
        self.assertIn("lastObservationFallback = 0;", body(self.events, "void resetTimerGap("))

    def test_dedicated_database_and_collection_defaults(self):
        defaults = (ROOT / "Include/Mstng/Database/ZigZagElliotDatabaseDefaults.mqh").read_text(encoding="utf-8-sig")
        for name, key, filename in (
            ("observationDatabaseFileName", "ZZE_DATABASE_M5_OBSERVATION", "mstng-zigzag-elliot-m5-observation.sqlite"),
            ("observationCorrectionLiveDatabaseFileName", "ZZE_DATABASE_CORRECTION_LIVE", "mstng-zigzag-elliot-correction-live.sqlite"),
            ("observationCorrectionDatabaseFileName", "ZZE_DATABASE_CORRECTION_TEST", "mstng-zigzag-elliot-correction-test.sqlite"),
        ):
            with self.subTest(name=name):
                if name == "observationDatabaseFileName":
                    self.assertIn(f'{key}, testerDatabaseTarget, tester', self.indicator)
                else:
                    self.assertIn(f'const string {name} = {key};', self.indicator)
                self.assertIn(f'#define {key} "{filename}"', defaults)
        expected = {
            "observationDatabaseUseCommonFolder": "true",
            "observationTimerSeconds": "2",
            "observationDatabaseRetrySeconds": "15",
            "observationQueueCapacity": "672",
            "observationTesterSaveStartTime": "0",
        }
        shared = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/ElliotObservationDefaults.mqh").read_text(encoding="utf-8-sig")
        expected.update(statusPanelVisible="true", statusPanelDetailVisible="true",
                        statusPanelCorner="CORNER_LEFT_UPPER", statusPanelXDistance="12", statusPanelYDistance="12")
        for name, value in expected.items():
            with self.subTest(name=name):
                pattern = rf"input\s+\w+\s+{name}\s*=\s*(\w+);"
                token = re.search(pattern, self.indicator)[1]
                self.assertEqual(token, re.search(pattern, self.h1)[1])
                if token.startswith("ZZE_OBSERVATION_"):
                    self.assertIn(f"#define {token} {value}\n", shared)
                else:
                    self.assertEqual(token, value)
        self.assertEqual(self.indicator.count("input group"), 4)
        self.assertNotIn("04 補正保存先", self.indicator)
        for source in (self.h1, self.indicator):
            self.assertIn("TesterDatabaseTarget testerDatabaseTarget = TESTER_DB_VERIFICATION;", source)
            self.assertIn("DatabaseDestination::prepareWriter(testerDatabaseTarget, tester,", source)
        self.assertIn("observationCorrectionDatabaseFileName, testerDatabaseTarget, tester", self.indicator)
        self.assertNotIn('observationCorrectionEnabled', self.indicator)
        self.assertIn("panel, true, correctionDatabase);", self.indicator)
        self.assertIn('panel, false, "");', self.h1)

    def test_rejects_optimization_and_upper_tester_before_controller(self):
        creation = self.indicator.index("ElliotObservationInitializer::initialize(")
        self.assertLess(self.indicator.index("MQLInfoInteger(MQL_OPTIMIZATION)"), creation)
        self.assertLess(self.indicator.index("PeriodSeconds(_Period) > PeriodSeconds(PERIOD_M5)"), creation)
        self.assertLess(self.indicator.index("return INIT_PARAMETERS_INCORRECT"), creation)

    def test_entry_forwards_both_events_and_releases_owned_objects(self):
        for indicator, prefix in ((self.indicator, "m5Observation"), (self.h1, "observation")):
            self.assertIn("gHiddenBuffer, gObservationEvents, database, schedule, panel,", indicator)
            self.assertIn(f"observationDatabaseFileName, observationDatabaseUseCommonFolder, {prefix}Yearly, {prefix}FirstYear", indicator)
            self.assertIn("observationTimerSeconds, observationDatabaseRetrySeconds, observationTesterSaveStartTime, observationQueueCapacity", indicator)
            self.assertIn("statusPanelVisible, statusPanelCorner, statusPanelXDistance, statusPanelYDistance, statusPanelDetailVisible", indicator)
            self.assertIn("gObservationEvents.onCalculate(fromRatesTotal)", body(indicator, "int OnCalculate("))
            self.assertIn("gObservationEvents.onTimer()", body(indicator, "void OnTimer("))
            self.assertIn("gObservationEvents.destroy()", body(indicator, "void OnDeinit("))
        startup = body(self.initializer, "static int initialize(")
        self.assertLess(startup.index("DatabaseYear::configure("), startup.index("controller = new"))
        self.assertIn("fromSchedule.queueCapacity, fromM5, fromCorrectionDatabase, firstYear", startup)
        self.assertIn("fromPanel.detailVisible, fromM5", startup)
        self.assertEqual(startup.count("delete controller;"), 1)
        self.assertLess(startup.index("delete controller;"), startup.index("fromEvents.start("))
        self.assertIn("this.controller.onCalculate(fromRatesTotal)", body(self.events, "int onCalculate("))
        timer = body(self.events, "void onTimer(")
        self.assertLess(timer.index("this.resetTimerGap()"), timer.index("this.controller.onTimer()"))
        cleanup = body(self.events, "void destroy(")
        self.assertIn("delete this.statusView", cleanup)
        self.assertIn("delete this.controller", cleanup)

    def test_h1_default_layout_and_object_prefix_remain_separate(self):
        self.assertIn("bool fromCaptureQualityVisible = false", self.draw)
        for value in ("detailRowHeight = 18", '"H1ObsAll_"', '"M5ObsAll_"'):
            self.assertIn(value, self.draw)
        constructor = body(self.draw, "DrawH1ElliotObservationAllStatus(")
        row_height = int(re.search(r"this.summaryRowHeight = (\d+)", constructor).group(1))
        for name, previous in (("summaryPanelHeight", 139), ("detailPanelHeight", 275),
                               ("separatorYDistance", 128), ("detailFirstYDistance", 139)):
            value = int(re.search(rf"this\.{name} = (\d+)", constructor).group(1))
            self.assertEqual(value, previous + row_height)
        m5_height = re.findall(r"this.detailPanelHeight = (\d+)", constructor)[1]
        self.assertEqual(int(m5_height), 415 + row_height * 3)
        for name in ('summaryPanelHeight', 'separatorYDistance', 'detailFirstYDistance'):
            self.assertIn(f'this.{name} += 36;', constructor)
        self.assertRegex(self.draw, r"if \(this.captureQualityVisible\)\s*\{\s*this.detailRowHeight = 36;")

    def test_history_summary_is_separate_from_analysis_and_fits_its_own_row(self):
        summary = body(self.draw, "string buildSummaryText(")
        history = body(summary, "if (fromRowIndex == 4)")
        self.assertIn('historyText = "履歴準備"', history)
        self.assertIn('historyText = "履歴準備完了"', history)
        self.assertIn("fromStatus.targetCount > 0", history)
        self.assertIn("fromStatus.historyReadyCount == fromStatus.targetCount", history)
        self.assertIn("fromStatus.historyReadyCount, fromStatus.targetCount", history)
        self.assertNotIn("fromStatus.readyCount", history)
        self.assertIn("観測準備 %d/%d", body(summary, "if (fromRowIndex == 0)"))
        for signature in ("bool draw(", "bool create()", "void resetCache()"):
            self.assertIn("for (int i = 0; i < this.getSummaryRowCount(); i++)", body(self.draw, signature))
        self.assertIn("lastSummaryTexts[8]", self.draw)
        self.assertIn("lastSummaryColors[8]", self.draw)
        count = body(self.draw, 'int getSummaryRowCount()')
        self.assertIn('return 8;', body(count, 'if (this.captureQualityVisible)'))
        self.assertTrue(count.rstrip().endswith('return 6;'))

    def test_history_tooltip_reads_cached_state_and_keeps_existing_message(self):
        tooltip = body(self.draw, "string buildDetailTooltip(")
        self.assertIn("fromStatus.symbolHistoryReady[fromIndex]", tooltip)
        self.assertIn('historyText = "WAIT"', tooltip)
        self.assertIn('historyText = "OK"', tooltip)
        self.assertIn("fromStatus.symbolMessages[fromIndex]", tooltip)
        for forbidden in ("prepare(", "Bars(", "CopyRates(", "SeriesInfoInteger("):
            self.assertNotIn(forbidden, tooltip)
        self.assertIn('this.lastDetailTooltips[i] = ""', body(self.draw, "void resetCache()"))

    def test_quality_has_its_own_line_and_no_measurement_fallback(self):
        self.assertIn("this.detailRowHeight = 36", self.draw)
        self.assertIn("this.detailFirstYDistance + (rowIndex * this.detailRowHeight) + 17", self.draw)
        self.assertIn("metrics.hasAnalysisElapsedMs, metrics.analysisElapsedMs", self.draw)
        self.assertIn("metrics.hasCaptureElapsedMs, metrics.captureElapsedMs", self.draw)
        self.assertIn("metrics.hasAnalysisAttemptCount, metrics.analysisAttemptCount", self.draw)
        optional = self.draw.split("string formatOptionalLong(", 1)[1].split("string formatElapsed(", 1)[0]
        self.assertIn('if (!fromAvailable)', optional)
        self.assertIn('return "-";', optional)
        self.assertIn("return IntegerToString(fromValue)", optional)
        self.assertNotIn("fromValue == 0", optional)

    def test_quality_labels_identify_capture_bar_and_not_database_save(self):
        self.assertIn("symbolCaptureMetricsBarTimes[fromIndex]", self.draw)
        self.assertIn("Latest captured M5 (server):", self.draw)
        self.assertIn("Adopted quote time ms (server):", self.draw)
        self.assertIn("Captured values; DB Save status is shown separately.", self.draw)
        self.assertIn("OBJPROP_TOOLTIP, tooltip", self.draw)

    def test_indicator_does_not_trade_or_send_alerts(self):
        for forbidden in ("OrderSend(", "SendMail(", "SendNotification(", "Alert(", "ExpertAdvisorFactory"):
            self.assertNotIn(forbidden, self.indicator)


if __name__ == "__main__":
    unittest.main()
