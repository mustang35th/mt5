"""Check EA-specific wiring and exercise shared MQL method bodies with simulated APIs."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import ROOT, method
from Shared.test_mtf3in3_factory_config import run_csharp


def runtime(name, period=""):
    folder = ROOT / "Include" / ("Mstng" + period + ("Ea" if period else "EaCommon"))
    return (folder / "Runtime" / (period + "Ea" + name + ".mqh")).read_text(encoding="utf-8-sig")


class EaRuntimeTest(unittest.TestCase):
    def test_ea_specific_paths_and_delegation(self):
        for period in ("M5", "M15", "H1"):
            with self.subTest(period=period):
                ea = period + "Ea"
                lock = method(runtime("InstanceLock", period), "acquire")
                self.assertIn(f'this.acquireFor("Mstng{ea}", fromScope)', lock)
                logger = method(runtime("OperationLogger", period), "initialize")
                self.assertIn(f'this.initializeFor("{ea}", PERIOD_{period}, fromSymbol, fromMagic, fromRunUid)', logger)
                controller = (ROOT / "Include" / ("Mstng" + ea) / (ea + "Controller.mqh")).read_text(encoding="utf-8-sig")
                safety = runtime("EntrySafety")
                self.assertIn("EaVolumeNormalizer::normalize(fromConfig.symbolName, fromConfig.lotSize, volume)",
                              method(safety, "prepareOrder"))
                if period == "H1":
                    entry = method(runtime("EntryController", "H1"), "applyEntrySafety")
                    self.assertIn("&& this.executorInitialized;", entry)
                    checks = ["EaEntrySafety::checkStorage(", "iTime(this.config.symbolName, PERIOD_H1, 0)",
                              'fromDecision.reasonCode = "ANALYSIS_BAR_CHANGED"', "EaEntrySafety::prepareOrder(",
                              "initialStopLossDecision.evaluate(fromSnapshot.isBuy, fromSnapshot.signalReferencePrice,",
                              "fromSnapshot.signalReferenceIsHigh, marketTick.bid, marketTick.ask,",
                              "EaEntrySafety::applyResult("]
                    offsets = [entry.index(step) for step in checks]
                    self.assertEqual(offsets, sorted(offsets))
                else:
                    self.assertIn("EaEntrySafety::apply(this.config, this.executor, snapshot, decision,", method(runtime("IntradayEntry"), "evaluateBar"))
                if period == "M15":
                    self.assertIn("this.eventTimer.startNormal()", method(controller, "startTimer"))
                    self.assertIn("!this.eventTimer.isNormalReady()", method(controller, "evaluateEntry"))
                    self.assertIn("this.eventTimer.reset()", method(controller, "shutdown"))
                else:
                    update = method(runtime("EventTimer", period), "update")
                    self.assertIn("this.updatePeriod(fromFastWarmup, fromLogger, fromResetMaintenance,", update)
                    self.assertIn(f'"{ea}Controller.updateEventTimer"', update)

    def test_stop_loss_notifications_and_partial_deal_boundaries(self):
        state = runtime("StopLossRequestState")
        policy = runtime("ProtectionPolicy")
        close = method(runtime("DealSummaryApplier"), "applyClose")
        source = """
