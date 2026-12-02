"""Exercise the extracted production loader with a controlled history provider."""
import unittest

from test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp, strength_fixture


LOADER = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/M5ObservationStrengthLoader.mqh'


class StrengthLoaderTests(unittest.TestCase):
    def test_cache_lifetime_refresh_boundaries_and_failed_history_visibility(self):
        source = LOADER.read_text(encoding='utf-8-sig')
        body = extracted_methods(source, ('update', 'reset'))
        body = body.replace('M5ObservationHistoryStrength strength;',
                            'M5ObservationHistoryStrength strength=new M5ObservationHistoryStrength();')
        body = body.replace('fullRefresh, changedStart, changed)', 'fullRefresh, ref changedStart, ref changed)')
        body = body.replace('delete this.strengthProvider;', 'this.strengthProvider.Dispose();')
        constructor = method(source, 'M5ObservationStrengthLoader').replace('NULL', 'null')
        fixture = 'using System;\n' + strength_fixture() + r'''
public class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
public class CurrencyStrengthCalculationProfile {
 public static bool isVoteWeightModeValid(int mode){return mode==0 || mode==1;}
}
public class ZigZagElliotConfig {
 public bool currencyStrengthEnabled=true,currencyStrengthDatabaseSplitByYear=true,currencyStrengthDatabaseUseCommonFolder=true;
 public int currencyStrengthDatabaseProfile=2,currencyStrengthVoteWeightMode=1;
 public string currencyStrengthDatabaseFileName="yearly.sqlite";
}
public class M5ObservationHistoryRecord {public long barTime=3600;public M5ObservationHistoryStrength strength;}
public class CurrencyStrengthRankDeltaHistoryProvider {
 public static int creates,disposes;public static bool constructedTester;
 public int[] points=new[]{1};public int startIndex,refreshes,reopens;public bool fail,forced;
 public long start,end;
 public CurrencyStrengthRankDeltaHistoryProvider(string file,bool split,bool common,int profile,int weight,bool tester,string baseCurrency,string quoteCurrency){
  if(file!="yearly.sqlite" || !split || !common || profile!=2 || weight!=1 || baseCurrency!="USD" || quoteCurrency!="JPY")throw new Exception("provider parameters");
  creates++;constructedTester=tester;
 }
 public bool refresh(long fromStart,long fromEnd,bool force,ref long changedStart,ref bool changed){
  refreshes++;start=fromStart;end=fromEnd;forced=force;return !fail;
 }
 public string getStatusText(){return "取得失敗（前回履歴を保持）";}
 public void reopenDatabase(){reopens++;}
 public void Dispose(){disposes++;}
}
public class Fixture {
 const int SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2,CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED=1;
 CurrencyStrengthRankDeltaHistoryProvider strengthProvider;ulong lastStrengthFullRefreshTick;
 ulong now=1000;string baseName="USD",quoteName="JPY";
 ulong GetTickCount64(){return now;}
 string SymbolInfoString(string symbol,int field){if(symbol!="USDJPY")throw new Exception("symbol");return field==1?baseName:quoteName;}
 long MathMax(long first,long second){return Math.Max(first,second);}
 long MathMin(long first,long second){return Math.Min(first,second);}
 int StringFind(string value,string search){return value.IndexOf(search,StringComparison.Ordinal);}
 string StringSubstr(string value,int start,int count){return value.Substring(start,count);}
 int ArraySize<T>(T[] values){return values.Length;}
 void applyStrengthPoint(int[] points,int start,long time,M5ObservationHistoryStrength strength){
  strength.runId=7;strength.barTime=time;strength.status="取得済み";strength.longMedium.valid=true;
 }
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
'''
        fixture += 'public Fixture(){' + constructor + '}\n' + body
        fixture += r'''
 public string Run(){
  var config=new ZigZagElliotConfig();var rows=new[]{new M5ObservationHistoryRecord()};
  update(config,"USDJPY",rows,3600,4500,4199,false);
  var provider=strengthProvider;
  Check(provider.start==3300 && provider.end==3900 && provider.forced,"include previous M5; cap to known time");
  Check(rows[0].strength.runId==7 && rows[0].strength.weightLabel=="加重","loaded ranks and display settings");
  Check(lastStrengthFullRefreshTick==1000,"initial full read clock");
  now=60999;update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(provider.end==4200 && !provider.forced && lastStrengthFullRefreshTick==1000,"exclusive end; tail read keeps full deadline");
  now=61000;update(config,"USDJPY",rows,3600,4500,9000,false);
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
  config.currencyStrengthEnabled=false;update(config,"USDJPY",rows,3600,4500,9000,false);
  Check(rows[0].strength.status=="無効" && provider.refreshes==reads,"disabled avoids read");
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
  reset();return "PASS strength loader lifecycle";
 }
}
'''
        self.assertIn('PASS strength loader lifecycle', run_csharp(fixture, '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
