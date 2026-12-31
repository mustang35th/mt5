"""Exercise the production axis and countdown checks with a counted chart API."""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import API
from Common.test_m5_observation_history_reader import ROOT, draw_sync_policy_fixture, method, run_csharp

AXIS = (ROOT / "Include/Mstng/Indicator/JapanTimeAxisView.mqh").read_text(encoding="utf-8-sig")
AXIS = AXIS.replace("DrawSyncTiming::findObject", "ObjectFind").replace("DrawAuditBudget::", "DrawAuditBudget.")
AXIS = re.sub(r'DrawWorkload::recordCheck\((axis\w+)\);', r'\1++;', AXIS)


class JapanTimeAxisChecks(unittest.TestCase):
    def test_append_requires_exact_overlap_including_previous_candle(self):
        body = method(AXIS, "canAppendAxisBar")
        source = r'''
using System;
public class Axis {
 long[] timeAxisBarTimes = {20,30,40,50};
 int ArraySize(long[] items){return items.Length;}
 bool append(long[] fromPrevious,int fromStart,int fromCount,long fromLatest){''' + body + r'''}
 public string Run(){
  long[] previous={10,20,30,40};
  if(!append(previous,1,4,50))throw new Exception("normal append");
  if(append(previous,0,4,50)||append(previous,1,3,50)||append(previous,1,4,60))
    throw new Exception("range mismatch");
  for(int i=0;i<3;i++){
    timeAxisBarTimes[i]++;
    if(append(previous,1,4,50))throw new Exception("changed history "+i);
    timeAxisBarTimes[i]--;
  }
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Axis).Run()"))

    def test_intraday_intervals_boundaries_and_line_styles(self):
        body = method(AXIS, "drawTimeLabels")
        self.assertLess(body.index("this.resolveIntradayInterval("), body.index("for (int i = startIndex;"))
        self.assertIn("this.drawIntradayTimeFrameMark(barTime, drawPrice, interval, previousBarTime)", body)
        source = r'''
using System;
public class Axis {
 const int PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=60,
           PERIOD_H4=240,PERIOD_D1=1440,PERIOD_W1=10080,PERIOD_MN1=43200;
 const string STYLE_SOLID="solid",STYLE_DOT="dot";
 string dayLineColor="day",verticalLineColor="normal";
 class Market {public int timeFrame;}
 Market marketContext=new Market();
 string trace;
 bool boundary;
 bool isTimeFrameOpenBar(long time,int frame){
  trace+="open:"+time+":"+frame;return boundary;
 }
 bool isFirstChartBarInTimeFrame(long time,int frame,long previous){
  trace+="first:"+previous+":"+time+":"+frame;return boundary;
 }
 void drawM1VerticalLine(long time){trace+=" M1:"+time;}
 void drawLowerTimeFrameVerticalLine(long time){trace+=" lower:"+time;}
 void drawVerticalLine(long time,string color,string style,int width){
  trace+=" "+color+"-"+style+"-"+width+":"+time;
 }
 void drawVerticalLine(long fromBarTime){''' + method(AXIS, "drawVerticalLine") + r'''}
 int selectInterval(int fromVisibleBars,int fromFirstMaxBars,int fromFirstInterval,
                    int fromSecondMaxBars,int fromSecondInterval,int fromThirdMaxBars,
                    int fromThirdInterval,int fromLastInterval){''' + method(AXIS, "selectInterval") + r'''}
 int resolveIntradayInterval(int fromChartFrame,int fromVisibleBars){
 ''' + method(AXIS, "resolveIntradayInterval") + r'''}
 void drawIntradayTimeFrameMark(long fromBarTime,double fromDrawPrice,int fromInterval,long fromPreviousBarTime){
 ''' + method(AXIS, "drawIntradayTimeFrameMark").replace("ENUM_TIMEFRAMES", "int") + r'''}
'''
        for label in ("MinuteTime", "Time", "FourHour", "Day", "Week", "Month"):
            source += f' void draw{label}Label(long time,double price){{trace+=" {label}:"+time+":"+price;}}\n'
        source += r'''
 void check(int frame,int min,int max,int interval,string rule,string line,string label){
  marketContext.timeFrame=frame;
  foreach(int bars in new int[]{min,max-1,max}){
   int selected=resolveIntradayInterval(frame,bars);
   if(selected!=interval)throw new Exception("interval "+frame+"/"+bars);
   foreach(bool hit in new bool[]{true,false}){
    trace="";boundary=hit;
    drawIntradayTimeFrameMark(123,45,selected,111);
    string expected=rule+":123:"+interval;
    if(hit)expected+=" "+line+":123 "+label+":123:45";
    if(trace!=expected)throw new Exception(frame+"/"+bars+" "+trace+" expected "+expected);
   }
  }
 }
 public string Run(){
  check(PERIOD_M1,1,180,PERIOD_M15,"open","M1","MinuteTime");
  check(PERIOD_M1,181,720,PERIOD_H1,"open","M1","Time");
  check(PERIOD_M1,721,2880,PERIOD_H4,"open","normal-solid-1","FourHour");
  check(PERIOD_M1,2881,5000,PERIOD_D1,"open","day-solid-1","Day");
  check(PERIOD_M5,1,180,PERIOD_H1,"open","lower","Time");
  check(PERIOD_M5,181,576,PERIOD_H4,"open","normal-solid-1","FourHour");
  check(PERIOD_M5,577,1728,PERIOD_D1,"open","day-solid-1","Day");
  check(PERIOD_M5,1729,5000,PERIOD_W1,"first:111","day-dot-1","Week");
  check(PERIOD_M15,1,192,PERIOD_H4,"open","normal-solid-1","FourHour");
  check(PERIOD_M15,193,672,PERIOD_D1,"first:111","day-dot-1","Day");
  check(PERIOD_M15,673,2016,PERIOD_W1,"first:111","day-dot-1","Week");
  check(PERIOD_M15,2017,5000,PERIOD_MN1,"first:111","day-dot-1","Month");
  check(PERIOD_H1,1,168,PERIOD_H4,"open","normal-dot-1","FourHour");
  check(PERIOD_H1,169,720,PERIOD_D1,"first:111","day-dot-1","Day");
  check(PERIOD_H1,721,2160,PERIOD_W1,"first:111","day-dot-1","Week");
  check(PERIOD_H1,2161,5000,PERIOD_MN1,"first:111","day-dot-1","Month");
  foreach(int frame in new int[]{30,PERIOD_H4,PERIOD_D1,PERIOD_W1,PERIOD_MN1}){
   if(resolveIntradayInterval(frame,100)!=PERIOD_CURRENT)throw new Exception("fallback "+frame);
  }
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Axis).Run()"))