using System;
public class ResponseFixture {
    const int TRADE_TRANSACTION_REQUEST=1, TRADE_ACTION_SLTP=2, TRADE_RETCODE_PLACED=3,
              TRADE_RETCODE_TIMEOUT=4, TRADE_RETCODE_CONNECTION=5, TRADE_RETCODE_ERROR=6,
              TRADE_RETCODE_DONE=7, TRADE_RETCODE_DONE_PARTIAL=8;
    class Trade {
        public string positionTicket="12", pendingStopLossActionUid="uid", exitIntentReason="", stopLossSource="SL",
                      closeReason="", status="OPEN";
        public double remainingPositionVolume=1;
        public long closedAtMsc=0;
    }
    class Summary {
        public double entryVolume=1, exitVolume=1;
        public string lastReason="EXPERT";
        public long lastTime=22, lastMagic=42;
    }
    class Notice {
        public int type=1, action=2, position=12, magic=42, request_id=10, retcode=7;
        public double sl=144;
    }
    int pendingModifyRequestId=0, confirmedModifyRetcode=-1;
    double externalStopLoss=0;
    string confirmedModifyActionUid="";
    bool isUnknownRetcode(int fromRetcode) {""" + method(policy, "isUnknownRetcode") + """}
    bool isAcceptedRetcode(int fromRetcode) {""" + method(policy, "isAcceptedRetcode") + """}
    void resetResponse() {""" + method(state, "resetResponse") + """}
    void observe(Trade fromTrade, int fromMagic, Notice fromTransaction, Notice fromRequest, Notice fromResult) {
""" + method(state, "observe").replace("EaTextUtil::parseTicket", "int.Parse").replace("EaProtectionPolicy::", "") + """
    }
    string closeReason(string intent, string source, string reason) { return reason; }
    void clearPending(Trade trade, ref bool stored) { stored=false; }
    void applyClose(Trade fromTrade, Summary fromSummary, bool fromPositionAbsent, long fromMagic, ref bool fromStored) {
""" + close.replace("fromPolicy.", "").replace("EaPendingStopLossState::", "").replace(
            "clearPending(fromTrade, fromStored)", "clearPending(fromTrade, ref fromStored)") + """
    }
    public int Run() {
        int cases=0;
        for(int bits=0;bits<128;bits++) {
            for(int code=0;code<=9;code++) {
                var trade=new Trade();
                var notice=new Notice();
                resetResponse();
                externalStopLoss=0;
                pendingModifyRequestId=(bits&1)==0?10:0;
                if((bits&2)!=0) notice.request_id++;
                if((bits&4)!=0) notice.magic++;
                if((bits&8)!=0) notice.action++;
                if((bits&16)!=0) notice.type++;
                if((bits&32)!=0) notice.position++;
                if((bits&64)!=0) trade.pendingStopLossActionUid="";
                notice.retcode=code;
                observe(trade,42,notice,notice,notice);
                bool own=(bits&95)==0 && (code==1 || code==2 || code>=7);
                bool outside=(bits&60)==4 && (code==3 || code==7 || code==8);
                if(confirmedModifyActionUid!=(own?"uid":"") || confirmedModifyRetcode!=(own?code:-1)
                        || externalStopLoss!=(outside?144:0)) throw new Exception("notification");
                cases++;
            }
        }
        for(int bits=0;bits<32;bits++) {
            var trade=new Trade();
            var summary=new Summary();
            bool stored=true;
            if((bits&1)!=0) summary.exitVolume=0.5;
            if((bits&2)!=0) summary.lastTime=0;
            if((bits&4)!=0) summary.lastMagic++;
            if((bits&8)!=0) trade.exitIntentReason="TRAIL";
            applyClose(trade,summary,(bits&16)==0,42,ref stored);
            bool closed=(bits&19)==0;
            bool outside=(bits&12)==4;
            if(trade.status!=(closed?"CLOSED":"OPEN") || stored==closed
                    || trade.closeReason!=(closed?(outside?"EXTERNAL_CLOSE":"EXPERT"):"")
                    || trade.remainingPositionVolume!=(closed?0:1)) throw new Exception("close");
            cases++;
        }
        return cases;
    }
}"""
        self.assertEqual(run_csharp(source, "([ResponseFixture]::new()).Run()").strip(), "1312")

    def test_exclusive_lock_and_append_only_log(self):
        lock = method(runtime("InstanceLock"), "acquireFor")
        self.assertIn('EaTextUtil::hash(fromScope)', lock)
        self.assertIn(r'fromDirectory + "\\Locks\\" + scopeHash + ".lock"', lock)
        self.assertIn("FILE_BIN | FILE_READ | FILE_WRITE | FILE_COMMON", lock)
        self.assertNotIn("FILE_SHARE", lock)
        logger = runtime("OperationLogger")
        init = method(logger, "initializeFor")
        self.assertIn('directory = "Mstng" + fromEaName', init)
        self.assertIn(r'directory + "\\Logs\\" + fromRunUid + ".log"', init)
        append = method(logger, "append")
        self.assertLess(append.index("FileSeek(fileHandle, 0, SEEK_END)"), append.index("FileWriteString"))
        self.assertLess(append.index("FileFlush"), append.index("FileClose"))

    def test_volume_boundaries(self):
        body = method(runtime("VolumeNormalizer"), "normalize")
        source = r'''
using System;
public class Volume {
    const int SYMBOL_VOLUME_MIN=0, SYMBOL_VOLUME_MAX=1, SYMBOL_VOLUME_STEP=2;
    static double[] specs;
    static double SymbolInfoDouble(string symbol, int key) { return specs[key]; }
    static bool MathIsValidNumber(double n) { return !Double.IsNaN(n) && !Double.IsInfinity(n); }
    static bool normalize(string fromSymbol, double fromLotSize, ref double fromVolume) {
''' + body.replace("MathMax", "Math.Max").replace("MathMin", "Math.Min").replace(
            "MathFloor", "Math.Floor").replace("NormalizeDouble", "Math.Round") + r'''
    }
    static void check(double min, double max, double step, double lot, double expected) {
        specs = new double[]{min,max,step};
        double actual = -1;
        if (normalize("TEST", lot, ref actual) != (expected > 0) || actual != expected)
            throw new Exception("Unexpected volume: " + actual + " for " + lot);
    }
    public static void Run() {
        check(.01, 2, .01, .001, .01);
        check(.01, 2, .01, 3, 2);
        check(.01, 2, .01, .29, .29);
        check(.25, 2, .25, .74, .50);
        check(0, 2, .01, 1, -1);
        check(1, .5, .01, 1, -1);
        check(.01, 2, 0, 1, -1);
        check(.01, 2, double.NaN, 1, -1);
    }
}'''
        run_csharp(source, "[Volume]::Run()")

    def test_timer_retries_and_entry_readiness(self):
        timer = runtime("EventTimer")
        source = r'''
using System;
public class TimerFixture {
    int timerSeconds, calls, seconds;
    ulong nextTimerRetryTick, now;
    bool success;
    bool EventSetTimer(int value) { calls++; seconds = value; return success; }
    void ResetLastError() {}
    int GetLastError() { return 1; }
    string IntegerToString(int value) { return value.ToString(); }
    void error(string method, string message) {}
    void info(string method, string message) {}
    void reset() {''' + method(timer, "reset") + r'''}
    bool isNormalReady() {''' + method(timer, "isNormalReady") + r'''}
    bool startNormal() {''' + method(timer, "startNormal") + r'''}
    bool update(bool fromFastWarmup, ref bool fromResetMaintenance) {
        TimerFixture fromLogger = this;
        string fromMethod = "test";
''' + method(timer, "updatePeriod").replace("EaClock::milliseconds()", "now") + r'''
    }
    void check(bool ok) { if (!ok) throw new Exception("Timer calls=" + calls + ", time=" + now); }
    public void Run() {
        bool clear = false;
        check(!startNormal() && !isNormalReady());
        success = true;
        check(startNormal() && startNormal() && calls == 2 && seconds == 1 && isNormalReady());
        reset();
        check(!isNormalReady() && update(true, ref clear) && !clear && seconds == 30);
        check(!isNormalReady() && update(true, ref clear) && calls == 3);
        success = false;
        now = 10;
        check(!update(false, ref clear) && clear && !isNormalReady() && calls == 4);
        success = true;
        now = 5009;
        check(!update(false, ref clear) && !clear && calls == 4);
        now = 5010;
        check(update(false, ref clear) && clear && calls == 5 && seconds == 1 && isNormalReady());
    }
}'''
        run_csharp(source, "(New-Object TimerFixture).Run()")

    def test_close_reconciliation_and_pending_action_order(self):
        close = method(runtime("CloseReconciler"), "findUnrecordedClose")
        checks = ["fromQueue.findExit(", "fromStore.loadEvent(", "fromStore.loadLatestTradeEvent(",
                  "fromRequest.actionUid != fromExitUid", "fromExitUid = fromRequest.actionUid;",
                  "OrdersTotal()", "EaRecoverySnapshotBuilder::selectTradeHistory(",
                  "HistoryOrdersTotal()", "fromTrade.exitOrderTicket =", '"EXIT_RESULT"', "return true;"]
        offsets = [close.index(item) for item in checks]
        self.assertEqual(offsets, sorted(offsets))
        self.assertIn("|| resultFound)", close)
        self.assertEqual(close.count("== fromTrade.positionIdentifier"), 2)
        core = runtime("TradeExecutor")
        for name in ("TradeReconciler", "StopLossReconciler", "CloseReconciler"):
            self.assertNotIn("OrderSend", runtime(name))
        pending = method(core, "processPending")
        self.assertLess(pending.index("!this.hasManagementAuthority()"), pending.index("this.cancelEntryRemainder()"))
        self.assertLess(pending.index("this.processPendingClose("), pending.index("this.processPendingStopLoss("))
        self.assertIn("this.cancelTurn = false;", method(core, "processPendingClose"))
        self.assertIn("this.beginClose(", method(core, "processPendingStopLoss"))

    def test_trade_recovery_and_stop_loss_application(self):
        status = method(runtime("TradeReconciler"), "updateStatus")
        apply = method(runtime("StopLossReconciler"), "applyResult").replace(
            "EaPendingStopLossState::clearPending(fromTrade, fromStored);", "Clear(fromTrade, ref fromStored);")
        source = r"""
