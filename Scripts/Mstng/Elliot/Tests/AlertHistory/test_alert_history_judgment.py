"""Exercise saved judgment rendering and optional-column reads, without MT5 UI."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, class_fixture, method, run_csharp, syntax

DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliotAlertHistory'
READER = ROOT / 'Include/Mstng/Database/Query/ZigZagElliotAlertHistoryReader.mqh'


def fixture():
    source = class_fixture(
        (DIRECTORY / 'ZigZagElliotAlertHistoryJudgment.mqh').read_text(encoding='utf-8-sig'),
        'ZigZagElliotAlertHistoryJudgment')
    source = source.replace('string names[] = {', 'string[] names = {')
    reader = READER.read_text(encoding='utf-8-sig')
    read = syntax(method(reader, 'readJudgment')).replace(', value.', ', ref value.')
    load = syntax(method(reader, 'loadJudgment'))
    columns = (READER.parent.parent / 'Core/SqliteTableColumns.mqh').read_text(encoding='utf-8-sig')
    check = syntax(method(columns, 'containsAll')).replace('string names[];', 'string[] names;')
    check = check.replace("StringSplit(fromRequired, ',', names)", "StringSplit(fromRequired, ',', out names)")
    load = load.replace('columns, fromError)', 'ref columns, ref fromError)')
    load = load.replace('fromSnapshot.alert.id, fromError)', 'fromSnapshot.alert.id, ref fromError)')
    load = load.replace('request, hasRow, fromError)', 'request, ref hasRow, ref fromError)')
    return r'''
using System;
using System.Globalization;
public class MqlApi {
 public const int PERIOD_D1=16408,PERIOD_H4=16388,PERIOD_H1=16385,PERIOD_M15=15,PERIOD_M5=5,INVALID_HANDLE=-1;
 public static int ArraySize<T>(T[] items){return items.Length;}
 public static string IntegerToString(long value){return value.ToString();}
 public static string DoubleToString(double value,int digits){return value.ToString("F"+digits,CultureInfo.InvariantCulture);}
 public static int StringFind(string text,string value){return text.IndexOf(value,StringComparison.Ordinal);}
 public static int StringSplit(string text,char separator,out string[] parts){parts=text.Split(separator);return parts.Length;}
}
public struct Warning { public string message;public string text(){return message ?? "H1値幅注意：未記録";} }
public struct ZigZagElliotAlertEntity {
 public Warning h1RangeWarning;
 public long id;
 public int isEntryEvaluated,isEntry,isJudge,isEntryCountMatch,signalCount,entryCount,isEntryWave,isEma200DistanceWithin;
 public int baseLongMediumRank,quoteLongMediumRank,baseMediumShortRank,quoteMediumShortRank;
 public string side,entryResult;
 public double spreadPips,closeEma200DiffPips,maxCloseEma200DiffPips;
}
public struct ZigZagElliotAlertTimeFrameEntity {
 public int timeFrame,isBuy,isEma200Buy,isEma200Sell,gmmaTrendCount,gmmaCrossCount;
 public string buySellLabel,latestElliotLabel;
}
public class Correction {public string originalDirection="SELL",correctedDirection="BUY";}
public class ZigZagElliotAlertHistorySnapshot {
 public ZigZagElliotAlertEntity alert;
 public Correction correction=new Correction();
 public string judgmentState="未記録",correctionStatus="UNRECORDED",strengthState="未記録";
 public bool originalAvailable;
 public ZigZagElliotAlertTimeFrameEntity[] originalTimeFrames=new ZigZagElliotAlertTimeFrameEntity[0];
 public ZigZagElliotAlertTimeFrameEntity[] correctedTimeFrames=new ZigZagElliotAlertTimeFrameEntity[0];
}
public class SqliteTableColumns : MqlApi {
 public static bool containsAll(string fromColumns,string fromRequired){
''' + check + r'''
 }
}
public class Reader : MqlApi {
 public string columns=",is_judge,is_entry_count_match,is_entry_wave,close_ema200_diff_pips,max_close_ema200_diff_pips,is_ema200_distance_within,";
 public object[] values={1,1,1,2.0,0.0,0};
 public int queries,finalized;public string query;
 public bool tableColumns(string table,ref string result,ref string error){result=columns;return true;}
 public int prepareIdQuery(string sql,long id,ref string error){queries++;query=sql;return 1;}
 public bool readNext(int request,ref bool hasRow,ref string error){hasRow=true;return true;}
 public void DatabaseFinalize(int request){finalized++;}
 public bool readIntValue(int request,int col,ref int value,bool flag){
  if(!(values[col] is int))return false;
  int next=(int)values[col];if(flag && next!=0 && next!=1)return false;
  value=next;return true;
 }
 public bool readDoubleValue(int request,int col,ref double value){
  if(!(values[col] is double))return false;
  double next=(double)values[col];if(double.IsNaN(next)||double.IsInfinity(next))return false;
  value=next;return true;
 }
 public void readJudgment(int fromRequest,ZigZagElliotAlertHistorySnapshot fromSnapshot){
''' + read + r'''
 }
 public bool loadJudgment(ZigZagElliotAlertHistorySnapshot fromSnapshot,ref string fromError){
''' + load + '\n}\n}\n' + source


class JudgmentDetailTests(unittest.TestCase):
    def test_saved_results_selected_analysis_and_missing_values(self):
        checks = r'''
public class Check : MqlApi {
 static void Has(string text,string expected){if(!text.Contains(expected))throw new Exception("Missing "+expected+" in "+text);}
 public static string Run(){
  var item=new ZigZagElliotAlertHistorySnapshot();
  item.alert.side="BUY";item.alert.entryResult="";
  string text=ZigZagElliotAlertHistoryJudgment.format(item);
  Has(text,"ENTRY：未評価");Has(text,"基本判定：未記録");
  Has(text,"H1値幅注意：未記録");
  item.alert.h1RangeWarning.message="注意：H1値幅大・同方向エントリー注意";
  Has(ZigZagElliotAlertHistoryJudgment.format(item),"注意：H1値幅大");
  Has(text,"現在足の波動判定：未評価");Has(text,"採用分析：未記録または不完全");
  item.judgmentState="取得済み";item.alert.isEntryEvaluated=1;item.alert.isEntry=1;
  item.alert.isJudge=1;item.alert.isEntryCountMatch=1;item.alert.isEntryWave=1;
  item.alert.signalCount=1;item.alert.entryCount=1;item.alert.entryResult="ENTRY";
  item.originalAvailable=true;item.correctionStatus="NONE";
  item.originalTimeFrames=new[]{new ZigZagElliotAlertTimeFrameEntity{
   timeFrame=PERIOD_M5,isBuy=1,buySellLabel="BUY",latestElliotLabel="3",gmmaTrendCount=2,gmmaCrossCount=4},
   new ZigZagElliotAlertTimeFrameEntity{timeFrame=PERIOD_H1,isEma200Buy=0,isEma200Sell=0}};
  text=ZigZagElliotAlertHistoryJudgment.format(item);
  Has(text,"ENTRY：成立");Has(text,"基本判定：合格");Has(text,"回数一致：合格 / 発生 1 / 対象 1");
  Has(text,"M5 GMMA：Trend 2 / Cross 4 / 個別合否未記録");
  Has(text,"H1 EMA200：方向不明・未記録");
  item.correctionStatus="APPLIED";
  item.correctedTimeFrames=new[]{new ZigZagElliotAlertTimeFrameEntity{
   timeFrame=PERIOD_M5,isBuy=0,buySellLabel="SELL",latestElliotLabel="5",gmmaTrendCount=-3,gmmaCrossCount=-2},
   new ZigZagElliotAlertTimeFrameEntity{timeFrame=PERIOD_H1,isEma200Buy=0,isEma200Sell=1}};
  text=ZigZagElliotAlertHistoryJudgment.format(item);
  Has(text,"採用分析：補正後");Has(text,"M5 5");Has(text,"H1 EMA200：SELL / 個別合否未記録");
  Has(text,"M5 GMMA：Trend -3 / Cross -2 / 個別合否未記録");
  item.strengthState="取得済み";item.alert.baseLongMediumRank=2;item.alert.quoteLongMediumRank=6;
  item.alert.baseMediumShortRank=3;item.alert.quoteMediumShortRank=7;
  text=ZigZagElliotAlertHistoryJudgment.format(item);
  Has(text,"通貨強弱：取得済み / 個別合否未記録");Has(text,"長中期 2/6 / 中短期 3/7");
  item.correctionStatus="INCOMPLETE";
  text=ZigZagElliotAlertHistoryJudgment.format(item);
  Has(text,"M5 GMMA：採用分析を特定できません");
  if(text.Contains("Trend 2"))throw new Exception("Fell back to original");
  item.alert.isEntry=0;item.alert.isEntryWave=0;item.alert.entryResult="ELLIOT_LABEL_REJECTED";
  text=ZigZagElliotAlertHistoryJudgment.format(item);
  Has(text,"ENTRY：未成立");Has(text,"現在足の波動判定：不合格");
  item.judgmentState="保存値不正";
  Has(ZigZagElliotAlertHistoryJudgment.format(item),"現在足の波動判定：保存値不正");
  item.alert.isEntryEvaluated=0;
  Has(ZigZagElliotAlertHistoryJudgment.format(item),"現在足の波動判定：未評価");
  if(ZigZagElliotAlertHistoryJudgment.format(item).Split('\n').Length!=15)throw new Exception("Row count");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture() + checks, '[Check]::Run()'))

    def test_optional_columns_are_atomic_and_do_not_block_legacy(self):
        checks = r'''
public class CheckRead {
 public static string Run(){
  var reader=new Reader();var item=new ZigZagElliotAlertHistorySnapshot();string error="";
  if(!reader.loadJudgment(item,ref error)||item.judgmentState!="取得済み"||item.alert.isJudge!=1
   ||reader.finalized!=1||!reader.query.EndsWith("WHERE id=?"))throw new Exception("Valid row");
  foreach(string name in reader.columns.Trim(',').Split(',')){
   var legacy=new Reader();legacy.columns=legacy.columns.Replace(","+name+",",",");
   if(!legacy.loadJudgment(item,ref error)||item.judgmentState!="未記録"||legacy.queries!=0)
    throw new Exception("Missing "+name);
  }
  for(int col=0;col<6;col++){
   var invalid=new Reader();invalid.values[col]=null;item.alert.isJudge=0;
   if(!invalid.loadJudgment(item,ref error)||item.judgmentState!="保存値不正"
     ||item.alert.isJudge!=0||invalid.finalized!=1)throw new Exception("Partial/null read "+col);
  }
  foreach(object invalidValue in new object[]{2,"1"}){
   reader.values[0]=invalidValue;
   reader.loadJudgment(item,ref error);
   if(item.judgmentState!="保存値不正")throw new Exception("Invalid flag");
  }
  reader=new Reader();reader.values[3]=double.NaN;reader.loadJudgment(item,ref error);
  if(item.judgmentState!="保存値不正")throw new Exception("NaN");
  reader.values[3]=-1.0;reader.loadJudgment(item,ref error);
  if(item.judgmentState!="保存値不正")throw new Exception("Negative distance");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture() + checks, '[CheckRead]::Run()'))


if __name__ == '__main__':
    unittest.main()
