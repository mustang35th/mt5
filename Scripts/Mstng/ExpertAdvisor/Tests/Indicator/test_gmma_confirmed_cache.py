"""Run production GMMA/cache methods with counted CopyBuffer substitutes."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp


class ConfirmedGmmaCacheTests(unittest.TestCase):
    def test_results_invalidation_failures_and_copy_volume(self):
        folder = ROOT / 'Include/Mstng/Oscillator'
        gmma = (folder / 'Gmma.mqh').read_text(encoding='utf-8-sig')
        cache = (folder / 'GmmaConfirmedBarCache.mqh').read_text(encoding='utf-8-sig')
        util = (folder / 'GmmaUtil.mqh').read_text(encoding='utf-8-sig')

        def wrap(source, name, signature):
            body = method(source.replace('static ENUM_GMMA_TREND getGmmaTrend',
                                         'static int getGmmaTrend'), name)
            body = re.sub(r'\bconst\s+', '', body).replace('NULL', 'null').replace('::', '.')
            body = re.sub(r'\bGmmaConfirmedBarCache\s*\*', 'GmmaConfirmedBarCache ', body)
            body = re.sub(r'double (\w+)\[\];', r'double[] \1=new double[0];', body)
            body = body.replace('GmmaConfirmedBarCacheKey cacheKey;',
                                'GmmaConfirmedBarCacheKey cacheKey=new GmmaConfirmedBarCacheKey();')
            body = re.sub(r'ArrayFree\((this\.\w+)\)', r'ArrayFree(ref \1)', body)
            body = re.sub(r'ArrayResize\((this\.\w+),', r'ArrayResize(ref \1,', body)
            body = re.sub(r'(CopyBuffer\([^;]+?, )(ema\w+Buffer)(\))', r'\1ref \2\3', body)
            body = body.replace('ema30Buffer, ema60Buffer, fromTrendCount, fromCrossCount)',
                                'ema30Buffer, ema60Buffer, ref fromTrendCount, ref fromCrossCount)')
            return 'public ' + signature + '{\n' + body + '\n}\n'

        history = (ROOT / 'Include/Mstng/Oscillator/OscillatorHistory.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public enum ENUM_GMMA_TREND {GMMA_TREND_NON=0,GMMA_TREND_BUY=1,GMMA_TREND_SELL=2}
public class OscillatorHistory : Api {
 public static int resolveBars(MarketContext fromMarketContext,int fromAvailableBars){
''' + method(history, 'resolveBars') + r'''}
}
public class Api {
 public const int PERIOD_M5=5,PERIOD_M1=1;public const double EMPTY_VALUE=double.MaxValue;
 public const string __FUNCTION__="test";
 public const ENUM_GMMA_TREND GMMA_TREND_NON=ENUM_GMMA_TREND.GMMA_TREND_NON,GMMA_TREND_BUY=ENUM_GMMA_TREND.GMMA_TREND_BUY,GMMA_TREND_SELL=ENUM_GMMA_TREND.GMMA_TREND_SELL;
 public static double[] data30,data60;public static int history=2000,calculated=2000,handle30=30,failHandle=-1,failAbove,partial=0,copies,volume;
 public static long barTime=3600;public static bool crossBar;
 public static double MathMin(double a,double b){return Math.Min(a,b);}public static double MathMax(double a,double b){return Math.Max(a,b);}
 public static int MathAbs(int value){return Math.Abs(value);}public static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize(ref double[] values,int count){Array.Resize(ref values,count);return count;}
 public static void ArrayFree(ref double[] values){values=new double[0];}
 public static void ArraySetAsSeries(double[] values,bool series){}
 public static int barReads;public static int Bars(string symbol,int frame){barReads++;return history;}public static int BarsCalculated(int handle){return calculated;}
 public static long iTime(string symbol,int frame,int shift){return barTime;}
 public static void ResetLastError(){}public static int GetLastError(){return 4807;}
 public static string StringFormat(string format,params object[] values){return format;}
 public static int CopyBuffer(int handle,int index,int shift,int count,ref double[] output){
  copies++;volume+=count;if(handle==failHandle || (failAbove>0 && count>failAbove))return -1;
  var input=handle==handle30?data30:data60;int copied=count;if(partial>0)copied=Math.Min(partial,copied);
  output=new double[copied];Array.Copy(input,shift,output,0,copied);
  if(crossBar){barTime+=300;crossBar=false;}return copied;
 }
}
public class Logger {public void error(string scope,string text){}}
public class MarketContext {public string symbolName="CHFJPY";public int timeFrame=5;}
public class ZigZagElliotAnalysisProfile {
 public static int limit=1000,trendLimit,crossLimit;
 public static int getGmmaTrendLookback(){return trendLimit>0?trendLimit:limit;}
 public static int getGmmaCrossLookback(){return crossLimit>0?crossLimit:limit;}public static int getGmmaShift(){return 0;}
}
public struct GmmaConfirmedBarCacheKey {
 public string symbolName;public long barTime;
 public int requestedBars,historyBars,trendLookback,crossLookback,ema30Handle,ema60Handle,ema30Calculated,ema60Calculated;
}
public class GmmaConfirmedBarCache : Api {
 bool ready;GmmaConfirmedBarCacheKey key;double[] ema30Values=new double[0],ema60Values=new double[0];int trendCount,crossCount;
'''
        for name, signature in (
                ('invalidate', 'void invalidate()'),
                ('getProbeCount', 'int getProbeCount(GmmaConfirmedBarCacheKey fromKey)'),
                ('read', 'bool read(double[] fromEma30,double[] fromEma60,ref int fromTrendCount,ref int fromCrossCount)'),
                ('save', 'void save(GmmaConfirmedBarCacheKey fromKey,double[] fromEma30,double[] fromEma60,int fromTrendCount,int fromCrossCount)')):
            fixture += wrap(cache, name, signature)
        fixture += '''}
public class GmmaHandlePool {public GmmaConfirmedBarCache cache=new GmmaConfirmedBarCache();public GmmaConfirmedBarCache getConfirmedM5Cache(){return cache;}}
public class GmmaUtil : Api {
'''
        fixture += wrap(util, 'getRequiredBars', 'static int getRequiredBars(int fromTrendLookback,int fromCrossLookback,int fromShift)')
        fixture += wrap(util, 'getGmmaTrend', 'static ENUM_GMMA_TREND getGmmaTrend(double ema30Before,double ema30Current,double ema60Before,double ema60Current)')
        fixture += '''}
public class Gmma : Api {
 public MarketContext marketContext=new MarketContext();public GmmaHandlePool gmmaHandlePool;
 public int ema30Handle=30,ema60Handle=60;Logger logger=new Logger();
 void initializeMarketContext(MarketContext context){marketContext=context;}bool ensureInitialized(MarketContext context){return true;}
'''
        for name, signature in (
                ('getAnalysisValues', 'bool getAnalysisValues(MarketContext fromMarketContext,ref int fromTrendCount,ref int fromCrossCount,ref double fromEma30Value,ref double fromEma60Value,int fromShift=-1,int fromAvailableBars=-1)'),
                ('calculateTrendCount', 'int calculateTrendCount(double[] fromEma30Buffer,double[] fromEma60Buffer,int fromMaxCheck)'),
                ('calculateCrossCount', 'int calculateCrossCount(double[] fromEma30Buffer,double[] fromEma60Buffer,int fromMaxCheck)'),
                ('isPlus', 'bool isPlus(double ema30,double ema60)')):
            fixture += wrap(gmma, name, signature)
        fixture += r'''
}
public class Fixture : Api {
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 static string Read(Gmma reader,int shift=1){int trend=99,cross=99;double first=99,second=99;
  bool ok=reader.getAnalysisValues(reader.marketContext,ref trend,ref cross,ref first,ref second,shift);
  if(!ok)Check(trend==0&&cross==0&&first==0&&second==0,"failure output cleared");
  return ok+"|"+trend+"|"+cross+"|"+first+"|"+second;
 }
 // Independent full-range acquisition, using the unchanged production count functions.
 static string ReadFull(Gmma reader,int shift=1){
  int trendLimit=ZigZagElliotAnalysisProfile.getGmmaTrendLookback(),crossLimit=ZigZagElliotAnalysisProfile.getGmmaCrossLookback();
  int count=Math.Min(Math.Max(trendLimit,crossLimit)+1,history-shift);
  double[] first=new double[count],second=new double[count];Array.Copy(data30,shift,first,0,count);Array.Copy(data60,shift,second,0,count);
  int trend=reader.calculateTrendCount(first,second,Math.Min(trendLimit,count-1));
  int cross=reader.calculateCrossCount(first,second,Math.Min(crossLimit,count-1));
  return true+"|"+trend+"|"+cross+"|"+first[0]+"|"+second[0];
 }
 static void ShortRuns(){
  data30=new double[1100];data60=new double[1100];for(int i=0;i<1100;i++){data30[i]=5;data60[i]=6;}
  data30[1]=3;data60[1]=2;data30[2]=2;data60[2]=1;data30[3]=4;data60[3]=5;
 }
 public static string Run(){
  ShortRuns();var pool=new GmmaHandlePool();var cached=new Gmma{gmmaHandlePool=pool};var plain=new Gmma();
  int tr=0,cr=0;double ema30=0,ema60=0;
  Check(!plain.getAnalysisValues(plain.marketContext,ref tr,ref cr,ref ema30,ref ema60,-1,0)
    && barReads==0 && volume==0,"shared zero bars must not query or copy");
  Check(plain.getAnalysisValues(plain.marketContext,ref tr,ref cr,ref ema30,ref ema60,-1,20)
    && barReads==0 && volume==40,"shared history limits both buffers");
  string baseline=ReadFull(plain);volume=0;Check(Read(cached)==baseline && barReads==1 && volume==64,"initial short run uses 32 values per EMA");volume=0;
  cached=new Gmma{gmmaHandlePool=pool};Check(Read(cached)==baseline && volume==6,"shared cache survives reader lifetime; only 3 values per EMA");
  data30[0]=999;volume=0;Check(Read(cached)==baseline && volume==6,"forming bar excluded");
  data30[3]=1.5;data60[3]=0.5;Check(Read(cached)==ReadFull(plain),"history revision at stop boundary extends count");
  barTime+=300;volume=0;Read(cached);Check(volume==64,"new confirmed bar invalidates");
  history++;volume=0;Read(cached);Check(volume==64,"history extension invalidates");
  calculated++;volume=0;Read(cached);Check(volume==64,"indicator recalculation count invalidates");
  cached.ema30Handle=31;handle30=31;volume=0;Read(cached);Check(volume==64,"new handle invalidates");
  plain.ema30Handle=31;pool.cache.invalidate();volume=0;Read(cached);Check(volume==64,"pool release invalidates even if handle id reused");
  cached.marketContext.symbolName="USDJPY";volume=0;Read(cached);Check(volume==64,"symbol invalidates");
  failHandle=60;Check(Read(cached).StartsWith("False|"),"failed probe refuses stale result");failHandle=-1;
  volume=0;Check(Read(cached)==ReadFull(plain) && volume==64,"failed probe requires recalculation");
  pool.cache.invalidate();partial=3;Check(Read(cached).StartsWith("False|"),"partial stage cannot finalize count");
  volume=0;Check(Read(cached).StartsWith("False|") && volume==64,"partial stage cannot be cached");partial=0;
  Read(cached);crossBar=true;Check(Read(cached).StartsWith("False|"),"bar switch during probe refuses mixed result");
  cached.marketContext.timeFrame=1;volume=0;Read(cached);Read(cached);Check(volume==128,"M1 uses staged reads without cache");
  cached.marketContext.timeFrame=5;volume=0;Read(cached,0);Read(cached,0);Check(volume==128,"forming M5 uses staged reads without cache");
  var random=new Random(42);
  foreach(int limit in new[]{2,7,1000}){
   ZigZagElliotAnalysisProfile.limit=limit;
   for(int trial=0;trial<100;trial++){
    for(int i=0;i<data30.Length;i++){data30[i]=random.Next(-5,6);data60[i]=random.Next(-5,6);}
    pool.cache.invalidate();Check(Read(cached)==ReadFull(plain),"random initial result");
    Check(Read(cached)==ReadFull(plain),"random reused result");
    int changed=1+random.Next(limit+1);data30[changed]+=10;data60[changed]-=10;
    Check(Read(cached)==ReadFull(plain),"random historical correction");
   }
   foreach(int direction in new[]{-1,0,1}){
    for(int i=0;i<data30.Length;i++){data30[i]=-direction*i;data60[i]=data30[i]-direction;}
    pool.cache.invalidate();Check(Read(cached)==ReadFull(plain),"maximum BUY/SELL/flat run");
    Check(Read(cached)==ReadFull(plain),"maximum run cache boundary");
   }
  }
  ZigZagElliotAnalysisProfile.limit=1000;
  foreach(int length in new[]{1,29,30,31,32,33,125,126,127,128,129,509,510,511,512,513,999,1000}){
   foreach(int side in new[]{-1,1}){
    for(int i=0;i<data30.Length;i++){
     data30[i]=-side*i;data60[i]=data30[i]-side;
     if(i>length){data30[i]=side*i;data60[i]=data30[i]+side;}
    }
    foreach(int shift in new[]{0,1}){
     pool.cache.invalidate();copies=0;
     Check(Read(cached,shift)==ReadFull(plain,shift),"stage boundary "+length+"/"+shift);
     int firstCopies=copies;
     Check(Read(cached,shift)==ReadFull(plain,shift),"stage boundary repeat "+length);
     Check(firstCopies>=2 && firstCopies<=8,"at most four stage pairs");
    }
   }
  }
  // One measure can terminate early while the other still needs more history.
  foreach(int trendLimit in new[]{7,1000})foreach(int crossLimit in new[]{7,1000}){
   ZigZagElliotAnalysisProfile.trendLimit=trendLimit;ZigZagElliotAnalysisProfile.crossLimit=crossLimit;
   for(int i=0;i<data30.Length;i++){data30[i]=-i;data60[i]=-i-1;}
   pool.cache.invalidate();Check(Read(cached)==ReadFull(plain),"independent trend/cross limits");
  }
  ZigZagElliotAnalysisProfile.trendLimit=ZigZagElliotAnalysisProfile.crossLimit=0;
  foreach(int size in new[]{4,15,32,33,130,514}){
   history=size;pool.cache.invalidate();Check(Read(cached)==ReadFull(plain),"available history cap");
  }
  history=2000;pool.cache.invalidate();failAbove=32;copies=0;
  Check(Read(cached).StartsWith("False|") && copies==4,"second-stage failure must not return the first-stage count");
  failAbove=0;volume=0;Check(Read(cached)==ReadFull(plain) && volume==3346,"long run expands through all stages after recovery");
  return "PASS cached GMMA matches full calculation";
 }
}
'''
        self.assertIn('PASS cached GMMA', run_csharp(fixture, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
