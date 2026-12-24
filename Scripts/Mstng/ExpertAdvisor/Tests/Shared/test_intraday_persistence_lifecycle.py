"""Exercise M5/M15 persistence control flow using simulated clocks, DB and execution."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_ea_runtime import ROOT, method, run_csharp, runtime


class IntradayPersistenceTests(unittest.TestCase):
    def test_recovery_origin_and_shutdown_order(self):
        for period in ("M5", "M15"):
            with self.subTest(period=period):
                path = ROOT / "Include" / f"Mstng{period}Ea" / f"{period}EaController.mqh"
                controller = path.read_text(encoding="utf-8-sig")
                shared = runtime("IntradayEventProcessor")
                init = method(controller, "initialize")
                self.assertLess(init.index("this.beginInitialization()"), init.index("this.config.initialize("))
                self.assertLess(init.index("this.strategy.initialize("), init.index("this.prepareRun()"))
                prepare = method(shared, "prepareRun")
                self.assertIn("if (this.timeFrame == PERIOD_M15)", prepare)
                init = init.replace("this.prepareRun()", prepare)
                self.assertIn("this.startPersistence(" + ("this.deferredWarmup" if period == "M5" else "false") + ")", init)
                init += method(shared, "startPersistence")
                origin = "this.recoveryStartedAt = TimeLocal();"
                if period == "M5":
                    self.assertLess(init.index("if (this.deferredWarmup)"), init.rindex(origin))
                    self.assertIn("!fromDeferred && !this.connectAndRestore()", init)
                    activation = method(controller, "continueDeferredWarmup")
                    order = ["this.deferredWarmup = false;", origin, "this.run.startedAt = this.recoveryStartedAt;",
                             "this.nextMaintenanceTick = 0;"]
                    positions = [activation.index(step) for step in order]
                    self.assertEqual(positions, sorted(positions))
                else:
                    self.assertLess(init.index("this.instanceLock.acquire("), init.index(origin))
                    self.assertLess(init.index(origin), init.index("EaRunMapper::initialize("))
                self.assertLess(init.rindex(origin), init.index("this.connectAndRestore()"))
                shutdown = method(controller, "shutdown")
                shutdown = shutdown.replace("this.stopRun(fromReason);", method(shared, "stopRun"))
                shutdown = shutdown.replace("this.releaseRun();", method(shared, "releaseRun"))
                order = ["this.eventTimer.reset()", "if (this.started)", "this.finishPersistence(fromReason)",
                         "this.started = false", "this.closePersistence()", "this.strategy.destroy()",
                         "this.instanceLock.release()"]
                positions = [shutdown.index(step) for step in order]
                self.assertEqual(positions, sorted(positions))
                self.assertRegex(shutdown, r'if \(this.timeFrame == PERIOD_M5\) \{\s*message \+= " runId="')

    def test_run_initialization_and_cleanup(self):
        shared = runtime("IntradayEventProcessor")
        source = """
