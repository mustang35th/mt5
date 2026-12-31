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
    directory = ROOT / "Include/Mstng/ExpertAdvisor/ZigZagElliotEa"
    if name in ("Controller", "Single", "All", "H1All"):
        directory /= "Controller"
    path = directory / f"ZigZagElliotEa{name}.mqh"
    return path.read_text(encoding="utf-8-sig")


class ZigZagElliotEaTests(unittest.TestCase):
    def test_m15_buffer_and_single_protection(self):
        directory = ROOT / "Include/MstngM15Ea"
        config = (directory / "Config/M15EaConfig.mqh").read_text(encoding="utf-8-sig")
        controller = (directory / "M15EaController.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("const double m15EaInitialStopLossBufferPips = 10.0;", config)
        self.assertIn('ZIGZAG_SL_BUFFER_PIPS=" + DoubleToString(m15EaInitialStopLossBufferPips, 1)', config)
        self.assertIn("evaluateCurrentBar(m15EaInitialStopLossBufferPips)", controller)
        self.assertIn("return m15EaInitialStopLossBufferPips;", source("Frames"))
        single = source("Single")
        code = """
public class SingleProtection {
    bool protectionOnly, blocked;
    class Frame {
        public int protections, ticks, timers;
        public void protectPrevious(){ protections++; }
        public void onTick(){ ticks++; }
        public void onTimer(){ timers++; }
    }
    Frame frame = new Frame();
    bool processProtectionIfRequired(){""" + method(single, "processProtectionIfRequired") + """}
    void onTick(){""" + method(single, "onTick") + """}
    void onTimer(){""" + method(single, "onTimer") + """}
    public static void Run(){
        for(int i=0;i<4;i++){
            var c=new SingleProtection {protectionOnly=(i&1)!=0, blocked=(i&2)!=0};
            c.onTick(); c.onTimer();
            int normal=0;
            if(i==0){normal=1;}
            if(c.frame.protections!=2-2*normal || c.frame.ticks!=normal || c.frame.timers!=normal)
                throw new System.Exception("event routing");
        }
    }
}
"""
        run_csharp(code, "[SingleProtection]::Run()")

    def test_intraday_cycle_limits_and_priority(self):
        intraday = source("IntradayAll")
        self.assertEqual(method(intraday, "collectSymbolState").count("hasScheduledHistory()"), 1)
        policy = source("CyclePolicy")
        monitor = source("IntradayMonitor")
        constants = "\n".join(line for line in policy.splitlines() if line.startswith("const "))
        code = """
using System;
public class Cycle {
    """ + constants + """
    const int PERIOD_M5=5;
    int timeFrame=5, selections;
    ulong now, cost=100, analysisCount, lastAnalysisMicros, maxAnalysisMicros;
    bool ready=true;
    string events="";
    Cycle eventTimer;
    Cycle[] controllers;
    Cycle(){eventTimer=this; controllers=new Cycle[]{this};}
    struct EaScheduledCandidate {public int symbolIndex,trailBarTime,entryBarTime;}
    ulong GetMicrosecondCount(){return now;}
    bool isNormalReady(){return ready;}
    void selectScheduledCandidate(EaScheduledCandidate candidate){selections++;}
    void processScheduledTrail(int bar){events+="T";now+=cost;}
    void processScheduledEntry(int bar,double buffer){events+="E";now+=cost;}
    double entryBuffer(){return 10.0;}
    string getSymbolName(){return "A";}
    void logSlowOperation(string symbol,string method,ulong before){}
    int cycleLimit(int fromPeriod){""" + method(policy, "cycleLimit") + """}
    bool canContinueCycle(ulong fromCycleStart){""" + method(policy, "canContinueCycle") + """}
    void recordAnalysisDuration(ulong fromStarted){""" + method(monitor, "recordAnalysisDuration") + """}
    bool executeCandidate(EaScheduledCandidate fromCandidate,string fromMethod){
""" + method(intraday, "executeCandidate").replace("Child *child", "Cycle child").replace("this.monitor.", "this.") + """}
    void processScheduledCandidate(EaScheduledCandidate fromCandidate,string fromMethod){
""" + method(intraday, "processScheduledCandidate").replace("ZigZagElliotEaCyclePolicy::", "") + """}
    void check(int trail,int entry,string expected){
        var first=new EaScheduledCandidate{symbolIndex=0,trailBarTime=trail,entryBarTime=entry};
        processScheduledCandidate(first,"test");
        if(events!=expected || analysisCount!=(ulong)expected.Length ||
           selections!=Math.Max(0,expected.Length-1) || lastAnalysisMicros!=maxAnalysisMicros ||
           (analysisCount>0 && lastAnalysisMicros!=cost))throw new Exception("cycle "+events);
    }
    public static void Run(){
        new Cycle().check(0,1,"EEEE");
        new Cycle{timeFrame=15}.check(1,1,"TT");
        new Cycle{ready=false}.check(0,1,"");
        new Cycle().check(0,0,"");
        new Cycle{cost=100000}.check(1,1,"T");
        new Cycle{cost=99999}.check(0,1,"EE");
    }
}
"""
        run_csharp(code, "[Cycle]::Run()")

    def test_intraday_monitor_categories_and_trade_count(self):
        monitor = source("IntradayMonitor")
        code = """
using System;
public class Monitor {
    int stoppedCount, preparingCount, watchingCount, historyReadyCount, activeTradeCount;
    void collect(bool fromHistoryReady,bool fromStopped,bool fromPreparing,bool fromActive,Monitor fromState){
""" + method(monitor, "collectSymbolState") + """
    }
    public static void Run(){
        var state = new Monitor();
        state.collect(false,true,true,true,state);
        state.collect(false,false,false,false,state);
        state.collect(true,false,true,true,state);
        state.collect(true,false,false,true,state);
        if(state.stoppedCount!=1 || state.preparingCount!=2 || state.watchingCount!=1 ||
            state.historyReadyCount!=2 || state.activeTradeCount!=3)throw new Exception("categories");
    }
}
"""
        run_csharp(code, "[Monitor]::Run()")

    def test_managed_work_uses_each_frames_readiness(self):
        processor = (COMMON / "EaIntradayEventProcessor.mqh").read_text(encoding="utf-8-sig")
        executor = (COMMON / "EaTradeExecutor.mqh").read_text(encoding="utf-8-sig")
        code = """
using System;
public class ManagedWork {
    bool databaseReady, executorRestored, executorInitialized, leaseLost, active, pending;
    int reads;
    ManagedWork executor {get{return this;}}
    bool hasActiveTrade(){reads++;return active;}
    bool hasUnsavedEvents(){reads++;return pending;}
    bool hasManagedWork(bool fromDatabaseReady,bool fromExecutorReady,bool fromLeaseLost){
""" + method(executor, "hasManagedWork") + """}
    bool intraday(){""" + method(processor, "hasManagedWork") + """}
    bool hourly(){""" + method(source("Frames"), "hasManagedWork") + """}
    public static void Run(){
        for(int mask=0;mask<64;mask++){
            var f=new ManagedWork{databaseReady=(mask&1)!=0,executorRestored=(mask&2)!=0,
                executorInitialized=(mask&4)!=0,leaseLost=(mask&8)!=0,active=(mask&16)!=0,pending=(mask&32)!=0};
            bool blocked=!f.databaseReady || f.leaseLost;
            bool work=blocked || f.active || f.pending;
            if(f.intraday()!=(work || !f.executorRestored) || ((blocked || !f.executorRestored) && f.reads!=0))
                throw new Exception("intraday "+mask);
            f.reads=0;
            if(f.hourly()!=(work || !f.executorInitialized) || ((blocked || !f.executorInitialized) && f.reads!=0))
                throw new Exception("hourly "+mask);
        }
    }
}
"""
        run_csharp(code, "[ManagedWork]::Run()")

    def test_period_mapping_and_input_groups(self):
        cfg = source("Periods")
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
    if(indexOf(1)!=-1 || indexOf(0)!=-1 || periodAt(-1)!=0 || periodAt(3)!=0)throw new System.Exception("unsupported");
 }
}
"""
        run_csharp(code, "[Periods]::Run()")
        expert = (ROOT / "Experts/ZigZagElliotEa.mq5").read_text(encoding="utf-8-sig")
        cfg = source("ConfigMapper")
        for field in ("lotSize", "maxInitialStopLossPips", "testerTradeStartTime"):
            self.assertIn(f"config.trade.{field} = inp", expert)
            self.assertIn(f"fromSettings.{field} = fromConfig.trade.{field};", cfg)
        for field in re.findall(r"config.m5\.(\w+) =", expert):
            self.assertIn(f"fromSettings.{field} = fromConfig.m5.{field};", cfg)
        self.assertIn("fromSettings.currencyStrengthEnabled = false", cfg)

    def test_intraday_startup_refreshes_only_previously_configured_symbols(self):
        code = """
