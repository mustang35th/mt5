"""Regression checks for the ZigZagElliot chart information labels."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import layer_order_fixture, ROOT, run_csharp
from Common.test_zigzag_elliot_diagnostics import csharp_class


DRAW = ROOT / "Include/Mstng/Draw"


def label_states(path):
    """Keep the production label state definitions in the drawing fixtures."""
    source = path.read_text(encoding="utf-8-sig")
    blocks = re.findall(r"^struct \w+ \{.*?^\};", source, re.S | re.M)
    fields = re.sub(r"^    (\w+ \w+;)", r"    public \1", "\n".join(blocks), flags=re.M)
    fields = re.sub(r"^struct ", "public struct ", fields, flags=re.M)
    fields = fields.replace("    void capture(", "    public void capture(").replace("const ", "").replace("&from", "from")
    return fields.replace("color ", "int ").replace("ENUM_ANCHOR_POINT ", "int ")


def production(name):
    if name == "UpdateTimingStats":
        return csharp_class(DRAW.parent / "Common/UpdateTimingStats.mqh", name)
    body = csharp_class(DRAW / "Info" / (name + ".mqh"), name)
    body = body.replace("DrawSyncTiming::findObject", "ObjectFind").replace("DrawSyncTiming.findObject", "ObjectFind")
    body = body.replace("DrawAuditBudget::find(0, objectName, periodic)", "ObjectFind(0, objectName)")
    body = body.replace("DrawAuditBudget.find(0, objectName, periodic)", "ObjectFind(0, objectName)")
    body = body.replace("ulong &fromLast", "ref ulong fromLast")
    body = body.replace("periodic, this.lastLabelCheckTicks[", "periodic, ref this.lastLabelCheckTicks[")
    body = body.replace("periodic, this.labels[", "periodic, ref this.labels[")
    # Avoid the simulated chart dictionary Api.labels in the C# fixture.
    body = re.sub(r"\blabels\b", "labelStates", body)
    body = body.replace("DrawInfoLabelWrite request;", "var request=new DrawInfoLabelWrite();")
    if name == "DrawLabelCheckSchedule":
        body = body.replace(", auditInfoDeferred)", ")")
        body = body.replace("    static void setDeleteEvents", "    public static void setDeleteEvents")
        body = body.replace("    static ulong valueInterval", "    public static ulong valueInterval")
        body = body.replace("    static ulong fixedInterval", "    public static ulong fixedInterval")
    if name == "DrawProcessingTime":
        body = body.replace("DrawAuditBudget::find(0, fromName, fromPeriodic)", "ObjectFind(0, fromName)")
        body = body.replace("DrawWorkload::recordTimerLabelSkip();", "skipped++;")
        body = body.replace("ProcessingTimeMetric", "int").replace("StringTrimRight(rowLabel);", "rowLabel=rowLabel.TrimEnd();")
        body = body.replace("ProcessingTimeStats emptyStats;", "var emptyStats=new ProcessingTimeStats();")
    body = re.sub(r"^    (Draw\w+) (\w+);", r"    \1 \2=new \1();", body, flags=re.M)
    body = body.replace("&from", "from").replace("::", ".").replace("ENUM_ANCHOR_POINT", "int")
    body = re.sub(r"\bcolor\b", "int", body)
    body = re.sub(r"int (\w+)\[4\] =", r"int[] \1 =", body)
    body = body.replace("SymbolNameInfoAll symbolNameInfoAll;", "var symbolNameInfoAll=new SymbolNameInfoAll();")
    for name in ("baseCurrency", "quoteCurrency", "textWidth", "textHeight"):
        body = body.replace(", " + name + ")", ", ref " + name + ")")
    body = body.replace(", textWidth, ref textHeight)", ", ref textWidth, ref textHeight)")
    body = re.sub(r"StringToUpper\((\w+)\);", r"\1=\1.ToUpperInvariant();", body)
    return re.sub(r"(\w+) (\w+)\[(\w+)\];", r"\1[] \2=new \1[\3];", body)


def exercise(program, classes=()):
    source = (DRAW / "Info/DrawInfoLabels.mqh").read_text(encoding="utf-8-sig")
    fields = re.search(r"enum ElliotInfoLabelIndex\s*\{([^}]+)\}", source)[1].split(",")
    slots = ",".join(f"{key.strip()}={i}" for i, key in enumerate(fields))
    fixture = r"""
