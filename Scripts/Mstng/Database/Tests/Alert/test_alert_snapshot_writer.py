"""Execute production writer branches with deterministic builder/DB substitutes.

This checks orchestration and failure boundaries, not native MT5 database I/O.
"""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class AlertSnapshotWriterTests(unittest.TestCase):
    def test_retry_only_forwards_the_registered_run_and_database(self):
        alert = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert"
        controller = (alert / "Mtf3In3AlertController.mqh").read_text(encoding="utf-8-sig")
        session = (alert / "Save/Mtf3In3AlertDatabaseSession.mqh").read_text(encoding="utf-8-sig")
        retry = method(controller, "retryPendingSnapshotIfDue")
        self.assertEqual(retry.count("this.databaseSession.retryPendingSnapshotIfDue(this.testerProgress);"), 1)
        self.assertIn("session == this.databaseSession", retry)
        self.assertLess(retry.index("session.retryPendingSnapshotIfDue("), retry.index("if (!session.hasPending())"))
        self.assertLess(retry.index("if (!session.hasPending())"), retry.index("this.yearSessions.Delete(i)"))
        self.assertEqual("".join(method(session, "retryPendingSnapshotIfDue").split()),
                         "if(this.isReady()){this.snapshotWriter.retryPendingSnapshotIfDue("
                         "this.databaseRun,this.databaseContext,fromProgress);}")
        release = method(session, "releaseDatabase")
        final_retry = "this.snapshotWriter.retryPendingSnapshotsBeforeClose(this.databaseRun, this.databaseContext);"
        self.assertEqual(release.count(final_retry), 1)
        for cleanup in ("this.snapshotWriter.reset();", "ZeroMemory(this.databaseRun);", "this.databaseContext.close();"):
            self.assertLess(release.index(final_retry), release.index(cleanup))

    def test_period_reset_snapshot_failure_and_success_notifications(self):
        source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertSnapshotWriter.mqh").read_text(encoding="utf-8-sig")
        period = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertSavePeriod.mqh").read_text(encoding="utf-8-sig")
        service = (ROOT / "Include/Mstng/Database/Service/ZigZagElliotAlertPersistenceService.mqh").read_text(encoding="utf-8-sig")
        context = (ROOT / "Include/Mstng/Database/ZigZagElliotAlertDatabaseContext.mqh").read_text(encoding="utf-8-sig")
        no_wait = syntax(method(context, "disableBusyWaitForFinalSaveBeforeClose")).replace(
            "SqliteBusyTimeout.setBusyTimeout(this.database.getHandle(), 0, this.logger)", "setBusyTimeout(this.database.getHandle(), 0)")
        timer = re.compile(r"AlertSaveTiming timing\(alertSave\w+\);")
        internal = timer.sub("", method(service, "saveSnapshotInternal"))
        conversion = syntax(internal[internal.index("JpyPipConversion conversion;"):
                                     internal.index("isSaved = JpyPipConversionDao::save")])
        conversion = conversion.replace("JpyPipConversion conversion;", "var conversion=new JpyPipConversion();")
        capacity = re.search(r"\*pendingSnapshots\[(\d+)\];", source)[1]
        period_signatures = {
            "initialize": "void initialize(long fromSaveStartTime)",
            "reset": "void reset()",
            "getEffectiveDatabaseSaveStartTime": "long getEffectiveDatabaseSaveStartTime()",
            "isDatabaseSaveTimeReached": "bool isDatabaseSaveTimeReached(long fromCurrentBarTime)",
            "markPeriodReached": "bool markPeriodReached()",
            "markFirstSave": "bool markFirstSave()",
        }
        signatures = {
            "initialize": "void initialize(MarketContext fromMarketContext,long fromSaveStartTime)",
            "reset": "void reset()",
            "isSaveAllowed": "bool isSaveAllowed(ElliotAll fromElliotAll,bool fromEnabled,bool fromReady)",
            "getEffectiveDatabaseSaveStartTime": "long getEffectiveDatabaseSaveStartTime()",
            "formatDatabaseSaveStartTime": "string formatDatabaseSaveStartTime(long fromSaveStartTime)",
            "buildSnapshot": "bool buildSnapshot(ElliotAll fromElliotAll,Judgment fromJudgment,H1RangeWarning fromWarning,ZigZagElliotAlertRunEntity fromRun,Mtf3In3AlertSnapshot fromSnapshot)",
            "persistSnapshot": "bool persistSnapshot(ZigZagElliotAlertDatabaseContext fromContext,Mtf3In3AlertSnapshot fromSnapshot)",
            "recordProgress": "void recordProgress(ZigZagElliotTesterProgress fromProgress,Mtf3In3AlertSnapshot fromSnapshot,string fromMethod)",
            "recordFirstSave": "void recordFirstSave(long fromRunId,long fromCurrentBarTime,string fromMethod)",
            "isPending": "bool isPending(Mtf3In3AlertSnapshot fromSnapshot)",
            "retainFailedSnapshot": "void retainFailedSnapshot(Mtf3In3AlertSnapshot fromSnapshot)",
            "isPendingRun": "bool isPendingRun(ZigZagElliotAlertRunEntity fromRun)",
            "retryFirstSnapshot": "bool retryFirstSnapshot(ZigZagElliotAlertDatabaseContext fromContext,ZigZagElliotTesterProgress fromProgress,string fromMethod)",
            "retryPendingSnapshotsBeforeClose": "void retryPendingSnapshotsBeforeClose(ZigZagElliotAlertRunEntity fromRun,ZigZagElliotAlertDatabaseContext fromContext)",
            "retryPendingSnapshotIfDue": "void retryPendingSnapshotIfDue(ZigZagElliotAlertRunEntity fromRun,ZigZagElliotAlertDatabaseContext fromContext,ZigZagElliotTesterProgress fromProgress)",
            "save": "void save(ElliotAll fromElliotAll,Judgment fromJudgment,H1RangeWarning fromWarning,ZigZagElliotAlertRunEntity fromRun,ZigZagElliotAlertDatabaseContext fromContext,ZigZagElliotTesterProgress fromProgress)",
        }
        period_methods = "".join("public " + signature + "{" + syntax(method(period, name)) + "}"
                                 for name, signature in period_signatures.items())
        methods = ""
        for name, signature in signatures.items():
            raw = re.sub(r"\bdelete ([^;]+);", r"\1.Dispose();", method(source, name))
            raw = timer.sub("", raw)
            body = syntax(raw).replace("__FUNCTION__", '"' + name + '"')
            body = re.sub(r"Mtf3In3AlertSnapshot\s*\*", "Mtf3In3AlertSnapshot ", body)
            body = re.sub(r"ZigZagElliotAlertPersistenceService\s*\*", "ZigZagElliotAlertPersistenceService ", body)
            methods += "public " + signature + "{" + body + "}\n"
        fixture = r'''
using System;
using System.Collections.Generic;
public class DrawWorkload {
 public static int retries,failed;
 public static void recordAlertRetry(ulong start,bool saved){retries++;if(!saved)failed++;}
}
public class MarketContext {}
public class Util {public static bool tester=true;public static bool isStrategyTester(){return tester;}}
public class Logger {
 public List<string> infos=new List<string>(),errors=new List<string>();
 public void setLevel(int value){} public void setMarketContext(MarketContext value){}
 public void info(string method,string text){infos.Add(text);} public void error(string method,string text){errors.Add(text);}
}
public class Current {public long currentOhlcBarTime=1000;}
public class ElliotAll {public bool isAnalysisSucceeded=true;public Current elliotCurrent=new Current();}
public class JpyPipConversion {public string status="UNRECORDED";public int rate;}
public class JpyPipConversionCapture {
 public static int calls;public static string status="DIRECT_BID";
 public static void capture(string symbol,JpyPipConversion conversion){
  if(symbol!="EURUSD") throw new Exception("unexpected symbol");
  conversion.rate=++calls;conversion.status=status;
 }
}
public class H1RangeWarning {public bool enabled=true;public JpyPipConversion conversion=new JpyPipConversion();}
public class Mtf3In3AlertResult {public bool isEntry=true;}
public class ZigZagElliotAlertRunEntity {public long id=7;public string runUid="RUN";}
public class Judgment {
 public string alertText="ORIGINAL",judgmentAlertText="ADOPTED";
 public ElliotAll selected=new ElliotAll();
 public int correctionTimeFrame=16388;
 public Mtf3In3AlertResult result=new Mtf3In3AlertResult();
}
public class Alert {
 public long id,runId,currentBarTime;public int isEntry;public H1RangeWarning h1RangeWarning;
 public string eventUid,marketSignalKey,symbolName="EURUSD";public Mtf3In3AlertSnapshot snapshot;
}
public class Mtf3In3AlertSnapshot {
 public static int alive; public bool disposed;
 public Mtf3In3AlertSnapshot(){alive++;alert.snapshot=this;}
 public void Dispose(){if(disposed)throw new Exception("double free");disposed=true;alive--;}
 public Alert alert=new Alert();public object timeFrames=new object(),points=new object(),correction=new object(),correctedTimeFrames=new object(),correctedPoints=new object();
}
public class Mtf3In3AlertSnapshotBuilder {
 public static int calls;public static bool succeed=true;public static Mtf3In3AlertSnapshot last;public static ElliotAll adopted;
 public static bool build(ElliotAll original,Mtf3In3AlertResult result,string uid,string source,int magic,string text,Mtf3In3AlertSnapshot snapshot,ElliotAll judgment,int frame,string judgmentText){
  if(uid!="RUN"||source!="ZIGZAG_ELLIOT"||magic!=0||text!="ORIGINAL"||frame!=16388||judgmentText!="ADOPTED")throw new Exception("builder arguments");
  calls++;last=snapshot;adopted=judgment;snapshot.alert.currentBarTime=original.elliotCurrent.currentOhlcBarTime;
  snapshot.alert.marketSignalKey="EURUSD|"+snapshot.alert.currentBarTime;snapshot.alert.eventUid=uid+"|"+snapshot.alert.marketSignalKey;
  snapshot.alert.isEntry=result.isEntry?1:0;return succeed;
 }
}
public class ZigZagElliotAlertPersistenceService {
 public bool succeed=true;public int calls;public Alert last;public JpyPipConversion lastConversion;
 public Action onWrite;
 public bool saveSnapshot(Alert alert,object frames,object points,object correction,object correctedFrames,object correctedPoints){
  calls++;last=alert;var snapshot=alert.snapshot;
  if(onWrite!=null)onWrite();
  if(snapshot.disposed||alert.id!=0)throw new Exception("freed snapshot or stale ID");
  var fromAlertEntity=alert;
''' + conversion + r'''
  lastConversion=conversion;
  if(frames!=snapshot.timeFrames||points!=snapshot.points||correction!=snapshot.correction||correctedFrames!=snapshot.correctedTimeFrames||correctedPoints!=snapshot.correctedPoints)throw new Exception("partial snapshot");
  alert.id=99;return succeed;
 }
}
public class ZigZagElliotAlertDatabaseContext {
 public ZigZagElliotAlertPersistenceService service=new ZigZagElliotAlertPersistenceService();
 public ZigZagElliotAlertPersistenceService getPersistenceService(){return service;}
 public bool ready=true,canSet=true,canRead=true;public long busyTimeout;public int changes;
 bool isReady(){return ready;}
 class Connection {public int getHandle(){return 11;}}
 Connection database=new Connection();
 bool setBusyTimeout(int handle,int wait){
  long actual=-1;
  return DatabaseExecute(handle,"PRAGMA busy_timeout = "+wait) && readBusyTimeout(handle,ref actual) && actual==wait;
 }
 bool DatabaseExecute(int handle,string sql){
  if(handle!=11||sql!="PRAGMA busy_timeout = 0")throw new Exception("unexpected timeout change");
  changes++;return canSet;
 }
 bool readBusyTimeout(int handle,ref long value){
  if(handle!=11)throw new Exception("unexpected timeout check");
  value=busyTimeout;return canRead;
 }
 public bool disableBusyWaitForFinalSaveBeforeClose(){''' + no_wait + r'''}
}
public class ZigZagElliotTesterProgress {public bool succeed=true,lastEntry;public long lastId;public int calls;public bool recordSavedAlert(long id,bool entry){calls++;lastId=id;lastEntry=entry;return succeed;}}
public class Mtf3In3AlertSavePeriod {
 long saveStartTime;bool databaseSavePeriodReached,databaseFirstSnapshotSaved;
''' + period_methods + r'''
}
public class Writer {
 Mtf3In3AlertSavePeriod savePeriod=new Mtf3In3AlertSavePeriod();public Logger logger=new Logger();
 Mtf3In3AlertSnapshot[] pendingSnapshots=new Mtf3In3AlertSnapshot[''' + capacity + r'''];
 int pendingCount,overflowCount;ulong nextRetryTick;public ulong tick;
 ulong GetTickCount64(){return tick;}
 ulong GetMicrosecondCount(){return tick*1000;}
 int ArraySize(Array items){return items.Length;}
 const int LOG_INFO=1,TIME_DATE=1,TIME_SECONDS=2;
 static string StringFormat(string format,params object[] args){
  int index=0;
  return System.Text.RegularExpressions.Regex.Replace(format,@"%(I64)?[sdu]",m=>args[index++].ToString());
 }
 static string TimeToString(long time,int flags){return time.ToString();}
''' + methods + r'''
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var writer=new Writer();var analysis=new ElliotAll();var context=new ZigZagElliotAlertDatabaseContext();
  var progress=new ZigZagElliotTesterProgress();var judgment=new Judgment();var run=new ZigZagElliotAlertRunEntity();var warning=new H1RangeWarning();var result=judgment.result;
  writer.initialize(new MarketContext(),1000);
  Check(!writer.isSaveAllowed(null,true,true),"missing analysis");
  Check(!writer.isSaveAllowed(analysis,false,true)&&!writer.isSaveAllowed(analysis,true,false),"disabled and disconnected");
  analysis.isAnalysisSucceeded=false;Check(!writer.isSaveAllowed(analysis,true,true),"failed analysis");analysis.isAnalysisSucceeded=true;
  analysis.elliotCurrent=null;Check(!writer.isSaveAllowed(analysis,true,true),"missing current");analysis.elliotCurrent=new Current();
  analysis.elliotCurrent.currentOhlcBarTime=999;Check(!writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==0,"before boundary");
  analysis.elliotCurrent.currentOhlcBarTime=1000;Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==1,"inclusive boundary logs once");
  Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==1,"repeat does not log twice");
  analysis.elliotCurrent.currentOhlcBarTime=999;Check(!writer.isSaveAllowed(analysis,true,true),"rewind closes gate");analysis.elliotCurrent.currentOhlcBarTime=1000;
  Mtf3In3AlertSnapshotBuilder.succeed=false;writer.save(analysis,judgment,warning,run,context,progress);
  Check(context.service.calls==0&&progress.calls==0&&writer.logger.errors.Count==1,"build failure never saves or counts");
  Mtf3In3AlertSnapshotBuilder.succeed=true;context.service.succeed=false;
  writer.save(analysis,judgment,new H1RangeWarning{enabled=false},run,context,progress);
  Check(context.service.calls==1&&progress.calls==0&&writer.logger.infos.Count==1,"save failure does not publish success");
  Check(JpyPipConversionCapture.calls==1&&Mtf3In3AlertSnapshot.alive==0,"tester keeps service conversion fallback without queueing");
  context.service.succeed=true;writer.save(analysis,judgment,warning,run,context,progress);
  Check(progress.calls==1&&progress.lastId==99&&progress.lastEntry&&writer.logger.infos.Count==2,"successful entry counts after assigned ID and logs first save");
  Check(context.service.lastConversion==warning.conversion&&JpyPipConversionCapture.calls==1,"enabled warning supplies the original conversion");
  Check(Mtf3In3AlertSnapshotBuilder.adopted==judgment.selected&&Mtf3In3AlertSnapshotBuilder.last.alert.runId==7&&Mtf3In3AlertSnapshotBuilder.last.alert.h1RangeWarning==warning,"adopted analysis, run and frozen warning preserved");
  result.isEntry=false;progress.succeed=false;writer.save(analysis,judgment,warning,run,context,progress);
  Check(progress.calls==2&&!progress.lastEntry&&writer.logger.errors.Count==3&&writer.logger.infos.Count==2,"counter failure is reported without undoing saved snapshot or first-save state");
  writer.reset();Check(writer.getEffectiveDatabaseSaveStartTime()==1000,"reconnection keeps configured time");
  Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==3,"reconnection logs arrival again");
  writer.save(analysis,judgment,warning,run,context,null);Check(writer.logger.infos.Count==4,"reconnection logs first save and accepts absent progress");
  context.service=null;writer.save(analysis,judgment,warning,run,context,progress);Check(progress.calls==2&&writer.logger.errors.Count==4,"missing persistence service fails without count");
  Util.tester=false;writer.initialize(new MarketContext(),2000);Check(writer.isSaveAllowed(analysis,true,true)&&writer.getEffectiveDatabaseSaveStartTime()==0&&writer.logger.infos.Count==4,"live ignores tester boundary");
  Util.tester=true;writer.initialize(new MarketContext(),0);Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==4,"unrestricted tester has no arrival log");
  Check(writer.formatDatabaseSaveStartTime(0)=="0"&&writer.formatDatabaseSaveStartTime(1000)=="1000","recorded start formatting");
  Check(Mtf3In3AlertSnapshot.alive==0,"no tester retry or allocation leak");
  CheckLiveRetries();
  // Scenario, pending snapshots, timeout changes, attempted writes, successful writes.
  CheckFinalRetry("empty",0,0,0,0);
  CheckFinalRetry("full",16,1,16,16);
  CheckFinalRetry("mixed",4,1,4,3);
  CheckFinalRetry("failure",4,1,2,0);
  CheckFinalRetry("slow",4,1,2,2);
  CheckFinalRetry("otherRun",4,0,0,0);
  CheckFinalRetry("otherId",4,0,0,0);
  CheckFinalRetry("closed",4,0,0,0);
  CheckFinalRetry("setFailed",4,1,0,0);
  CheckFinalRetry("readFailed",4,1,0,0);
  CheckFinalRetry("stillBusy",4,1,0,0);
  return "PASS";
 }
 void CheckLiveRetries(){
  Util.tester=false;
  var writer=new Writer();var context=new ZigZagElliotAlertDatabaseContext();var service=context.service;
  var progress=new ZigZagElliotTesterProgress();var analysis=new ElliotAll();var judgment=new Judgment();var run=new ZigZagElliotAlertRunEntity();
  writer.initialize(new MarketContext(),0);writer.tick=100;service.succeed=false;
  writer.save(analysis,judgment,new H1RangeWarning{enabled=false},run,context,progress);
  var first=service.last;int rate=service.lastConversion.rate;
  Check(rate>0&&Mtf3In3AlertSnapshot.alive==1&&progress.calls==0&&writer.logger.errors[0].Contains("retry scheduled"),"retain first failure");
  judgment.result.isEntry=false;
  writer.save(analysis,judgment,new H1RangeWarning(),run,context,progress);
  Check(service.calls==1&&Mtf3In3AlertSnapshot.alive==1,"duplicate retains first snapshot");
  analysis.elliotCurrent.currentOhlcBarTime=1060;JpyPipConversionCapture.status="UNAVAILABLE";
  writer.save(analysis,judgment,new H1RangeWarning{enabled=false},run,context,progress);
  var second=service.last;int captures=JpyPipConversionCapture.calls,builds=Mtf3In3AlertSnapshotBuilder.calls;
  JpyPipConversionCapture.status="DIRECT_BID";analysis.elliotCurrent.currentOhlcBarTime=2000;
  writer.tick=30099;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==2&&writer.logger.errors.Count==2,"no early retry or repeated log");
  writer.tick++;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==3&&service.last==first&&progress.calls==0&&writer.logger.errors[2].Contains("retry failed"),"failed retry retains frozen snapshot");
  service.succeed=true;writer.tick+=29999;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==3,"retry cooldown");
  writer.tick++;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==4&&service.last==second&&service.lastConversion.status=="UNAVAILABLE"&&!progress.lastEntry&&progress.calls==1,"next event saved without refreshing failed conversion");
  writer.tick++;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==5&&service.last==first&&first.currentBarTime==1000&&first.runId==7&&service.lastConversion.rate==rate,"first event and rate unchanged");
  Check(progress.calls==2&&progress.lastEntry&&writer.logger.infos.Count==2&&writer.logger.infos[0].Contains("retry succeeded"),"publish success once");
  writer.tick+=30000;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(DrawWorkload.retries==3&&DrawWorkload.failed==1,"only actual writes timed");
  Check(service.calls==5&&captures==JpyPipConversionCapture.calls&&builds==Mtf3In3AlertSnapshotBuilder.calls&&Mtf3In3AlertSnapshot.alive==0,"retry never reanalyzes or recaptures");
  service.succeed=false;
  for(int i=0;i<17;i++){
   if(i==16)writer.tick+=30000;
   analysis.elliotCurrent.currentOhlcBarTime++;
   writer.save(analysis,judgment,new H1RangeWarning(),run,context,progress);
  }
  Check(Mtf3In3AlertSnapshot.alive==16&&writer.logger.errors[writer.logger.errors.Count-1].Contains("queue full"),"bounded queue releases rejected event");
  Check(writer.logger.errors[writer.logger.errors.Count-1].Contains("eventUid=RUN|EURUSD|2017 pending=16 runId=7 overflowCount=1"),"identify discarded event");
  analysis.elliotCurrent.currentOhlcBarTime++;
  writer.save(analysis,judgment,new H1RangeWarning(),run,context,progress);
  Check(writer.logger.errors[writer.logger.errors.Count-1].Contains("eventUid=RUN|EURUSD|2018 pending=16 runId=7 overflowCount=2"),"count discarded events per run");
  int fullCalls=service.calls;
  writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==fullCalls&&context.changes==0,"no second busy wait or timeout changes after overflow");
  service.succeed=true;writer.tick+=30000;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.last.currentBarTime==2001&&Mtf3In3AlertSnapshot.alive==15,"oldest entry retained at capacity");
  int before=service.calls;run.runUid="OTHER";writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==before&&Mtf3In3AlertSnapshot.alive==0&&writer.logger.errors[writer.logger.errors.Count-1].Contains("discarded"),"new run with reused ID clears old events");
  run.runUid="RUN";context.service=null;writer.save(analysis,judgment,new H1RangeWarning(),run,context,progress);
  Check(Mtf3In3AlertSnapshot.alive==1,"missing service retains snapshot");
  writer.initialize(new MarketContext(),0);writer.reset();context.service=service;
  writer.tick+=30000;writer.retryPendingSnapshotIfDue(run,context,progress);
  Check(service.calls==before&&Mtf3In3AlertSnapshot.alive==0,"reinitialization and repeated reset leave no stale pointers");
 }
 void CheckFinalRetry(string scenario,int total,int expectedChanges,int count,int saved){
  var writer=new Writer();var context=new ZigZagElliotAlertDatabaseContext();var service=context.service;
  var run=new ZigZagElliotAlertRunEntity();var analysis=new ElliotAll();var judgment=new Judgment();
  Util.tester=false;writer.initialize(new MarketContext(),0);service.succeed=false;
  for(int i=0;i<total;i++){
   analysis.elliotCurrent.currentOhlcBarTime=1000+i;
   writer.save(analysis,judgment,new H1RangeWarning{enabled=false},run,context,null);
  }

  Check(service.calls==total&&context.changes==0,"normal writes keep original busy timeout");
  if(scenario=="otherRun"){run.runUid="OTHER";}
  if(scenario=="otherId"){run.id++;}
  context.ready=scenario!="closed";context.canSet=scenario!="setFailed";context.canRead=scenario!="readFailed";
  if(scenario=="stillBusy"){context.busyTimeout=5000;}
  var attempted=new List<long>();int captures=JpyPipConversionCapture.calls,builds=Mtf3In3AlertSnapshotBuilder.calls;
  service.onWrite=()=>{
   Check(context.changes==1,"no final write before switching to nonblocking mode");
   attempted.Add(service.last.currentBarTime);
   service.succeed=scenario!="failure"&&(scenario!="mixed"||attempted.Count!=1);
   if(scenario=="slow"){writer.tick+=50;}
  };

  writer.retryPendingSnapshotsBeforeClose(run,context);
  Check(context.changes==expectedChanges,"timeout changes: "+scenario);
  Check(attempted.Count==count&&Mtf3In3AlertSnapshot.alive==total-saved,"bounded final writes: "+scenario);
  for(int i=0;i<count;i++){Check(attempted[i]==1000+i,"each snapshot once in order");}

  if(count>0){
   Check(writer.logger.infos[writer.logger.infos.Count-1].Contains("attempts="+count+" saved="+saved+" pending="+(total-saved)),"final counts");
  }
  Check(captures==JpyPipConversionCapture.calls&&builds==Mtf3In3AlertSnapshotBuilder.calls,"reuse frozen snapshots");
  writer.reset();writer.retryPendingSnapshotsBeforeClose(run,context);writer.reset();
  Check(Mtf3In3AlertSnapshot.alive==0&&service.calls==total+count,"release once without stale retries");
 }
}
'''
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