public class IntradayStartup {
    class Child {
        public int visits;
        public bool configure(string name,int failIndex,string session,bool protection){
            return session=="parent" && !protection && name!="s"+failIndex;
        }
        public void processPersistencePreparation(){visits++;}
    }
    Child[] controllers=new Child[28];
    string sessionUid="parent",error="";
    bool registerSymbol(int i,string symbol){controllers[i]=new Child();return symbol=="s"+i;}
    bool fail(string reason){error=reason;return false;}
    bool initializeSymbol(int fromIndex,string fromSymbol,int fromConfig){
""" + method(source("IntradayAll"), "initializeSymbol") + """
    }
    public static void Run(){
        foreach(int limit in new int[]{0,8,28}){
            var f=new IntradayStartup();
            for(int i=0;i<28;i++){
                bool ok=f.initializeSymbol(i,"s"+i,limit);
                if(ok!=(i<limit))throw new System.Exception("configure");
                if(!ok)break;
            }
            for(int i=0;i<limit;i++)
                if(f.controllers[i].visits!=limit-1-i)throw new System.Exception("refresh");
            if(limit<28 && f.error!="SYMBOL_CONFIGURATION_OR_LOCK_FAILED: s"+limit)
                throw new System.Exception("failure");
        }
    }
}
"""
        run_csharp(code, "[IntradayStartup]::Run()")

    def test_validated_symbols_reused_only_for_this_startup(self):
        source_text = (COMMON / "EaSymbolRegistry.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("#define MSTNG_EA_SYMBOL_COUNT 28", source_text)
        self.assertIn("GetPointer(fromSymbols)", method(source("Runtime"), "initializeController"))
        self.assertIn("this.parent.initialize(fromConfig, fromRegistry)", source("All"))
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
        factory = source("ControllerFactory").replace("IZigZagElliotEaController *create", "int create")
        self.assertEqual(factory.count("return new "), 6)
        dispatch = method(factory, "create")
        self.assertIn("fromScope != ZIGZAG_ELLIOT_CHART_SYMBOL && fromScope != ZIGZAG_ELLIOT_ALL_SYMBOLS", dispatch)
        self.assertIn("return NULL;", dispatch)
        for frame in ("M5", "M15", "H1"):
            self.assertRegex(dispatch, rf"case zigZagEa{frame}:\s*return create{frame}\(fromScope\);")
            create = method(factory, "create" + frame)
            self.assertIn("if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS)", create)
            self.assertIn(f"new ZigZagElliotEaSingle<ZigZagElliotEa{frame}>", create)
            if frame == "H1":
                self.assertIn("new ZigZagElliotEaAll<ZigZagElliotEaH1All>", create)
            else:
                self.assertIn(f"ZigZagElliotEaIntradayAll<ZigZagElliotEa{frame}, {frame}EaOperationLogger>", create)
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
        single = source("Single")
        self.assertIn("return fromProtectionOnly || this.frame.startTimer()", method(single, "initialize"))
        self.assertNotIn("startTimer(", source("IntradayAll"))

    def test_old_magic_and_read_only_lookup(self):
        handover = source("Handover")
        initialize = method(handover, "initialize")
        self.assertLess(initialize.index("Util::isStrategyTester()"), initialize.index("this.acquireSymbolLock()"))
        self.assertLess(initialize.index("this.acquireSymbolLock()"), initialize.index("this.restorePreviousFrames("))
        select = method(handover, "restorePreviousFrames")
        self.assertIn("i != currentIndex && !this.restoreFrame(i, fromConfig)", select)
        self.assertIn("previous[fromIndex].restore(ZigZagElliotEaPeriods::periodAt(fromIndex),",
                      method(handover, "restorePrevious"))
        restore = method(source("Previous"), "restore")
        self.assertIn("ZIGZAG_ELLIOT_CHART_SYMBOL", restore)
        self.assertIn("fromConfig, true", restore)
        self.assertRegex(restore, r"if \(state == eaPendingError\) \{\s*return false;")
        checker = source("PendingChecker").replace("ZigZagElliotEaPendingState ", "int ")
        query = "".join(method(checker, name) for name in ("checkPositions", "checkOrders", "checkDatabase"))
        for key in ("POSITION_SYMBOL", "POSITION_MAGIC", "ORDER_SYMBOL", "ORDER_MAGIC",
                    "DATABASE_OPEN_READONLY | DATABASE_OPEN_COMMON", "EaTradeQuery::active(this.context)"):
            self.assertIn(key, query)
        self.assertNotIn("DATABASE_OPEN_CREATE", query)
        self.assertLess(query.index("DatabaseClose(handle)"), query.index("if (!success)"))

    def test_restores_only_previous_frames_and_skips_tester(self):
        config = source("Periods")
        handover = source("Handover")
        initialize = "bool initialize(string fromSymbol, RestoreFrames fromConfig, bool fromProtectionOnly=false){" + method(handover, "initialize") + "}"
        initialize += "bool acquireSymbolLock(){" + method(handover, "acquireSymbolLock") + "}"
        initialize += "bool restorePreviousFrames(RestoreFrames fromConfig, bool fromProtectionOnly){" + method(handover, "restorePreviousFrames") + "}"
        initialize += "bool restoreFrame(int fromIndex,RestoreFrames fromConfig){" + method(handover, "restoreFrame") + "}"
        for name in ("restoreStandard", "restorePrevious"):
            initialize += "bool " + name + "(int fromIndex,Identity fromIdentity,int fromTable,RestoreFrames fromConfig){" \
                          + method(handover, name) + "}"
        initialize = initialize.replace("Util::", "").replace("ZigZagElliotEaPeriods::", "")
        for frame in ("M5", "M15", "H1"):
            initialize = initialize.replace(frame + "EaConfig identity;", "var identity=new Identity();")
            initialize = initialize.replace(frame + "EaDbProfile::trades()", "PERIOD_" + frame)
        mapper = source("ConfigMapper")
        for name in ("initializeM5Protection", "initializeProtection"):
            initialize += "bool " + name + "(Identity fromIdentity,string fromSymbol,RestoreFrames fromConfig){" \
                          + method(mapper, name) + "}"
        initialize += "void configureM5Trade(Settings fromSettings,RestoreFrames fromConfig){" + method(mapper, "configureM5Trade") + "}"
        initialize = initialize.replace("ZigZagElliotEaConfigMapper::", "")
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
    Settings trade=new Settings{lotSize=0.25,maxInitialStopLossPips=32};
    class Identity {
        public bool protectionOnly;
        public bool initialize(string name,Settings settings){
            return initialize(name,settings.lotSize,settings.maxInitialStopLossPips);
        }
        public bool initialize(string name,double lots,double maxSl){
            return protectionOnly && name=="A" && lots==0.25 && maxSl==32;
        }
    }
    class Slot {
        public int frame;
        public bool fail;
        public bool restore(int period,Identity identity,int table,RestoreFrames cfg){
            frame=period;
            return !fail && period==table && identity.protectionOnly;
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
    """ + initialize + r"""
    public static void Run(){
        foreach(int period in new int[]{5,15,16385,1}){
            var f=new RestoreFrames{_Period=period};
            if(!f.initialize("A",f) || f.locks!=1)throw new Exception("lock");
            var old=new RestoreFrames{_Period=period};
            if(!old.initialize("A",old,true) || old.locks!=1)throw new Exception("excluded lock");
            for(int i=0;i<3;i++){
                int frame=f.periodAt(i);
                if(old.previous[i].frame!=frame)throw new Exception("missing excluded frame "+frame);
                if(f.previous[i].frame!=(frame==period?0:frame))throw new Exception("restore "+frame);
            }
        }
        var broken=new RestoreFrames{_Period=1};
        broken.previous[1].fail=true;
        if(broken.initialize("A",broken) || broken.previous[0].frame!=5 || broken.previous[2].frame!=0)
            throw new Exception("restore must stop on error");
        var test=new RestoreFrames{_Period=5,tester=true};
        if(!test.initialize("A",test) || test.locks!=0)throw new Exception("tester lock");
        foreach(var slot in test.previous)if(slot.frame!=0)throw new Exception("tester restore");
    }
}
"""
        run_csharp(code, "[RestoreFrames]::Run()")

    def test_pending_check_separates_unreadable_and_absent_trades(self):
        checker = source("PendingChecker").replace("ZigZagElliotEaPendingState ", "int ")
        query = "".join("int " + name + "(){" + method(checker, name) + "}"
                        for name in ("findPending", "checkPositions", "checkOrders", "checkDatabase"))
        query = query.replace("EaSql::", "").replace("EaTradeQuery::", "")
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
    const int ERR_FILE_NOT_EXIST=5019;
    int fileError;
    void ResetLastError(){}
    int GetLastError(){return fileError;}
    bool FileIsExist(string name,int flags){return exists;}
    int DatabaseOpen(string name,int flags){if(!exists || flags!=3)throw new Exception("open");return handle;}
    void DatabaseClose(int id){closed++;}
    string active(string key){return key;}
    bool scalar(int id,string sql,ref long count){count=rows;return success;}
    """ + query.replace(", count);", ", ref count);") + r"""
    void check(int expected,int closes){
        if(findPending()!=expected || closed!=closes)throw new Exception("pending "+expected+" closes "+closes);
    }
    public static void Run(){
        var f=new PendingCheck();
        f.positions=1; f.orders=1; f.check(eaPendingPosition,0);
        f.ticket=0; f.check(eaPendingError,0);
        f.positions=0; f.orders=1; f.check(eaPendingError,0);
        f.ticket=1; f.check(eaPendingOrder,0);
        f.positions=1; f.selected="B"; f.check(eaPendingNone,0);
        f.selected="A"; f.selectedMagic=8; f.check(eaPendingNone,0);
        f.fileError=ERR_FILE_NOT_EXIST; f.check(eaPendingNone,0);
        f.fileError=5004; f.check(eaPendingError,0);
        f.exists=true; f.handle=-1; f.check(eaPendingError,0);
        f.handle=2; f.check(eaPendingError,1);
        f.success=true; f.rows=1; f.check(eaPendingDatabase,2);
        f.rows=0; f.check(eaPendingNone,3);
    }
}
"""
        run_csharp(code, "[PendingCheck]::Run()")

    def test_pending_sources_start_only_the_original_symbol_in_protection_mode(self):
        restore = method(source("Previous"), "restore").replace("ZigZagElliotEaPendingState ", "int ").replace(
            "ZigZagElliotEaControllerFactory::", "").replace("NULL", "null")
        code = r"""
