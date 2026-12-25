"""Run the M5/M15 entry path against simulated prices, clock, storage and execution."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_ea_runtime import ROOT, method, run_csharp, runtime


class IntradayEntryTests(unittest.TestCase):
    def test_period_specific_gates_and_order(self):
        for period, buffer, gate in (("M5", "this.config.initialStopLossBufferPips", "executorRestored"),
                                     ("M15", "m15EaInitialStopLossBufferPips", "executorInitialized")):
            with self.subTest(period=period):
                path = ROOT / "Include" / f"Mstng{period}Ea" / f"{period}EaController.mqh"
                source = path.read_text(encoding="utf-8-sig")
                processor = runtime("IntradayEventProcessor")
                self.assertIn(f"EaIntradayEventProcessor<{period}EaConfig,", source)
                self.assertIn("ConfigType::getProgramVersion(), ConfigType::getStrategyVersion()",
                              method(processor, "prepareRun"))
                self.assertIn(f"this.initializePersistenceState(PERIOD_{period});", method(source, f"{period}EaController"))
                restore = method(runtime("PersistenceLifecycle"), "connectAndRestore")
                self.assertIn("entryController.restore(this.persistence, this.config, this.timeFrame,", restore)
                entry = method(source, "evaluateEntry")
                self.assertIn(f"this.evaluateCurrentBar({buffer});", entry)
                shared = method(runtime("IntradayEventProcessor"), "evaluateCurrentBar")
                self.assertIn("this.evaluateBar(barTime, fromBufferPips, waiting);", shared)
                timer = ", this.timerReady" if period == "M5" else ""
                check = f"this.canEvaluateEntry(this.eventTimer, this.{gate}{timer})"
                self.assertIn(check, entry)
                entry = entry.replace(check, method(processor, "canEvaluateEntry")) + shared
                self.assertIn(f"{period}EaStrategy, {period}EaStrategySnapshot, {period}EaDecisionBuilder>", source)
                entry += method(runtime("IntradayEntry"), "evaluateBar")
                self.assertIn("this.auditStateLost, storageReady, fromBufferPips", entry)
                self.assertIn("!this.leaseLost && this.databaseReady && ArraySize(this.decisionQueue) == 0", entry)
                self.assertRegex(shared, r'if \(this\.timeFrame == PERIOD_M5\s*&& '
                                 r'this\.entryController\.hasAnalysisError\(expiredBar, "CURRENCY_STRENGTH_WAITING"\)\) '
                                 r'\{\s*unavailable\.reasonCode = "CURRENCY_STRENGTH_WAIT_EXPIRED";')
                self.assertEqual(entry.count("CURRENCY_STRENGTH_WAIT_EXPIRED"), 1)
                steps = ["this.processTesterWarmup()", "fromTimer.isNormalReady()", "this.entryController.isRestored()", "fromExecutorReady && this.run.id > 0",
                         "entryController.observe(", "entryController.evaluate(", "EaDecisionMapper::build(",
                         "entryController.finalize(", "if (decision.isStrategyEntry)", "EaEntrySafety::apply(",
                         "DecisionBuilder::seal(", 'if (decision.decision != "SKIP")', "EaEntrySubmission::saveAndSend(",
                         "this.logDecision(decision)", 'decision.reasonCode = "DB_UNAVAILABLE"', "this.databaseReady = false",
                         "this.enqueueDecision(decision,", "this.flushDecisions()"]
                position = 0
                for step in steps:
                    position = entry.index(step, position) + len(step)

    def test_partial_executor_recovery_and_warmup_gates(self):
        processor = runtime("IntradayEventProcessor")
        source = r"""
