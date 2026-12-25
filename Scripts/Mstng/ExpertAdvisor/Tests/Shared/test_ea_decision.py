"""Exercise shared M5/M15/H1 decision records and FIFO with simulated clocks and storage."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_ea_runtime import ROOT, method, run_csharp, runtime


from Shared.test_h1_ea_tester_warmup_contract import with_h1_entry


class EaDecisionTest(unittest.TestCase):
    def test_period_specific_audit_and_skip_order(self):
        for period in ("M5", "M15", "H1"):
            with self.subTest(period=period):
                name = period + "EaController"
                path = ROOT / "Include" / ("Mstng" + period + "Ea") / (name + ".mqh")
                controller = path.read_text(encoding="utf-8-sig")
                if period == "H1":
                    controller = with_h1_entry(controller)
                build = method(controller, "evaluateEntry")
                self.assertIn(f'"{period}_EA_DECISION_V1"', method(runtime("DecisionBuilder", period), "seal"))
                if period == "H1":
                    self.assertIn("EaDecisionMapper::initializeFields(", method(controller, "initializeDecision"))
                    self.assertIn("fromDecision.h1BarTime = fromBar;", method(controller, "initializeDecision"))
                    self.assertIn("EaDecisionMapper::applySignal(fromDecision, fromSnapshot, this.config, PERIOD_H1, fromDecision.h1BarTime)",
                                  method(controller, "buildDecision"))
                    self.assertIn('EaDecisionAudit::formatBarLog("H1", fromDecision.h1BarTime, fromDecision)',
                                  method(controller, "logDecision"))
                else:
                    self.assertIn(f"this.initializePersistenceState(PERIOD_{period})", controller)
                    buffer = "m15EaInitialStopLossBufferPips"
                    if period == "M5":
                        buffer = "this.config.initialStopLossBufferPips"
                    self.assertIn(f"this.evaluateCurrentBar({buffer})", build)
                    shared = method(runtime("IntradayEventProcessor"), "evaluateCurrentBar")
                    self.assertNotIn("this.timeFrame == PERIOD_M5", shared)
                    self.assertIn('hasAnalysisError(expiredBar, "CURRENCY_STRENGTH_WAITING")', shared)
                    self.assertIn('unavailable.reasonCode = "CURRENCY_STRENGTH_WAIT_EXPIRED"', shared)
                    self.assertLess(shared.index("this.flushDecisions()"), shared.index("this.evaluateBar(barTime, fromBufferPips"))
                    controller = runtime("IntradayEntry")
                    self.assertIn("EaDecisionMapper::build(decision, snapshot, this.run.id, this.config, this.timeFrame)",
                                  method(controller, "evaluateBar"))
                    self.assertIn("EaDecisionAudit::formatLog(TimeUtil::convertTimeFrameToString(this.timeFrame), fromDecision)",
                                  method(controller, "logDecision"))
                enqueue = method(controller, "enqueueDecision")
                self.assertLess(enqueue.index('fromDecision.decision = "SKIP"'), enqueue.index("::seal("))
                self.assertLess(enqueue.index("::seal("), enqueue.index("EaDecisionQueue::appendSealed("))
                self.assertIn("AUDIT_STATE_LOST QUEUE_OVERFLOW", enqueue)
                owner = runtime("PersistenceLifecycle", "H1") if period == "H1" else runtime("PersistenceLifecycle")
                flush = method(owner, "flushDecisions")
                self.assertIn("EaDecisionQueue::flushPending(this.decisionQueue, this.run.id, this.persistence,", flush)
                self.assertIn("this.databaseReady, this.leaseLost, this.logger,", flush)
                self.assertIn("sealedDecision, this.auditStateLost", enqueue)

    def test_signal_key_and_log(self):
        mapper = runtime("DecisionMapper")
        fixture = r'''
public class Record {
    public long runId, barTime, evaluatedServerTime, createdAt, signalReferenceTime, signalCount;
    public long evaluatedTime = 35;
    public string contextKey = "ctx", accountServer = "srv", symbolName = "USDJPY";
    public string signalSide, reasonCode, marketSignalKey, decision = "SKIP", snapshotHash = "abc";
    public bool isJudge, isJudgeMatched, isEntryEvaluated, isStrategyEntry, isSignalConsumed;
    public double spreadPips, maxInitialRiskPips, maxInitialStopLossPips = 10;
    void reset() { marketSignalKey = ""; }
    long TimeCurrent() { return 40; }
    long TimeLocal() { return 50; }
    string IntegerToString(long value) { return value.ToString(); }
    void initializeFields(Record fromDecision, long fromRunId, Record fromConfig) {
''' + method(mapper, "initializeFields") + r'''}
    void applySignal(Record fromDecision, Record fromSnapshot, Record fromConfig, int fromPeriod, long fromBar) {
''' + method(mapper, "applySignal") + r'''}
    void initialize(Record fromDecision, long fromBar, long fromRunId, Record fromConfig) {
''' + method(mapper, "initialize") + r'''}
    void build(Record fromDecision, Record fromSnapshot, long fromRunId, Record fromConfig, int fromPeriod) {
''' + method(mapper, "build") + r'''}
    string formatBarLog(string fromPeriodLabel, long fromBar, Record fromDecision) {
''' + method(runtime("DecisionAudit"), "formatBarLog") + r'''}
    string log(string fromPeriodLabel, Record fromDecision) {
''' + method(runtime("DecisionAudit"), "formatLog") + r'''}
    public void Run(int period) {
        if (period==16385) {
            var hourly = new Record { signalReferenceTime=20, signalSide="SELL", signalCount=1, reasonCode="WAIT" };
            initializeFields(this, 7, new Record());
            applySignal(this, hourly, new Record(), period, 3600);
            if (marketSignalKey!="srv|USDJPY|16385|3600|20|MTF_3in3|SELL" ||
                formatBarLog("H1", 3600, this)!="H1=3600 ref=20 side=SELL count=1 decision=SKIP reason=WAIT hash=abc")
                throw new System.Exception("H1 bar mapping");
            return;
        }
        var signal = new Record { barTime=30, signalReferenceTime=20, signalSide="BUY", signalCount=1,
                                  reasonCode="DB_UNAVAILABLE", isJudge=true, isSignalConsumed=true };
        build(this, signal, 7, new Record(), period);
        if (marketSignalKey != "srv|USDJPY|" + period + "|30|20|MTF_3in3|BUY" || !isSignalConsumed ||
            !isJudgeMatched || runId != 7 || evaluatedServerTime != 35 || createdAt != 50 || maxInitialRiskPips != 10)
            throw new System.Exception("decision mapping");
        if (log("M" + period, this) != "M" + period + "=30 ref=20 side=BUY count=1 decision=SKIP reason=DB_UNAVAILABLE hash=abc")
            throw new System.Exception("audit log");
        signal.signalReferenceTime = 0;
        build(this, signal, 7, new Record(), period);
        if (marketSignalKey != "") throw new System.Exception("stale key");
    }
}'''
        run_csharp(fixture, "5,15,16385 | ForEach-Object { (New-Object Record).Run($_) }")

    def test_queue_capacity_and_partial_retry(self):
        queue = runtime("DecisionQueue")
        fixture = r'''
using System;
public class Store {
    int saved, resizes, errors;
    string getLastError(){return "FAILED";}
    void error(string caller,string message){
        if(caller!="caller" || message!="FAILED")throw new Exception("wrong error");
        errors++;
    }
    bool fail = true;
    int ArraySize(int[] values) { return values.Length; }
    int ArrayResize(ref int[] values, int size) { resizes++; Array.Resize(ref values, size); return values.Length; }
    bool saveDecision(long runId, int value) {
        if (runId != 7 || value != saved) throw new Exception("out of order or duplicated");
        if (fail && value == 2) return false;
        saved++;
        return true;
    }
    bool append(ref int[] fromQueue, int fromDecision) {
''' + method(queue, "append").replace("ArrayResize(", "ArrayResize(ref ") + r'''}
    bool flush(ref int[] fromQueue, long fromRunId, Store fromPersistence) {
''' + method(queue, "flush").replace("ArrayResize(", "ArrayResize(ref ") + r'''}
    bool appendSealed(ref int[] fromQueue,int fromDecision,bool fromSealed,ref bool fromAuditStateLost){
''' + method(queue, "appendSealed").replace("append(fromQueue", "append(ref fromQueue") + r'''}
    void flushPending(ref int[] fromQueue,long fromRunId,Store fromPersistence,ref bool fromDatabaseReady,
                      bool fromLeaseLost,Store fromLogger,string fromCaller){
''' + method(queue, "flushPending").replace("flush(fromQueue", "flush(ref fromQueue") + r'''}
    public void Run() {
        int[] items = new int[0];
        bool lost=false, ready=false;
        if (!appendSealed(ref items,0,false,ref lost) || !lost) throw new Exception("seal failure lost");
        lost=false;
        for (int i=1; i<256; i++) if (!appendSealed(ref items,i,true,ref lost) || lost) throw new Exception("early overflow");
        if (appendSealed(ref items,256,true,ref lost) || items.Length!=256 || !lost) throw new Exception("overflow");
        resizes=0;
        flushPending(ref items,7,this,ref ready,false,this,"caller");
        ready=true;
        flushPending(ref items,7,this,ref ready,true,this,"caller");
        flushPending(ref items,0,this,ref ready,false,this,"caller");
        if(saved!=0 || !ready || errors!=0) throw new Exception("guard bypassed");
        flushPending(ref items,7,this,ref ready,false,this,"caller");
        if(ready || errors!=1 || items.Length!=254 || items[0]!=2 || resizes!=1) throw new Exception("lost retry");
        if(flush(ref items,7,this) || resizes!=1 || items[0]!=2) throw new Exception("head failure");
        fail=false;
        if(!flush(ref items,7,this) || items.Length!=0 || saved!=256 || resizes!=2) throw new Exception("retry");
        if(!flush(ref items,7,this) || resizes!=2) throw new Exception("empty flush");
    }
}'''
        run_csharp(fixture, "(New-Object Store).Run()")