    def test_view_reuse_requires_unchanged_bar_and_chart(self):
        from Common.test_chart_view_cache import chart_view_fixture
        body = method(AXIS, "canReuseAxisView").replace("::", ".")
        update = method(AXIS, "drawTimeLabels")
        preserve = update[update.index("if (!this.scheduledChecks || !deleteEvents || !unchangedRevision"):update.index("this.timeAxisUpdatePending = false;")]
        source = "using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n" + API + chart_view_fixture() + draw_sync_policy_fixture() + r'''
public class Axis:ChartViewApi {
 static bool background;
 new static class DrawChartActivity {public static bool behind(){return background;}public static bool minimized(){return false;}}
 class Market {public string symbolName=_Symbol;public int timeFrame=_Period;}
 Market marketContext=new Market();
 bool scheduledChecks=true,timeAxisViewReady=true,timeAxisUpdatePending=false,deleteEvents;
 long lastLatestBarTime=123,lastViewRevision;
 int stableAxisChecks,lastFirstVisibleBar=200,lastVisibleBars=170,lastTotalBars=1100;
 double lastDrawPrice=123.1;
 bool matchesAxisView(int fromFirst,int fromVisible,int fromTotal,long fromLatest,double fromPrice){
 ''' + method(AXIS, 'matchesAxisView') + r'''}
 void forceUpdate(bool unchangedRevision,bool hasVisibleRange,long latest,double price){
  bool sameView=matchesAxisView(200,170,1100,latest,price);
  ''' + preserve + r'''
  timeAxisViewReady=true;
 }
 ulong lastViewCheck=100,lastAxisCheck=100;
 bool due(bool fromForce,ulong fromNow,long fromRevision){''' + method(AXIS, 'isAxisCheckDue').replace('::', '.') + r'''}
 bool reuse(bool fromForce,ulong fromNow,long fromRevision){''' + body + r'''}
 public string Run(){
  lastViewRevision=DrawChartViewCache.getViewRevision();
  if(due(false,3099,lastViewRevision)||!due(false,3100,lastViewRevision)||!due(false,99,lastViewRevision)
     ||!due(true,101,lastViewRevision)||!due(false,101,lastViewRevision+1))throw new Exception("axis interval");
  if(due(false,4100,lastViewRevision)||!due(false,5100,lastViewRevision))throw new Exception("marker slot and overdue recovery");
  deleteEvents=true;
  if(due(false,10099,lastViewRevision)||!due(false,10100,lastViewRevision)||!due(false,99,lastViewRevision)
     ||!due(true,101,lastViewRevision)||!due(false,101,lastViewRevision+1))throw new Exception("event backup interval");
  stableAxisChecks=2;
  if(due(false,20099,lastViewRevision)||!due(false,20100,lastViewRevision)
     ||!due(true,101,lastViewRevision)||!due(false,101,lastViewRevision+1))throw new Exception("quiet interval and overrides");
  stableAxisChecks=4;forceUpdate(true,true,123,123.1);
  if(stableAxisChecks!=4)throw new Exception("periodic refresh retains completed audits");
  forceUpdate(false,true,123,123.1);
  if(stableAxisChecks!=0)throw new Exception("revision invalidates");
  stableAxisChecks=4;forceUpdate(true,true,124,123.1);
  if(stableAxisChecks!=0)throw new Exception("new bar invalidates");
  stableAxisChecks=4;forceUpdate(true,true,123,123.2);
  if(stableAxisChecks!=0)throw new Exception("price change invalidates");
  stableAxisChecks=4;
  if(due(false,30099,lastViewRevision)||!due(false,30100,lastViewRevision)||!due(false,99,lastViewRevision)
     ||!due(true,101,lastViewRevision)||!due(false,101,lastViewRevision+1))throw new Exception("stable interval and overrides");
  stableAxisChecks=6;
  if(due(false,60099,lastViewRevision)||!due(false,60100,lastViewRevision)||!due(false,99,lastViewRevision)
     ||!due(true,101,lastViewRevision)||!due(false,101,lastViewRevision+1))throw new Exception("one minute backup and overrides");
  deleteEvents=false;
  if(!due(false,3100,lastViewRevision))throw new Exception("no subscription restores normal interval");
  deleteEvents=true;background=true;
  if(due(false,101,lastViewRevision+1)||reuse(false,101,lastViewRevision+1))
   throw new Exception("revision must refresh layout without an early audit");
  if(!due(false,120100,lastViewRevision+1))throw new Exception("backup due despite repeated revisions");
  if(due(false,60100,lastViewRevision)||!due(false,120100,lastViewRevision)||!due(true,101,lastViewRevision))throw new Exception("background backup");
  background=false;
  deleteEvents=true;
  timeAxisUpdatePending=true;
  if(!due(false,101,lastViewRevision))throw new Exception("immediate retry");
  timeAxisUpdatePending=false;
  using(var scope=new DrawChartViewCache()){
   if(!reuse(false,30099,lastViewRevision)||reuse(false,30100,lastViewRevision))
    throw new Exception("front axis refresh");
   background=true;
   if(!reuse(false,60099,lastViewRevision)||reuse(false,60100,lastViewRevision))
    throw new Exception("background axis refresh");
   background=false;deleteEvents=false;
   if(!reuse(false,10099,lastViewRevision)||reuse(false,10100,lastViewRevision)||reuse(false,99,lastViewRevision))
    throw new Exception("ten-second limit and clock rollback");
   deleteEvents=true;
   if(reuse(true,101,lastViewRevision))throw new Exception("forced refresh");
   DrawChartViewCache.invalidate();
   if(reuse(false,101,DrawChartViewCache.getViewRevision()))throw new Exception("chart change");
   timeAxisUpdatePending=true;
   if(reuse(false,101,lastViewRevision))throw new Exception("retry");
   timeAxisUpdatePending=false;
   if(DrawChartViewCache.barTime(_Symbol,_Period,0)!=123||timeCalls!=1)throw new Exception("share series read");
  }
  latestValue=124;
  if(reuse(false,101,lastViewRevision))throw new Exception("new bar");
  scheduledChecks=false;latestValue=123;
  if(reuse(false,101,lastViewRevision))throw new Exception("standalone");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Axis).Run()"))

    def test_rotation_and_countdown(self):
        api = API.replace('return Objects.ContainsKey(name) ? 0 : -1;', 'finds++;return Objects.ContainsKey(name) ? 0 : -1;')
        api = api.replace('public class MqlApi {', 'public class MqlApi {public static int finds;')
        source = "using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n" + api + r'''
public class Axis:MqlApi {
 class Item {
  public bool isUsed=true,isReady=true,isLine,deletionPending;
  public string objectName,text;
  public double price;
  public int lineColor,lineStyle,lineWidth;
 }
 const int OBJ_TEXT=4,OBJ_VLINE=5,ANCHOR_CENTER=3,OBJPROP_STYLE=22,OBJPROP_WIDTH=23;
 int timeLabelFontSize=9;
 int getTimeAxisObjectIndex(long time,bool line){return line ? 1 : 0;}
 bool ObjectMove(long chart,string name,int point,long time,double price){return Objects.ContainsKey(name);}
 void label(long fromBarTime,double fromDrawPrice,string fromText){''' + method(AXIS, 'updateTimeLabel') + r'''}
 void line(long fromBarTime,int fromLineColor,int fromLineStyle,int fromLineWidth){
 ''' + method(AXIS[AXIS.rindex("    void drawVerticalLine("):], 'drawVerticalLine') + r'''}
 int stableAxisChecks,axisLineChecks,axisTextChecks,axisRemainingChecks,axisMissing,axisRestored;
 bool deleteEvents,remainingDeletionPending,timeAxisUpdatePending,timeAxisViewReady=true;
 string timeLabelPrefix="0",verticalLinePrefix="1";
 void notice(string fromName){''' + method(AXIS, 'noticeAxisDeletion') + r'''}
 Item[] timeAxisObjects=new Item[5];
 const int CORNER_RIGHT_LOWER=3;
 int chartId=0,nextAxisCheck=0,remainingXDistance=10,fontColor=1,remainingFontSize=9;
 bool scheduledChecks=false,remainingLabelReady=false,remainingTimeUpdateSucceeded=false,remainingTimeDataReady=true;
 string remainingObjectName="clock",remainingLabelText="",fontFace="Arial";
 const int auditAxisDeferred=1;
 class DrawAuditBudget {
  public static bool available=true;
  public static int checks;
  public bool allow(ulong time,int part){return available;}
  public static int find(long id,string name,bool periodic){if(periodic)checks++;return ObjectFind(id,name);}
 }
 DrawAuditBudget axisBudget=new DrawAuditBudget(),remainingBudget=new DrawAuditBudget();
 ulong now=1,lastRemainingCheck=0,lastAxisCheck=0,cost;
 ulong GetMicrosecondCount(){return (ulong)finds*cost;}
 ulong GetTickCount64(){return now;}
 int getRemainingSeconds(){return (int)(now/1000);}
 string formatRemainingTime(int seconds){return seconds.ToString();}
 void enableScheduledChecks(){''' + method(AXIS, 'enableScheduledChecks') + r'''}
 bool isRemainingCheckDue(ulong fromNow){''' + method(AXIS, 'isRemainingCheckDue') + r'''}
 bool ready(bool fromCheckExistence){''' + method(AXIS, 'areTimeAxisObjectsReady') + r'''}
 void tick(){remainingTimeUpdateSucceeded=false;''' + method(AXIS, 'updateRemainingTimeLabel') + r'''}
 public string Run(){
  for(int i=0;i<5;i++){
   timeAxisObjects[i]=new Item{objectName=i.ToString(),isLine=i==1};
   ObjectCreate(0,i.ToString(),OBJ_LABEL,0,0,0);
  }
  if(!ready(true)||finds!=5)throw new Exception("standalone checks all");
  enableScheduledChecks();finds=0;cost=5000;deleteEvents=true;
  DrawAuditBudget.available=false;
  if(!ready(true)||finds!=0||nextAxisCheck!=0||lastAxisCheck!=0)throw new Exception("defer without rotating or consuming deadline");
  DrawAuditBudget.available=true;
  if(!ready(true)||finds!=1||nextAxisCheck!=1||stableAxisChecks!=0)throw new Exception("slow audit stops after one");
  cost=0;
  if(!ready(true)||finds!=3||nextAxisCheck!=3||stableAxisChecks!=1)throw new Exception("resume without repeating");
  nextAxisCheck=0;finds=0;Objects.Remove("4");
  if(!ready(true)||stableAxisChecks!=2||!ready(true)||!ready(true)||ready(true)||finds!=5||stableAxisChecks!=0)throw new Exception("rotation");
  if(axisLineChecks!=2||axisTextChecks!=6||axisMissing!=1)throw new Exception("axis audit breakdown");
  if(timeAxisObjects[4].isReady)throw new Exception("missing element must be rebuilt even when properties match");
  deleteEvents=false;label(1,10,"JST");line(1,3,4,1);finds=0;
  label(1,10,"JST");line(1,3,4,1);
  if(finds!=0)throw new Exception("unchanged axis properties");
  label(1,11,"JST");line(1,3,4,2);
  if(finds!=2||timeAxisObjects[0].price!=11||timeAxisObjects[1].lineWidth!=2)throw new Exception("changed properties");
  Objects.Remove("0");Objects.Remove("1");nextAxisCheck=0;
  if(ready(true))throw new Exception("missing text");
  label(1,11,"JST");
  if(ready(true))throw new Exception("missing line");
  line(1,3,4,2);
  if(!Objects.ContainsKey("0")||!Objects.ContainsKey("1"))throw new Exception("restore unchanged objects");
  scheduledChecks=false;finds=0;label(1,11,"JST");line(1,3,4,2);
  if(finds!=2)throw new Exception("standalone must still check unchanged objects");
  scheduledChecks=true;
  Array.Resize(ref timeAxisObjects,1);finds=0;
  if(!ready(true)||finds!=1)throw new Exception("shorter array");
  timeAxisObjects[0].isReady=false;if(ready(false))throw new Exception("failed write");
  Array.Resize(ref timeAxisObjects,0);if(!ready(true))throw new Exception("empty array");
  finds=0;tick();now=10000;tick();
  if(finds!=1||remainingLabelText!="10"||!remainingTimeUpdateSucceeded)throw new Exception("text updates every tick");
  Objects.Remove("clock");now=10001;
  timeAxisObjects=new Item[]{new Item{objectName="0"}};
  if(!ready(true)||finds!=1)throw new Exception("countdown has priority");
  tick();
  if(axisRemainingChecks!=1||axisMissing!=4)throw new Exception("countdown versus initial create");
  if(finds!=2||!Objects.ContainsKey("clock"))throw new Exception("repair at ten seconds");
  now=11000;if(!ready(true)||finds!=3)throw new Exception("resume axis check");
  now=1;tick();if(finds!=4)throw new Exception("clock rewind");
  now=2000;FailSetName="clock";FailSetProperty=OBJPROP_TEXT;tick();
  if(remainingLabelReady || remainingTimeUpdateSucceeded)throw new Exception("failed text write");
  FailSetName="";tick();if(finds!=5||!remainingLabelReady)throw new Exception("retry");
  timeAxisObjects=new[]{new Item{objectName="0"},new Item{objectName="1",isLine=true}};
  notice("0");deleteEvents=true;
  for(int i=1;i<=7;i++){
   int prior=finds;
   if(!ready(true)||stableAxisChecks!=Math.Min(6,i))throw new Exception("successful axis checks capped at six");
   if(finds-prior!=(i<=2?2:1))throw new Exception("one object after two successful checks");
  }
  int beforeStable=finds;
  if(!ready(true)||finds!=beforeStable+1)throw new Exception("stable audit reads one object");
  notice("unknown");notice("1x");
  if(stableAxisChecks!=6)throw new Exception("ignore unrelated deletion");
  if(!timeAxisViewReady||timeAxisUpdatePending)throw new Exception("ignore unrelated deletes");
  finds=0;now=12000;tick();
  if(finds!=0||remainingLabelText!="12")throw new Exception("countdown without find");
  now=32000;tick();if(finds!=0||remainingLabelText!="32")throw new Exception("stable clock text without lookup");
  if(isRemainingCheckDue(61999)||!isRemainingCheckDue(62000))throw new Exception("stable clock deadline");
  stableAxisChecks=4;
  DrawAuditBudget.available=false;
  now=32000;tick();if(finds!=0||remainingLabelText!="32"||!remainingTimeUpdateSucceeded||lastRemainingCheck==now)
    throw new Exception("countdown text survives exhausted budget");
  int audits=DrawAuditBudget.checks;DrawAuditBudget.available=true;
  now=33000;tick();if(finds!=1||DrawAuditBudget.checks!=audits+1)throw new Exception("overdue countdown backup");
  DrawAuditBudget.available=false;
  Objects.Remove("clock");Objects.Remove("0");Objects.Remove("1");
  notice("clock");notice("clock");notice("0");notice("1");
  if(finds!=1||timeAxisViewReady||!timeAxisUpdatePending||remainingLabelReady||stableAxisChecks!=0)throw new Exception("event only invalidates");
  tick();label(1,11,"JST");line(1,3,4,2);
  if(finds!=4||axisRestored!=3||!Objects.ContainsKey("0")||!Objects.ContainsKey("1")||!Objects.ContainsKey("clock"))
    throw new Exception("restore on next draw");
  notice("0");notice("clock");tick();label(1,11,"JST");
  if(axisRestored!=3||remainingDeletionPending||timeAxisObjects[0].deletionPending)throw new Exception("stale notice");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Axis).Run()"))
