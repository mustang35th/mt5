"""Exercise the extracted production loader with a controlled history provider."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Panel.test_currency_strength_rank_display import pair_fixture, panel_text_fixture, read_settings_fixture
from Common.rank_history_fixture import adapt_delta_cache
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp, strength_fixture
from Common.test_m5_observation_history_reader import m5_bar_time_fixture, pragma_read_fixture, resolve_refresh_intervals


LOADER = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Observation/Read/M5ObservationStrengthLoader.mqh'
PROVIDER = ROOT / 'Include/Mstng/Strength/Rank/CurrencyStrengthRankDeltaHistoryProvider.mqh'


class StrengthLoaderTests(unittest.TestCase):
    def test_provider_notifies_metadata_only_when_requested_and_detects_deletion(self):
        source = re.sub(r'\)\s*const\s*\{', ') {', PROVIDER.read_text(encoding='utf-8-sig'))
        methods = extracted_methods(source, ('lowerBound', 'sameDisplay', 'replaceRange',
                                             'fail', 'getStatusText', 'getBaseStatusText'))
        methods = adapt_delta_cache(methods)
        methods = methods.replace('bool fromChanged,', 'ref bool fromChanged,')
        methods = methods.replace('long fromChangedStartM5Time,', 'ref long fromChangedStartM5Time,')
        methods = methods.replace('ArrayResize(this.points,', 'ArrayResize(ref this.points,')
        point = PROVIDER.with_name("CurrencyStrengthPairRankPoint.mqh").read_text(encoding="utf-8-sig")
        comparisons = extracted_methods(point.replace(") const {", ") {"), ("isSameDisplay", "isSame"))
        fixture = r'''
using System;
public struct CurrencyStrengthPairRankPoint {
 public long m5BarTime,runId,updatedAt;
 public string sourceMode;
 public int baseLongMediumTermAverageRank,quoteLongMediumTermAverageRank,
  baseMediumShortTermAverageRank,quoteMediumShortTermAverageRank;
''' + comparisons + r'''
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
        database = (ROOT / "Include/Mstng/Database/SqliteDatabase.mqh").read_text(encoding="utf-8-sig")
        version = method(database, "readDataVersion").replace("SqlitePragma::read(", "read(")
        version = version.replace('", version);', '", ref version);')
        body = body.replace("year, exists", "year, ref exists").replace("SqliteDatabase.readDataVersion", "readDataVersion")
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
 void ResetLastError(){}
 int GetLastError(){return 0;}
''' + pragma_read_fixture() + r'''
 long readDataVersion(int fromHandle){''' + version + r'''}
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
        body = extracted_methods(source, ('update', 'reset', 'needsFullRefresh', 'prepareStrength', 'ensureProvider', 'handleRefreshFailure'))
        body = body.replace('M5ObservationStrengthMapper.applyStrengthPoint(', 'applyStrengthPoint(')
        body = body.replace('fullRefresh, changedStart, changed)', 'fullRefresh, ref changedStart, ref changed)')
        body = body.replace('delete this.strengthProvider;', 'this.strengthProvider.Dispose();')
        body = body.replace('CurrencyStrengthReadSettings settings;', 'var settings=new CurrencyStrengthReadSettings();')
        body = body.replace("CurrencyStrengthPairInfo pair;", "var pair=new CurrencyStrengthPairInfo();")
        constructor = method(source, 'M5ObservationStrengthLoader').replace('NULL', 'null')
        observation = extracted_methods(PROVIDER.read_text(encoding='utf-8-sig'), ('refreshForObservation',))
        observation = observation.replace('long fromChangedStartM5Time, bool fromChanged)', 'ref long fromChangedStartM5Time, ref bool fromChanged)')
        observation = observation.replace('fromTargetM5Time, sameConnection)', 'fromTargetM5Time, ref sameConnection)')
        observation = observation.replace('fromForce, fromChangedStartM5Time, fromChanged, true, fromCacheStartM5Time)', 'fromForce, ref fromChangedStartM5Time, ref fromChanged, true, fromCacheStartM5Time)')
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
public class M5ObservationSummary {
 public static int timeReads;
 long time=3600;
 public long barTime {get{timeReads++;return time;} set{time=value;}}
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
 public bool refresh(long fromStart,long fromEnd,bool force,ref long changedStart,ref bool changed,bool includeMetadata,long recheck){if(recheck!=fromStart)throw new Exception("previous M5");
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
CurrencyStrengthRankDeltaHistoryProvider strengthProvider;ulong lastStrengthFullRefreshTick;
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
var strength=new M5ObservationHistoryStrength();
  var rows=new[]{new M5ObservationSummary{barTime=3600},new M5ObservationSummary{barTime=3900}};
  update(config,"USDJPY",rows[1].barTime,3900,strength);
  var provider=strengthProvider;
  provider.version=2;
  now++;update(config,"USDJPY",rows[1].barTime,3900,strength);
  Check(provider.refreshes==2,"new version");
  now++;update(config,"USDJPY",rows[1].barTime,3900,strength);
  Check(provider.refreshes==2 && DrawWorkload.skips==1,"skip range query");
strength=new M5ObservationHistoryStrength();
  now++;update(config,"USDJPY",rows[1].barTime,3900,strength);
Check(provider.refreshes==2 && strength.runId==7,"replaced selection reuses cached points");
  now=61000;update(config,"USDJPY",rows[1].barTime,3900,strength);
  Check(provider.refreshes==3 && provider.forced,"periodic read never postponed");
now++;update(config,"USDJPY",rows[0].barTime,4200,strength);
Check(provider.refreshes==4 && provider.start==3300 && provider.end==3600,"move back");
now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
Check(provider.refreshes==5 && provider.start==3600 && provider.end==3900,"move forward");
provider.version++;now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  provider.sameConnection=false;now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  Check(provider.refreshes==7,"new handle with same version");
  provider.sameConnection=true;provider.version=0;
  now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  provider.version=2;now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  Check(provider.refreshes==10,"unavailable version prevents reuse until next successful read");
  provider.version++;provider.updateDuringRead=true;
  now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  Check(provider.refreshes==12,"concurrent commit detected next poll");
  Util.tester=true;now++;update(config,"USDJPY",rows[1].barTime,4200,strength);
  Check(provider.refreshes==13 && provider.forced && DrawWorkload.skips==2,"tester always refreshes");
  reset();return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_cache_lifetime_refresh_boundaries_and_failed_history_visibility(self):
        fixture = self.loader_fixture() + r'''
 public string Run(){
var strength=new M5ObservationHistoryStrength();
  var config=new ZigZagElliotConfig();var rows=new[]{new M5ObservationSummary()};
  update(config,"USDJPY",rows[0].barTime,4199,strength);
  var provider=strengthProvider;
  Check(provider.start==3300 && provider.end==3600 && provider.forced,"include previous M5; cap to known time");
  Check(strength.runId==7 && strength.weightLabel=="加重","loaded ranks and display settings");
  Check(lastStrengthFullRefreshTick==1000,"initial full read clock");
  now=60999;update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(provider.end==3600 && !provider.forced && lastStrengthFullRefreshTick==1000,"selected point; tail read keeps full deadline");
  now=61000;update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(provider.forced && lastStrengthFullRefreshTick==61000,"60-second full refresh");
  Util.tester=true;now++;update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(provider.forced && Object.ReferenceEquals(provider,strengthProvider),"tester full refresh reuses provider");
  Util.tester=false;provider.fail=true;now++;
  update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(strength.status=="取得失敗" && strength.runId==0 && !strength.longMedium.valid,"failed read hides old values and removes retention suffix");
  Check(lastStrengthFullRefreshTick==0 && provider.reopens==1,"failure schedules full retry and reopens");
  provider.fail=false;now++;update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(provider.forced && strength.runId==7,"full recovery");
  int reads=provider.refreshes;
  update(config,"USDJPY",rows[0].barTime,100,strength);
  Check(provider.refreshes==reads && strength.runId==0,"empty known range does not expose cache");
  config.currencyStrengthVoteWeightMode=0;
  config.currencyStrengthEnabled=false;update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(strength.status=="無効" && provider.refreshes==reads,"disabled avoids read");
  Check(strength.weightLabel=="均等","uniform label");
  config.currencyStrengthVoteWeightMode=1;
  config.currencyStrengthEnabled=true;quoteName="USD";update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(strength.status=="対象外" && provider.refreshes==reads,"same currency rejected");
  quoteName="";update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(strength.status=="対象外","missing currency rejected");
  quoteName="JPY";config.currencyStrengthVoteWeightMode=99;update(config,"USDJPY",rows[0].barTime,9000,strength);
  Check(strength.status=="設定エラー" && provider.refreshes==reads,"invalid configuration avoids read");
  reset();reset();Check(strengthProvider==null && lastStrengthFullRefreshTick==0 && CurrencyStrengthRankDeltaHistoryProvider.disposes==1,"reset is idempotent");
  config.currencyStrengthVoteWeightMode=1;Util.tester=true;now++;
rows[0].barTime=300;update(config,"USDJPY",rows[0].barTime,900,strength);
  Check(CurrencyStrengthRankDeltaHistoryProvider.creates==2 && CurrencyStrengthRankDeltaHistoryProvider.constructedTester,"reset recreates provider using current tester context");
  Check(strengthProvider.start==300 && strengthProvider.end==300 && strengthProvider.forced,"lower bound and first full read after reset");
reset();return "PASS";
}
}
'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_summary_does_not_hold_strength_and_only_selected_time_is_read(self):
        data = (ROOT / 'Include/Mstng/Database/Query/ZigZagElliotM5ObservationHistoryData.mqh').read_text(encoding='utf-8-sig')
        summary, detail = data.split('struct M5ObservationSummary {', 1)[1].split('struct M5ObservationHistoryRecord :', 1)
        self.assertNotIn('M5ObservationHistoryStrength', summary)
        self.assertIn('M5ObservationHistoryStrength strength;', detail)
        fixture = self.loader_fixture() + r'''
public string Run(){
var config=new ZigZagElliotConfig();
var strength=new M5ObservationHistoryStrength();
var rows=new M5ObservationSummary[2000];
for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationSummary{barTime=300+i*300};
M5ObservationSummary.timeReads=0;
Check(update(config,"USDJPY",rows[999].barTime,600000,strength),"initial refresh");
Check(M5ObservationSummary.timeReads==1 && strength.barTime==300000,"selected row only");
Check(strengthProvider.start==299700 && strengthProvider.end==300000,"two M5 points");
config.currencyStrengthEnabled=false;update(config,"USDJPY",rows[999].barTime,600000,strength);
Check(strength.runId==0 && !strength.longMedium.valid,"disabled clears prior ranks");
reset();return "PASS";
}
}
'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
