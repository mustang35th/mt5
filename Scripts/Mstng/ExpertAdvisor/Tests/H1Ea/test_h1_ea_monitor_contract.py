"""Read-only monitoring and timing contracts, separate from entry decisions."""
from pathlib import Path
import unittest
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import with_h1_entry
from Shared.test_h1_ea_tester_warmup_contract import code_only, h1_multi_symbol_source, method

ROOT = Path(__file__).resolve().parents[5]

class MonitorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        def read(name):
            return (ROOT / name).read_text(encoding="utf-8-sig")
        cls.builder = read("Include/MstngH1Ea/Runtime/H1EaMonitorStateBuilder.mqh")
        cls.child = with_h1_entry(read("Include/MstngH1Ea/H1EaController.mqh"))
        cls.metrics = (ROOT / "Include/MstngEaCommon/Runtime/EaMultiSymbolMetrics.mqh").read_text(encoding="utf-8-sig")
        cls.parent = h1_multi_symbol_source()
        cls.panel = read("Include/MstngH1Ea/Presentation/H1EaStatusPanel.mqh")
        cls.expert = read("Experts/MstngH1EaAll.mq5")
        cls.config = read("Include/MstngH1Ea/Config/H1EaConfig.mqh")

    def test_snapshot_reads_memory_without_broker_or_database_queries(self):
        for body in (code_only(method(self.child, "getMonitorState")),
                     code_only(method(self.parent, "getMonitorState")), code_only(self.builder)):
            for forbidden in ("iTime(", "SymbolInfo", "loadDecision", "saveDecision", "reconcile(", "OrderSend",
                              "strategy.analyze", "canEnter", "recordCount", "entryState.finalize"):
                self.assertNotIn(forbidden, body)
        self.assertIn("this.entryState.getFinalizedBar()", method(self.child, "getMonitorState"))
        self.assertNotIn("fromState.finalizedBar = this.restoredDecisionBar", method(self.child, "getMonitorState"))

    def test_history_readiness_is_separate_from_analysis_and_trading_categories(self):
        child = code_only(method(self.child, "getMonitorState"))
        self.assertIn("fromState.historyReady = this.strategy.isHistoryPrepared()", child)
        parent = code_only(method(self.parent, "getMonitorState"))
        self.assertIn("if (fromState.symbols[i].historyReady)", parent)
        self.assertIn("fromState.historyReadyCount++", parent)
        monitor = (ROOT / "Include/MstngH1Ea/Runtime/H1EaMonitorState.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.historyReady = false", monitor)
        self.assertIn("struct H1EaMonitorState : public EaMonitorState", monitor)
        self.assertIn("EaMonitorState::reset()", monitor)
        common = (ROOT / "Include/MstngEaCommon/Runtime/EaMonitorState.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.historyReadyCount = 0", common)
        intraday = (ROOT / "Include/Mstng/ExpertAdvisor/ZigZagElliotEa/ZigZagElliotEaIntradayAll.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("getMonitorState(EaMonitorState &fromState)", intraday)
        self.assertNotIn("H1EaMonitorState", intraday)
        self.assertNotIn("floatingProfit", common)
        panel = method(self.panel, "draw")
        self.assertIn("fromState.symbolCount > 0 && fromState.historyReadyCount == fromState.symbolCount", panel)
        self.assertIn("履歴準備完了", panel)
        for name in ("evaluateEntry", "applyEntrySafety", "processScheduledEntry"):
            self.assertNotIn("historyReadyCount", method(self.child, name))

    def test_monitor_is_never_used_to_authorize_entries(self):
        for name in ("evaluateEntry", "applyEntrySafety", "processScheduledEntry", "getPendingEntryBar"):
            body = method(self.child, name)
            self.assertNotIn("getMonitorState", body)
            self.assertNotIn("category", body)
            self.assertNotIn("lastAnalysisMicros", body)
        self.assertNotIn("InpShowStatusPanel", method(self.config, "createCanonicalText"))

    def test_stop_reason_precedes_warmup_and_readiness(self):
        body = method(self.child, "getMonitorState")
        self.assertIn("if (!H1EaMonitorStateBuilder::applyAvailability(", body)
        for guard in ("this.leaseLost", "this.instanceLock.isHeld()", "this.auditStateLost", "this.databaseReady",
                      "ArraySize(this.decisionQueue) > 0", "this.executor.hasUnsavedEvents()"):
            self.assertLess(body.index(guard), body.index("H1EaMonitorStateBuilder::applyReadiness("))
        stops = method(self.builder, "applyAvailability")
        priority = ["!fromEnabled", "fromLeaseLost", "!fromLockHeld", "fromAuditLost", "!fromStorageReady",
                    "fromSavePending", "return true;", "return false;"]
        offsets = [stops.index(token, stops.index('fromState.category =')) for token in priority]
        self.assertEqual(offsets, sorted(offsets))
        readiness = method(self.builder, "applyReadiness")
        self.assertIn("fromPreparation.h1BarTime != fromCurrentBar", readiness)
        self.assertIn("fromRestoredBar != fromCurrentBar", readiness)
        self.assertIn("fromCurrentBar, this.restoredDecisionBar,", body)

    def test_aggregation_categories_are_exclusive_and_active_is_not_position_count(self):
        body = method(self.parent, "getMonitorState")
        for field in ("stoppedCount++", "preparingCount++", "watchingCount++", "activeTradeCount++"):
            self.assertIn(field, body)
        self.assertIn('else if (fromState.symbols[i].category == "PREPARING")', body)
        self.assertNotIn("PositionsTotal", body)
        self.assertIn("fromState.symbols[i].activeTrade", body)

    def test_analysis_timing_covers_success_and_failure_without_clocking_retry(self):
        for name, call in (("evaluateEntry", "this.strategy.analyze(snapshot)"), ("processTrail", "this.strategy.analyzeForTrail(trailSnapshot)")):
            body = code_only(method(self.child, name))
            self.assertLess(body.index("GetMicrosecondCount()"), body.index(call))
            self.assertEqual(body.count("this.recordAnalysisDuration(analysisStarted)"), 2)
        body = code_only(method(self.child, "recordAnalysisDuration"))
        self.assertIn("if (!this.persistencePreparation)", body)
        self.assertIn("GetMicrosecondCount()", body)
        for forbidden in ("nextEntry", "Retry", "entryState", "EventSetTimer", "H1EaClock"):
            self.assertNotIn(forbidden, body)

    def test_timer_metrics_do_not_include_render_and_warmup_resets_gap_baseline(self):
        body = code_only(method(self.metrics, "recordTimerDuration"))
        self.assertLess(body.index("this.lastTimerMicros = GetMicrosecondCount() - fromStarted"), body.index("this.logRuntimeMetrics(false)"))
        for name in ("onTimer", "onTick"):
            body = code_only(method(self.parent, name))
            self.assertIn("this.lastProtectionClock = 0", body)
            self.assertIn("this.lastProtectionGapMs = 0", body)
        body = code_only(method(self.metrics, "recordProtectionPass"))
        self.assertIn("EaClock::milliseconds()", body)
        self.assertNotIn("GetMicrosecondCount", body)

    def test_metrics_log_frequency_and_shutdown_record(self):
        body = method(self.metrics, "logRuntimeMetrics")
        self.assertIn("!fromForce && now < this.nextMetricsLogTick", body)
        self.assertIn("now + 60000", body)
        self.assertIn("now + 3600000", body)
        self.assertIn("this.logRuntimeMetrics(true)", method(self.parent, "shutdown"))

    def test_view_owns_no_strategy_controller_or_database(self):
        for forbidden in ("H1EaController", "H1EaMultiSymbolController", "OrderSend", "Database", "strategy.", "persistence."):
            self.assertNotIn(forbidden, code_only(self.panel))
        self.assertIn("MQL_VISUAL_MODE", method(self.panel, "canDraw"))
        self.assertIn("MQL_VISUAL_MODE", method(self.panel, "clear"))
        self.assertIn("ObjectsDeleteAll(this.chartId, this.objectPrefix, 0, -1)", method(self.panel, "clear"))

    def test_panel_is_throttled_and_updated_after_trading_work(self):
        self.assertIn("this.nextRefreshTick = now + 60000", method(self.panel, "draw"))
        body = method(self.expert, "updateStatusPanel")
        self.assertLess(body.index("!statusPanel.isRefreshDue()"), body.index("controller.getMonitorState(state)"))
        for name, dispatch in (("OnTick", "controller.onTick()"), ("OnTimer", "controller.onTimer()")):
            body = method(self.expert, name)
            self.assertLess(body.index(dispatch), body.index("updateStatusPanel()"))

    def test_view_uses_direction_colors_and_own_page_names(self):
        body = method(self.panel, "draw")
        formatter = (ROOT / "Include/MstngH1Ea/Presentation/H1EaStatusPanelFormatter.mqh").read_text(encoding="utf-8-sig")
        colors = method(formatter, "tradeColor")
        self.assertIn("this.formatter.tradeColor(state)", body)
        self.assertIn('fromState.activeTrade && fromState.tradeSide == "BUY"', colors)
        self.assertIn("result = clrDeepSkyBlue", colors)
        self.assertIn("result = clrLightCoral", colors)
        self.assertIn("this.layout.page * slots + i", body)
        layout = (ROOT / "Include/MstngH1Ea/Presentation/H1EaStatusPanelLayout.mqh").read_text(encoding="utf-8-sig")
        update = method(layout, "update")
        for condition in ("fromWidth >= 1196", "fromWidth < 596 || fromHeight < 240",
                          "MathMax(1, MathMin(14, rowCount))", "this.page = this.pageCount - 1"):
            self.assertIn(condition, update)
        self.assertIn("symbolIndex >= fromState.symbolCount", body)
        events = method(self.panel, "onChartEvent")
        self.assertIn('fromObjectName == this.objectPrefix + "Previous"', events)
        self.assertIn('fromObjectName == this.objectPrefix + "Next"', events)

if __name__ == "__main__":
    unittest.main()
