"""Exercise the indicator's idle price, tick, expiry and strength checks with a fixed clock."""
from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods, run_csharp


def idle_fixture():
    folder = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Analysis"
    source = (folder / "ElliotIdleAnalysis.mqh").read_text(encoding="utf-8-sig")
    matcher = (folder / "ElliotIdleStrengthMatcher.mqh").read_text(encoding="utf-8-sig")
    gmma = (ROOT / "Include/Mstng/Oscillator/GmmaUtil.mqh").read_text(encoding="utf-8-sig")
    cache = (folder / "ElliotIdlePriceCache.mqh").read_text(encoding="utf-8-sig")
    body = source[source.index("class ElliotIdleAnalysis "):source.rindex("};")]
    body += cache[cache.index("class ElliotIdlePriceCache "):cache.rindex("};") + 1]
    body = body.replace("ElliotIdlePriceCache priceCache;", "ElliotIdlePriceCache priceCache=new ElliotIdlePriceCache();")
    body = body.replace("void reset()", "public void reset()").replace("bool matchesOrCapture(", "public bool matchesOrCapture(")
    body = body.replace("class ElliotIdleAnalysis ", "public class ElliotIdleAnalysis ").replace("public:", "").replace("private:", "").replace("::", ".")
    body = body.replace("const ", "").replace("&from", "from").replace(" *from", " from")
    body = body.replace("ElliotUpdateResult ", "int ")
    body = body.replace("Elliot *", "Elliot ").replace("NULL", "null").replace("ENUM_TIMEFRAMES", "int")
    body = re.sub(r'    (\w+) (\w+)\[(\d*)\];', lambda m: f'    {m[1]}[] {m[2]}=new {m[1]}[{m[3] or "16384"}];', body)
    body = body.replace("TodayRate today(", "var today=new TodayRate(").replace("LossCut loss(", "var loss=new LossCut(")
    body += "static class ElliotIdleStrengthMatcher {" + extracted_methods(matcher, ("matches", "sameGap")) + "}"
    body += "static class GmmaUtil {" + extracted_methods(gmma, ("getRequiredBars",)) + "}"
    return re.sub(r'SymbolInfoTick\(symbol, (\w+)\)', r'SymbolInfoTick(symbol, out \1)', body)


class IdleAnalysisTests(unittest.TestCase):
    def test_closed_market_and_invalidation(self):
        source = "using System;\n" + idle_fixture() + r"""
 const int updateNormal=2,analysisTimer=0,workloadIdleReuse=1,SERIES_SYNCHRONIZED=2,CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED=0;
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
 static int MathMax(int a,int b){return Math.Max(a,b);}static int MathMin(int a,int b){return Math.Min(a,b);}
 static int ArraySize(Array array){return array.Length;}static int ArrayResize(Array array,int count,int reserve){return count;}
 static int ArrayCopy(Array to,Array src,int offset,int start,int count){Array.Copy(src,start,to,offset,count);return count;}
 static ulong now=100;static long clock=1210;static int barCount=1250,changed=-1;static bool sync=true,missing,midChange;
 static ulong GetTickCount64(){return now;}static ulong GetMicrosecondCount(){return now*1000;}
 static long TimeCurrent(){return clock;}static int Bars(string symbol,int tf){return barCount;}
 static bool SeriesInfoInteger(string symbol,int tf,int what){return sync;}
 static MqlTick quote=new MqlTick{time_msc=1210000,bid=100,ask=101};
 static bool SymbolInfoTick(string symbol,out MqlTick result){result=quote;return true;}
 static int CopyRates(string symbol,int frame,int start,int length,MqlRates[] output){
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
  item.finishUpdate(updateNormal);check(item.test(),"normal result keeps history");
  for(int result=0;result<8;result++){
   if(result==updateNormal){continue;}
   item.finishUpdate(result);check(!item.test() && item.test(),"reset after result "+result);
  }
  now+=59999;check(item.test(),"reuse before deadline");now++;
  check(!item.test() && item.test(),"fixed deadline");
  now=80;check(!item.test() && item.test(),"clock rewind");
  changed=1001;check(!item.test(),"upper frame GMMA history");
  changed=-1;check(!item.test() && item.test(),"prime after correction");
  barCount++;check(!item.test(),"history length");
  item.test();quote.ask++;check(!item.test(),"same millisecond price change");
  quote.time_msc++;check(!item.test(),"new tick");midChange=true;
  check(!item.test(),"race during validation");midChange=false;
  item.test();item.update.executionInfo.pairRankInfo.runId++;check(!item.test(),"rank run");
  item.update.executionInfo.pairRankInfo.runId--;item.test();
  item.update.executionInfo.currencyRankInfos[7].mediumShortTermAverageRank++;
  check(!item.test(),"rank value");item.update.executionInfo.currencyRankInfos[7].mediumShortTermAverageRank--;
  item.test();item.update.executionInfo.longMediumGapDirection.waiting=true;check(!item.test(),"rank wait");
  item.update.executionInfo.longMediumGapDirection.waiting=false;item.test();
  item.update.executionInfo.mediumShortGapDirection.lastChangeBeforeGap++;check(!item.test(),"gap history");
  item.update.executionInfo.mediumShortGapDirection.lastChangeBeforeGap--;item.test();
  item.update.executionInfo.sourceFileName="prior";check(!item.test(),"rank source");
  item.update.executionInfo.sourceFileName="file";item.test();
  sync=false;check(!item.test(),"unsynchronized");sync=true;item.test();
  missing=true;check(!item.test(),"partial history");missing=false;item.test();
  check(!item.test(false),"unprocessed");item.test();item.update.source=1;check(!item.test(),"fallback");
  item.update.source=0;item.test();item.update.timerMode=false;check(!item.test(),"tester");
  item.update.timerMode=true;item.test();item.update.startBarTime+=60;check(!item.test(),"new bar");
  item.update.startBarTime-=60;item.test();clock++;check(!item.test(),"server time");
  clock--;item.test();item.previous.isAnalysisSucceeded=false;check(!item.test(),"failure");
  return "OK";
 }
}"""
        self.assertIn("OK", run_csharp(source, "[ElliotIdleAnalysis]::Run()"))


if __name__ == "__main__":
    unittest.main()
