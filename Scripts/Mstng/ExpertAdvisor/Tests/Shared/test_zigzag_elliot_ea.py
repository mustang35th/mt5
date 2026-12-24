"""Exercise chart dispatch, handover gates and scheduled entry with simulated controllers."""

from pathlib import Path
import re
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
    def test_period_mapping_and_input_groups(self):
        cfg = source("Config")
        slots = re.search(r"enum ZigZagElliotEaFrameIndex\s*\{([^}]+)\}", cfg)[1].split(",")
        values = ",".join(f"{name.strip()}={i}" for i, name in enumerate(slots))
        code = """
public class Periods {
 const int PERIOD_CURRENT=0,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 const int """ + values + """;
 static int periodAt(int fromIndex){""" + method(cfg, "periodAt") + """}
 static int indexOf(int fromPeriod){""" + method(cfg, "indexOf") + """}
 public static void Run(){
    int[] frames={5,15,16385};
    for(int i=0;i<frames.Length;i++){
        if(indexOf(frames[i])!=i || periodAt(i)!=frames[i])throw new System.Exception("index");
    }
    if(indexOf(1)!=-1 || indexOf(0)!=-1)throw new System.Exception("unsupported");
 }
}
"""
        run_csharp(code, "[Periods]::Run()")
        expert = (ROOT / "Experts/ZigZagElliotEa.mq5").read_text(encoding="utf-8-sig")
        for field in ("lotSize", "maxInitialStopLossPips", "testerTradeStartTime"):
            self.assertIn(f"config.trade.{field} = inp", expert)
            self.assertIn(f"fromSettings.{field} = this.trade.{field};", cfg)
        for field in re.findall(r"config.m5\.(\w+) =", expert):
            self.assertIn(f"fromSettings.{field} = this.m5.{field};", cfg)
        self.assertIn("fromSettings.currencyStrengthEnabled = false", cfg)

    def test_validated_symbols_reused_only_for_this_startup(self):
        source_text = (COMMON / "EaSymbolRegistry.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("#define MSTNG_EA_SYMBOL_COUNT 28", source_text)
        self.assertIn("GetPointer(fromSymbols)", method(source("Runtime"), "initializeController"))
        self.assertIn("this.parent.initialize(fromConfig, fromRegistry)", source("Controller"))
        self.assertIn("fromSymbols.ensure(", method(source("Runtime"), "prepareSymbols"))
        code = """
public class Registry {
    string[] names = new string[28];
    int count, calls;
    bool fail=true;
    class SymbolNameInfoAll {
        public string symbolName;
        public SymbolNameInfoAll getSymbolNameInfo(int i){symbolName="s"+i;return this;}
    }
    string prepare(SymbolNameInfoAll symbols,int target){calls++;return fail?"INVALID":"";}
    string ensure(int fromCount){""" + method(source_text, "ensure").replace(
            "ArraySize(this.names)", "this.names.Length").replace("SymbolNameInfoAll symbols;", "var symbols=new SymbolNameInfoAll();") + """
    }
    string nameAt(int fromIndex){""" + method(source_text, "nameAt") + """}
    public static void Run(){
        var r=new Registry();
        if(r.ensure(28)!="INVALID" || r.nameAt(0)!="")throw new System.Exception("invalid list published");
        r.fail=false;
        if(r.ensure(28)!="" || r.ensure(28)!="" || r.calls!=2)throw new System.Exception("duplicate preparation");
        for(int i=0;i<28;i++)if(r.nameAt(i)!="s"+i)throw new System.Exception("order");
        if(r.ensure(27)=="" || r.nameAt(28)!="" || new Registry().nameAt(0)!="")throw new System.Exception("scope");
    }
}
"""
        run_csharp(code, "[Registry]::Run()")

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
            self.assertEqual(factory.count(f"if (index == zigZagEa{frame})"), 2)
            self.assertIn(f"new ZigZagElliotEaSingle<ZigZagElliotEa{frame}>", factory)
            if frame == "H1":
                self.assertIn("new ZigZagElliotEaAll<ZigZagElliotEaH1All>", factory)
            else:
                self.assertIn(f"ZigZagElliotEaIntradayAll<ZigZagElliotEa{frame}, {frame}EaOperationLogger>", factory)
        self.assertIn("return NULL;", factory)
        runtime = method(source("Runtime"), "initialize")
        self.assertIn("supported(_Period)", runtime)
        self.assertIn("!supported && Util::isStrategyTester()", runtime)
        self.assertLess(runtime.index("this.prepareSymbols("), runtime.index("this.manager.initialize("))
        self.assertLess(runtime.index("this.manager.initialize("), runtime.index("this.initializeController("))
        start = method(source("Runtime"), "initializeController")
        self.assertLess(start.index("create(_Period, fromScope)"), start.index("this.manager.applyEntrySuspension(this.current)"))
        self.assertIn("fromCurrent.suspend(this.handover[i].getSymbol(), true)",
                      method(source("HandoverManager"), "applyEntrySuspension"))
        self.assertIn("this.status.clear()", method(source("Runtime"), "shutdown"))
        self.assertIn("ObjectDelete(0, this.statusName)", method(source("Status"), "clear"))
        single = source("Controller").split("class ZigZagElliotEaSingle")[1]
        self.assertIn("return fromProtectionOnly || this.frame.startTimer()", method(single, "initialize"))
        self.assertNotIn("startTimer(", source("IntradayAll"))

    def test_old_magic_and_read_only_lookup(self):
        handover = source("Handover")
        initialize = method(handover, "initialize")
        self.assertLess(initialize.index("Util::isStrategyTester()"), initialize.index("acquireFor("))
        for frame in ("M5", "M15", "H1"):
            self.assertIn(f"currentIndex != zigZagEa{frame}", initialize)
            self.assertIn(f"previous[zigZagEa{frame}].restore(ZigZagElliotEaPeriods::periodAt(zigZagEa{frame}),", initialize)
        self.assertIn("ZIGZAG_ELLIOT_CHART_SYMBOL", method(handover, "restore"))
        self.assertIn("fromConfig, true", method(handover, "restore"))
        self.assertRegex(method(handover, "restore"), r"if \(state == eaPendingError\) \{\s*return false;")
        query = method(source("PendingChecker").replace("ZigZagElliotEaPendingState findPending", "int findPending"),
                       "findPending")
        for key in ("POSITION_SYMBOL", "POSITION_MAGIC", "ORDER_SYMBOL", "ORDER_MAGIC",
                    "DATABASE_OPEN_READONLY | DATABASE_OPEN_COMMON", "EaTradeQuery::active(this.context)"):
            self.assertIn(key, query)
        self.assertNotIn("DATABASE_OPEN_CREATE", query)
        self.assertLess(query.index("DatabaseClose(handle)"), query.index("if (!success)"))

    def test_restores_only_previous_frames_and_skips_tester(self):
        config = source("Config")
        initialize = method(source("Handover"), "initialize").replace("Util::", "").replace(
            "ZigZagElliotEaPeriods::", "")
        for frame in ("M5", "M15", "H1"):
            initialize = initialize.replace(frame + "EaConfig identity;", "var identity=new Identity();")
            initialize = initialize.replace(frame + "EaDbProfile::trades()", "PERIOD_" + frame)
        initialize = initialize.replace("M5EaSettings settings;", "var settings=new Settings();")
        code = r"""
using System;
public class RestoreFrames {
    const int PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,PERIOD_CURRENT=0;
    const int zigZagEaM5=0,zigZagEaM15=1,zigZagEaH1=2,zigZagEaFrameCount=3;
    const int ACCOUNT_SERVER=0,ACCOUNT_LOGIN=1;
    string symbol;
    int _Period,locks;
    bool tester;
    class Settings {public double lotSize=1,maxInitialStopLossPips=10;}
    Settings trade=new Settings();
    class Identity {
        public bool protectionOnly;
        public bool initialize(string name,params object[] settings){return protectionOnly && name=="A";}
    }
    class Slot {
        public int frame;
        public bool restore(int period,Identity identity,int table,RestoreFrames cfg){
            frame=period;
            return period==table && identity.protectionOnly;
        }
    }
    Slot[] previous={new Slot(),new Slot(),new Slot()};
    bool isStrategyTester(){return tester;}
    string AccountInfoString(int key){return "server";}
    int AccountInfoInteger(int key){return 123;}
    string IntegerToString(int value){return value.ToString();}
    bool acquireFor(string name,string key){locks++;return key=="server|123|A";}
    int periodAt(int fromIndex){""" + method(config, "periodAt") + r"""}
    int indexOf(int fromPeriod){""" + method(config, "indexOf") + r"""}
    bool initialize(string fromSymbol,RestoreFrames fromConfig){""" + initialize + r"""}
    public static void Run(){
        foreach(int period in new int[]{5,15,16385,1}){
            var f=new RestoreFrames{_Period=period};
            if(!f.initialize("A",f) || f.locks!=1)throw new Exception("lock");
            for(int i=0;i<3;i++){
                int frame=f.periodAt(i);
                if(f.previous[i].frame!=(frame==period?0:frame))throw new Exception("restore "+frame);
            }
        }
        var test=new RestoreFrames{_Period=5,tester=true};
        if(!test.initialize("A",test) || test.locks!=0)throw new Exception("tester lock");
        foreach(var slot in test.previous)if(slot.frame!=0)throw new Exception("tester restore");
    }
}
"""
        run_csharp(code, "[RestoreFrames]::Run()")

    def test_pending_check_separates_unreadable_and_absent_trades(self):
        checker = source("PendingChecker").replace("ZigZagElliotEaPendingState findPending", "int findPending")
        query = method(checker, "findPending").replace("EaSql::", "").replace("EaTradeQuery::", "")
        code = r"""
using System;
public class PendingCheck {
    const int eaPendingError=0,eaPendingNone=1,eaPendingPosition=2,eaPendingOrder=3,eaPendingDatabase=4;
    const int POSITION_MAGIC=1,ORDER_MAGIC=2,POSITION_SYMBOL=3,ORDER_SYMBOL=4,FILE_COMMON=5;
    const int DATABASE_OPEN_READONLY=1,DATABASE_OPEN_COMMON=2,INVALID_HANDLE=-1;
    string symbol="A",context="key",database="old",table="trades",selected="A";
    ulong magic=7,selectedMagic=7;
    int positions,orders,ticket=1,handle=1,closed;
    bool exists,success;
    long rows;
    int PositionsTotal(){return positions;}
    int OrdersTotal(){return orders;}
    int PositionGetTicket(int i){return ticket;}
    int OrderGetTicket(int i){return ticket;}
    string PositionGetString(int key){return selected;}
    string OrderGetString(int key){return selected;}
    ulong PositionGetInteger(int key){return selectedMagic;}
    ulong OrderGetInteger(int key){return selectedMagic;}
    bool FileIsExist(string name,int flags){return exists;}
    int DatabaseOpen(string name,int flags){if(!exists || flags!=3)throw new Exception("open");return handle;}
    void DatabaseClose(int id){closed++;}
    string active(string key){return key;}
    bool scalar(int id,string sql,ref long count){count=rows;return success;}
    int findPending(){""" + query.replace(", count);", ", ref count);") + r"""}
    void check(int expected,int closes){
        if(findPending()!=expected || closed!=closes)throw new Exception("pending "+expected+" closes "+closes);
    }
    public static void Run(){
        var f=new PendingCheck();
        f.positions=1; f.check(eaPendingPosition,0);
        f.ticket=0; f.check(eaPendingError,0);
        f.positions=0; f.orders=1; f.check(eaPendingError,0);
        f.ticket=1; f.check(eaPendingOrder,0);
        f.positions=1; f.selected="B"; f.check(eaPendingNone,0);
        f.selected="A"; f.selectedMagic=8; f.check(eaPendingNone,0);
        f.exists=true; f.handle=-1; f.check(eaPendingError,0);
        f.handle=2; f.check(eaPendingError,1);
        f.success=true; f.rows=1; f.check(eaPendingDatabase,2);
        f.rows=0; f.check(eaPendingNone,3);
    }
}
"""
        run_csharp(code, "[PendingCheck]::Run()")

    def test_handover_retains_protection_during_db_failure_and_releases_each_symbol(self):
        previous = source("Handover")
        runtime = source("Runtime")
        code = r"""
using System;
public class HandoverFixture {
    const int REASON_CHARTCHANGE=3,eaPendingNone=1;
    class Old {
        public bool work=true, readable=false, pending=true;
        public int visits;
        public Old controller;
        public Old(){controller=this;}
        public void onTimer(){visits++;}
        public bool hasManagedWork(){return work;}
        public Old checker {get{return this;}}
        public int findPending(){if(!readable)return 0;if(pending)return 4;return eaPendingNone;}
        public bool active(){return controller!=null;}
        public void shutdown(int reason){controller=null;}
        public void maintain(){""" + method(previous, "maintain").replace(
            "NULL", "null") + r"""}
    }
    class Symbol {
        public string name;
        public Old[] previous={new Old(),new Old(),new Old()};
        public string getSymbol(){return name;}
        public void maintain(){foreach(var item in previous)item.maintain();}
        public bool active(){""" + method(previous.split("class ZigZagElliotEaHandover")[1], "active").replace("ArraySize(this.previous)", "this.previous.Length") + r"""}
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
    HandoverFixture manager {get{return this;}}
    int pendingCount(){""" + method(source("HandoverManager"), "pendingCount") + r"""}
    bool maintainNext(ref int fromIndex,ref string fromSymbol){""" + method(
            source("HandoverManager"), "maintainNext") + r"""}
    int kills;
    void EventKillTimer(){kills++;}
    void updateStatus(){}
    void onTimer(){""" + method(runtime, "onTimer").replace("NULL", "null").replace(
            "string symbol;", 'string symbol="";').replace("maintainNext(index, symbol)",
            "maintainNext(ref index, ref symbol)").replace(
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
        if(f.kills!=0)throw new Exception("current timer stopped");
        var g=new HandoverFixture();
        g.current=null;
        foreach(var symbol in g.handover)foreach(var item in symbol.previous){
            item.work=false; item.pending=false; item.readable=true;
        }
        g.handover[1].previous[1].readable=false;
        g.onTimer();
        if(g.kills!=0 || g.pending!=1)throw new Exception("protection timer stopped");
        g.handover[1].previous[1].readable=true;
        g.onTimer(); g.onTimer();
        if(g.kills!=1 || g.pending!=0)throw new Exception("protection timer not released");
    }
}
"""
        run_csharp(code, "[HandoverFixture]::Run()")

    def test_failed_startup_and_repeated_shutdown_release_only_owned_resources(self):
        manager = source("HandoverManager")
        initialize = method(manager, "initialize").replace("ArraySize(this.handover)", "this.handover.Length")
        release = method(source("ControllerFactory"), "release").replace("NULL", "null").replace(
            "delete fromController;", "fromController.disposals++;")
        shutdown = method(source("Runtime"), "shutdown")
        steps = ["EventKillTimer()", "ControllerFactory::release(this.current, fromReason)",
                 "this.manager.shutdown(fromReason)", "this.status.clear()"]
        self.assertEqual([shutdown.index(step) for step in steps], sorted(shutdown.index(step) for step in steps))
        self.assertIn("ControllerFactory::release(this.controller, fromReason)", method(source("Handover"), "shutdown"))
        expert = (ROOT / "Experts/ZigZagElliotEa.mq5").read_text(encoding="utf-8-sig")
        self.assertIn("releaseRuntime(REASON_INITFAILED)", method(expert, "OnInit"))
        code = r"""
