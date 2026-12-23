"""Exercise the production axis and countdown checks with a counted chart API."""
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import API
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

AXIS = (ROOT / "Include/Mstng/Indicator/JapanTimeAxisView.mqh").read_text(encoding="utf-8-sig")
AXIS = AXIS.replace("DrawSyncTiming::findObject", "ObjectFind")


class JapanTimeAxisChecks(unittest.TestCase):
    def test_view_reuse_requires_unchanged_bar_and_chart(self):
        from Common.test_chart_view_cache import chart_view_fixture
        body = method(AXIS, "canReuseAxisView").replace("::", ".")
        source = "using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n" + API + chart_view_fixture() + r'''
public class Axis:ChartViewApi {
 class Market {public string symbolName=_Symbol;public int timeFrame=_Period;}
 Market marketContext=new Market();
 bool scheduledChecks=true,timeAxisViewReady=true,timeAxisUpdatePending=false;
 long lastLatestBarTime=123,lastViewRevision;
 const int drawAuditStaggerSlots=3;
 ulong lastViewCheck=100,lastAxisCheck=100;
 bool due(bool fromForce,ulong fromNow,long fromRevision){''' + method(AXIS, 'isAxisCheckDue') + r'''}
 bool reuse(bool fromForce,ulong fromNow,long fromRevision){''' + body + r'''}
 public string Run(){
  lastViewRevision=DrawChartViewCache.getViewRevision();
  if(due(false,3099,lastViewRevision)||!due(false,3100,lastViewRevision)||!due(false,99,lastViewRevision)
     ||!due(true,101,lastViewRevision)||!due(false,101,lastViewRevision+1))throw new Exception("axis interval");
  if(due(false,4100,lastViewRevision)||!due(false,5100,lastViewRevision))throw new Exception("marker slot and overdue recovery");
  timeAxisUpdatePending=true;
  if(!due(false,101,lastViewRevision))throw new Exception("immediate retry");
  timeAxisUpdatePending=false;
  using(var scope=new DrawChartViewCache()){
   if(!reuse(false,5099,lastViewRevision)||reuse(false,5100,lastViewRevision)||reuse(false,99,lastViewRevision))
    throw new Exception("five-second limit and clock rollback");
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
  public bool isUsed=true,isReady=true;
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
 Item[] timeAxisObjects=new Item[5];
 const int CORNER_RIGHT_LOWER=3;
 int chartId=0,nextAxisCheck=0,remainingXDistance=10,fontColor=1,remainingFontSize=9;
 bool scheduledChecks=false,remainingLabelReady=false,remainingTimeUpdateSucceeded=false,remainingTimeDataReady=true;
 string remainingObjectName="clock",remainingLabelText="",fontFace="Arial";
 ulong now=1,lastRemainingCheck=0;
 ulong GetTickCount64(){return now;}
 int getRemainingSeconds(){return (int)(now/1000);}
 string formatRemainingTime(int seconds){return seconds.ToString();}
 void enableScheduledChecks(){''' + method(AXIS, 'enableScheduledChecks') + r'''}
 bool isRemainingCheckDue(ulong fromNow){''' + method(AXIS, 'isRemainingCheckDue') + r'''}
 bool ready(bool fromCheckExistence){''' + method(AXIS, 'areTimeAxisObjectsReady') + r'''}
 void tick(){remainingTimeUpdateSucceeded=false;''' + method(AXIS, 'updateRemainingTimeLabel') + r'''}
 public string Run(){
  for(int i=0;i<5;i++){
   timeAxisObjects[i]=new Item{objectName=i.ToString()};
   ObjectCreate(0,i.ToString(),OBJ_LABEL,0,0,0);
  }
  if(!ready(true)||finds!=5)throw new Exception("standalone checks all");
  enableScheduledChecks();finds=0;Objects.Remove("4");
  if(!ready(true)||!ready(true)||ready(true)||finds!=5)throw new Exception("rotation");
  if(timeAxisObjects[4].isReady)throw new Exception("missing element must be rebuilt even when properties match");
  label(1,10,"JST");line(1,3,4,1);finds=0;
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
  if(finds!=2||!Objects.ContainsKey("clock"))throw new Exception("repair at ten seconds");
  now=11000;if(!ready(true)||finds!=3)throw new Exception("resume axis check");
  now=1;tick();if(finds!=4)throw new Exception("clock rewind");
  now=2000;FailSetName="clock";FailSetProperty=OBJPROP_TEXT;tick();
  if(remainingLabelReady || remainingTimeUpdateSucceeded)throw new Exception("failed text write");
  FailSetName="";tick();if(finds!=5||!remainingLabelReady)throw new Exception("retry");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Axis).Run()"))
