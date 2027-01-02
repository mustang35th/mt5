"""Exercise production signal restoration and its controller retry boundary."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def adapt(source):
    body = syntax(source).replace('__FUNCTION__', '"fixture"')
    body = re.sub(r'\b(ZigZagElliotAlertPersistenceService|SignalCount)\s*\*', r'\1 ', body)
    body = body.replace('(int)fromIsBuy', 'Convert.ToInt32(fromIsBuy)')
    body = body.replace('(string)fromIsBuy', 'fromIsBuy.ToString().ToLowerInvariant()')
    body = body.replace('this.createSignalKey(', 'createSignalKey(')
    body = body.replace('ENUM_ALERT_RESTORE_ACTION', 'int')
    return body.replace('TimeCurrent(), savedCount)', 'TimeCurrent(), ref savedCount)')


class AlertSignalRestorerTests(unittest.TestCase):
    def test_restore_once_zero_count_and_retry_failures(self):
        restorer = (DIRECTORY / 'Alert/Mtf3In3AlertSignalRestorer.mqh').read_text(encoding='utf-8-sig')
        controller = (DIRECTORY / 'Alert/Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        session = (DIRECTORY / 'Alert/Save/Mtf3In3AlertDatabaseSession.mqh').read_text(encoding='utf-8-sig')
        helper = adapt(extracted_methods(restorer.replace('ENUM_ALERT_RESTORE_ACTION', 'int'),
                                          ('reset', 'isRestored', 'getRestoreAction', 'restore', 'completeRestore', 'createSignalKey')))
        actions = re.search(r'enum ENUM_ALERT_RESTORE_ACTION\s*\{([^}]*)\}', restorer)[1].split(',')
        fixture = r'''
using System;using System.Collections.Generic;
public class Api {
 public const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,MQL_OPTIMIZATION=1,TIME_DATE=1,TIME_SECONDS=2;
 public const int ''' + ','.join(f'{name.strip()}={i}' for i, name in enumerate(actions)) + r''';
 public static bool tester,optimization;public static long now=9000;
 public static long TimeCurrent(){return now;}
 public static bool MQLInfoInteger(int key){return optimization;}
 public static string TimeToString(long time,int flags){return time.ToString();}
 public static string StringFormat(string format,params object[] args){
  if(format=="%I64d|%d")return args[0]+"|"+args[1];
  if(format=="alert signal restored. referenceTime=%s isBuy=%s count=%d")return "alert signal restored. referenceTime="+args[0]+" isBuy="+args[1]+" count="+args[2];
  throw new Exception("unexpected format");
 }
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
}
public class Util:Api {public static bool isStrategyTester(){return tester;}}
public class MarketContext {public string symbolName="CHFJPY";public int timeFrame=5;}
public class ZigZagElliotAlertRunEntity {public string sourceServer="saved-server";public long sourceLogin=123;}
public class Config {public bool mtf3In3AlertDatabaseEnabled=true;}
public class Logger {
 public List<string> errors=new List<string>(),infos=new List<string>();
 public void error(string function,string text){errors.Add(text);}
 public void info(string function,string text){infos.Add(text);}
}
public class CArrayString {
 public static bool failAdd;List<string> items=new List<string>();
 public int SearchLinear(string key){return items.IndexOf(key);}
 public bool Add(string key){if(failAdd)return false;items.Add(key);return true;}
 public void Clear(){items.Clear();}
}
public class SignalCount:Api {
 public int restores;public bool fail;public Dictionary<string,int> counts=new Dictionary<string,int>();
 public bool restoreCount(long time,bool side,int count){
  restores++;if(fail)return false;counts[time+"|"+side]=count;return true;
 }
}
public class ZigZagElliotAlertPersistenceService:Api {
 public int reads,saved=3;public bool fail;public long reference,known;public bool side;public int frame;
 public bool loadAlertSignalCount(string server,long login,string symbol,int timeFrame,long time,bool isBuy,long knownTime,ref int count){
  Check(server=="saved-server" && login==123 && symbol=="CHFJPY","lookup source from Run and market context");
  reads++;reference=time;known=knownTime;side=isBuy;frame=timeFrame;count=saved;return !fail;
 }
}
public class Context {public ZigZagElliotAlertPersistenceService service=new ZigZagElliotAlertPersistenceService();public ZigZagElliotAlertPersistenceService getPersistenceService(){return service;}}
public class Restorer:Api {CArrayString checkedSignalKeys=new CArrayString();
 int year=0;
 bool includePrevious(MarketContext market,ZigZagElliotAlertRunEntity run,long time,bool side,int saved){
  throw new Exception("fixed file must not touch prior years");
 }
'''
        fixture += helper + '\n}\npublic class Fixture:Api {\n'
        fixture += r'''
 Config config=new Config();MarketContext marketContext=new MarketContext();Logger logger=new Logger();
 SignalCount signalCount=new SignalCount();Restorer signalRestorer=new Restorer();
 ZigZagElliotAlertRunEntity databaseRun=new ZigZagElliotAlertRunEntity();Context databaseContext=new Context();
 Fixture databaseSession {get{return this;}}
 bool isReady(){return databaseReady;}
 bool databaseReady=true,initializeFails;int opens;
 bool open(Config fromConfig,int frame,Logger fromLogger,string method){
  Check(fromConfig==config && frame==marketContext.timeFrame && fromLogger==logger,"same DB settings on retry");
  opens++;databaseReady=!initializeFails;return databaseReady;
 }
'''
        fixture += 'bool restore(Restorer fromRestorer,MarketContext fromMarketContext,SignalCount fromSignalCount,long fromReferenceTime,bool fromIsBuy,Logger fromLogger){' + adapt(method(session, 'restore')) + '}\n'
        fixture += ('static bool supportsSignalRestore(Config fromConfig,int fromTimeFrame){'
                    + adapt(method(session, 'supportsSignalRestore')) + '}\n')
        fixture += ('bool restoreIfRequired(Config fromConfig,MarketContext fromMarketContext,Restorer fromRestorer,'
                    'SignalCount fromSignalCount,long fromReferenceTime,bool fromIsBuy,Logger fromLogger,string fromMethod){'
                    + adapt(method(session, 'restoreIfRequired')) + '}\n')
        fixture += 'bool restoreAlertSignalCount(long fromReferenceTime,bool fromIsBuy){' + adapt(method(controller, 'restoreAlertSignalCount')) + '}\n'
        fixture += r'''
 public string Run(){
  var service=databaseContext.service;
  Check(restoreAlertSignalCount(3000,true),"initial restore");
  Check(service.reads==1 && signalCount.restores==1 && service.reference==3000 && service.side && service.known==now && service.frame==PERIOD_M5,"exact query parameters");
  Check(signalCount.counts["3000|True"]==3 && logger.infos.Count==1,"restored count and single info");
  signalCount.counts["3000|True"]=4;databaseReady=false;initializeFails=true;
  Check(!restoreAlertSignalCount(0,true) && opens==0,"invalid input avoids reconnect");
  Check(restoreAlertSignalCount(3000,true) && opens==0 && service.reads==1 && signalCount.counts["3000|True"]==4,"checked signal bypasses reconnect and cannot rewind count");
  Check(!restoreAlertSignalCount(3000,false) && opens==1 && service.reads==1 && !signalRestorer.isRestored(3000,false),"opposite direction retries unavailable DB");
  Check(logger.errors[0]=="signal history unavailable; alert judgment deferred","connection failure log");
  initializeFails=false;
  Check(restoreAlertSignalCount(3000,false) && opens==2 && service.reads==2,"reconnect then restore opposite direction");
  service.saved=0;int restores=signalCount.restores;
  Check(restoreAlertSignalCount(3300,true) && signalCount.restores==restores && signalRestorer.isRestored(3300,true),"zero count is checked without resetting local state");
  int reads=service.reads;Check(restoreAlertSignalCount(3300,true) && service.reads==reads,"zero count not queried again");
  service.saved=7;service.fail=true;
  Check(!restoreAlertSignalCount(3600,true) && !signalRestorer.isRestored(3600,true) && signalCount.restores==restores,"lookup failure cannot restore its output");
  service.fail=false;signalCount.fail=true;
  Check(!restoreAlertSignalCount(3600,true) && !signalRestorer.isRestored(3600,true),"count restore failure retries");
  signalCount.fail=false;
  Check(restoreAlertSignalCount(3600,true) && signalCount.counts["3600|True"]==7,"failed lookup and restore recover");
  CArrayString.failAdd=true;
  Check(!restoreAlertSignalCount(3900,true) && !signalRestorer.isRestored(3900,true),"failed key registration defers judgment");
  CArrayString.failAdd=false;Check(restoreAlertSignalCount(3900,true),"key registration retries");
  databaseContext.service=null;
  Check(!restoreAlertSignalCount(4200,true) && !signalRestorer.isRestored(4200,true),"missing persistence service not cached");
  databaseContext.service=service;Check(restoreAlertSignalCount(4200,true),"missing service recovers");
  reads=service.reads;Check(!restoreAlertSignalCount(0,true) && service.reads==reads,"invalid reference avoids lookup");
  var original=signalCount;signalCount=null;
  Check(!restoreAlertSignalCount(3000,true),"missing count fails even for checked key");
  signalCount=original;signalRestorer.reset();signalRestorer.reset();
  Check(!signalRestorer.isRestored(3000,true) && restoreAlertSignalCount(3000,true) && service.reads==reads+1,"reset allows new controller lifecycle to restore");
  Check(logger.errors.Contains("signal history lookup failed; alert judgment deferred") && logger.errors.Contains("signal count restore failed; alert judgment deferred"),"error messages preserved");
  return "PASS restoration lifecycle";
 }
 public string Modes(){
  databaseReady=false;initializeFails=true;signalCount=null;
  config.mtf3In3AlertDatabaseEnabled=false;Check(restoreAlertSignalCount(0,true),"disabled bypass");
  config.mtf3In3AlertDatabaseEnabled=true;tester=true;Check(restoreAlertSignalCount(0,true),"tester bypass");
  tester=false;optimization=true;Check(restoreAlertSignalCount(0,true),"optimization bypass");
  optimization=false;marketContext.timeFrame=PERIOD_M1;Check(restoreAlertSignalCount(0,true),"M1 bypass");
  marketContext.timeFrame=PERIOD_M15;Check(restoreAlertSignalCount(0,true),"M15 bypass");
  Check(opens==0 && databaseContext.service.reads==0,"bypass avoids database");
  marketContext.timeFrame=PERIOD_H1;signalCount=new SignalCount();initializeFails=false;
  Check(restoreAlertSignalCount(3000,true) && opens==1 && databaseContext.service.frame==PERIOD_H1,"H1 restores with connection retry");
  return "PASS restoration modes";
 }
}
'''
        output = run_csharp(fixture, '(New-Object Fixture).Run(); (New-Object Fixture).Modes()')
        self.assertIn('PASS restoration lifecycle', output)
        self.assertIn('PASS restoration modes', output)

    def test_session_releases_failures_and_retries_without_duplicate_runs(self):
        session = (DIRECTORY / 'Alert/Save/Mtf3In3AlertDatabaseSession.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Session {
 const int MQL_OPTIMIZATION=1,PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 static bool optimizing,tester;static int failure,opens,closes,saves,expectedFrame=PERIOD_M5;
 static ulong tick;ulong nextOpenTick;int year=-1;
 static ulong GetTickCount64(){return tick;}
 class Util {public static bool isStrategyTester(){return tester;}}
 static bool MQLInfoInteger(int key){return optimizing;}
 static string StringFormat(string format,params object[] args){return format;}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 class Config {
  public bool mtf3In3AlertDatabaseEnabled,mtf3In3AlertDatabaseUseCommonFolder=true;
  public string mtf3In3AlertDatabaseFileName="fixture";public long mtf3In3AlertTesterSaveStartTime=300;
 }
 class Logger {public int infos,errors;public void error(string method,string text){errors++;}public void info(string method,string text){infos++;}}
 class RunData {public int id;public string runUid;}
 static void ZeroMemory(RunData run){run.id=0;run.runUid="";}
 class Mtf3In3AlertSnapshotWriter {
  public int resets;public void reset(){resets++;}
  public void retryPendingSnapshotsBeforeClose(RunData run,ZigZagElliotAlertDatabaseContext context){}
  public long getEffectiveDatabaseSaveStartTime(){return 300;}
  public static string formatDatabaseSaveStartTime(long time){return time.ToString();}
 }
 class Mtf3In3AlertRunBuilder {
  public static void build(Config config,int frame,long start,RunData run){
   Check(frame==expectedFrame && start==300 && run.id==0,"clean Run input");run.runUid="run-"+opens;
  }
 }
 class ZigZagElliotAlertPersistenceService {
  public bool saveRun(RunData run){saves++;run.id=saves;return failure!=3;}
 }
 class ZigZagElliotAlertDatabaseContext {
  public ZigZagElliotAlertDatabaseContext(string file,bool common,bool a,bool b){
   Check(file=="fixture" && common && !a && b,"connection settings");opens++;
  }
  public bool open(){return failure!=1;}
  public void close(){closes++;}
  public ZigZagElliotAlertPersistenceService getPersistenceService(){
   return failure==2?null:new ZigZagElliotAlertPersistenceService();
  }
 }
 ZigZagElliotAlertDatabaseContext databaseContext;RunData databaseRun=new RunData();
 Mtf3In3AlertSnapshotWriter snapshotWriter=new Mtf3In3AlertSnapshotWriter();
'''
        for name, signature in (
            ('open', 'bool open(Config fromConfig,int fromTimeFrame,Logger fromLogger,string fromMethod)'),
            ('handleOpenFailure', 'void handleOpenFailure(int fromTimeFrame)'),
            ('retryLiveOpenIfDue', 'void retryLiveOpenIfDue(Config fromConfig,int fromTimeFrame,Logger fromLogger,string fromMethod)'),
            ('isReady', 'bool isReady()'),
            ('openContext', 'bool openContext(Config fromConfig)'),
            ('registerRun', 'bool registerRun(Config fromConfig,int fromTimeFrame)'),
            ('logReady', 'void logReady(Config fromConfig,Logger fromLogger,string fromMethod)'),
            ('setDatabaseRun', 'void setDatabaseRun(Config fromConfig,int fromTimeFrame)'),
            ('releaseDatabase', 'void releaseDatabase()'),
        ):
            fixture += signature + '{' + adapt(method(session, name)) + '}\n'
        fixture += r'''
 void CheckRecovery(int frame){
  Config config=new Config();config.mtf3In3AlertDatabaseEnabled=true;Logger logger=new Logger();
  expectedFrame=frame;int initialOpens=opens,initialSaves=saves;
  failure=1;Check(!open(config,frame,logger,"init"),"initial connection failed");
  tick+=29999;retryLiveOpenIfDue(config,frame,logger,"judge");
  Check(opens==initialOpens+1 && logger.errors==1,"no retry before 30 seconds");
  failure=3;tick++;retryLiveOpenIfDue(config,frame,logger,"judge");
  Check(!isReady() && closes==opens && saves==initialSaves+1 && databaseRun.id==0,"failed Run released");
  failure=0;tick+=29999;retryLiveOpenIfDue(config,frame,logger,"judge");
  Check(!isReady() && opens==initialOpens+2,"failed Run restarts wait");
  tick++;retryLiveOpenIfDue(config,frame,logger,"judge");
  Check(isReady() && databaseRun.id==initialSaves+2 && logger.errors==2,"ready for current judgment");
  tick+=60000;retryLiveOpenIfDue(config,frame,logger,"judge");
  Check(opens==initialOpens+3 && saves==initialSaves+2 && logger.infos==2,"recovery registers one Run");
  releaseDatabase();
  failure=1;Check(!open(config,frame,logger,"init"),"another failure");releaseDatabase();
  tick+=30000;retryLiveOpenIfDue(config,frame,logger,"judge");
  Check(opens==initialOpens+4 && closes==opens,"release cancels pending retry");
 }
 void CheckNoRetry(int frame,bool enabled,bool testing,bool optimizingRun){
  Config config=new Config();config.mtf3In3AlertDatabaseEnabled=enabled;Logger logger=new Logger();
  expectedFrame=frame;tester=testing;optimizing=optimizingRun;failure=1;
  Check(!open(config,frame,logger,"init"),"unavailable or disabled");
  int previousOpens=opens,previousInfos=logger.infos;
  failure=0;tick+=30000;retryLiveOpenIfDue(config,frame,logger,"judge");
  Check(previousOpens==opens && logger.infos==previousInfos && nextOpenTick==0,"no live save retry");
  releaseDatabase();tester=false;optimizing=false;
 }
 public string Run(){
  Config config=new Config();Logger logger=new Logger();
  Check(!open(config,5,logger,"init") && opens==0,"disabled");
  config.mtf3In3AlertDatabaseEnabled=true;optimizing=true;
  Check(!open(config,5,logger,"init") && opens==0,"optimization");optimizing=false;
  for(failure=1;failure<=3;failure++){
   Check(!open(config,5,logger,"init") && !isReady(),"failed open, unavailable service or failed insert");
   Check(closes==opens && databaseRun.id==0 && snapshotWriter.resets==failure,"failed session cleared");
  }
  Check(logger.errors==3 && logger.infos==1,"only optimization logged as info before recovery");
  failure=0;Check(open(config,5,logger,"init") && isReady() && databaseRun.id==2,"recovery");
  Check(open(config,5,logger,"init") && opens==4 && saves==2,"one Run per connection");
  Check(logger.infos==3,"ready and policy logged once per new connection");
  releaseDatabase();releaseDatabase();Check(!isReady() && closes==4 && databaseRun.id==0,"idempotent close");
  Check(open(config,5,logger,"init") && databaseRun.id==3 && databaseRun.runUid=="run-5","fresh Run after reopen");
  releaseDatabase();Check(closes==opens,"all connections closed");
  foreach(int frame in new int[]{PERIOD_M1,PERIOD_M15}){
   CheckRecovery(frame);
   CheckNoRetry(frame,false,false,false);
   CheckNoRetry(frame,true,true,false);
   CheckNoRetry(frame,true,false,true);
  }
  CheckNoRetry(PERIOD_M5,true,false,false);
  CheckNoRetry(PERIOD_H1,true,false,false);
  year=2027;
  CheckRecovery(PERIOD_M5);
  CheckRecovery(PERIOD_H1);
  year=-1;
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Session).Run()'))

    def test_controller_resets_with_count_lifecycle_and_restores_before_analysis(self):
        source = (DIRECTORY / 'Alert/Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        destroy = method(source, 'destroy')
        self.assertLess(destroy.index('this.signalRestorer.reset()'), destroy.index('delete this.signalCount'))
        self.assertLess(method(source, 'initialize').index('this.destroy()'),
                        method(source, 'initialize').index('new SignalCount'))
        session = (DIRECTORY / 'Alert/Save/Mtf3In3AlertDatabaseSession.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('this.databaseSession.releaseDatabase()', destroy)
        self.assertNotIn('signalRestorer.reset', method(session, 'releaseDatabase'))
        execute = method(source.replace('ZigZagElliotAlertExecutionResult executeWithResult(', 'bool executeWithResult('), 'executeWithResult')
        self.assertLess(execute.index('if (!this.prepareSignal(fromElliotAll, judgment))'), execute.index('this.evaluateSignal('))
        retry = 'this.databaseSession.retryLiveOpenIfDue(this.config, this.marketContext.timeFrame, this.logger, __FUNCTION__);'
        self.assertEqual(execute.count(retry), 1)
        self.assertLess(execute.index('this.evaluateSignal('), execute.index(retry))
        self.assertLess(execute.index(retry), execute.index('this.databaseSession.isSaveAllowed('))
        prepare = method(source, 'prepareSignal')
        self.assertIn('!this.restoreAlertSignalCount(', prepare)
        self.assertLess(prepare.index('fromJudgment.captureSource('), prepare.index('this.restoreAlertSignalCount('))
        self.assertIn('fromJudgment.signalTime, fromJudgment.signalIsBuy', prepare)
        self.assertIn('fromJudgment.analyzeAndCapture(this.expertAdvisorMtf3In3,', method(source, 'evaluateSignal'))


if __name__ == '__main__':
    unittest.main()
