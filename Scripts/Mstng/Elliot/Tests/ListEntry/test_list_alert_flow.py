"""List and all-symbol alert lifecycle and execution order contracts."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[5]
BASE = ROOT / "Include/Mstng/Indicator/ZigZagElliot"
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Elliot/Tests"))
from ListEntry.test_d1_list_ema_contract import branch, compact, method, typed_body


def read(name):
    return (BASE / (name + ".mqh")).read_text(encoding="utf-8-sig")


class ListAlertFlowTests(unittest.TestCase):
    def assert_order(self, source, *steps):
        positions = [source.index(step) for step in steps]
        self.assertEqual(positions, sorted(positions), steps)

    def test_list_initialization_and_release_order(self):
        controller = read("List/ZigZagElliotListController")
        resources = read("List/ZigZagElliotListResources")
        self.assert_order(method(controller, "initialize"), "this.decisions.initializeDecisions(",
                          "this.history.initialize(", "this.resources.initialize(",
                          "this.alerts.initialize(", "this.panels.initialize(", "this.retry.initialize(")
        self.assert_order(method(resources, "initialize"), "setAll()", "resolveTargetSymbols(",
                          "this.getTargetSymbolCount()", "warmUpTargetSymbols(", "new OscillatorHandleManager(",
                          "setSymbolNameInfoAll(", "setTimeframesFromMn1ToAll()")
        self.assert_order(method(controller, "destroy"), "EventKillTimer()", "this.retry.reset()",
                          "this.panels.destroy()", "this.alerts.destroy()", "this.decisions.destroy()",
                          "this.resources.destroy()", "this.history.reset()")
        self.assert_order(method(resources, "destroy"), "delete this.oscillatorHandleManager",
                          "delete this.symbolNameInfoAll")

    def test_all_symbol_gate_and_pending_paths(self):
        controller = read("List/ZigZagElliotListController")
        alerts = read("List/ZigZagElliotListAlerts")
        self.assert_order(method(controller, "execute"), "this.alerts.stopIfFatal()", "iTime(",
                          "this.retry.begin(", "isTesterAnalysisHistoryReady(", "this.alerts.prepare(",
                          "this.executeAnalysis(")
        self.assert_order(method(alerts, "unavailable"), "handleUnavailableAnalysis(", "fromRetry.skip(", "stopIfFatal()")
        prepare = method(alerts, "prepare")
        self.assert_order(prepare, "if (!this.isEnabled())", "prepareEvaluationWindow(", "ANCHOR_SKIPPED",
                          "ANCHOR_FATAL", "prepareAnchor(", "ANCHOR_COMPLETED", "hasFatalError()")
        self.assertEqual(prepare.count("fromRetry.skip("), 3)
        self.assertEqual(prepare.count("TesterStop()"), 2)
        self.assertEqual(prepare.count("fromRetry.hasPendingAnalysis = true"), 1)
        apply = method(alerts, "applyAnalysis")
        self.assert_order(apply, "containsPendingAnalysis(", "handlePendingAnalysis(", "ANCHOR_PENDING",
                          "!= MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED", "this.alertAllController.execute(",
                          "isCollectionCompleted()", "TesterStop()")
        self.assertIn("fromRetry.hasPendingAnalysis = listAnalysisPending;", apply)
        self.assertNotIn("TesterStop(", controller)

    def test_normalized_settings_and_full_batch_precede_database_open(self):
        controller = read("Alert/Mtf3In3AlertAllController")
        settings = read("Alert/Mtf3In3AlertAllSettings")
        self.assert_order(method(controller, "initialize"), "this.config.applyH1EntryPolicy()",
                          "this.settings.applyInputs(", "this.settings.validateInputs(",
                          "this.initializeSymbolStates(", "this.run.initializeDatabase()", "this.initialized = true")
        self.assert_order(method(settings, "applyInputs"), "this.testerEvaluationStartTime =",
                          "if (this.testerEvaluationStartTime <= 0)",
                          "this.testerEvaluationStartTime = this.testerStartTime;")
        symbols = method(controller, "initializeSymbolStates")
        self.assert_order(symbols, "!info.isTarget", "new Mtf3In3AlertSymbolState", "state.initialize(",
                          "this.symbolStates.Add(state)", "delete state", "requiredTargetSymbolCount")
        self.assertIn("this.symbolStates.Total() == Mtf3In3AlertAllSettings::requiredTargetSymbolCount", symbols)
        self.assert_order(method(controller, "destroy"), "finalizeRun(", "releaseDatabase()", "symbolStates.Clear()")

    def test_snapshot_uses_same_clock_and_judgment_before_queueing(self):
        source = read("Alert/Save/Mtf3In3AlertPendingSnapshots")
        stage = compact(method(source, "stageSnapshot"))
        self.assert_order(stage, "fromState.pendingSnapshot.clear()", "Mtf3In3AlertSnapshotBuilder::build(",
                          "fromRun.databaseRun.runUid", "getJudgmentElliotAll()", "getCorrectionTimeFrame()",
                          "getJudgmentAlertText()", "if(!isBuilt", "alert.serverTime!=fromDecisionTime",
                          "alert.currentBarTime!=fromH1BarTime",
                          "isSymbolAnchorReady(fromState.symbolName,fromH1BarTime,fromDecisionTime)",
                          "returnfalse;", "alert.runId=fromRun.databaseRun.id", "hasPendingSnapshot=true;")
        self.assertEqual(stage.count("fromState.pendingSnapshot.clear()"), 2)
        self.assertNotIn("saveSnapshot(", stage)
        save = compact(method(source, "savePendingSnapshots"))
        self.assert_order(save, "saveSnapshot(", "state.lastSavedH1BarTime=", "state.clearPendingSnapshot()",
                          "fromRun.totalSavedCount++")
