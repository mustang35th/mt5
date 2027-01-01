"""Exercise production coordinate sharing and fill geometry using deterministic chart APIs."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def wrap(path, name, signature):
    code = (ROOT / path).read_text(encoding='utf-8-sig').replace('color ', 'int ').replace('clrNONE', '-1')
    body = method(code, name)
    body = body.replace('(datetime)', '(long)').replace('datetime ', 'long ').replace('color ', 'int ')
    body = body.replace("C'38,38,38'", '1').replace("C'0,51,51'", '2').replace("C'51,21,36'", '3')
    body = re.sub(r'ArrayResize\(([^,]+),', r'ArrayResize(ref \1,', body)
    body = body.replace('ArrayFree(this.points)', 'ArrayFree(ref this.points)')
    body = body.replace('ZeroMemory(this.points[i])', 'this.points[i]=new CurrencyStrengthRankGapLinePoint()')
    body = body.replace(', left, top)', ', ref left, ref top)')
    body = body.replace(', ignoredX, top)', ', ref ignoredX, ref top)')
    body = body.replace(', zeroY)', ', ref zeroY)')
    return 'public ' + signature + '{' + body + '}\n'


class SharedCoordinatesTests(unittest.TestCase):
    def test_geometry_reuse_invalidation_and_failures(self):
        coords = 'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGapCoordinates.mqh'
        fill = 'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGapFill.mqh'
        source = r'''
using System;
using System.Collections.Generic;
public struct CurrencyStrengthRankGapLinePoint {public bool valid;public long time;public int left,top;}
public class Api {
 public const double EMPTY_VALUE=double.MaxValue;public static int calls,failCall,viewShift;public static bool failResize;
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count){if(failResize)return -1;Array.Resize(ref values,count);return count;}
 public static void ArrayFree<T>(ref T[] values){values=new T[0];}
 public static int MathMin(int first,int second){return Math.Min(first,second);}public static int MathMax(int first,int second){return Math.Max(first,second);}
 public static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 public static int ColorToARGB(int value){return value;}
 public static bool ChartTimePriceToXY(long chart,int window,long time,double price,ref int left,ref int top){
  calls++;if(calls==failCall)return false;left=(int)(time/60)+viewShift;top=window*200+100-(int)Math.Round(price*6);return true;
 }
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
}
public class Viewport : Api {
 public int reads,width,height,offset,firstVisible,visibleBars,scale,window;
 long chartId;double minimum,maximum,shiftSize;bool shifted,valid;
 const int CHART_WIDTH_IN_PIXELS=0,CHART_HEIGHT_IN_PIXELS=1,CHART_WINDOW_YDISTANCE=2,
  CHART_FIRST_VISIBLE_BAR=3,CHART_VISIBLE_BARS=4,CHART_SCALE=5,CHART_SHIFT=6,
  CHART_PRICE_MIN=7,CHART_PRICE_MAX=8,CHART_SHIFT_SIZE=9;
 long ChartGetInteger(long id,int key,int sub=0){reads++;return 1;}
 double ChartGetDouble(long id,int key,int sub=0){reads++;return key;}
'''
        view = 'Include/Mstng/Draw/Strength/RankGap/CurrencyStrengthRankGapViewport.mqh'
        source += wrap(view, 'load', 'bool load(long fromChartId,int fromSubWindow)').replace(
            '(bool)ChartGetInteger(this.chartId, CHART_SHIFT)', 'ChartGetInteger(this.chartId, CHART_SHIFT)!=0')
        source += wrap(view, 'newestIndex', 'int newestIndex()')
        source += wrap(view, 'oldestIndex', 'int oldestIndex(int fromCount)')
        source += wrap(view, 'reset', 'void reset()')
        source += r'''}
public class Coordinates : Api {
 public Viewport viewport=new Viewport();
 public CurrencyStrengthRankGapLinePoint[] points=new CurrencyStrengthRankGapLinePoint[0];
 bool ready,zeroReady;long chartId;int subWindow,newest,oldest,offset,zeroY;string viewKey;
'''
        for name, signature in [
            ('beginFrame', 'void beginFrame()'), ('clear', 'void clear()'),
            ('prepare', 'bool prepare(long fromChartId,int fromSubWindow,string fromViewKey,double[] fromGap,double[] fromBarTime,int fromNewest,int fromOldest,int fromOffset)'),
            ('getZeroY', 'bool getZeroY(long fromTime,ref int toZeroY)')]:
            source += wrap(coords, name, signature)
        source += r'''}
public class Fill : Api {
 public List<string> segments=new List<string>();
 void fillSegment(int olderX,int olderY,int newerX,int newerY,int zeroY,int width,int height,int color){segments.Add(olderX+","+olderY+","+newerX+","+newerY+","+zeroY+","+color);}
'''
        for name, signature in [
            ('segmentColor', 'int segmentColor(double fromNewer,double fromOlder,int fromFlat)'),
            ('renderSegments', 'bool renderSegments(double[] fromGap,double[] fromBarTime,int fromNewest,int fromOldest,int fromWidth,int fromHeight,Coordinates fromCoordinates,int fromPreviousFillColor)'),
            ('getPreviousFillColor', 'int getPreviousFillColor(double[] fromGap,double[] fromBarTime,int fromCount,int fromIndex)'),
            ('isSegmentAvailable', 'bool isSegmentAvailable(double[] fromGap,double[] fromBarTime,int fromIndex)')]:
            source += wrap(fill, name, signature)
        source += r'''
 // Original per-segment chart API path, with the same fillSegment output contract.
 public void legacy(double[] gap,double[] time,int first,int visible,int offset){
  int oldest=Math.Min(gap.Length-1,first+1),newest=Math.Max(0,first-visible-1),color=getPreviousFillColor(gap,time,gap.Length,oldest),zero=0;bool zeroReady=false;
  for(int i=oldest-1;i>=newest;i--){
   if(!isSegmentAvailable(gap,time,i)){color=1;continue;}
   if(gap[i]>gap[i+1])color=2;else if(gap[i]<gap[i+1])color=3;
   int olderX=0,olderY=0,newerX=0,newerY=0;
   Check(ChartTimePriceToXY(1,1,(long)time[i+1],gap[i+1],ref olderX,ref olderY),"legacy older");
   Check(ChartTimePriceToXY(1,1,(long)time[i],gap[i],ref newerX,ref newerY),"legacy newer");
   if(!zeroReady){int ignored=0;Check(ChartTimePriceToXY(1,1,(long)time[i],0,ref ignored,ref zero),"legacy zero");zero-=offset;zeroReady=true;}
   fillSegment(olderX,olderY-offset,newerX,newerY-offset,zero,1400,140,color);
  }
 }
}
public class Fixture : Api {
 static double[] Times(int count){var values=new double[count];for(int i=0;i<count;i++)values[i]=60000-i*60;return values;}
 public static string Run(){
  var frame=new Coordinates();
  Check(frame.viewport.load(1,1) && frame.viewport.load(1,1) && frame.viewport.reads==10,"one read per frame");
  Check(frame.viewport.load(1,2) && frame.viewport.reads==20,"window changed");
  frame.beginFrame();
  Check(frame.viewport.load(1,2) && frame.viewport.reads==30,"frame changed");
  var random=new Random(9834);
  for(int run=0;run<200;run++){
   int count=run<3?run:100;var time=Times(count);var gap=new double[count];
   for(int i=0;i<count;i++){gap[i]=random.Next(-7,8);if(random.Next(0,9)==0)gap[i]=EMPTY_VALUE;}
   int first=run%110,visible=40,newest=Math.Max(0,first-visible-1),oldest=Math.Min(count-1,first+2);
   var shared=new Coordinates();Check(shared.prepare(1,1,"view",gap,time,newest,oldest,200),"prepare including empty view");
   shared.viewport.firstVisible=first;shared.viewport.visibleBars=visible;
   Check(shared.viewport.newestIndex()==newest && shared.viewport.oldestIndex(count)==Math.Min(count-1,first+1)
     && shared.viewport.oldestIndex(count-1)==Math.Min(count-2,first+1),"fill and label bounds");
   var actual=new Fill();var expected=new Fill();Check(actual.renderSegments(gap,time,shared.viewport.newestIndex(),shared.viewport.oldestIndex(count),1400,140,shared,actual.getPreviousFillColor(gap,time,count,Math.Min(count-1,first+1))),"shared render");expected.legacy(gap,time,first,visible,200);
   Check(string.Join("|",actual.segments.ToArray())==string.Join("|",expected.segments.ToArray()),"identical segment endpoints, zero, colors across missing/flat/crossing gaps");
   int before=calls;Check(shared.prepare(1,1,"view",gap,time,newest,oldest,200) && calls==before,"label consumer shares without transforms");
   for(int i=0;i<shared.points.Length;i++){
    var point=shared.points[i];int index=i+newest;if(gap[index]==EMPTY_VALUE){Check(!point.valid,"missing vertex remains invalid");continue;}
    int left=0,top=0;ChartTimePriceToXY(1,1,(long)time[index],gap[index],ref left,ref top);
    Check(point.valid && point.time==(long)time[index] && point.left==left && point.top==top-200,"label geometry matches legacy independent vertex conversion");
   }
  }
  calls=0;var times=Times(102);var gaps=new double[102];var cache=new Coordinates();
  Check(cache.prepare(1,1,"a",gaps,times,0,101,200),"dense view");var fill=new Fill();fill.renderSegments(gaps,times,0,101,1400,140,cache,fill.getPreviousFillColor(gaps,times,102,101));
  int zero=0;Check(cache.prepare(1,1,"a",gaps,times,0,101,200) && cache.getZeroY(60000,ref zero) && calls==103,"102 vertices and one zero conversion across both consumers");
  gaps[0]=7;cache.beginFrame();Check(cache.prepare(1,1,"a",gaps,times,0,101,200) && cache.points[0].top==58,"next event observes data change despite identical viewport");
  viewShift=30;int beforeView=calls;Check(cache.prepare(1,1,"scroll",gaps,times,0,101,200) && calls==beforeView+102 && cache.points[0].left==1030,"view-key change recomputes geometry");
  Check(cache.prepare(1,2,"scroll",gaps,times,0,101,400) && cache.getZeroY(60000,ref zero) && zero==100,"subwindow change resets zero and offset");
  Check(cache.prepare(2,2,"scroll",gaps,times,1,99,400) && cache.points.Length==99 && cache.points[0].time==(long)times[1],"chart and range are part of cache identity");
  cache.beginFrame();failCall=calls+3;Check(!cache.prepare(1,1,"fail",gaps,times,0,101,200) && !cache.getZeroY(60000,ref zero),"partial transform failure cannot be published");
  failCall=0;int beforeRetry=calls;Check(cache.prepare(1,1,"fail",gaps,times,0,101,200) && calls==beforeRetry+102,"retry rebuilds entire failed snapshot");
  failCall=calls+1;Check(!cache.getZeroY(60000,ref zero),"zero transform failure");failCall=0;Check(cache.getZeroY(60000,ref zero),"zero retries instead of caching failure");
  cache.beginFrame();failResize=true;Check(!cache.prepare(1,1,"alloc",gaps,times,0,101,200),"allocation failure");failResize=false;
  Check(!cache.prepare(1,1,"bounds",gaps,times,0,102,200),"invalid range rejected");cache.clear();Check(cache.points.Length==0 && !cache.getZeroY(60000,ref zero),"cleanup invalidates and releases");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_both_consumers_share_one_event_scope(self):
        indicator = (ROOT / 'Include/Mstng/Indicator/CurrencyStrengthRankDeltaHistory/CurrencyStrengthRankDeltaHistoryController.mqh').read_text(encoding='utf-8-sig')
        body = method(indicator, 'drawDisplay')
        self.assertEqual(body.count('coordinates.beginFrame();'), 1)
        self.assertLess(body.index('coordinates.beginFrame();'), body.index('drawFill('))
        self.assertLess(body.index('drawFill('), body.index('drawRankLabels('))
        for name in ('onCalculate', 'onTimer', 'onChartEvent'):
            self.assertIn('drawDisplay(', method(indicator, name))
        for name in ('drawFill', 'drawRankLabels'):
            self.assertIn('GetPointer(coordinates)', method(indicator, name))
        for name in ('Fill', 'Labels'):
            source = (ROOT / f'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGap{name}.mqh').read_text(encoding='utf-8-sig')
            self.assertNotIn('ChartTimePriceToXY(', source)


if __name__ == '__main__':
    unittest.main()
