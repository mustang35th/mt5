"""Exercise chart dispatch, handover gates and scheduled entry with simulated controllers."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import ROOT, method
from Shared.test_mtf3in3_factory_config import run_csharp


COMMON = ROOT / "Include/MstngEaCommon/Runtime"


def source(name):
    path = ROOT / "Include/Mstng/ExpertAdvisor/ZigZagElliotEa" / f"ZigZagElliotEa{name}.mqh"
    return path.read_text(encoding="utf-8-sig")


class ZigZagElliotEaTests(unittest.TestCase):
    def test_dispatch_and_timer_ownership(self):
        expert = (ROOT / "Experts/ZigZagElliotEa.mq5").read_text(encoding="utf-8-sig")
        self.assertIn("inpScope = ZIGZAG_ELLIOT_CHART_SYMBOL;", expert)
        self.assertNotIn("input ENUM_TIMEFRAMES", expert)
        for event in ("Tick", "Timer", "TradeTransaction"):
            self.assertIn("runtime.on" + event + "(", method(expert, "On" + event))
        self.assertIn("releaseRuntime(fromReason)", method(expert, "OnDeinit"))
        factory = source("ControllerFactory")
        self.assertEqual(factory.count("return new "), 6)
        for frame in ("M5", "M15", "H1"):
            self.assertEqual(factory.count(f"if (fromPeriod == PERIOD_{frame})"), 2)
            self.assertIn(f"new ZigZagElliotEaSingle<ZigZagElliotEa{frame}>", factory)
            if frame == "H1":
                self.assertIn("new ZigZagElliotEaAll<ZigZagElliotEaH1All>", factory)
            else:
                self.assertIn(f"ZigZagElliotEaIntradayAll<ZigZagElliotEa{frame}, {frame}EaOperationLogger>", factory)
        self.assertIn("return NULL;", factory)
        runtime = method(source("Runtime"), "initialize")
        self.assertIn("supported(_Period)", runtime)
        self.assertIn("!supported && Util::isStrategyTester()", runtime)
        self.assertLess(runtime.index("handover[i].initialize"), runtime.index("create(_Period, fromScope)"))
        self.assertIn("this.current.suspend(this.handover[i].getSymbol(), true)", runtime)
        single = source("Controller").split("class ZigZagElliotEaSingle")[1]
        self.assertIn("return fromProtectionOnly || this.frame.startTimer()", method(single, "initialize"))
        self.assertNotIn("startTimer(", source("IntradayAll"))

    def test_old_magic_and_read_only_lookup(self):
        handover = source("Handover")
        initialize = method(handover, "initialize")
        self.assertLess(initialize.index("Util::isStrategyTester()"), initialize.index("acquireFor("))
        for frame in ("M5", "M15", "H1"):
            self.assertIn(f"_Period != PERIOD_{frame}", initialize)
            self.assertIn(f"restore(PERIOD_{frame}, identity,", initialize)
        self.assertIn("ZIGZAG_ELLIOT_CHART_SYMBOL", method(handover, "restore"))
        self.assertIn("fromConfig, true", method(handover, "restore"))
        query = method(handover, "findPending")
        for key in ("POSITION_SYMBOL", "POSITION_MAGIC", "ORDER_SYMBOL", "ORDER_MAGIC",
                    "DATABASE_OPEN_READONLY | DATABASE_OPEN_COMMON", "EaTradeQuery::active(this.context)"):
            self.assertIn(key, query)
        self.assertNotIn("DATABASE_OPEN_CREATE", query)
        self.assertLess(query.index("DatabaseClose(handle)"), query.index("return success;"))

    def test_handover_retains_protection_during_db_failure_and_releases_each_symbol(self):
        previous = source("Handover")
        runtime = source("Runtime")
        code = r"""
