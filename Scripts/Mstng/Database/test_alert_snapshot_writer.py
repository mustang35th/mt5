"""Execute production writer branches with deterministic builder/DB substitutes.

This checks orchestration and failure boundaries, not native MT5 database I/O.
"""
import re
import unittest

from test_elliot_panel import syntax
from test_m5_observation_history_reader import ROOT, method, run_csharp


class AlertSnapshotWriterTests(unittest.TestCase):
    def test_period_reset_snapshot_failure_and_success_notifications(self):
        source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Mtf3In3AlertSnapshotWriter.mqh").read_text(encoding="utf-8-sig")
        period = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Mtf3In3AlertSavePeriod.mqh").read_text(encoding="utf-8-sig")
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
            "buildSnapshot": "bool buildSnapshot(ElliotAll fromElliotAll,Mtf3In3AlertResult fromResult,ExpertAdvisorMTF_3in3 fromExpertAdvisor,H1RangeWarning fromWarning,ZigZagElliotAlertRunEntity fromRun,Mtf3In3AlertSnapshot fromSnapshot)",
            "persistSnapshot": "bool persistSnapshot(ZigZagElliotAlertDatabaseContext fromContext,Mtf3In3AlertSnapshot fromSnapshot)",
            "recordProgress": "void recordProgress(ZigZagElliotTesterProgress fromProgress,Mtf3In3AlertSnapshot fromSnapshot,string fromMethod)",
            "recordFirstSave": "void recordFirstSave(long fromRunId,long fromCurrentBarTime,string fromMethod)",
            "save": "void save(ElliotAll fromElliotAll,Mtf3In3AlertResult fromResult,ExpertAdvisorMTF_3in3 fromExpertAdvisor,H1RangeWarning fromWarning,ZigZagElliotAlertRunEntity fromRun,ZigZagElliotAlertDatabaseContext fromContext,ZigZagElliotTesterProgress fromProgress)",
        }
        period_methods = "".join("public " + signature + "{" + syntax(method(period, name)) + "}"
                                 for name, signature in period_signatures.items())
        methods = ""
        for name, signature in signatures.items():
            body = syntax(method(source, name)).replace("__FUNCTION__", '"' + name + '"')
            body = body.replace("Mtf3In3AlertSnapshot snapshot;", "Mtf3In3AlertSnapshot snapshot=new Mtf3In3AlertSnapshot();")
            body = re.sub(r"ZigZagElliotAlertPersistenceService\s*\*", "ZigZagElliotAlertPersistenceService ", body)
            methods += "public " + signature + "{" + body + "}\n"
        fixture = r'''
using System;
using System.Collections.Generic;
public class MarketContext {}
public class Util {public static bool tester=true;public static bool isStrategyTester(){return tester;}}
public class Logger {
 public List<string> infos=new List<string>(),errors=new List<string>();
 public void setLevel(int value){} public void setMarketContext(MarketContext value){}
 public void info(string method,string text){infos.Add(text);} public void error(string method,string text){errors.Add(text);}
}
public class Current {public long currentOhlcBarTime=1000;}
public class ElliotAll {public bool isAnalysisSucceeded=true;public Current elliotCurrent=new Current();}
public class H1RangeWarning {public string status="WARN";}
public class Mtf3In3AlertResult {public bool isEntry=true;}
public class ZigZagElliotAlertRunEntity {public long id=7;public string runUid="RUN";}
public class ExpertAdvisorMTF_3in3 {
 public string alertText="ORIGINAL";public ElliotAll adopted=new ElliotAll();
 public ElliotAll getJudgmentElliotAll(){return adopted;}
 public int getCorrectionTimeFrame(){return 16388;}public string getJudgmentAlertText(){return "ADOPTED";}
}
public class Alert {public long id,runId,currentBarTime;public int isEntry;public H1RangeWarning h1RangeWarning;}
public class Mtf3In3AlertSnapshot {
 public Alert alert=new Alert();public object timeFrames=new object(),points=new object(),correction=new object(),correctedTimeFrames=new object(),correctedPoints=new object();
}
public class Mtf3In3AlertSnapshotBuilder {
 public static bool succeed=true;public static Mtf3In3AlertSnapshot last;public static ElliotAll adopted;
 public static bool build(ElliotAll original,Mtf3In3AlertResult result,string uid,string source,int magic,string text,Mtf3In3AlertSnapshot snapshot,ElliotAll judgment,int frame,string judgmentText){
  if(uid!="RUN"||source!="ZIGZAG_ELLIOT"||magic!=0||text!="ORIGINAL"||frame!=16388||judgmentText!="ADOPTED")throw new Exception("builder arguments");
  last=snapshot;adopted=judgment;snapshot.alert.currentBarTime=original.elliotCurrent.currentOhlcBarTime;snapshot.alert.isEntry=result.isEntry?1:0;return succeed;
 }
}
public class ZigZagElliotAlertPersistenceService {
 public bool succeed=true;public int calls;
 public bool saveSnapshot(Alert alert,object frames,object points,object correction,object correctedFrames,object correctedPoints){
  calls++;var snapshot=Mtf3In3AlertSnapshotBuilder.last;
  if(frames!=snapshot.timeFrames||points!=snapshot.points||correction!=snapshot.correction||correctedFrames!=snapshot.correctedTimeFrames||correctedPoints!=snapshot.correctedPoints)throw new Exception("partial snapshot");
  alert.id=99;return succeed;
 }
}
public class ZigZagElliotAlertDatabaseContext {public ZigZagElliotAlertPersistenceService service=new ZigZagElliotAlertPersistenceService();public ZigZagElliotAlertPersistenceService getPersistenceService(){return service;}}
public class ZigZagElliotTesterProgress {public bool succeed=true,lastEntry;public long lastId;public int calls;public bool recordSavedAlert(long id,bool entry){calls++;lastId=id;lastEntry=entry;return succeed;}}
public class Mtf3In3AlertSavePeriod {
 long saveStartTime;bool databaseSavePeriodReached,databaseFirstSnapshotSaved;
''' + period_methods + r'''
}
public class Writer {
 Mtf3In3AlertSavePeriod savePeriod=new Mtf3In3AlertSavePeriod();public Logger logger=new Logger();
 const int LOG_INFO=1,TIME_DATE=1,TIME_SECONDS=2;
 static string StringFormat(string format,params object[] args){return format;}
 static string TimeToString(long time,int flags){return time.ToString();}
''' + methods + r'''
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var writer=new Writer();var analysis=new ElliotAll();var context=new ZigZagElliotAlertDatabaseContext();
  var progress=new ZigZagElliotTesterProgress();var expert=new ExpertAdvisorMTF_3in3();var run=new ZigZagElliotAlertRunEntity();var warning=new H1RangeWarning();var result=new Mtf3In3AlertResult();
  writer.initialize(new MarketContext(),1000);
  Check(!writer.isSaveAllowed(null,true,true),"missing analysis");
  Check(!writer.isSaveAllowed(analysis,false,true)&&!writer.isSaveAllowed(analysis,true,false),"disabled and disconnected");
  analysis.isAnalysisSucceeded=false;Check(!writer.isSaveAllowed(analysis,true,true),"failed analysis");analysis.isAnalysisSucceeded=true;
  analysis.elliotCurrent=null;Check(!writer.isSaveAllowed(analysis,true,true),"missing current");analysis.elliotCurrent=new Current();
  analysis.elliotCurrent.currentOhlcBarTime=999;Check(!writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==0,"before boundary");
  analysis.elliotCurrent.currentOhlcBarTime=1000;Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==1,"inclusive boundary logs once");
  Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==1,"repeat does not log twice");
  analysis.elliotCurrent.currentOhlcBarTime=999;Check(!writer.isSaveAllowed(analysis,true,true),"rewind closes gate");analysis.elliotCurrent.currentOhlcBarTime=1000;
  Mtf3In3AlertSnapshotBuilder.succeed=false;writer.save(analysis,result,expert,warning,run,context,progress);
  Check(context.service.calls==0&&progress.calls==0&&writer.logger.errors.Count==1,"build failure never saves or counts");
  Mtf3In3AlertSnapshotBuilder.succeed=true;context.service.succeed=false;writer.save(analysis,result,expert,warning,run,context,progress);
  Check(context.service.calls==1&&progress.calls==0&&writer.logger.infos.Count==1,"save failure does not publish success");
  context.service.succeed=true;writer.save(analysis,result,expert,warning,run,context,progress);
  Check(progress.calls==1&&progress.lastId==99&&progress.lastEntry&&writer.logger.infos.Count==2,"successful entry counts after assigned ID and logs first save");
  Check(Mtf3In3AlertSnapshotBuilder.adopted==expert.adopted&&Mtf3In3AlertSnapshotBuilder.last.alert.runId==7&&Mtf3In3AlertSnapshotBuilder.last.alert.h1RangeWarning==warning,"adopted analysis, run and frozen warning preserved");
  result.isEntry=false;progress.succeed=false;writer.save(analysis,result,expert,warning,run,context,progress);
  Check(progress.calls==2&&!progress.lastEntry&&writer.logger.errors.Count==3&&writer.logger.infos.Count==2,"counter failure is reported without undoing saved snapshot or first-save state");
  writer.reset();Check(writer.getEffectiveDatabaseSaveStartTime()==1000,"reconnection keeps configured time");
  Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==3,"reconnection logs arrival again");
  writer.save(analysis,result,expert,warning,run,context,null);Check(writer.logger.infos.Count==4,"reconnection logs first save and accepts absent progress");
  context.service=null;writer.save(analysis,result,expert,warning,run,context,progress);Check(progress.calls==2&&writer.logger.errors.Count==4,"missing persistence service fails without count");
  Util.tester=false;writer.initialize(new MarketContext(),2000);Check(writer.isSaveAllowed(analysis,true,true)&&writer.getEffectiveDatabaseSaveStartTime()==0&&writer.logger.infos.Count==4,"live ignores tester boundary");
  Util.tester=true;writer.initialize(new MarketContext(),0);Check(writer.isSaveAllowed(analysis,true,true)&&writer.logger.infos.Count==4,"unrestricted tester has no arrival log");
  Check(writer.formatDatabaseSaveStartTime(0)=="0"&&writer.formatDatabaseSaveStartTime(1000)=="1000","recorded start formatting");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
