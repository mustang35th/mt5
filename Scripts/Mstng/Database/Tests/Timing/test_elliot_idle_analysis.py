"""Exercise the indicator's idle price, tick, expiry and strength checks with a fixed clock."""
from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import gap_methods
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
    body = body.replace("datetime ", "long ")
    body = body.replace("ElliotUpdateResult ", "int ").replace("ENUM_DRAW_CHECK_DETAIL ", "int ")
    body = body.replace("Elliot *", "Elliot ").replace("NULL", "null").replace("ENUM_TIMEFRAMES", "int")
    body = re.sub(r'    (\w+) (\w+)\[(\d*)\];', lambda m: f'    {m[1]}[] {m[2]}=new {m[1]}[{m[3] or "4096"}];', body)
    body = body.replace("saved=new MqlRates[4096]", "saved=new MqlRates[0]").replace("ArrayResize(this.saved,", "ArrayResize(ref this.saved,")
    body = body.replace("sizeof(MqlRates)", "64")
    body = body.replace("ArrayFree(this.saved);", "ArrayFree(ref this.saved);")
    body = body.replace("TodayRate today(", "var today=new TodayRate(").replace("LossCut loss(", "var loss=new LossCut(")
    body += "static class ElliotIdleStrengthMatcher {" + extracted_methods(matcher, ("matches", "sameGap")) + "}"
    body += "static class GmmaUtil {" + extracted_methods(gmma, ("getRequiredBars",)) + "}"
    return re.sub(r'SymbolInfoTick\(symbol, (\w+)\)', r'SymbolInfoTick(symbol, out \1)', body)