using System;
public class HandoverFixture {
    const int REASON_CHARTCHANGE=3;
    class Old {
        public bool work=true, readable=false, pending=true;
        public int visits;
        public Old controller;
        public Old(){controller=this;}
        public void onTimer(){visits++;}
        public bool hasManagedWork(){return work;}
        public bool findPending(ref bool value){value=pending;return readable;}
        public bool active(){return controller!=null;}
        public void shutdown(int reason){controller=null;}
        public void maintain(){""" + method(previous, "maintain").replace(
            "NULL", "null").replace("this.findPending(pending)", "this.findPending(ref pending)") + r"""}
    }
    class Symbol {
        public string name;
        public Old[] previous={new Old(),new Old(),new Old()};
        public string getSymbol(){return name;}
        public void maintain(){foreach(var item in previous)item.maintain();}
        public bool active(){""" + method(previous.split("class ZigZagElliotEaHandover")[1], "active") + r"""}
    }
    class Selected {
        public string events="";
        public void suspend(string symbol,bool value){
            if(value)throw new Exception("unexpected suspend");
            events+=symbol;
        }
        public void onTimer(){events+=".";}
    }
    Symbol[] handover={new Symbol{name="A"},new Symbol{name="B"}};
    int count=2,pending=2;
    Selected current=new Selected();
    void EventKillTimer(){throw new Exception("active timer");}
    void updateStatus(){}
    void onTimer(){""" + method(runtime, "onTimer").replace("NULL", "null").replace(
            'this.logger.info(__FUNCTION__, "HANDOVER_COMPLETE: " + symbol);', "") + r"""}
    public static void Run(){
        var f=new HandoverFixture();
        var a=f.handover[0].previous;
        var b=f.handover[1].previous;
        foreach(var symbol in f.handover)foreach(var item in symbol.previous){
            item.work=false; item.pending=false; item.readable=true;
        }
        a[0].work=true; a[1].pending=true; b[0].readable=false;
        f.onTimer();
        if(f.pending!=2 || a[2].active() || !b[0].active())throw new Exception("early release");
        a[0].work=false; b[0].readable=true;
        f.onTimer();
        if(f.pending!=1 || !a[1].active() || a[0].active())throw new Exception("wrong symbol");
        a[1].pending=false;
        f.onTimer(); f.onTimer();
        if(f.pending!=0 || f.current.events!=".B.A.." || a[1].visits!=3)throw new Exception("resume");
    }
}
"""
        run_csharp(code, "[HandoverFixture]::Run()")

    def test_scheduled_entry_requires_lease_restoration_and_current_bar(self):
        parent = (COMMON / "EaMultiSymbolController.mqh").read_text(encoding="utf-8-sig")
        selection = method(parent, "selectScheduledCandidate")
        self.assertRegex(selection, r"if \(!this.entrySuspended\[candidateIndex\]\) \{\s*"
                         r"candidateBar = this.controllers\[candidateIndex\].getPendingEntryBar\(\);")
        child = (COMMON / "EaIntradayEventProcessor.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("if (this.config.protectionOnly)", method(child, "evaluateCurrentBar"))
        self.assertLess(method(parent, "onTimer").index(".processProtection("),
                        method(parent, "onTimer").index(".processScheduledCandidate("))
        code = r"""
using System;
public class ScheduleFixture {
    ScheduleFixture entryController,config;
    bool scheduledEntry=true,databaseReady=true,executorRestored=true,ready=true,restored=true,
        finalized=false,before=false,isTester=false;
    string symbolName="EURJPY";
    int timeFrame=5,nextScheduledCheck=0,entries=0,warmup=0;
    static int now=10;
    int milliseconds(){return now;}
    bool canEnableProtection(){return ready;}
    bool isRestored(){return restored;}
    bool isFinalized(int bar){return finalized;}
    bool isBeforeTesterTradeStart(int time){return before;}
    int TimeCurrent(){return now;}
    int iTime(string symbol,int period,int offset){return 123;}
    void evaluateCurrentBar(double pips){entries++;}
    void processTesterWarmup(){warmup++;}
    int getPendingEntryBar(){""" + method(child, "getPendingEntryBar").replace(
            "datetime ", "int ").replace("EaClock::", "") + r"""}
    void processScheduledEntry(int fromBar,double fromBufferPips){""" + method(
            child, "processScheduledEntry").replace("EaClock::", "") + r"""}
    public static void Run(){
        var f=new ScheduleFixture();
        f.entryController=f.config=f;
        f.ready=false; f.processScheduledEntry(123,10);
        f.ready=true; f.restored=false; f.processScheduledEntry(123,10);
        f.restored=true; f.databaseReady=false; f.processScheduledEntry(123,10);
        f.databaseReady=true; f.executorRestored=false; f.processScheduledEntry(123,10);
        f.executorRestored=true; f.finalized=true; f.processScheduledEntry(123,10);
        f.finalized=false; f.processScheduledEntry(122,10);
        if(f.entries!=0)throw new Exception("unsafe entry");
        f.before=true; f.processScheduledEntry(123,10);
        if(f.warmup!=1 || f.entries!=0)throw new Exception("warmup");
        now+=1000; f.before=false; f.processScheduledEntry(123,10);
        f.processScheduledEntry(123,10);
        if(f.entries!=1 || f.nextScheduledCheck!=now+30000)throw new Exception("interval");
    }
}
"""
        run_csharp(code, "[ScheduleFixture]::Run()")


if __name__ == "__main__":
    unittest.main()