using System;
public class Cleanup {
    const int ZIGZAG_ELLIOT_ALL_SYMBOLS=1;
    string _Symbol="chart";
    class Child {
        public int releases,disposals;
        public string name;
        public bool initialize(string symbol,int fail){name=symbol;return symbol!="s"+fail;}
        public bool active(){return true;}
        public void shutdown(int reason){if(reason!=8)throw new Exception("reason");releases++;}
    }
    Child[] handover=new Child[28];
    int count,pending;
    void error(string method,string message){}
    void info(string method,string message){}
    string nameAt(int i){return "s"+i;}
    bool initialize(int fromTarget,int fromConfig){
        int fromScope=1;
        string fromMethod="startup";
        var fromSymbols=this;
        var fromLogger=this;
""" + initialize + r"""
    }
    void shutdown(int fromReason){""" + method(manager, "shutdown") + r"""}
    static void release(ref Child fromController,int fromReason){""" + release + r"""}
    public static void Run(){
        foreach(int fail in new int[]{0,8,27,28}){
            var f=new Cleanup();
            for(int i=0;i<28;i++)f.handover[i]=new Child();
            if(f.initialize(28,fail)!=(fail==28) || f.pending!=fail)throw new Exception("startup");
            f.shutdown(8); f.shutdown(8);
            if(f.count!=0 || f.pending!=0)throw new Exception("reset");
            for(int i=0;i<28;i++){
                if(f.handover[i].releases!=(i<=fail?1:0))throw new Exception("release "+i);
            }
        }
        var owner=new Child();
        var original=owner;
        release(ref owner,8); release(ref owner,8);
        if(owner!=null || original.disposals!=1 || original.releases!=1)throw new Exception("dispose");
    }
}
"""
        run_csharp(code, "[Cleanup]::Run()")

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
