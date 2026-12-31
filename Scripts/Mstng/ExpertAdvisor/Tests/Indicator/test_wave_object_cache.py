"""Compare production wave-object drawing with legacy properties and counted APIs."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, class_fixture, method, run_csharp, syntax
from Common.test_m5_observation_history_reader import draw_sync_policy_fixture, layer_order_fixture

DRAW = ROOT / "Include/Mstng/Draw"


def with_check_schedule(source):
    schedule = (DRAW / "Cache/DrawObjectCheckSchedule.mqh").read_text(encoding="utf-8-sig")
    value = "DrawZigZagLineValue" if "DrawZigZagLineValue[]" in source else "DrawWaveObjectValue"
    schedule = schedule.replace("    template<typename DrawValue>\n", "")
    schedule = schedule.replace("DrawValue &fromApplied[]", value + "[] fromApplied")
    schedule = schedule.replace("ENUM_DRAW_WORKLOAD_GROUP", "int")
    schedule = schedule.replace("workloadAuditFind", "1").replace("workloadRepairFind", "2")
    schedule = schedule.replace(".name, fromPurpose)", ".name)")
    schedule = schedule.replace(".name, 2)", ".name)")
    subscription = (DRAW / "Cache/DrawObjectSubscription.mqh").read_text(encoding="utf-8-sig")
    subscription = subscription.replace("DrawWorkload::recordCheck(waveEventFallback);", "")
    subscription = subscription.replace("DrawSyncTiming::chartInteger(0, CHART_EVENT_OBJECT_DELETE, 0, enabled)", "Subscription.read(out enabled)")
    schedule = schedule.replace("DrawSyncTiming::findObject", "ObjectFind")
    schedule = schedule.replace("ArraySize(fromApplied)", "fromApplied.Length")
    schedule = schedule.replace("auditOtherDeferred", "1")
    schedule = re.sub(r"DrawWorkload::recordCheck\(waveLine\w+\);", "", schedule)
    schedule = re.sub(r"DrawWorkload::recordCheck\(waveEvent\w+\);", "", schedule)
    shared = (DRAW / "Cache/DrawAuditBudget.mqh").read_text(encoding="utf-8-sig")
    shared = shared.replace("DrawSyncTiming::pendingCommandCount()", "0UL").replace("DrawSyncTiming::waitReached(20000)", "false")
    shared = shared.replace("ENUM_DRAW_CHECK_DETAIL", "int").replace("auditPanelDeferred", "0")
    shared = shared.replace("long fromChart,", "int fromChart,").replace(", workloadAuditFind)", ")")
    shared = shared.replace("DrawSyncTiming::findObject", "ObjectFind").replace("DrawSyncTiming::recordSyncDeferral();", "")
    shared = shared.replace("DrawWorkload::recordCheck(auditReducedTimers);", "")
    shared = shared.replace("DrawWorkload::recordCheck(auditBackgroundDeferred);", "")
    shared = re.sub(r"DrawWorkload::recordAudit\w+\([^;]+\);", "", shared)
    budget = (DRAW / "Cache/DrawObjectCheckBudget.mqh").read_text(encoding="utf-8-sig")
    notices = (DRAW / "Cache/DrawObjectDeletionNotice.mqh").read_text(encoding="utf-8-sig")
    notices = notices.replace("DrawWorkload::recordCheck(waveEventOverflow);", "")
    source += """public static class Subscription {
 public static bool available,enabled;public static int reads;
 public static bool read(out long state){reads++;state=enabled?1:0;return available;}
}
"""
    body = class_fixture(budget, "DrawObjectCheckBudget") + class_fixture(notices, "DrawDeletionGroup")
    body += class_fixture(notices, "DrawObjectDeletionNotice")
    body += class_fixture(shared, "DrawAuditBudget")
    body += class_fixture(subscription, "DrawObjectSubscription")
    body += class_fixture(schedule, "DrawObjectCheckSchedule")
    body = body.replace("static DrawObjectSubscription subscription;", "static DrawObjectSubscription subscription=new DrawObjectSubscription();")
    body = body.replace("DrawAuditBudget auditBudget;", "DrawAuditBudget auditBudget=new DrawAuditBudget();")
    body = body.replace("ArraySize(this.groups[group].names)", "this.groups[group].names.Length")
    body = body.replace("string names[8];", 'public string[] names=new string[]{' + ','.join(['""']*8) + '};')
    body = body.replace("DrawDeletionGroup groups[2];",
                        "DrawDeletionGroup[] groups={new DrawDeletionGroup(),new DrawDeletionGroup()};")
    body = body.replace("string take(", "public string take(").replace("static DrawObjectDeletionNotice deletions;",
        "static DrawObjectDeletionNotice deletions=new DrawObjectDeletionNotice();")
    body = body.replace("static ulong slotMillis(", "public static ulong slotMillis(")
    body = body.replace(" : MqlApi", " : Api").replace("DrawObjectCheckBudget budget;", "DrawObjectCheckBudget budget=new DrawObjectCheckBudget();")
    phases = re.search(r"enum DrawObjectHistoryPhase \{[^}]+\}", schedule)[0]
    group = re.search(r"struct DrawObjectCheckGroup \{[^}]+\}", schedule)[0]
    group = re.sub(r"^    (?=int position;|DrawObjectHistoryPhase phase;)", "    public ", group, flags=re.M)
    body = re.sub(r"DrawObjectCheckGroup groups\[(\d+)\];", r"DrawObjectCheckGroup[] groups=new DrawObjectCheckGroup[\1];", body)
    body = re.sub(r"\bwaveAudit\w+", r"DrawObjectHistoryPhase.\g<0>", body)
    body += "\npublic " + phases + "\npublic " + group + "\n"
    settings = (DRAW / "Cache/DrawObjectAuditSettings.mqh").read_text(encoding="utf-8-sig")
    constants = re.findall(r"^const (?:int|ulong) drawAudit\w+ = \d+;", settings, re.M)
    view = "public static class DrawChartViewCache {public static long revision;public static long getViewRevision(){return revision;}}\n"
    view += "public static class DrawChartActivity {public static bool background;public static bool isBackground(){return background;}public static bool minimized(){return false;}}\n"
    return source + view + draw_sync_policy_fixture() + layer_order_fixture() + "public class AuditSettings {" + "".join("public " + item for item in constants) + "}\n" + body.replace("drawAudit", "AuditSettings.drawAudit")


def methods(source, signatures):
    result = ""
    for name, signature in signatures:
        body = syntax(method(source, name))
        body = re.sub(r"Array(Resize|Free|Remove)\((this\.\w+)", r"Array\1(ref \2", body)
        body = body.replace("ZeroMemory(value);", "value = new DrawWaveObjectValue();")
        body = body.replace("DrawWaveObjectDiff diff;", "var diff = new DrawWaveObjectDiff();")
        body = re.sub(r"\b(double|string) (\w+)\[\] = \{", r"\1[] \2 = new \1[] {", body)
        result += "public " + signature + " {" + body + "}\n"
    return result


API = r'''
using System;
using System.Linq;
using System.Collections.Generic;
public class Constant { public const string PREFIX="Mstng",PREFIX_FIXED="FixedMstng"; }
public class Item {
 public int type;public long[] times=new long[3];public double[] prices=new double[3];
 public Dictionary<string,string> props=new Dictionary<string,string>();
 public string Snapshot(){return type+"|"+String.Join(",",times)+"|"+String.Join(",",prices)+"|"+
  String.Join(";",props.OrderBy(pair=>pair.Key).Select(pair=>pair.Key+"="+pair.Value));}
}
public class Api {
 public const int OBJ_TEXT=1,OBJ_TREND=2,OBJ_EXPANSION=3,STYLE_SOLID=0,STYLE_DOT=2,ANCHOR_CENTER=4;
 public const int OBJPROP_COLOR=1,OBJPROP_BACK=2,OBJPROP_ANCHOR=3,OBJPROP_RAY_RIGHT=4,
  OBJPROP_SELECTABLE=5,OBJPROP_SELECTED=6,OBJPROP_RAY_LEFT=7,OBJPROP_LEVELS=8,
  OBJPROP_LEVELVALUE=9,OBJPROP_LEVELTEXT=10,OBJPROP_FONTSIZE=11,OBJPROP_TEXT=12,
  OBJPROP_FONT=13,OBJPROP_WIDTH=14,OBJPROP_STYLE=15,OBJPROP_LEVELCOLOR=16,
  OBJPROP_LEVELWIDTH=17,OBJPROP_LEVELSTYLE=18,OBJPROP_TOOLTIP=19;
 public const string __FUNCTION__="fixture";
 public static Dictionary<string,Item> chart=new Dictionary<string,Item>();
 public static List<string> order=new List<string>();
 public static List<string> probes=new List<string>();
 public static int creates,deletes,moves,sets,finds,bulk,failProperty=-1,deleteCountdown=-1;
 public static bool failCreate,failMove,failResize,failBulk;
 public static ulong now=1,micros,findCost;
 public static ulong GetMicrosecondCount(){return micros;}
 public static void ArrayInitialize(int[] array,int value){for(int i=0;i<array.Length;i++)array[i]=value;}
 public const int TERMINAL_SCREEN_DPI=1;
 public static int dpi=96;
 public static int TerminalInfoInteger(int property){return dpi;}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count,int reserve=0){
  if(failResize){failResize=false;return -1;}Array.Resize(ref values,count);return count;}
 public static bool ArrayRemove<T>(ref T[] values,int start,int count){
  if(start<0 || count<0 || start+count>values.Length)return false;
  Array.Copy(values,start+count,values,start,values.Length-start-count);
  Array.Resize(ref values,values.Length-count);return true;
 }
 public static void ArrayFree<T>(ref T[] values){values=new T[0];}
 public static ulong GetTickCount64(){return now;}
 public static void ResetLastError(){} public static int GetLastError(){return 1;}
 public static void Print(params object[] values){}
 public static int ObjectsDeleteAll(int chartId,string prefix,int window,int type){
  bulk++;if(failBulk){failBulk=false;return -1;}
  foreach(string name in order.ToArray()) if(name.StartsWith(prefix)){chart.Remove(name);order.Remove(name);}return 0;
 }
 public static int ObjectFind(int chartId,string name){finds++;micros+=findCost;probes.Add(name);return chart.ContainsKey(name)?0:-1;}
 public static bool ObjectDelete(int chartId,string name){
  deletes++;if(deleteCountdown>=0 && deleteCountdown--==0)return false;
  order.Remove(name);return chart.Remove(name);
 }
 public static bool ObjectCreate(int chartId,string name,int type,int window,long first,double price,
  long second=0,double secondPrice=0,long third=0,double thirdPrice=0){
  creates++;if(failCreate){failCreate=false;return false;}
  if(!chart.ContainsKey(name))order.Add(name);
  chart[name]=new Item{type=type,times=new[]{first,second,third},prices=new[]{price,secondPrice,thirdPrice}};return true;
 }
 public static bool ObjectMove(int chartId,string name,int index,long time,double price){
  moves++;if(failMove){failMove=false;return false;}if(!chart.ContainsKey(name))return false;
  chart[name].times[index]=time;chart[name].prices[index]=price;return true;
 }
 public static bool Set(string name,int property,int index,object value){
  sets++;if(failProperty==property){failProperty=-1;return false;}if(!chart.ContainsKey(name))return false;
  if(value is bool)value=(bool)value?1L:0L;
  chart[name].props[property+":"+index]=Convert.ToString(value,System.Globalization.CultureInfo.InvariantCulture);return true;
 }
 public static bool ObjectSetInteger(int id,string name,int property,object value){return Set(name,property,0,value);}
 public static bool ObjectSetInteger(int id,string name,int property,int index,object value){return Set(name,property,index,value);}
 public static bool ObjectSetString(int id,string name,int property,string value){return Set(name,property,0,value);}
 public static bool ObjectSetString(int id,string name,int property,int index,string value){return Set(name,property,index,value);}
 public static bool ObjectSetDouble(int id,string name,int property,int index,double value){return Set(name,property,index,value);}
 public static void ResetCounts(){creates=deletes=moves=sets=finds=bulk=0;probes.Clear();}
 public static int Calls(){return creates+deletes+moves+sets+finds+bulk;}
 public static void Check(bool value,string message){if(!value)throw new Exception(message);}
}
'''


def fixture():
    text = (DRAW / "Wave/DrawWaveObjectCache.mqh").read_text(encoding="utf-8-sig")
    text = text.replace("MathMin(", "Math.Min(")
    text = text.replace("DrawSyncTiming::command", "").replace("DrawSyncTiming::findObject", "ObjectFind")
    text = re.sub(r"DrawWorkload::recordCheck\(wave\w+\);", "", text)
    modes = re.search(r"enum WaveObjectCheckMode \{[^}]+\}", text)[0]
    text = re.sub(r"\bwaveCheck\w+", r"WaveObjectCheckMode.\g<0>", text)
    writer = (DRAW / "Wave/DrawWaveObjectWriter.mqh").read_text(encoding="utf-8-sig")
    writer = writer.replace("DrawSyncTiming::command", "")
    writer = re.sub(r"DrawWorkload::recordCheck\(wave\w+Creates\);", "", writer)
    fields = writer[writer.index("struct DrawWaveObjectValue"):writer.index("class DrawWaveObjectWriter")]
    value = "public struct DrawWaveObjectValue {\n"
    for kind, name in re.findall(r"^\s*(\w+) (\w+);", fields, re.M):
        kind = {"datetime": "long", "color": "int", "ENUM_OBJECT": "int"}.get(kind, kind)
        value += "public " + kind + " " + name + ";\n"
    value += "}\n"
    # planDiff updates the MQL structure by reference.
    cache = "public " + modes + "\n"
    cache += class_fixture(text, "DrawWaveObjectDiff").replace(" : MqlApi", "")
    cache += "public class DrawWaveObjectSlots : Api {public int textCount,lineCount,expansionCount;"
    cache += "static string IntegerToString(int i){return i.ToString();}"
    cache += methods(text, (
        ("prefix", "static string prefix()"), ("reset", "void reset()"),
        ("matchesText", "bool matchesText(int fromSlot,int fromOffset)"),
        ("reserveTexts", "void reserveTexts(int fromCount)"),
        ("assign", "void assign(DrawWaveObjectValue[] toRequested,DrawWaveObjectValue[] fromApplied,int fromIndex)"),
    )) + "}\n"
    cache += "public class Cache : Api {\n"
    cache += "public DrawWaveObjectValue[] requested=new DrawWaveObjectValue[0],applied=new DrawWaveObjectValue[0];\n"
    cache += "public bool initialized,requestFailed,historyLabels;public DrawObjectCheckSchedule checks=new DrawObjectCheckSchedule();public int currentDpi;public DrawWaveObjectSlots slots=new DrawWaveObjectSlots();\n"
    cache += methods(text, (
        ("getPrefix", "static string getPrefix()"), ("begin", "void begin()"),
        ("addText", "void addText(string fromName,string fromFont,int fromColor,int fromSize,string fromText,long fromTime,double fromPrice,string fromTooltip=\"\",int fromRightWidth=0)"),
        ("requestCount", "int requestCount()"), ("reuseTexts", "bool reuseTexts(int fromStart,int fromCount,bool fromAllowShift=false)"),
        ("setHistoryLabels", "void setHistoryLabels(bool fromHistory)"),
        ("reuseLeftText", "bool reuseLeftText(string fromName,string fromFont,int fromColor,int fromSize,string fromText,long fromTime,string fromTooltip,int fromPointX)"),
        ("addLine", "void addLine(string fromName,long fromTime,double fromPrice,long fromEndTime,double fromEndPrice,int fromColor,int fromStyle,int fromWidth)"),
        ("addExpansion", "void addExpansion(string fromName,long fromTime,double fromPrice,long fromEndTime,double fromEndPrice,long fromThirdTime,double fromThirdPrice,int fromColor,int fromStyle,int fromWidth)"),
        ("reuseLines", "bool reuseLines(int fromStart)"),
        ("setRequest", "void setRequest(int fromIndex,DrawWaveObjectValue fromValue,bool fromReusedInPlace)"),
        ("add", "void add(DrawWaveObjectValue fromValue)"),
        ("apply", "bool apply(WaveObjectCheckMode fromCheck=WaveObjectCheckMode.waveCheckNormal)"),
        ("alignLayer", "bool alignLayer(int fromIndex,int fromOldCount)"),
        ("planDiff", "void planDiff(int fromOldCount,int fromCount,DrawWaveObjectDiff fromDiff)"),
        ("prepareAudit", "void prepareAudit(DrawWaveObjectDiff fromDiff)"),
        ("writeObjects", "bool writeObjects(int fromCount,int fromRetainedCount,bool fromStableSlots)"),
        ("matchesSuffix", "bool matchesSuffix(int fromStart,int fromCount,int fromRemoved)"),
        ("deleteRange", "bool deleteRange(int fromStart,int fromEnd)"),
        ("needsRepair", "bool needsRepair()"),
        ("invalidate", "void invalidate(string fromName)"), ("clear", "void clear(bool fromRebuild=false)"),
    )) + "}\n"
    cache += "public class DrawWaveObjectWriter : Api {\n" + methods(writer, (
        ("create", "static bool create(DrawWaveObjectValue fromValue)"),
        ("update", "static bool update(DrawWaveObjectValue fromPrevious,DrawWaveObjectValue fromNext,bool fromForce)"),
        ("updateCoordinates", "static bool updateCoordinates(DrawWaveObjectValue fromPrevious,DrawWaveObjectValue fromNext)"),
        ("updateTextProperties", "static bool updateTextProperties(DrawWaveObjectValue fromPrevious,DrawWaveObjectValue fromNext,bool fromForce,bool fromSizeChanged)"),
        ("updateLineProperties", "static bool updateLineProperties(DrawWaveObjectValue fromNext,bool fromSizeChanged,bool fromStyleChanged)"),
        ("updateExpansionProperties", "static bool updateExpansionProperties(DrawWaveObjectValue fromNext,bool fromColorChanged,bool fromSizeChanged,bool fromStyleChanged)"),
    )) + "}\n"
    legacy = methods((DRAW / "DrawUtil.mqh").read_text(encoding="utf-8-sig"), (
        ("setTextCommon", "static void setTextCommon(string fromObjectName,string fontFace,int fontColor,int fontSize,string text,long drawDatetime,double drawPrice,int chartId)"),
        ("setTrendLine", "static void setTrendLine(string fromObjectName,long time1,double rate1,long time2,double rate2,int lineColor,int lineStyle,int lineSize,bool isRayRight,int chartId=0)"),
        ("setFibonacciExpansion", "static bool setFibonacciExpansion(string fromObjectName,long time1,double rate1,long time2,double rate2,long time3,double rate3,int lineColor,int lineStyle,int lineSize,bool isRayRight=false,int chartId=0)"),
        ("setFibonacciExpansionDefaultLevels", "static void setFibonacciExpansionDefaultLevels(string objectName,int lineColor,int lineStyle,int lineSize,int chartId)"),
        ("setFibonacciExpansionLevel", "static void setFibonacciExpansionLevel(string objectName,int levelIndex,double levelValue,string levelText,int lineColor,int lineStyle,int lineSize,int chartId)"),
    ))
    return with_check_schedule(API + value + cache + "public class Legacy : Api {\n" + legacy + "}\n")


SETUP = r'''
public class Fixture : Api {
 static string Name(string name){
  string prefix=Cache.getPrefix();
  if(name=="Line")return prefix+"Line-0";
  if(name=="FE")return prefix+"FE-0";
  if(name=="M5"||name=="Price")return prefix+"Text-1";
  if(name=="Parent")return prefix+"Text-2";
  if(name=="Wave"||name=="H1"||name=="NewWave")return prefix+"Text-0";
  return prefix+"Text-"+new string(name.Where(char.IsDigit).ToArray());
 }
 static void Request(Cache cache,double shift=0,int color=10,int size=12,string text="M5 3",bool fe=true){
  cache.begin();cache.addText("Wave","MS Gothic",color,size,text,100,1+shift);
  cache.addLine("Line",100,1+shift,200,1+shift,color,STYLE_SOLID,3);
  cache.addText("Price","MS Gothic",color,11,"1.000",210,1+shift);
  if(fe)cache.addExpansion("FE",100,1+shift,200,2+shift,300,1.5+shift,color,STYLE_DOT,1);
 }
 static bool Draw(Cache cache,double shift=0,int color=10,int size=12,string text="M5 3",bool fe=true){
  Request(cache,shift,color,size,text,fe);return cache.apply();
 }
 static void Ordered(params string[] names){Check(order.SequenceEqual(names.Select(Name)),"draw order: "+String.Join(",",order));}
'''


class WaveObjectCacheTests(unittest.TestCase):
    def test_verified_notification_only_repairs(self):
        source = fixture() + SETUP + r'''
 static bool Probe(Cache cache){
  DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  bool repair=cache.needsRepair();DrawObjectCheckSchedule.endPair();return repair;
 }
 public static string Run(){
  var cache=new Cache();now=1;Subscription.available=Subscription.enabled=true;
  DrawObjectCheckSchedule.setDeleteEvents(true);Check(Draw(cache),"initial");ResetCounts();
  Check(!DrawObjectCheckSchedule.canSkipBackgroundAudit(),"not yet verified");
  for(int i=0;i<120;i++){now+=1000;Check(!Probe(cache),"unchanged");}
  Check(DrawObjectCheckSchedule.canSkipBackgroundAudit(),"verified");
  Check(finds==0 && Subscription.reads==2,"no periodic lookup");
  foreach(string key in new[]{"Wave","Line","FE"}){
   ResetCounts();string name=Name(key);string expected=chart[name].Snapshot();
   chart.Remove(name);order.Remove(name);
   DrawObjectCheckSchedule.noticeDeletion(name,true);DrawObjectCheckSchedule.noticeDeletion(name,true);
   Check(Probe(cache) && finds==1,"missing "+key);
   Request(cache);Check(cache.apply(WaveObjectCheckMode.waveCheckDone),"restore");
   Check(creates==1 && deletes==0 && chart[name].Snapshot()==expected,"single restore "+key);
   DrawObjectCheckSchedule.noticeDeletion(name,true);
   Check(!Probe(cache) && finds==2,"own recreation");
  }
  cache.clear();cache.begin();
  for(int i=0;i<40;i++)cache.addText("L"+i,"MS Gothic",10,12,"label",100+i,1);
  Check(cache.apply(),"many");
  for(int i=0;i<12;i++){
   string name=Name("L"+i);chart.Remove(name);order.Remove(name);
   DrawObjectCheckSchedule.noticeDeletion(name,true);
  }
  ResetCounts();
  for(int i=0;i<5;i++){
   int before=finds;
   if(Probe(cache)){
    cache.begin();Check(cache.reuseTexts(0,40) && cache.apply(WaveObjectCheckMode.waveCheckDone),"replay");
   }
   Check(finds-before<=24,"budget");
  }
  Check(chart.Count==40 && creates==12 && deletes==0 && !DrawObjectCheckSchedule.hasPendingDeletion(),"overflow");
  Check(finds==40,"one scan without duplicate lookups for overflowed notices");
  Subscription.enabled=false;now+=60000;ResetCounts();
  Check(!DrawObjectCheckSchedule.canSkipBackgroundAudit(),"expired");Probe(cache);now+=15000;Probe(cache);
  Check(!DrawObjectCheckSchedule.canSkipBackgroundAudit(),"disabled");
  Check(finds>0,"lost subscription resumes audit");
  chart.Remove(Name("L35"));order.Remove(Name("L35"));
  Subscription.enabled=true;now+=60000;Check(Probe(cache),"catch up on reactivation");
  failCreate=true;Check(!cache.apply(WaveObjectCheckMode.waveCheckDone),"restore failure");
  Check(cache.apply(WaveObjectCheckMode.waveCheckDone) && chart.Count==40,"retry");
  ObjectCreate(0,"manual",OBJ_TREND,0,0,0);ResetCounts();
  cache.clear(true);Check(Draw(cache) && bulk==1 && chart.ContainsKey("manual"),"targeted rebuild");
  ResetCounts();failBulk=true;cache.clear(true);
  Check(Draw(cache) && bulk==2 && chart.ContainsKey("manual"),"retry failed cleanup");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_frame_replay_preserves_order_and_checks_missing_objects(self):
        source = fixture() + SETUP + r'''
 static void Labels(Cache cache){
  cache.addText("H1","MS Gothic",10,14,"upper",100,1);
  cache.addText("M5","MS Gothic",11,12,"current",200,2,"tip",51);
 }
 public static string Run(){
  var cache=new Cache();cache.begin();Labels(cache);Check(cache.apply(),"initial");
  Check(DrawLayerOrder.take() && DrawLayerOrder.reason=="frontWave","wave creation restores order");
  cache.begin();ResetCounts();
  Check(cache.reuseTexts(0,2) && cache.requestCount()==2 && cache.apply() && Calls()==0,"unchanged labels");
  Check(!DrawLayerOrder.take(),"unchanged wave leaves order intact");
  cache.begin();Check(!cache.reuseTexts(1,1) && !cache.reuseTexts(0,3) && cache.requestCount()==0,"wrong range");
  failResize=true;Check(!cache.reuseTexts(0,2) && cache.requestCount()==0,"allocation fallback");
  Labels(cache);Check(cache.apply(),"normal draw after fallback");
  cache.begin();cache.invalidate(Name("M5"));Check(!cache.reuseTexts(0,2) && cache.requestCount()==0,"manual edit");
  Labels(cache);Check(cache.apply(),"manual repair");
  chart.Remove(Name("H1"));order.Remove(Name("H1"));now+=60000;cache.begin();ResetCounts();
  Check(cache.reuseTexts(0,2) && cache.apply() && creates==2,"missing label recovered on replay");
  Ordered("H1","M5");
  cache.begin();Check(cache.reuseTexts(1,1,true) && cache.requested[0].slot==0 &&
   cache.requested[0].sourceName=="M5" && cache.requested[0].tooltip=="tip" && cache.apply(),"shift left");
  cache.begin();cache.addText("H1","MS Gothic",10,14,"upper",100,1);
  Check(cache.reuseTexts(0,1,true) && cache.requested[1].slot==1 && cache.requested[1].sourceName=="M5"
   && cache.apply(),"shift right");
  Ordered("H1","M5");
  dpi++;cache.begin();Check(!cache.reuseTexts(0,2,true),"DPI");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_only_matching_fully_hidden_labels_reuse_draw_order(self):
        source = fixture() + SETUP + r'''
 static bool Reuse(Cache cache,int x=-53,string name="Wave",string font="MS Gothic",int size=12,
                   int color=10,string text="wave",long time=100,string tip=""){
  return cache.reuseLeftText(name,font,color,size,text,time,tip,x);
 }
 static void Tail(Cache cache){
  cache.addLine("Line",100,1,200,2,10,STYLE_SOLID,3);
  cache.addExpansion("FE",100,1,200,2,300,1.5,10,STYLE_DOT,1);
  Check(cache.apply(),"apply");Ordered("Wave","Line","FE");
 }
 public static string Run(){
  Cache cache=new Cache();cache.begin();Check(!Reuse(cache),"no previous label");
  cache.addText("Wave","MS Gothic",10,12,"wave",100,1);Tail(cache);
  cache.begin();Check(!Reuse(cache,-1000),"unmeasured label");
  cache.addText("Wave","MS Gothic",10,12,"wave",100,1,"",52);Tail(cache);
  dpi=144;cache.begin();Check(!Reuse(cache),"dpi change");
  dpi=96;cache.begin();ResetCounts();
  Check(!Reuse(cache,-52) && !Reuse(cache,-1) && !Reuse(cache,0),"boundary or visible");
  Check(!Reuse(cache,name:"Other") && !Reuse(cache,font:"Other") && !Reuse(cache,size:13)
      && !Reuse(cache,color:11) && !Reuse(cache,text:"new") && !Reuse(cache,time:101)
      && !Reuse(cache,tip:"updated"),"changed label");
  Check(Reuse(cache) && !Reuse(cache),"same slot only");Tail(cache);
  Check(Calls()==0,"no moves or suffix recreation");
  cache.begin();Check(!Reuse(cache,-51),"partially visible");
  cache.addText("Wave","MS Gothic",10,12,"wave",100,2,"",52);Tail(cache);
  Check(moves==1 && creates==0 && deletes==0,"position restored in place");
  cache.invalidate(Name("Wave"));cache.begin();Check(!Reuse(cache),"invalidated label");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_audit_modes_for_unchanged_and_compacted_objects(self):
        source = fixture() + SETUP + r'''
 static void CheckMode(WaveObjectCheckMode mode,int stableChecks,int compactedChecks){
  var cache=new Cache();Check(Draw(cache),"initial");
  now+=60000;Request(cache);ResetCounts();
  Check(cache.apply(mode) && finds==stableChecks,mode+" unchanged");
  now+=60000;Request(cache);ArrayRemove(ref cache.requested,1,1);ResetCounts();
  Check(cache.apply(mode) && finds==compactedChecks && deletes==1 && creates==0,mode+" middle deletion");
  Ordered("Wave","Price","FE");
  Check(probes.SequenceEqual(order.Take(compactedChecks)),mode+" audits compacted order");
  cache.clear();
 }
 public static string Run(){
  CheckMode(WaveObjectCheckMode.waveCheckNormal,4,3);
  CheckMode(WaveObjectCheckMode.waveCheckDeferred,0,3);
  CheckMode(WaveObjectCheckMode.waveCheckDone,0,0);
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_existence_checks_spread_over_draws_without_skipping_objects(self):
        source = fixture() + SETUP + r'''
 static void Many(Cache cache){
  cache.begin();
  for(int i=0;i<120;i++)cache.addText("Wave"+i,"MS Gothic",10,12,"M5 3",100+i,1);
  Check(cache.apply(),"draw 120 labels");
 }
 public static string Run(){
  foreach(int seconds in new[]{5,15,20,30}){
   Cache cache=new Cache();now=55001;Many(cache);ResetCounts();
   now=59999;Many(cache);Check(Calls()==0,"no check in same slot");
   now=55001;
   var seen=new HashSet<string>();
   for(int i=0;i<60/seconds;i++){
    now+=(ulong)seconds*1000;ResetCounts();Many(cache);
    Check(finds==seconds*2 && Calls()==finds,"only due groups checked at "+seconds+" seconds");
    foreach(string name in probes)Check(seen.Add(name),"duplicate probe in one cycle");
    ResetCounts();Many(cache);Check(Calls()==0,"redraw does not repeat a slot");
   }
   Check(seen.SetEquals(order),"all names checked across minute wrap");
   now+=180000;ResetCounts();Many(cache);Check(finds==120,"long pause checks each object once");
   now--;ResetCounts();Many(cache);Check(finds==120,"clock rollback inside one slot");
   cache.clear();
  }
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_history_audit_only_alternates_when_subscribed_and_paired(self):
        source = fixture() + SETUP + r'''
 static void Series(Cache cache){
  cache.begin();
  for(int i=0;i<36;i++){
   cache.setHistoryLabels(i<12 || i>=24);
   cache.addText("L"+i,"MS Gothic",10,12,"label",100+i,1);
  }
  cache.setHistoryLabels(false);
  Check(cache.apply(),"series draw");
 }
 static bool Probe(Cache cache){
  ResetCounts();DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  bool result=cache.needsRepair();DrawObjectCheckSchedule.endPair();
  return result;
 }
 public static string Run(){
  foreach(bool enabled in new[]{false,true}){
   DrawObjectCheckSchedule.setDeleteEvents(enabled);
   var cache=new Cache();now=0;Series(cache);
   for(int i=0;i<36;i++){
    now+=enabled && i>=2 ? 20000UL : 10000UL;Check(!Probe(cache),"no missing labels");
    if(enabled && i>=12 && i<24)Check(finds==1 && probes[0]==Name("L"+i),"latest stays in every group");
    else Check(finds==3,"first and third pass or no subscription");
   }
   cache.clear();
  }
  var mixed=new Cache();now=0;Series(mixed);
  now=10000;Check(!Probe(mixed) && finds==3,"initial group");
  now=120000;Check(!Probe(mixed) && finds==24,"budget");
  Check(!Probe(mixed) && finds==9,"resume");
  now=140000;chart.Remove(Name("L0"));order.Remove(Name("L0"));
  Check(!Probe(mixed) && finds==1,"no notice defers history");
  DrawObjectCheckSchedule.noticeDeletion(Name("L0"),true);
  Check(Probe(mixed) && finds==1 && probes[0]==Name("L0"),"notice takes precedence");
  Series(mixed);Check(creates==36,"missing first label restores ordered suffix");
  mixed.clear();now=0;Series(mixed);now=10000;Probe(mixed);
  now=200000;Check(!Probe(mixed) && finds==24,"long pause checks history within budget");
  Check(!Probe(mixed) && finds==12,"remaining history after pause");
  now=1;Check(!Probe(mixed) && finds==24,"rewind checks history");
  Check(!Probe(mixed) && finds==12,"remaining history after rewind");
  mixed.clear();now=0;
  mixed.begin();mixed.setHistoryLabels(true);mixed.addText("A","MS Gothic",1,10,"A",10,1);
  mixed.setHistoryLabels(false);mixed.addText("B","MS Gothic",1,10,"B",11,1);
  Check(mixed.apply() && mixed.applied[0].history && !mixed.applied[1].history,"label scope");
  mixed.begin();Check(mixed.reuseTexts(0,1),"latest reuse");mixed.setHistoryLabels(true);
  Check(mixed.reuseTexts(1,1) && mixed.apply() && !mixed.applied[0].history && mixed.applied[1].history,
        "replayed labels follow current wave");
  mixed.clear();now=0;Series(mixed);
  for(int i=0;i<24;i++){now+=5000;ResetCounts();Check(!mixed.needsRepair() && finds==3,"standalone frequency");}
  DrawObjectCheckSchedule.setDeleteEvents(false);
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_idle_audits_only_extend_quiet_slots_and_keep_deletion_priority(self):
        source = fixture() + SETUP + r'''
 static void Paint(Cache cache,WaveObjectCheckMode mode=WaveObjectCheckMode.waveCheckNormal){
  cache.begin();
  for(int i=0;i<12;i++)cache.addText("Q"+i,"MS Gothic",10,12,"label",100+i,1);
  Check(cache.apply(mode),"paint");
 }
 static bool Probe(Cache cache,ulong tick,bool idle,params int[] expected){
  now=tick;ResetCounts();DrawObjectCheckSchedule.beginPair(idle);DrawObjectCheckSchedule.beginWaves();
  bool repair=cache.needsRepair();
  DrawObjectCheckSchedule.endPair();
  Check(probes.SequenceEqual(expected.Select(i=>Name("Q"+i))),"tick "+tick+" got "+String.Join(",",probes));
  return repair;
 }
 public static string Run(){
  DrawObjectCheckSchedule.setDeleteEvents(true);
  var cache=new Cache();now=0;Paint(cache);
  DrawObjectCheckSchedule.noticeDeletion(Name("Q0"),true);
  Probe(cache,7500,true,0);Probe(cache,15000,true,1);
  DrawChartActivity.background=true;
  Probe(cache,35000,true);Probe(cache,40000,false);Probe(cache,45000,true);
  var backlog=new Cache();now=0;Paint(backlog);
  Probe(backlog,7500,true,0);Probe(backlog,15000,true,1);
  Probe(backlog,104999,true);Probe(backlog,105000,true,2);
  Probe(backlog,645000,true,3,4,5,6);Probe(backlog,645001,true,7,8);
  DrawChartActivity.background=false;
  Probe(cache,45001,true,2);
  Probe(cache,65000,false,3);
  chart.Remove(Name("Q9"));order.Remove(Name("Q9"));
  DrawObjectCheckSchedule.noticeDeletion(Name("Q9"),true);
  DrawChartActivity.background=true;
  Check(Probe(cache,65001,true,9),"immediate repair");
  DrawChartActivity.background=false;
  Paint(cache,WaveObjectCheckMode.waveCheckDone);
  // The failed delete of the missing object also verifies that its name is absent.
  Check(probes.SequenceEqual(new[]{Name("Q9"),Name("Q9")}) && creates==3 && order.Count==12,"only the missing object rechecked");
  Probe(cache,72500,true,4);Probe(cache,80000,true,5);
  DrawChartViewCache.revision++;
  Probe(cache,87500,true,6);
  DrawObjectCheckSchedule.setDeleteEvents(false);
  Probe(cache,95000,true,7);Probe(cache,102500,true,8);
  DrawObjectCheckSchedule.setDeleteEvents(true);DrawChartActivity.background=true;
  var resumed=new Cache();now=0;Paint(resumed);
  Probe(resumed,7500,true,0);Probe(resumed,15000,true,1);Probe(resumed,45000,true);
  DrawChartViewCache.revision++;
  Probe(resumed,75000,true);Probe(resumed,82500,true);
  Probe(resumed,105000,true,2);
  DrawObjectCheckSchedule.noticeDeletion(Name("Q9"),true);
  Probe(resumed,105001,true,9);
  DrawChartActivity.background=false;
  Probe(resumed,112500,true,3);
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_quiet_wave_slots_preserve_sequence_and_partial_groups(self):
        source = fixture() + SETUP + r'''
 static bool Paint(Cache cache,int count,string text="label",WaveObjectCheckMode mode=WaveObjectCheckMode.waveCheckNormal){
  cache.begin();
  for(int i=0;i<count;i++)cache.addText("Q"+i,"MS Gothic",10,12,text,100+i,1);
  return cache.apply(mode);
 }
 static void Probe(Cache cache,ulong tick,params int[] expected){
  now=tick;ResetCounts();DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  Check(!cache.needsRepair(),"intact");
  DrawObjectCheckSchedule.endPair();
  Check(probes.SequenceEqual(expected.Select(i=>Name("Q"+i))),"at "+tick+" got "+String.Join(",",probes));
 }
 public static string Run(){
  DrawObjectCheckSchedule.setDeleteEvents(true);
  var cache=new Cache();now=0;Check(Paint(cache,12),"initial");
  Probe(cache,7500,0);Probe(cache,15000,1);
  Probe(cache,34999);Probe(cache,35000,2);Probe(cache,55000,3);
  DrawChartViewCache.revision++;
  Probe(cache,62500,4);Probe(cache,70000,5);
  DrawObjectCheckSchedule.noticeDeletion(Name("Q11"),true);
  Probe(cache,77500,11,6);Probe(cache,85000,7);
  DrawObjectCheckSchedule.setDeleteEvents(false);Probe(cache,92500,8);
  DrawObjectCheckSchedule.setDeleteEvents(true);Probe(cache,100000,9);
  now=105000;ResetCounts();Check(!cache.needsRepair() && probes.SequenceEqual(new[]{Name("Q10")}),"standalone");
  Probe(cache,112500,11);Probe(cache,132499);Probe(cache,132500,0);
  now=140000;failProperty=OBJPROP_TEXT;Check(!Paint(cache,12,"changed",WaveObjectCheckMode.waveCheckDeferred),"failed write");
  Probe(cache,140000,1);Probe(cache,147500,2);
  Probe(cache,0,0,1,2,3,4,5,6,7,8,9,10,11);Probe(cache,7500,0);

  cache.clear();now=0;Check(Paint(cache,36),"large initial");
  Probe(cache,10000,0,12,24);Probe(cache,20000,1,13,25);Probe(cache,39999);
  findCost=7000;Probe(cache,40000,2);findCost=0;DrawChartViewCache.revision++;
  Probe(cache,40001,14,26);Probe(cache,50000,3,15,27);Probe(cache,59999);
  now=60000;ResetCounts();DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  Check(Paint(cache,35) && probes.SequenceEqual(new[]{Name("Q4"),Name("Q16"),Name("Q28")}),"count change");
  DrawObjectCheckSchedule.endPair();
  Probe(cache,70000,5,17,29);Probe(cache,89999);Probe(cache,90000,6,18,30);
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_timer_budget_shares_periodic_checks_but_keeps_repair_and_resume(self):
        source = fixture() + SETUP + r'''
 static void StartTimer(ulong used){
  DrawAuditBudget.setActive(true);findCost=used;
  DrawAuditBudget.find(0,"panel",true);findCost=0;ResetCounts();
 }
 static void ProbePair(Cache lines,DrawObjectCheckSchedule waves){
  DrawObjectCheckSchedule.beginPair();
  Check(!lines.needsRepair(),"lines intact");
  DrawObjectCheckSchedule.beginWaves();
  Check(!waves.needsRepair(lines.applied),"waves intact");
  DrawObjectCheckSchedule.endPair();
 }
 public static string Run(){
  var lines=new Cache();var waves=new DrawObjectCheckSchedule();
  now=0;Check(Draw(lines),"initial");
  now=90000;StartTimer(1000);findCost=1000;
  DrawObjectCheckSchedule.beginPair();
  Check(Draw(lines,1) && moves==7,"updates continue after audit limit");
  DrawObjectCheckSchedule.beginWaves();
  Check(!waves.needsRepair(lines.applied),"waves intact");
  DrawObjectCheckSchedule.endPair();
  Check(probes.SequenceEqual(new[]{Name("Wave")}) && !new DrawAuditBudget().allow(now),"shared reduced 2ms after 1ms lookup");
  now+=2999;StartTimer(5000);
  DrawObjectCheckSchedule.noticeDeletion(Name("FE"),true);
  ProbePair(lines,waves);
  Check(probes.SequenceEqual(new[]{Name("FE")}),"deletion notice bypasses full budget");
  now++;StartTimer(5000);ProbePair(lines,waves);
  Check(probes.SequenceEqual(new[]{Name("Line"),Name("Wave")}),"each owner resumes one check after 3s");
  now++;StartTimer(0);ProbePair(lines,waves);
  Check(probes.SequenceEqual(new[]{Name("Price"),Name("FE"),Name("Line"),Name("Price")}),
        "resume both cursors without repeating the verified wave FE");
  DrawAuditBudget.setActive(false);
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_probe_budget_keeps_updates_repair_and_fair_progress(self):
        source = fixture() + SETUP + r'''
 static void Many(Cache cache,int count){
  cache.begin();
  for(int i=0;i<count;i++)cache.addText("Wave"+i,"MS Gothic",10,12,"M5 3",100+i,1);
  Check(cache.apply(),"draw labels");
 }
 public static string Run(){
  Cache cache=new Cache();now=0;Check(Draw(cache),"initial");
  now+=60000;findCost=2500;ResetCounts();
  Check(Draw(cache,1) && finds==2 && moves==7,"5ms stops lookups only");
  Check(probes.SequenceEqual(new[]{Name("Wave"),Name("Line")}),"first two slots");
  chart.Remove(Name("Price"));order.Remove(Name("Price"));
  ResetCounts();Check(Draw(cache,1) && probes[0]==Name("Price") && creates==2,"resume and repair suffix");
  Ordered("Wave","Line","Price","FE");
  ResetCounts();Check(Draw(cache,1) && finds==0,"recreated tail no longer pending");
  findCost=7000;now+=60000;ResetCounts();
  Check(Draw(cache,1) && finds==1,"first slow call still makes progress");
  cache.invalidate(Name("Line"));ResetCounts();
  Check(Draw(cache,1) && creates==3 && finds==0,"manual change wins over pending checks");
  Ordered("Wave","Line","Price","FE");
  cache.clear();Many(cache,36);
  for(int i=0;i<36;i++){
   now+=60000;ResetCounts();Many(cache,36);
   Check(finds==1 && probes[0]==Name("Wave"+i),"new due slots cannot starve index "+i);
  }
  cache.clear();Many(cache,36);ResetCounts();Many(cache,36);
  Check(finds==0,"clear discards remaining work");
  now+=5000;ResetCounts();Many(cache,36);
  Check(finds==1 && probes[0]==Name("Wave0"),"new slot starts at zero");
  ResetCounts();Many(cache,36);Check(finds==1 && probes[0]==Name("Wave12"),"same slot resumes");
  ResetCounts();Many(cache,5);Check(finds==0 && order.Count==5,"trim pending indices on shrink");
  ResetCounts();Many(cache,36);Check(finds==0 && creates==31,"new elements do not inherit checks");
  now+=60000;ResetCounts();findCost=1250;
  DrawObjectCheckSchedule.beginPair();Many(cache,36);Check(finds==2,"first pass reserved half");
  micros+=50000;DrawObjectCheckSchedule.beginWaves();Many(cache,36);DrawObjectCheckSchedule.endPair();
  Check(finds==4,"unrelated work excluded from shared budget");
  findCost=7000;ResetCounts();DrawObjectCheckSchedule.beginPair();Many(cache,36);
  DrawObjectCheckSchedule.beginWaves();Many(cache,36);DrawObjectCheckSchedule.endPair();
  Check(finds==1,"slow single lookup stops second pass");
  ResetCounts();DrawObjectCheckSchedule.beginPair();Many(cache,36);Check(finds==0,"yield first pass");
  DrawObjectCheckSchedule.beginWaves();Many(cache,36);DrawObjectCheckSchedule.endPair();
  Check(finds==1,"second pass cannot starve");
  findCost=0;now+=120000;ResetCounts();
  DrawObjectCheckSchedule.beginPair();Many(cache,36);Check(finds==12,"limit first pass");
  DrawObjectCheckSchedule.beginWaves();Many(cache,36);DrawObjectCheckSchedule.endPair();
  Check(finds==24,"limit combined");
  cache.clear();Many(cache,4);
  var notices=new DrawObjectDeletionNotice();
  notices.remember("A",true);notices.remember("B",false);notices.remember("C",true);
  notices.remember("C",true);
  Check(notices.take(true)=="A" && notices.take(true)=="C" && !notices.pending(true)
     && notices.take(false)=="B","independent notifications and duplicate");
  for(int i=0;i<10;i++)notices.remember("n"+i,true);
  Check(!notices.pending(true) && notices.scanning(true) && !notices.scanning(false),"one overflow scan");
  notices.remember("lineA",false);
  Check(notices.nextScan(true,10)==9 && notices.take(false)=="lineA","independent overflow scan");
  for(int i=0;i<9;i++)notices.remember("line"+i,false);
  Check(!notices.pending(false) && notices.nextScan(false,3)==2,"line overflow");
  Check(notices.nextScan(false,1)==0 && !notices.scanning(false),"shrinking line scan");
  notices.remember("n9",true);
  Check(notices.take(true)=="n9" && notices.nextScan(true,10)==8,"deletion after scan started");
  DrawObjectCheckSchedule.beginPair();
  Check(DrawObjectCheckBudget.slotMillis(32)==7500 && DrawObjectCheckBudget.slotMillis(33)==10000,"audit cadence");
  DrawObjectCheckSchedule.endPair();
  DrawObjectCheckSchedule.noticeDeletion(Name("Wave2"),true);
  chart.Remove(Name("Wave2"));order.Remove(Name("Wave2"));
  ResetCounts();DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  Many(cache,4);DrawObjectCheckSchedule.endPair();
  Check(creates==2 && finds==2 && probes[0]==Name("Wave2"),"repair missing element without waiting for next slot");
  ResetCounts();DrawObjectCheckSchedule.noticeDeletion(Name("Wave2"),true);
  DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  Many(cache,4);DrawObjectCheckSchedule.endPair();
  Check(creates==0 && finds==1,"ignore stale deletion notification");
  DrawObjectCheckSchedule.noticeDeletion(Name("Wave0"),true);
  DrawObjectCheckSchedule.noticeDeletion(Name("Wave1"),true);
  findCost=8000;ResetCounts();DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  Many(cache,4);DrawObjectCheckSchedule.endPair();
  Check(finds==1 && probes[0]==Name("Wave0"),"slow notice suspends audit");
  findCost=0;ResetCounts();DrawObjectCheckSchedule.beginPair();DrawObjectCheckSchedule.beginWaves();
  Many(cache,4);DrawObjectCheckSchedule.endPair();
  Check(finds==1 && probes[0]==Name("Wave1"),"unread notice retained");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_missing_object_and_interrupted_suffix_recreation(self):
        source = fixture() + SETUP + r'''
 public static string Run(){
  Cache cache=new Cache();now=0;Check(Draw(cache),"first draw at tick zero");
  chart.Remove(Name("Price"));order.Remove(Name("Price"));
  now=10000;ResetCounts();Check(Draw(cache) && finds==2 && creates==0,"unrelated groups only");
  now=15000;deleteCountdown=0;ResetCounts();Check(!Draw(cache),"suffix delete failure");
  ResetCounts();Check(Draw(cache) && creates==2,"retry missing anchor without waiting for next cycle");
  Ordered("Wave","Line","Price","FE");
  now=20000;ResetCounts();Check(Draw(cache) && finds==1 && probes[0]==Name("FE"),"next group");
  cache.invalidate(Name("Line"));ResetCounts();Check(Draw(cache) && creates==3,"manual edit still immediate");
  Ordered("Wave","Line","Price","FE");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_parent_tooltip_changes_failure_retry_and_removal(self):
        source = fixture() + SETUP + r'''
 public static string Run(){
  Cache cache=new Cache();
  Request(cache);cache.addText("Parent","MS Gothic",10,12,"parent",100,1,"start/end");
  Check(cache.apply() && chart[Name("Parent")].props[OBJPROP_TOOLTIP+":0"]=="start/end","tooltip created");
  Request(cache);cache.addText("Parent","MS Gothic",10,12,"parent",100,1,"start/end");
  ResetCounts();Check(cache.apply() && Calls()==0,"unchanged parent sends nothing");
  Request(cache);cache.addText("Parent","MS Gothic",10,12,"parent",100,1,"new dates");
  ResetCounts();Check(cache.apply() && sets==1 && creates+deletes+moves==0,"only tooltip updated");
  Request(cache);cache.addText("Parent","MS Gothic",10,12,"parent",100,1,"");
  Check(cache.apply() && chart[Name("Parent")].props[OBJPROP_TOOLTIP+":0"]=="","tooltip reset to default");
  Request(cache);cache.addText("Parent","MS Gothic",10,12,"parent",100,1,"retry");
  failProperty=OBJPROP_TOOLTIP;Check(!cache.apply(),"tooltip failure reported");
  Check(cache.apply() && chart[Name("Parent")].props[OBJPROP_TOOLTIP+":0"]=="retry","failed object recreated");
  Request(cache);ResetCounts();Check(cache.apply() && deletes==1 && creates==0,"parent removed when no longer requested");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_layer_order_reuses_suffix_without_crossing_front_objects(self):
        source = fixture() + SETUP + r'''
 public static string Run(){
  Cache cache=new Cache();Check(Draw(cache),"initial");
  ResetCounts();cache.begin();
  cache.addText("Wave","MS Gothic",10,12,"M5 3",100,1);
  cache.addText("Price","MS Gothic",10,11,"1.000",210,1);
  cache.addLine("Line",100,1,200,1,10,STYLE_SOLID,3);
  cache.addExpansion("FE",100,1,200,2,300,1.5,10,STYLE_DOT,1);
  Check(cache.apply() && creates==0 && deletes==0 && moves==0,"reorder only across layers");
  Ordered("Wave","Line","Price","FE");
  ResetCounts();Check(Draw(cache,1) && moves==7 && deletes==0 && creates==0,"reverse alignment and move");
  ResetCounts();cache.begin();
  cache.addText("Wave","MS Gothic",10,12,"M5 3",100,1);
  cache.addLine("Line",100,1,200,1,10,STYLE_SOLID,3);
  cache.addExpansion("FE",100,1,200,2,300,1.5,10,STYLE_DOT,1);
  cache.addText("Price","MS Gothic",10,11,"1.000",210,1);
  Check(cache.apply() && creates==2 && deletes==2,"same layer must retain drawing order");
  Ordered("Wave","Line","FE","Price");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_matches_legacy_and_updates_only_changed_properties(self):
        source = fixture() + SETUP + r'''
 public static string Run(){
  Legacy.setTextCommon("MstngWave","MS Gothic",10,12,"M5 3",100,1,0);
  Legacy.setTrendLine("Line",100,1,200,1,10,STYLE_SOLID,3,false);
  Legacy.setTextCommon("MstngPrice","MS Gothic",10,11,"1.000",210,1,0);
  Check(Legacy.setFibonacciExpansion("FE",100,1,200,2,300,1.5,10,STYLE_DOT,1,true),"legacy FE");
  var expected=chart.ToDictionary(pair=>pair.Key,pair=>pair.Value.Snapshot());chart.Clear();order.Clear();
  Cache cache=new Cache();Check(Draw(cache),"initial");Ordered("Wave","Line","Price","FE");
  foreach(string name in new[]{"Wave","Line","Price","FE"})Check(chart[Name(name)].Snapshot()==expected["Mstng"+name],"same properties as legacy: "+name);
  ResetCounts();Check(Draw(cache) && Calls()==0,"unchanged uses no chart APIs");
ResetCounts();cache.begin();cache.addText("NewWave","MS Gothic",10,12,"M5 3",100,1);
cache.addLine("NewLine",100,1,200,1,10,STYLE_SOLID,3);
cache.addText("NewPrice","MS Gothic",10,11,"1.000",210,1);
cache.addExpansion("NewFE",100,1,200,2,300,1.5,10,STYLE_DOT,1);
Check(cache.apply() && Calls()==0,"source identifiers can change without any physical writes");
ResetCounts();cache.begin();cache.addText("Wave","MS Gothic",10,12,"M5 3",100,1);
Check(cache.reuseLines(1) && cache.apply() && Calls()==0,"line tail retains physical slots");
Ordered("Wave","Line","Price","FE");
  ResetCounts();Check(Draw(cache,1),"move anchors");Check(moves==7 && sets+creates+deletes+finds==0,"only seven anchors moved");
  ResetCounts();Check(Draw(cache,1,10,12,"M5 5"),"text");Check(sets==1 && creates+deletes+moves+finds==0,"one text write");
  ResetCounts();Check(Draw(cache,1,11,14,"M5 5"),"color and font size");Check(sets==10 && creates+deletes+moves+finds==0,"colors include five FE levels");
  Request(cache,1,11,14,"M5 5");cache.requested[0].font="Arial";cache.requested[1].style=STYLE_DOT;
  cache.requested[1].size=4;cache.requested[3].style=STYLE_SOLID;cache.requested[3].size=2;
  ResetCounts();Check(cache.apply() && sets==15 && creates+deletes+moves+finds==0,"font and per-level style/width changes");
  Request(cache,1,11,14,"M5 5",false);ResetCounts();Check(cache.apply(),"FE no longer eligible");
  Check(deletes==1 && creates==0 && !chart.ContainsKey(Name("FE")),"ineligible FE removed");
  Request(cache);cache.requested[0].sourceName="NewWave";cache.requested[0].text="changed";ResetCounts();Check(cache.apply(),"wave topology changes");
  Check(creates==1 && deletes==0 && chart[Name("Wave")].props[OBJPROP_TEXT+":0"]=="changed","only additional FE created");Ordered("NewWave","Line","Price","FE");
  cache.begin();Check(cache.apply() && chart.Count==0,"no wave clears owned drawing");
  Check(Draw(cache),"restore");chart[Name("FE")].prices[2]=99;cache.invalidate(Name("FE"));
  ResetCounts();Check(Draw(cache) && creates==1 && deletes==1 && chart[Name("FE")].prices[2]==1.5,"manual FE edit restored next draw");
  ResetCounts();cache.invalidate("Unrelated");Check(Draw(cache) && Calls()==0,"unrelated edit ignored");
  ObjectCreate(0,"OtherIndicator",OBJ_TEXT,0,1,1);cache.clear();Check(chart.Count==1 && chart.ContainsKey("OtherIndicator"),"scoped cleanup");
  cache.clear();Check(Draw(cache),"reinitialize");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_failures_retry_and_periodic_deletion_recovery(self):
        source = fixture() + SETUP + r'''
 public static string Run(){
  Cache cache=new Cache();failBulk=true;Request(cache);ResetCounts();Check(!cache.apply() && Calls()==0,"failed startup cleanup defers drawing");
  Check(Draw(cache),"initial");failMove=true;Check(!Draw(cache,1),"move failure");Check(Draw(cache,1),"move retry");
  failProperty=OBJPROP_TEXT;Check(!Draw(cache,1,10,12,"new"),"text failure");Check(Draw(cache,1,10,12,"new"),"text retry");
  foreach(int property in new[]{OBJPROP_LEVELCOLOR,OBJPROP_LEVELWIDTH,OBJPROP_LEVELSTYLE,OBJPROP_LEVELVALUE,OBJPROP_LEVELTEXT}){
   cache.invalidate(Name("FE"));failProperty=property;Check(!Draw(cache,1,11),"FE setting failure");
   Check(Draw(cache,1,11),"FE setting retry");
  }
  cache.invalidate(Name("FE"));failCreate=true;Check(!Draw(cache),"create failure");Check(Draw(cache),"create retry");
  Request(cache);cache.invalidate(Name("Wave"));deleteCountdown=1;
  Check(!cache.apply() && !chart.ContainsKey(Name("FE")),"partial deletion fails after removing FE");
  Check(Draw(cache),"old topology restored after partial deletion");Ordered("Wave","Line","Price","FE");
  Request(cache);failResize=true;cache.addText("Extra","MS Gothic",10,12,"extra",100,1);
  ResetCounts();Check(!cache.apply() && Calls()==0 && chart.Count==4,"request allocation failure preserves old view");
  failResize=true;cache.begin();cache.addText("Extra","MS Gothic",10,12,"extra",100,1);
  ResetCounts();Check(!cache.apply() && Calls()==0 && chart.Count==4,"begin allocation failure preserves old view");
  Request(cache,0,10,12,"M5 3",false);failResize=true;Check(!cache.apply(),"applied resize failure");
  Check(Draw(cache),"resize recovery");Ordered("Wave","Line","Price","FE");
  chart.Remove(Name("Price"));order.Remove(Name("Price"));now+=1000;ResetCounts();
  Check(Draw(cache) && finds==0,"ordinary updates avoid existence probes");
  now+=60000;Request(cache);cache.requested[0].priceFrom+=1;ResetCounts();
  Check(cache.apply(WaveObjectCheckMode.waveCheckDeferred) && finds==0 && moves>0,"delayed draw updates latest data without synchronous audit");
  Check(cache.needsRepair(),"idle audit finds missing price label");
  Check(Draw(cache),"periodic recovery");Ordered("Wave","Line","Price","FE");
  chart.Remove(Name("Wave"));order.Remove(Name("Wave"));now=1;Check(Draw(cache),"clock rollback recovery");Ordered("Wave","Line","Price","FE");
  Request(cache);cache.requested[0].type=OBJ_TREND;Check(cache.apply() && chart[Name("Wave")].type==OBJ_TREND,"same name changed type recreated");
  cache.clear();return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
