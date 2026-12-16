"""Execute production copy/anchor methods with simulated allocation failures.

C# adapts MQL syntax; arrays, pointer checks and deletion are substitutes.
This checks ownership decisions, not MT5's allocator or live wave analysis.
"""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, block_end, code_only, run_csharp


def wrap(source, name, signature):
    opening = re.search(r'\b' + name + r'\s*\([^)]*\)\s*(?:const\s*)?\{', source).end() - 1
    body = source[opening + 1:block_end(code_only(source), opening)].replace('NULL', 'null')
    body = body.replace('ZigZagPoint *', 'ZigZagPoint ').replace('Wave *', 'Wave ')
    body = body.replace('delete clonedPoint;', 'Delete(clonedPoint);')
    body = body.replace('new ZigZagPoint()', 'Allocate()')
    body = re.sub(r'(ZigZagPoint \w+ = )([^;]+\.At\([^;]+\));', r'\1(ZigZagPoint)\2;', body)
    body = re.sub(r'(Wave \w+ = )([^;]+\.At\([^;]+\));', r'\1(Wave)\2;', body)
    body = re.sub(r'(?<![\w)])(\w+\.zigZagPointList\.At\(\d+\))', r'(ZigZagPoint)\1', body)
    return 'public ' + signature + '{' + body + '}\n'


