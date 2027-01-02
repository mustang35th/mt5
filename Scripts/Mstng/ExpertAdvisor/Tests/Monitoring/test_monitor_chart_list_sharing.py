"""Execute production chart-list sharing and opening with simulated MT5 charts."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp
from Monitor.test_monitor_selection import with_chart_status

DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


class MonitorChartListSharingTests(unittest.TestCase):
    def test_scope_mutation_failures_and_fresh_manual_access(self):
        source = (DIRECTORY / 'Chart/ZigZagElliotMonitorChartManager.mqh').read_text(encoding='utf-8-sig')
        registry = (DIRECTORY / 'Chart/ZigZagElliotMonitorChartRegistry.mqh').read_text(encoding='utf-8-sig')
        signatures = {
            'count': 'int count()',
            'reserveOpen': 'bool reserveOpen()',
            'finishOpen': 'bool finishOpen(long fromChartId)',
            'getError': 'string getError()',
            'beginChartListSharing': 'void beginChartListSharing()',
            'endChartListSharing': 'void endChartListSharing()',
            'invalidateChartList': 'void invalidateChartList()',
            'loadChartIds': 'bool loadChartIds(ref long[] fromChartIds)',
            'readChartIds': 'bool readChartIds(ref long[] fromChartIds)',
            'failChartList': 'bool failChartList(string fromOperation,long fromChartId,int fromErrorCode,int fromCount)',
            'containsChart': 'bool containsChart(long[] fromChartIds,long fromChartId)',
            'removeClosedCharts': 'void removeClosedCharts(long[] fromChartIds)',
            'findExistingChart': 'bool findExistingChart(long[] fromChartIds,string fromSymbolName,ref long fromChartId)',
            'isProtectedChart': 'bool isProtectedChart(long fromChartId)',
            'getOpenCount': 'int getOpenCount()',
            'openChart': 'ENUM_ZIGZAG_MONITOR_CHART_STATUS openResult(string fromSymbolName,bool fromManual)',
        }
        handoff = (DIRECTORY.parent / 'ZigZagElliot/Strength/ZigZagElliotChartSettings.mqh').read_text(encoding='utf-8-sig')
        policy = (DIRECTORY.parent / 'ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh').read_text(encoding='utf-8-sig')
        shared = 'class ZigZagElliotEntryPolicy {public static bool supportsMonitor(int fromFrame){' + method(policy, 'supportsMonitor') + '}}'
        for name, signature in (
                ('key', 'string key(long fromChartId,string fromSymbol,int fromFrame)'),
                ('publish', 'string publish(long fromChartId,string fromSymbol,int fromFrame,Entry fromConfig)'),
                ('consume', 'bool consume(Entry fromConfig)')):
            body = method(handoff, name).replace('::', '.').replace('(CurrencyStrengthRankDatabaseProfile)', '(int)')
            shared += 'public static ' + signature + '{' + body.replace('Get(name, stored)', 'Get(name, out stored)') + '}'
        methods = ''
        for name, signature in signatures.items():
            owner = source if name in ('openChart', 'getOpenCount') else registry
            # The shared method extractor recognizes primitive return types only.
            owner = owner.replace("ENUM_ZIGZAG_MONITOR_CHART_STATUS openChart(", "int openChart(")
            body = method(owner, name).replace('this.registry.', 'this.').replace('::', '.').replace('__FUNCTION__', '"test"')
            body = body.replace('ENUM_TIMEFRAMES', 'int')
            body = re.sub(r'long (\w+)\[\];', r'long[] \1 = new long[0];', body)
            body = re.sub(r'(ArrayFree|ArrayResize|ArrayCopy)\(([^,\)]+)', r'\1(ref \2', body)
            body = re.sub(r'this\.(loadChartIds|readChartIds)\((\w+)\)', r'this.\1(ref \2)', body)
            body = body.replace('fromSymbolName, existingChartId)', 'fromSymbolName, ref existingChartId)')
            methods += 'public ' + signature + '{' + body + '}\n'
        fixture = r'''
using System;
using System.Collections.Generic;
public class Util { public static bool tester;public static bool isStrategyTester(){return tester;} }
public class Entry {public int currencyStrengthDatabaseProfile=3;public bool decisionLogEnabled;}
public class ZigZagElliotChartSettings {
 public static Dictionary<string,double> values=new Dictionary<string,double>();
 public static long now=1000;
 public static string _Symbol="EURJPY";
 public static int _Period=5;
 const int PERIOD_M1=1,PERIOD_M5=5;
 static long ChartID(){return 10;} static long GetTickCount64(){return now;}
 static string IntegerToString(long value){return value.ToString();}
 static int StringLen(string value){return value.Length;}
 static bool MathIsValidNumber(double value){return !double.IsInfinity(value)&&!double.IsNaN(value);}
 static double MathFloor(double value){return Math.Floor(value);}
 static bool GlobalVariableTemp(string name){values.Add(name,0);return true;}
 static int GlobalVariableSet(string name,double value){values[name]=value;return 1;}
 static bool GlobalVariableGet(string name,out double value){return values.TryGetValue(name,out value);}
 static bool GlobalVariableCheck(string name){return values.ContainsKey(name);}
 public static bool GlobalVariableDel(string name){return values.Remove(name);}
 ''' + shared + r'''
}
public class Config {public Entry entryConfig=new Entry();public int maxOpenCharts=3;public string templateName="test.tpl";}
public class Logger {public void error(string name,string message){}public void info(string name,string message){}}
public class Manager {
 public string openChart(string symbol,bool front){return ZigZagElliotMonitorChartStatus.label(openResult(symbol,front));}
 public int _Period=1;
 public Dictionary<long,int> periods=new Dictionary<long,int>();
 public const int PERIOD_M1=1,PERIOD_CURRENT=0,ERR_CHART_NOT_FOUND=4103;
 public bool initialized=true,chartListSharing,chartListReady;
 public long monitorChartId=1;
 public long[] managedChartIds=new long[0],sharedChartIds=new long[0];
 public string chartListError="";public Config config=new Config();public Logger logger=new Logger();
 public List<long> live=new List<long>{1,2};public Dictionary<long,string> symbols=new Dictionary<long,string>{{1,"Monitor"},{2,"EURJPY"}};
 public int scans,opens,error,copyCalls,failCopyAt=-1;public bool failScan,failOpen,failResize,failTemplate;
 long nextId=10;
 public int ArraySize<T>(T[] array){return array.Length;}
 public void ArrayFree<T>(ref T[] array){array=new T[0];}
 public int ArrayResize<T>(ref T[] array,int size,int reserve=0){if(failResize){failResize=false;return -1;}Array.Resize(ref array,size);return size;}
 public int ArrayCopy<T>(ref T[] target,T[] from){copyCalls++;if(copyCalls==failCopyAt)return -1;target=(T[])from.Clone();return from.Length;}
 public string IntegerToString(long value){return value.ToString();}
 public void ResetLastError(){error=0;}public int GetLastError(){return error;}
 public long ChartID(){return 1;}
 public long ChartFirst(){scans++;if(failScan){error=1;return -1;}return live.Count==0?-1:live[0];}
 public long ChartNext(long id){int index=live.IndexOf(id);return index<0||index+1==live.Count?-1:live[index+1];}
 public string ChartSymbol(long id){if(!live.Contains(id)){error=1;return "";}return symbols[id];}
 public int ChartPeriod(long id){if(!live.Contains(id)){error=1;return 0;}return periods.ContainsKey(id)?periods[id]:1;}
 public long ChartOpen(string name,int period){opens++;if(failOpen){error=2;return 0;}long id=nextId++;live.Add(id);symbols[id]=name;periods[id]=period;return id;}
 public bool GlobalVariableDel(string name){return ZigZagElliotChartSettings.GlobalVariableDel(name);}
 public bool ChartApplyTemplate(long id,string name){return !failTemplate;}
 public void bringToFront(long id,bool force){}
''' + methods + r'''
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var target=new Entry();
  var pending=ZigZagElliotChartSettings.values;
  for(int profile=0;profile<4;profile++)foreach(bool log in new[]{false,true}){
   var input=new Entry{currencyStrengthDatabaseProfile=profile,decisionLogEnabled=log};
   ZigZagElliotChartSettings.publish(10,"EURJPY",5,input);
   Check(ZigZagElliotChartSettings.publish(10,"EURJPY",5,new Entry())=="","never replace pending settings");
   ZigZagElliotChartSettings._Symbol="USDJPY";
   Check(!ZigZagElliotChartSettings.consume(target),"different symbol");
   ZigZagElliotChartSettings._Symbol="EURJPY";
   ZigZagElliotChartSettings._Period=1;
   Check(!ZigZagElliotChartSettings.consume(target),"different frame");
   ZigZagElliotChartSettings._Period=5;
   Util.tester=true;Check(!ZigZagElliotChartSettings.consume(target),"tester isolation");Util.tester=false;
   Check(ZigZagElliotChartSettings.consume(target) && target.currencyStrengthDatabaseProfile==profile
    && target.decisionLogEnabled==log && !ZigZagElliotChartSettings.consume(target),"consume exactly once");
  }
  ZigZagElliotChartSettings.publish(10,"EURJPY",5,new Entry{currencyStrengthDatabaseProfile=1});
  ZigZagElliotChartSettings.now+=60000;
  Check(!ZigZagElliotChartSettings.consume(target) && target.currencyStrengthDatabaseProfile==3 && pending.Count==0,"expired");
  var five=new Manager{_Period=5};
  five.config.entryConfig.currencyStrengthDatabaseProfile=0;
  Check(five.openChart("EURJPY",false)=="テンプレ受付" && five.periods[10]==5 && five.ChartPeriod(2)==1,"M5 opens without changing M1");
  Check(five.openChart("EURJPY",false)=="既存表示" && five.opens==1,"M5 reuses matching chart");
  Check(ZigZagElliotChartSettings.consume(target) && target.currencyStrengthDatabaseProfile==0,"automatic template profile");
  var manager=new Manager();manager.managedChartIds=new long[]{2};
  manager.beginChartListSharing();Check(manager.getOpenCount()==1 && manager.getOpenCount()==1 && manager.scans==1,"one scan within scope");
  Check(manager.openChart("EURJPY",false)=="既存表示" && manager.scans==1 && manager.opens==0,"existing chart shares snapshot");
  Check(pending.Count==0,"existing chart unchanged");
  manager.endChartListSharing();Check(!manager.chartListReady && manager.sharedChartIds.Length==0,"end releases snapshot");
  manager.live.Remove(2);manager.beginChartListSharing();Check(manager.getOpenCount()==0 && manager.scans==2,"next scope observes external closure");
  manager.endChartListSharing();manager.getOpenCount();manager.getOpenCount();Check(manager.scans==4,"outside scope always fresh");
  manager.beginChartListSharing();Check(manager.openChart("USDJPY",false)=="テンプレ受付","new chart opens");
  Check(!manager.chartListReady && manager.managedChartIds.Length==1,"open invalidates snapshot");
  Check(manager.getOpenCount()==1 && manager.scans==6,"new chart retained after fresh scan");
  manager.getOpenCount();Check(manager.scans==6,"fresh post-open snapshot reused");
  Check(manager.openChart("USDJPY",false)=="既存表示" && manager.opens==1,"no duplicate new chart");
  manager.config.maxOpenCharts=1;Check(manager.openChart("GBPJPY",false)=="上限" && manager.opens==1,"limit preserved");
  manager.config.maxOpenCharts=3;manager.failOpen=true;Check(manager.openChart("GBPJPY",false)=="起動失敗" && !manager.chartListReady,"failed open invalidates too");
  manager.failOpen=false;Check(manager.getOpenCount()==1,"failed open rolls back reservation");
  manager.failTemplate=true;Check(manager.openChart("GBPJPY",false)=="テンプレ失敗" && manager.getOpenCount()==2,"template failure still counts opened chart");
  Check(pending.Count==1,"failed template cancels only its own reservation");
  manager.endChartListSharing();manager.beginChartListSharing();manager.failScan=true;
  int scans=manager.scans;Check(manager.getOpenCount()==-1 && manager.getOpenCount()==-1 && manager.scans==scans+2,"scan failure never cached");
  Check(manager.managedChartIds.Length==2 && !manager.chartListReady,"failure never prunes managed IDs");
  manager.failScan=false;Check(manager.getOpenCount()==2,"scan recovery");
  manager.failCopyAt=manager.copyCalls+1;scans=manager.scans;
  Check(manager.getOpenCount()==2 && manager.scans==scans+1,"cached copy failure falls back to scan");
  manager.endChartListSharing();manager.beginChartListSharing();manager.failCopyAt=manager.copyCalls+1;
  Check(manager.getOpenCount()==2 && !manager.chartListReady,"failed cache storage keeps valid result");
  scans=manager.scans;Check(manager.getOpenCount()==2 && manager.scans==scans+1,"storage retried next access");
  long removed=manager.managedChartIds[0];manager.live.Remove(removed);
  Check(manager.openChart("AUDJPY",false)=="参照失敗" && !manager.chartListReady,"stale chart reference invalidates");
  Check(manager.getOpenCount()==1,"subsequent lookup removes closed chart");
  manager.endChartListSharing();manager.beginChartListSharing();manager.live.Remove(1);
  Check(manager.getOpenCount()==-1 && manager.managedChartIds.Length==1,"missing monitor never becomes empty success");
  manager.live.Insert(0,1);Check(manager.getOpenCount()==1,"missing monitor recovery");
  manager.endChartListSharing();manager.openChart("CADJPY",true);scans=manager.scans;manager.getOpenCount();
  Check(pending.Count==1,"manual chart has no reservation");
  Check(manager.scans==scans+1,"manual operation and following count fresh outside scope");
  manager.beginChartListSharing();manager.invalidateChartList();manager.failResize=true;
  Check(manager.getOpenCount()==-1 && !manager.chartListReady,"enumeration allocation failure not cached");
  Check(manager.getOpenCount()==2,"allocation failure recovery");
  Util.tester=true;scans=manager.scans;Check(manager.getOpenCount()==-1 && manager.scans==scans,"tester unchanged");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(with_chart_status(fixture), '[Fixture]::Run()'))
        self.assertIn('this.registry.reset(0);', method(source, 'destroy'))
        self.assertIn('this.endChartListSharing();', method(registry, 'reset'))
        for call in ('beginChartListSharing', 'endChartListSharing'):
            self.assertIn(f'this.registry.{call}();', method(source, call))


if __name__ == '__main__':
    unittest.main()