using System;
public class Recovery {
    const double EMPTY_VALUE = double.MaxValue;
    public string status, exitIntentReason="", origin="EA", lastError="", pendingStopLossKind, pendingStopLossActionUid="test";
    public string stopLossSource, message;
    public double openedVolume=2, requestedStopLoss=1, stopLoss=1, currentStopLoss;
    public double lastAppliedTrailBarTime, lastAppliedTrailStopLoss, lastAppliedTrailPivotTime,
        lastAppliedTrailPivotRate, lastAppliedTrailLatestTime, pendingStopLossBarTime, pendingStopLoss=1,
        pendingStopLossPivotTime, pendingStopLossPivotRate, pendingStopLossLatestTime;

    void Update(bool fromEntryOrderActive, double fromVolume) {
        Recovery fromTrade=this;
""" + status + r"""
    }
    void Clear(Recovery fromTrade, ref bool fromStored) {
""" + method(runtime("PendingStopLossState"), "clearPending") + r"""
    }
    void Apply(bool fromProtected,bool fromOwnAction,ref bool fromStored) {
        Recovery fromTrade=this,fromEvent=new Recovery(),fromPosition=new Recovery();
        string fromSource="EXTERNAL",fromTrailSource="TRAIL";
""" + apply + r"""
        if(fromEvent.stopLossSource!=stopLossSource) throw new Exception("event source");
        message=fromEvent.message;
    }
    public void Run() {
        status="OPEN_PENDING"; Update(true,2);
        if (status!="OPEN_PARTIAL") throw new Exception("partial");
        Update(false,2);
        if (status!="OPEN") throw new Exception("filled");
        exitIntentReason="EXIT"; Update(false,1);
        if (status!="CLOSE_PARTIAL") throw new Exception("partial close");
        status="RECOVERY_REQUIRED"; origin="RECOVERED"; requestedStopLoss=0; exitIntentReason="";
        Update(false,1);
        if (status!="RECOVERY_REQUIRED") throw new Exception("unknown protection");
        bool stored=true;
        pendingStopLossKind="TRAIL_RESTORE"; Apply(false,true,ref stored);
        if (!stored || pendingStopLossActionUid!="" || message!="BROKER_SL_NOT_APPLIED") throw new Exception("unconfirmed");
        Apply(true,false,ref stored);
        if (stored || stopLossSource!="EXTERNAL" || pendingStopLoss!=0) throw new Exception("external");
        pendingStopLossKind="TRAIL_RESTORE"; pendingStopLoss=1;
        Apply(true,true,ref stored);
        if (stopLossSource!="TRAIL" || lastAppliedTrailStopLoss!=1) throw new Exception("trail");
        pendingStopLossKind="INITIAL_RESTORE"; Apply(true,true,ref stored);
        if (stopLossSource!="INITIAL_STOP_LOSS") throw new Exception("initial");
    }
}"""
        run_csharp(source, "(New-Object Recovery).Run()")
