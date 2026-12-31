"""Exercise combined parent labels through production formatting and point drawing."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import API, live_fixture, panel_data_fixture, table_fixture
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp
from Timing.test_wave_draw_timing import label_fixture


def adapt(body):
    body = body.replace("::", ".").replace("NULL", "null")
    body = re.sub(r"\b(Wave|ZigZagPoint)\s*\*", r"\1 ", body)
    body = body.replace("ElliotTableRowData row;", "ElliotTableRowData row=new ElliotTableRowData();")
    return body


def wave_options_fixture(source):
    fields = re.search(r"struct ElliotWaveDrawOptions\s*\{([^}]+)\}", source)[1]
    fields = re.sub(r"^    (int|double|bool|string) ", r"    public \1 ", fields, flags=re.M)
    return "class ElliotWaveDrawOptions {" + fields + "}\n"


def renderer_fixture():
    source = (ROOT / "Include/Mstng/Draw/Wave/Label/ElliotWaveLabelRenderer.mqh").read_text(encoding="utf-8-sig")
    methods = extracted_methods(source, ("draw", "removeUncached")).replace("DrawWaveObjectCache *", "DrawWaveObjectCache ")
    return "public class ElliotWaveLabelRenderer : MqlApi {\n" + methods + "\n}\n"


def viewport_fixture():
    source = (ROOT / "Include/Mstng/Draw/Wave/Label/ElliotWaveLabelViewport.mqh").read_text(encoding="utf-8-sig")
    body = source[source.index("struct ElliotWaveLabelAnchor"):source.rindex("};") + 2]
    body = adapt(body).replace("DrawWaveObjectCache *", "DrawWaveObjectCache ").replace("WaveDrawTiming *", "WaveDrawTiming ")
    body = body.replace("DrawWorkload.recordWaveTimeSkip();", "timeSkips++;").replace("public:", "public int timeSkips;")
    body = body.replace("struct ElliotWaveLabelAnchor", "public class ElliotWaveLabelAnchor")
    body = body.replace("datetime time;", "public datetime time;").replace("int positionX;", "public int positionX;")
    body = body.replace("int pointX;", "public int pointX;").replace("bool positioned;", "public bool positioned;")
    body = body.replace("TextGetSize(fromText, textWidth, textHeight)", "Fixture.Measure(out textWidth, out textHeight)")
    body = body.replace("class ElliotWaveLabelViewport {", "class ElliotWaveLabelViewport : MqlApi {")
    body = body.replace("&from", "from").replace("fromAnchor.pointX, pointY)", "out fromAnchor.pointX, out pointY)")
    body = body.replace("public:", "").replace("private:", "").replace("const ", "").replace("datetime ", "long ")
    return re.sub(r"^    (?=(?:void|int|bool) \w+\()", "    public ", body, flags=re.M)


def text_cache_fixture():
    source = (ROOT / "Include/Mstng/Draw/Wave/Label/ElliotWaveLabelTextCache.mqh").read_text(encoding="utf-8-sig")
    limit = re.search(r"const int elliotLabelTextCapacity = (\d+);", source)[1]
    source = source.replace("elliotLabelTextCapacity", limit)
    body = adapt(source[source.index("struct ElliotWaveLabelText"):source.rindex("};") + 2])
    body = body.replace("struct ElliotWaveLabelText", "public struct ElliotWaveLabelText")
    body = body.replace("class ElliotWaveLabelTextCache {", "public class ElliotWaveLabelTextCache : MqlApi {")
    body = body.replace("public:", "").replace("private:", "").replace("const ", "")
    body = body.replace("datetime ", "long ")
    body = body.replace("ElliotWaveLabelText entries[];", "ElliotWaveLabelText[] entries=new ElliotWaveLabelText[0];")
    body = body.replace("ArrayResize(this.entries,", "ArrayResize(ref this.entries,")
    body = body.replace("ArrayFree(this.entries)", "ArrayFree(ref this.entries)")
    return re.sub(r"^    (?=(?:string |bool |double |int |long |static |void |ElliotWaveLabelTextCache\())",
                  "    public ", body, flags=re.M)


class ElliotParentChartTests(unittest.TestCase):
    def test_wave_writer_changes_only_target_properties(self):
        writer = (ROOT / 'Include/Mstng/Draw/Wave/DrawWaveObjectWriter.mqh').read_text(encoding='utf-8-sig')
        routines = ''
        for name in ('update', 'updateCoordinates', 'updateTextProperties', 'updateLineProperties', 'updateExpansionProperties'):
            code = re.search(r'^    static bool ' + name + r'\(.*?^    }', writer, re.M | re.S)[0]
            routines += adapt(code).replace('const ', '').replace('&from', 'from') + '\n'
        source = r'''
using System;
public class Fixture {
 const int OBJ_TEXT=1,OBJ_TREND=2,OBJ_EXPANSION=3,OBJPROP_TOOLTIP=4,OBJPROP_COLOR=5,OBJPROP_FONTSIZE=6,
  OBJPROP_TEXT=7,OBJPROP_FONT=8,OBJPROP_WIDTH=9,OBJPROP_STYLE=10,OBJPROP_LEVELCOLOR=11,OBJPROP_LEVELWIDTH=12,OBJPROP_LEVELSTYLE=13;
 struct DrawWaveObjectValue {
  public string name,tooltip,text,font;
  public int type,timeFrom,timeTo,timeThird,priceFrom,priceTo,priceThird,style,size,drawColor;
 }
 static string calls="";
 static int fail;
 static class DrawSyncTiming {public static bool command(bool ok){return ok;}}
 static bool ObjectMove(int id,string name,int point,int time,int price){calls+="m"+point;return true;}
 static bool ObjectSetInteger(int id,string name,int prop,params int[] args){calls+="i"+prop;return prop!=fail;}
 static bool ObjectSetString(int id,string name,int prop,string value){calls+="s"+prop;return true;}
''' + routines + r'''
 public static string Run(){
  var prev=new DrawWaveObjectValue{type=OBJ_TEXT,tooltip="tip",name="x",text="a",font="f",timeFrom=1,priceFrom=2,
   timeTo=3,priceTo=4,timeThird=5,priceThird=6,style=1,size=1,drawColor=1};
  var next=prev;next.tooltip="";next.text="b";next.priceTo++;
  if(!update(prev,prev,false)||calls!=""||!update(prev,next,false)||calls!="s4s7")throw new Exception("text "+calls);
  calls="";prev.type=OBJ_TREND;next=prev;next.size++;next.priceTo++;next.timeThird++;
  if(!update(prev,next,false)||calls!="m1i9")throw new Exception("line "+calls);
  calls="";prev.type=OBJ_EXPANSION;next=prev;next.drawColor++;next.priceThird++;
  if(!update(prev,next,false)||calls!="m2i5i11i11i11i11i11")throw new Exception("FE "+calls);
  calls="";fail=OBJPROP_LEVELWIDTH;
  if(update(prev,next,true)||calls!="i5i9i10i11i12")throw new Exception("failure "+calls);
  return "OK";
 }
}'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_removed_wave_block_preserves_order_and_retries_failed_deletions(self):
        cache = (ROOT / 'Include/Mstng/Draw/Wave/DrawWaveObjectCache.mqh').read_text(encoding='utf-8-sig')
        body = adapt(method(cache, 'apply')).replace('ArrayResize(this.applied,', 'Resize(ref this.applied,')
        body = body.replace('ArrayRemove(this.applied,', 'Remove(ref this.applied,')
        body = body.replace('DrawWaveObjectDiff diff;', 'var diff=new DrawWaveObjectDiff();')
        reuse = method(cache, 'reuseLines').replace('ArrayResize(this.requested, size, 128)', 'Resize(ref this.requested, size)')
        modes = re.search(r'enum WaveObjectCheckMode \{[^}]+\}', cache)[0]
        body = re.sub(r'\bwaveCheck\w+', r'WaveObjectCheckMode.\g<0>', body)
        fields = re.search(r'struct DrawWaveObjectDiff \{(.*?)\};', cache, re.S)[1]
        fields = re.sub(r'^    (int|bool) ', r'    public \1 ', fields, flags=re.M)
        source = r'''
using System;
using System.Linq;
public class Fixture {
 ''' + modes + r'''
 class DrawWaveObjectDiff {''' + fields + r'''}
 struct Item {public string name,sourceName;public int type,slot;public bool valid,history,reusedInPlace,missing;}
 // 差分計画に与える仮想名はこのテストで直接指定する。
 class Slots {public void assign(Item[] requested,Item[] applied,int index){}}
 Slots slots=new Slots();
 Item[] applied,requested;
 void setRequest(int fromIndex,Item fromValue,bool fromReusedInPlace){''' + method(cache,'setRequest') + r'''}
 bool reuseLines(int fromStart){''' + reuse + r'''}
 bool requestFailed=false;
 static string deleted,created,updated,fail;
 class Audit {
  public int limit=100;public bool invalidated;
  public bool recordRestore(bool created){return created;}
  public void invalidateQuiet(){invalidated=true;}
  public int audit(Item[] data,int count){return Math.Min(limit,count);}
 }
 Audit checks=new Audit();
 static class DrawSyncTiming {
  public static bool command(bool ok){return ok;}
  public static int findObject(int chart,string name){return name==fail?0:-1;}
 }
 static class DrawWaveObjectWriter {
  public static bool create(Item next){created+=next.name;return true;}
  public static bool update(Item old,Item next,bool forced){
   if(old.name!=next.name || old.type!=next.type || !old.valid)throw new Exception("invalid reuse");
   updated+=next.name;return true;
  }
 }
 static bool ObjectDelete(int chart,string name){if(name==fail)return false;deleted+=name;return true;}
 static int ArraySize(Item[] data){return data.Length;}
 static int Resize(ref Item[] data,int n){Array.Resize(ref data,n);return data.Length;}
 static bool Remove(ref Item[] data,int start,int n){data=data.Take(start).Concat(data.Skip(start+n)).ToArray();return true;}
 const int OBJ_TREND=2,waveSuffixReuse=1,waveInvalidated=2,waveStructure=3,waveAppend=4,waveAuditRepair=5;
 const int waveEventRestored=6,waveEventRestoreFailed=7;
 static class DrawWorkload {public static void recordCheck(int value){}}
 bool alignLayer(int fromIndex,int fromOldCount){''' + adapt(method(cache, 'alignLayer')).replace('DrawWaveObjectValue ', 'Item ').replace('MathMin(', 'Math.Min(') + r'''}
 void planDiff(int fromOldCount,int fromCount,DrawWaveObjectDiff fromDiff){''' + adapt(method(cache, 'planDiff')) + r'''}
 void prepareAudit(DrawWaveObjectDiff fromDiff){''' + adapt(method(cache, 'prepareAudit')) + r'''}
 bool writeObjects(int fromCount,int fromRetainedCount,bool fromStableSlots){''' + adapt(method(cache, 'writeObjects')) + r'''}
 bool matchesSuffix(int fromStart,int fromCount,int fromRemoved){''' + adapt(method(cache, 'matchesSuffix')) + r'''}
 bool deleteRange(int fromStart,int fromEnd){''' + adapt(method(cache, 'deleteRange')) + r'''}
 bool apply(WaveObjectCheckMode fromCheck=WaveObjectCheckMode.waveCheckDeferred){''' + body + r'''}
 static Item[] Items(string names){return names.Select(c=>new Item{name=c.ToString(),sourceName=c.ToString(),slot=0,valid=true,type=1}).ToArray();}
 static Fixture Case(string before,string after){
  deleted=created=updated=fail="";
  return new Fixture{applied=Items(before),requested=Items(after)};
 }
 static void Check(bool ok,string label){if(!ok)throw new Exception(label+" "+deleted+"/"+created+"/"+updated);}
 public static string Run(){
  var x=Case("AB","AB");x.requested[1].history=true;
 var diff=new DrawWaveObjectDiff();x.planDiff(2,2,diff);
 Check(!x.checks.invalidated && !x.applied[1].history && diff.firstHistoryChange==1,"pure plan");
 x.prepareAudit(diff);Check(x.checks.invalidated && x.applied[1].history,"audit sees new role");
 x=Case("AB","AB");x.requested[0].sourceName="other";x.planDiff(2,2,diff);
 Check(!diff.structureChanged && !x.checks.invalidated && diff.sourceChanged,"logical change");
 x.prepareAudit(diff);Check(x.checks.invalidated,"source invalidates quiet check");
 x=Case("ABHLF","A");
  Check(x.reuseLines(2) && x.apply() && deleted=="B" && created=="" && updated=="AHLF","label removed, tail retained");
  x=Case("AHLF","ABC");
  Check(x.reuseLines(1) && x.apply() && created=="BCHLF","labels added before tail");
  x=Case("ABHLF","XY");x.applied[3].valid=false;
  Check(!x.reuseLines(2) && x.requested.Length==2,"invalid tail does not append partially");
  Check(!x.reuseLines(-1) && !x.reuseLines(6),"tail bounds");
  x=Case("AB","A");Check(x.reuseLines(2) && x.apply() && deleted=="B","empty tail");
  x=Case("ABCDE","ADE");
  Check(x.apply() && deleted=="CB" && created=="" && updated=="ADE","middle removal");
  x=Case("ABCDE","ADE");x.checks.limit=2;
  Check(x.apply() && deleted=="CBE" && created=="E","audit after removal");
  x=Case("ABCD","ACD");x.requested[1].type=2;
  Check(x.apply() && created=="CD" && deleted=="DCB","changed type");
  x=Case("AC","ABC");Check(x.apply() && created=="BC" && deleted=="C","ordered insertion");
  x=Case("ABCD","ADC");Check(x.apply() && created=="DC","reorder");
  x=Case("ABCD","ACD");x.applied[2].valid=false;
  Check(x.apply() && created=="CD","missing suffix");
  x=Case("ABCDE","ADE");fail="B";
  Check(!x.apply() && x.checks.invalidated && !x.applied[2].valid && x.applied.Length==5,"delete failure");
  fail="";Check(x.apply() && x.applied.Length==3 && updated=="ADE","retry");
  return "OK";
 }
}'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_reuse_only_complete_unchanged_frames(self):
        folder = ROOT / "Include/Mstng/Draw"
        owner = (folder / "Draw.mqh").read_text(encoding="utf-8-sig")
        caches = (folder / "Wave/Label/ElliotWaveLabelCaches.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.labelCaches.prepare(", method(owner, "prepareWaveLabels"))
        self.assertIn("this.labelFrames.begin(this.labelPositions.getFrameView())", method(caches, "prepare"))
        self.assertIn("this.labelCaches.invalidateFrames()", method(owner, "drawWaveObjects"))
        self.assertIn("this.labelCaches.clear()", method(owner, "clearLabelPositions"))
        self.assertIn("this.invalidateFrames()", method(caches, "clear"))
        self.assertIn("this.labelFrames.clear()", method(caches, "invalidateFrames"))
        source = (folder / "Wave/Label/ElliotWaveLabelFrameCache.mqh").read_text(encoding="utf-8-sig")
        text_source = (folder / "Wave/Label/ElliotWaveLabelTextCache.mqh").read_text(encoding="utf-8-sig")
        stats = (folder.parent / "Common/DrawSyncStatistics.mqh").read_text(encoding="utf-8-sig")
        names = re.search(r"enum WaveReuseResult\s*\{([^}]+)\}", stats)[1].split(",")
        for value, name in enumerate(names):
            source = source.replace(name.strip(), str(value))
        for name in ("elliotWaveLaneCount", "elliotLabelTextCapacity"):
            source = source.replace(name, re.search("const int " + name + r" = (\d+);", source + text_source)[1])
        source = source.replace("ElliotLabelPositionCache *", "Positions ").replace("ElliotWaveLabelFrameCache *", "ElliotWaveLabelFrameCache ")
        source = source.replace("DrawSyncTiming::", "Fixture.DrawSyncTiming.")
        cache = adapt(source[source.index("struct ElliotWaveLabelLayout"):source.rindex("};") + 2])
        cache = cache.replace(") const {", ") {").replace("color ", "int ").replace("uint ", "int ")
        cache = cache.replace("ElliotWaveLabelLayout &", "ElliotWaveLabelLayout ")
        cache = cache.replace("ElliotWaveLabelLayout layout;", "public ElliotWaveLabelLayout layout;")
        cache = cache.replace("public:", "").replace("private:", "").replace("const ", "")
        cache = cache.replace("datetime ", "long ").replace("Period()", "Fixture.Period()")
        cache = cache.replace("class ElliotWaveLabelFrameCache {", "class ElliotWaveLabelFrameCache : MqlApi {")
        cache = re.sub(r"(Elliot|ElliotLabelFrameState|ElliotWaveLabelTextCache|DrawWaveObjectCache) [*&]", r"\1 ", cache)
        cache = cache.replace("ElliotLabelWaveState wave;", "public ElliotLabelWaveState wave;")
        cache = cache.replace("ElliotLabelFrameState frames[];", "ElliotLabelFrameState[] frames=new ElliotLabelFrameState[0];")
        cache = re.sub(r"Array(Free|Resize)\(this.frames", r"Array\1(ref this.frames", cache)
        cache = re.sub(r"^    (?=(?:string |int |long |ulong |void |bool |double |ElliotWaveLabelFrameCache\())",
                       "    public ", cache, flags=re.M)
        source = (folder / "Wave/DrawElliot.mqh").read_text(encoding="utf-8-sig")
        frame = adapt(method(source, "setElliot"))
        frame = frame.replace("CArrayObj *waveList = &(elliot.waveList);", "var waveList=elliot.waveList;")
        frame = frame.replace("DrawChartTextContext drawContext;", "var drawContext=new DrawChartTextContext();")
        frame = frame.replace("ElliotWaveFrameCapture capture;", "var capture=new ElliotWaveFrameCapture();")
        frame = frame.replace("downLevel, capture.layout);", "downLevel, out capture.layout);")
        frame = frame.replace("ElliotWaveDrawOptions options;", "var options=new ElliotWaveDrawOptions();")
        track = adapt(method(source, "canTrackFrame"))
        layout = adapt(method(source, "getFrameLayout"))
        self.assertNotIn("StringFormat", layout)
        program = "using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
        program += API + text_cache_fixture() + cache + r'''
class StringUtil {public static bool isEmpty(string value){return String.IsNullOrEmpty(value);}}
public class MarketContext {
 public int timeFrame=1,digits=3;public string symbolName="USDJPY",timeFrameLabel="M1";
 public double getPoint(){return 0.001;}
}
public class ZigZagPoint {
 public MarketContext marketContext=new MarketContext();public Wave parentWave;
 public bool isPeak,isAddedPoint;public long barTime;public int elliotIndex,orgElliotIndex;
 public double rate,pipsDiff,fibonacciPercent,fibonacciExpansionPercent;
 public string elliotLabel="3",subElliotLabel="i",orgElliotLabel="";
 public string getTextSimple(){return elliotLabel;}public string getTextFibonacci(){return "";}
 public string getTextRate(){return rate.ToString();}public string getTextPipsDiff(){return "";}
}
public class Elements<T>:List<T> {public int Total(){return Count;}public T At(int i){return this[i];}}
public class Wave {
 public MarketContext marketContext=new MarketContext();public int index;public bool isConfirmed=true;
 public string trendLabel="▲";public Elements<ZigZagPoint> zigZagPointList=new Elements<ZigZagPoint>();
}
class Elliot {
 public MarketContext marketContext=new MarketContext();public Elements<Wave> waveList=new Elements<Wave>();
 public Elliot(int period){
  marketContext.timeFrame=period;
  var wave=new Wave{marketContext=marketContext};waveList.Add(wave);
  for(int i=0;i<4;i++)wave.zigZagPointList.Add(new ZigZagPoint{rate=i+100,barTime=i*300+300,elliotIndex=i,marketContext=marketContext});
 }
}
class DrawWaveObjectCache {
 public int count;
 public bool history;
 public int oldRequests;
 public void setHistoryLabels(bool old){history=old;}
 public int requestCount(){return count;}
 public bool reuseTexts(int first,int size,bool allowShift){if(count!=first && !allowShift)return false;if(history)oldRequests+=size;count+=size;return true;}
}
class Positions {
 public bool failed;public bool hasConversionFailure(){return failed;}
 public void beginFrame(){failed=false;}
 public string retained="";
 public void retainFrame(int period){retained+=period==15?"H":period==1?"L":"?";}
}
class DrawChartTextContext {public Positions labelPositions;public int labelTimeFrame;}
class Logger {public bool isDebugOutputEnabled(){return false;}public void debug(string name,string value){}}
class LogUtil {
 public static void printMethodStart(Logger logger,string name){}
 public static void printMethodEnd(Logger logger,string name,bool value){}
}
class Properties {
 public string elliotFontFace="MS Gothic";
 public int elliotFontSize=12,fontPixelHeight=16,elliotPixelDistance=2,elliotUpColor=1,elliotDownColor=2,
  elliotMikakuteiUpColor=3,elliotMikakuteiDownColor=4;
}
public class Fixture {
 Logger logger=new Logger();const string __FUNCTION__="setElliot";
 public static class DrawSyncTiming {
  public static int checks,hits;
  public static void recordWaveReuse(int miss){}
  public static void recordFrame(bool reused){checks++;if(reused)hits++;}
 }
 ulong historyDeadline,clock;
 bool historyDeferred;
 ulong GetMicrosecondCount(){return clock;}
 bool labelsComplete;Properties drawProperties=new Properties();Positions labelPositions=new Positions();
 ElliotWaveLabelFrameCache labelFrames=new ElliotWaveLabelFrameCache();
 ElliotWaveLabelTextCache labelTexts=new ElliotWaveLabelTextCache();DrawWaveObjectCache waveObjectCache=new DrawWaveObjectCache();
 int layoutHigherTimeFrameDisplayCount=2,reservedRightWidth=100,parentDisplayRange=2;
 bool adjustRightBoundary=true,clampVertical=false,parentInfoVisible=true;
 public static int Period(){return 1;}
 static string StringFormat(string fmt,params object[] args){return string.Join("/",args);}
 void getFrameLayout(Elliot fromElliot,string fromName,int fromFontSize,double fromUpLevel,double fromDownLevel,
     out ElliotWaveLabelLayout fromLayout){
''' + layout + r'''
 }
''' + wave_options_fixture(source) + r'''
 bool canTrackFrame(int fromWaveTotal){''' + track + r'''}
 void setElliot(Elliot elliot,string fromName,int fromFontSize,double upLevel,double downLevel,int fromEdgeLane,object fromTiming){
''' + frame + r'''
 }
 string rebuilt="",failFrame="";bool clip;string view="normal";
 void setWave(Wave wave,string name,ElliotWaveDrawOptions options,DrawChartTextContext ctx,object timing){
  int increase=name=="H"?2:0;
  if(options.fontSize!=drawProperties.elliotFontSize+increase || options.upLevel!=increase ||
    options.downLevel!=(name=="H"?3:1.5) || options.edgeLane!=(name=="H"?0:1) || !options.useViewport)
   throw new Exception("frame options");
  options.objectPrefix=name;
  options.isUpper=wave.marketContext.timeFrame>Period();
  options.lastIndex=wave.zigZagPointList.Count-1;
  if(name==failFrame)labelPositions.failed=true;
  rebuilt+=options.objectPrefix;
  for(int i=1;i<=options.lastIndex;i++){
   if(clip && i==1)labelTexts.rememberHidden(wave.zigZagPointList[i],options.isUpper);
   else labelTexts.resolve(wave.zigZagPointList[i],options.isUpper);
   if(!clip || i!=1){waveObjectCache.count++;if(waveObjectCache.history)waveObjectCache.oldRequests++;}
  }
 }
 Elliot higher=new Elliot(15),lower=new Elliot(1);
 void Draw(string expected,bool omitHigher=false){
  labelsComplete=true;DrawSyncTiming.checks=DrawSyncTiming.hits=0;
  labelFrames.begin(view);labelTexts.begin();waveObjectCache.count=0;rebuilt="";labelPositions.retained="";
  if(!omitHigher)setElliot(higher,"H",2,2,3,0,null);
  setElliot(lower,"L",0,0,1.5,1,null);
  if(labelsComplete!=(failFrame==""))throw new Exception("failed frame must force whole-draw retry");
  if(expected!=rebuilt)throw new Exception("expected "+expected+" got "+rebuilt);
  string retained=(!omitHigher && !expected.Contains("H")?"H":"")+(!expected.Contains("L")?"L":"");
  if(DrawSyncTiming.hits!=retained.Length || DrawSyncTiming.checks!=(omitHigher?1:2))throw new Exception("measured frames");
  if(labelPositions.retained!=retained)throw new Exception("only reused frames retain points");
  if(!clip && (waveObjectCache.count!=(omitHigher?3:6) || waveObjectCache.count!=labelTexts.position()))
    throw new Exception("inconsistent request or text count");
 }
 public string Run(){
  if(canTrackFrame(0) || !canTrackFrame(1))throw new Exception("tracking eligibility");
  var saved=labelPositions;labelPositions=null;
  if(canTrackFrame(1))throw new Exception("missing position cache");
  labelPositions=saved;
  ElliotWaveLabelLayout original;getFrameLayout(lower,"L",12,0,1.5,out original);
  var fields=typeof(ElliotWaveLabelLayout).GetFields();
  if(fields.Length!=22)throw new Exception("layout fields");
  foreach(var field in fields){
   object copy=original;object value=field.GetValue(copy);
   if(value is int)field.SetValue(copy,(int)value+1);
   else if(value is bool)field.SetValue(copy,!(bool)value);
   else if(value is string)field.SetValue(copy,(string)value+"x");
   else field.SetValue(copy,(double)value+0.001);
   if(original.matches((ElliotWaveLabelLayout)copy))throw new Exception("layout missed "+field.Name);
  }
  Draw("HL");Draw("");
  var wave=lower.waveList[0];var point=wave.zigZagPointList[3];
  point.rate++;Draw("L");Draw("");
  point.isPeak=true;Draw("L");point.barTime++;Draw("L");point.elliotIndex++;Draw("L");
  wave.isConfirmed=false;Draw("L");wave.zigZagPointList[0].rate++;Draw("L");
  higher.waveList[0].zigZagPointList[1].fibonacciPercent++;Draw("H");Draw("");
  view="scroll";Draw("HL");Draw("");clampVertical=true;Draw("HL");
  parentInfoVisible=false;Draw("HL");drawProperties.elliotFontSize++;Draw("HL");Draw("");
  Draw("L",true);Draw("HL");Draw("");
  view="";Draw("HL");Draw("HL");view="normal";Draw("HL");Draw("");
  // A failed view may have overwritten the previous requests with a different layout of the same size.
  view="";clampVertical=!clampVertical;Draw("HL");
  view="normal";clampVertical=!clampVertical;Draw("HL");Draw("");
  labelFrames.begin(view);labelTexts.begin();waveObjectCache.count=0;rebuilt="";
 higher.waveList[0].zigZagPointList[1].rate++;clip=true;setElliot(higher,"H",2,2,3,0,null);
 clip=false;setElliot(lower,"L",0,0,1.5,1,null);
 if(rebuilt!="H" || waveObjectCache.count!=5)throw new Exception("lower frame replays after shifted upper labels");
 labelFrames.clear();clip=true;Draw("HL");Draw("");
  lower.waveList[0].zigZagPointList[1].rate++;Draw("L");Draw("");
  clip=false;view="revealed";Draw("HL");Draw("");
  failFrame="L";point.rate++;Draw("L");failFrame="";Draw("L");Draw("");
  labelFrames.clear();failFrame="H";Draw("HL");failFrame="";Draw("H");Draw("");
  labelFrames.clear();Draw("HL");Draw("");
  var older=new Elliot(1).waveList[0];older.index=1;lower.waveList.Add(older);
  for(int n=0;n<3;n++){
   labelFrames.begin(view);labelTexts.begin();waveObjectCache.count=0;rebuilt="";
   waveObjectCache.oldRequests=0;
   if(n==1)point.rate++;
   if(n==2)older.zigZagPointList[1].rate++;
   setElliot(lower,"L",0,0,1.5,1,null);
   if(waveObjectCache.history || waveObjectCache.oldRequests!=3)
    throw new Exception("only older wave labels use history checks and price labels stay current");
   if(rebuilt!=(n==0?"LL":"L") || waveObjectCache.count!=6 || labelTexts.position()!=6)
    throw new Exception("independent wave reuse");
  }
  historyDeadline=35000;clock=35000;
  for(int n=0;n<3;n++){
   labelFrames.begin(view);labelTexts.begin();waveObjectCache.count=0;rebuilt="";
   if(n==1){point.rate++;older.zigZagPointList[1].rate++;}
   if(n==2){historyDeadline=0;historyDeferred=false;labelFrames.clear();}
   setElliot(lower,"L",0,0,1.5,1,null);
   if(historyDeferred!=(n==1) || waveObjectCache.history || rebuilt!=new string('L',n))
    throw new Exception("reuse, yield only history, then complete the entire frame");
  }
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_cached_text_matches_point_formatting(self):
        point = (ROOT / "Include/Mstng/Elliot/ZigZag/ZigZagPoint.mqh").read_text(encoding="utf-8-sig")
        methods = "".join("public string " + name + "(){" + adapt(method(point, name)) + "}\n"
                          for name in ("getTextFibonacci", "getTextPipsDiff", "getTextRate",
                                       "getTextSimple", "getElliotLabel"))
        program = "using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n" + API + text_cache_fixture() + r'''
public class StringUtil {public static bool isEmpty(string value){return String.IsNullOrEmpty(value);}}
public class Util {public static bool isEven(int index){return index%2==0;}}
public class Wave {public string trendLabel="▲";}
public class MarketContext {public int digits=3;public string timeFrameLabel="H1";}
public class ZigZagPoint:MqlApi {
 public long barTime;public bool isPeak;public int elliotIndex;
 public Wave parentWave=new Wave();public MarketContext marketContext=new MarketContext();
 public double fibonacciPercent=61.8,fibonacciExpansionPercent=123.4,pipsDiff=12.3,rate=151.234;
 public bool isAddedPoint=true;public int orgElliotIndex=3;
 public string elliotLabel="3",orgElliotLabel="5",subElliotLabel="iii";
''' + methods + r'''
}
public class Fixture {
 public static string Run(){
  var cache=new ElliotWaveLabelTextCache();var point=new ZigZagPoint();
  for(int pass=0;pass<2;pass++){
   cache.begin();
   string value=cache.resolve(point,true);
   if(value!="H1 ★▲3.iii[5][FE123.4%]<12.3p>151.234")throw new Exception(value);
  }
  point.orgElliotIndex=2;point.isAddedPoint=false;point.parentWave.trendLabel="▼";
  point.marketContext.digits=5;point.marketContext.timeFrameLabel="M15";point.subElliotLabel=null;
  cache.begin();string changed=cache.resolve(point,true);
  if(changed!="M15 ▼3[5][F61.8%]<12.3p>151.23400")throw new Exception(changed);
  point.barTime+=300;point.isPeak=true;point.elliotIndex++;
  if(cache.matchesPoint(0,point,true))throw new Exception("stale placement");
  cache.begin();
  if(cache.resolve(point,true)!=changed || !cache.matchesPoint(0,point,true))throw new Exception("placement refresh");
  if(cache.matchesPoint(-1,point,true) || cache.matchesPoint(1,point,true))throw new Exception("invalid position");
  point.subElliotLabel="";cache.begin();
  if(cache.resolve(point,true)!=ElliotWaveLabelTextCache.format(point,true))throw new Exception("subwave separator");
  cache.begin();
  if(cache.resolve(point,false)!=ElliotWaveLabelTextCache.format(point,false))throw new Exception("current timeframe");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(program, "[Fixture]::Run()"))

    def test_combined_label_scope_endpoints_and_single_object_updates(self):
        build = adapt(method((ROOT / "Include/Mstng/Draw/Wave/Label/ElliotChartParentLabel.mqh").read_text(encoding="utf-8-sig"), "build"))
        chart = (ROOT / "Include/Mstng/Draw/Wave/DrawElliot.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.labelViewport.reset()", method(chart, "draw"))
        draw = adapt(method(chart, "setWave"))
        point = adapt(method(chart, "drawPoint")).replace("datetime drawDatetime", "long drawDatetime")
        draw = draw.replace("CArrayObj *zigZagPointList = &(wave.zigZagPointList);", "PointList zigZagPointList=wave.zigZagPointList;")
        draw = draw.replace("(string)fromOptions.isUpper", "fromOptions.isUpper.ToString()")
        source = (ROOT / "Include/Mstng/Draw/Wave/Label/ElliotWaveLabelBuilder.mqh").read_text(encoding="utf-8-sig")
        builder = adapt(method(source, "build")).replace("GetPointer(fromWave)", "fromWave")
        builder = builder.replace("parentSuffix, parentTooltip)", "ref parentSuffix, ref parentTooltip)")
        owner = (ROOT / "Include/Mstng/Draw/Wave/Label/ElliotWaveLabelCaches.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.labelTexts.begin()", method(owner, "prepare"))
        self.assertIn("fromDrawElliot.setLabelTexts(GetPointer(this.labelTexts))", method(owner, "prepare"))
        self.assertIn("this.labelTexts.clear()", method(owner, "clear"))
        point = point.replace("ElliotWaveLabel label;", "ElliotWaveLabel label=new ElliotWaveLabel();")
        point = point.replace("ElliotWaveLabelAnchor anchor;", "var anchor=new ElliotWaveLabelAnchor();")
        live = live_fixture().replace("public class Wave {", """public class Wave {
 public string trendLabel="▲";public int index;public string toString(){return "";}public string getConfirmedLabel(){return "【未】";}
""")
        live = live.replace("public class ZigZagPoint {", """public class ZigZagPoint {
 public Wave parentWave;public MarketContext marketContext=new MarketContext();
 public string getTextFibonacci(){return "";}public string getTextPipsDiff(){return "";}public string getTextRate(){return "";}
 public string getTextSimple(){Fixture.formatted++;return "DETAIL ▲"+elliotLabel+(String.IsNullOrEmpty(subElliotLabel) ? "" : "."+subElliotLabel);}
""")
        live = live.replace("public class StringUtil {", "public class StringUtil {public static bool isEmpty(string value){return String.IsNullOrEmpty(value);}public static string zeroPadding(int value,int length){return value.ToString().PadLeft(length,'0');}")
        program = ("using System.Collections.Generic;using System.Linq;\n"
                   + API + table_fixture() + panel_data_fixture() + live + text_cache_fixture() + viewport_fixture() + renderer_fixture() + r'''
public class ElliotChartParentLabel : MqlApi {
 public const int ELLIOT_PARENT_LATEST_POINT=0,ELLIOT_PARENT_LATEST_WAVE=1,ELLIOT_PARENT_VISIBLE_RANGE=2;
 public static bool isElliotParentDisplayRangeValid(int range){return range>=0 && range<=2;}
 public static bool build(Wave fromWave,int fromPosition,int fromRange,ref string fromText,ref string fromTooltip){
''' + build + r'''
 }
}
public class ElliotWaveLabel {public string text,tooltip;public int fontColor;public double level;}
public class ElliotWaveLabelBuilder : MqlApi {
 const int White=99;
 public static void build(Wave fromWave,ZigZagPoint fromPoint,int fromIndex,bool fromLast,bool fromUpper,
    bool fromShowParent,int fromRange,Properties fromProperties,double fromUpLevel,double fromDownLevel,
    WaveDrawTiming fromTiming,ElliotWaveLabel fromLabel,ElliotWaveLabelTextCache fromTexts){
''' + builder + r'''
 }
}
public class ElliotWaveLabelPosition {
 public static double getDrawPrice(long time,double price,double level,int size,int lane,DrawChartTextContext context,
     Properties properties,bool clamp,int higher){
  int x,y;context.loadPoint(time,price,out x,out y);Fixture.vertical++;return price;
 }
}
public class DrawChartTextContext {
 public bool prepareFont(string font,int size){return true;}
 public int chartWidth=1000,measuredRightWidth;public bool loadChartWidth(){return true;}
 long cachedTime;double cachedPrice;int cachedX,cachedY;
 public bool loadPoint(long time,double price,out int x,out int y){
  if(time!=cachedTime || price!=cachedPrice){
   Fixture.projections++;
   Fixture.ChartTimePriceToXY(0,0,time,price,out cachedX,out cachedY);
   cachedTime=time;cachedPrice=price;
  }
  x=cachedX;y=cachedY;return true;
 }
}
public class DrawChartTextBounds {
 public static bool fitTime(long time,double price,string text,string font,int size,int width,bool center,DrawChartTextContext context,bool outside,bool adjust,WaveDrawTiming timing){Fixture.fits++;context.measuredRightWidth=52;return true;}
}
public class Constant {public const string PREFIX="Legacy-";}
public class DrawUtil : MqlApi {
 public static void setText(string name,string font,int color,int size,string text,long time,double price){
  var item=new ChartObject();item.texts[OBJPROP_TEXT]=text;Objects[Constant.PREFIX+name]=item;
 }
}
public class Item {public int color;public string text,tooltip;public double price;public long time;}
public class DrawWaveObjectCache {
 public Dictionary<string,Item> items=new Dictionary<string,Item>();
 public bool reuseLeftText(string name,string font,int color,int size,string text,long time,string tooltip,int pointX){
  if(!Fixture.reuse || pointX>=-Fixture.rightWidth)return false;
  addText(name,font,color,size,text,time,10,tooltip,52);return true;
 }
 public void addText(string name,string font,int color,int size,string text,long time,double price,string tooltip,int rightWidth){
  if(rightWidth!=52)throw new Exception("measured right width not forwarded");
  items[name]=new Item{color=color,text=text,tooltip=tooltip,price=price,time=time};
 }
}
public class Properties {
 public int elliotUpColor=1,elliotDownColor=2,elliotMikakuteiUpColor=3,elliotMikakuteiDownColor=4;
 public string elliotFontFace="MS Gothic";
}
public class Logger {
 public bool isDebugOutputEnabled(){return false;}public void debug(string method,string text){}
}
public class LogUtil {
 public static void printMethodStart(Logger logger,string method){}public static void printMethodEnd(Logger logger,string method,bool value){}
}
public class Fixture : MqlApi {
 public Logger logger=new Logger();public Properties drawProperties=new Properties();
 public DrawWaveObjectCache waveObjectCache=new DrawWaveObjectCache();
 public ElliotWaveLabelTextCache labelTexts=new ElliotWaveLabelTextCache();
 public bool parentInfoVisible=true,adjustRightBoundary=true;public int parentDisplayRange=2,reservedRightWidth=100;
 public const string __FUNCTION__="setWave";
 public static long firstVisible=0,lastVisible=long.MaxValue;
 public static bool ChartTimePriceToXY(int chart,int window,long time,double rate,out int xpos,out int ypos){
  xpos=time<firstVisible ? leftX : time>lastVisible ? 1000 : 500;ypos=100;return true;
 }
 public static int Period(){return 1;}
 public static string StringFormat(string format,string value){return value;}
 ElliotWaveLabelViewport labelViewport=new ElliotWaveLabelViewport();
 public static int formatted,leftX=-1,vertical,fits,projections,rightWidth=52;
 public static bool reuse=true,measureOk=true;
 public static bool Measure(out uint width,out uint height){width=(uint)((rightWidth-2)*2-1);height=12;return measureOk;}
 public bool clampVertical;public int layoutHigherTimeFrameDisplayCount=3;
 public void setWave(Wave wave,string name,int fontSize,double upLevel,double downLevel,int fromEdgeLane,DrawChartTextContext fromContext,WaveDrawTiming fromTiming=null){
  var options=new ElliotWaveDrawOptions{fontSize=fontSize,upLevel=upLevel,downLevel=downLevel,edgeLane=fromEdgeLane,
   useViewport=reservedRightWidth>0 && waveObjectCache!=null};
  setWave(wave,name,options,fromContext,fromTiming);
 }
''' + wave_options_fixture(chart) + r'''
 void setWave(Wave wave,string fromName,ElliotWaveDrawOptions fromOptions,DrawChartTextContext fromContext,WaveDrawTiming fromTiming){
''' + draw + r'''
 }
 void drawPoint(Wave fromWave,ZigZagPoint fromPoint,int fromIndex,ElliotWaveDrawOptions fromOptions,
    DrawChartTextContext fromContext,WaveDrawTiming fromTiming){
''' + point + r'''
 }
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 static string Build(Wave wave,int pos,int range){
  string text="",tooltip="";return ElliotChartParentLabel.build(wave,pos,range,ref text,ref tooltip) ? text : "";
 }
 static void Render(Fixture fixture,Wave wave){
  fixture.labelViewport.reset();
  projections=0;
  fixture.waveObjectCache.items.Clear();
  if(fixture.labelTexts!=null)fixture.labelTexts.begin();
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
 }
 public static string Run(){
  var wave=new Wave();int[] indices={0,1,2,3,3,3};double[] rates={100,101,100.5,101,100.8,102};
  wave.zigZagPointList.values=new ZigZagPoint[6];
  for(int i=0;i<6;i++)wave.zigZagPointList.values[i]=new ZigZagPoint{
   orgElliotLabel="",elliotIndex=indices[i],elliotLabel=indices[i].ToString(),subElliotLabel="",barTime=1000+i*3600,rate=rates[i]};
  wave.zigZagPointList.values[3].subElliotLabel="i";
  wave.zigZagPointList.values[4].subElliotLabel="ii";
  wave.zigZagPointList.values[5].subElliotLabel="iii";
  var fixture=new Fixture();fixture.parentInfoVisible=false;Render(fixture,wave);
  var original=fixture.waveObjectCache.items.ToDictionary(pair=>pair.Key,pair=>pair.Value.text);
  Check(formatted==5,"five initial point labels");
  formatted=0;Render(fixture,wave);
  Check(formatted==0 && fixture.waveObjectCache.items.All(p=>original[p.Key]==p.Value.text),"unchanged draw reuses all five");
  var testPoint=wave.zigZagPointList.values[2];
  foreach(Action change in new Action[]{()=>testPoint.rate+=1,()=>testPoint.rate-=1,
   ()=>testPoint.pipsDiff++,()=>testPoint.fibonacciPercent++,()=>testPoint.fibonacciExpansionPercent++,
   ()=>testPoint.isAddedPoint=true,()=>testPoint.orgElliotIndex++,()=>testPoint.marketContext.digits++,
   ()=>testPoint.elliotLabel="B",()=>testPoint.elliotLabel="2",()=>testPoint.orgElliotLabel="A",
   ()=>testPoint.orgElliotLabel="",()=>testPoint.subElliotLabel=null,()=>testPoint.subElliotLabel="",
   ()=>testPoint.parentWave=wave,()=>wave.trendLabel="▼",()=>testPoint.parentWave=null}){
   change();formatted=0;Render(fixture,wave);
   Check(formatted==1,"each input change invalidates only one label");
  }
  testPoint.marketContext.digits=3;testPoint.isAddedPoint=false;testPoint.orgElliotIndex=2;
  fixture.labelTexts.clear();
  lastVisible=11800;formatted=0;Render(fixture,wave);
  Check(formatted==3 && fixture.waveObjectCache.items.Count==3,"skip formatting right outside anchors");
  fixture.reservedRightWidth=0;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Count==5,"no clipping without a reserved region");
  fixture.reservedRightWidth=100;lastVisible=long.MaxValue;
  firstVisible=11800;leftX=-53;vertical=fits=0;Render(fixture,wave);
  Check(vertical==3 && fits==3 && fixture.waveObjectCache.items.Count==5,"skip only fully hidden cached labels");
  reuse=false;vertical=fits=0;Render(fixture,wave);
  Check(vertical==3 && fits==3 && fixture.waveObjectCache.items.Count==3,"uncached hidden labels skip inverse conversion");
  measureOk=false;vertical=fits=0;Render(fixture,wave);
  Check(vertical==5 && fits==5,"measurement failure retains the original layout");
  measureOk=true;leftX=-52;vertical=fits=0;Render(fixture,wave);reuse=true;
  Check(vertical==5 && fits==5,"scroll back to boundary recomputes positions");
  // Across two frames the first pass measures both edges and the next only projects the visible point.
  leftX=-53;lastVisible=11800;Render(fixture,wave);
  Check(projections==4 && fixture.waveObjectCache.items.Count==3,"right cutoff skips the fifth point");
  projections=0;fixture.setWave(wave,"Elliot1",12,0,1.5,2,new DrawChartTextContext());
  Check(projections==1 && fixture.waveObjectCache.items.Count==6,"both edges reused across frames");
  foreach(var item in fixture.waveObjectCache.items.Where(pair=>pair.Key.StartsWith("Elliot1"))){
   var previous=fixture.waveObjectCache.items[item.Key.Replace("Elliot1","Elliot0")];
   Check(previous.text==item.Value.text && previous.time==item.Value.time,"cached labels keep order and content");
  }
  rightWidth=53;projections=vertical=0;
  fixture.setWave(wave,"Elliot2",12,0,1.5,1,new DrawChartTextContext());
  Check(projections==3 && vertical==3,"wider left labels touching the edge need exact coordinates");
  leftX=-150;projections=vertical=0;
  fixture.setWave(wave,"Wide",12,0,1.5,1,new DrawChartTextContext());
  Check(vertical==1 && projections<=3,"exact far-left point skips wider labels only when fully hidden");
  Check(fixture.labelViewport.getLeftLimitX(4600)==-150,"far-left limit retained for earlier points");
  var limits=fixture.labelViewport;
  Check(limits.timeSkips>0,"confirmed outside bounds skip projection");
  limits.reset();limits.rememberLeft(10,-300);limits.rememberLeft(20,-200);limits.rememberLeft(30,-50);
  Check(limits.getLeftLimitX(15)==-200 && limits.getLeftLimitX(21)==-50 && limits.getLeftLimitX(31)==0,"middle bound");
  limits.reset();limits.rememberLeft(30,-50);limits.rememberLeft(20,-200);limits.rememberLeft(10,-300);
  Check(limits.getLeftLimitX(15)==-200 && limits.getLeftLimitX(5)==-300,"descending times");
  limits.reset();Check(limits.getLeftLimitX(15)==0,"viewport reset");
  rightWidth=52;firstVisible=0;lastVisible=long.MaxValue;leftX=-1;
  fixture.parentInfoVisible=true;Render(fixture,wave);
  Check(projections==5 && fixture.waveObjectCache.items.Count==5,"new draw discards both bounds");
  foreach(var pair in fixture.waveObjectCache.items){
   string expected=original[pair.Key];
   if(pair.Key=="Elliot0_w00_i05")expected+=" ［親 FE150.0% / 150.0p］";
   Check(pair.Value.text==expected,"ON retains all original information and only appends at last subwave");
  }
  Check(fixture.waveObjectCache.items.Count==5 && !fixture.waveObjectCache.items.Keys.Any(key=>key.Contains("Parent")),"one existing object per point, no separate parent");
  Check(fixture.waveObjectCache.items["Elliot0_w00_i03"].text=="DETAIL ▲3.i","intermediate point preserves original full information");
  var last=fixture.waveObjectCache.items["Elliot0_w00_i05"];
  Check(last.text=="DETAIL ▲3.iii ［親 FE150.0% / 150.0p］" && last.price==102 && last.time==19000,"combined text at original point anchor");
  Check(last.tooltip.Contains("DETAIL") && last.tooltip.Contains("起点 SRV") && last.tooltip.Contains("終点 SRV"),"point details and parent boundaries retained");
  var direct=new Fixture();direct.waveObjectCache=null;
  direct.setWave(wave,"Direct",12,0,1.5,3,new DrawChartTextContext());
  string directName="Legacy-Direct_w00_i05";
  Check(Objects[directName].texts[OBJPROP_TEXT]==last.text && Objects[directName].texts[OBJPROP_TOOLTIP]==last.tooltip,
        "direct and cached parent labels agree");
  ElliotWaveLabelRenderer.removeUncached(fixture.waveObjectCache,"Direct_w00_i05");
  Check(Objects.ContainsKey(directName),"cache owns deferred removal");
  lastVisible=18000;
  direct.setWave(wave,"Direct",12,0,1.5,3,new DrawChartTextContext());
  Check(!Objects.ContainsKey(directName) && Objects.ContainsKey("Legacy-Direct_w00_i04"),"direct right-edge removal");
  ElliotWaveLabelRenderer.removeUncached(null,"Direct_w00_i04");
  Check(!Objects.ContainsKey("Legacy-Direct_w00_i04"),"direct removal by full key");
  lastVisible=long.MaxValue;
  string[] savedSubLabels=wave.zigZagPointList.values.Select(point=>point.subElliotLabel).ToArray();
  // Native unassigned string fields must be treated as absent, just like "".
  foreach(var point in wave.zigZagPointList.values)point.subElliotLabel=null;
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親") && item.tooltip==""),
    "NULL subwave label must not add parent to main-only labels such as 1 or A");
  foreach(var point in wave.zigZagPointList.values)point.subElliotLabel="";
  // Reuse the same object names without clearing the previously combined labels.
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
  Check(fixture.waveObjectCache.items.Count==5
   && fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親") && item.tooltip==""),
   "subwaves disappearing removes parent suffix and tooltip from existing objects");
  for(int i=0;i<savedSubLabels.Length;i++)wave.zigZagPointList.values[i].subElliotLabel=savedSubLabels[i];
  Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.Contains("［親 FE150.0%"),
   "parent suffix returns only after subwaves return");
  formatted=0;wave.isConfirmed=false;Render(fixture,wave);
  Check(formatted==0,"confirmation affects decoration only");
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.StartsWith("【未】"),"unconfirmed prefix retained");
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].color==4 && fixture.waveObjectCache.items["Elliot0_w00_i04"].color==2,"only last trough uses unconfirmed color");
  var endpoint=wave.zigZagPointList.values[5];endpoint.isPeak=true;endpoint.orgElliotLabel="1";Render(fixture,wave);
  last=fixture.waveObjectCache.items["Elliot0_w00_i05"];
  Check(last.color==3 && last.text.StartsWith("【未】DETAIL ▲3.iii[1]") && last.tooltip.StartsWith("DETAIL ▲3.iii[1]"),"unconfirmed peak and original label");
  wave.isConfirmed=true;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].color==1,"confirmed peak");
  endpoint.isPeak=false;endpoint.orgElliotLabel="";
  Array.Resize(ref wave.zigZagPointList.values,7);
  wave.zigZagPointList.values[6]=new ZigZagPoint{elliotIndex=3,elliotLabel="3",subElliotLabel="iv",rate=102.2,barTime=22600};
  Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text=="DETAIL ▲3.iii"
   && fixture.waveObjectCache.items["Elliot0_w00_i06"].text.Contains("FE170.0% / 170.0p"),"parent follows new last subwave point");
  wave.zigZagPointList.values[6].subElliotLabel="";
  Check(Build(wave,5,2).Contains("FE150.0%") && Build(wave,6,2)=="","last subwave point chosen even if trailing main point has no sublabel");
  wave.zigZagPointList.values[6].subElliotLabel=null;
  Check(Build(wave,5,2).Contains("FE150.0%") && Build(wave,6,2)=="",
    "NULL trailing main label neither hides valid parent nor gets its own parent suffix");
  wave.zigZagPointList.values[6].subElliotLabel="";
  Check(Build(wave,5,0)=="","latest point scope excludes earlier subwave");
  wave.index=1;
  Check(Build(wave,5,1)=="" && Build(wave,5,2).Contains("FE150.0%"),"historical Wave scope");
  wave.index=0;
  wave.zigZagPointList.values[1].subElliotLabel="i";wave.zigZagPointList.values[2].subElliotLabel="ii";
  Check(Build(wave,1,2).Contains("FE— / 100.0p") && Build(wave,2,2).Contains("FE— / 50.0p"),"first and retracement parents do not mislabel F as FE");
  formatted=0;wave.zigZagPointList.values[1].rate=100;
  Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.Contains("FE? / 150.0p"),"different parent on reused point");
  Check(Build(wave,5,2).Contains("FE? / 150.0p"),"zero reference retains pips but unknown FE");
  wave.zigZagPointList.values[2]=null;
  Check(Build(wave,5,2)=="","missing parent interval adds no parent label");
  wave.zigZagPointList.values[2]=new ZigZagPoint{elliotIndex=2,elliotLabel="2",subElliotLabel="",rate=100.5,barTime=8200};
  wave.zigZagPointList.values[1].rate=101;
  fixture.parentInfoVisible=false;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Values.All(item=>item.text.StartsWith("DETAIL")),"OFF restores prior point display");
  fixture.parentInfoVisible=true;firstVisible=20000;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.StartsWith("DETAIL"),"offscreen point is not decorated");
  firstVisible=0;
  wave.zigZagPointList.values[1].subElliotLabel="";
  wave.zigZagPointList.values[2].subElliotLabel="";
  wave.zigZagPointList.values[5].rate=103;
  foreach(int frame in new int[]{5,15,60}){
   wave.marketContext.timeFrame=frame;
   foreach(var point in wave.zigZagPointList.values)point.marketContext.timeFrameLabel="TF"+frame;
   fixture.parentInfoVisible=false;Render(fixture,wave);
   var higherOriginal=fixture.waveObjectCache.items.ToDictionary(pair=>pair.Key,pair=>pair.Value);
   fixture.parentInfoVisible=true;Render(fixture,wave);
   foreach(var pair in fixture.waveObjectCache.items){
    var before=higherOriginal[pair.Key];
    string expected=before.text;
    if(pair.Key=="Elliot0_w00_i05")expected+=" ［親 FE250.0% / 250.0p］";
    Check(pair.Value.text==expected && pair.Value.text.StartsWith("TF"+frame+" ")
     && pair.Value.time==before.time && pair.Value.price==before.price,
     "higher timeframe keeps full original label and anchor, appending its own parent only at last subwave");
   }
   Check(fixture.waveObjectCache.items.Count==higherOriginal.Count,"higher labels are not suppressed for overlap");
   Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].tooltip.Contains("起点 SRV"),"higher parent tooltip includes interval");
  }
  fixture.parentDisplayRange=0;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親")),"higher latest-point scope excludes earlier subwave");
  fixture.parentDisplayRange=1;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.Contains("FE250.0%"),"higher latest-Wave scope includes last subwave");
  wave.index=1;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Values.All(item=>item.color==99),"historical points stay white");
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親")),"higher latest-Wave scope excludes old Wave");
  fixture.parentDisplayRange=2;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w01_i05"].text.Contains("FE250.0%"),"higher visible scope includes old Wave");
  foreach(var point in wave.zigZagPointList.values)point.subElliotLabel=null;
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親") && item.tooltip==""),"higher subwaves disappearing clears parent suffix and tooltip");
  var cache=fixture.labelTexts;cache.clear();
  for(int i=0;i<513;i++)cache.resolve(testPoint,false);
  cache.begin();formatted=0;
  for(int i=0;i<513;i++)cache.resolve(testPoint,false);
  Check(formatted==1,"overflow is rendered normally without growing the cache");
  fixture.labelTexts=null;formatted=0;Render(fixture,wave);
  Check(formatted==6,"standalone uncached draw");
  string text="stale",tooltip="stale";
  Check(!ElliotChartParentLabel.build(null,1,2,ref text,ref tooltip) && text=="" && tooltip=="","missing Wave clears outputs");
  Check(Build(wave,-1,2)=="" && Build(wave,99,2)=="" && Build(wave,5,99)=="","invalid range and indices rejected");
  return "OK";
 }
}
''')
        self.assertIn("OK", run_csharp(label_fixture(program), "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