def fixture():
    folder = ROOT / 'Include/Mstng/Elliot'
    copier = (folder / 'Analysis/ElliotPointListCopier.mqh').read_text(encoding='utf-8-sig')
    builder = (folder / 'Analysis/ElliotHigherSegmentPointListBuilder.mqh').read_text(encoding='utf-8-sig')
    point = (folder / 'ZigZag/ZigZagPoint.mqh').read_text(encoding='utf-8-sig')
    result = r'''
using System;
using System.Collections.Generic;
public enum ElliotPointCopyResult {elliotPointCopySuccess,elliotPointCopyInvalidSource,elliotPointCopyCloneFailed,elliotPointCopyAddFailed}
public class Api {
 public const int POINTER_INVALID=0,FIBO_DEPTH_UNKNOWN=0;
 public const ElliotPointCopyResult elliotPointCopySuccess=ElliotPointCopyResult.elliotPointCopySuccess,
  elliotPointCopyInvalidSource=ElliotPointCopyResult.elliotPointCopyInvalidSource,
  elliotPointCopyCloneFailed=ElliotPointCopyResult.elliotPointCopyCloneFailed,
  elliotPointCopyAddFailed=ElliotPointCopyResult.elliotPointCopyAddFailed;
 public static int allocations,deletions,failAt;
 public static ZigZagPoint Allocate(){allocations++;return allocations==failAt?null:new ZigZagPoint();}
 public static int CheckPointer(object value){return value==null?0:1;}
 public static void Delete(object value){
  var point=value as ZigZagPoint;if(point==null)return;
  if(point.deleted)throw new Exception("double deletion");point.deleted=true;deletions++;
 }
 public static string StringFormat(string format,params int[] indexes){foreach(int index in indexes){int at=format.IndexOf("%d");format=format.Substring(0,at)+index+format.Substring(at+2);}return format;}
 public static void Check(bool condition,string label){if(!condition)throw new Exception(label);}
}
public class ZigZagPoint : Api {
 public string marketContext="USDJPY",fiboDepthZoneLabel="deep",elliotLabel="3",subElliotLabel="i",orgElliotLabel="1";
 public double rate=150,pipsDiff=20,fibonacciPercent=61.8,fibonacciExpansionPercent=161.8;
 public int barIndex=5,waveBarsFromStart=8,fiboDepthZone=2,elliotIndex=3,subElliotIndex=1,orgElliotIndex=1;
 public long barTime=100,barTimeNext=200;
 public bool isPeak=true,isAddedPoint=true,isElliotAlphabet=true,isCorrect=true,deleted;
 public object parentWave;
'''
    result += wrap(point, 'clone', 'ZigZagPoint clone()')
    result += r'''}
public class CArrayObj : Api {
 public List<object> points=new List<object>();public int addCalls,failAddAt;
 public bool Add(object point){addCalls++;if(addCalls==failAddAt)return false;points.Add(point);return true;}
 public object At(int index){return points[index];}
 public int Total(){return points.Count;}
 public void Clear(){foreach(object point in points)Delete(point);points.Clear();}
}
public class Wave {
 public string marketContext="USDJPY";
 public CArrayObj zigZagPointList=new CArrayObj();
 public ZigZagPoint getLatestPoint(){return (ZigZagPoint)zigZagPointList.At(zigZagPointList.Total()-1);}
}
public class Copier : Api {
'''
    for name, signature in [
        ('appendClone', 'ElliotPointCopyResult appendClone(ZigZagPoint fromPoint,CArrayObj toPointList)'),
        ('appendContinuationAnchor', 'ElliotPointCopyResult appendContinuationAnchor(ZigZagPoint fromPoint,CArrayObj toPointList)'),
        ('appendPoint', 'ElliotPointCopyResult appendPoint(ZigZagPoint fromPoint,bool fromResetAnalysis,CArrayObj toPointList)'),
        ('resetContinuationAnchorAnalysis', 'void resetContinuationAnchorAnalysis(ZigZagPoint fromPoint)'),
    ]:
        result += wrap(copier, name, signature)
    result += r'''}
public class Builder : Api {
 Copier pointListCopier=new Copier();public string errorMessage="";
 // Market and shared-boundary validation are fixture substitutes; this test
 // exercises flattening order, duplicate omission and copy failure handling.
 bool isSameMarketContext(string first,string second){return first==second;}
 bool isSharedWaveBoundary(string context,Wave newer,Wave older){return ((ZigZagPoint)newer.zigZagPointList.At(0)).rate==older.getLatestPoint().rate;}
'''
    for name, signature in [
        ('fail', 'bool fail(string fromMessage)'),
        ('addClonedPoint', 'bool addClonedPoint(ZigZagPoint fromPoint,string fromSourceLabel,CArrayObj toPointList)'),
        ('addClonedContinuationAnchorPoint', 'bool addClonedContinuationAnchorPoint(ZigZagPoint fromPoint,string fromSourceLabel,CArrayObj toPointList)'),
        ('copyPointSequence', 'bool copyPointSequence(CArrayObj fromRawPointList,int fromRightIndex,int fromLeftIndex,CArrayObj toZigZagPointList)'),
        ('copyThreeWaveContinuationAnchorSequence', 'bool copyThreeWaveContinuationAnchorSequence(CArrayObj fromWaveList,int fromWaveIndexStart,int fromWaveIndexEnd,CArrayObj toPointList)'),
        ('copyCollapsedCorrectionPointSequence', 'bool copyCollapsedCorrectionPointSequence(CArrayObj fromWaveList,int fromWaveIndexStart,int fromWaveIndexEnd,CArrayObj toPointList)'),
        ('flattenWaveRange', 'bool flattenWaveRange(string fromMarketContext,CArrayObj fromWaveList,int fromWaveIndexStart,int fromWaveIndexEnd,CArrayObj toPointList)'),
    ]:
        result += wrap(builder, name, signature)
    return result + r'''}
public class Fixture : Api {
 static CArrayObj Points(){var list=new CArrayObj();for(int i=0;i<4;i++)list.Add(new ZigZagPoint{rate=150+i});return list;}
 static void Unchanged(ZigZagPoint point){Check(!point.deleted && point.rate==150 && point.elliotLabel=="3" && point.waveBarsFromStart==8 && point.pipsDiff==20 && point.fibonacciPercent==61.8 && point.fiboDepthZone==2 && point.fiboDepthZoneLabel=="deep" && point.fibonacciExpansionPercent==161.8 && point.isElliotAlphabet && point.elliotIndex==3 && point.subElliotIndex==1 && point.subElliotLabel=="i" && point.orgElliotIndex==1 && point.orgElliotLabel=="1","original analysis intact");}
 public static string Run(string scenario){
  allocations=deletions=failAt=0;var copier=new Copier();var builder=new Builder();
  var source=new ZigZagPoint{parentWave=new object()};var output=new CArrayObj();
  if(scenario=="success"){
   Check(copier.appendClone(source,output)==elliotPointCopySuccess,"normal copy");
   var normal=(ZigZagPoint)output.At(0);Unchanged(normal);
   Check(!Object.ReferenceEquals(source,normal),"independent point");
   Check(copier.appendContinuationAnchor(source,output)==elliotPointCopySuccess,"anchor copy");
   var anchor=(ZigZagPoint)output.At(1);
   Check(anchor.marketContext==source.marketContext && anchor.rate==source.rate && anchor.barIndex==source.barIndex && anchor.barTime==source.barTime && anchor.barTimeNext==source.barTimeNext && anchor.isPeak && anchor.isAddedPoint && anchor.isCorrect,"anchor market fields preserved");
   Check(anchor.waveBarsFromStart==0 && anchor.pipsDiff==0 && anchor.fibonacciPercent==0 && anchor.fiboDepthZone==FIBO_DEPTH_UNKNOWN && anchor.fiboDepthZoneLabel=="" && anchor.fibonacciExpansionPercent==0 && !anchor.isElliotAlphabet && anchor.elliotIndex==0 && anchor.elliotLabel=="" && anchor.subElliotIndex==0 && anchor.subElliotLabel=="" && anchor.orgElliotIndex==0 && anchor.orgElliotLabel=="" && anchor.parentWave==null,"anchor analysis reset");
   Unchanged(source);Check(source.parentWave!=null,"source parent preserved");
   Check(deletions==0,"success transfers ownership");output.Clear();Check(deletions==2,"array releases both clones once");
  }else if(scenario=="failures"){
   foreach(bool anchor in new[]{false,true}){
    output=new CArrayObj();output.Add(new ZigZagPoint());int beforeAlloc=allocations,beforeDelete=deletions;
    Check((anchor?copier.appendContinuationAnchor(null,output):copier.appendClone(null,output))==elliotPointCopyInvalidSource,"invalid source status");
    Check(allocations==beforeAlloc && deletions==beforeDelete,"invalid source does not allocate/delete");
    failAt=allocations+1;
    Check((anchor?copier.appendContinuationAnchor(source,output):copier.appendClone(source,output))==elliotPointCopyCloneFailed,"allocation failure status");
    Check(deletions==beforeDelete && output.Total()==1,"allocation failure keeps existing output");failAt=0;
    output.failAddAt=output.addCalls+1;
    Check((anchor?copier.appendContinuationAnchor(source,output):copier.appendClone(source,output))==elliotPointCopyAddFailed,"add failure status");
    Check(deletions==beforeDelete+1 && output.Total()==1,"only rejected clone deleted");Unchanged(source);
   }
  }else if(scenario=="sequence"){
   var input=Points();Check(builder.copyPointSequence(input,0,3,output),"sequence success");
   for(int i=0;i<4;i++)Check(((ZigZagPoint)output.At(i)).rate==153-i && !Object.ReferenceEquals(output.At(i),input.At(3-i)),"oldest first independent copies");
   output.Clear();output.failAddAt=output.addCalls+2;int before=deletions;
   Check(!builder.copyPointSequence(input,0,3,output) && builder.errorMessage=="point add failed. rawIndex=2","sequence error retains index");
   Check(output.Total()==1 && deletions==before+1,"partial sequence kept for caller cleanup");output.Clear();Check(deletions==before+2,"caller cleanup releases prefix");
   foreach(ZigZagPoint point in input.points)Check(!point.deleted,"inputs survive failure");
  }else if(scenario=="anchors"){
   foreach(bool continuation in new[]{false,true}){
    var waves=new CArrayObj();for(int i=0;i<3;i++)waves.Add(new Wave{zigZagPointList=Points()});
    output=new CArrayObj();Check(continuation?builder.copyThreeWaveContinuationAnchorSequence(waves,0,2,output):builder.copyCollapsedCorrectionPointSequence(waves,0,2,output),"anchors built");
    double[] expected=continuation?new double[]{153,153,153,150}:new double[]{152,151,153,150};
    for(int i=0;i<4;i++)Check(((ZigZagPoint)output.At(i)).rate==expected[i],"anchor selection order");
    output.Clear();output.failAddAt=output.addCalls+2;int before=deletions;
    Check(!(continuation?builder.copyThreeWaveContinuationAnchorSequence(waves,0,2,output):builder.copyCollapsedCorrectionPointSequence(waves,0,2,output)),"anchor failure");
    Check(output.Total()==0 && deletions==before+2,"anchor caller clears successful prefix and copier deletes rejected clone");
    Check(builder.errorMessage==(continuation?"three wave continuation anchor add failed. source=point2":"collapsed source point add failed. source=newer[1]"),"anchor error context preserved");
   }
  }else if(scenario=="flatten"){
   var waves=new CArrayObj();var newer=new Wave{zigZagPointList=Points()};var older=new Wave{zigZagPointList=Points()};
   ((ZigZagPoint)older.zigZagPointList.At(3)).rate=150;waves.Add(newer);waves.Add(older);
   Check(builder.flattenWaveRange("USDJPY",waves,0,1,output),"flatten success");
   double[] expected={153,152,151,150,152,151,150};Check(output.Total()==7,"shared point omitted once");
   for(int i=0;i<expected.Length;i++)Check(((ZigZagPoint)output.At(i)).rate==expected[i],"newest first order");
   output.Clear();output.failAddAt=output.addCalls+5;int before=deletions;
   Check(!builder.flattenWaveRange("USDJPY",waves,0,1,output) && builder.errorMessage=="wave point add failed. waveIndex=1 pointIndex=2","flatten add failure context");
   Check(output.Total()==4 && deletions==before+1,"flatten retains prefix until caller cleanup");output.Clear();Check(deletions==before+5,"prefix released once");
   output.failAddAt=0;failAt=allocations+1;
   Check(!builder.flattenWaveRange("USDJPY",waves,0,1,output) && builder.errorMessage=="wave point clone failed. waveIndex=0 pointIndex=3","flatten clone failure context");failAt=0;
   newer.zigZagPointList.points[3]=null;
   Check(!builder.flattenWaveRange("USDJPY",waves,0,1,output) && builder.errorMessage=="wave point is invalid. waveIndex=0 pointIndex=3","flatten invalid source context");
   foreach(ZigZagPoint point in older.zigZagPointList.points)Check(!point.deleted,"flatten leaves sources alive");
  }else if(scenario=="messages"){
   foreach(bool anchor in new[]{false,true}){
    string prefix=anchor?"three wave continuation anchor":"collapsed source point";
    Check(!(anchor?builder.addClonedContinuationAnchorPoint(null,"test",output):builder.addClonedPoint(null,"test",output)) && builder.errorMessage==prefix+" is invalid. source=test","invalid error");
    failAt=allocations+1;
    Check(!(anchor?builder.addClonedContinuationAnchorPoint(source,"test",output):builder.addClonedPoint(source,"test",output)) && builder.errorMessage==prefix+" clone failed. source=test","clone error");failAt=0;
   }
  }else {throw new Exception("unknown scenario");}
  return "PASS";
 }
}
'''


class PointListCopierTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = fixture()

    def test_clone_and_continuation_fields(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("success")'))

    def test_failure_status_and_owned_clone_cleanup(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("failures")'))

    def test_sequence_order_and_partial_failure(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("sequence")'))

    def test_anchor_order_and_failed_output_cleanup(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("anchors")'))

    def test_builder_error_context(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("messages")'))

    def test_flatten_order_deduplication_and_error_context(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("flatten")'))


if __name__ == '__main__':
    unittest.main()
