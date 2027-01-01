"""Execute snapshot comparison, inherited color and production redraw-skip conditions."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def read(name):
    return (ROOT / f'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGap{name}.mqh').read_text(encoding='utf-8-sig')


class OffscreenUpdateTests(unittest.TestCase):
    def test_skip_conditions_keep_visible_and_inherited_color_changes(self):
        snapshot = read('Snapshot')
        fill = read('Fill').replace('color ', 'int ').replace('clrNONE', '-1')
        labels = read('Labels')

        def wrap(code, name, signature):
            body = method(code, name)
            body = body.replace('ArrayResize(this.points,', 'ArrayResize(ref this.points,')
            body = body.replace('ArrayFree(this.points)', 'ArrayFree(ref this.points)')
            body = body.replace("C'38,38,38'", '1').replace("C'0,51,51'", '2').replace("C'51,21,36'", '3')
            return 'public ' + signature + '{' + body + '}\n'

        source = r'''
using System;
public struct CurrencyStrengthRankGapSnapshotPoint {public double gap,time,baseRank,quoteRank;}
public class Api {
 public const double EMPTY_VALUE=double.MaxValue;public static bool failResize;
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count){if(failResize)return -1;Array.Resize(ref values,count);return count;}
 public static void ArrayFree<T>(ref T[] values){values=new T[0];}
 public static int MathMin(int first,int second){return Math.Min(first,second);}public static int MathMax(int first,int second){return Math.Max(first,second);}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Snapshot : Api {
 CurrencyStrengthRankGapSnapshotPoint[] points=new CurrencyStrengthRankGapSnapshotPoint[0];bool ready,ranksReady;
'''
        for name, signature in [
            ('matches', 'bool matches(double[] fromGap,double[] fromTime,int fromNewest,int fromOldest)'),
            ('matchesRanks', 'bool matchesRanks(double[] fromBaseRank,double[] fromQuoteRank,int fromNewest)'),
            ('capture', 'bool capture(double[] fromGap,double[] fromTime,int fromNewest,int fromOldest)'),
            ('captureRanks', 'bool captureRanks(double[] fromBaseRank,double[] fromQuoteRank,int fromNewest)'),
            ('clear', 'void clear()')]:
            source += wrap(snapshot, name, signature)
        source += r'''}
public class Draw : Api {
 public Snapshot snapshot=new Snapshot();public string lastViewKey="view";public int lastPreviousFillColor=1;public bool objects=true;
 bool objectsReady(int window){return objects;}
'''
        source += wrap(fill, 'segmentColor', 'int segmentColor(double fromNewer,double fromOlder,int fromFlat)')
        source += wrap(fill, 'getPreviousFillColor', 'int getPreviousFillColor(double[] fromGap,double[] fromBarTime,int fromCount,int fromIndex)')
        source += wrap(fill, 'isSegmentAvailable', 'bool isSegmentAvailable(double[] fromGap,double[] fromBarTime,int fromIndex)')
        fill_gate = re.search(r'if \((objectReady && this.lastViewKey == viewKey.*?)\) \{\s*return true;', method(fill, 'draw'), re.S).group(1)
        label_gate = re.search(r'if \((this.lastViewKey == viewKey.*?)\) \{\s*return true;', method(labels, 'draw'), re.S).group(1)
        source += 'public bool skipFill(bool objectReady,string viewKey,double[] fromGap,double[] fromBarTime,int newest,int fillOldest,int previousFillColor){return ' + fill_gate + ';}\n'
        source += 'public bool skipLabels(string viewKey,int fromSubWindow,bool fromDataChanged,double[] fromGap,double[] fromBarTime,double[] fromBaseRank,double[] fromQuoteRank,int newest,int pointOldest){return ' + label_gate + ';}\n'
        source += r'''}
public class Fixture : Api {
 static double[] gap,time,baseRank,quoteRank;static Draw fill,labels;
 static bool SkipFill(){return fill.skipFill(true,"view",gap,time,10,20,fill.getPreviousFillColor(gap,time,gap.Length,20));}
 static bool SkipLabels(){return labels.skipLabels("view",1,true,gap,time,baseRank,quoteRank,10,21);}
 static void Capture(){
  Check(fill.snapshot.capture(gap,time,10,20),"fill snapshot");fill.lastPreviousFillColor=fill.getPreviousFillColor(gap,time,gap.Length,20);
  Check(labels.snapshot.capture(gap,time,10,21) && labels.snapshot.captureRanks(baseRank,quoteRank,10),"labels snapshot including previous endpoint");
 }
 public static string Run(){
  gap=new double[60];time=new double[60];baseRank=new double[60];quoteRank=new double[60];fill=new Draw();labels=new Draw();
  for(int i=0;i<60;i++){gap[i]=2;time[i]=60000-i*60;baseRank[i]=2;quoteRank[i]=4;}
  Check(!SkipFill() && !SkipLabels(),"first display must draw");Capture();Check(SkipFill() && SkipLabels(),"same visible data");
  gap[0]=7;baseRank[0]=1;quoteRank[0]=8;Check(SkipFill() && SkipLabels(),"newer off-screen data excluded");
  baseRank[40]=3;quoteRank[40]=5;Check(SkipFill() && SkipLabels(),"older off-screen ranks excluded");
  gap[40]=1;Check(!SkipFill() && SkipLabels(),"far-left change alters inherited fill direction");Capture();
  gap[50]=-5;Check(SkipFill() && SkipLabels(),"change beyond nearer direction source cannot affect fill");
  gap[40]=EMPTY_VALUE;Check(!SkipFill() && SkipLabels(),"expiry or missing gap resets inherited direction");Capture();
  baseRank[15]=3;quoteRank[15]=5;Check(SkipFill() && !SkipLabels(),"same gap but changed ranks still updates labels");Capture();
  baseRank[21]=4;Check(SkipFill() && !SkipLabels(),"older adjacent rank affects arrows and tooltip");Capture();
  gap[9]=4;Check(SkipFill() && SkipLabels(),"outside newer boundary");gap[10]=4;Check(!SkipFill() && !SkipLabels(),"newer adjacent endpoint included");Capture();
  gap[20]=-2;Check(!SkipFill() && !SkipLabels(),"old visible endpoint included");Capture();
  gap[21]=-3;Check(!SkipFill() && !SkipLabels(),"older neighbor affects carry and label line bounds");Capture();
  time[12]-=1;Check(!SkipFill() && !SkipLabels(),"same ranks with changed timestamp cannot reuse");Capture();
  gap[12]=EMPTY_VALUE;Check(!SkipFill() && !SkipLabels(),"visible data becoming missing");Capture();Check(SkipFill() && SkipLabels(),"unchanged missing point is reusable");
  Check(!fill.skipFill(false,"view",gap,time,10,20,fill.lastPreviousFillColor),"deleted canvas must be rebuilt");
  labels.objects=false;Check(!SkipLabels(),"deleted label must be rebuilt");labels.objects=true;
  Check(!fill.skipFill(true,"resized",gap,time,10,20,fill.lastPreviousFillColor) && !labels.skipLabels("font or panel changed",1,true,gap,time,baseRank,quoteRank,10,21),"geometry or obstacle changes override data equality");
  fill.lastViewKey="";labels.lastViewKey="";Check(!SkipFill() && !SkipLabels(),"failed draw retries despite old snapshot equality");fill.lastViewKey=labels.lastViewKey="view";
  failResize=true;Check(!fill.snapshot.capture(gap,time,10,20) && !SkipFill(),"failed capture invalidates readiness");failResize=false;Capture();
  Check(!labels.snapshot.captureRanks(new double[1],quoteRank,10) && !SkipLabels(),"rank capture failure cannot skip");Capture();
  var empty=new Snapshot();Check(empty.capture(new double[0],new double[0],0,-1) && empty.matches(new double[0],new double[0],0,-1),"empty visible range");
  fill.snapshot.clear();labels.snapshot.clear();Check(!SkipFill() && !SkipLabels(),"cleanup invalidates retained data");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_skip_before_expensive_work_and_capture_after_success(self):
        fill = method(read('Fill'), 'draw')
        labels = method(read('Labels'), 'draw')
        self.assertLess(fill.index('snapshot.matches('), fill.index('coordinates.prepare('))
        self.assertLess(fill.index('snapshot.matches('), fill.index('this.canvas.Erase('))
        self.assertLess(fill.index('this.canvas.Update('), fill.index('snapshot.capture('))
        self.assertIn('!rendered || !updated || !this.snapshot.capture(', fill)
        self.assertLess(labels.index('snapshot.matches('), labels.index('coordinates.prepare('))
        self.assertLess(labels.index('this.trimItems(used)'), labels.index('snapshot.capture('))
        self.assertIn('if (succeeded) {\n            succeeded = this.snapshot.capture(', labels)


if __name__ == '__main__':
    unittest.main()
