"""Compare production Wave and ZigZag point transfers with deep-copy results and ownership."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

ELLIOT = ROOT / 'Include/Mstng/Elliot'


def body(file, name):
    source = (ELLIOT / file).read_text(encoding='utf-8-sig')
    source = re.sub(r'\b(Wave|ZigZagPoint)\s*\*\s*(?=clone\()', 'int ', source)
    text = method(source, name).replace('NULL', 'null').replace('::', '.')
    text = re.sub(r'\b(Wave|ZigZagPoint)\s*\*', r'\1 ', text)
    text = re.sub(r'\b(Wave|ZigZagPoint) (\w+) = ([\w.]+\.At\([^;]+\));', r'\1 \2 = (\1)\3;', text)
    return text


class WaveListTransferTests(unittest.TestCase):
    def test_values_parent_links_allocation_failures_and_single_owner(self):
        point_source = (ELLIOT / 'ZigZag/ZigZagPoint.mqh').read_text(encoding='utf-8-sig')
        fields = re.findall(r'^    (MarketContext|double|int|datetime|bool|string|ENUM_FIBO_DEPTH_ZONE) (\w+);', point_source, re.M)
        declarations = ''.join('public '+{'datetime': 'long', 'ENUM_FIBO_DEPTH_ZONE': 'int'}.get(kind, kind)+' '+name+
                               ('=""' if kind == 'string' else '')+';\n' for kind, name in fields)
        source = r'''
using System;using System.Linq;using System.Collections.Generic;using System.Reflection;
public class Api {
 public static T GetPointer<T>(T value){return value;}
 public const int POINTER_DYNAMIC=1;
 public static int CheckPointer(Resource value){
  if(value==null || value.disposed){return 0;}
  if(value.automatic){return 2;}
  return POINTER_DYNAMIC;
 }
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public struct MarketContext {public int value;public override string ToString(){return value.ToString();}}
public class Resource:Api {
 public static int created,deleted;public bool disposed,automatic;
 public Resource prev,next;
 public void Prev(Resource value){prev=value;}public void Next(Resource value){next=value;}
 public Resource(){created++;}public virtual void Dispose(){Check(!disposed,"double delete");disposed=true;deleted++;}
}
public class CArrayObj:Api {
 public List<Resource> items=new List<Resource>();bool own=true;public bool failAddArray;
 public bool FreeMode(){return own;}public void FreeMode(bool value){own=value;}
 public int Total(){return items.Count;}public Resource At(int i){return items[i];}
 public bool Add(Resource value){items.Add(value);return true;}
 public bool AddArray(CArrayObj source){if(failAddArray || source.Total()==0)return false;items.AddRange(source.items);return true;}
 public void Clear(){if(own)foreach(var item in items)if(item!=null)item.Dispose();items.Clear();}
}
public class ZigZagPoint:Resource {
 public Wave parentWave;
'''+declarations+'public ZigZagPoint clone(){'+body('ZigZag/ZigZagPoint.mqh', 'clone')+r'''}
}
public class DrawWorkload:Api {
 public static int calls,points;
 public static ulong startPointCopy(){return 123;}
 public static void recordPointCopy(ulong started,int count){Check(started==123,"copy timer paired");calls++;points+=count;}
}
public class ZigZagPointUtil:Api {
 public static void copyZigZagPointList(CArrayObj fromZigZagPointList,CArrayObj toZigZagPointList){
'''+body('ZigZag/ZigZagPointUtil.mqh', 'copyZigZagPointList')+r'''}
 public static bool takeZigZagPointList(CArrayObj fromZigZagPointList,CArrayObj toZigZagPointList){
'''+body('ZigZag/ZigZagPointUtil.mqh', 'takeZigZagPointList')+r'''}
}
public class Wave:Resource {
 public MarketContext marketContext;public int index;public bool isConfirmed,isMotive,isUptrend;
 public string trendLabel="",previousLastElliotLabel="";public object parentElliot;
 public CArrayObj zigZagPointList=new CArrayObj(),orgZigZagPointList=new CArrayObj(),recountZigZagPointList=new CArrayObj();
 public void setMarketContext(MarketContext context){marketContext=context;}
 public override void Dispose(){zigZagPointList.Clear();orgZigZagPointList.Clear();recountZigZagPointList.Clear();base.Dispose();}
 public Wave clone(){
'''+body('Wave.mqh', 'clone')+r'''}
 public void setParentWave(Wave wave){
'''+body('Wave.mqh', 'setParentWave')+r'''}
}
public class WaveUtil:Api {
 public static void copyWaveList(CArrayObj fromWaveList,CArrayObj toWaveList){
'''+body('WaveUtil.mqh', 'copyWaveList')+r'''}
 public static bool takeWaveList(CArrayObj fromWaveList,CArrayObj toWaveList){
'''+body('WaveUtil.mqh', 'takeWaveList')+r'''}
}
public class Fixture:Api {
 static ZigZagPoint Point(int seed){
  var point=new ZigZagPoint();
  foreach(var field in typeof(ZigZagPoint).GetFields(BindingFlags.Public|BindingFlags.Instance|BindingFlags.DeclaredOnly)){
   if(field.FieldType==typeof(int))field.SetValue(point,seed);
   else if(field.FieldType==typeof(long))field.SetValue(point,(long)seed*300);
   else if(field.FieldType==typeof(double))field.SetValue(point,seed+0.125);
   else if(field.FieldType==typeof(string))field.SetValue(point,"value"+seed);
   else if(field.FieldType==typeof(bool))field.SetValue(point,seed%2==0);
   else if(field.FieldType==typeof(MarketContext))field.SetValue(point,new MarketContext{value=seed});
  }
  return point;
 }
 static CArrayObj Make(){
  var list=new CArrayObj();
  for(int i=0;i<3;i++){
   var wave=new Wave{marketContext=new MarketContext{value=i},index=i,isConfirmed=i>0,isMotive=i%2==0,isUptrend=i%2==1,
    trendLabel="direction"+i,previousLastElliotLabel="work",parentElliot=new object()};
   for(int j=0;j<4;j++){wave.zigZagPointList.Add(Point(i*10+j));wave.orgZigZagPointList.Add(Point(i*10+j+4));}
   wave.recountZigZagPointList.Add(Point(99));list.Add(wave);
  }
  return list;
 }
 static string Values(object value){
  return String.Join("|",value.GetType().GetFields(BindingFlags.Public|BindingFlags.Instance|BindingFlags.DeclaredOnly)
   .Where(f=>f.Name!="parentWave" && f.Name!="parentElliot").Select(f=>{
    var field=f.GetValue(value);var list=field as CArrayObj;
    return f.Name+":"+(list==null?Convert.ToString(field):String.Join(",",list.items.Select(item=>Values(item))));
   }));
 }
 static void Parents(CArrayObj list){
  foreach(Wave wave in list.items){
   Check(wave.parentElliot==null && wave.previousLastElliotLabel=="" && wave.recountZigZagPointList.Total()==0,"clone-omitted work fields cleared");
   foreach(ZigZagPoint point in wave.zigZagPointList.items.Concat(wave.orgZigZagPointList.items))Check(point.parentWave==wave && !point.disposed,"point bound to living owner");
  }
 }
 static void TestPointLists(){
  var input=new CArrayObj();var copied=new CArrayObj();var output=new CArrayObj();
  var parent=new Wave();var stale=Point(50);output.Add(stale);
  for(int i=1;i<=4;i++){
   var point=Point(i);point.parentWave=parent;point.Prev(parent);point.Next(parent);input.Add(point);
  }
  var identities=input.items.ToArray();ZigZagPointUtil.copyZigZagPointList(input,copied);
  int before=Resource.created,calls=DrawWorkload.calls,points=DrawWorkload.points;
  Check(!ZigZagPointUtil.takeZigZagPointList(input,input),"same collection");
  input.FreeMode(false);Check(!ZigZagPointUtil.takeZigZagPointList(input,output) && !input.FreeMode(),"borrowed points");input.FreeMode(true);
  output.FreeMode(false);Check(!ZigZagPointUtil.takeZigZagPointList(input,output) && !output.FreeMode(),"borrowed destination");output.FreeMode(true);
  input.At(1).automatic=true;Check(!ZigZagPointUtil.takeZigZagPointList(input,output),"non-dynamic point");input.At(1).automatic=false;
  input.Add(null);Check(!ZigZagPointUtil.takeZigZagPointList(input,output) && input.Total()==5 && !stale.disposed,"invalid source leaves lists intact");input.items.RemoveAt(4);
  output.failAddArray=true;
  Check(!ZigZagPointUtil.takeZigZagPointList(input,output) && output.Total()==0 && stale.disposed,"failed append clears old output only");
  Check(input.FreeMode() && output.FreeMode() && input.items.SequenceEqual(identities),"failed append leaves source owned");
  foreach(ZigZagPoint point in input.items){
   Check(!point.disposed && point.parentWave==parent && point.prev==parent && point.next==parent,"failure keeps links");
  }
  output.failAddArray=false;
  Check(ZigZagPointUtil.takeZigZagPointList(input,output),"point transfer succeeds after retry");
  Check(input.Total()==0 && input.FreeMode() && output.FreeMode() && output.items.SequenceEqual(identities),"identity, order and sole owner");
  input.Clear();
  for(int i=0;i<4;i++){
   var point=(ZigZagPoint)output.At(i);
   Check(!point.disposed && Values(point)==Values(copied.At(i)),"matches all copied fields");
   Check(point.parentWave==null && point.prev==null && point.next==null,"clone resets parent and list links");
  }
  Check(Resource.created==before && DrawWorkload.calls==calls && DrawWorkload.points==points,"no allocation or deep-copy charge");
  ((ZigZagPoint)copied.At(0)).rate=987;
  Check(((ZigZagPoint)output.At(0)).rate!=987,"correction copy independent");
  Check(ZigZagPointUtil.takeZigZagPointList(copied,output) && copied.Total()==0 && ((ZigZagPoint)output.At(0)).rate==987,"corrected result takes over");
  Check(identities.All(point=>point.disposed),"old points released exactly once");
  Check(ZigZagPointUtil.takeZigZagPointList(input,output) && output.Total()==0,"empty transfer");
  input.Add(null);input.Add(Point(8));ZigZagPointUtil.copyZigZagPointList(input,output);
  Check(DrawWorkload.calls==calls+1 && DrawWorkload.points==points+1 && output.Total()==1,"count registered points only");
  input.Clear();copied.Clear();output.Clear();parent.Dispose();
  Check(Resource.created==Resource.deleted,"all point resources released once");
 }
 public static string Run(){
  var original=Make();var copied=new CArrayObj();WaveUtil.copyWaveList(original,copied);
  Check(DrawWorkload.calls==6 && DrawWorkload.points==24,"count copied lists and registered points");
  var identities=original.items.ToArray();var destination=new CArrayObj();var stale=new Wave();destination.Add(stale);
  int before=Resource.created;
  Check(WaveUtil.takeWaveList(original,destination),"transfer succeeds");
  Check(Resource.created==before && original.Total()==0 && original.FreeMode() && destination.FreeMode(),"no waves or points allocated; ownership restored");
  Check(stale.disposed && destination.items.SequenceEqual(identities),"replaces old destination and preserves wave identity/order");
  Check(String.Join(";",destination.items.Select(Values))==String.Join(";",copied.items.Select(Values)),"all Wave and point values equal production deep copy");
  Parents(destination);Parents(copied);original.Clear();Check(identities.All(item=>!item.disposed),"producer cleanup cannot delete transferred results");
  ((ZigZagPoint)((Wave)destination.At(0)).zigZagPointList.At(0)).rate=123;
  Check(((ZigZagPoint)((Wave)copied.At(0)).zigZagPointList.At(0)).rate!=123,"separate analysis result remains independent");
  destination.Clear();copied.Clear();Check(Resource.created==Resource.deleted,"success resources freed exactly once");
  original=Make();destination=new CArrayObj();destination.failAddArray=true;before=Resource.created;
  Check(!WaveUtil.takeWaveList(original,destination) && original.Total()==3 && destination.Total()==0 && Resource.created==before,"allocation failure leaves source owned");
  Check(((Wave)original.At(0)).previousLastElliotLabel=="work","failed transfer does not normalize source");
  destination.failAddArray=false;Check(WaveUtil.takeWaveList(original,destination),"failed allocation can retry");destination.Clear();
  Check(WaveUtil.takeWaveList(original,destination) && destination.Total()==0,"empty source succeeds without AddArray Reserve(0)");
  original=Make();Check(!WaveUtil.takeWaveList(original,original) && original.Total()==3,"same list rejected");
  original.FreeMode(false);Check(!WaveUtil.takeWaveList(original,destination),"borrowed source rejected");original.FreeMode(true);
  destination.FreeMode(false);Check(!WaveUtil.takeWaveList(original,destination),"nonowning destination rejected");destination.FreeMode(true);
  original.Add(null);Check(!WaveUtil.takeWaveList(original,destination) && original.Total()==4,"invalid result rejected before ownership change");original.Clear();
  Check(Resource.created==Resource.deleted,"failure cleanup has no leaks/double deletes");
  TestPointLists();
  return "PASS transfer";
 }
}
'''
        self.assertIn('PASS transfer', run_csharp(source, '[Fixture]::Run()'))

    def test_point_transfers_are_limited_to_discarded_results(self):
        for filename, name, producer, step in (
            ('ElliotBase', 'setZigZagPointList', 'zigZag.zigZagPointList', 'zigZag.addPoint('),
            ('ElliotWithHigherAll', 'correctZigZagPoint', 'zigZagCorrector.orgZigZagPointList', 'zigZagCorrector.correct('),
        ):
            source = (ELLIOT / 'Analysis' / (filename + '.mqh')).read_text(encoding='utf-8-sig')
            code = re.sub(r'\s+', '', method(source, name))
            transfer = f'if(!ZigZagPointUtil::takeZigZagPointList({producer},this.zigZagPointList))'
            self.assertLess(code.index(step), code.index(transfer))
            self.assertIn('returnfalse;', code.split(transfer)[1].split('}')[0])
            self.assertNotIn('copyZigZagPointList(', code)
        corrector = (ELLIOT / 'Analysis/ZigZagCorrector.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('ZigZagPointUtil::copyZigZagPointList(', method(corrector, 'correct'))

    def test_final_result_handoffs_only_and_atomic_array_append(self):
        source = (ELLIOT / 'Elliot.mqh').read_text(encoding='utf-8-sig')
        analyze = method(source, 'analyzeWaves')
        self.assertEqual(2, analyze.count('if (!WaveUtil::takeWaveList('))
        self.assertNotIn('copyWaveList(', analyze)
        self.assertLess(analyze.rindex('takeWaveList('), analyze.index('this.setCCompleted()'))
        # Confirm the local standard-library contract used for failure ownership.
        array = (ROOT / 'Include/Arrays/ArrayObj.mqh').read_text(encoding='utf-8-sig')
        append = array.split('bool CArrayObj::AddArray(')[1].split('//+')[0]
        self.assertLess(append.index('if(!Reserve(num))'), append.index('m_data[m_data_total++]'))
        self.assertIn('return(false);', append.split('m_data[m_data_total++]')[0])
        for name in ('ElliotRecount.mqh', 'ElliotSubwaves.mqh'):
            self.assertIn('WaveUtil::copyWaveList(', (ELLIOT / 'Analysis' / name).read_text(encoding='utf-8-sig'))


if __name__ == '__main__':
    unittest.main()