using System;
public class Gates {
    bool timerReady,normal,restored,executorInitialized,executorRestored,warmup;
    long id;
    int checks,preparations;
    double buffer,initialStopLossBufferPips=7.5;
    Gates config,entryController,eventTimer,run;
    public Gates(){config=entryController=eventTimer=run=this;}
    bool isBeforeTesterTradeStart(long now){return warmup;}
    long TimeCurrent(){return 123;}
    bool isNormalReady(){checks++;return normal;}
    bool isRestored(){return restored;}
    void processTesterWarmup(){preparations++;}
    void evaluateCurrentBar(double value){buffer=value;}
    bool canEvaluateEntry(Gates fromTimer,bool fromExecutorReady,bool fromTimerReady=true){
""" + method(processor, "canEvaluateEntry") + "}\n"
        config = (ROOT / "Include/MstngM15Ea/Config/M15EaConfig.mqh").read_text(encoding="utf-8-sig")
        source += next(line for line in config.splitlines() if line.startswith("const double m15EaInitialStopLossBufferPips "))
        for period in ("M5", "M15"):
            path = ROOT / f"Include/Mstng{period}Ea/{period}EaController.mqh"
            source += "void " + period + "(){" + method(path.read_text(encoding="utf-8-sig"), "evaluateEntry") + "}"
        source += r"""
    public void Run(){
        for(int mask=0;mask<128;mask++){
            timerReady=(mask&1)!=0;normal=(mask&2)!=0;restored=(mask&4)!=0;executorInitialized=(mask&8)!=0;
            executorRestored=(mask&16)!=0;warmup=(mask&32)!=0;id=(mask&64)!=0?1:0;
            bool ready=!warmup && normal && restored && id>0;
            buffer=0;preparations=checks=0;M5();
            if(buffer!=(ready && timerReady && executorRestored?7.5:0) || preparations!=(warmup?1:0)
                || checks!=(warmup || !timerReady?0:1))throw new Exception("M5 gate "+mask);
            buffer=0;preparations=checks=0;M15();
            if(buffer!=(ready && executorInitialized?10.0:0) || preparations!=(warmup?1:0)
                || checks!=(warmup?0:1))throw new Exception("M15 gate "+mask);
        }
    }
}"""
        run_csharp(source, "(New-Object Gates).Run()")

    def test_restore_and_finalize_order(self):
        source = runtime("EntryController")
        restore = method(source, "restore")
        steps = ["if (this.countsRestored)", "return true;", ".loadSignalCounts(", "this.entryState.restore(",
                 ".hasAuditGap(", "fromAuditStateLost = hasGap", "currentBar = iTime(", "currentBar <= 0",
                 ".loadDecision(", "currentBar != iTime(", "return false;", "if (found)",
                 "this.entryState.finalize(currentBar)", "this.countsRestored = true;"]
        position = 0
        for step in steps:
            position = restore.index(step, position) + len(step)
        finalize = method(source, "finalize")
        self.assertIn("fromDecision.isJudgeMatched && !this.entryState.recordCount(", finalize)
        self.assertLess(finalize.index("fromAuditStateLost = true;"), finalize.index("this.entryState.finalize("))

    def test_rejections_and_stop_buffer(self):
        stop = runtime("InitialStopLossDecision")
        evaluate = method(stop, "evaluate").replace("MathAbs", "Math.Abs").replace(
            "MathCeil", "Math.Ceiling").replace("MathFloor", "Math.Floor")
        source = runtime("EntrySafety")
        prepare = method(source, "prepareOrder").replace("EaVolumeNormalizer::", "").replace(
            "fromBar, reason", "fromBar, ref reason").replace(
            "fromConfig.lotSize, volume", "fromConfig.lotSize, ref volume")
        safety = method(source, "apply").replace(
            "MqlTick marketTick;", "var marketTick = this;").replace(
            "EaInitialStopLossResult result;", "var result = this;").replace(
            "EaInitialStopLossDecision initialStopLoss;", "var initialStopLoss = this;")
        fixture = r'''
using System;
public class Safety {
    const double EMPTY_VALUE=double.MaxValue;
    const int SYMBOL_TRADE_STOPS_LEVEL=1;
    bool isBuy=true, initialStopLossPivotIsHigh=false, isAccepted;
    int barTime=5, fail;
    string signalSide="BUY", symbolName="USDJPY", decision="SKIP", reasonCode;
    double bid=150, ask=150.02, initialStopLossPivotPrice=149.90, lotSize=.1;
    double pipSize=.01, tickSize=.001, pointSize=.001, maxInitialStopLossPips=20;
    double requestedVolume, initialStopLoss, initialRiskPips, stopLoss, riskPips;
    bool hasUnsavedEvents() { return fail==3; }
    bool hasCurrentEntryQuote(int bar) { return fail!=4; }
    bool canEnter(int bar, ref string reason) { reason="POSITION"; return fail!=5; }
    bool normalize(string symbol, double lot, ref double volume) { volume=lot; return fail!=6; }
    bool SymbolInfoTick(string symbol, Safety tick) { return fail!=7; }
    int SymbolInfoInteger(string symbol, int key) { return 0; }
    bool MathIsValidNumber(double n) { return !double.IsNaN(n) && !double.IsInfinity(n); }
    bool isPositive(double fromValue) {''' + method(stop, "isPositive") + r'''}
    void reset() {''' + method(stop, "reset") + r'''}
    bool evaluate(bool fromIsBuy, double fromPivotPrice, bool fromPivotIsHigh, double fromBid, double fromAsk,
            double fromPipSize, double fromTickSize, double fromPointSize, long fromStopsLevel,
            double fromMaxRiskPips, double fromBufferPips, Safety fromResult) {''' + evaluate + r'''}
    bool checkStorage(Safety fromExecutor, Safety fromDecision, bool fromAuditStateLost, bool fromStorageReady) {
''' + method(source, "checkStorage") + r'''}
    bool prepareOrder(Safety fromConfig, Safety fromExecutor, int fromBar, Safety fromDecision, Safety fromTick) {
''' + prepare + r'''}
    void applyResult(Safety fromDecision, string fromSide, Safety fromResult) {
''' + method(source, "applyResult") + r'''}
    void apply(Safety fromConfig, Safety fromExecutor, Safety fromSnapshot, Safety fromDecision,
            bool fromAuditStateLost, bool fromStorageReady, double fromBufferPips) {''' + safety + r'''}
    public static void Run() {
        string[] expected = {"ENTRY_ACCEPTED","AUDIT_STATE_LOST","DB_UNAVAILABLE","DB_UNAVAILABLE",
            "ANALYSIS_BAR_OR_QUOTE_CHANGED","POSITION","INVALID_VOLUME","PRICE_UNAVAILABLE","INITIAL_STOP_LOSS_TOO_WIDE"};
        for (int i=0; i<expected.Length; i++) {
            var test = new Safety { fail=i };
            double buffer=5;
            string expectedSide="SKIP";
            if (i==8) { buffer=10; }
            if (i==0) { expectedSide="BUY"; }
            test.apply(test,test,test,test,i==1,i>2 || i==0,buffer);
            if (test.reasonCode!=expected[i] || test.decision!=expectedSide)
                throw new Exception("safety " + i + " " + test.reasonCode);
            if (i==0 && (test.requestedVolume!=.1 || Math.Abs(test.initialStopLoss-149.85)>.00001 ||
                         Math.Abs(test.initialRiskPips-17)>.00001)) throw new Exception("accepted values");
            if (i==8 && Math.Abs(test.initialRiskPips-22)>.00001) throw new Exception("rejected risk");
        }
    }
}'''
        run_csharp(fixture, "[Safety]::Run()")

    def test_submit_after_atomic_save_only(self):
        body = method(runtime("EntrySubmission"), "saveAndSend").replace(
            "EaEntryRequest request;", "var request = new Submission();").replace(
            "EaTradeState trade;", "var trade = new Submission();").replace(
            "EaTradeEvent event;", "var evt = new Submission();").replace("trade, event", "trade, evt")
        fixture = r'''
using System;
public class Submission {
    string decision="SELL", side, calls="";
    int id, barTime;
    double requestedVolume, initialStopLoss, maxInitialRiskPips;
    bool success;
    void prepareEntry(Submission req, Submission trade, Submission evt) {
        if (req.side!="SELL" || req.requestedVolume!=.2 || req.initialStopLoss!=150 || req.barTime!=30 ||
            req.maxInitialRiskPips!=42) throw new Exception("request");
        calls+="prepare ";
    }
    bool saveEntry(int run, Submission record, Submission trade, Submission evt) {
        if (run!=11 || record!=this) throw new Exception("run");
        calls+="save ";
        trade.id=1;
        evt.id=2;
        return success;
    }
    void sendEntry(Submission trade, Submission evt) {
        if (trade.id!=1 || evt.id!=2) throw new Exception("ids");
        calls+="send";
    }
    void buildRequest(Submission fromDecision, int fromBar, Submission fromRequest) {
''' + method(runtime("EntrySubmission"), "buildRequest") + r'''}
    bool savePrepared(int fromRunId, Submission fromDecision, Submission fromPersistence, Submission fromExecutor,
                      Submission fromTrade, Submission fromEvent) {
''' + method(runtime("EntrySubmission"), "savePrepared") + r'''}
    bool submit(int fromRunId, Submission fromDecision, Submission fromPersistence, Submission fromExecutor) {
''' + body + r'''}
    public static void Run() {
        foreach (bool ok in new[]{false,true}) {
            var test = new Submission { success=ok, barTime=30, requestedVolume=.2, initialStopLoss=150, maxInitialRiskPips=42 };
            string expected="prepare save ";
            if (ok) { expected+="send"; }
            if (test.submit(11,test,test,test)!=ok || test.calls!=expected)
                throw new Exception(test.calls);
            var hourly = new Submission { success=ok, requestedVolume=.2, initialStopLoss=150, maxInitialRiskPips=42 };
            var req = new Submission();
            var trade = new Submission();
            var evt = new Submission();
            hourly.buildRequest(hourly,30,req);
            hourly.prepareEntry(req,trade,evt);
            if (hourly.savePrepared(11,hourly,hourly,hourly,trade,evt)!=ok || hourly.calls!=expected)
                throw new Exception("prepared " + hourly.calls);
        }
    }
}'''
        run_csharp(fixture, "[Submission]::Run()")

    def test_analysis_retry_and_quote_changes(self):
        body = method(runtime("EntryController"), "evaluate")
        fixture = r'''
using System;
public class Analysis {
    int analysisRetryBar, nextAnalysisRetryTime, barTime=30, now=30;
    int analyses, quotes, signalReferenceTime=20;
    string signalSide="BUY", lastAnalysisError="WAIT";
    Analysis entryState;
    bool finalized=false;
    int TimeCurrent() { return now; }
    bool isFinalized(int bar) { return finalized; }
    int getCount(int reference, string side) { return 3; }
    bool analyze(Analysis snapshot) { return ++analyses>1; }
    bool evaluate(int previous, Analysis snapshot) { return previous==3; }
    bool hasCurrentEntryQuote(int bar) { return ++quotes!=2; }
    bool check(int fromBar, bool fromIsTester, Analysis fromStrategy, Analysis fromExecutor,
               Analysis fromSnapshot, ref bool fromWaiting) {''' + body + r'''}
    public void Run() {
        entryState=this;
        bool wait=false;
        if (check(30,true,this,this,this,ref wait) || !wait) throw new Exception("first failure");
        if (check(30,true,this,this,this,ref wait) || wait || analyses!=1) throw new Exception("early retry");
        now++;
        if (check(30,true,this,this,this,ref wait) || wait || quotes!=2) throw new Exception("changed quote");
        if (!check(30,true,this,this,this,ref wait) || wait || lastAnalysisError!="") throw new Exception("recovery");
        finalized=true;
        if (check(30,true,this,this,this,ref wait) || analyses!=3) throw new Exception("duplicate");
    }
}'''
        run_csharp(fixture, "(New-Object Analysis).Run()")
