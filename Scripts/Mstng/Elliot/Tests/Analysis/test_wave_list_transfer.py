"""Compare production Wave and ZigZag point transfers with deep-copy results and ownership."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

ELLIOT = ROOT / 'Include/Mstng/Elliot'


def body(file, name, skip=0):
    source = (ELLIOT / file).read_text(encoding='utf-8-sig')
    if skip:
        source = re.sub(r'\bvoid ' + name + r'\s*\(', 'void ignored(', source, count=skip)
    source = re.sub(r'\b(Wave|ZigZagPoint)\s*\*\s*(?=(?:clone|getFromBarIndex)\()', 'int ', source)
    source = source.replace('ElliotSegmentSnapshot *selectSegmentForAnalysis', 'int selectSegmentForAnalysis')
    text = method(source, name).replace('NULL', 'null').replace('::', '.')
    text = re.sub(r'\b(Wave|ZigZagPoint)\s*\*', r'\1 ', text)
    text = re.sub(r'\b(Wave|ZigZagPoint) (\w+) = ([\w.]+\.At\([^;]+\));', r'\1 \2 = (\1)\3;', text)
    return text


def analysis_body(owner, name, skip=0):
    code = body('Analysis/' + owner + '.mqh', name, skip)
    code = re.sub(r'if \(isDebugOutputEnabled\) \{[^}]*\}', '', code)
    code = re.sub(r'bool isDebugOutputEnabled = [^;]+;|this\.logger\.\w+\([^;]*\);', '', code)
    code = re.sub(r'LogUtil\.printMethod(?:Start|End)\([^;]*\);', '', code)
    code = code.replace('CArrayObj zigZagPointList;', 'var zigZagPointList=new CArrayObj();')
    code = code.replace('__FUNCTION__', '"' + name + '"')
    return code.replace('delete zigZagPointNew;', 'zigZagPointNew.Dispose();')


class WaveListTransferTests(unittest.TestCase):
    def test_reanalysis_scans_complete_sequences_and_stops_at_first_match(self):
        base = 'Reanalysis/ElliotReanalysisSequenceBase.mqh'
        scan = body(base, 'analyzeFirst')
        scan = re.sub(r'if \(this\.logger\.isDebugOutputEnabled\(\)\) \{[^}]*\}', '', scan)
        scan = re.sub(r'(?:LogUtil|this\.logger)\.\w+\([^;]*\);', '', scan)
        source = r"""
