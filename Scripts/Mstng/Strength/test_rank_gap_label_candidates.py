"""Compare extracted placement methods with exhaustive candidate enumeration."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class LabelCandidateTests(unittest.TestCase):
    def test_placement_parity_and_narrowed_checks(self):
        code = (ROOT / 'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGapLabels.mqh').read_text(encoding='utf-8-sig')

        def wrap(name, signature):
            body = method(code, name)
            body = re.sub(r'int (\w+)\[\];', r'int[] \1=new int[0];', body)
            body = re.sub(r'int (\w+)\[(\d+)\];', r'int[] \1=new int[\2];', body)
            body = re.sub(r'ArrayResize\(([^,]+),', r'ArrayResize(ref \1,', body)
            body = body.replace('start, end)', 'ref start, ref end)')
            body = body.replace('segmentTop, segmentBottom)', 'ref segmentTop, ref segmentBottom)')
            body = body.replace('fromPointY, lineTop, lineBottom)', 'fromPointY, ref lineTop, ref lineBottom)')
            body = body.replace('fromUsed, labelIndexes)', 'fromUsed, ref labelIndexes)')
            if name == 'getSegmentBounds':
                body = 'segmentChecks++;' + body
            if name == 'overlapsLabel':
                body = 'labelChecks++;' + body
            return 'public virtual ' + signature + '{' + body + '}\n'

        source = r'''
using System;
public struct CurrencyStrengthRankGapLinePoint {public bool valid;public long time;public int left,top;}
public struct CurrencyStrengthRankGapLabelState {public int left,top,width,height;}
public struct CRect {public int left,top,right,bottom;}
public class Api {
 public static bool failResize;
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count){if(failResize)return -1;Array.Resize(ref values,count);return count;}
 public static int MathMin(int first,int second){return Math.Min(first,second);}
 public static int MathMax(int first,int second){return Math.Max(first,second);}
 public static double MathMin(double first,double second){return Math.Min(first,second);}
 public static double MathMax(double first,double second){return Math.Max(first,second);}
 public static double MathFloor(double value){return Math.Floor(value);}
 public static double MathCeil(double value){return Math.Ceiling(value);}
 public static int MathAbs(int value){return Math.Abs(value);}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Placement : Api {
 public int[] segmentIndexes=new int[0],segmentLefts=new int[0],segmentRights=new int[0];
 public int segmentCount,segmentChecks,labelChecks;public bool segmentOrderValid,candidateStorageReady=true;
 public double lineGapUnits=0.5;public CurrencyStrengthRankGapLabelState[] items=new CurrencyStrengthRankGapLabelState[0];public CRect[] obstacles=new CRect[5];
'''
        signatures = {
            'prepareSegmentIndex': 'bool prepareSegmentIndex(CurrencyStrengthRankGapLinePoint[] fromPoints)',
            'getSegmentRange': 'void getSegmentRange(int fromLeft,int fromRight,ref int toStart,ref int toEnd)',
            'collectLabelCandidates': 'int collectLabelCandidates(int fromLeft,int fromWidth,int fromUsed,ref int[] toIndexes)',
            'findLineBounds': 'void findLineBounds(CurrencyStrengthRankGapLinePoint[] fromPoints,int fromLeft,int fromRight,int fromPointY,ref int toTop,ref int toBottom)',
            'getSegmentBounds': 'bool getSegmentBounds(CurrencyStrengthRankGapLinePoint fromNewer,CurrencyStrengthRankGapLinePoint fromOlder,int fromLeft,int fromRight,ref double toTop,ref double toBottom)',
            'findRankTop': 'bool findRankTop(int fromLeft,int fromLineTop,int fromLineBottom,int fromZeroY,int fromLabelWidth,int fromLabelHeight,int fromHeight,double fromValueRange,int fromUsed,bool fromAbove,ref int toTop)',
            'findGapPosition': 'bool findGapPosition(CurrencyStrengthRankGapLinePoint[] fromPoints,int fromPointY,int fromBaseIndex,int fromLabelWidth,int fromLabelHeight,int fromWidth,int fromHeight,double fromValueRange,int fromUsed,ref int toLeft,ref int toTop)',
            'isTopFree': 'bool isTopFree(CurrencyStrengthRankGapLinePoint[] fromPoints,int fromLeft,int fromTop,int fromWidth,int fromHeight,int fromLineGap,int[] fromLabelIndexes,int fromLabelCount)',
            'overlapsLabel': 'bool overlapsLabel(int fromLeft,int fromTop,int fromWidth,int fromHeight,CurrencyStrengthRankGapLabelState fromItem)',
            'overlapsObstacle': 'bool overlapsObstacle(int fromLeft,int fromTop,int fromWidth,int fromHeight,CRect fromArea)',
        }
        for name, signature in signatures.items():
            source += wrap(name, signature)
        source += r'''}
// Exhaustive oracle: visit every original segment and every placed label in original order.
public class FullScan : Placement {
 public override bool prepareSegmentIndex(CurrencyStrengthRankGapLinePoint[] points){segmentCount=Math.Max(0,points.Length-1);segmentIndexes=new int[segmentCount];for(int i=0;i<segmentCount;i++)segmentIndexes[i]=i;return true;}
 public override void getSegmentRange(int left,int right,ref int start,ref int end){start=0;end=segmentCount;}
 public override int collectLabelCandidates(int left,int width,int used,ref int[] indexes){indexes=new int[used];for(int i=0;i<used;i++)indexes[i]=i;return used;}
}
public class Fixture : Api {
 static CurrencyStrengthRankGapLinePoint[] Points(int count,Random random,bool irregular){
  var points=new CurrencyStrengthRankGapLinePoint[count];int position=1300;
  for(int i=0;i<count;i++){
   position-=random.Next(0,8);
   points[i]=new CurrencyStrengthRankGapLinePoint{valid=random.Next(0,7)!=0,time=100000-i*60,left=position,top=random.Next(-40,300)};
   if(irregular)points[i].left=random.Next(-100,1400);
   if(i>0 && random.Next(0,30)==0)points[i].time=points[i-1].time;
  }
  return points;
 }
 static void Compare(Placement fast,Placement slow,CurrencyStrengthRankGapLinePoint[] points,Random random){
  Check(fast.prepareSegmentIndex(points) && slow.prepareSegmentIndex(points),"index preparation");
  for(int trial=0;trial<40;trial++){
   int left=random.Next(-200,1500),width=random.Next(0,180),pointY=random.Next(-40,300),top=0,bottom=0,oldTop=0,oldBottom=0;
   fast.findLineBounds(points,left,left+width,pointY,ref top,ref bottom);slow.findLineBounds(points,left,left+width,pointY,ref oldTop,ref oldBottom);
   Check(top==oldTop && bottom==oldBottom,"line clipping parity including missing, tied and off-screen coordinates");
   foreach(bool above in new[]{true,false}){
    int result=0,oldResult=0;
    bool success=fast.findRankTop(left,top,bottom,130,width,14,260,22,fast.items.Length,above,ref result);
    bool oldSuccess=slow.findRankTop(left,top,bottom,130,width,14,260,22,slow.items.Length,above,ref oldResult);
    Check(success==oldSuccess && (!success || result==oldResult),"rank placement parity");
   }
   int gapLeft=0,gapTop=0,oldLeft=0,oldGapTop=0;
   bool gap=fast.findGapPosition(points,pointY,0,Math.Max(1,width),14,1400,260,22,fast.items.Length,ref gapLeft,ref gapTop);
   bool oldGap=slow.findGapPosition(points,pointY,0,Math.Max(1,width),14,1400,260,22,slow.items.Length,ref oldLeft,ref oldGapTop);
   Check(gap==oldGap && (!gap || (gapLeft==oldLeft && gapTop==oldGapTop)),"gap label placement and omission parity");
  }
 }
 public static string Run(){
  var random=new Random(3867);
  for(int run=0;run<100;run++){
   var fast=new Placement();var slow=new FullScan();var items=new CurrencyStrengthRankGapLabelState[2+random.Next(0,100)];
   for(int i=0;i<items.Length;i++)items[i]=new CurrencyStrengthRankGapLabelState{left=random.Next(-50,1400),top=random.Next(-10,260),width=random.Next(1,100),height=random.Next(8,24)};
   fast.items=items;slow.items=items;
   fast.obstacles[0]=new CRect{left=1100,top=4,right=1390,bottom=60};slow.obstacles[0]=fast.obstacles[0];
   fast.lineGapUnits=slow.lineGapUnits=run%4==0?0:0.5;
   Compare(fast,slow,Points(run<3?run:500,random,run%5==0),random);
  }
  var dense=new CurrencyStrengthRankGapLinePoint[2001];
  for(int i=0;i<dense.Length;i++)dense[i]=new CurrencyStrengthRankGapLinePoint{valid=true,time=100000-i,left=2000-i,top=i%30};
  var indexed=new Placement();var exhaustive=new FullScan();indexed.prepareSegmentIndex(dense);exhaustive.prepareSegmentIndex(dense);
  int upper=0,lower=0;indexed.findLineBounds(dense,1000,1020,10,ref upper,ref lower);exhaustive.findLineBounds(dense,1000,1020,10,ref upper,ref lower);
  Check(indexed.segmentChecks==22 && exhaustive.segmentChecks==2000,"narrow query checks 22 inclusive segments instead of 2000");
  indexed.items=new CurrencyStrengthRankGapLabelState[1000];for(int i=0;i<1000;i++)indexed.items[i]=new CurrencyStrengthRankGapLabelState{left=i*10,top=80,width=4,height=14};
  exhaustive.items=indexed.items;int position=0;
  indexed.findRankTop(1000,20,30,50,4,14,300,22,1000,false,ref position);exhaustive.findRankTop(1000,20,30,50,4,14,300,22,1000,false,ref position);
  Check(indexed.labelChecks<10 && exhaustive.labelChecks>=1000,"vertical search checks horizontally relevant labels only");
  int[] candidates=new int[0];indexed.items=new[]{new CurrencyStrengthRankGapLabelState{left=10,width=5}};
  Check(indexed.collectLabelCandidates(18,4,1,ref candidates)==0 && indexed.collectLabelCandidates(17,4,1,ref candidates)==1,"exact three-pixel separation remains non-overlap");
  failResize=true;Check(!indexed.prepareSegmentIndex(dense) && indexed.segmentCount==0,"failed index cannot retain old range");
  Check(indexed.collectLabelCandidates(10,4,1,ref candidates)==-1 && !indexed.candidateStorageReady,"allocation failure requests retry");failResize=false;
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