class IdleAnalysisTests(unittest.TestCase):
    def test_closed_market_and_invalidation(self):
        source = "using System;\n" + idle_fixture() + r"""
 const int updateNormal=2,analysisTimer=0,workloadIdleReuse=1,SERIES_SYNCHRONIZED=2,CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED=0;
 const int idleMissMode=1,idleMissBar=2,idleMissPrevious=3,idleMissServer=4,idleMissStrength=5,idleMissTick=6,
  idleMissCapture=7,idleMissExpired=8,idleMissLimit=9,idleMissHistory=10,idleMissChanged=11,idleExtended=12,idleTimeReused=13,idleTimeRejected=14;
 class DrawSyncPolicy {public static ulong phase;public static ulong getDisplayShift(){return phase;}}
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
 class Clock {public long serverTime=1210;public void setData(long stamp){serverTime=stamp;}}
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
""" + gap_methods("isSameState") + r"""
  public bool waiting=false,enabled=false,currentAvailable=false,hasPrevious=false,lastChangeAvailable=false;
  public int direction=0,currentGap=0,previousGap=0,lastChangeBeforeGap=0,lastChangeAfterGap=0,targetM5BarTime=0,directionChangedAt=0;
 }
 public struct MqlTick {public long time_msc;public double bid,ask,last,volume_real;public int flags,volume;}
 public struct MqlRates {public int time,tick_volume,real_volume,spread;public double open,close,high,low;}
 static int quotes,losses;
 static int reason,misses,hits,bufferBars,extendedHits;
 static long requestedBars;
 static int[] measuredLengths,measuredFrames;
 static class DrawWorkload {
  public static void recordOperation(int kind,ulong elapsed){if(kind==workloadIdleReuse)hits++;}
  public static void recordCheck(int kind){
   if(kind==idleTimeReused || kind==idleTimeRejected)return;
   if(kind==idleExtended){extendedHits++;return;}
   reason=kind;misses++;
  }
  public static void recordIdleHistory(int[] frames,int[] lengths,int count,long total){
   requestedBars=total;measuredFrames=new int[count];measuredLengths=new int[count];
   Array.Copy(frames,measuredFrames,count);Array.Copy(lengths,measuredLengths,count);
  }
  public static void recordIdleBuffers(int saved,int working){bufferBars=Math.Max(bufferBars,saved+working);}
 }
 static class ZigZagElliotAnalysisProfile {
  public static int getGmmaTrendLookback(){return 1000;}public static int getGmmaCrossLookback(){return 700;}
  public static int getGmmaShift(){return 0;}public static int getZigZagHighestMaxBars(){return 300;}
 }
 static int required=1100;
 static int[] requested,available;
 static int blockMax,failCall,correctionFrame=60,lostSyncCall;
 static bool failedResize;
 static class ElliotWithHigherUtil {public static int getBars(Logger log,Elliot higher,MarketContext market){return requested==null?required:requested[market.timeFrame-1];}}
 static int MathMax(int a,int b){return Math.Max(a,b);}static int MathMin(int a,int b){return Math.Min(a,b);}
 static int resizeCalls,copyCalls,missingFrame,freeCalls;
 static void ArrayFree(ref MqlRates[] array){freeCalls++;array=new MqlRates[0];}
 static int ArraySize(Array array){return array.Length;}
 static int ArrayResize(ref MqlRates[] array,int count,int reserve){resizeCalls++;if(failedResize)return -1;Array.Resize(ref array,count);return count;}
 static int ArrayCopy(Array to,Array src,int offset,int start,int count){Array.Copy(src,start,to,offset,count);return count;}
 static ulong now=100;static long clock=1210;static int barCount=1250,changed=-1;static bool sync=true,missing,midChange;
 static ulong GetTickCount64(){return now;}static ulong GetMicrosecondCount(){return now*1000;}
 static long TimeCurrent(){return clock;}static int Bars(string symbol,int tf){return available==null?barCount:available[tf-1];}
 static bool SeriesInfoInteger(string symbol,int tf,int what){return sync;}
 static MqlTick quote=new MqlTick{time_msc=1210000,bid=100,ask=101};
 static bool midClock;
 static bool SymbolInfoTick(string symbol,out MqlTick result){result=quote;return true;}
 static int CopyRates(string symbol,int frame,int start,int length,MqlRates[] output){
  copyCalls++;
  blockMax=Math.Max(blockMax,length);
  check(length>0 && length<=4096 && start>=0 && start+length<=Bars(symbol,frame),"copy range");
  if(copyCalls==lostSyncCall)sync=false;
  if(copyCalls==failCall)return length-1;
  for(int i=0;i<length;i++)output[i]=new MqlRates{time=Bars(symbol,frame)-start-length+i+10,high=frame+1};
  if(frame==correctionFrame && changed>=start && changed<start+length)output[length-1-(changed-start)].high++;
  if(midClock)clock++;
  if(midChange)quote.time_msc++;
  if(missing || frame==missingFrame){return length-1;}return length;
 }
 ElliotAll previous=new ElliotAll();ElliotAnalysisUpdate update=new ElliotAnalysisUpdate();
 bool test(int expected=0,bool processed=true){
  int oldHits=hits,oldMisses=misses;
  bool reused=tryReuse(update,processed,previous,new Logger());
  if(reused){check(hits==oldHits+1 && misses==oldMisses,"exactly one hit");}
  else{check(misses==oldMisses+1 && hits==oldHits,"exactly one miss");}
  if(expected!=0){check(!reused && reason==expected,"reason "+expected+" got "+reason);}
  return reused;
 }
 void normalExpiry(){
  int before=extendedHits;
  now+=30000;check(test(),"ordinary hit");
  now+=30000;check(!test(idleMissExpired) && extendedHits==before,"ordinary expiry still forces analysis");
  finishUpdate(updateNormal);
 }
 void startExtended(){
  reset();check(!test(idleMissCapture),"prime ordinary period");
  normalExpiry();
  now+=30000;check(test(),"post-expiry validation");
  now+=30000;
 }
 static void check(bool valid,string reason){if(!valid)throw new Exception(reason);}
 public static string Run(){
  var item=new ElliotIdleAnalysis();item.previous.elliotList.data[1].marketContext.timeFrame=60;
  check(!item.test(idleMissCapture) && item.test() && quotes==1 && losses==1,"prime and refresh");
  check(resizeCalls==1 && copyCalls==4,"one allocation and one read per frame per attempt");
  item.finishUpdate(updateNormal);check(item.test(),"normal result keeps history");
  for(int result=0;result<9;result++){
   if(result==updateNormal){continue;}
   item.finishUpdate(result);check(!item.test() && item.test(),"reset after result "+result);
  }
  now+=59999;check(item.test(),"reuse before deadline");now++;
  check(!item.test(idleMissExpired) && item.test(),"fixed deadline");
  item.finishUpdate(updateNormal);
  now+=30000;check(item.test() && extendedHits==0,"ordinary part of extended period");
  now+=30000;check(item.test() && extendedHits==1,"extended hit at sixty seconds");
  now+=59999;check(item.test() && extendedHits==2,"reuse before extended deadline");
  now++;check(!item.test(idleMissExpired) && extendedHits==2,"fixed extended deadline");
  item.finishUpdate(1);check(!item.test(idleMissCapture),"failed reanalysis clears extension");
  item.normalExpiry();

  DrawSyncPolicy.phase=29000;item.startExtended();check(item.test(),"keep extension active");now+=30999;
  check(item.test(),"distributed expiry before boundary");now++;
  check(!item.test(idleMissExpired),"distributed expiry at 91 seconds");
  DrawSyncPolicy.phase=0;
  item.startExtended();quote.bid++;
  check(!item.test(idleMissTick),"same millisecond tick invalidates extension");item.normalExpiry();
  item.startExtended();changed=1001;
  check(!item.test(idleMissChanged),"corrected history in extended period");item.normalExpiry();changed=-1;
  item.startExtended();midChange=true;
  check(!item.test(idleMissTick),"mid-read change in extended period");midChange=false;
  check(!item.test(idleMissCapture),"discard interrupted extension");item.normalExpiry();
  item.startExtended();item.update.executionInfo.pairRankInfo.runId++;
  check(!item.test(idleMissStrength),"strength change during extension");item.update.executionInfo.pairRankInfo.runId--;
  check(!item.test(idleMissCapture),"discard after strength change");item.normalExpiry();
  item.startExtended();check(!item.test(idleMissBar,false),"new bar always analyzes");
  check(!item.test(idleMissCapture),"discard after unprocessed bar");item.normalExpiry();
  item.startExtended();clock++;
  check(!item.test(idleMissServer),"server clock advances during extension");clock--;
  check(!item.test(idleMissCapture),"discard after server time change");item.normalExpiry();
  item.startExtended();now+=30000;
  check(!item.test(idleMissExpired),"sixty-second validation gap cancels extension");item.normalExpiry();
  now+=30000;check(item.test(),"before partial rewind");now--;
  check(!item.test(idleMissExpired),"rewind within valid period");item.normalExpiry();
  now=80;check(!item.test(idleMissExpired) && item.test(),"clock rewind");
  copyCalls=0;changed=1001;check(!item.test(idleMissChanged),"upper frame GMMA history");
  item.finishUpdate(updateNormal);
  check(item.test() && copyCalls==4,"stable correction reuses the successful reanalysis");
  changed=-1;check(!item.test(idleMissChanged),"second correction");
  item.finishUpdate(1);check(!item.test(idleMissCapture) && item.test(),"failed reanalysis invalidates new history");
  changed=1;missingFrame=1;check(!item.test(idleMissHistory),"partial read after corrected upper frame");
  missingFrame=0;check(!item.test(idleMissCapture) && item.test(),"partial capture discarded");
  changed=-1;check(!item.test(idleMissChanged) && item.test(),"revert correction");
  barCount++;check(!item.test(idleMissChanged),"history length");
  item.test();quote.ask++;check(!item.test(idleMissTick),"same millisecond price change");
  quote.time_msc++;check(!item.test(idleMissTick),"new tick");midChange=true;
  check(!item.test(idleMissTick),"race during validation");midChange=false;
  item.test();item.update.executionInfo.pairRankInfo.runId++;check(!item.test(idleMissStrength),"rank run");
  item.update.executionInfo.pairRankInfo.runId--;item.test();
  item.update.executionInfo.currencyRankInfos[7].mediumShortTermAverageRank++;
  check(!item.test(),"rank value");item.update.executionInfo.currencyRankInfos[7].mediumShortTermAverageRank--;
  item.test();item.update.executionInfo.longMediumGapDirection.waiting=true;check(!item.test(),"rank wait");
  item.update.executionInfo.longMediumGapDirection.waiting=false;item.test();
  item.update.executionInfo.mediumShortGapDirection.lastChangeBeforeGap++;check(!item.test(),"gap history");
  item.update.executionInfo.mediumShortGapDirection.lastChangeBeforeGap--;item.test();
  item.update.executionInfo.sourceFileName="prior";check(!item.test(),"rank source");
  item.update.executionInfo.sourceFileName="file";item.test();
  sync=false;check(!item.test(idleMissHistory),"unsynchronized");sync=true;item.test();
  missing=true;check(!item.test(idleMissHistory),"partial history");missing=false;item.test();
  check(!item.test(idleMissBar,false),"unprocessed");item.test();item.update.source=1;check(!item.test(idleMissMode),"fallback");
  item.update.source=0;item.test();item.update.timerMode=false;check(!item.test(idleMissMode),"tester");
  item.update.timerMode=true;item.test();item.update.startBarTime+=60;check(!item.test(idleMissBar),"new bar");
  item.update.startBarTime-=60;item.test();
  quote.time_msc=1210000;item.reset();check(!item.test(idleMissCapture),"fresh snapshot");
  clock+=15;now+=15000;check(item.test() && item.previous.tradeTimeInfo.serverTime==clock,"only other symbols moved");
  clock+=15;now+=15000;check(item.test(),"thirty second boundary");
  clock++;now++;check(!item.test(idleMissServer),"advanced clock cannot extend snapshot");
  clock=1240;item.test();clock=1260;check(!item.test(idleMissServer),"new minute");
  clock=1239;check(!item.test(idleMissServer),"clock rollback");
  clock=1240;item.test();clock++;midClock=true;
  check(!item.test(idleMissServer) && item.previous.tradeTimeInfo.serverTime==1240,"clock changed during verification");
  midClock=false;quote.time_msc=1241000;check(!item.test(idleMissServer),"new quote prevents clock-only reuse");
  quote.time_msc=1210000;clock=1210;item.previous.tradeTimeInfo.serverTime=clock;item.test();item.previous.isAnalysisSucceeded=false;check(!item.test(idleMissPrevious),"failure");
  item.previous.isAnalysisSucceeded=true;
  var frames=new Elliot[8];
  for(int i=0;i<frames.Length;i++){frames[i]=new Elliot();frames[i].marketContext.timeFrame=i+1;}
  item.previous.elliotList.data=frames;
  required=2200;barCount=2500;resizeCalls=0;copyCalls=0;
  check(!item.test(idleMissCapture) && item.test() && requestedBars==16402,"reuse beyond old cap");
  check(measuredFrames[7]==8 && measuredLengths[7]==1002 && measuredLengths[0]==2200,"frame diagnostics");
  // USDJPY, 2026-12-04. Probe lengths in M1, M5, M15, H1, H4, D1, W1, MN1 order.
  requested=new int[]{2186,4958,7157,11130,25830,4310,871,300};
  available=new int[]{200000,100366,100122,100030,50642,14420,2915,672};
  item.reset();copyCalls=0;blockMax=0;bufferBars=0;correctionFrame=5;
  check(!item.test(idleMissCapture) && item.test() && copyCalls==38 && requestedBars==57245,
      "oldest to newest, eight frames");
  check(blockMax==4096 && bufferBars==57245+4096,"working buffer bound");
  check(measuredLengths[7]==672 && measuredLengths[6]==1002 && measuredLengths[4]==25830,"history clamps");
  foreach(int index in new int[]{25829,21734,21733,4096,4095,0}){
   changed=index;check(!item.test(idleMissChanged) && item.test(),"corrected bar "+index);
  }
  copyCalls=0;failCall=7;check(!item.test(idleMissHistory),"short read inside H4");
  failCall=0;check(!item.test(idleMissCapture) && item.test(),"discard partial snapshot");
  copyCalls=0;lostSyncCall=6;check(!item.test(idleMissHistory),"lost sync during H4");
  lostSyncCall=0;sync=true;check(!item.test(idleMissCapture) && item.test(),"sync restored");
  int[] savedRequested=requested,savedAvailable=available;
  requested=new int[]{11130,25830,4310,871,300};available=new int[]{100030,50642,14420,2915,672};
  item.previous.elliotList.data=new Elliot[5];Array.Copy(frames,item.previous.elliotList.data,5);item.reset();
  check(!item.test(idleMissCapture) && item.test() && requestedBars==42944,"H1 workload");
  // GBPJPY M5 on terminal 02. Include every frame, including the oldest H1 block.
  requested=new int[]{10319,10968,28430,15222,2919,1002,404};
  available=new int[]{100000,100000,100000,50000,14000,2900,404};
  item.previous.elliotList.data=new Elliot[7];Array.Copy(frames,item.previous.elliotList.data,7);
  item.reset();bufferBars=0;correctionFrame=3;changed=-1;
  check(!item.test(idleMissCapture) && item.test() && requestedBars==69264,"GBPJPY M5 reuse");
  check(bufferBars==69264+4096,"GBPJPY exact buffer");
  changed=28429;check(!item.test(idleMissChanged) && item.test(),"oldest H1 rate changed");
  changed=-1;check(!item.test(idleMissChanged) && item.test(),"restored H1 rate");
  requested=savedRequested;available=savedAvailable;item.previous.elliotList.data=frames;item.reset();
  requested[0]+=76113-57245;
  check(!item.test(idleMissCapture) && item.test() && requestedBars==76113,"GBPJPY M1 size fits");
  item.reset();requested[0]+=94209-76113;resizeCalls=0;copyCalls=0;
  for(int i=0;i<4;i++){now+=15000;check(!item.test(idleMissLimit),"history limit");item.finishUpdate(updateNormal);}
  check(requestedBars==94209 && resizeCalls==0 && copyCalls==0,"over-limit avoids allocation and rate copies");
  requested[0]--;failedResize=true;
  check(!item.test(idleMissHistory) && copyCalls==0,"allocation failure");
  failedResize=false;
  check(!item.test(idleMissCapture) && item.test() && requestedBars==94208,"resume at exact limit");
  // Use an actual minute boundary so neither attempt can start another snapshot.
  freeCalls=0;resizeCalls=0;clock+=60;now+=59999;
  check(!item.test(idleMissServer) && freeCalls==0,"temporary interruption retains allocation");
  now++;check(!item.test(idleMissServer) && freeCalls==1,"release inactive large cache");
  clock-=60;check(!item.test(idleMissCapture) && item.test() && resizeCalls==1,"rebuild after inactivity");
  return "OK";
 }
}"""
        self.assertIn("OK", run_csharp(source, "[ElliotIdleAnalysis]::Run()"))


if __name__ == "__main__":
    unittest.main()
