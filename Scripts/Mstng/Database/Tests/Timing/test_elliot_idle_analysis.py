"""Exercise the indicator's idle price, tick, expiry and strength checks with a fixed clock."""
from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, run_csharp


def idle_fixture():
    source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotIdleAnalysis.mqh").read_text(encoding="utf-8-sig")
    body = source[source.index("class ElliotIdleAnalysis "):source.rindex("};")]
    body = body.replace("class ElliotIdleAnalysis ", "public class ElliotIdleAnalysis ").replace("public:", "").replace("private:", "").replace("::", ".")
    body = body.replace("const ", "").replace("&from", "from").replace(" *from", " from")
    body = body.replace("Elliot *", "Elliot ").replace("NULL", "null").replace("ENUM_TIMEFRAMES", "int")
    body = re.sub(r'    (\w+) (\w+)\[(\d*)\];', lambda m: f'    {m[1]}[] {m[2]}=new {m[1]}[{m[3] or "16384"}];', body)
    body = body.replace("TodayRate today(", "var today=new TodayRate(").replace("LossCut loss(", "var loss=new LossCut(")
    return re.sub(r'SymbolInfoTick\(symbol, (\w+)\)', r'SymbolInfoTick(symbol, out \1)', body)


class IdleAnalysisTests(unittest.TestCase):
    def test_closed_market_and_invalidation(self):
        source = "using System;\n" + idle_fixture() + r"""
 const int analysisTimer=0,workloadIdleReuse=1,SERIES_SYNCHRONIZED=2,CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED=0;
 class Logger{}
 class MarketContext {public string symbolName="USDJPY";public int timeFrame=1;}
 class Elliot {public MarketContext marketContext=new MarketContext();public long currentOhlcBarTime=1200;}
 class List {public Elliot[] data={new Elliot(),new Elliot()};public int Total(){return data.Length;}public Elliot At(int i){return data[i];}}
 class TodayRate {public TodayRate(MarketContext context){quotes++;}}
 class LossCut {public LossCut(MarketContext context){}public void setData(Elliot item,TodayRate rate){losses++;}}
 class ElliotAll {
  public MarketContext marketContext=new MarketContext();public bool isAnalysisSucceeded=true;
  public Elliot elliotCurrent=new Elliot();public List elliotList=new List();
  public CurrencyStrengthExecutionInfo currencyStrengthExecutionInfo=new CurrencyStrengthExecutionInfo();
  public Clock tradeTimeInfo=new Clock();public TodayRate todayRate;public LossCut lossCut;
 }
 class Clock {public long serverTime=1210;}
 class ElliotAnalysisUpdate {
  public bool timerMode=true;public int source=0;public long startBarTime=1200;
  public CurrencyStrengthExecutionInfo executionInfo=new CurrencyStrengthExecutionInfo();
 }
 class CurrencyStrengthExecutionInfo {
  public int status=3,currencyRankCount=8,targetM5BarTime=1200;
  public string calculationVersion="v",sourceMode="LIVE",sourceFileName="file";
  public bool longMediumGapDirectionFilterEnabled=false,mediumShortGapDirectionFilterEnabled=false,gapDirectionMailEnabled=false;
  public CurrencyStrengthRankGapDirectionInfo longMediumGapDirection=new CurrencyStrengthRankGapDirectionInfo(),
   mediumShortGapDirection=new CurrencyStrengthRankGapDirectionInfo();
  public Rank[] currencyRankInfos=new Rank[8]; public Pair pairRankInfo=new Pair();
  public bool isExactM5Bar(){return status==3;}public bool hasAllCurrencyRanks(){return currencyRankCount==8;}
 }
 public struct Rank {public string currencyName;public int longMediumTermAverageRank,mediumShortTermAverageRank;}
 class Pair {public int runId=7,updatedAt=11;public string baseCurrency="USD",quoteCurrency="JPY";}
 class CurrencyStrengthRankGapDirectionInfo {
  public bool waiting=false,enabled=false,currentAvailable=false,hasPrevious=false,lastChangeAvailable=false;
  public int direction=0,currentGap=0,previousGap=0,lastChangeBeforeGap=0,lastChangeAfterGap=0,targetM5BarTime=0,directionChangedAt=0;
 }
 public struct MqlTick {public long time_msc;public double bid,ask,last,volume_real;public int flags,volume;}
 public struct MqlRates {public int time,tick_volume,real_volume,spread;public double open,close,high,low;}
 static int quotes,losses;
 static class DrawWorkload {public static void recordOperation(int kind,ulong elapsed){}}
 static class ZigZagElliotAnalysisProfile {
  public static int getGmmaTrendLookback(){return 1000;}public static int getGmmaCrossLookback(){return 700;}
  public static int getGmmaShift(){return 0;}public static int getZigZagHighestMaxBars(){return 300;}
 }
 static class ElliotWithHigherUtil {public static int getBars(Logger log,Elliot higher,MarketContext market){return 1100;}}
 int MathMax(int a,int b){return Math.Max(a,b);}int MathMin(int a,int b){return Math.Min(a,b);}
 int ArraySize(Array array){return array.Length;}int ArrayResize(Array array,int count,int reserve){return count;}
 int ArrayCopy(Array to,Array src,int offset,int start,int count){Array.Copy(src,start,to,offset,count);return count;}
 ulong now=100;long clock=1210;int barCount=1250,changed=-1;bool sync=true,missing,midChange;
 ulong GetTickCount64(){return now;}ulong GetMicrosecondCount(){return now*1000;}
 long TimeCurrent(){return clock;}int Bars(string symbol,int tf){return barCount;}
 bool SeriesInfoInteger(string symbol,int tf,int what){return sync;}
 MqlTick quote=new MqlTick{time_msc=1210000,bid=100,ask=101};
 bool SymbolInfoTick(string symbol,out MqlTick result){result=quote;return true;}
 int CopyRates(string symbol,int frame,int start,int length,MqlRates[] output){
  for(int i=0;i<length;i++)output[i]=new MqlRates{time=i+10,high=frame+1};
  if(frame==60 && changed>=0 && changed<length)output[length-1-changed].high++;
  if(midChange)quote.time_msc++;
  if(missing){return length-1;}return length;
 }
 ElliotAll previous=new ElliotAll();ElliotAnalysisUpdate update=new ElliotAnalysisUpdate();
 bool test(bool processed=true){return tryReuse(update,processed,previous,new Logger());}
 static void check(bool valid,string reason){if(!valid)throw new Exception(reason);}
 public static string Run(){
  var item=new ElliotIdleAnalysis();item.previous.elliotList.data[1].marketContext.timeFrame=60;
  check(!item.test() && item.test() && quotes==1 && losses==1,"prime and refresh");
  item.now+=59999;check(item.test(),"reuse before deadline");item.now++;
  check(!item.test() && item.test(),"fixed deadline");
  item.now=80;check(!item.test() && item.test(),"clock rewind");
  item.changed=960;check(!item.test(),"upper frame GMMA history");
  item.changed=-1;check(!item.test() && item.test(),"prime after correction");
  item.barCount++;check(!item.test(),"history length");
  item.test();item.quote.ask++;check(!item.test(),"same millisecond price change");
  item.quote.time_msc++;check(!item.test(),"new tick");item.midChange=true;
  check(!item.test(),"race during validation");item.midChange=false;
  item.test();item.update.executionInfo.pairRankInfo.runId++;check(!item.test(),"rank run");
  item.update.executionInfo.pairRankInfo.runId--;item.test();
  item.update.executionInfo.currencyRankInfos[7].mediumShortTermAverageRank++;
  check(!item.test(),"rank value");item.update.executionInfo.currencyRankInfos[7].mediumShortTermAverageRank--;
  item.test();item.update.executionInfo.longMediumGapDirection.waiting=true;check(!item.test(),"rank wait");
  item.update.executionInfo.longMediumGapDirection.waiting=false;item.test();
  item.sync=false;check(!item.test(),"unsynchronized");item.sync=true;item.test();
  item.missing=true;check(!item.test(),"partial history");item.missing=false;item.test();
  check(!item.test(false),"unprocessed");item.test();item.update.source=1;check(!item.test(),"fallback");
  item.update.source=0;item.test();item.update.timerMode=false;check(!item.test(),"tester");
  item.update.timerMode=true;item.test();item.update.startBarTime+=60;check(!item.test(),"new bar");
  item.update.startBarTime-=60;item.test();item.clock++;check(!item.test(),"server time");
  item.clock--;item.test();item.previous.isAnalysisSucceeded=false;check(!item.test(),"failure");
  return "OK";
 }
}"""
        self.assertIn("OK", run_csharp(source, "[ElliotIdleAnalysis]::Run()"))


if __name__ == "__main__":
    unittest.main()