using System;
public class Protection {
    const int eaPendingError=0,eaPendingNone=1,ZIGZAG_ELLIOT_CHART_SYMBOL=0;
    int state,created;
    public string symbolName="USDJPY";
    Protection checker {get{return this;}}
    Protection controller;
    void configure(Protection identity,string table){
        if(identity!=this || table!="oldTrades")throw new Exception("context");
    }
    int findPending(){return state;}
    Protection create(int period,int scope){
        if(period!=15 || scope!=0)throw new Exception("wrong scope");
        created++;return this;
    }
    bool initialize(string symbol,Protection config,bool only){
        return symbol=="USDJPY" && config==this && only;
    }
    bool restore(int fromPeriod,Protection fromIdentity,string fromTable,Protection fromConfig){""" + restore + r"""}
    public static void Run(){
        for(int state=0;state<=4;state++){
            var f=new Protection{state=state};
            if(f.restore(15,f,"oldTrades",f)!=(state!=eaPendingError))throw new Exception("restore "+state);
            if(f.created!=(state>eaPendingNone?1:0))throw new Exception("activation "+state);
        }
    }
}
"""
        run_csharp(code, "[Protection]::Run()")

    def test_ticks_reach_only_chart_symbol_with_pending_protection(self):
        tick = method(source("HandoverManager"), "onTick")
        forward = method(source("Handover"), "onTick").replace("ArraySize(this.previous)", "this.previous.Length")
        code = """
