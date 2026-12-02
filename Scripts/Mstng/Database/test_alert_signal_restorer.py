"""Exercise production signal restoration and its controller retry boundary."""
import re
import unittest

from test_elliot_panel import syntax
from test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def adapt(source):
    body = syntax(source).replace('__FUNCTION__', '"fixture"')
    body = re.sub(r'\b(ZigZagElliotAlertPersistenceService|SignalCount)\s*\*', r'\1 ', body)
    body = body.replace('(int)fromIsBuy', 'Convert.ToInt32(fromIsBuy)')
    body = body.replace('(string)fromIsBuy', 'fromIsBuy.ToString().ToLowerInvariant()')
    body = body.replace('this.createSignalKey(', 'createSignalKey(')
    return body.replace('TimeCurrent(), savedCount)', 'TimeCurrent(), ref savedCount)')


class AlertSignalRestorerTests(unittest.TestCase):
    def test_restore_once_zero_count_and_retry_failures(self):
        restorer = (DIRECTORY / 'Mtf3In3AlertSignalRestorer.mqh').read_text(encoding='utf-8-sig')
        controller = (DIRECTORY / 'Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        helper = adapt(extracted_methods(restorer, ('reset', 'isRestored', 'restore', 'createSignalKey')))
        fixture = r'''
using System;using System.Collections.Generic;
public class Api {
 public const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,MQL_OPTIMIZATION=1,TIME_DATE=1,TIME_SECONDS=2;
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
'''
        fixture += helper + '\n}\npublic class Fixture:Api {\n'
        fixture += r'''
 Config config=new Config();MarketContext marketContext=new MarketContext();Logger logger=new Logger();
 SignalCount signalCount=new SignalCount();Restorer signalRestorer=new Restorer();
 ZigZagElliotAlertRunEntity databaseRun=new ZigZagElliotAlertRunEntity();Context databaseContext=new Context();
 bool databaseReady=true,initializeFails;int opens;
 bool initializeDatabase(){opens++;databaseReady=!initializeFails;return databaseReady;}
'''
        fixture += 'bool restoreAlertSignalCount(long fromReferenceTime,bool fromIsBuy){' + adapt(method(controller, 'restoreAlertSignalCount')) + '}\n'
        fixture += r'''
 public string Run(){
  var service=databaseContext.service;
  Check(restoreAlertSignalCount(3000,true),"initial restore");
  Check(service.reads==1 && signalCount.restores==1 && service.reference==3000 && service.side && service.known==now && service.frame==PERIOD_M5,"exact query parameters");
  Check(signalCount.counts["3000|True"]==3 && logger.infos.Count==1,"restored count and single info");
  signalCount.counts["3000|True"]=4;databaseReady=false;initializeFails=true;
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

    def test_controller_resets_with_count_lifecycle_and_restores_before_analysis(self):
        source = (DIRECTORY / 'Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        destroy = method(source, 'destroy')
        self.assertLess(destroy.index('this.signalRestorer.reset()'), destroy.index('delete this.signalCount'))
        self.assertLess(method(source, 'initialize').index('this.destroy()'),
                        method(source, 'initialize').index('new SignalCount'))
        self.assertNotIn('signalRestorer.reset', method(source, 'releaseDatabase'))
        execute = method(source.replace('M1EntryBackgroundResult execute(', 'bool execute('), 'execute')
        self.assertLess(execute.index('this.restoreAlertSignalCount('), execute.index('this.expertAdvisorMtf3In3.analyze('))
        self.assertIn('sourceSignalPoint.barTime, fromElliotAll.elliotCurrent.isBuy', execute)


if __name__ == '__main__':
    unittest.main()
