"""M5 collector wiring contracts and extracted startup-control-flow regression.

H1 method fingerprints were captured from the pre-collector implementation.
The startup regression executes production method bodies in Node after replacing
MQL local type declarations; platform calls use deterministic history fixtures.
Native MT5/DB tests and a short real collection run remain separate checks.
"""
import hashlib
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[6]
INCLUDE = ROOT / "Include" / "Mstng"


def read(relative):
    return (INCLUDE / relative).read_text(encoding="utf-8-sig")


def body(source, signature):
    start = source.index("{", source.index(signature)) + 1
    position, depth = start, 1
    while depth:
        depth += (source[position] == "{") - (source[position] == "}")
        position += 1
    return source[start:position - 1]


def execute_startup_scenario(source, *, period, steps, tester=False, save_start=0):
    """Run real branch/assignment code, replacing only MQL local declarations."""
    methods = {}
    for name, signature in (
        ("prepareInitialTester", "bool prepareInitialTester("),
        ("prepareLiveBaseline", "void prepareLiveBaseline("),
        ("preparePreflight", "bool preparePreflight("),
        ("markCaptured", "void markCaptured("),
        ("markObservationRetry", "void markObservationRetry("),
        ("setSymbolStatus", "void setSymbolStatus("),
        ("getAnchorTimeFrameText", "string getAnchorTimeFrameText("),
        ("decideAction", "ObservationSymbolAction decideAction("),
        ("resolveReadyAction", "ObservationSymbolAction resolveReadyAction("),
        ("processSymbol", "void processSymbol("),
        ("handleNewBoundary", "void handleNewBoundary("),
        ("observeCaptureBoundary", "void observeCaptureBoundary("),
    ):
        methods[name] = re.sub(
            r"\b(?:string|datetime|bool|int|ObservationSymbolAction)\s+(?=[A-Za-z]\w*\s*=)",
            "let ", body(source, signature).replace("ObservationLogFormat::", "this.")
            .replace("ObservationTesterPreflight::", "this."),
        )

    harness = r"""
const scenario = JSON.parse(require('fs').readFileSync(0, 'utf8'));
let step;
let reads;
let ticks = 1000;
const trace = [];
const captures = [];
globalThis.OBSERVATION_SYMBOL_WAIT = 0;
globalThis.OBSERVATION_SYMBOL_PREFLIGHT = 1;
globalThis.OBSERVATION_SYMBOL_CAPTURE = 2;
globalThis.ResetLastError = () => {};
globalThis.iTime = () => {
    if (reads >= step.bars.length) throw new Error('unexpected iTime read');
    return step.bars[reads++];
};
globalThis.GetTickCount64 = () => ++ticks;
globalThis.StringFormat = (...args) => args.join(' ');
globalThis.__FUNCTION__ = 'productionMethod';
const controller = {
    testerMode: scenario.tester,
    testerSaveGateOpen: false,
    observationProfile: {
        isM5: () => scenario.period === 300,
        getAnchorTimeFrame: () => scenario.period,
    },
    symbolNames: ['EURUSD'],
    currentAnchorBarTimes: [0],
    currentBatchAnchorBarTime: 0,
    lastDetectedAnchorBarTimes: [0],
    pendingAnalysisAnchorBarTimes: [0],
    lastCapturedAnchorBarTimes: [0],
    analysisReadyFlags: [false],
    symbolRetryCounts: [0],
    testerPreflightAnchorBarTimes: [0],
    testerPreflightAttemptAnchorBarTimes: [0],
    symbolQueuedCounts: [0],
    symbolCompetingWriterFlags: [false],
    captureTargetBarTimes: [0],
    captureDetectedTicks: [0],
    captureAnalysisAttempts: [0],
    totalGapCount: 0,
    logger: {error: () => {}},
    isTesterSaveWindowEnabled: () => scenario.saveStart > 0,
    isOpen: () => false,
    getStartTime: () => scenario.saveStart,
    isAnalysisSeriesReady() {
        trace.push(['readiness']);
        return step.ready;
    },
    warmUpSymbol(index) { this.isAnalysisSeriesReady(index); },
    symbolStatusCodes: [''],
    symbolMessages: [''],
    markObservationRetry: new Function('fromIndex', 'fromStatusCode', 'fromMessage', scenario.methods.markObservationRetry),
    setSymbolStatus: new Function('fromIndex', 'fromStatusCode', 'fromMessage', scenario.methods.setSymbolStatus),
    getAnchorTimeFrameText: new Function('fromM5', scenario.methods.getAnchorTimeFrameText),
    formatDateTime: value => String(value),
    countSkippedAnchorBars: (symbol, previous, current) =>
        Math.max(0, Math.floor((current - previous) / scenario.period) - 1),
    capturePendingObservation(index, discard) {
        if (discard) {
            trace.push(['preflight', this.pendingAnalysisAnchorBarTimes[index]]);
            return;
        }
        trace.push(['capture', this.pendingAnalysisAnchorBarTimes[index]]);
        captures.push(this.pendingAnalysisAnchorBarTimes[index]);
        this.markCaptured(index, this.pendingAnalysisAnchorBarTimes[index]);
    },
};
controller.preparePreflight = new Function(
    'fromSymbols', 'fromIndex', 'fromCurrentAnchorBarTime', 'fromSaveStartTime', 'fromSeriesReady',
    scenario.methods.preparePreflight,
);
controller.markCaptured = new Function('fromIndex', 'fromBarTime', scenario.methods.markCaptured);
controller.anchorTimeFrameText = controller.getAnchorTimeFrameText(controller.observationProfile.isM5());
controller.processor = controller;
controller.capture = controller;
controller.prepareInitialTester = new Function('fromIndex', 'fromBarTime', scenario.methods.prepareInitialTester);
controller.prepareLiveBaseline = new Function('fromIndex', scenario.methods.prepareLiveBaseline);
controller.boundary = controller;
controller.symbols = controller;
controller.testerGate = controller;
controller.decideAction = new Function('fromIndex', 'fromTesterMode', 'fromTesterGate', scenario.methods.decideAction);
controller.resolveReadyAction = new Function('fromIndex', 'fromBarTime', 'fromTesterMode', scenario.methods.resolveReadyAction);
controller.processSymbol = new Function('fromIndex', scenario.methods.processSymbol);
controller.handleNewBoundary = new Function(
    'fromIndex', 'fromCurrentAnchorBarTime', 'fromCountGaps',
    scenario.methods.handleNewBoundary,
);
const observe = new Function('fromIndex', 'fromBarTime', scenario.methods.observeCaptureBoundary);
controller.observeCaptureBoundary = function(index, bar) {
    trace.push(['detect', bar]);
    observe.call(this, index, bar);
};
const results = [];
for (step of scenario.steps) {
    reads = 0;
    const traceStart = trace.length;
    controller.processSymbol(0);
    results.push({
        baseline: controller.lastDetectedAnchorBarTimes[0],
        current: controller.currentAnchorBarTimes[0],
        pending: controller.pendingAnalysisAnchorBarTimes[0],
        ready: controller.analysisReadyFlags[0],
        gaps: controller.totalGapCount,
        captures: [...captures],
        captured: controller.lastCapturedAnchorBarTimes[0],
        queued: controller.symbolQueuedCounts[0],
        retries: controller.symbolRetryCounts[0],
        captureTarget: controller.captureTargetBarTimes[0],
        captureDetectedTick: controller.captureDetectedTicks[0],
        status: controller.symbolStatusCodes[0],
        message: controller.symbolMessages[0],
        reads,
        trace: trace.slice(traceStart),
    });
}
process.stdout.write(JSON.stringify(results));
"""
    completed = subprocess.run(
        [shutil.which("node"), "-e", harness],
        input=json.dumps({"methods": methods, "period": period,
                          "steps": steps, "tester": tester, "saveStart": save_start}),
        text=True, encoding="utf-8", capture_output=True, timeout=10, check=True,
    )
    return json.loads(completed.stdout)


class ObservationCollectorContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.preparation = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/H1/ObservationHistoryPreparation.mqh").read_text(encoding="utf-8-sig")
        cls.source = read("Indicator/ZigZagElliot/Observation/ElliotObservationAllControllerBase.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationCaptureController.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationCycleController.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationRunBuilder.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationControllerLifecycle.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationSymbolProcessor.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationTesterPreflight.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationBarBoundary.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationSymbolState.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationLogFormat.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationTesterSaveGate.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationDatabaseSession.mqh")
        cls.source += read("Indicator/ZigZagElliot/Observation/H1/ObservationSnapshotWriter.mqh")
        builder = read("Indicator/ZigZagElliot/Observation/H1/ObservationSnapshotBuilder.mqh")
        cls.source += builder
        cls.capture = body(cls.source, "void capturePendingObservation(")
        cls.build = body(builder, "*build(")
        cls.analyze = body(builder, "bool analyze(")
        cls.quote = body(read("Indicator/ZigZagElliot/Observation/H1/M5ObservationQuoteGuard.mqh"), "bool readQuote(")
        cls.freeze = body(builder, "*freezeSnapshot(")
        cls.dispatch = body(cls.source, "void processSymbol(")
        cls.process = body(cls.source, "ObservationSymbolAction decideAction(")
        cls.ready = body(cls.source, "ObservationSymbolAction resolveReadyAction(")
        cls.drain = body(cls.source, "void drainSnapshotQueue(")

    def test_capture_state_advances_only_after_successful_enqueue(self):
        failure = body(self.capture, "if (!this.writer.enqueue(queueItem))")
        self.assertIn("return;", failure)
        self.assertNotIn("markCaptured", failure)
        self.assertEqual(self.capture.count("markCaptured("), 1)
        self.assertLess(self.capture.index("this.writer.enqueue(queueItem)"),
                        self.capture.index("this.symbols.markCaptured(fromIndex, targetAnchorBarTime)"))

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_symbol_selection_modes(self):
        source = read("Util/CurrencyPairResolver.mqh")
        self.assertIn("CURRENCY_PAIR_FIRST_SHORTEST", read("Indicator/ZigZagElliot/Analysis/ElliotTargetSymbolResolver.mqh"))
        self.assertIn("CURRENCY_PAIR_UNIQUE_SHORTEST", read("Util/PriceHistorySymbolResolver.mqh"))
        resolve = re.sub(r"\b(string|int|bool) ", "let ", body(source, "string resolve("))
        resolve = resolve.replace("StringToUpper(searchName);", "searchName = searchName.toUpperCase();")
        resolve = resolve.replace("SymbolExist(fromCanonicalSymbolName, custom)", "SymbolExist(fromCanonicalSymbolName)")
        resolve = resolve.replace("SymbolExist(candidate, custom)", "SymbolExist(candidate)")
        resolve = resolve.replace("let custom = false;", "custom = false;")
        harness = r"""
const assert = require('node:assert/strict');
const CURRENCY_PAIR_EXACT_ONLY=0,CURRENCY_PAIR_FIRST_SHORTEST=1,CURRENCY_PAIR_UNIQUE_SHORTEST=2;
const SYMBOL_CURRENCY_BASE=0,SYMBOL_CURRENCY_PROFIT=1;
const StringSubstr=(s,start,len)=>s.substr(start,len), StringFind=(s,key)=>s.indexOf(key),StringLen=s=>s.length;
let names,custom;
function SymbolExist(name){custom=name.startsWith("x");return names.includes(name);}
function SymbolSelect(name){return names.includes(name) && !name.endsWith("!");}
function SymbolsTotal(){return names.length;}
function SymbolName(i){return names[i];}
function SymbolInfoString(name,key){return name.endsWith("?")?"BAD":["USD","JPY"][key];}
function matchesCurrencies(fromSymbol,fromBase,fromQuote){MATCH}
function resolve(fromCanonicalSymbolName,fromMode){RESOLVE}
function check(list,expected){
    names=list;
    assert.deepEqual([0,1,2].map(mode=>resolve("USDJPY",mode)),expected);
}
check([],["","",""]);
check(["USDJPY.s","USDJPY"],["USDJPY","USDJPY","USDJPY"]);
check(["USDJPY.a","USDJPY.b"],["","USDJPY.a",""]);
check(["USDJPY.a","USDJPY.b","USDJPYc"],["","USDJPYc","USDJPYc"]);
check(["xUSDJPY","usdjpy.v"],["","xUSDJPY","usdjpy.v"]);
check(["USDJPY!","USDJPY?","mUSDJPY"],["","mUSDJPY","mUSDJPY"]);
"""
        harness = harness.replace("MATCH", body(source, "bool matchesCurrencies(")).replace("RESOLVE", resolve)
        subprocess.run([shutil.which("node"), "-e", harness], check=True, timeout=10)

    def test_h1_unchanged_symbol_resolution_and_inputs(self):
        resolver = read("Indicator/ZigZagElliot/Analysis/ElliotTargetSymbolResolver.mqh")
        listing = read("Indicator/ZigZagElliot/List/ZigZagElliotListController.mqh")
        self.assertIn("this.resources.initialize(", listing)
        self.assertIn("this.marketContext.timeFrame, fromAlertConfig.mtf3In3AlertDatabaseEnabled, this.history, this.logger", listing)
        targets = read("Indicator/ZigZagElliot/List/ZigZagElliotListResources.mqh")
        self.assertIn("if (fromResolveTargets", targets)
        self.assertIn("ElliotTargetSymbolResolver::resolveTargetSymbols(this.symbolNameInfoAll, fromLogger)", targets)
        resources = body(self.source, "bool prepareResources(")
        self.assertIn("ElliotTargetSymbolResolver::resolveTargetSymbols(this.symbolNameInfoAll, fromLogger)", resources)
        golden = {
            "string createInputText(": "1409058a87f3bfa2777d6c90b124a31a7074daaa0f06cdd012ba021d6b3b476c",
            "string createFnv1a64(": "8a395b492fab2b66b6584351ff5e2b16fef6d33be616c5469595b8f811b18ae3",
            "bool resolveTargetSymbols(": "3b5f118bf4dacd0d2ee7589830f4beb3d11e2ed69a58c9f40f06b265b7c973d1",
        }
        for signature, expected in golden.items():
            with self.subTest(signature=signature):
                source = resolver if "resolve" in signature else self.source
                if signature == "string createFnv1a64(":
                    source = read("Util/TextHashUtil.mqh")
                actual = body(source, signature)
                if signature == "bool resolveTargetSymbols(":
                    # 比較元のH1実装と同じ名前に揃え、選択順や失敗時の処理もハッシュで検証する。
                    actual = (actual.replace("fromSymbols", "this.symbolNameInfoAll")
                              .replace("fromLogger", "this.logger")
                              .replace("resolveSymbolName(", "this.resolveSymbolName(")
                              .replace(".size() != 28", ".size()\n                    != requiredTargetSymbolCount"))
                if signature == "string createInputText(":
                    actual = (actual.replace("fromSymbols.symbolNames", "this.symbolNames")
                              .replace("fromSettings.", "this.")
                              .replace("fromCorrection.", "this.correctionCapture.")
                              .replace("fromProfile.", "this.observationProfile.")
                              .replace("fromStartTime", "this.observationTesterSaveStartTime"))
                    m5_only = ('        if (this.observationProfile.isM5()) {\n'
                               '            inputText += "|" + PriceMovementAnalyzer::getCalculationProfileText();\n'
                               '            inputText += "|parentWaveSnapshot=V1";\n'
                               '        }\n\n')
                    self.assertIn(m5_only, actual)
                    actual = actual.replace(m5_only, "", 1)
                    correction_only = ('        if (this.correctionCapture.isEnabled()) {\n'
                                       '            inputText += "|correction=M5_SHARED_V1|correctionDatabase=" + this.correctionCapture.getFileName();\n'
                                       '        }\n')
                    self.assertIn(correction_only, actual)
                    actual = actual.replace(correction_only, "", 1)
                    # H1 initialization rejects enabling correction, so its serialized input is unchanged.
                    initialize = body(self.source, 'bool applySettings(')
                    self.assertIn('fromCorrectionEnabled && (!this.observationProfile.isM5()', initialize)
                self.assertEqual(hashlib.sha256(actual.encode()).hexdigest(), expected)

    def test_h1_event_paths_unchanged(self):
        golden = {
            "int onCalculate(": "94fe4140139321890ce8413d8805eb589da61d55cc3fb982b34c74d0951bb39a",
            "void onTimer()": "c536619302b854c13bbd05b249f3164a6c0a2638718ff3f0bb0958de43d311c8",
            "bool isTesterSaveWindowEnabled()": "f9ededd55b8529b99ba452a8453c1653317342d6e1b2c8859a5e703ec8445854",
        }
        for signature, expected in golden.items():
            with self.subTest(signature=signature):
                self.assertEqual(hashlib.sha256(body(self.source, signature).encode()).hexdigest(), expected)

    def test_preflight_retains_analysis_retry_and_save_start_gates(self):
        preflight = body(self.source, "bool preparePreflight(")
        self.assertIn("fromSeriesReady", preflight)
        self.assertRegex(preflight, r"fromCurrentAnchorBarTime\s*>= fromSaveStartTime")
        self.assertIn("if (!saveStartReached", preflight)
        self.assertRegex(preflight, r"if \(saveStartReached\s*&& fromSymbols.testerPreflightAnchorBarTimes\[fromIndex\]\s*!= fromCurrentAnchorBarTime\)\s*\{\s*fromSymbols.analysisReadyFlags\[fromIndex\] = false;")
        once_per_bar = body(preflight, "if (fromSymbols.testerPreflightAttemptAnchorBarTimes[fromIndex]")
        self.assertIn("return false;", once_per_bar)
        self.assertLess(preflight.index("fromSymbols.testerPreflightAttemptAnchorBarTimes[fromIndex] ="),
                        preflight.index("return true;"))
        decision = body(self.process, "if (ObservationTesterPreflight::preparePreflight(")
        self.assertIn("return OBSERVATION_SYMBOL_PREFLIGHT;", decision)
        self.assertIn("this.capture.capturePendingObservation(fromIndex, true)",
                      body(self.dispatch, "if (action == OBSERVATION_SYMBOL_PREFLIGHT)"))
        self.assertIn("this.capture.capturePendingObservation(fromIndex)",
                      body(self.dispatch, "if (action == OBSERVATION_SYMBOL_CAPTURE)"))
        self.assertNotIn("capturePendingObservation", self.process + self.ready)
        self.assertIn("this.symbols, fromIndex, currentAnchorBarTime, fromTesterGate.getStartTime(),", self.process)
        self.assertIn("this.isAnalysisSeriesReady(fromIndex)", self.process)
        self.assertNotIn("this.testerGate.tryOpenTesterSaveGate(", preflight)
        self.assertNotIn("this.writer.enqueue(", preflight)

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_preflight_retries_on_next_bar_without_persisting(self):
        for period in (300, 3600):
            steps = [{"bars": [period * bar], "ready": ready}
                     for bar, ready in ((1, False), (1, True), (1, True), (2, True))]
            result = execute_startup_scenario(self.source, period=period, steps=steps,
                                              tester=True, save_start=period)
            attempts = [event for step in result for event in step["trace"] if event[0] == "preflight"]
            self.assertEqual(attempts, [["preflight", period], ["preflight", 2 * period]])
            self.assertEqual(result[2]["status"], "RETRY")
            self.assertEqual(result[-1]["queued"], 0)
            self.assertEqual(result[-1]["captures"], [])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_ready_symbol_tracks_queue_wait_gaps_and_clock_rewind(self):
        for period in (300, 3600):
            steps = [{"bars": [period * bar], "ready": True} for bar in (1, 1, 4, 2, 3)]
            result = execute_startup_scenario(self.source, period=period, steps=steps, tester=True)
            self.assertEqual(result[1]["status"], "DB")
            self.assertEqual(result[1]["queued"], 1)
            self.assertEqual(result[2]["gaps"], 2)
            self.assertEqual(result[3]["status"], "ERR")
            self.assertEqual(result[3]["baseline"], 2 * period)
            self.assertEqual(result[3]["pending"], 0)
            self.assertEqual(result[4]["captures"], [period, 4 * period, 3 * period])

    def test_fixed_profile_is_per_instance_and_m5_wrapper_is_thin(self):
        h1 = read("Indicator/ZigZagElliot/Observation/H1/H1ElliotObservationAllController.mqh")
        self.assertIn("fromAnchorTimeFrame = PERIOD_H1", h1)
        self.assertIn("ElliotObservationAllControllerBase(fromAnchorTimeFrame)", h1)
        self.assertNotIn("void execute", h1)
        self.assertIn(": observationProfile(fromAnchorTimeFrame)", self.source)
        self.assertNotRegex(self.source, r"static\s+ZigZagElliotObservationProfile")
        wrapper = read("Indicator/ZigZagElliot/Observation/M5ElliotObservationAllController.mqh")
        self.assertIn("ElliotObservationAllControllerBase(PERIOD_M5)", wrapper)
        self.assertNotIn("void execute", wrapper)

    def test_profile_drives_anchor_series_warmup_and_hash(self):
        self.assertNotIn("ZigZagElliotAnalysisProfile::getAnchorTimeFrame", self.source)
        self.assertNotIn("ZigZagElliotAnalysisProfile::getObservationTimeFrame", self.source)
        warmup = body(self.preparation, "void warmUpTargetSymbols(")
        readiness = body(self.preparation, "bool isAnalysisSeriesReady(")
        self.assertIn("this.historyPreparations[i].initialize(", warmup)
        self.assertIn("fromSymbols.symbolNames[i]", warmup)
        self.assertIn("fromProfile.getAnchorTimeFrame()", warmup)
        self.assertIn("this.historyPreparations[fromIndex].prepare(", readiness)
        self.assertIn("this.observationTesterSaveStartTime", readiness)
        for forbidden in ("CopyRates(", "requiredBars =", "WarmUpSeriesUtil::"):
            self.assertNotIn(forbidden, self.source)
        run = body(self.source, "void setDatabaseRun(")
        for method in ("getSchemaVersion", "getStrategy", "getStrategyVersion", "createCanonicalText", "createHash"):
            self.assertIn("fromProfile." + method + "()", run)

    def test_m5_rejects_upper_tester_period_before_warmup(self):
        initialize = body(self.source, "int initialize(")
        settings = body(self.source, "bool applySettings(")
        self.assertIn("PeriodSeconds(_Period) > PeriodSeconds(PERIOD_M5)", settings)
        self.assertIn("MQLInfoInteger(MQL_OPTIMIZATION)", settings)
        self.assertLess(initialize.index("this.applySettings("), initialize.index("this.lifecycle.prepareResources("))
        self.assertIn("return INIT_PARAMETERS_INCORRECT;", body(initialize, "if (!this.applySettings("))
        self.assertIn("fromHistory.warmUpTargetSymbols(", body(self.source, "bool prepareResources("))

    def test_lifecycle_cleanup_order_and_partial_failures(self):
        initialize = body(self.source, "int initialize(")
        for failure in ("if (!this.lifecycle.prepareResources(", "if (!this.testerMode && !this.lifecycle.startTimer("):
            branch = body(initialize, failure)
            self.assertLess(branch.index("this.destroy()"), branch.index("return INIT_FAILED;"))
        resources = body(self.source, "bool prepareResources(")
        self.assertLess(resources.index("resolveTargetSymbols("), resources.index("fromHistory.warmUpTargetSymbols("))
        self.assertLess(resources.index("fromHistory.warmUpTargetSymbols("), resources.index("this.createHandles("))
        self.assertEqual(resources.count("return false;"), 3)
        destroy = body(self.source, "void destroy()")
        order = ["this.lifecycle.stopTimer()", "this.writer.clear()", "this.correctionWriter.clear()",
                 "this.correctionCapture.close()", "this.database.close()", "this.snapshotBuilder.clear()",
                 "this.lifecycle.releaseResources()", "this.history.clearStateArrays()", "this.symbols.clearStateArrays()"]
        self.assertEqual(sorted(order, key=destroy.index), order)
        shared = read("Indicator/ZigZagElliot/Analysis/ElliotAnalysisResources.mqh")
        self.assertIn("this.releaseAnalysisResources()", body(self.source, "void releaseResources()"))
        listing = read("Indicator/ZigZagElliot/List/ZigZagElliotListResources.mqh")
        self.assertIn("this.releaseAnalysisResources()", body(listing, "void destroy()"))
        self.assertLess(listing.index("fromHistory.warmUpTargetSymbols("), listing.index("this.createHandles("))
        self.assertLess(resources.index("this.createSymbols()"), resources.index("resolveTargetSymbols("))
        handles = body(shared, "bool createHandles(")
        self.assertLess(handles.index("new OscillatorHandleManager("), handles.index("setSymbolNameInfoAll("))
        self.assertLess(handles.index("setSymbolNameInfoAll("), handles.index("setTimeframesFromMn1ToAll("))
        release = body(shared, "void releaseAnalysisResources()")
        self.assertLess(release.index("delete this.oscillatorHandleManager"), release.index("delete this.symbolNameInfoAll"))
        for field in ("oscillatorHandleManager", "symbolNameInfoAll"):
            guarded = body(release, f"if (this.{field} != NULL)")
            self.assertLess(guarded.index(f"delete this.{field}"), guarded.index(f"this.{field} = NULL;"))

    def test_live_baseline_does_not_capture_current_bar(self):
        baseline = self.ready.split("if (this.symbols.lastDetectedAnchorBarTimes[fromIndex] == 0)", 1)[1]
        self.assertLess(baseline.index("if (!fromTesterMode)"), baseline.index('"BASE"'))
        self.assertLess(baseline.index("return OBSERVATION_SYMBOL_WAIT;"), baseline.index("this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = fromBarTime"))

    def test_initial_tester_retry_is_per_symbol_and_once_per_bar(self):
        initial = self.process.split("if (fromTesterMode", 1)[1].split("if (!fromTesterMode", 1)[0]
        self.assertIn("!this.symbols.analysisReadyFlags[fromIndex]", initial)
        ready = body(initial, "if (this.prepareInitialTester(fromIndex, currentAnchorBarTime))")
        self.assertIn("return OBSERVATION_SYMBOL_CAPTURE;", ready)
        initial = body(self.source, "bool prepareInitialTester(")
        self.assertLess(initial.index("previousDetectedAnchorBarTime == fromBarTime"),
                        initial.index("this.isAnalysisSeriesReady(fromIndex)"))
        self.assertTrue(initial.rstrip().endswith("return true;"))
        self.assertNotIn("getReadyCount()", initial)
        self.assertNotIn("lastSavedAnchorBarTimes", initial)

    def test_gate_requires_28_same_actual_bars_then_second_pass(self):
        gate = body(self.source, "bool tryOpenTesterSaveGate(")
        self.assertIn("!= requiredTargetSymbolCount", gate)
        self.assertIn("fromSymbols.testerPreflightAnchorBarTimes[i]", gate)
        self.assertIn("iTime(fromSymbols.symbolNames[i], PERIOD_M5, 0)", gate)
        execute = body(self.source, "void execute()")
        self.assertEqual(execute.count("this.processSymbols()"), 2)
        self.assertLess(execute.index("this.processSymbols()"), execute.index("::openTesterSaveGate("))
        self.assertIn("this.processSymbols()", body(execute, "if (ObservationCycleController::openTesterSaveGate("))
        self.assertLess(execute.rindex("this.processSymbols()"), execute.index("::preparePersistence("))
        self.assertIn("this.processSymbol(i)", body(self.source, "void processSymbols()"))
        opened = body(self.source, "static bool openTesterSaveGate(")
        self.assertIn("return false;", body(opened, "if (!fromGate.tryOpenTesterSaveGate("))
        self.assertLess(opened.index("fromDatabase.nextDatabaseRetryTime = 0"), opened.index("return true;"))

    def test_initial_detection_precedes_all_readiness_and_analysis(self):
        self.assertLess(self.process.index("this.boundary.observeCaptureBoundary(fromIndex, currentAnchorBarTime)"),
                        self.process.index("this.isAnalysisSeriesReady(fromIndex)"))
        detection = body(self.source, "void observeCaptureBoundary(")
        self.assertLess(detection.index("== fromBarTime"), detection.index("GetTickCount64()"))
        self.assertIn("this.symbols.captureAnalysisAttempts[fromIndex] = 0", detection)
        self.assertNotIn("captureDetectedTicks[fromIndex] == 0", detection)

    def test_attempts_only_count_real_observation_analysis(self):
        self.assertEqual(self.source.count("this.symbols.captureAnalysisAttempts[fromIndex]++"), 1)
        self.assertRegex(self.analyze, r"if \(!fromDiscard\)\s*\{\s*this.symbols.captureAnalysisAttempts\[fromIndex\]\+\+;")
        self.assertLess(self.capture.index("this.processor.isAnalysisSeriesReady(fromIndex)"),
                        self.capture.index("this.snapshotBuilder.build("))
        self.assertLess(self.analyze.index("M5ObservationQuoteGuard::readQuote("),
                        self.analyze.index("this.symbols.captureAnalysisAttempts[fromIndex]++"))
        self.assertNotIn("captureAnalysisAttempts", self.drain)

    def test_same_quote_is_passed_to_analysis_and_snapshot(self):
        self.assertEqual(self.analyze.count("M5ObservationQuoteGuard::readQuote("), 1)
        self.assertEqual((self.quote + self.build + self.analyze + self.freeze).count("SymbolInfoTick("), 1)
        self.assertIn("SymbolInfoTick(fromSymbol, quoteTick)", self.quote)
        self.assertIn("symbolName, targetAnchorBarTime, quoteTick, boundaryChanged, currentBarTime", self.analyze)
        self.assertIn("elliotAll.analyze(quoteTick)", self.analyze)
        self.assertRegex(self.freeze, r"this.observationProfile,\s*quoteTick,\s*captureMetrics")
        self.assertNotIn("SymbolInfoDouble", self.capture + self.build + self.analyze + self.freeze)
        self.assertIn("quoteServerTime >= fromTargetBar + PeriodSeconds(PERIOD_M5)", self.quote)

    def test_analysis_and_capture_use_real_counters_not_market_clock(self):
        self.assertIn("GetTickCount64() - analysisStartedTick", self.analyze)
        metrics = read("Indicator/ZigZagElliot/Observation/H1/M5ObservationCaptureMetricsBuilder.mqh")
        self.assertIn("captureFinishedTick - fromDetectedTick", metrics)
        self.assertIn("long captureMarketTime = (long)TimeCurrent()", metrics)
        self.assertNotIn("TimeLocal()", self.capture + self.build + self.analyze + self.freeze + metrics)
        self.assertLess(self.build.index("this.analyze("), self.build.index("this.freezeSnapshot("))
        self.assertLess(self.freeze.index("M5ObservationCaptureMetricsBuilder::prepare("),
                        self.freeze.index("ZigZagElliotObservationSnapshotBuilder::build("))
        self.assertLess(self.freeze.index("ObservationBarBoundary::hasChanged("),
                        self.freeze.index("M5ObservationCaptureMetricsBuilder::complete("))
        self.assertIn("this.symbols.captureAnalysisAttempts[fromIndex]", self.freeze)
        self.assertIn("this.symbols.captureDetectedTicks[fromIndex]", self.freeze)

    def test_snapshot_boundary_checked_before_enqueue(self):
        check = "ObservationBarBoundary::hasChanged("
        self.assertLess(self.build.index(check), self.build.index("this.prepareAnalysis("))
        self.assertLess(self.analyze.index("elliotAll.analyze(quoteTick)"), self.analyze.index(check))
        self.assertLess(self.freeze.rindex("ZigZagElliotObservationSnapshotBuilder::build("), self.freeze.index(check))
        self.assertLess(self.capture.index("this.snapshotBuilder.build("), self.capture.index("this.writer.enqueue(queueItem)"))

    def test_metrics_frozen_before_queue_and_not_recomputed_on_save(self):
        self.assertLess(self.freeze.index("M5ObservationCaptureMetricsBuilder::complete("),
                        self.freeze.index("return queueItem;"))
        save = body(self.source, "bool saveObservation(")
        self.assertIn("this.saveObservation(queueItem,", self.drain)
        self.assertIn("saveSnapshot(fromItem.snapshot)", save)
        for forbidden in ("captureMetrics", "GetTickCount64", "SymbolInfoTick", "analyze("):
            self.assertNotIn(forbidden, self.drain + save)

    def test_fifo_full_checks_before_analysis_and_failure_keeps_head(self):
        self.assertLess(self.capture.index("this.writer.pendingCount() >= this.queueCapacity"),
                        self.capture.index("this.snapshotBuilder.build("))
        failure = body(self.drain, "if (!this.saveObservation(")
        retry = body(self.source, "void scheduleSnapshotRetry(")
        self.assertIn("this.scheduleSnapshotRetry(queueItem,", failure)
        self.assertIn("fromDatabase.releaseDatabase(false)", retry)
        self.assertIn("return;", failure)
        self.assertNotIn("snapshotQueue.Delete", failure + retry)

    def test_capture_source_is_required_only_for_persisted_observations(self):
        self.assertIn("if (!fromDiscard && !this.database.prepareCaptureSource(fromIndex))", self.capture)
        self.assertLess(self.capture.index("this.database.prepareCaptureSource("),
                        self.capture.index("this.processor.isAnalysisSeriesReady("))
        source = body(self.source, "bool prepareCaptureSource(")
        self.assertIn("this.databaseRun.sourceServer = AccountInfoString(ACCOUNT_SERVER)", source)
        self.assertIn("AccountInfoInteger(ACCOUNT_LOGIN)", body(source, "if (this.observationProfile.isM5())"))
        self.assertIn("return false;", source)

    def test_builder_returns_each_changed_boundary_before_enqueue(self):
        check = body(self.source, "static bool hasChanged(")
        self.assertIn("currentBarTime = actualBarTime;", check)
        for method in (self.build, self.analyze, self.freeze):
            changed = body(method, "if (ObservationBarBoundary::hasChanged(")
            self.assertIn("boundaryChanged = true;", changed)
            self.assertRegex(changed, r"return (?:false|NULL);")
        changed = body(self.quote, "if (quoteBarTime != fromTargetBar")
        self.assertIn("boundaryChanged = true;", changed)
        self.assertIn("currentBarTime = quoteBarTime;", changed)
        self.assertIn("return false;", changed)
        self.assertIn("if (!boundaryChanged)", self.analyze)
        handler = body(self.capture, "if (boundaryChanged)")
        self.assertIn("this.boundary.handleTesterPreflightBoundaryChanged(fromIndex, currentBarTime)", handler)
        self.assertIn("this.boundary.handleBoundaryChangedDuringAnalysis(fromIndex, targetAnchorBarTime, currentBarTime)", handler)
        self.assertTrue(handler.rstrip().endswith("return;"))
        self.assertLess(self.capture.index("if (boundaryChanged)"), self.capture.index("this.writer.enqueue("))
        self.assertIn("quoteTick, analysisElapsed, boundaryChanged, currentBarTime", self.build)
        self.assertIn("targetAnchorBarTime, elliotAll, quoteTick,", self.build)

    def test_competing_writer_and_wrong_database_stop_future_collection(self):
        execute = body(self.source, "void execute()")
        prepare = body(self.source, "static ObservationCycleAction prepareCycle(")
        stopped = body(prepare, "if (fromDatabase.competingWriterDetected || fromDatabase.databaseRejected)")
        self.assertIn("lastExecutionMilliseconds = 0", stopped)
        self.assertIn("return OBSERVATION_CYCLE_REPORT;", stopped)
        self.assertLess(execute.index("::prepareCycle("), execute.index("this.processSymbols()"))
        database = body(self.source, "bool tryInitializeM5Database()")
        self.assertIn("this.m5DatabaseContext.isDatabaseRejected()", database)
        self.assertIn("this.databaseRejected = true", database)
        self.assertIn("this.m5DatabaseContext.saveRun(this.databaseRun)", database)
        self.assertNotIn("setDatabaseRun()", database)

    def test_boundary_counter_is_shared_by_collection_and_status(self):
        initialize = body(self.source, "int initialize(")
        self.assertIn("this.testerMode && !this.testerGate.isTesterSaveWindowEnabled()", initialize)
        self.assertLess(initialize.index("this.boundary.configure("), initialize.index("this.execute()"))
        self.assertIn("this.boundary.reset()", body(self.source, "void destroy()"))
        self.assertIn("this.status.gapCount = this.boundary.getGapCount()", body(self.source, "void refreshStatus()"))
        self.assertIn("this.observationProfile.isM5() && this.testerWithoutSaveWindow",
                      body(self.source, "void handleBoundaryChangedDuringAnalysis("))

    def test_m5_initial_preparation_and_empty_weekends_are_not_gaps(self):
        changed = body(self.source, "void handleBoundaryChangedDuringAnalysis(")
        self.assertLess(changed.index("this.symbols.lastCapturedAnchorBarTimes[fromIndex] <= 0"), changed.index("this.totalGapCount++"))
        self.assertIn("this.symbols.lastDetectedAnchorBarTimes[fromIndex] = fromTargetAnchorBarTime", changed)
        skipped = body(self.source, "int countSkippedAnchorBars(")
        self.assertIn("CopyTime(", skipped)
        self.assertIn("return copiedCount - 1", skipped)

    def test_server_is_checked_before_collection_and_save_even_when_db_is_ready(self):
        execute = body(self.source, "void execute()")
        prepare = body(self.source, "static ObservationCycleAction prepareCycle(")
        persist = body(self.source, "static bool preparePersistence(")
        self.assertEqual(prepare.count("fromDatabase.ensureExecutionSource()"), 1)
        self.assertEqual(persist.count("fromDatabase.ensureExecutionSource()"), 1)
        self.assertLess(execute.index("::prepareCycle("), execute.index("this.processSymbols()"))
        self.assertLess(execute.rindex("this.processSymbols()"), execute.index("::preparePersistence("))
        self.assertIn("this.writer.drainSnapshotQueue(", body(execute, "if (ObservationCycleController::preparePersistence("))
        self.assertIn("return false;", body(persist, "if (!fromDatabase.ensureExecutionSource())"))
        source = body(self.source, "bool ensureExecutionSource()")
        initial = body(source, 'if (this.databaseRun.sourceServer == "")')
        self.assertIn("this.databaseRun.sourceLogin = (long)AccountInfoInteger(ACCOUNT_LOGIN)", initial)
        self.assertEqual(source.count("ACCOUNT_LOGIN"), 1)
        self.assertEqual(source.count("this.databaseRun.sourceLogin"), 1)
        self.assertIn("this.releaseDatabase(false)", body(source, "if (this.databaseRun.sourceServer != sourceServer)"))

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_m5_login_switch_keeps_run_and_server_switch_stops_collection(self):
        method = body(self.source, "bool ensureExecutionSource()")
        method = method.replace("string sourceServer", "let sourceServer").replace("(long)", "").replace("int i =", "let i =")
        harness = r"""
const assert = require('node:assert/strict');
const ACCOUNT_SERVER = 1, ACCOUNT_LOGIN = 2;
let server = 'A', login = 11, releases = 0;
const AccountInfoString = () => server, AccountInfoInteger = () => login;
const ArraySize = values => values.length;
const errors = [];
const session = {
    observationProfile: { isM5: () => true },
    databaseRun: { sourceServer: '', sourceLogin: 0 },
    databaseRejected: false, lastDatabaseMessage: '',
    symbols: { symbolNames: ['USDJPY', 'EURUSD'], setSymbolStatus: (i, state) => errors.push([i, state]) },
    releaseDatabase(clear) { assert.equal(clear, false); releases++; },
    check() { METHOD }
};
assert.equal(session.check(), true);
login = 22;
assert.equal(session.check(), true);
server = '';
assert.equal(session.check(), false);
assert.equal(session.databaseRejected, false);
assert.equal(releases, 0);
server = 'A';
assert.equal(session.check(), true);
assert.equal(session.lastDatabaseMessage, '');
assert.deepEqual(session.databaseRun, { sourceServer: 'A', sourceLogin: 11 });
server = 'B';
assert.equal(session.check(), false);
assert.equal(session.databaseRejected, true);
assert.equal(releases, 1);
assert.deepEqual(errors, [[0, 'ERR'], [1, 'ERR']]);
"""
        subprocess.run([shutil.which("node"), "-e", harness.replace("METHOD", method)], timeout=10, check=True)

    def test_last_successful_quality_survives_status_refresh(self):
        refresh = body(self.source, "void refreshStatus()")
        self.assertNotIn("symbolCaptureMetrics", refresh)
        status = read("Indicator/ZigZagElliot/Observation/H1/H1ElliotObservationAllStatus.mqh")
        self.assertIn("symbolCaptureMetrics[28]", status)
        self.assertIn("symbolCaptureMetricsBarTimes[28]", status)

    def test_live_readiness_transition_does_not_count_preparation_as_gap(self):
        live = body(self.process, "if (!fromTesterMode")
        self.assertIn("this.prepareLiveBaseline(fromIndex)", live)
        self.assertNotIn("capturePendingObservation", live)
        self.assertTrue(live.rstrip().endswith("return OBSERVATION_SYMBOL_WAIT;"))
        startup = body(self.source, "void prepareLiveBaseline(")
        unavailable = body(startup, "if (!this.isAnalysisSeriesReady(fromIndex))")
        self.assertTrue(unavailable.rstrip().endswith("return;"))
        self.assertNotIn("lastDetectedAnchorBarTimes", unavailable)
        self.assertNotIn("capturePendingObservation", unavailable)
        self.assertLess(startup.index("this.isAnalysisSeriesReady(fromIndex)"),
                        startup.index("currentAnchorBarTime = iTime("))
        self.assertLess(startup.index("currentAnchorBarTime = iTime("),
                        startup.index("this.symbols.analysisReadyFlags[fromIndex] = true"))
        self.assertIn("this.symbols.lastDetectedAnchorBarTimes[fromIndex] = currentAnchorBarTime", startup)
        self.assertIn("this.symbols.pendingAnalysisAnchorBarTimes[fromIndex] = 0", startup)
        self.assertNotIn("handleNewBoundary", startup)
        self.assertNotIn("capturePendingObservation", startup)
        self.assertIn('"BASE"', startup)
        self.assertIn("this.boundary.handleNewBoundary(fromIndex, fromBarTime, countPreviousGaps)", self.ready)
        boundary = body(self.source, "void handleNewBoundary(")
        self.assertIn("if (fromCountGaps && skippedBarCount > 0)", boundary)
        self.assertIn("if (fromCountGaps && pendingBarTime > 0", boundary)
        self.assertNotIn("this.symbols.analysisReadyFlags", boundary)

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_live_restart_stale_anchor_is_not_saved_or_counted_as_gap(self):
        for period in (300, 3600):
            with self.subTest(period=period):
                stale, ready_bar, next_bar = period, 19 * period, 20 * period
                result = execute_startup_scenario(self.source, period=period, steps=[
                    {"bars": [stale], "ready": False},
                    {"bars": [7 * period], "ready": False},
                    {"bars": [stale, ready_bar], "ready": True},
                    {"bars": [ready_bar], "ready": True},
                    {"bars": [next_bar], "ready": True},
                ])
                for waiting in result[:2]:
                    self.assertEqual(waiting["baseline"], 0)
                    self.assertFalse(waiting["ready"])
                    self.assertEqual(waiting["status"], "RETRY")
                for before_new_bar in result[:4]:
                    self.assertEqual(before_new_bar["captures"], [])
                    self.assertEqual(before_new_bar["gaps"], 0)
                    self.assertEqual(before_new_bar["pending"], 0)
                baseline = result[2]
                self.assertEqual(baseline["baseline"], ready_bar)
                self.assertEqual(baseline["current"], ready_bar)
                self.assertEqual(baseline["reads"], 2)
                self.assertEqual(baseline["status"], "BASE")
                anchor = "M5" if period == 300 else "H1"
                self.assertEqual(baseline["message"], f"準備完了後の現在{anchor}をbaselineに設定")
                self.assertEqual(result[3]["message"], f"次の{anchor}待ち")
                self.assertEqual(baseline["trace"][0], ["detect", stale])
                self.assertEqual(baseline["trace"][1], ["readiness"])
                self.assertEqual(baseline["trace"][2], ["detect", ready_bar])
                self.assertEqual(result[4]["captures"], [next_bar])
                self.assertEqual(result[4]["gaps"], 0)
                if period == 300:
                    self.assertEqual(baseline["captureTarget"], ready_bar)
                    self.assertEqual(result[3]["captureDetectedTick"], baseline["captureDetectedTick"])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_live_first_ready_pass_rereads_anchor_and_retries_zero(self):
        for period in (300, 3600):
            with self.subTest(period=period):
                result = execute_startup_scenario(self.source, period=period, steps=[
                    {"bars": [period, 0], "ready": True},
                    {"bars": [period, 19 * period], "ready": True},
                    {"bars": [22 * period], "ready": True},
                ])
                self.assertFalse(result[0]["ready"])
                self.assertEqual(result[0]["baseline"], 0)
                self.assertEqual(result[0]["current"], 0)
                self.assertEqual(result[0]["captures"], [])
                self.assertEqual(result[1]["baseline"], 19 * period)
                self.assertEqual(result[1]["captures"], [])
                self.assertEqual(result[1]["gaps"], 0)
                self.assertEqual(result[2]["captures"], [22 * period])
                self.assertEqual(result[2]["gaps"], 2)

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_tester_initial_retry_and_first_ready_capture_are_preserved(self):
        for period in (300, 3600):
            with self.subTest(period=period):
                result = execute_startup_scenario(self.source, period=period, tester=True, steps=[
                    {"bars": [period], "ready": False},
                    {"bars": [period], "ready": True},
                    {"bars": [2 * period], "ready": True},
                ])
                self.assertEqual(result[0]["baseline"], period)
                self.assertEqual(result[0]["captures"], [])
                self.assertEqual(result[1]["captures"], [])
                self.assertNotIn(["readiness"], result[1]["trace"])
                self.assertEqual(result[2]["captures"], [2 * period])
                self.assertEqual(result[2]["captured"], 2 * period)
                self.assertEqual(result[2]["queued"], 1)
                self.assertEqual(result[2]["retries"], 0)
                self.assertEqual(result[2]["pending"], 0)
                self.assertTrue(result[2]["ready"])
                self.assertEqual(result[2]["status"], "DB")
                self.assertEqual(result[2]["reads"], 1)
                self.assertEqual(result[2]["gaps"], 0)
                self.assertEqual(result[2]["trace"][0], ["detect", 2 * period])
                self.assertEqual(result[2]["trace"][1], ["readiness"])

    def test_collector_never_trades_or_sends_alerts(self):
        for forbidden in ("OrderSend(", "SendMail(", "SendNotification(", "Alert(", "ExpertAdvisorFactory"):
            self.assertNotIn(forbidden, self.source)


if __name__ == "__main__":
    unittest.main()
