"""List and all-symbol alert lifecycle and execution order contracts."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[5]
BASE = ROOT / "Include/Mstng/Indicator/ZigZagElliot"
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Elliot/Tests"))
from ListEntry.test_d1_list_ema_contract import compact, method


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
        shared = read("Analysis/ElliotAnalysisResources")
        self.assert_order(method(resources, "initialize"), "this.createSymbols()", "resolveTargetSymbols(",
                          "this.getTargetSymbolCount()", "warmUpTargetSymbols(", "this.createHandles(")
        self.assert_order(method(shared, "createSymbols"), "new SymbolNameInfoAll(", "setAll()")
        self.assert_order(method(shared, "createHandles"), "new OscillatorHandleManager(",
                          "setSymbolNameInfoAll(", "setTimeframesFromMn1ToAll()")
        self.assert_order(method(controller, "destroy"), "EventKillTimer()", "this.retry.reset()",
                          "this.panels.destroy()", "this.alerts.destroy()", "this.decisions.destroy()",
                          "this.resources.destroy()", "this.history.reset()")
        self.assertIn("this.releaseAnalysisResources()", method(resources, "destroy"))
        self.assert_order(method(shared, "releaseAnalysisResources"), "delete this.oscillatorHandleManager",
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

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_all_symbols_are_evaluated_before_any_save(self):
        # Execute the actual control flow with deterministic quotes, decisions and a fake DB.
        source = {}
        for name, owner in (("execute", "Mtf3In3AlertAllController"), ("evaluateSymbol", "Mtf3In3AlertAllEvaluator")):
            code = method(read("Alert/" + owner), name).replace("::", ".")
            source[name] = re.sub(r"\b(?:Mtf3In3AlertAllAnchorStatus|ElliotAll|bool|string|int|datetime)\s+\*?",
                                  "let ", code)
        harness = r"""
const code = JSON.parse(require("fs").readFileSync(0, "utf8"));
const execute = new Function("fromElliotAllList", "fromH1BarTime", code.execute);
const evaluate = new Function("fromState", "fromElliotAllList", "fromH1BarTime",
                              "fromDecisionTime", "fromPersistenceAllowed", "fromMethod", code.evaluateSymbol);
globalThis.MTF3_IN3_ALERT_ALL_ANCHOR_READY = 1;
globalThis.MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED = 2;
globalThis.NULL = null;
globalThis.__FUNCTION__ = "execute";
function simulate(mode) {
    const events = [];
    let index = 0;
    const state = {
        symbolName: "test",
        expertAdvisor: {isAlert: mode !== "no-alert", analyze() {events.push("evaluate");}},
    };
    globalThis.TimeCurrent = () => mode === "clock" && index === 12 ? 1001 : 1000;
    globalThis.Mtf3In3AlertReadiness = {
        isBatchReady: () => mode !== "incomplete",
        findElliotAll: () => ({tradeTimeInfo: {serverTime: 1000}}),
        isSymbolStateReady: () => mode !== "invalid" || index !== 12,
        isSymbolAnchorReady: () => mode !== "anchor" || index !== 12,
    };
    globalThis.Mtf3In3AlertPendingSnapshots = {
        hasPendingSnapshots: () => mode === "pending",
        stageSnapshot() {events.push("stage"); return mode !== "build" || index !== 12;},
        savePendingSnapshots() {events.push("save"); return mode !== "save";},
    };
    const context = {
        prepareAnchor: () => mode === "completed" ? 2 : 1,
        handleUnavailableAnchor() {events.push("retry");},
        window: {isDecisionWithinH1Anchor: () => true, evaluationStartedH1BarTime: 0},
        settings: {isPersistenceAllowed: () => mode !== "warmup"},
        symbolStates: {Total: () => 28, At(i) {index = i; return state;}},
        config: {},
        run: {databaseRun: {}, setFatalError() {events.push("fatal");},
              completeEvaluation() {events.push("complete"); return true;}},
        evaluateSymbol: evaluate,
    };
    context.evaluator = context;
    return [execute.call(context, {}, 900), events];
}
const modes = ["ok", "no-alert", "warmup", "completed", "pending", "incomplete",
               "invalid", "clock", "anchor", "build", "save"];
process.stdout.write(JSON.stringify(Object.fromEntries(modes.map(m => [m, simulate(m)]))));
"""
        completed = subprocess.run([shutil.which("node"), "-e", harness], input=json.dumps(source),
                                   text=True, encoding="utf8", capture_output=True, timeout=10)
        self.assertEqual(completed.returncode, 0, completed.stderr)
        result = json.loads(completed.stdout)
        batch = ["evaluate", "stage"] * 28
        self.assertEqual(result["ok"], [True, batch + ["save", "complete"]])
        for mode in ("warmup", "no-alert"):
            self.assertEqual(result[mode], [True, ["evaluate"] * 28 + ["save", "complete"]])
        self.assertEqual(result["completed"], [True, []])
        self.assertEqual(result["pending"], [False, ["fatal"]])
        self.assertEqual(result["incomplete"], [False, ["retry"]])
        for mode, size in (("invalid", 24), ("clock", 25), ("anchor", 25), ("build", 26)):
            self.assertEqual(result[mode], [False, batch[:size] + ["fatal"]])
        self.assertEqual(result["save"], [False, batch + ["save", "fatal"]])
