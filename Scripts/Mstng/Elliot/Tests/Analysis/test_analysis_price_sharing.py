"""Execute extracted MQL logic with series APIs substituted; no live MT5 benchmark."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def wrap(path, name, signature):
    body = method((ROOT / path).read_text(encoding='utf-8-sig'), name)
    body = body.replace('NULL', 'null').replace('::', '.').replace('__FUNCTION__', f'"{name}"')
    body = body.replace('datetime ', 'long ').replace('ZigZagPoint *', 'ZigZagPoint ')
    body = re.sub(r'(double|long) (\w+)\[\];', r'\1[] \2=new \1[0];', body)
    body = re.sub(r'ArrayResize\(([^,]+),', r'ArrayResize(ref \1,', body)
    body = body.replace('MqlRates older[];', 'MqlRates[] older=new MqlRates[0];')
    body = body.replace('missing, older)', 'missing, ref older)')
    body = body.replace('MqlRates combined[];', 'MqlRates[] combined=new MqlRates[0];')
    body = body.replace('ArraySwap(this.rates, combined)', 'ArraySwap(ref this.rates, ref combined)')
    body = body.replace('ArrayFree(this.rates)', 'ArrayFree(ref this.rates)')
    for array in ('high', 'low', 'highs', 'lows', 'prices', 'this.rates'):
        body = body.replace(', ' + array + ')', ', ref ' + array + ')')
    body = body.replace('copyHighLow(loaded, high, ref low)', 'copyHighLow(loaded, ref high, ref low)')
    body = body.replace('ratesTotal, barTimes)', 'ratesTotal, ref barTimes)')
    body = body.replace('count, rate, copied)', 'count, ref rate, ref copied)')
    body = body.replace('requiredCount, rateNew, copied, true)', 'requiredCount, ref rateNew, ref copied, true)')
    body = body.replace('count, rate)', 'count, ref rate)').replace('requiredCount, rateNew, true)', 'requiredCount, ref rateNew, true)')
    body = body.replace('ZigZagLogic zigZagLogic(', 'ZigZagLogic zigZagLogic=new ZigZagLogic(')
    body = body.replace('delete zigZagPoint;', 'zigZagPoint=null;')
    body = body.replace('                synchronized\n', '                ref synchronized\n')
    return 'public ' + signature + '{\n' + body + '\n}\n'


class AnalysisPriceSharingTests(unittest.TestCase):
    def test_shared_series_matches_legacy_and_expires_between_analyses(self):
        price = 'Include/Mstng/Elliot/ZigZag/ZigZagPriceData.mqh'
        logic = 'Include/Mstng/Elliot/ZigZag/ZigZagLogic.mqh'
        zigzag = 'Include/Mstng/Elliot/ZigZag/ZigZag.mqh'
        corrector = 'Include/Mstng/Elliot/Analysis/ZigZagCorrector.mqh'
        source = r'''
using System;
using System.Collections.Generic;
public struct MarketContext {public string symbolName;public int timeFrame;}
public struct MqlRates {public long time;public double high,low;}
public class Logger {public bool isDebugOutputEnabled(){return false;}public static string lastError; public void error(string name,string message){lastError=name+" "+message;}public void debug(string name,string message){}}
public class LogUtil {public static void printMethodStart(Logger log,string name){}public static void printMethodEnd(Logger log,string name,bool success){}}
public class Api {
 public const int SERIES_SYNCHRONIZED=1,Extremum=0,Peak=1,Bottom=-1;
 public static MqlRates[] live;public static int rateCalls,highCalls,lowCalls,timeCalls,partial,extraBars;public static bool fail,rollover,synchronized=true,failResize;
 public static int copiedTimes,priceBuffers,priceElements;
 public static int CopyTime(string symbol,int frame,int start,int count,ref long[] values){
  copiedTimes++;
  int size=Math.Min(count,live.Length-start);
  if(ArrayResize(ref values,size)!=size)return -1;
  for(int i=0;i<size;i++)values[i]=live[start+i].time;
  return size;
 }
 public static HashSet<object> series=new HashSet<object>();
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static void Reset(int count){
  live=new MqlRates[count];rateCalls=highCalls=lowCalls=timeCalls=partial=extraBars=0;fail=rollover=failResize=false;synchronized=true;
  for(int i=0;i<count;i++){live[i].time=1000000-i*60-(i>=10?172800:0);live[i].high=100+Math.Sin(i)*10;live[i].low=live[i].high-3;}
 }
 public static int Bars(string symbol,int frame){return live.Length+extraBars;}
 public static long iTime(string symbol,int frame,int shift){timeCalls++;return shift<live.Length?live[shift].time:0;}
 public static int iBarShift(string symbol,int frame,long time){for(int i=0;i<live.Length;i++)if(live[i].time<=time)return i;return -1;}
 public static int PeriodSeconds(int frame){return frame*60;}
 public static bool SeriesInfoInteger(string symbol,int frame,int key){return synchronized;}
 public static bool SeriesInfoInteger(string symbol,int frame,int key,ref long value){value=synchronized?1:0;return true;}
 public static void ResetLastError(){}public static int GetLastError(){return 0;}
 public static string StringFormat(string format,params object[] values){
  int index=0;return System.Text.RegularExpressions.Regex.Replace(format,"%[sd]",m=>values[index++].ToString());
 }
 public static int MathMin(int first,int second){return Math.Min(first,second);}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static bool ArrayGetAsSeries<T>(T[] values){return series.Contains(values);}
 public static bool ArraySetAsSeries<T>(T[] values,bool asSeries){if(asSeries)series.Add(values);else series.Remove(values);return true;}
 public static int ArrayResize<T>(ref T[] values,int count){
  if(typeof(T)==typeof(double)){priceBuffers++;priceElements+=count;}
  if(failResize)return -1;bool flag=series.Remove(values);Array.Resize(ref values,count);if(flag)series.Add(values);return count;
 }
 public static void ArrayFree<T>(ref T[] values){series.Remove(values);values=new T[0];}
 public static void ArrayInitialize<T>(T[] values,T value){for(int i=0;i<values.Length;i++)values[i]=value;}
 public static int lastStart,lastSize;
 public static bool ArraySwap(ref MqlRates[] first,ref MqlRates[] second){
  var temp=first;first=second;second=temp;return true;
 }
 public static int CopyRates(string symbol,int frame,int start,int count,ref MqlRates[] values){
  lastStart=start;lastSize=count;rateCalls++;if(fail)return -1;int size=Math.Min(count,live.Length-start);if(partial>0)size=Math.Min(size,partial);
  ArrayResize(ref values,size);Array.Copy(live,start,values,0,size);if(rollover)live[0].time+=60;return size;
 }
 static int CopyPrices(bool high,int start,int count,ref double[] values){
  if(fail)return -1;int size=Math.Min(count,live.Length-start);if(partial>0)size=Math.Min(size,partial);ArrayResize(ref values,size);
  for(int i=0;i<size;i++){int target=ArrayGetAsSeries(values)?i:size-1-i;values[target]=high?live[start+i].high:live[start+i].low;}return size;
 }
 public static int CopyHigh(string symbol,int frame,int start,int count,ref double[] values){highCalls++;return CopyPrices(true,start,count,ref values);}
 public static int CopyLow(string symbol,int frame,int start,int count,ref double[] values){lowCalls++;return CopyPrices(false,start,count,ref values);}
}
public class ZigZagPriceData : Api {
 MqlRates[] rates=new MqlRates[0];MarketContext marketContext;int loadedCount,availableBars,requestedCount,originalCount;
 bool observation;MqlRates currentBar,previousBar;string failure;
'''
        for name, signature in [
            ('beginObservation', 'void beginObservation(MqlRates fromCurrent,MqlRates fromPrevious)'),
            ('isFrozen', 'bool isFrozen()'), ('getFailure','string getFailure()'),
            ('extendHistory','bool extendHistory(int fromCount)'),
            ('canCorrectRange', 'bool canCorrectRange(int fromStart,int fromCount)'),
            ('clear', 'void clear()'), ('load', 'int load(MarketContext fromMarketContext,int fromCount)'),
            ('matches', 'bool matches(MarketContext fromMarketContext)'), ('isCurrent', 'bool isCurrent()'),
            ('hasRange', 'bool hasRange(int fromStart,int fromCount)'),
            ('copyHighLow', 'int copyHighLow(int fromCount,ref double[] fromHigh,ref double[] fromLow)'),
            ('findExtremum', 'int findExtremum(bool fromIsHigh,int fromStart,int fromCount,ref double fromRate,bool fromUseInitialRate=false)'),
            ('findMarketExtremum', 'static int findMarketExtremum(MarketContext fromMarketContext,bool fromIsHigh,int fromStart,int fromCount,ref double fromRate,ref int fromCopied,bool fromUseInitialRate=false)'),
            ('copyPrices', 'int copyPrices(bool fromIsHigh,int fromStart,int fromCount,ref double[] fromPrices)'),
            ('copyTimes', 'int copyTimes(int fromCount,ref long[] fromTimes)'), ('getTime', 'long getTime(int fromShift)')]:
            source += wrap(price, name, signature)
        source += r'''}
public class ZigZagLogic : Api {
 public MarketContext marketContext=new MarketContext{symbolName="USDJPY",timeFrame=1};Logger logger=new Logger();
 public int depth=12,deviation=5,backstep=3;double pointSize=0.001;
 public int fullSearches,checkedWindows;
 static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 public ZigZagLogic(){}
 public ZigZagLogic(MarketContext context,int depth,int deviation,int backstep){
  marketContext=context;this.depth=depth;this.deviation=deviation;this.backstep=backstep;
 }
 public double[] zigZagBuffer=new double[0];public int[] searchModeBuffer=new int[0];bool[] highMapBuffer=new bool[0],lowMapBuffer=new bool[0];
'''
        source += wrap(logic, 'calculate', 'int calculate(int fromRatesTotal,ZigZagPriceData fromPriceData=null)')
        # Count only production rescans, then verify each chosen index against the original reverse search.
        maps = wrap(logic, 'buildExtremumMaps', 'void buildExtremumMaps(double[] fromHigh,double[] fromLow,int fromRatesTotal)')
        for series, index, search in (('fromLow', 'lowestIndex', 'getLowestIndex'), ('fromHigh', 'highestIndex', 'getHighestIndex')):
            assignment = f'{index} = this.{search}('
            maps = maps.replace(assignment, 'fullSearches++;' + assignment)
            read = f'val = {series}[{index}];'
            compare = f'Check({index}==this.{search}({series},this.depth,shift),"{series} index");'
            maps = maps.replace(read, read + 'checkedWindows++;' + compare)
        source += maps
        source += wrap(logic, 'getHighestIndex', 'int getHighestIndex(double[] array,int fromDepth,int start)')
        source += wrap(logic, 'getLowestIndex', 'int getLowestIndex(double[] array,int fromDepth,int start)')
        source += r'''}
public class ZigZagPoint : Api {
 public ZigZagPoint(){}public ZigZagPoint(MarketContext context){}
 public double rate;public bool isPeak,isCorrect;public int barIndex;public long barTime,barTimeNext;
 public void setBarIndexAndTime(MarketContext context,int position){barIndex=position;barTime=iTime(context.symbolName,context.timeFrame,position);barTimeNext=position>0?iTime(context.symbolName,context.timeFrame,position-1):barTime+PeriodSeconds(context.timeFrame);}
 public override string ToString(){return "point";}public string toString(){return "point";}
}
public class Turns {
 public List<ZigZagPoint> items=new List<ZigZagPoint>();
 public int Total(){return items.Count;}
 public bool Add(ZigZagPoint point){items.Add(point);return true;}
}
public class ZigZag : Api {
 int depth=12,deviation=5,backstep=3;
 public Turns zigZagPointList=new Turns();
 void clearPoints(){zigZagPointList.items.Clear();}
 public MarketContext marketContext=new MarketContext{symbolName="USDJPY",timeFrame=1};Logger logger=new Logger();public ZigZagPriceData priceData;
'''
        source += wrap(zigzag, 'update', 'bool update(int fromMaxBars,ZigZagPriceData fromPriceData=null)')
        source += wrap(zigzag, 'isPeak', 'bool isPeak(int fromSearchMode)')
        source += wrap(zigzag, 'getCalculationTime', 'long getCalculationTime(long[] fromTimes,int fromShift)')
        source += wrap(zigzag, 'getZigZagHigh', 'bool getZigZagHigh(int start,int end,ZigZagPoint zigZagPoint)')
        source += wrap(zigzag, 'getZigZagLow', 'bool getZigZagLow(int start,int end,ZigZagPoint zigZagPoint)')
        source += wrap(zigzag, 'setZigZagExtremum', 'bool setZigZagExtremum(int fromStart,int fromEnd,ZigZagPoint fromPoint,bool fromIsHigh,string fromMethod)')
        source += wrap(zigzag, 'setPointTime', 'bool setPointTime(ZigZagPoint fromPoint,int fromPosition)')
        source += r'''}
public class PointList {public ZigZagPoint point;public ZigZagPoint At(int index){return point;}}
public class Corrector : Api {
 public MarketContext marketContext=new MarketContext{symbolName="USDJPY",timeFrame=1};Logger logger=new Logger();public ZigZagPriceData priceData;
 public PointList orgZigZagPointList=new PointList();public int targetIndex;
 int getCorrectIndex(ZigZagPoint point,int left,int right){return targetIndex;}
'''
        source += wrap(corrector, 'correctPoint', 'bool correctPoint(ZigZagPoint zigZagPointHigher)')
        source += r'''}
public class Fixture : Api {
 static MarketContext Context(){return new MarketContext{symbolName="USDJPY",timeFrame=1};}
 static void Same(ZigZagPoint first,ZigZagPoint second){Check(first.rate==second.rate && first.barIndex==second.barIndex && first.barTime==second.barTime && first.barTimeNext==second.barTimeNext,"point price/index/time parity");}
 public static string Run(){
  // 変更前の価格配列版で取得した全価格・探索方向の照合値。再利用、同値、ゼロ、負値を含む。
  var replay=new ZigZagLogic();
  var bytes=new System.IO.MemoryStream();
  var writer=new System.IO.BinaryWriter(bytes);
  for(int n=0;n<256;n++){
   int size=100+(n*73)%901;Reset(size);
   replay.depth=2+n%29;replay.backstep=n%replay.depth;
   for(int i=0;i<size;i++){
    int center=((i*97+n*43)^(i/3+n*79))%37;
    if(n%8==0)center=5;
    if(n%8==1)center=i;
    if(n%8==2)center=-i;
    live[i].high=center+(i%5);
    live[i].low=center-(i%7);
   }
   Check(replay.calculate(size)==size,"replay size");
   for(int i=0;i<size;i++){
    writer.Write(replay.zigZagBuffer[i]);writer.Write(replay.searchModeBuffer[i]);
   }
  }
  Check(replay.checkedWindows==272934 && replay.fullSearches==38195,"replay full scans "+replay.fullSearches);
  writer.Flush();
  string digest=BitConverter.ToString(System.Security.Cryptography.SHA256.Create().ComputeHash(bytes.ToArray()));
  Check(digest=="00-A8-A6-06-85-58-DB-90-85-82-D9-97-F2-1A-79-86-6C-28-47-E9-2B-B0-EE-E8-5F-EF-C3-49-7B-F1-F6-2A","ZigZag replay "+digest);

  Reset(1000);
  for(int i=0;i<live.Length;i++){live[i].high=4;live[i].low=-4;}
  var equal=new ZigZagLogic();
  Check(equal.calculate(1000)==1000 && equal.checkedWindows==1976 && equal.fullSearches==2,"latest equal prices");
  live[991].high=double.NaN;live[58].low=double.NaN;
  live[22].high=double.PositiveInfinity;live[3].low=double.NegativeInfinity;
  Check(equal.calculate(1000)==1000 && equal.checkedWindows==3952,"nonfinite price and repeated call");
  equal.depth=1;equal.backstep=0;
  Check(equal.calculate(1000)==1000 && equal.checkedWindows==5950,"single-bar windows");

  int legacyBuffers=0,legacyElements=0;
  var random=new Random(7281);
  for(int run=0;run<100;run++){
   Reset(30+run);for(int i=0;i<live.Length;i++){live[i].high=100+random.Next(0,10);live[i].low=live[i].high-random.Next(0,5);}
   var shared=new ZigZagPriceData();var oldLogic=new ZigZagLogic();var newLogic=new ZigZagLogic();
   int expected=oldLogic.calculate(1000),actual=newLogic.calculate(1000,shared);Check(expected==actual && actual==live.Length,"history clamp parity");
   for(int i=0;i<actual;i++)Check(oldLogic.zigZagBuffer[i]==newLogic.zigZagBuffer[i] && oldLogic.searchModeBuffer[i]==newLogic.searchModeBuffer[i],"ZigZag price and mode parity including ties");
   Check(rateCalls==1 && highCalls==1 && lowCalls==1,"shared calculation uses one rates request");
   long[] times=new long[0];ArraySetAsSeries(times,true);Check(shared.copyTimes(actual,ref times)==actual && times[10]==live[10].time,"series times include weekend gap");
   ArraySetAsSeries(times,false);shared.copyTimes(actual,ref times);Check(times[0]==live[actual-1].time,"chronological time order");
   foreach(bool high in new[]{true,false})foreach(int start in new[]{0,1,9}){
    var oldPoint=new ZigZagPoint();var newPoint=new ZigZagPoint();var oldZig=new ZigZag();var newZig=new ZigZag{priceData=shared};
    int before=priceBuffers,elements=priceElements;
    bool oldOk=high?oldZig.getZigZagHigh(start,20,oldPoint):oldZig.getZigZagLow(start,20,oldPoint);
    int copies=highCalls+lowCalls,reads=timeCalls;
    legacyBuffers+=priceBuffers-before;legacyElements+=priceElements-elements;before=priceBuffers;elements=priceElements;
    bool newOk=high?newZig.getZigZagHigh(start,20,newPoint):newZig.getZigZagLow(start,20,newPoint);
    Check(oldOk && newOk && highCalls+lowCalls==copies && timeCalls==reads+1,"addition reuses cached prices and time; freshness check only");Same(oldPoint,newPoint);
    Check(priceBuffers==before && priceElements==elements,"shared addition allocates no price buffer");
    var higher=new ZigZagPoint{barTime=live[20].time,barTimeNext=live[start].time};
    var oldCorrect=new Corrector();oldCorrect.orgZigZagPointList.point=new ZigZagPoint{isPeak=high};
    var newCorrect=new Corrector{priceData=shared};newCorrect.orgZigZagPointList.point=new ZigZagPoint{isPeak=high};
    Check(oldCorrect.correctPoint(higher),"legacy correction");copies=highCalls+lowCalls;reads=timeCalls;
    legacyBuffers+=priceBuffers-before;legacyElements+=priceElements-elements;before=priceBuffers;elements=priceElements;
    Check(newCorrect.correctPoint(higher) && copies==highCalls+lowCalls && reads==timeCalls,"correction reuses both prices and times");Same(oldCorrect.orgZigZagPointList.point,newCorrect.orgZigZagPointList.point);
    Check(priceBuffers==before && priceElements==elements,"shared correction allocates no price buffer");
   }
  }
  Check(legacyBuffers==1200 && legacyElements==20600,"legacy range copy counts");
  Reset(30);
  for(int i=0;i<live.Length;i++){live[i].high=-5;live[i].low=1005;}
  live[0].high=live[0].low=double.NaN;
  var prices=new ZigZagPriceData();Check(prices.load(Context(),20)==20,"edge case snapshot");
  var direct=new ZigZag{priceData=prices};var sample=new ZigZagPoint();
  Check(direct.getZigZagHigh(-1,20,sample) && double.IsNaN(sample.rate) && sample.barIndex==0,"first high NaN retained");
  Check(direct.getZigZagLow(0,20,sample) && double.IsNaN(sample.rate) && sample.barIndex==0,"first low NaN retained");
  Check(direct.getZigZagHigh(1,20,sample) && sample.rate==-5 && sample.barIndex==19,"oldest equal high");
  Check(direct.getZigZagLow(1,20,sample) && sample.rate==1005 && sample.barIndex==19,"oldest equal low");
  Check(direct.getZigZagHigh(19,17,sample) && sample.barIndex==19,"inverted range clamped to one");
  Check(!direct.getZigZagLow(19,21,sample) && sample.rate==-5 && sample.barIndex==19 && lowCalls==0,"no partial or fallback on addition");
  Check(Logger.lastError=="getZigZagLow Failed to copy low data. requested=2 copied=-1 error=0","shared failure log");
  partial=3;
  Check(!new ZigZag().getZigZagHigh(1,6,sample) && sample.rate==-5 && sample.barIndex==19,"partial high rejected");
  Check(Logger.lastError=="getZigZagHigh Failed to copy high data. requested=5 copied=3 error=0","partial copy log");
  partial=0;
  foreach(bool high in new[]{true,false}){
   var correction=new Corrector{priceData=prices};
   correction.orgZigZagPointList.point=new ZigZagPoint{isPeak=high};
   var span=new ZigZagPoint{barTime=live[19].time,barTimeNext=live[0].time};
   Check(correction.correctPoint(span) && correction.orgZigZagPointList.point.rate==(high?0:1000)
      && correction.orgZigZagPointList.point.barIndex==0,"correction retains original threshold and index");
   span.barTime=live[23].time;partial=2;
   Check(!correction.correctPoint(span) && correction.orgZigZagPointList.point.barIndex==0,"partial fallback rejected");
   partial=0;
  }
  live[0].time+=60;Check(!direct.getZigZagHigh(1,20,sample),"bar rollover rejects stale point");

  Reset(36);live[0].high=999;live[0].low=500;live[10].low=1;
  var priceData=new ZigZagPriceData();var legacy=new ZigZag();var current=new ZigZag();
  Check(legacy.update(36) && copiedTimes==1,"non-shared path still requests all times");
  Check(current.update(36,priceData) && rateCalls==1 && copiedTimes==1,"shared series supplies turn times");
  Check(legacy.zigZagPointList.Total()==current.zigZagPointList.Total(),"same turn count");
  bool weekend=false,latest=false;
  for(int i=0;i<legacy.zigZagPointList.Total();i++){
   var turn=current.zigZagPointList.items[i];var original=legacy.zigZagPointList.items[i];
   Same(turn,original);Check(turn.isPeak==original.isPeak,"same turn type");
   if(turn.barIndex==10)weekend=turn.barTimeNext==live[9].time;
   if(turn.barIndex==0)latest=turn.barTimeNext==live[0].time+60;
  }
  Check(weekend && latest,"actual adjacent bar across weekend and synthetic next time on latest");
  double[] highs=new double[0],lows=new double[0];
  foreach(bool highSeries in new[]{true,false})foreach(bool lowSeries in new[]{true,false}){
   ArraySetAsSeries(highs,highSeries);ArraySetAsSeries(lows,lowSeries);
   Check(priceData.copyHighLow(17,ref highs,ref lows)==17,"combined price copy");
   for(int i=0;i<17;i++){
    int highIndex=16-i,lowIndex=16-i;
    if(highSeries)highIndex=i;
    if(lowSeries)lowIndex=i;
    Check(highs[highIndex]==live[i].high && lows[lowIndex]==live[i].low,"independent high and low order");
   }
  }
  Check(priceData.copyHighLow(37,ref highs,ref lows)==-1,"oversized combined request");
  failResize=true;
  Check(priceData.copyHighLow(17,ref highs,ref lows)==-1,"combined copy allocation failure");
  failResize=false;
  live[34].time=live[33].time;
  Check(!legacy.update(36) && !current.update(36,priceData),"bad time outside turns still rejected");
  Check(legacy.zigZagPointList.Total()==0 && current.zigZagPointList.Total()==0,"no stale points after failure");

  Reset(30);var frozen=new ZigZagPriceData();var first=live[0];var previous=live[1];
  frozen.beginObservation(first,previous);
  live[0].high+=2;live[1].low-=4;
  var normal=new ZigZagLogic();var corrected=new ZigZagLogic();
  Check(normal.calculate(20,frozen)==20 && frozen.isFrozen(),"observation freezes its prices");
  double[] read=new double[0];ArraySetAsSeries(read,true);
  frozen.copyPrices(true,0,2,ref read);Check(read[0]==first.high,"OHLC and ZigZag see same high");
  frozen.copyPrices(false,0,2,ref read);Check(read[1]==previous.low,"previous bar retained");
  live[0].high+=25;live[0].low-=35;live[6].high+=10;fail=true;
  var frozenPoint=new ZigZagPoint();
  Check(new ZigZag{priceData=frozen}.getZigZagHigh(0,1,frozenPoint) && frozenPoint.rate==first.high,"direct scan uses frozen OHLC");
  Check(corrected.calculate(20,frozen)==20 && rateCalls==1,"correction never reloads prices");
  for(int j=0;j<20;j++)Check(normal.zigZagBuffer[j]==corrected.zigZagBuffer[j],"frozen ZigZag parity");
  Check(frozen.load(Context(),15)==15 && frozen.load(Context(),21)==0 && frozen.getFailure()!="","different ranges");
  Check(frozen.load(new MarketContext{symbolName="EURUSD",timeFrame=1},20)==0,"wrong symbol");
  var outside=new Corrector{priceData=frozen};outside.orgZigZagPointList.point=new ZigZagPoint{isPeak=true};
  Check(!outside.correctPoint(new ZigZagPoint{barTime=live[25].time,barTimeNext=live[20].time})
    && highCalls==0 && lowCalls==0 && !frozen.hasRange(0,21),"failed extension preserves original range");
  fail=false;Check(frozen.load(Context(),24)==24 && lastStart==20 && lastSize==4,"only older bars fetched");
  Check(frozen.getTime(0)==first.time && frozen.getTime(23)==live[23].time,"extension series order");
  frozen.copyPrices(true,0,24,ref read);
  Check(read[23]==live[23].high && read[6]!=live[6].high && read[0]==first.high,"preserve frozen data");
  Check(frozen.load(Context(),20)==20,"original count unchanged");
  Check(outside.correctPoint(new ZigZagPoint{barTime=live[25].time,barTimeNext=live[20].time})
    && lastStart==24 && lastSize==2 && highCalls==0 && lowCalls==0,"extend point correction once");
  Check(!frozen.canCorrectRange(29,2) && !frozen.hasRange(0,27),"no future or unavailable history");
  live[26].time=live[25].time;Check(frozen.load(Context(),27)==0 && !frozen.hasRange(0,27),"non-monotone join rejected");
  live[26].time-=60;rollover=true;
  Check(frozen.load(Context(),27)==0 && !frozen.hasRange(0,27),"rollover during extension");
  rollover=false;live[0].time-=60;
  extraBars=1;Check(frozen.load(Context(),20)==0,"history changed");extraBars=0;
  live[0].time+=60;Check(frozen.load(Context(),20)==0,"rollover");
  frozen.clear();Check(!frozen.isFrozen(),"observation released");
  Reset(30);frozen.beginObservation(live[0],live[1]);live[0].time+=60;
  Check(frozen.load(Context(),20)==0 && !frozen.isFrozen(),"rollover between OHLC and first load");
  Reset(30);partial=15;frozen.beginObservation(live[0],live[1]);
  Check(frozen.load(Context(),20)==15 && frozen.load(Context(),20)==15 && rateCalls==1,"same partial series");
  Reset(30);var cache=new ZigZagPriceData();Check(cache.load(Context(),20)==20,"load bounded range");
  var fallback=new Corrector{priceData=cache};fallback.orgZigZagPointList.point=new ZigZagPoint{isPeak=true};
  Check(fallback.correctPoint(new ZigZagPoint{barTime=live[25].time,barTimeNext=live[20].time}) && highCalls==1,"out-of-cache correction retains legacy fetch");
  Check(!cache.matches(new MarketContext{symbolName="GBPJPY",timeFrame=1}) && !cache.matches(new MarketContext{symbolName="USDJPY",timeFrame=5}),"symbol and timeframe isolation");
  var oldHigh=live[0].high;live[0].high+=100;double[] values=new double[0];ArraySetAsSeries(values,true);cache.copyPrices(true,0,1,ref values);Check(values[0]==oldHigh,"same-analysis immutable snapshot");
  Check(cache.load(Context(),20)==20,"new analysis reloads");cache.copyPrices(true,0,1,ref values);Check(values[0]==live[0].high && rateCalls==2,"next analysis sees fresh tick");
  Check(!cache.hasRange(-1,1) && !cache.hasRange(0,0) && !cache.hasRange(1,int.MaxValue) && cache.getTime(20)==0,"invalid ranges and overflow");
  extraBars=1;Check(!cache.isCurrent(),"history size change rejected");extraBars=0;live[0].time+=60;Check(!cache.isCurrent(),"new bar invalidates");
  rollover=true;Check(cache.load(Context(),20)==0 && !cache.hasRange(0,1),"rollover during copy clears previous data");
  rollover=false;fail=true;Check(cache.load(Context(),20)==0 && !cache.isCurrent(),"failed reload clears prior data");
  fail=false;partial=15;Check(cache.load(Context(),20)==15,"positive partial rates retained");
  var oldPartial=new ZigZagLogic();var newPartial=new ZigZagLogic();Check(oldPartial.calculate(20)==newPartial.calculate(20,cache),"partial history parity");
  live[4].time=live[3].time;Check(cache.load(Context(),20)==0,"duplicate/nonmonotonic times rejected");
  Reset(30);cache.load(Context(),20);failResize=true;Check(cache.copyPrices(true,0,2,ref values)==-1,"allocation failure is not stale success");failResize=false;
  cache.clear();Check(!cache.isCurrent() && !cache.hasRange(0,1),"explicit reset");Reset(0);Check(cache.load(Context(),20)==0,"empty history");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
