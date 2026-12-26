"""Exercise the extracted production loader with a controlled history provider."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Panel.test_currency_strength_rank_display import pair_fixture, panel_text_fixture, read_settings_fixture
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp, strength_fixture
from Common.test_m5_observation_history_reader import m5_bar_time_fixture, resolve_refresh_intervals


LOADER = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Observation/Read/M5ObservationStrengthLoader.mqh'
PROVIDER = ROOT / 'Include/Mstng/Strength/Rank/CurrencyStrengthRankDeltaHistoryProvider.mqh'


class StrengthLoaderTests(unittest.TestCase):
    def test_provider_notifies_metadata_only_when_requested_and_detects_deletion(self):
        source = re.sub(r'\)\s*const\s*\{', ') {', PROVIDER.read_text(encoding='utf-8-sig'))
        methods = extracted_methods(source, ('lowerBound', 'sameDisplay', 'samePoint', 'replaceRange',
                                             'fail', 'getStatusText', 'getBaseStatusText'))
        methods = methods.replace('bool fromChanged,', 'ref bool fromChanged,')
        methods = methods.replace('long fromChangedStartM5Time,', 'ref long fromChangedStartM5Time,')
        methods = methods.replace('ArrayResize(this.points,', 'ArrayResize(ref this.points,')
        fixture = r'''
using System;
public struct CurrencyStrengthPairRankPoint {
 public long m5BarTime,runId,updatedAt;
 public string sourceMode;
 public int baseLongMediumTermAverageRank,quoteLongMediumTermAverageRank,
  baseMediumShortTermAverageRank,quoteMediumShortTermAverageRank;
}
public class ProviderFixture {
 bool ready,error;string statusText="未取得";
 CurrencyStrengthPairRankPoint[] points=new CurrencyStrengthPairRankPoint[0];int startIndex=0;
 static int ArraySize<T>(T[] values){return values.Length;}
 static int ArrayResize(ref CurrencyStrengthPairRankPoint[] values,int size,int reserve){Array.Resize(ref values,size);return size;}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public string Run(){
  Check(getStatusText()=="未取得" && getBaseStatusText()=="未取得","initial status");
  fail("DB未検出");
  Check(getStatusText()=="DB未検出" && getBaseStatusText()=="DB未検出","failure without previous data");
  ready=true;fail("取得失敗");
  Check(getStatusText()=="取得失敗（前回履歴を保持）" && getBaseStatusText()=="取得失敗","separate retention notice");
  error=false;statusText="履歴なし";
  Check(getStatusText()=="履歴なし","successful empty read");
  var rows=new[]{new CurrencyStrengthPairRankPoint{m5BarTime=300,runId=1,updatedAt=10,sourceMode="LIVE",
   baseLongMediumTermAverageRank=2,quoteLongMediumTermAverageRank=7,baseMediumShortTermAverageRank=3,quoteMediumShortTermAverageRank=6}};
  bool changed=false;long start=0;Check(replaceRange(300,rows,ref changed,ref start) && changed,"initial insert");
  rows[0].runId=2;rows[0].updatedAt=11;
  Check(replaceRange(300,rows,ref changed,ref start) && !changed && points[0].runId==2,"default chart clients still ignore metadata-only changes");
  rows[0].runId=3;
  Check(replaceRange(300,rows,ref changed,ref start,true) && changed,"saved panel observes run change");
  rows[0].updatedAt=12;
  Check(replaceRange(300,rows,ref changed,ref start,true) && changed,"saved panel observes update timestamp");
  Check(replaceRange(300,rows,ref changed,ref start,true) && !changed,"identical points cause no reapplication");
  rows[0].baseLongMediumTermAverageRank=1;
  Check(replaceRange(300,rows,ref changed,ref start) && changed,"rank changes remain visible for all clients");
  Check(replaceRange(300,new CurrencyStrengthPairRankPoint[0],ref changed,ref start,true) && changed && points.Length==0,"deleted strength data signals clearing");
  rows=new CurrencyStrengthPairRankPoint[5];
  for(int i=0;i<rows.Length;i++){
   rows[i]=new CurrencyStrengthPairRankPoint{m5BarTime=(i+1)*300,runId=1,sourceMode="LIVE"};
  }
  Replace(rows,300,"initial range");
  rows[3].updatedAt++;
  Replace(rows,1200,"metadata");
  rows[4].runId++;
  Replace(rows,1500,"tail run");
  rows[2].sourceMode="TESTER";
  Replace(rows,900,"source");
  rows[1].baseLongMediumTermAverageRank++;
  Replace(rows,600,"rank");
  Replace(new[]{rows[0],rows[1],rows[3],rows[4]},900,"inner deletion uses earlier old time");
  Replace(rows,900,"inner insertion uses earlier new time");
  Replace(new[]{rows[0],rows[1],rows[2]},1200,"truncate after unchanged prefix");
  Replace(rows,1200,"append after unchanged prefix");
  Replace(new CurrencyStrengthPairRankPoint[0],300,"clear all");
  return "PASS";
 }
 void Replace(CurrencyStrengthPairRankPoint[] rows,long expected,string reason){
  bool changed=false;long start=0;
  Check(replaceRange(300,rows,ref changed,ref start,true) && changed && start==expected,reason+" "+start);
 }
'''
        self.assertIn('PASS', run_csharp(fixture + methods + '}', '(New-Object ProviderFixture).Run()'))

    def test_version_probe_never_compares_across_connections_or_calendar_years(self):
        yearly = ROOT / "Include/Mstng/Database/Service/CurrencyStrengthYearlyRankQueryService.mqh"
        source = yearly.read_text(encoding='utf-8-sig')
        body = method(source, "getObservationDataVersion").replace("::", ".").replace("NULL", "null")
        body = body.replace("year, exists", "year, ref exists").replace("request, 0, version", "request, 0, ref version")
        fixture = r'''
using System;
public class Probe {
 const int INVALID_HANDLE=-1;
 static class CurrencyStrengthDatabaseFileResolver {
  public static int getYear(long bar){if(bar<600){return 2025;}return 2026;}
 }
 int activeYear,prepared,finalized;
 Probe database;
 bool missing,failRead;
 bool isOpen(){return true;}
 int getHandle(){return 3;}
 bool openForYear(int year,ref bool exists){
  if(!missing){database=this;activeYear=year;exists=true;}
  return true;
 }
 int DatabasePrepare(int handle,string sql){
  if(handle!=3 || sql!="PRAGMA data_version")throw new Exception("version query");
  prepared++;return 5;
 }
 bool DatabaseRead(int request){return !failRead;}
 bool DatabaseColumnLong(int request,int column,ref long value){value=7;return true;}
 void DatabaseFinalize(int request){finalized++;}
 long getObservationDataVersion(long fromStartM5Time,long fromTargetM5Time,ref bool fromSameConnection){
''' + body + r'''
 }
 void ProbeVersion(long first,long last,long expected,bool same){
  bool reuse=true;
  if(getObservationDataVersion(first,last,ref reuse)!=expected || reuse!=same || prepared!=finalized)
   throw new Exception("unexpected version, connection or statement leak");
 }
 public string Run(){
  ProbeVersion(300,600,0,false);
  missing=true;ProbeVersion(600,900,0,false);
  if(prepared!=0)throw new Exception("unavailable and multiple years");
  missing=false;ProbeVersion(600,900,7,false);ProbeVersion(600,900,7,true);
  failRead=true;ProbeVersion(600,900,0,true);failRead=false;
  ProbeVersion(300,300,7,false);ProbeVersion(600,900,7,false);
  database=null;ProbeVersion(600,900,7,false);
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Probe).Run()'))

    def loader_fixture(self):
        source = LOADER.read_text(encoding='utf-8-sig')
        body = extracted_methods(source, ('update', 'reset', 'getLastAppliedStartTime', 'canReuseInactive',
                                          'resolveApplyStart', 'needsFullRefresh',
                                          'prepareStrength', 'ensureProvider',
                                          'refreshHistory', 'handleRefreshFailure', 'applyHistory'))
        body = body.replace('M5ObservationStrengthMapper.applyStrengthPoint(', 'applyStrengthPoint(')
        body = body.replace('bool fromInactive)', 'ref bool fromInactive)')
        body = body.replace('fromSymbolName, strength, inactive)', 'fromSymbolName, strength, ref inactive)')
        body = body.replace('long fromApplyStart)', 'ref long fromApplyStart)')
        body = body.replace('fromForce, strength, applyStart)', 'fromForce, strength, ref applyStart)')
        body = body.replace('M5ObservationHistoryStrength strength;',
                            'M5ObservationHistoryStrength strength=new M5ObservationHistoryStrength();')
        body = body.replace('fullRefresh, changedStart, changed)', 'fullRefresh, ref changedStart, ref changed)')
        body = body.replace('fromRecords[i].strength = fromStrength;', 'fromRecords[i].strength = copyStrength(fromStrength);')
        body = body.replace('delete this.strengthProvider;', 'this.strengthProvider.Dispose();')
        body = body.replace('CurrencyStrengthReadSettings settings;', 'var settings=new CurrencyStrengthReadSettings();')
        body = body.replace("CurrencyStrengthPairInfo pair;", "var pair=new CurrencyStrengthPairInfo();")
        constructor = method(source, 'M5ObservationStrengthLoader').replace('NULL', 'null')
        observation = extracted_methods(PROVIDER.read_text(encoding='utf-8-sig'), ('refreshForObservation',))
        observation = observation.replace('long fromChangedStartM5Time, bool fromChanged)', 'ref long fromChangedStartM5Time, ref bool fromChanged)')
        observation = observation.replace('fromTargetM5Time, sameConnection)', 'fromTargetM5Time, ref sameConnection)')
        observation = observation.replace('fromForce, fromChangedStartM5Time, fromChanged, true)', 'fromForce, ref fromChangedStartM5Time, ref fromChanged, true)')
        fixture = 'using System;\n' + m5_bar_time_fixture() + strength_fixture() + read_settings_fixture() + r'''
public class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
public class CurrencyStrengthCalculationProfile {
 public static bool isVoteWeightModeValid(int mode){return mode==0 || mode==1;}
}
public class ZigZagElliotConfig {
 public bool currencyStrengthEnabled=true,currencyStrengthDatabaseSplitByYear=true,currencyStrengthDatabaseUseCommonFolder=true;
 public int currencyStrengthRefreshSeconds=15,currencyStrengthDatabaseProfile=2,currencyStrengthVoteWeightMode=1;
 public string currencyStrengthDatabaseFileName="yearly.sqlite";
}
public class M5ObservationHistoryRecord {
 public static int timeReads;
 long time=3600;
 public long barTime {get{timeReads++;return time;} set{time=value;}}
 public M5ObservationHistoryStrength strength;
}
public static class DrawWorkload {
 public static int skips;
 public static void recordCheck(int counter){skips++;}
}
public class CurrencyStrengthRankDeltaHistoryProvider {
 const int strengthQuerySkip=1;
 public long version;
 public bool sameConnection=true,updateDuringRead;
 bool ready,error;
 long observationVersion,cacheStartM5Time,targetM5Time;
 CurrencyStrengthRankDeltaHistoryProvider queryService{get{return this;}}
 long getObservationDataVersion(long startTime,long endTime,ref bool same){
  same=sameConnection;return version;
 }
''' + observation + r'''
 public static int creates,disposes;public static bool constructedTester;
 public int[] points=new[]{1};public int startIndex,refreshes,reopens;public bool fail,forced;
 public long start,end,changedAt;public bool changedValue;
 public CurrencyStrengthRankDeltaHistoryProvider(string file,bool split,bool common,int profile,int weight,bool tester,string baseCurrency,string quoteCurrency){
  if(file!="yearly.sqlite" || !split || !common || profile!=2 || weight!=1 || baseCurrency!="USD" || quoteCurrency!="JPY")throw new Exception("provider parameters");
  creates++;constructedTester=tester;
 }
 public bool refresh(long fromStart,long fromEnd,bool force,ref long changedStart,ref bool changed,bool includeMetadata){
  if(!includeMetadata)throw new Exception("metadata changes must be observed");
  if(updateDuringRead){version++;updateDuringRead=false;}
  error=fail;
  if(!fail){ready=true;cacheStartM5Time=fromStart;targetM5Time=fromEnd;}
  changedStart=changedAt;changed=changedValue;
  refreshes++;start=fromStart;end=fromEnd;forced=force;return !fail;
 }
 public string getBaseStatusText(){return "取得失敗";}
 public void reopenDatabase(){reopens++;}
 public void Dispose(){disposes++;}
}
public class Fixture {
 const int SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2;
 CurrencyStrengthRankDeltaHistoryProvider strengthProvider;ulong lastStrengthFullRefreshTick;bool strengthApplied;long lastAppliedStartTime;
 int applications,inactiveCount;
 M5ObservationHistoryStrength copyStrength(M5ObservationHistoryStrength source){
  applications++;var target=new M5ObservationHistoryStrength();
  foreach(var field in typeof(M5ObservationHistoryStrength).GetFields()){
   if(field.FieldType==typeof(M5ObservationHistoryStrengthPeriod)){
    var period=new M5ObservationHistoryStrengthPeriod();
    foreach(var item in typeof(M5ObservationHistoryStrengthPeriod).GetFields())item.SetValue(period,item.GetValue(field.GetValue(source)));
    field.SetValue(target,period);
   }else field.SetValue(target,field.GetValue(source));
  }
  return target;
 }
 ulong now=1000;static string baseName="USD",quoteName="JPY";
 ulong GetTickCount64(){return now;}
 static string SymbolInfoString(string symbol,int field){if(symbol!="USDJPY")throw new Exception("symbol");return field==1?baseName:quoteName;}
 long MathMax(long first,long second){return Math.Max(first,second);}
 long MathMin(long first,long second){return Math.Min(first,second);}
 int ArraySize<T>(T[] values){return values.Length;}
 int applyStrengthPoint(int[] points,int start,long time,M5ObservationHistoryStrength strength,int hintIndex){
  strength.runId=7;strength.barTime=time;strength.status="取得済み";strength.longMedium.valid=true;
  return -1;
 }
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
'''
        fixture += pair_fixture() + panel_text_fixture()
        fixture += 'public Fixture(){' + constructor + '}\n' + body
        return resolve_refresh_intervals(fixture)

    def test_version_reuse_keeps_poll_deadline_and_reapplies_replaced_observations(self):
        fixture = self.loader_fixture() + r'''
 public string Run(){
  var config=new ZigZagElliotConfig();
  var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
  update(config,"USDJPY",rows,3600,4200,3900,false);
  var provider=strengthProvider;
  provider.version=2;
  now++;update(config,"USDJPY",rows,3600,4200,3900,false,4200);
  Check(provider.refreshes==2,"new version");
  now++;update(config,"USDJPY",rows,3600,4200,3900,false,4200);
  Check(provider.refreshes==2 && applications==2 && DrawWorkload.skips==1,"skip range query and assignments");
  rows[1]=new M5ObservationHistoryRecord{barTime=3900};
  now++;update(config,"USDJPY",rows,3600,4200,3900,false,3900);
  Check(provider.refreshes==2 && applications==3 && rows[1].strength.runId==7 && getLastAppliedStartTime()==3900,
        "observation replacement reuses points but updates saved panel");
  now=61000;update(config,"USDJPY",rows,3600,4200,3900,false,4200);
  Check(provider.refreshes==3 && provider.forced && applications==3,"periodic read never postponed");
  now++;update(config,"USDJPY",rows,3600,4200,3900,true,4200);
  Check(provider.refreshes==4 && provider.forced && applications==5,"force invalidation");
  now++;update(config,"USDJPY",rows,3300,4200,3900,false,4200);
  now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  Check(provider.refreshes==6,"different start or target");
  provider.sameConnection=false;now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  Check(provider.refreshes==7,"new handle with same version");
  provider.sameConnection=true;provider.version=0;
  now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  provider.version=2;now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  Check(provider.refreshes==10,"unavailable version prevents reuse until next successful read");
  provider.version++;provider.updateDuringRead=true;
  now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  Check(provider.refreshes==12,"concurrent commit detected next poll");
  Util.tester=true;now++;update(config,"USDJPY",rows,3300,4500,4200,false,4500);
  Check(provider.refreshes==13 && provider.forced && DrawWorkload.skips==2,"tester always refreshes");
  reset();return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_cache_lifetime_refresh_boundaries_and_failed_history_visibility(self):
        fixture = self.loader_fixture() + r'''
 public string Run(){
  var config=new ZigZagElliotConfig();var rows=new[]{new M5ObservationHistoryRecord()};
  update(config,"USDJPY",rows,3600,4500,4199,false);
  var provider=strengthProvider;
  Check(provider.start==3300 && provider.end==3900 && provider.forced,"include previous M5; cap to known time");
  Check(rows[0].strength.runId==7 && rows[0].strength.weightLabel=="加重","loaded ranks and display settings");
  Check(lastStrengthFullRefreshTick==1000,"initial full read clock");
  now=60999;update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(provider.end==4200 && !provider.forced && lastStrengthFullRefreshTick==1000,"exclusive end; tail read keeps full deadline");
  now=61000;update(config,"USDJPY",rows,3600,4500,9000,false,4500);
  Check(lastAppliedStartTime==4500,"unchanged full read skips reapplication");
  Check(provider.forced && lastStrengthFullRefreshTick==61000,"60-second full refresh");
  now++;update(config,"USDJPY",rows,3600,4500,9000,true);Check(provider.forced,"explicit invalidation");
  Util.tester=true;now++;update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(provider.forced && Object.ReferenceEquals(provider,strengthProvider),"tester full refresh reuses provider");
  Util.tester=false;provider.fail=true;now++;
  update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(rows[0].strength.status=="取得失敗" && rows[0].strength.runId==0 && !rows[0].strength.longMedium.valid,"failed read hides old values and removes retention suffix");
  Check(lastStrengthFullRefreshTick==0 && provider.reopens==1,"failure schedules full retry and reopens");
  provider.fail=false;now++;update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(provider.forced && rows[0].strength.runId==7,"full recovery");
  int reads=provider.refreshes;
  update(config,"USDJPY",rows,3600,4500,100,false);
  Check(provider.refreshes==reads && rows[0].strength.runId==0,"empty known range does not expose cache");
  config.currencyStrengthVoteWeightMode=0;
  config.currencyStrengthEnabled=false;update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(rows[0].strength.status=="無効" && provider.refreshes==reads,"disabled avoids read");
  Check(rows[0].strength.weightLabel=="均等","uniform label");
  config.currencyStrengthVoteWeightMode=1;
  config.currencyStrengthEnabled=true;quoteName="USD";update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(rows[0].strength.status=="対象外" && provider.refreshes==reads,"same currency rejected");
  quoteName="";update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(rows[0].strength.status=="対象外","missing currency rejected");
  quoteName="JPY";config.currencyStrengthVoteWeightMode=99;update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(rows[0].strength.status=="設定エラー" && provider.refreshes==reads,"invalid configuration avoids read");
  reset();reset();Check(strengthProvider==null && lastStrengthFullRefreshTick==0 && CurrencyStrengthRankDeltaHistoryProvider.disposes==1,"reset is idempotent");
  config.currencyStrengthVoteWeightMode=1;Util.tester=true;now++;
  update(config,"USDJPY",rows,300,900,900,false);
  Check(CurrencyStrengthRankDeltaHistoryProvider.creates==2 && CurrencyStrengthRankDeltaHistoryProvider.constructedTester,"reset recreates provider using current tester context");
  Check(strengthProvider.start==300 && strengthProvider.end==600 && strengthProvider.forced,"lower bound and first full read after reset");
  reset();Util.tester=false;now=100000;
  rows=new M5ObservationHistoryRecord[2000];
  for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationHistoryRecord{barTime=300+i*300};
  int before=applications;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(applications-before==2000,"first load applies all even when records report no replacement");
  provider=strengthProvider;
  M5ObservationHistoryRecord.timeReads=0;
  before=applications;now++;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(M5ObservationHistoryRecord.timeReads==1,"unchanged history checks only the last observation");
  Check(applications==before,"unchanged history and observations perform zero assignments");
  Check(lastAppliedStartTime==600300,"no assignment reports exclusive end");
  rows[1998].strength=null;rows[1999].strength=null;
  M5ObservationHistoryRecord.timeReads=0;
  now++;update(config,"USDJPY",rows,300,600300,600000,false,599700);
  Check(M5ObservationHistoryRecord.timeReads==3,"two new observations and one boundary check");
  Check(rows[1998].strength.barTime==599700 && rows[1999].strength.barTime==600000,"strength uses each updated observation time");
  Check(applications-before==2 && rows[1998].strength.runId==7,"two replaced observations are restored even with unchanged strength");
  Check(lastAppliedStartTime==599700,"report replaced suffix for saved panel invalidation");
  before=applications;provider.changedValue=true;provider.changedAt=599400;
  now++;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(applications-before==3,"strength change also reapplies following M5 comparison");
  Check(lastAppliedStartTime==599400,"report independent strength change");
  before=applications;provider.changedAt=300;
  now+=60000;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(applications-before==2000 && provider.forced,"periodic historical correction reaches prefix");
  provider.changedValue=false;before=applications;
  now+=60000;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(applications==before && provider.forced,"unchanged periodic refresh avoids assignment");
  M5ObservationHistoryRecord.timeReads=0;
  provider.fail=true;now++;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(M5ObservationHistoryRecord.timeReads==rows.Length,"failure visits every observation once");
  Check(applications-before==2000 && rows[0].strength.runId==0 && rows[1999].strength.runId==0,"failure clears all old values");
  Check(lastAppliedStartTime==300,"failure invalidates saved panels across the entire applied range");
  M5ObservationHistoryRecord.timeReads=0;
  provider.fail=false;before=applications;now++;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(M5ObservationHistoryRecord.timeReads==rows.Length,"recovery visits every observation once");
  Check(applications-before==2000 && rows[0].strength.runId==7,"recovery restores all without requiring a change notification");
  before=applications;Util.tester=true;now++;update(config,"USDJPY",rows,300,600300,600000,false,600300);
  Check(applications-before==2000,"tester retains full application");
  before=applications;Util.tester=false;now++;update(config,"USDJPY",rows,300,600300,600000,true,600300);
  Check(applications-before==2000,"explicit invalidation reapplies whole range");
  reset();return "PASS strength loader lifecycle";
 }
}
'''
        self.assertIn('PASS strength loader lifecycle', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_unchanged_inactive_strength_keeps_the_saved_panel_and_avoids_row_writes(self):
        fixture = self.loader_fixture() + r'''
 ZigZagElliotConfig config=new ZigZagElliotConfig();
 M5ObservationHistoryRecord[] rows=new M5ObservationHistoryRecord[2000];
 void Apply(string reason,bool reuse=false,bool force=false,long changed=600300,long known=600000){
  applications=0;M5ObservationHistoryRecord.timeReads=0;
  update(config,"USDJPY",rows,300,600300,known,force,changed);
  if(reuse){
   Check(applications==0 && M5ObservationHistoryRecord.timeReads==0,reason+" no assignments or range scan");
   Check(getLastAppliedStartTime()==600300,reason+" empty panel invalidation range");
  }else{
   Check(applications==rows.Length && M5ObservationHistoryRecord.timeReads==rows.Length,reason+" full application");
   Check(getLastAppliedStartTime()==300,reason+" full panel invalidation range");
  }
 }
 public string Run(){
  for(int i=0;i<rows.Length;i++){rows[i]=new M5ObservationHistoryRecord{barTime=300+i*300};}
  config.currencyStrengthEnabled=false;
  Apply("first disabled");Apply("same disabled",true);
  config.currencyStrengthVoteWeightMode=0;Apply("changed weight");
  Check(rows[1999].strength.weightLabel=="均等","weight reaches last observation");
  Apply("reused weight",true);Apply("force",false,true);
  Util.tester=true;Apply("tester");Util.tester=false;
  rows[1999].strength=null;Apply("replaced observation",false,false,600000);
  Check(rows[1999].strength.status=="無効","replacement is initialized");
  reset();Apply("reset disables reuse");Apply("disabled again",true);
  config.currencyStrengthEnabled=true;config.currencyStrengthVoteWeightMode=1;
  quoteName="USD";Apply("unsupported pair");Apply("same pair",true);
  quoteName="";Apply("missing quote");Apply("same missing quote",true);
  baseName="EUR";Apply("changed base");Apply("same base",true);
  Check(rows[1999].strength.status=="対象外" && rows[1999].strength.baseCurrency=="EUR"
      && rows[1999].strength.quoteCurrency=="" && strengthProvider==null,"inactive metadata without DB");
  baseName="USD";quoteName="JPY";config.currencyStrengthVoteWeightMode=99;
  Apply("invalid settings");Apply("repeat invalid settings");
  config.currencyStrengthVoteWeightMode=1;
  Apply("enabled");Check(rows[0].strength.runId==7,"active ranks restored");
  Apply("waiting for known time",known:100);Apply("still waiting",known:100);
  Apply("known time recovery");Check(rows[0].strength.runId==7,"waiting cannot suppress recovery");
  strengthProvider.fail=true;Apply("database error");Apply("database retry");
  Check(strengthProvider.reopens==2 && rows[1999].strength.runId==0,"failed reads still reopen and clear old ranks");
  strengthProvider.fail=false;Apply("database recovery");
  config.currencyStrengthEnabled=false;Apply("clear active ranks");
  Check(rows[1999].strength.runId==0 && !rows[1999].strength.longMedium.valid,"old ranks cleared before reuse");
  Apply("disabled after recovery",true);
  Array.Resize(ref rows,1999);Apply("count changed");Apply("same count again",true);
  reset();return "PASS inactive strength";
 }
}
'''
        self.assertIn('PASS inactive strength', run_csharp(fixture, '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