using System;
public class Fixture {
    int count, first, visits, attempts;
    bool succeeds, reanalysisPerformed;
    bool isTarget(int index) {
        if (index != visits++) throw new Exception("scan order");
        return index >= first;
    }
    bool reanalyze(int index) {
        if (index != first || ++attempts != 1) throw new Exception("unexpected retry");
        return succeeds;
    }
    bool performed(){""" + body(base, 'wasReanalysisPerformed') + """}
    bool analyzeFirst(int fromWaveCount,string fromMethodName){""" + scan.replace('this.waveList.Total()', 'this.count') + """}
"""
        for name, width in (('SameTrend', 2), ('ThreeWaveContinuation', 3)):
            entry = body('Reanalysis/ElliotReanalysis' + name + '.mqh', 'analyze')
            source += 'bool scan' + str(width) + '(){' + entry.replace('__FUNCTION__', '"test"') + '}'
        source += r"""
    public string Run() {
        for (int width=2; width<=3; width++) {
            for (count=0; count<=7; count++) {
                int windows=Math.Max(0,count-width+1);
                for (first=0; first<=windows; first++) {
                    foreach (bool ok in new[]{false,true}) {
                        visits=attempts=0;
                        succeeds=ok;
                        bool result=width==2 ? scan2() : scan3();
                        bool match=first<windows;
                        if(result!=(!match||ok) || performed()!=match || attempts!=(match?1:0)
                                || visits!=Math.Min(first+1,windows)) throw new Exception("scan result");
                    }
                }
            }
        }
        return "PASS sequence";
    }
}"""
        self.assertIn('PASS sequence', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_narrow_wave_points_preserve_endpoints_and_traversal_order(self):
        base = 'Reanalysis/ElliotReanalysisNarrowWaveBase.mqh'
        narrow = body(base, 'isNarrowWave')
        narrow = narrow[narrow.index('bool isNarrowWave = false;'):narrow.rindex('if (isDebugOutputEnabled)')]
        narrow = re.sub(r'Wave wave = [^;]+;', '', narrow)
        narrow = narrow.replace('CArrayObj *points = &(wave.zigZagPointList);', 'var points = wave.zigZagPointList;')
        points = body(base, 'buildReanalysisPoints')
        points = points.replace('CArrayObj *points = &(fromWaveCurrent.zigZagPointList);',
                                'var points = fromWaveCurrent.zigZagPointList;')
        for side, flag in [('Left', 'false'), ('Right', 'true')]:
            path = ELLIOT / f'Reanalysis/ElliotReanalysisNarrowWave{side}.mqh'
            self.assertEqual(2, path.read_text(encoding='utf-8-sig').count(f', fromWaveList, {flag});'))
        code = r'''
using System;
using System.Collections.Generic;
using System.Linq;
public class Points {
    class ZigZagPoint { public double rate; }
    class CArrayObj : List<ZigZagPoint> {
        public ZigZagPoint At(int i){return this[i];}
        public int Total(){return Count;}
    }
    class Wave {
        public CArrayObj zigZagPointList=new CArrayObj();
        public ZigZagPoint getLatestPoint(){return zigZagPointList.Last();}
    }
    static class ZigZagPointUtil {
        public static void insertPoint(CArrayObj list,ZigZagPoint point){list.Insert(0,point);}
        public static void addPoint(CArrayObj list,ZigZagPoint point){list.Add(point);}
    }
    bool fromRightSide;
    bool isBetweenHighAndLow(double high,double low,double rate){''' + body('Analysis/ElliotBase.mqh', 'isBetweenHighAndLow') + r'''}
    bool Narrow(Wave wave,double high,double low){''' + narrow + r'''return isNarrowWave;}
    void Build(Wave fromWaveCurrent,double fromHigh,double fromLow,CArrayObj fromResult){''' + points + r'''}
    public static void Run(){
        var owner=new Points();
        foreach(bool right in new[]{false,true}){
            owner.fromRightSide=right;
            for(int count=0;count<=8;count++){
                for(int mask=0;mask<(1<<count);mask++){
                    var sample=new Wave();
                    var rates=sample.zigZagPointList;
                    for(int i=0;i<count;i++)rates.Add(new ZigZagPoint{rate=(mask>>i)&1});
                    bool match=false;
                    if(right){
                        for(int i=count-2;i>1;i--)match|=rates[i].rate==1 && rates[i-1].rate==1;
                    }else{
                        for(int i=0;i<count-2;i++)match|=rates[i].rate==1 && rates[i+1].rate==1;
                    }
                    if(owner.Narrow(sample,2,0)!=match)throw new Exception("narrow pair boundary");
                }
            }
            for(int count=2;count<=8;count++){
                for(int mask=0;mask<Math.Pow(5,count-2);mask++){
                    var wave=new Wave();
                    var input=wave.zigZagPointList;
                    input.Add(new ZigZagPoint{rate=1});
                    int digits=mask;
                    for(int i=1;i<count-1;i++){
                        input.Add(new ZigZagPoint{rate=digits%5});
                        digits/=5;
                    }
                    input.Add(new ZigZagPoint{rate=3});
                    var actual=new CArrayObj();
                    owner.Build(wave,3,1,actual);
                    var expected=new List<ZigZagPoint>(input);
                    if(right)expected.Reverse();
                    while(expected.Count>2 && expected[1].rate==2)expected.RemoveAt(1);
                    if(right)expected.Reverse();
                    if(!actual.SequenceEqual(expected) || input.Count!=count)throw new Exception("narrow wave");
                }
            }
        }
    }
}
'''
        run_csharp(code, '[Points]::Run()')

    def wave_fixture(self):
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
 public bool Shift(int index,int delta){var item=items[index];items.RemoveAt(index);items.Insert(index+delta,item);return true;}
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
 public static void setOrgField(CArrayObj fromZigZagPointList){
'''+body('ZigZag/ZigZagPointUtil.mqh', 'setOrgField')+r'''}
 public static ZigZagPoint getFromBarIndex(CArrayObj fromZigZagPointList,int barIndex,bool isPeak){
'''+body('ZigZag/ZigZagPointUtil.mqh', 'getFromBarIndex')+r'''}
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
public partial class Fixture:Api {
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
        return source

    def test_past_segment_flow_reanalysis_order_and_early_exits(self):
        def production(name):
            text = body('Analysis/ElliotWithHigherAll.mqh', name)
            text = re.sub(r'if \(this\.logger\.isDebugOutputEnabled\(\)\) \{[^}]*\}', '', text)
            text = re.sub(r'(?:this\.logger\.error|LogUtil\.printMethod(?:Start|End))\([^;]*\);', '', text)
            text = text.replace('ElliotSegmentSnapshot *segment', 'ElliotSegmentSnapshot segment')
            text = text.replace('this.marketContext.timeFrame', '60')
            text = text.replace('reanalyzeSegment(fromAnalysis, changed)', 'reanalyzeSegment(fromAnalysis, ref changed)')
            return text.replace('ElliotWithHigher elliotWithHigher(', 'var elliotWithHigher=new ElliotWithHigher(')

        source = r'''
using System;
public class Fixture {
 static string calls;
 static bool hit,otherHit;
 static int fail,collapse,changes,rounds;
 const string segmentHit="H",segmentMiss="M",segmentRelocated="R",segmentLatestHit="L",segmentLatestMiss="N";
 bool isReanalyze=true,isBuy=true;string buySellLabel="BUY",marketContext="USDJPY";
 class DrawWorkload {public static void recordCheck(string key){calls+=key;}
  public static void recordPastSegment(int frame,bool eligible,bool reused){if(!eligible && reused)throw new Exception("invalid reuse");}
 }
 class ZigZagElliotAnalysisProfile {public static int getHigherReanalyzeMaxRounds(){return rounds;}}
 static int waveCount=3;
 class ListData {public int count=waveCount;public int Total(){return count;}}
 class ElliotSegmentSnapshot {
  public ListData waves=new ListData();
  public bool matches(string context,bool buy,string label,bool motive,bool up,int limit,ListData points){return hit;}
  public void store(string context,bool buy,string label,bool motive,bool up,int limit,ListData points,ListData result){calls+="S";}
 }
 class Cache {
  public ElliotSegmentSnapshot findOtherSegment(string context,bool buy,string label,bool motive,bool up,int limit,ListData p){
   if(otherHit){return new ElliotSegmentSnapshot();}return null;
  }
  public ElliotSegmentSnapshot selectLatest(ListData p){calls+="U";return new ElliotSegmentSnapshot();}
  public ElliotSegmentSnapshot selectSegment(ListData p){calls+="Q";return new ElliotSegmentSnapshot();}}
 Cache segmentCache=new Cache();
 class ElliotWithHigher {
  public ListData waveList=new ListData();int step;
  public ElliotWithHigher(string context,bool buy,string label,ListData points,bool motive,bool latest){}
  public bool analyze(){calls+="A";if(collapse==0)waveList.count=1;return fail!=0;}
  bool Next(int stage){calls+=stage;step++;if(collapse==step)waveList.count=1;return step!=fail;}
  public bool wasReanalysisPerformed(){return step<=changes;}
  public bool reanalyzeSameTrend(){return Next(1);}
  public bool reanalyzeThreeWaveContinuation(){return Next(2);}
  public bool reanalyzeNarrowWaveLeft(){return Next(3);}
  public bool reanalyzeNarrowWaveRight(){return Next(4);}
 }
 void appendSegment(ListData data){calls+="P";}
 bool addWavePoint2(ListData p,bool motive,bool up){calls+="T";return true;}
 bool getWaveWithHigher(ListData fromZigZagPointList,bool isMotive,bool isUptrend,bool isLatest,bool fromRegularSegment){
''' + production('getWaveWithHigher') + r'''}
 ElliotSegmentSnapshot selectSegmentForAnalysis(ListData fromPoints,bool fromRegularSegment,bool fromLatest){
''' + production('selectSegmentForAnalysis') + r'''}
 bool tryReuseSegment(ElliotSegmentSnapshot fromSegment,ListData fromPoints,bool fromMotive,bool fromUptrend,int fromMaxRounds,bool fromLatest){
''' + production('tryReuseSegment') + r'''}
 void storeSegment(ElliotSegmentSnapshot fromSegment,ListData fromPoints,bool fromMotive,bool fromUptrend,int fromMaxRounds,ListData fromWaves){
''' + production('storeSegment') + r'''}
 bool analyzeSegment(ElliotWithHigher fromAnalysis,int fromMaxRounds){''' + production('analyzeSegment') + r'''}
 bool reanalyzeSegment(ElliotWithHigher fromAnalysis,ref bool toChanged){''' + production('reanalyzeSegment') + r'''}
 void Check(string expected,bool latest=false,bool past=true,int count=3){
  calls="";bool ok=getWaveWithHigher(new ListData{count=count},true,true,latest,past);
  if(ok!=(fail<0)||calls!=expected)throw new Exception(expected+" got "+calls+" "+ok);
 }
 public static string Run(){
  var x=new Fixture();rounds=3;fail=collapse=-1;changes=0;hit=true;
  x.Check("T",count:2);x.Check("QHP");x.Check("ULP",latest:true);x.Check("A1234P",latest:true,past:false);x.Check("A1234P",past:false);
  x.isReanalyze=false;x.Check("AP");x.isReanalyze=true;hit=false;
  otherHit=true;x.Check("UNA1234PS",latest:true);x.Check("QRHP");otherHit=false;
  x.segmentCache=null;x.Check("A1234P");x.segmentCache=new Cache();
  waveCount=2;x.Check("QMA13PS");waveCount=3;
  x.Check("QMA1234PS");changes=1;x.Check("QMA12341234PS");changes=99;x.Check("QMA123412341234PS");
  rounds=0;x.Check("QMAPS");rounds=3;
  for(int i=0;i<=4;i++){
   collapse=i;x.Check("QMA"+"1234".Substring(0,i)+"PS");
   collapse=-1;fail=i;x.Check("QMA"+"1234".Substring(0,i));fail=-1;
  }
  return "PASS order";
 }
}'''
        self.assertIn('PASS order', run_csharp(source, '[Fixture]::Run()'))

    def test_only_bounded_closed_segments_are_eligible(self):
        code = (ELLIOT / 'Analysis/ElliotSegmentCache.mqh').read_text(encoding='utf-8-sig')
        latest = method(code.replace('ElliotSegmentSnapshot *selectLatest', 'int selectLatest'), 'selectLatest')
        latest = latest.replace('NULL', 'null')
        eligible = method(code, 'acceptsPoints').replace('NULL', 'null')
        eligible = eligible.replace('ZigZagPoint *point = ', 'ZigZagPoint point = (ZigZagPoint)')
        select = method(code.replace('ElliotSegmentSnapshot *selectSegment', 'int selectSegment'), 'selectSegment')
        select = select.replace('NULL', 'null')
        select = select.replace('ElliotSegmentSnapshot *entry', 'ElliotSegmentSnapshot entry')
        select = select.replace('delete entry;', 'entry.Dispose();')
        search = method(code.replace('ElliotSegmentSnapshot *findOtherSegment', 'int findOtherSegment'), 'findOtherSegment')
        search = search.replace('NULL', 'null').replace('ElliotSegmentSnapshot *candidate = ', 'ElliotSegmentSnapshot candidate = (ElliotSegmentSnapshot)')
        source = self.wave_fixture() + r'''
public partial class Fixture {
 class ElliotSegmentSnapshot:Resource {
  public bool match;
  public bool matches(MarketContext c,bool buy,string label,bool motive,bool up,int limit,CArrayObj p){return match;}
 }
 class Cache {
  const int PERIOD_H1=60,PERIOD_H4=240;
  bool extended;
  public int cursor;public CArrayObj entries=new CArrayObj();
  public ElliotSegmentSnapshot latest=new ElliotSegmentSnapshot();
  bool MathIsValidNumber(double v){return !Double.IsNaN(v) && !Double.IsInfinity(v);}
  bool acceptsPoints(CArrayObj fromPoints,bool fromLatest){''' + eligible + r'''}
  public Resource selectLatest(CArrayObj fromPoints){''' + latest + r'''}
  public void begin(int fromFrame=0){''' + analysis_body('ElliotSegmentCache','begin') + r'''}
  public Resource findOtherSegment(MarketContext fromContext,bool fromBuy,string fromLabel,bool fromMotive,bool fromUptrend,int fromRounds,CArrayObj fromPoints){''' + search + r'''}
 public Resource selectSegment(CArrayObj fromPoints){''' + select + r'''}
 }
 public static string Closed(){
  var c=new Cache();var p=new CArrayObj();p.Add(Point(1));p.Add(Point(2));c.begin();
  Check(c.selectSegment(p)==null,"two points");
  var newest=Point(0);p.Add(newest);Check(c.selectSegment(p)==null,"open bar");
  Check(c.selectLatest(p)==null,"forming bar in history");
  newest.barIndex=3;newest.barTime=300;var head=(ZigZagPoint)p.At(0);head.barIndex=0;
  Check(c.selectLatest(p)==c.latest && c.cursor==0 && c.entries.Total()==0,"dedicated latest entry");
  head.rate=Double.NaN;Check(c.selectLatest(p)==null,"invalid latest price");head.rate=1.0;head.barIndex=1;
  head.barIndex=-1;Check(c.selectLatest(p)==null && c.selectSegment(p)==null,"invalid index");head.barIndex=1;
  head.barTime=0;Check(c.selectLatest(p)==null && c.selectSegment(p)!=null,"latest time only");head.barTime=100;c.begin();
  var first=c.selectSegment(p);Check(first!=null,"first closed segment");
  for(int i=1;i<4;i++)Check(c.selectSegment(p)!=null,"next");
  var large=new CArrayObj();while(large.Total()<17)large.Add(Point(1));
  Check(c.selectSegment(large)==null && c.cursor==4,"extra slot size limit");large.Clear();
  while(p.Total()<16)p.Add(Point(1));
  Check(c.selectSegment(p)!=null && c.selectSegment(p)!=null,"two extra short segments");
  Check(c.selectSegment(p)==null && c.entries.Total()==6,"bounded");
  c.begin();Check(c.selectSegment(p)==first,"reuse");
  var third=(ElliotSegmentSnapshot)c.entries.At(2);third.match=true;
  Check(c.findOtherSegment(new MarketContext(),true,"B",true,true,3,p)==third,"relocated");
  Check(c.entries.At(0)==third && c.selectSegment(p)==first,"stable order");
  Check(c.findOtherSegment(new MarketContext(),true,"B",true,true,3,p)==null,"consumed only once");
  while(p.Total()<64)p.Add(Point(1));
  Check(c.selectSegment(p)!=null,"64 points");p.Add(Point(2));Check(c.selectSegment(p)==null,"65 points");
  Check(c.selectLatest(p)==null,"latest limit");c.latest.Dispose();
  foreach(int tf in new[]{60,240,15}){
   var extra=new Cache();extra.begin(tf);
   for(int i=0;i<4;i++)Check(extra.selectSegment(p)==null,"long segment rejected");
   var points=new CArrayObj();while(points.Total()<32)points.Add(Point(1));
   for(int i=0;i<4;i++)Check(extra.selectSegment(points)!=null,"regular slots");
   var top=(ZigZagPoint)points.At(0);top.barIndex=0;
   Check(extra.selectSegment(points)==null,"no forming point in extended slots");top.barIndex=1;
   points.Add(Point(1));Check(extra.selectSegment(points)==null,"extra slot bound");points.Clear();
   while(points.Total()<32)points.Add(Point(1));
   if(tf!=15){
    for(int i=4;i<10;i++)Check(extra.selectSegment(points)!=null,"extended slots");
    Check(extra.entries.Total()==10,"expanded only through tenth");
    extra.begin(tf);for(int i=0;i<10;i++)Check(extra.selectSegment(points)==extra.entries.At(i),"same cached segment");
   }
   Check(extra.selectSegment(points)==null,"bounded or incompatible frame");
   points.Clear();extra.latest.Dispose();extra.entries.Clear();
  }
  c.entries.Clear();p.Clear();Check(Resource.created==Resource.deleted,"cleanup");return "PASS closed";
 }
}'''
        self.assertIn('PASS closed', run_csharp(source, '[Fixture]::Closed()'))

    def test_past_segment_requires_all_input_values_and_owns_its_result(self):
        owner = 'ElliotSegmentCache'
        higher = analysis_body('ElliotWithHigherAll', 'getWaveWithHigher')
        selection = analysis_body('ElliotWithHigherAll', 'selectSegmentForAnalysis')
        self.assertIn('!fromRegularSegment || !this.isReanalyze || this.segmentCache == null', selection)
        self.assertLess(higher.index('this.selectSegmentForAnalysis('), higher.index('this.tryReuseSegment('))
        self.assertLess(higher.index('this.tryReuseSegment('), higher.index('this.analyzeSegment('))
        self.assertLess(higher.index('this.appendSegment(elliotWithHigher.waveList)'), higher.index('this.storeSegment('))
        fields = 'public string symbolName,timeFrameLabel;public int timeFrame,digits;'
        source = self.wave_fixture().replace('struct MarketContext {', 'struct MarketContext {' + fields)
        source = source.replace('new MarketContext{value=seed}', 'new MarketContext{value=seed,digits=seed}')
        args = ('MarketContext fromContext,bool fromBuy,string fromLabel,bool fromMotive,'
                'bool fromUptrend,int fromRounds,CArrayObj fromPoints')
        source += r'''
public partial class Fixture {
 class Key:Api {
  CArrayObj points=new CArrayObj();
  MarketContext context;bool buy,motive,uptrend;string label;int rounds;
  bool sameContext(MarketContext fromLeft,MarketContext fromRight){''' + analysis_body(owner,'sameContext') + r'''}
  bool samePoint(ZigZagPoint fromLeft,ZigZagPoint fromRight){''' + analysis_body(owner,'samePoint') + r'''}
  public bool matchesInput(''' + args + '){' + analysis_body(owner,'matchesInput') + r'''}
  public bool capture(''' + args + '){' + analysis_body(owner,'capture') + r'''}
  public void clear(){''' + analysis_body(owner,'clear') + r'''}
 }
 class Snapshot:Api {
  public CArrayObj waves=new CArrayObj();public Key key=new Key();
  public bool matches(''' + args + '){' + analysis_body(owner,'matches') + r'''}
  public void store(''' + args + ',CArrayObj fromWaves){' + analysis_body(owner,'store') + r'''}
 }
 public static string Segment(){
  foreach(int tf in new[]{60,240}){
   var frame=new MarketContext{symbolName="GBPJPY",timeFrame=tf,digits=3,timeFrameLabel=tf==60?"H1":"H4"};
   var input=new CArrayObj();for(int i=1;i<=32;i++)input.Add(Point(i));
   var expanded=new Snapshot();var fresh=Make();var expected=new CArrayObj();
   WaveUtil.copyWaveList(fresh,expected);
   expanded.store(frame,true,"B",false,true,3,input,fresh);
   Check(expanded.matches(frame,true,"B",false,true,3,input),"closed frame matches");
   Check(String.Join(";",expanded.waves.items.Select(Values))==String.Join(";",expected.items.Select(Values)),
       "cached frame agrees with original wave and point values");
   Parents(expanded.waves);
   ((ZigZagPoint)input.At(15)).rate+=0.01;
   Check(!expanded.matches(frame,true,"B",false,true,3,input),"interior price forces reanalysis");
   input.Clear();expanded.key.clear();expanded.waves.Clear();expected.Clear();fresh.Clear();
  }
  var s=new Snapshot();var p=new CArrayObj();p.Add(Point(1));p.Add(Point(2));p.Add(Point(3));
  var c=new MarketContext{symbolName="GBPJPY",timeFrame=5,digits=3,timeFrameLabel="M5"};
  var result=Make();Check(!s.matches(c,true,"B",false,true,3,p),"cold");
  s.store(c,true,"B",false,true,3,p,result);
  Check(result.Total()==0 && s.waves.Total()==3 && s.matches(c,true,"B",false,true,3,p),"warm");
  var changed=c;changed.timeFrame=15;
  Check(!s.matches(changed,true,"B",false,true,3,p) && !s.matches(c,false,"B",false,true,3,p)
     && !s.matches(c,true,"S",false,true,3,p) && !s.matches(c,true,"B",true,true,3,p)
     && !s.matches(c,true,"B",false,false,3,p) && !s.matches(c,true,"B",false,true,4,p),"key");
  var middle=p.At(1);var other=Point(5);
  foreach(var field in typeof(ZigZagPoint).GetFields(BindingFlags.Public|BindingFlags.Instance|BindingFlags.DeclaredOnly)){
   if(field.Name=="parentWave")continue;
   var saved=field.GetValue(middle);field.SetValue(middle,field.GetValue(other));
   Check(!s.matches(c,true,"B",false,true,3,p),"interior change "+field.Name);
   field.SetValue(middle,saved);
  }
  Check(s.matches(c,true,"B",false,true,3,p),"restored");
  s.waves.failAddArray=true;result=Make();s.store(c,true,"B",false,true,3,p,result);
  Check(!s.matches(c,true,"B",false,true,3,p) && result.Total()==3,"cannot store");
  result.Clear();other.Dispose();p.Clear();s.key.clear();s.waves.Clear();
  Check(Resource.created==Resource.deleted,"single owner");return "PASS segment";
 }
}'''
        self.assertIn('PASS segment', run_csharp(source, '[Fixture]::Segment()'))

    def test_horizontal_points_built_once_for_the_immediate_higher_frame(self):
        source = self.wave_fixture().replace(
            'public static int calls,points;',
            'public static int calls,points,horizontal;'
            ' public static void recordHorizontalCopies(int count){horizontal+=count;}')
        builder = body('Elliot.mqh', 'setZigZagPointList').replace(
            'delete zigZagPointClone;', 'zigZagPointClone.Dispose();')
        source += r'''
public partial class Fixture {
 class Frame {
  public CArrayObj waveList=Make(),zigZagPointList=new CArrayObj();
  public bool horizontalPointsPending=true;
  public void prepareHorizontalPoints(){''' + body('Elliot.mqh', 'prepareHorizontalPoints') + r'''}
  public void setZigZagPointList(){''' + builder + r'''}
 }
 public static string Horizontal(){
  var frames=Enumerable.Range(0,8).Select(i=>new Frame()).ToArray();
  var higher=frames[1];
  higher.prepareHorizontalPoints();
  int allocations=Resource.created;
  higher.prepareHorizontalPoints();
  Check(Resource.created==allocations && DrawWorkload.horizontal==9,"one display copy across repeated draws");
  Check(frames.Where(frame=>frame!=higher).All(frame=>frame.zigZagPointList.Total()==0),"unrequested frames");
  int count=0;
  foreach(Wave wave in higher.waveList.items){
   for(int j=wave.zigZagPointList.Total()-1;j>0;j--){
    var original=(ZigZagPoint)wave.zigZagPointList.At(j);
    var point=(ZigZagPoint)higher.zigZagPointList.At(count++);
    Check(original!=point && point.barTime==original.barTime && point.rate==original.rate
       && point.isPeak==original.isPeak,"horizontal line coordinates and order");
   }
  }
  foreach(var frame in frames){frame.zigZagPointList.Clear();frame.waveList.Clear();}
  Check(Resource.created==Resource.deleted,"no retained display points");
  return "PASS horizontal";
 }
}
'''
        self.assertIn('PASS horizontal', run_csharp(source, '[Fixture]::Horizontal()'))
        draw = (ROOT / 'Include/Mstng/Draw/Chart/DrawHorizontalLine.mqh').read_text(encoding='utf-8-sig')
        self.assertLess(draw.index('elliotHigher.prepareHorizontalPoints();'), draw.index('this.draw(elliotHigher,'))
        self.assertIn('if (!this.horizontalPointsPending)', body('Elliot.mqh', 'analyzeWaves'))

    def test_values_parent_links_allocation_failures_and_single_owner(self):
        self.assertIn('PASS transfer', run_csharp(self.wave_fixture(), '[Fixture]::Run()'))

    def test_reanalysis_handoffs_preserve_results_failures_and_ownership(self):
        kinds = ('SameTrend', 'ThreeWaveContinuation', 'NarrowWaveLeft', 'NarrowWaveRight')
        workers = []
        methods = []
        for kind in kinds:
            worker = 'ElliotReanalysis' + kind
            name = 'reanalyze' + kind
            code = body('Analysis/ElliotWithHigher.mqh', name)
            code = re.sub(r'\b' + worker + r'\s*\*', worker + ' ', code)
            code = re.sub(r'delete (\w+);', r'\1.Dispose();', code)
            code = code.replace('__FUNCTION__', '"' + name + '"')
            code = code.replace('"WaveUtil.takeWaveList false"', '"WaveUtil::takeWaveList false"')
            methods.append('public bool ' + name + '(){' + code.replace('WaveUtil.takeWaveList(', 'ReturnWaves(') + '}')
            workers.append('public class ' + worker + ':ReanalysisWorker {public ' + worker +
                           '(MarketContext context,CArrayObj input):base(input){}}')
        source = self.wave_fixture() + r'''
public class Logger {
 public int starts,ends;public bool success;public List<string> errors=new List<string>();
 public void error(string method,string message){errors.Add(message);}
}
public class LogUtil {
 public static void printMethodStart(Logger logger,string method){logger.starts++;}
 public static void printMethodEnd(Logger logger,string method,bool success){logger.ends++;logger.success=success;}
}
public class ReanalysisWorker:Resource {
 public static int mode;public CArrayObj waveList=new CArrayObj();
 public ReanalysisWorker(CArrayObj input){
  WaveUtil.copyWaveList(input,waveList);
  Check(!input.items.Intersect(waveList.items).Any(),"work waves independent from original");
 }
 public bool analyze(){
  if(mode!=0){
   foreach(Wave wave in waveList.items){
    wave.isConfirmed=!wave.isConfirmed;wave.trendLabel="changed";
    ((ZigZagPoint)wave.zigZagPointList.At(0)).rate=123.5;
    ((ZigZagPoint)wave.orgZigZagPointList.At(0)).elliotLabel="updated";
    wave.previousLastElliotLabel="temporary";wave.parentElliot=this;
    wave.recountZigZagPointList.Add(new ZigZagPoint());
   }
  }
  return mode!=2;
 }
 public bool wasReanalysisPerformed(){return mode!=0;}
 public override void Dispose(){
  Check(waveList.FreeMode(),"worker owns remaining waves on every exit");
  waveList.Clear();base.Dispose();
 }
}
''' + '\n'.join(workers) + r'''
public partial class Fixture {
 Logger logger=new Logger();MarketContext marketContext=new MarketContext();
 CArrayObj waveList=Make();bool reanalysisPerformed=true,copy;int returns;
 bool ReturnWaves(CArrayObj result,CArrayObj target){
  returns++;
  if(copy){WaveUtil.copyWaveList(result,target);return true;}
  return WaveUtil.takeWaveList(result,target);
 }
''' + '\n'.join(methods) + r'''
 string Reanalyze(string name,bool legacy,int mode){
  copy=legacy;ReanalysisWorker.mode=mode;waveList.failAddArray=mode==3;
  var originals=waveList.items.ToArray();string before=String.Join(";",waveList.items.Select(Values));
  DrawWorkload.calls=DrawWorkload.points=0;
  bool success=(bool)GetType().GetMethod(name).Invoke(this,null);
  Check(success==(mode<2) && reanalysisPerformed==(mode!=0),"result and performed flag "+name);
  Check(logger.starts==1 && logger.ends==1 && logger.success==success,"paired method logging");
  Check(logger.errors.Count==Convert.ToInt32(!success),"failure logged once");
  Check(returns==Convert.ToInt32(mode!=2),"no handoff after analysis failure");
  string values="";
  if(success){
   Parents(waveList);
   Check(originals.All(wave=>wave.disposed),"old destination released");
   values=String.Join(";",waveList.items.Select(Values));
   Check(DrawWorkload.calls==(legacy?12:6) && DrawWorkload.points==(legacy?48:24),
      "output transfer removes one full wave/point copy; work copy retained");
  }else if(mode==2){
   Check(waveList.items.SequenceEqual(originals) && String.Join(";",waveList.items.Select(Values))==before,
      "analysis failure leaves original result unchanged");
  }else{
   Check(waveList.Total()==0 && originals.All(wave=>wave.disposed),"failed append has no partial result");
   Check(logger.errors[0]=="WaveUtil::takeWaveList false","handoff failure distinguished");
  }
  waveList.Clear();Check(Resource.created==Resource.deleted,"single ownership after worker and destination cleanup");
  return values;
 }
 public static string Reanalysis(){
  foreach(string name in new[]{"reanalyzeSameTrend","reanalyzeThreeWaveContinuation","reanalyzeNarrowWaveLeft","reanalyzeNarrowWaveRight"}){
   foreach(int mode in new[]{0,1}){
    string copied=new Fixture().Reanalyze(name,true,mode);
    Check(copied==new Fixture().Reanalyze(name,false,mode),"unchanged/changed result equals legacy copy "+name);
   }
   new Fixture().Reanalyze(name,false,2);new Fixture().Reanalyze(name,false,3);
  }
  return "PASS reanalysis";
 }
}'''
        self.assertIn('PASS reanalysis', run_csharp(source, '[Fixture]::Reanalysis()'))

    def test_recount_and_subwave_handoffs_match_copies_and_propagate_failures(self):
        owner = 'ElliotWithHigherAll'
        higher = (ELLIOT / 'Analysis' / (owner + '.mqh')).read_text(encoding='utf-8-sig')
        self.assertIsNotNone(re.search(r'\bbool\s+setSubwaves\(\)', higher), 'setSubwaves must return success')

        def handoff(name, worker):
            text = analysis_body(owner, name)
            self.assertEqual(2, text.count('WaveUtil.takeWaveList('))
            self.assertNotIn('WaveUtil.copyWaveList(', text)
            # Dispose the worker's owned list on every exit, just like a local MQL object.
            text = re.sub(worker + r' (\w+)\(([^;]*)\);',
                          r'using(var \1=new ' + worker + r'(\2)){', text)
            text = text.replace('WaveUtil.takeWaveList(this.waveList,', 'StartWaves(this.waveList,')
            return text.replace('WaveUtil.takeWaveList(', 'ReturnWaves(') + '}'

        source = self.wave_fixture() + r'''
public class Constant { public const int DELETE_FLG=-1; }
public class StringUtil { public static string toRoman(int index){return new[]{"","i","ii","iii"}[index];} }
public class ElliotWithHigherUtil {
 public static int getBars(object logger,object higher,MarketContext context){return 4;}
}
public class Worker:Api,IDisposable {
 public CArrayObj waveList=new CArrayObj();
 protected void setMarketContext(MarketContext context){}
 protected void initializeWaves(MarketContext fromMarketContext,CArrayObj fromWaveList,string fromMethodName){
'''+analysis_body('ElliotWaveAnalysisBase','initializeWaves')+r'''}
 public void Dispose(){Check(waveList.FreeMode(),"worker ownership restored");waveList.Clear();}
}
public class ElliotRecount:Worker {
 public ElliotRecount(MarketContext context){}
 public static bool exclude;
 public ElliotRecount(MarketContext fromMarketContext,CArrayObj fromWaveList){
'''+analysis_body('ElliotRecount','initialize')+r'''}
 public bool recount(){
'''+analysis_body('ElliotRecount','recount')+r'''}
 // Control the deletion flag only. Keep the production exclusion and restoration loops.
 void recount(Wave wave){
  if(exclude && wave.index==0){
   ((ZigZagPoint)wave.zigZagPointList.At(1)).elliotIndex=Constant.DELETE_FLG;
  }
 }
 public static bool isDebugOutputEnabled;
 public bool reuseUnchangedPoints(Wave fromWave){
'''+analysis_body('ElliotRecount','reuseUnchangedPoints')+r'''}
 bool deleteZigZagPoint(Wave wave){
'''+analysis_body('ElliotRecount','deleteZigZagPoint')+r'''}
}
public class ElliotSubwaves:Worker {
 public ElliotSubwaves(MarketContext context){}
 public static bool legacy;
 public ElliotSubwaves(MarketContext fromMarketContext,CArrayObj fromWaveList){
'''+analysis_body('ElliotSubwaves','initialize')+r'''}
 public void setSubwaves(){
'''+analysis_body('ElliotSubwaves','setSubwaves').replace('if (!ZigZagPointUtil.take', 'if (legacy || !ZigZagPointUtil.take')+r'''}
 void setRecount(Wave wave){
'''+analysis_body('ElliotSubwaves','setRecount')+r'''}
 void setSubwaves(Wave wave){
'''+analysis_body('ElliotSubwaves','setSubwaves',1)+r'''}
 void setSubwaves(Wave wave,int endIndex,int countNon){
'''+analysis_body('ElliotSubwaves','setSubwaves',2)+r'''}
}
public partial class Fixture {
 object logger=new object();MarketContext marketContext=new MarketContext();
 bool needsReanalyzeWave0=false,isReanalyze=true,copy;
 int failAt,returns,analyses;
 CArrayObj waveList=Make();
 string recounted;
 bool setZigZagPointList(int bars){return true;}
 bool correctZigZagPoint(object higher){return true;}
 bool analyzeWithHigher(object higher){return true;}
 bool analyzeElliotWave0(){throw new Exception("unexpected reanalysis");}
 bool analyze(object elliotHigher){
'''+analysis_body(owner,'analyze')+r'''}
 bool recount(){
'''+handoff('recount','ElliotRecount')+r'''}
 bool setSubwaves(){
'''+handoff('setSubwaves','ElliotSubwaves')+r'''}
 bool StartWaves(CArrayObj source,CArrayObj target){
  ElliotSubwaves.legacy=copy;
  if(copy){WaveUtil.copyWaveList(source,target);return true;}
  return WaveUtil.takeWaveList(source,target);
 }
 bool ReturnWaves(CArrayObj result,CArrayObj target){
  returns++;
  Check(target==waveList && result.Total()==3 && target.Total()==(copy?3:0),"result and destination");
  Check(!target.items.Intersect(result.items).Any(),"independent work waves");
  if(copy){WaveUtil.copyWaveList(result,target);return true;}
  target.failAddArray=returns==failAt;
  bool ok=WaveUtil.takeWaveList(result,target);
  if(ok){
   Check(result.Total()==0,"transferred producer empty");
  }else{
   Check(result.Total()==3 && target.Total()==0,"failed producer keeps sole ownership");
  }
  return ok;
 }
 void analyzeWave(){
  analyses++;Parents(waveList);
  int remaining=waveList.items.Cast<Wave>().Sum(wave=>wave.zigZagPointList.Total());
  Check(remaining==12-Convert.ToInt32(ElliotRecount.exclude),"recounted point total");
  recounted=String.Join(";",waveList.items.Select(Values));
  foreach(Wave wave in waveList.items){
   int index=0;
   foreach(ZigZagPoint point in wave.zigZagPointList.items){
    point.elliotIndex=index++;point.elliotLabel=point.elliotIndex.ToString();
   }
  }
 }
 string RunStages(bool legacy,int failure){
  copy=legacy;failAt=failure;
  foreach(Wave wave in waveList.items){
   wave.orgZigZagPointList.Clear();wave.recountZigZagPointList.Clear();wave.setParentWave(wave);
  }
  DrawWorkload.calls=DrawWorkload.points=0;
  bool success=analyze(null);
  string values="";
  if(failure>0){
   Check(!success && returns==failure && analyses==failure-1,"stop analysis on failed handoff "+failure);
  }else{
   Check(success && returns==2 && analyses==1,"both analysis stages");
   Parents(waveList);
   foreach(Wave wave in waveList.items){
    Check(wave.zigZagPointList.Total()==4 && wave.orgZigZagPointList.Total()==4,"restore four original points");
   }
   if(ElliotRecount.exclude){
    var restored=(Wave)waveList.At(0);
    Check(((ZigZagPoint)restored.zigZagPointList.At(1)).subElliotLabel=="i"
     && ((ZigZagPoint)restored.zigZagPointList.At(2)).subElliotLabel=="ii","restored subwave labels");
   }
   values=recounted+"/"+String.Join(";",waveList.items.Select(Values));
  }
  waveList.Clear();Check(Resource.created==Resource.deleted,"each stage releases all resources once");
  return values;
 }
 public static string Stages(){
  var worker=new ElliotRecount(new MarketContext());var w=new Wave();var p=Point(1);var q=Point(2);
  p.parentWave=w;p.Prev(q);p.Next(q);w.zigZagPointList.Add(p);w.zigZagPointList.Add(q);
  w.zigZagPointList.FreeMode(false);Check(!worker.reuseUnchangedPoints(w),"borrowed points");w.zigZagPointList.FreeMode(true);
  q.elliotIndex=Constant.DELETE_FLG;Check(!worker.reuseUnchangedPoints(w) && p.parentWave==w,"fallback leaves links intact");
  q.elliotIndex=2;int before=Resource.created;
  Check(worker.reuseUnchangedPoints(w) && Resource.created==before && w.zigZagPointList.At(0)==p
    && p.parentWave==null && p.prev==null && p.next==null,"reuse owned points and reset clone links");
  w.Dispose();worker.Dispose();
  foreach(bool exclude in new[]{false,true}){
   ElliotRecount.exclude=exclude;
   ElliotRecount.isDebugOutputEnabled=true;
   string copied=new Fixture().RunStages(true,0);
   ElliotRecount.isDebugOutputEnabled=false;
   int removed=Convert.ToInt32(exclude);
   Check(DrawWorkload.calls==33 && DrawWorkload.points==120-3*removed,"legacy deep copies");
   Check(copied==new Fixture().RunStages(false,0),"all intermediate and final fields equal");
   Check(DrawWorkload.calls==6 && DrawWorkload.points==24,"only snapshots with independent lifetimes retained");
   new Fixture().RunStages(false,1);new Fixture().RunStages(false,2);
  }
  return "PASS stages";
 }
}'''
        self.assertIn('PASS stages', run_csharp(source, '[Fixture]::Stages()'))

    def test_latest_wave_work_list_matches_legacy_copy(self):
        for name in ('analyzeElliotWave0', 'addWave0'):
            target = analysis_body('ElliotWithHigherAll', name)
            self.assertIn('!WaveUtil.takeWaveList(this.waveList, workWaveList)', target)
            self.assertNotIn('copyWaveList(', target)
            self.assertNotIn('this.waveList.Clear()', target)
            if name == 'analyzeElliotWave0':
                self.assertIn('!ZigZagPointUtil.takeZigZagPointList(wave0.zigZagPointList, fromZigZagPointList)', target)
                self.assertNotIn('copyZigZagPointList(', target)
        source = self.wave_fixture() + r'''
public partial class Fixture {
 static string Latest(bool copy){
  var waves=Make();var work=new CArrayObj();var points=new CArrayObj();
  DrawWorkload.calls=DrawWorkload.points=0;
  if(copy){WaveUtil.copyWaveList(waves,work);waves.Clear();}
  else Check(WaveUtil.takeWaveList(waves,work),"move waves");
  Parents(work);
  var latest=(Wave)work.At(0);
  if(copy)ZigZagPointUtil.copyZigZagPointList(latest.zigZagPointList,points);
  else Check(ZigZagPointUtil.takeZigZagPointList(latest.zigZagPointList,points),"move points");
  Check(waves.Total()==0 && points.Total()==4,"work set");
  foreach(ZigZagPoint point in points.items)Check(point.parentWave==null,"detached");
  ((ZigZagPoint)points.At(3)).rate=123.5;
  work.items.RemoveAt(0);latest.Dispose();
  Check(waves.AddArray(work),"restore history");work.FreeMode(false);work.Clear();
  Parents(waves);
  string snapshot=String.Join(";",waves.items.Select(Values))+"/"+String.Join(",",points.items.Select(Values));
  points.Clear();waves.Clear();Check(Resource.created==Resource.deleted,"single owner");
  return snapshot;
 }
 public static string CompareLatest(){
  string original=Latest(true);
  Check(DrawWorkload.calls==7 && DrawWorkload.points==28,"legacy work copies");
  Check(original==Latest(false) && DrawWorkload.calls==0,"same content without copies");
  return "PASS latest";
 }
}'''
        self.assertIn('PASS latest', run_csharp(source, '[Fixture]::CompareLatest()'))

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
            worker = (ELLIOT / 'Analysis' / name).read_text(encoding='utf-8-sig')
            self.assertIn(': public ElliotWaveAnalysisBase', worker)
            self.assertIn('this.initializeWaves(fromMarketContext, fromWaveList, __FUNCTION__);', worker)
        shared = body('Analysis/ElliotWaveAnalysisBase.mqh', 'initializeWaves')
        self.assertEqual(shared.count('WaveUtil.copyWaveList(fromWaveList, this.waveList);'), 1)


if __name__ == '__main__':
    unittest.main()