using System;
public class RunFixture {
    const int PERIOD_M15=15;
    bool initializationAttempted,started,locked;
    int timeFrame,recoveryStartedAt,nextEntryTick;
    string sessionUid="",parentSessionUid="group";
    string controllerName="ea",lockScope="scope",symbolName="USDJPY",events="";
    string configHash=new string('a',64),analysisInputHash=new string('b',64);
    RunFixture instanceLock,config,logger,strategy,run,trailController;
    RunFixture() { instanceLock=config=logger=strategy=run=trailController=this; }
    bool acquire(string scope) { events+="lock "; return !locked; }
    void release() { events+="release "; }
    void error(string caller,string code) { events+=code+" "; }
    void destroy() { events+="destroy "; }
    int TimeLocal() { return 71; }
    int GetTickCount64() { return 33; }
    int StringLen(string value) { return value.Length; }
    static string getProgramVersion() { return "version"; }
    static string getStrategyVersion() { return "strategy"; }
    static void initialize(RunFixture row,RunFixture cfg,string v,string s) { row.events+="map "; }
    void initialize(string symbol,int period) { events+="trail "; }
    bool beginInitialization() { """ + method(shared, "beginInitialization") + """ }
    bool prepareRun() { """ + method(shared, "prepareRun").replace(
            "ConfigType::", "").replace("EaRunMapper::", "") + """ }
    public static void Execute() {
        foreach(int period in new int[]{5,15}) {
            for(int i=0;i<4;i++) {
                var f=new RunFixture();
                f.timeFrame=period;
                if(!f.beginInitialization() || f.beginInitialization()) throw new Exception("reentry");
                f.locked=i==0;
                if(i==1) f.configHash="";
                if(i==2) f.analysisInputHash="";
                if(f.prepareRun()!=(i==3) || f.started!=(i==3)) throw new Exception("startup");
                string expected=i==0?"lock INSTANCE_ALREADY_LOCKED destroy ":
                    i==3?"lock map trail ":"lock map CONFIG_HASH_UNAVAILABLE destroy release ";
                if(f.events!=expected) throw new Exception(f.events);
                if(f.recoveryStartedAt!=(period==15 && i!=0?71:0)) throw new Exception("origin");
                if(f.sessionUid!=(i==0?"":"group")) throw new Exception("parent session");
                if(f.nextEntryTick!=(i==3?1033:0)) throw new Exception("schedule");
            }
        }
    }
}
"""
        run_csharp(source, "[RunFixture]::Execute()")

    def test_retries_lease_loss_and_audit_drain(self):
        lifecycle = runtime("PersistenceLifecycle") + runtime("RunSession")
        source = r"""
