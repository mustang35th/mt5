"""Compare production final-wave transfer with deep-copy results and ownership."""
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
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public struct MarketContext {public int value;public override string ToString(){return value.ToString();}}
public class Resource:Api {
 public static int created,deleted;public bool disposed;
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
public class ZigZagPointUtil {
 public static void copyZigZagPointList(CArrayObj fromZigZagPointList,CArrayObj toZigZagPointList){
'''+body('ZigZag/ZigZagPointUtil.mqh', 'copyZigZagPointList')+r'''}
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
 public static string Run(){
  var original=Make();var copied=new CArrayObj();WaveUtil.copyWaveList(original,copied);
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
  return "PASS transfer";
 }
}
'''
        self.assertIn('PASS transfer', run_csharp(source, '[Fixture]::Run()'))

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