using System;
using System.Collections.Generic;
public class Api {
 public const int """ + slots + r""";
 public const int clrWhite=11;
 public static string StringFormat(string format,params object[] args){
  format=format.Replace("%7","%");
  int index=0;
  return System.Text.RegularExpressions.Regex.Replace(format,@"%I64d|%\.1f|%s|%\+d|%d",match=>{
   object value=args[index++];
   var culture=System.Globalization.CultureInfo.InvariantCulture;
   if(match.Value=="%+d")return Convert.ToInt32(value).ToString("+0;-0;+0",culture);
   return match.Value=="%.1f"?Convert.ToDouble(value).ToString("F1",culture):Convert.ToString(value,culture);
  });
 }
 public const int ANCHOR_LEFT_UPPER=0,ANCHOR_RIGHT_UPPER=1,OBJ_LABEL=1,OBJPROP_CORNER=2,
  CORNER_RIGHT_UPPER=1,OBJPROP_ANCHOR=3,OBJPROP_FONT=4,OBJPROP_FONTSIZE=5,OBJPROP_XDISTANCE=6,
  OBJPROP_YDISTANCE=7,OBJPROP_COLOR=8,OBJPROP_TEXT=9,OBJPROP_TOOLTIP=10;
 public class Constant {public const string PREFIX_FIXED="fixed-";}
 public const string prefix="fixed-ZigZagElliotInfo";
 public static ulong now=1000;
 public static int finds,writes,clockReads,skipped;
 public static bool allowCheck=true;
 public class DrawChartActivity {public static bool back;public static bool isBackground(){return back;}public static bool minimized(){return false;}}
public class DrawAuditBudget {public bool allow(ulong now){return allowCheck;}}
 public class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
 public const int processingAnalysis=0,processingEma200=1,processingGmma=2,processingJapanTime=3,processingMetricCount=4;
 public const int clrNONE=-1,clrSilver=15,clrOrange=16,OBJPROP_BACK=11,OBJPROP_SELECTABLE=12,OBJPROP_SELECTED=13,OBJPROP_HIDDEN=14;
 public bool ObjectSetInteger(int id,string name,int prop,bool value){writes++;return true;}
 public class ProcessingTimeStats {
  public int value;
  public int getCount(){return value;}
  public double getLatestMilliseconds(){return value;}
  public double getAverageMilliseconds(){return value;}
  public double getMaximumMilliseconds(){return value;}
  public int getLastAttemptTime(){return value;}
  public bool isLastSucceeded(){return true;}
  public string getState(){return "";}
 }
 public static bool failText;
 public static string failDelete="",failCreate="";
 public static Dictionary<string,string> labels=new Dictionary<string,string>(),tips=new Dictionary<string,string>();
 public static Dictionary<string,int> tops=new Dictionary<string,int>(),sizes=new Dictionary<string,int>();
 public static Dictionary<string,int> positions=new Dictionary<string,int>(),colors=new Dictionary<string,int>();
 public ulong GetTickCount64(){clockReads++;return now;}
 public int ObjectFind(int id,string name){finds++;return labels.ContainsKey(name)?0:-1;}
 public bool ObjectDelete(int id,string name){return name!=failDelete && labels.Remove(name);}
 public void ObjectsDeleteAll(int id,string start,int window,int type){
  foreach(var name in new List<string>(labels.Keys))if(name.StartsWith(start))labels.Remove(name);
 }
 public bool ObjectCreate(int id,string name,params int[] args){if(name==failCreate)return false;labels.Add(name,"");return true;}
 public bool ObjectSetInteger(int id,string name,int prop,int value){
  if(prop==OBJPROP_YDISTANCE)tops[name]=value;if(prop==OBJPROP_FONTSIZE)sizes[name]=value;
  writes++;if(prop==OBJPROP_XDISTANCE)positions[name]=value;if(prop==OBJPROP_COLOR)colors[name]=value;return true;
 }
 public bool ObjectSetString(int id,string name,int prop,string value){
  writes++;if(prop==OBJPROP_TEXT){if(failText)return false;labels[name]=value;}
  if(prop==OBJPROP_TOOLTIP)tips[name]=value;return true;
 }
 public void Check(bool ok,string name){if(!ok)throw new Exception(name);}
 public class MarketContext {public string symbolName="xUSDJPY.a",timeFrameLabel="M5";}
 public class TradeTimeInfo {
  public string jstTime="2026/12/15 03:00:00",serverTime="2026/12/14 20:00:00";
  public int jstOffsetHour=7;
 }
 public class TimeUtil {public static string formatYyyymmddhhmiss(string time){return time;}}
 public const int clrLightSkyBlue=12,clrLightPink=13,clrKhaki=14;
 public class TodayRate {
  public int diffJpy=42;
  public string highLabel="152.100",lowLabel="151.900",diffLabel="20",diffJpyLabel="42";
 }
 public const int clrGold=9,SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2;
 public class SymbolNameInfoAll {
  public void setGmo(){}
  public bool isUniqueTarget(string s){return s.Contains("USDJPY");}
 }
 public class ConstantCurrency { public static int getColor(string s){return s=="USD"?1:2;} }
 public static bool failWidth;
 public static int measurements;
 public bool SymbolInfoString(string name,int prop,ref string value){value=prop==1?"USD":"JPY";return true;}
 public bool TextSetFont(string font,int size){return true;}
 public bool TextGetSize(string s,ref uint w,ref uint h){measurements++;w=(uint)s.Length*10;return !failWidth;}
 public string IntegerToString(int i){return i.ToString();}
 public string StringSubstr(string s,int start){return s.Substring(start);}
 public string StringSubstr(string s,int start,int length){return s.Substring(start,length);}
 public int StringFind(string s,string piece){return s.IndexOf(piece);}
 public int StringLen(string s){return s.Length;}
""" + "}\n" + label_states(DRAW / "Info/DrawInfoLabels.mqh") + production("DrawLabelCheckSchedule") + production("DrawInfoLabels") + "".join(production(name) for name in classes)
    layout = production("DrawZigZagElliotInfoLayout")
    layout = layout.replace("    static int ", "    public static int ")
    layout = layout.replace("    static bool isCompact", "    public static bool isCompact")
    fixture += layout.replace("    static void configure", "    public static void configure")
    fixture += r"""
public class Fixture:Api {
 DrawInfoLabels view=new DrawInfoLabels();
 public string Run(){
  view.configure(280,"font");
""" + program + r"""
  return "PASS";
 }
}"""
    return run_csharp(fixture + layer_order_fixture(), "(New-Object Fixture).Run()")


class ChartInfoTests(unittest.TestCase):
    def test_rate_checks_precede_creation_and_repair(self):
        self.assertIn("PASS", exercise(r"""
  var rate=new TodayRate();var today=new DrawTodayRate();var symbol=new DrawSymbolName();
  Action collect=()=>{
    view.beginLabelChecks(false);
    symbol.draw(view,"xUSDJPY.a","font");
    today.draw(view,"M5",rate);
  };
  string high=prefix+"High",low=prefix+"Low";
  collect();
  Check(finds==13 && labels.Count==0 && writes==0,"all initial probes precede the first creation");
  view.endLabelChecks();
  Check(labels.Count==13 && labels[high]=="152.100" && labels[low]=="151.900","initial writes");
  labels.Remove(high);labels.Remove(low);view.noticeDeletion(high);view.noticeDeletion(low);
  finds=writes=0;allowCheck=false;collect();
  Check(finds==2 && writes==0 && labels.Count==11,"deletion recovery ignores periodic budget");
  failText=true;view.endLabelChecks();
  Check(labels.Count==13 && labels[high]=="" && labels[low]=="","both writes attempted");
  failText=false;finds=writes=0;collect();
  Check(finds==2 && writes==0,"retry checks existing objects before restoring properties");
  view.endLabelChecks();
  Check(labels[high]=="152.100" && labels[low]=="151.900","retry succeeds without duplicate creation");
  finds=writes=0;collect();view.endLabelChecks();
  Check(finds==0 && writes==0,"stable group remains idle");
  labels.Remove(high);view.noticeDeletion(high);failCreate=high;
  collect();view.endLabelChecks();Check(!labels.ContainsKey(high),"failed creation stays pending");
  failCreate="";collect();view.endLabelChecks();
  Check(labels[high]=="152.100" && finds==2,"missing label creation retried");
  view.clear();collect();view.clear();view.endLabelChecks();
  Check(labels.Count==0,"cleanup discards pending writes");
  Util.tester=true;view=new DrawInfoLabels();view.configure(280,"font");collect();
  Check(labels.Count==13,"tester keeps immediate updates");view.endLabelChecks();
""", ["DrawSymbolName", "DrawTodayRate"]))

    def test_compact_layout_keeps_full_dates_across_year_boundary(self):
        self.assertIn("PASS", exercise(r"""
  DrawZigZagElliotInfoLayout.configure(true);
  Check(DrawZigZagElliotInfoLayout.getXDistance(0)==245 && DrawZigZagElliotInfoLayout.getXDistance(20)==260,"margin");
  Check(DrawZigZagElliotInfoLayout.getButtonWidth()==76 && DrawZigZagElliotInfoLayout.getButtonGap()==6,"button row");
  var chart=new DrawChartInfo();var market=new MarketContext();var rate=new TodayRate();
  var time=new TradeTimeInfo{jstTime="2027/01/01 06:59:59",serverTime="2026/12/31 23:59:59"};
  Action render=()=>{chart.drawTodayRate(market,rate);chart.drawTime(time,21,20);};
  chart.configure(5,"font");render();
  Check(labels[prefix+"JstTitle"]=="JST" && labels[prefix+"ServerTitle"]=="SRV","clock titles");
  Check(labels[prefix+"SysdateJST"]==time.jstTime && labels[prefix+"SysdateGMT"]==time.serverTime,"full timestamps");
  Check(labels[prefix+"ServerOffset"].Contains("SRV = JST -7h") && tops[prefix+"ServerOffset"]<tops[prefix+"SysdateJST"],"offset heading");
  Check(positions[prefix+"SysdateJST"]==205 && positions[prefix+"SysdateGMT"]==205 && sizes[prefix+"SysdateGMT"]==13,"time column");
  Check(tops[prefix+"SysdateJST"]+19==tops[prefix+"SysdateGMT"] && tops[prefix+"SysdateGMT"]+19==tops[prefix+"execTime"]
    && tops[prefix+"execTime"]+19<=DrawZigZagElliotInfoLayout.getProcessingTop(),"clock rows");
  Check(sizes[prefix+"TodayRateSymbol1"]<sizes[prefix+"TodayRateTimeFrame"] && sizes[prefix+"High"]==20,"long symbol and price");
  Check(positions[prefix+"High"]==117 && positions[prefix+"DiffTitle"]==111,"price columns");
  writes=0;render();Check(writes==0,"compact cache");
  DrawZigZagElliotInfoLayout.configure(false);chart.configure(5,"font");render();
  Check(DrawZigZagElliotInfoLayout.getButtonWidth()==88 && DrawZigZagElliotInfoLayout.getButtonGap()==8,"standard buttons");
  Check(positions[prefix+"TodayRateSymbol1"]==275 && sizes[prefix+"TodayRateSymbol1"]==30,"standard title");
  Check(labels[prefix+"SysdateJST"]==time.jstTime+" JST" && labels[prefix+"ServerOffset"]=="(-7h)","standard clock");
  DrawZigZagElliotInfoLayout.configure(true);chart.configure(5,"font");render();
  Check(positions[prefix+"High"]==117 && sizes[prefix+"TodayRateSymbol1"]<30 && labels[prefix+"SysdateJST"]==time.jstTime,"compact restored");
""", ["UpdateTimingStats", "DrawUpdateTiming", "DrawTradeTime", "DrawTodayRate", "DrawSymbolName", "DrawChartInfo"]))

    def test_combined_display_and_cleanup(self):
        self.assertIn("PASS", exercise(r"""
  labels["other"]="untouched";
  var chart=new DrawChartInfo();var market=new MarketContext();var rate=new TodayRate();
  var time=new TradeTimeInfo();
  Action render=()=>{chart.drawTodayRate(market,rate);chart.drawTime(time,21,20);};
  chart.configure(10,"font");clockReads=0;render();
  Check(clockReads==2,"one clock read per group for 19 labels");
  Check(labels.Count==20 && positions[prefix+"TodayRateSymbol1"]==280,"all 19 labels");
  int count=measurements;writes=0;render();
  Check(writes==0 && count==measurements,"unchanged");
  now=6000;finds=0;writes=0;
  labels.Remove(prefix+"High");labels.Remove(prefix+"ServerTitle");
  rate.diffLabel="25";render();
  Check(finds==6 && labels[prefix+"Diff"]=="25" && !labels.ContainsKey(prefix+"High"),"diff and offset slot, immediate value");
  finds=0;render();Check(finds==7,"symbol, timeframe and clock slot");
  finds=0;render();Check(finds==6 && labels.ContainsKey(prefix+"High") && labels.ContainsKey(prefix+"ServerTitle"),"price and clock title repair");
  chart.configure(40,"font");render();
  Check(positions[prefix+"TodayRateSymbol1"]==310 && positions[prefix+"High"]==188
    && positions[prefix+"SysdateJST"]==280,"layout refresh");
  chart.updateTimingStatus(new UpdateTimingStats(),20,2000);
 string badge=prefix+"Correction";
 chart.drawCorrection("補正 H4+H1 ▼→▲");
 Check(labels[badge]=="補正 H4+H1 ▼→▲" && colors[badge]==clrOrange && positions[badge]==330,"paired badge");
 writes=0;chart.drawCorrection("補正 H4+H1 ▼→▲");Check(writes==0,"unchanged badge");
 labels.Remove(badge);chart.noticeDeletion(badge);chart.drawCorrection("元（補正 H4+H1 ▼→▲）");
 Check(labels[badge].StartsWith("元"),"restore selected mode");
 chart.drawCorrection("");Check(!labels.ContainsKey(badge),"expired");
 finds=0;chart.drawCorrection("");Check(finds==0,"no repeated lookup");
 chart.drawCorrection("補正 H1 ▲→▼");
  chart.clear();chart.clear();
  Check(labels.Count==1 && labels["other"]=="untouched","scoped repeat cleanup");
  render();
  Check(labels.Count==20 && measurements>count && labels[prefix+"execTime"]=="[21ms]<20s>","fresh state");
""", ["UpdateTimingStats", "DrawUpdateTiming", "DrawTradeTime", "DrawTodayRate", "DrawSymbolName", "DrawChartInfo"]))

    def test_clock_checks_precede_writes_and_only_changed_values_are_applied(self):
        self.assertIn("PASS", exercise(r"""
  var clock=new DrawTradeTime();var time=new TradeTimeInfo();
  clock.reset();
  Action collect=()=>{view.beginLabelChecks(true);clock.draw(view,time,35,20);};
  collect();
  Check(finds==6 && writes==0 && labels.Count==0,"clock checks before creation");
  view.endLabelChecks();
  string name=prefix+"SysdateJST";
  Check(labels.Count==6 && labels[name]==time.jstTime+" JST","clock flush");
  time.jstTime="changed";writes=0;
  collect();Check(writes==0 && labels[name]!="changed JST","defer text");
  view.endLabelChecks();Check(writes==1 && labels[name]=="changed JST","only changed value");
  labels.Remove(name);view.noticeDeletion(name);finds=writes=0;
  collect();Check(finds==1 && writes==0,"immediate recovery check");
  view.endLabelChecks();Check(labels[name]=="changed JST","recreated clock");
""", ["UpdateTimingStats", "DrawUpdateTiming", "DrawTradeTime"]))

    def test_analysis_clock_and_timer_only_update(self):
        self.assertIn("PASS", exercise(r"""
  var clock=new DrawTradeTime();var time=new TradeTimeInfo();
  clock.reset();clock.draw(view,time,35,20);
  Check(labels[prefix+"SysdateJST"]==time.jstTime+" JST" && labels[prefix+"SysdateGMT"]==time.serverTime,"clock");
  Check(labels[prefix+"ServerOffset"]=="(-7h)" && tips[prefix+"SysdateGMT"].Contains("JST -7時間"),"offset");
  Check(labels[prefix+"execTime"]=="[35ms]<20s>" && labels.Count==6,"no diagnostics");
  time.jstTime="changed";writes=0;
  clock.updateTimingStatus(view,new UpdateTimingStats(),20,1000);
  Check(labels[prefix+"SysdateJST"]=="2026/12/15 03:00:00 JST" && writes==2,"timer updates only execution label");
  Check(labels[prefix+"execTime"]=="[35ms]<20s> 更新--","last execution retained");
  time.jstOffsetHour=-1;clock.draw(view,time,12,10);
  Check(labels[prefix+"ServerOffset"]=="(+1h)" && labels[prefix+"execTime"]=="[12ms]<10s> 更新--","next analysis");
""", ["UpdateTimingStats", "DrawUpdateTiming", "DrawTradeTime"]))

    def test_clock_checks_and_repair(self):
        self.assertIn("PASS", exercise(r"""
  var clock=new DrawTradeTime();var time=new TradeTimeInfo();
  Action render=()=>clock.draw(view,time,35,20);
  clock.reset();render();
  Check(finds==6,"initial");
  writes=0;
  for(int i=0;i<49;i++){now+=100;render();}
  Check(finds==6 && writes==0,"unchanged redraws");
  time.jstTime="new";render();
  Check(labels[prefix+"SysdateJST"]=="new JST" && writes==1 && finds==6,"immediate text");
  labels.Remove(prefix+"JstTitle");now=6000;render();
  Check(labels[prefix+"JstTitle"]=="分析" && finds==12,"scheduled restore");
  failText=true;time.serverTime="retry";render();failText=false;render();
  Check(labels[prefix+"SysdateGMT"]=="retry" && finds==13,"retry failed label only");
  labels.Remove(prefix+"ServerOffset");now=1;render();
  Check(labels.ContainsKey(prefix+"ServerOffset") && finds==19,"clock reversed");
  Util.tester=true;view=new DrawInfoLabels();render();labels.Remove(prefix+"SysdateGMT");render();
  Check(labels[prefix+"SysdateGMT"]=="retry" && finds==31,"tester checks");
""", ["UpdateTimingStats", "DrawUpdateTiming", "DrawTradeTime"]))

    def test_processing_time_batch_and_repair(self):
        self.assertIn("PASS", exercise(r"""
  var panel=new DrawProcessingTime();var stats=new ProcessingTimeStats();
  string name="fixed-ZigZagElliotProcessingTime";
  Check(panel.initialize(200,"font") && finds==2 && clockReads==1,"shared clock");
  Check(DrawLayerOrder.take(),"initial timing order");
  writes=0;clockReads=0;stats.value=9;
  panel.beginUpdateBatch();panel.updateRow(processingGmma,stats);panel.updateRow(processingAnalysis,stats);
  Check(writes==0 && clockReads==0,"batch");
  Check(panel.endUpdateBatch(true) && writes==0 && clockReads==0,"tick batches record only");
  Check(panel.endUpdateBatch() && clockReads==1 && finds==2,"one timestamp");
  string tip=tips[name+0];
  Check(tip==tips[name+1] && tip.Contains("GMMA 9.0") && labels[name+1].Contains("9.0"),"new values");
  writes=0;now=5999;panel.endUpdateBatch();Check(writes==0 && finds==2,"no change");
  now=6000;panel.endUpdateBatch();Check(finds==2 && skipped>=2,"stable labels skip five-second audit");
  Check(!DrawLayerOrder.take(),"values keep order");
  labels.Remove(name+0);now=16000;panel.endUpdateBatch();
  Check(finds==3 && tips[name+0]==tip && labels.ContainsKey(name+0),"header repaired");
  Check(DrawLayerOrder.take(),"timing repair restores order");
  now=17000;panel.endUpdateBatch();Check(finds==4,"row audit follows header");
  labels.Remove(name+1);panel.noticeDeletion(name+1);now=17001;panel.endUpdateBatch();
  Check(finds==5 && labels.ContainsKey(name+1),"deleted row restored before next audit");
  stats.value=10;failText=true;Check(!panel.updateRow(processingAnalysis,stats),"write failure");
  failText=false;Check(panel.endUpdateBatch() && finds==6 && labels[name+1].Contains("10.0"),"row retry");
  panel.clear();panel.initialize(200,"font");
  Check(!tips[name+0].Contains("GMMA 9.0"),"reset tooltip");
  panel.clear();Util.tester=true;panel=new DrawProcessingTime();panel.initialize(200,"font");
  labels.Remove(name+1);panel.updateRow(processingAnalysis,stats);
  Check(labels.ContainsKey(name+1),"tester restore");
""", ["DrawProcessingTime"]))

    def test_today_rate_jpy_hide_retry_and_return(self):
        self.assertIn("PASS", exercise(r"""
  var today=new DrawTodayRate();var rate=new TodayRate();
  string value=prefix+"DiffJpy",title=value+"Title";
  today.reset();today.draw(view,"H1",rate);
  Check(labels[prefix+"TodayRateTimeFrame"]=="H1" && labels[prefix+"High"]=="152.100"
    && labels[prefix+"Low"]=="151.900" && labels[prefix+"Diff"]=="20","high/low");
  Check(labels[value]=="42" && labels[title]=="D Jpy:" && positions[value]==348,"JPY");
  failDelete=title;rate.diffJpy=0;today.draw(view,"H1",rate);
  Check(!labels.ContainsKey(value) && labels.ContainsKey(title),"partial delete");
  failDelete="";today.draw(view,"H1",rate);Check(!labels.ContainsKey(title),"retry");
  finds=0;today.draw(view,"H1",rate);Check(finds==0,"no repeated delete or same-tick probes");
  rate.diffJpy=18;rate.diffJpyLabel="18";today.draw(view,"M5",rate);
  Check(labels[value]=="18" && labels[title]=="D Jpy:" && labels[prefix+"TodayRateTimeFrame"]=="M5","return");
""", ["DrawTodayRate"]))

    def test_diagnostics_survive_idle_and_reset(self):
        self.assertIn("PASS", exercise(r"""
  var timing=new DrawUpdateTiming();var stats=new UpdateTimingStats();
  string key=prefix+"execTime";
  timing.reset();timing.update(view,stats,20,1000);
  Check(labels[key]=="[--ms]<20s> 更新--" && tips[key].Contains("未試行"),"no attempts");
  timing.capture(25);stats.beginAttempt(1100,1200,20,100000);stats.finishAttempt(1300,25000,true,"READY");
  timing.update(view,stats,20,1400);
  Check(labels[key]=="[25ms]<20s> 更新0s前" && tips[key].Contains("成功 READY 25.0ms"),"success");
  string previous=tips[key];writes=0;timing.update(view,stats,20,4300);
  Check(labels[key]=="[25ms]<20s> 更新3s前" && tips[key]==previous && writes==1,"idle");
  stats.recordTimer(4500,4510,10000,3000,false);timing.update(view,stats,20,4510);
  Check(tips[key].Contains("前回Timer(待機) 全体10.0") && tips[key].Contains("READY"),"timer only");
  timing.update(view,stats,10,4600);Check(tips[key].Contains("設定10s"),"new interval");
  timing.reset();timing.draw(view,10);Check(labels[key]=="[--ms]<10s>" && tips[key]=="","reset");
""", classes=["UpdateTimingStats", "DrawUpdateTiming"]))

    def test_symbol_parts_colors_and_measurement_retry(self):
        self.assertIn("PASS", exercise(r"""
  var symbol=new DrawSymbolName();
  string key=prefix+"TodayRateSymbol";
  failWidth=true;symbol.draw(view,"xUSDJPY.a","font");
  Check(labels[key]=="xUSDJPY.a [G]" && colors[key]==clrGold,"fallback");
  failWidth=false;symbol.draw(view,"xUSDJPY.a","font");
  Check(labels[key]=="x" && labels[key+1]=="USD" && labels[key+2]=="JPY" && labels[key+3]==".a [G]","parts");
  Check(colors[key+1]==1 && colors[key+2]==2 && positions[key+2]==520,"currency layout");
  int previous=measurements;symbol.draw(view,"xUSDJPY.a","font");
  Check(previous==measurements,"reuse");
  symbol.draw(view,"OTHER","font");
  Check(labels[key]=="OTHER" && labels[key+1]==" " && labels[key+3]==" ","unmatched");
""", ["DrawSymbolName"]))

    def test_diff_updates_and_repair(self):
        self.assertIn("PASS", exercise(r"""
  string key=prefix+"execTime";
  Action<string> draw=text=>view.update(infoExecTime,"execTime",5,14,text,0,224,"tip",0,true);
  draw("a");Check(labels[key]=="a" && tips[key]=="tip" && finds==1,"initial");
  writes=0;now=5999;draw("a");Check(writes==0 && finds==1,"reuse");
  labels.Remove(key);now=6000;draw("a");Check(labels[key]=="a" && finds==2,"repair at 5s");
  failText=true;draw("b");failText=false;draw("b");
  Check(labels[key]=="b" && finds==3,"retry immediately");
  view.configure(310,"font");draw("b");Check(positions[key]==590,"move");
  now=1;labels.Remove(key);draw("b");Check(labels[key]=="b","clock reset");
  labels["fixed-other"]="untouched";view.clear();
  Check(labels.Count==1 && labels.ContainsKey("fixed-other"),"clear scope");
  draw("c");Check(labels[key]=="c","reset");
"""))

    def test_stable_title_price_and_clock_have_distinct_audit_intervals(self):
        self.assertIn("PASS", exercise(r"""
  Action render=()=>{
   view.update(infoTimeFrame,"TimeFrame",5,14,"M5",0,10);
   view.update(infoHighTitle,"HighTitle",5,14,"H",0,20);
   view.update(infoHigh,"High",5,14,"1.2",0,30);
   view.update(infoExecTime,"execTime",5,14,"t",0,40);
  };
  render();now=6000;render();Check(finds==8,"first confirmation");
  now=21000;render();Check(finds==9,"clock");
  now=36000;render();Check(finds==11,"clock and price");
  now=66000;render();Check(finds==15,"all labels");
  string name=prefix+"TimeFrame";labels.Remove(name);view.noticeDeletion(name);render();
  Check(finds==16 && labels[name]=="M5","title deletion bypasses delay");
"""))

    def test_delete_subscription_keeps_periodic_fallback_and_immediate_repair(self):
        self.assertIn("PASS", exercise(r"""
  DrawLabelCheckSchedule.setDeleteEvents(true);
  Action render=()=>view.update(infoHighTitle,"HighTitle",5,14,"H",0,20);
  render();now=6000;render();now=66000;render();
  Check(finds==2,"skip stable title");
  string title=prefix+"HighTitle";labels.Remove(title);now=186000;render();
  Check(finds==3 && labels[title]=="H","periodic fallback");
  labels.Remove(title);view.noticeDeletion(title);render();
  Check(finds==4 && labels[title]=="H","notice repair");
  var panel=new DrawProcessingTime();panel.initialize(200,"font");
  string header="fixed-ZigZagElliotProcessingTime0";
  now+=15000;panel.endUpdateBatch();Check(finds==7,"only the changing row is due");
  labels.Remove(header);panel.noticeDeletion(header);panel.endUpdateBatch();
  Check(finds==8 && labels.ContainsKey(header),"header notification");
  now+=15000;panel.endUpdateBatch();Check(finds==9,"second row audit");
  now+=44999;panel.endUpdateBatch();Check(finds==9,"stable row with notifications");
  now++;panel.endUpdateBatch();Check(finds==10,"delayed backup audit");
  DrawLabelCheckSchedule.setDeleteEvents(false);
  Check(DrawLabelCheckSchedule.fixedInterval(60000)==60000,"legacy fallback");
  Check(DrawLabelCheckSchedule.valueInterval(15000)==15000,"value fallback");
  DrawLabelCheckSchedule.setDeleteEvents(true);
  Check(DrawLabelCheckSchedule.valueInterval(15000)==45000 && DrawLabelCheckSchedule.valueInterval(30000)==90000,"stable label audit");
 DrawChartActivity.back=true;
 Check(DrawLabelCheckSchedule.valueInterval(15000)==90000 && DrawLabelCheckSchedule.valueInterval(30000)==180000,"stable background audit");
 DrawChartActivity.back=false;
""", ["DrawProcessingTime"]))

    def test_stable_interval_delete_notice_and_partial_hide(self):
        self.assertIn("PASS", exercise(r"""
  Action<string> render=text=>view.update(infoHigh,"High",5,14,text,0,224);
  render("a");now=6000;render("a");now=11000;render("b");
  string key=prefix+"High";
  Check(finds==2 && labels[key]=="b","no extra probe on changed text");
  now=21000;render("c");Check(finds==2 && labels[key]=="c","price updates before audit");
  now=36000;render("c");Check(finds==3,"stable price interval");
  labels.Remove(key);view.noticeDeletion("other");render("c");Check(finds==3,"other owner");
  view.noticeDeletion(key);render("c");Check(finds==4 && labels[key]=="c","restore on notice");
  view.remove(infoHigh,"High");int checkedOnce=finds;view.remove(infoHigh,"High");
  Check(finds==checkedOnce && !labels.ContainsKey(key),"already hidden");
  render("d");Check(labels[key]=="d","show again");
"""))

    def test_audit_delay_does_not_suppress_values_or_repair(self):
        self.assertIn("PASS", exercise(r"""
  allowCheck=false;
  Action<string> render=text=>view.update(infoHigh,"High",5,14,text,0,224);
  render("a");now=6000;render("b");string key=prefix+"High";
  Check(finds==1 && labels[key]=="b","only periodic probe deferred");
  labels.Remove(key);view.noticeDeletion(key);render("b");
  Check(finds==2 && labels[key]=="b","deletion bypasses budget");
  now=12000;render("c");allowCheck=true;render("c");
  Check(finds==3 && labels[key]=="c","deferred probe retries");
"""))

    def test_label_slots(self):
        source = (DRAW / "Info/DrawInfoLabels.mqh").read_text(encoding="utf-8-sig")
        names = re.search(r"enum ElliotInfoLabelIndex\s*\{([^}]+)\}", source)[1]
        self.assertEqual([x.strip() for x in names.split(",")], [
            "infoJst", "infoServer", "infoExecTime", "infoSymbolPrefix",
            "infoHigh", "infoLow", "infoDiff", "infoDiffJpy", "infoTimeFrame",
            "infoHighTitle", "infoLowTitle", "infoDiffTitle", "infoDiffJpyTitle",
            "infoJstTitle", "infoServerTitle", "infoServerOffset", "infoSymbolBase",
            "infoSymbolQuote", "infoSymbolSuffix", "infoCorrection", "infoLabelCount",
        ])
        self.assertIn("DrawInfoLabelState labels[infoLabelCount]", source)
        for name in ("DrawTodayRate", "DrawTradeTime", "DrawUpdateTiming", "DrawSymbolName"):
            source = (DRAW / "Info" / (name + ".mqh")).read_text(encoding="utf-8-sig")
            self.assertNotRegex(source, r"fromLabels\.update\(\d+")
        source = (DRAW / "Info/DrawSymbolName.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("{infoSymbolPrefix, infoSymbolBase, infoSymbolQuote, infoSymbolSuffix}", source)


if __name__ == "__main__":
    unittest.main()