using System;
public class Fixture {
    const int REASON_INITFAILED=8, PERIOD_H1=16385;
    bool databaseReady,executorInitialized,executorRestored,auditStateLost,leaseLost;
    long recoveryStartedAt,clock;
    ulong ticks,nextMaintenanceTick;
    int timeFrame;
    string controllerName,events="",lastLog="";
    int[] decisionQueue=new int[0];
    bool canOpen=true,owned=true,canRestore=true,canHeartbeat=true,pendingAudit,failFirstFlush;
    int opens,starts,beats,flushes;
    long authority;
    string status,errorText;
    class Run { public long id=0,heartbeatAt=0,leaseExpiresAt=0; public string runUid="uid"; }
    class Config {
        public string symbolName="USDJPY",contextKey="ctx",databaseFileName="test";
        public int magicNumber=1; public double pipSize=0.01,tickSize=0.001;
    }
    Run run=new Run();
    Config config=new Config();
    Fixture persistence,executor,entryController,instanceLock,logger,tradePolicy;
    class EaTradeProfile {}
    static class PolicyType {public static void profile(EaTradeProfile profile){}}
    static class TimeUtil {public static string convertTimeFrameToString(int frame){return "M"+frame;}}
    public Fixture(){
        persistence=executor=entryController=instanceLock=logger=tradePolicy=this;
        initializePersistenceState(5);recoveryStartedAt=clock=100;
    }
    long TimeLocal(){return clock;}
    ulong milliseconds(){return ticks;}
    int ArraySize(int[] queue){return queue.Length;}
    object GetPointer(object value){return value;}
    bool isHeld(){return true;}
    void error(string name,string text){lastLog=name+" "+text;}
    string getLastError(){return owned?"TEMPORARY":"LEASE_NOT_OWNED";}
    bool preparing;
    bool open(string name,bool first){opens++;Check(first==(run.id==0 && !preparing),"schema mode");return canOpen;}
    bool acquireRun(Run value){value.id=1;value.heartbeatAt=clock;value.leaseExpiresAt=clock+60;return true;}
    bool hasLease(long id,long now){return owned;}
    bool heartbeat(Run value,long now){beats++;value.heartbeatAt=now;return canHeartbeat;}
    bool restore(Fixture db,Config c,int period,bool lost){Check(period==5,"period");return true;}
    bool initialize(params object[] args){starts++;return true;}
    void setRequireCurrentQuote(bool enabled){Check(enabled,"current quote");}
    bool loadCrossBlockedBar(string context,ref long bar){bar=97;return true;}
    bool restoreFromDatabase(){return canRestore;}
    void setBlockedEntryBar(long bar){Check(bar==97,"blocked bar");}
    void setManagementAuthority(bool held,long expires){authority=expires;if(!held)events+="off ";}
    void flushPending(int[] fromQueue,long fromRunId,Fixture fromPersistence,ref bool fromDatabaseReady,
                      bool fromLeaseLost,Fixture fromLogger,string fromCaller){
""" + method(runtime("DecisionQueue"), "flushPending") + r"""}
    bool flush(int[] queue,long id,Fixture db){events+="decisions ";return queue.Length==0;}
    bool flushPendingEvents(){events+="events ";flushes++;return !(failFirstFlush && flushes==1);}
    void reconcile(){events+="reconcile ";}
    bool hasPendingDealAudit(){return pendingAudit;}
    bool finishRun(long id,string state,string reason){events+="finish ";status=state;errorText=reason;return true;}
    void close(){events+="close ";}
    static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
"""
        source += """
    class EaShutdownAudit {
        public string status,errorText;
        public bool shouldLog;
        public void evaluate(Fixture fromExecutor,bool fromInitialized,bool fromAuditLost,int fromReason,int fromTimeFrame){
""" + method(runtime("ShutdownAudit"), "evaluate") + """
        }
    }
"""
        for signature in (
            "bool openRun(string fromFileName,long fromStartedAt,bool fromPreparation,string fromCaller)",
            "void maintainLease(int fromHeartbeatSeconds,bool fromPreparation,string fromCaller,string fromExpiredMessage)",
            "bool beginMaintenance(ulong fromIntervalMilliseconds)",
            "void maintainStorage(Fixture fromExecutor,ref bool fromInitialized,bool fromCanFlush)",
            "void finishRunAudit(Fixture fromExecutor,bool fromInitialized,bool fromAuditLost,int fromReason,int fromTimeFrame,string fromCaller)",
            "void initializePersistenceState(int fromPeriod)", "bool connectAndRestore()", "bool restoreExecutor()",
            "void maintainPersistence()", "void updateManagementAuthority()", "void flushDecisions()",
            "void finishPersistence(int fromReason)", "void closePersistence()",
        ):
            name = signature.split("(")[0].split()[1]
            code = method(lifecycle, name).replace("datetime", "long").replace("EaClock::", "")
            code = code.replace("maintainStorage(this.executor, this.executorInitialized,",
                                "maintainStorage(this.executor, ref this.executorInitialized,")
            code = code.replace("EaDecisionQueue::", "").replace("::", ".")
            code = code.replace("this.databaseReady, this.leaseLost, this.logger", "ref this.databaseReady, this.leaseLost, this.logger")
            code = code.replace("EaShutdownAudit audit;", "var audit=new EaShutdownAudit();")
            code = code.replace("EaTradeProfile profile;", "var profile=new EaTradeProfile();")
            code = code.replace("this.config.contextKey, blockedBar)", "this.config.contextKey, ref blockedBar)")
            source += signature + "{" + code + "}\n"
        source += r"""
    public static void Execute(){
        var f=new Fixture();
        f.canOpen=false;f.clock=159;f.maintainPersistence();
        Check(f.opens==1 && !f.leaseLost,"59 seconds");
        f.clock=160;f.canOpen=true;f.ticks=5000;f.maintainPersistence();
        Check(f.opens==1 && f.leaseLost && !f.connectAndRestore(),"deadline or permanent loss");
        Check(f.lastLog=="M5EaController.connectAndRestore INITIAL_DB_RECOVERY_DEADLINE_EXPIRED","deadline log");

        f=new Fixture();f.preparing=true;
        Check(f.openRun("test",100,true,"H1") && !f.databaseReady,"H1 preparation without schema creation");
        f.clock=129;f.maintainLease(30,true,"H1","expired");
        Check(f.beats==0 && f.beginMaintenance(30000),"fast warmup starts");
        f.clock=130;f.ticks=29999;f.maintainLease(30,true,"H1","expired");
        Check(f.beats==1 && !f.databaseReady && !f.beginMaintenance(30000),"preparation heartbeat");
        f.ticks=30000;Check(f.beginMaintenance(30000),"fast warmup interval");
        f.clock=160;f.maintainLease(30,true,"H1","expired");
        Check(f.leaseLost && f.beats==1 && f.lastLog=="H1 expired","H1 expiration");

        f=new Fixture();f.maintainStorage(f,ref f.executorInitialized,false);
        Check(f.databaseReady && !f.events.Contains("decisions "),"preparation skips pending writes");
        f=new Fixture();f.canRestore=false;f.maintainPersistence();
        Check(f.executorInitialized && !f.executorRestored && !f.databaseReady,"partial restoration");
        f.canRestore=true;f.ticks=4999;f.maintainPersistence();
        Check(f.opens==1 && !f.databaseReady,"early retry");
        f.ticks=5000;f.maintainPersistence();
        Check(f.opens==2 && f.starts==1 && f.executorRestored && f.databaseReady && f.authority==160,"retry");
        f.clock=109;f.maintainPersistence();Check(f.beats==0,"early heartbeat");
        f.clock=110;f.canHeartbeat=false;f.maintainPersistence();
        Check(f.beats==1 && !f.databaseReady && !f.leaseLost,"transient heartbeat");
        f.ticks=10000;f.maintainPersistence();
        Check(f.databaseReady && f.starts==1 && f.opens==3,"reconnected");
        f.clock=120;f.owned=false;f.maintainPersistence();
        Check(f.leaseLost && f.authority==0 && !f.databaseReady,"revoked");
        f.owned=true;f.ticks=15000;f.maintainPersistence();
        Check(f.opens==3 && f.authority==0,"no reacquisition");
        f=new Fixture();Check(f.connectAndRestore(),"initial");
        f.clock=160;f.maintainPersistence();
        Check(f.leaseLost && f.authority==0 && f.beats==0,"expired before heartbeat");

        f=new Fixture();
        var audit=new EaShutdownAudit();
        audit.evaluate(f,false,false,REASON_INITFAILED,PERIOD_H1);
        Check(f.events=="" && !audit.shouldLog && audit.errorText=="INITIALIZATION_FAILED","H1 init failure");
        f.pendingAudit=true;
        audit.evaluate(f,true,false,REASON_INITFAILED,PERIOD_H1);
        Check(f.events=="events reconcile events " && audit.shouldLog
              && audit.errorText.StartsWith("DEAL_AUDIT_PENDING: 約定明細"),"H1 pending takes precedence");
        audit.evaluate(f,true,true,REASON_INITFAILED,PERIOD_H1);
        Check(audit.errorText.StartsWith("AUDIT_STATE_LOST"),"unsaved decisions take precedence");
        audit.evaluate(f,false,false,0,PERIOD_H1);
        Check(audit.status=="STOPPED" && !audit.shouldLog && audit.errorText=="","clean shutdown");
        for(int i=0;i<5;i++){
            f=new Fixture();Check(f.connectAndRestore(),"connect for shutdown");
            f.events="";f.flushes=0;f.failFirstFlush=i==1;f.pendingAudit=i==2;
            if(i==3)f.decisionQueue=new int[1];
            f.finishPersistence(i==4?REASON_INITFAILED:0);f.closePersistence();
            Check(f.events=="decisions events reconcile events off finish close ","shutdown order");
            Check(!f.databaseReady && f.authority==0 && f.status==(i==0?"STOPPED":"FAILED"),"shutdown status");
            if(i==1 || i==3)Check(f.errorText.StartsWith("AUDIT_STATE_LOST"),"audit loss");
            if(i==2)Check(f.errorText.StartsWith("DEAL_AUDIT_PENDING"),"pending audit");
            if(i==4)Check(f.errorText=="INITIALIZATION_FAILED","init failure");
        }
    }
}
"""
        run_csharp(source, "[Fixture]::Execute()")


if __name__ == "__main__":
    unittest.main()