public class TickRouting {
    class Frame {public int visits; public void onTick(){visits++;}}
    class Symbol {
        public string symbol;
        string _Symbol="B";
        public Frame[] previous={new Frame(),new Frame(),new Frame()};
        public void onTick(){""" + forward + """}
    }
    int chartIndex=1,pending;
    Symbol[] handover={new Symbol{symbol="A"},new Symbol{symbol="B"},new Symbol{symbol="C"}};
    void onTick(){""" + tick + """}
    public static void Run(){
        var f=new TickRouting();
        f.onTick();f.pending=2;f.onTick();f.pending=0;f.onTick();
        f.chartIndex=-1;f.pending=1;f.onTick();
        foreach(var symbol in f.handover)foreach(var frame in symbol.previous)
            if(frame.visits!=(symbol.symbol=="B"?1:0))throw new System.Exception("tick target");
    }
}
"""
        run_csharp(code, "[TickRouting]::Run()")

    def test_handover_retains_protection_during_db_failure_and_releases_each_symbol(self):
        previous = source("Previous")
        runtime = source("Runtime")
        code = r"""
using System;
public class HandoverFixture {
    const int REASON_CHARTCHANGE=3,eaPendingNone=1;
    class Old {
        public bool work=true, readable=false, pending=true;
        public int visits, checks;
        public Old controller;
        public Old(){controller=this;}
        public void onTimer(){visits++;}
        public bool hasManagedWork(){return work;}
        public Old checker {get{return this;}}
        public int findPending(){checks++;if(!readable)return 0;if(pending)return 4;return eaPendingNone;}
        public bool active(){return controller!=null;}
        public void shutdown(int reason){controller=null;}
        bool canFinish(){""" + method(previous, "canFinish") + r"""}
        public void maintain(){""" + method(previous, "maintain").replace(
            "NULL", "null") + r"""}
    }
    class Symbol {
        public int releases;
        public void shutdown(int reason){if(active())throw new Exception("early unlock");releases++;}
        public string name;
        public Old[] previous={new Old(),new Old(),new Old()};
        public string getSymbol(){return name;}
        public void maintain(){foreach(var item in previous)item.maintain();}
        public bool active(){""" + method(source("Handover"), "active").replace("ArraySize(this.previous)", "this.previous.Length") + r"""}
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
    int count=2,pending=2,targetCount=2,saves,chartIndex=1;
    bool saveScope(){saves++;return true;}
    HandoverFixture logger {get{return this;}}
    void error(string method,string message){throw new Exception(message);}
    bool isTarget(string fromSymbol){""" + method(source("HandoverManager"), "isTarget") + r"""}
    Selected current=new Selected();
    HandoverFixture manager {get{return this;}}
    int pendingCount(){""" + method(source("HandoverManager"), "pendingCount") + r"""}
    bool maintainNext(ref int fromIndex,ref string fromSymbol){""" + method(
            source("HandoverManager"), "maintainNext") + r"""}
    int kills;
    void EventKillTimer(){kills++;}
    void updateStatus(){}
    void onTimer(){""" + method(runtime, "onTimer").replace("NULL", "null").replace(
            "__FUNCTION__", '"onTimer"') + r"""}
    void stopProtectionTimerIfIdle(){""" + method(runtime, "stopProtectionTimerIfIdle").replace("NULL", "null") + r"""}
    void maintainHandovers(string fromMethod){""" + method(runtime, "maintainHandovers").replace("NULL", "null").replace(
            "string symbol;", 'string symbol="";').replace("maintainNext(index, symbol)",
            "maintainNext(ref index, ref symbol)").replace(
            'this.logger.info(fromMethod, "HANDOVER_COMPLETE: " + symbol);',
            'if(fromMethod!="onTimer")throw new Exception("log source");') + r"""}
    public static void Run(){
        var f=new HandoverFixture();
        var a=f.handover[0].previous;
        var b=f.handover[1].previous;
        foreach(var symbol in f.handover)foreach(var item in symbol.previous){
            item.work=false; item.pending=false; item.readable=true;
        }
        a[0].work=true; a[1].pending=true; b[0].readable=false;
        f.onTimer();
        if(a[0].checks!=0 || a[1].checks!=1 || b[0].checks!=1)throw new Exception("check order");
        if(f.pending!=2 || a[2].active() || !b[0].active())throw new Exception("early release");
        a[0].work=false; b[0].readable=true;
        f.onTimer();
        if(f.pending!=1 || f.chartIndex!=-1 || !a[1].active() || a[0].active())throw new Exception("wrong symbol");
        a[1].pending=false;
        f.onTimer(); f.onTimer();
        if(f.pending!=0 || f.current.events!=".B.A.." || a[1].visits!=3)throw new Exception("resume");
        if(f.kills!=0)throw new Exception("current timer stopped");
        var subset=new HandoverFixture{targetCount=1};
        foreach(var symbol in subset.handover)foreach(var item in symbol.previous){
            item.work=false; item.pending=false; item.readable=true;
        }
        var outside=subset.handover[1];
        outside.previous[0].readable=false;
        subset.onTimer();
        if(subset.pending!=1 || outside.releases!=0 || subset.saves!=0)throw new Exception("DB unavailable");
        outside.previous[0].readable=true;
        outside.previous[0].pending=true;
        subset.onTimer();
        if(outside.releases!=0)throw new Exception("trade still pending");
        outside.previous[0].pending=false;
        subset.onTimer(); subset.onTimer();
        if(subset.pending!=0 || outside.releases!=1 || subset.saves!=1 || subset.handover[0].releases!=0
           || subset.current.events!="A....")throw new Exception("excluded resume or lock");
        var both=new HandoverFixture{targetCount=1};
        foreach(var symbol in both.handover)foreach(var item in symbol.previous){
            item.work=false; item.pending=false; item.readable=true;
        }
        both.onTimer();both.onTimer();
        if(both.pending!=0 || both.current.events!="A.." || both.saves!=1
           || both.handover[0].releases!=0 || both.handover[1].releases!=1)
            throw new Exception("simultaneous completion");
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

    def test_scope_history_isolation_and_atomic_replace(self):
        history = source("ScopeHistory").replace("Util::isStrategyTester", "isStrategyTester").replace("EaTextUtil::", "")
        load = method(history, "load").replace("ArrayFree(fromSymbols);", "fromSymbols=new string[0];").replace(
            "StringSplit(names, '|', fromSymbols)", "(fromSymbols=names.Split('|')).Length")
        code = r"""
using System;
using System.Collections.Generic;
public class ScopeFiles {
    const int ACCOUNT_LOGIN=1, ACCOUNT_SERVER=2, ERR_FILE_NOT_EXIST=5019, FILE_READ=1, FILE_WRITE=2,
        FILE_TXT=4, FILE_UNICODE=8, FILE_REWRITE=16, INVALID_HANDLE=-1;
    Dictionary<string,string> files=new Dictionary<string,string>();
    string path,opened,server="Broker";
    int offset,login=123,chart=1;
    bool tester,shortWrite,locked;
    string AccountInfoString(int key){return server;}
    int AccountInfoInteger(int key){return login;}
    int ChartID(){return chart;}
    string IntegerToString(long value){return value.ToString();}
    string hash(string text){return text;}
    bool isStrategyTester(){return tester;}
    void FolderCreate(string folder){if(tester)throw new Exception("tester I/O");}
    bool FileIsExist(string file){return files.ContainsKey(file);}
    void ResetLastError(){}
    int GetLastError(){return 0;}
    int FileOpen(string file,int flags){
        if(tester)throw new Exception("tester I/O");
        opened=file;offset=0;
        if((flags&FILE_WRITE)!=0)files[file]="";
        return files.ContainsKey(file)?1:INVALID_HANDLE;
    }
    void FileClose(int handle){}
    void FileFlush(int handle){}
    int FileTell(int handle){return offset;}
    int FileSize(int handle){return files[opened].Length;}
    uint FileWriteString(int handle,string data){
        files[opened]=shortWrite?data.Substring(0,data.Length-1):data;
        return (uint)files[opened].Length;
    }
    string FileReadString(int handle){
        string data=files[opened];
        int end=data.IndexOf("\r\n",offset);
        int start=offset;
        offset=end<0?data.Length:end+2;
        return data.Substring(start,(end<0?offset:end)-start);
    }
    bool FileMove(string file,int location,string dest,int flags){
        if(locked)return false;
        files[dest]=files[file];files.Remove(file);return true;
    }
    void FileDelete(string file){files.Remove(file);}
    string signature(string fromNames){""" + method(history, "signature") + r"""}
    bool load(out string[] fromSymbols){""" + load + r"""}
    string readNames(string fromPath){""" + method(history, "readNames") + r"""}
    bool save(string fromNames){""" + method(history, "save") + r"""}
    void expect(string expected){
        string[] names;
        if(!load(out names) || String.Join("|",names)!=expected)throw new Exception("load "+expected);
    }
    public static void Run(){
        var f=new ScopeFiles();
        f.expect("");
        if(!f.save("USDJPY|EURUSD"))throw new Exception("first save");
        f.login++; f.expect(""); f.login--;
        f.server="Other"; f.expect(""); f.server="Broker";
        f.chart++; f.expect(""); f.chart--;
        f.expect("USDJPY|EURUSD");
        f.shortWrite=true;
        if(f.save("AUDJPY"))throw new Exception("short write");
        f.shortWrite=false; f.locked=true;
        if(f.save("AUDJPY") || f.files.Count!=1)throw new Exception("replace failure");
        f.expect("USDJPY|EURUSD");
        f.locked=false;
        if(!f.save("EURUSD"))throw new Exception("replace");
        f.expect("EURUSD");
        f.files[f.path]+="X";
        string[] invalid;
        if(f.load(out invalid))throw new Exception("corrupt history");
        f.tester=true; f.expect("");
        if(!f.save("GBPJPY") || f.files.Count!=1)throw new Exception("tester save");
    }
}
"""
        run_csharp(code, "[ScopeFiles]::Run()")

    def test_failed_startup_and_repeated_shutdown_release_only_owned_resources(self):
        manager = source("HandoverManager")
        initialize = method(manager, "initialize").replace("string previous[];", "string[] previous;").replace(
            "load(previous)", "load(out previous)").replace("ArraySize(previous)", "previous.Length")
        excluded = method(manager, "restoreExcluded").replace("ArraySize(fromPrevious)", "fromPrevious.Length")
        release = method(source("ControllerFactory"), "release").replace("NULL", "null").replace(
            "delete fromController;", "fromController.disposals++;")
        shutdown = method(source("Runtime"), "shutdown")
        steps = ["EventKillTimer()", "ControllerFactory::release(this.current, fromReason)",
                 "this.manager.shutdown(fromReason)", "this.status.clear()"]
        self.assertEqual([shutdown.index(step) for step in steps], sorted(shutdown.index(step) for step in steps))
        self.assertIn("ControllerFactory::release(this.controller, fromReason)", method(source("Previous"), "shutdown"))
        expert = (ROOT / "Experts/ZigZagElliotEa.mq5").read_text(encoding="utf-8-sig")
        self.assertIn("releaseRuntime(REASON_INITFAILED)", method(expert, "OnInit"))
        code = r"""
using System;
public class Cleanup {
    const int ZIGZAG_ELLIOT_ALL_SYMBOLS=1,MSTNG_EA_SYMBOL_COUNT=28,REASON_CHARTCHANGE=3;
    string _Symbol="chart",saved="";
    bool readable=true;
    Cleanup history {get{return this;}}
    bool load(out string[] names){names=saved==""?new string[0]:saved.Split('|');return readable;}
    bool save(string names){saved=names;return true;}
    int ArrayResize(Child[] old,int capacity){
        handover=new Child[capacity];
        for(int i=0;i<capacity;i++)handover[i]=new Child();
        return capacity;
    }
    class Child {
        public int releases,disposals;
        public string name;
        public bool outside,held;
        public string getSymbol(){return name;}
        public bool initialize(string symbol,int fail,bool only=false){
            if(held)throw new Exception("lock reuse");
            held=true; name=symbol; outside=only;
            return symbol!="s"+fail;
        }
        public bool active(){return held && name!="flat";}
        public void shutdown(int reason){if(!held)throw new Exception("double release");held=false;releases++;}
    }
    Child[] handover=new Child[28];
    int count,pending,targetCount,chartIndex=-1;
    string suspended="";
    void suspend(string symbol,bool state){if(!state)throw new Exception();suspended+=symbol+"|";}
    void applyEntrySuspension(Cleanup fromCurrent){""" + method(manager, "applyEntrySuspension") + r"""}
    bool isTarget(string fromSymbol){""" + method(manager, "isTarget") + r"""}
    bool saveScope(){""" + method(manager, "saveScope") + r"""}
    bool registerHandover(string fromSymbol,bool fromProtectionOnly,int fromConfig,Cleanup fromLogger,string fromMethod){
        """ + method(manager, "registerHandover") + r"""
    }
    bool restoreExcluded(string[] fromPrevious,int fromConfig,Cleanup fromLogger,string fromMethod){""" + excluded + r"""}
    void error(string method,string message){}
    void info(string method,string message){}
    string nameAt(int i){return "s"+i;}
    bool initialize(int fromTarget,int fromConfig){
        int fromScope=fromTarget==1?0:1;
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
            if(f.initialize(28,fail)!=(fail==28) || f.pending!=fail)throw new Exception("startup");
            f.shutdown(8); f.shutdown(8);
            if(f.count!=0 || f.pending!=0 || f.chartIndex!=-1)throw new Exception("reset");
            for(int i=0;i<28;i++){
                if(f.handover[i].releases!=(i<=fail?1:0))throw new Exception("release "+i);
            }
        }
        var ticks=new Cleanup{_Symbol="s23"};
        if(!ticks.initialize(28,99) || ticks.chartIndex!=23)throw new Exception("chart routing");
        ticks.shutdown(3);
        if(ticks.chartIndex!=-1)throw new Exception("stale routing");
        ticks._Symbol="flat";
        if(!ticks.initialize(1,99) || ticks.chartIndex!=-1 || !ticks.handover[0].held)
            throw new Exception("inactive target");
        ticks.shutdown(3);
        ticks._Symbol="outside";
        ticks.saved="flat|outside";
        if(!ticks.initialize(28,99) || ticks.chartIndex!=28)throw new Exception("protected routing");
        ticks.shutdown(3);
        var scope=new Cleanup{_Symbol="s0"};
        if(!scope.initialize(28,99) || !scope.saveScope())throw new Exception("start all");
        scope.shutdown(3);
        if(!scope.initialize(1,99) || scope.targetCount!=1 || scope.count!=28 || scope.pending!=28)
            throw new Exception("all to chart");
        scope.applyEntrySuspension(scope);
        if(scope.suspended!="s0|")throw new Exception("entry scope");
        for(int i=0;i<28;i++)if(scope.handover[i].outside!=(i!=0))throw new Exception("scope "+i);
        if(!scope.saveScope())throw new Exception("persist protected");
        scope.shutdown(3);
        if(!scope.initialize(28,99) || scope.pending!=28 || scope.count!=28)throw new Exception("rejoin");
        foreach(var child in scope.handover)if(child.held && child.outside)throw new Exception("duplicate");

        var moved=new Cleanup{_Symbol="USDJPY"};
        if(!moved.initialize(1,99) || !moved.saveScope())throw new Exception("start single");
        moved.shutdown(3);
        moved._Symbol="EURUSD";
        if(!moved.initialize(1,99) || !moved.saveScope() || moved.saved!="EURUSD|USDJPY"
            || !moved.handover[1].outside)throw new Exception("change symbol");
        moved.shutdown(3);
        moved._Symbol="GBPJPY";
        if(!moved.initialize(1,99) || !moved.saveScope() || moved.saved!="GBPJPY|EURUSD|USDJPY")
            throw new Exception("preserve earlier protection");
        moved.shutdown(3);
        moved.saved="flat|s1|s2";
        if(moved.initialize(1,2) || moved.count!=3 || moved.handover[1].releases!=1)
            throw new Exception("restore failure");
        moved.shutdown(8); moved.shutdown(8);
        foreach(var child in moved.handover)if(child.held)throw new Exception("leaked lock");
        if(moved.saved!="flat|s1|s2")throw new Exception("history overwritten");
        moved.readable=false;
        if(moved.initialize(1,99) || moved.count!=0)throw new Exception("unreadable history");
        var owner=new Child{held=true};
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
