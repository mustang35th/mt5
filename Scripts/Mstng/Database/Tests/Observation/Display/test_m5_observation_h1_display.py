"""Exercise saved observations grouped by chart period and chart-only price-series access."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_chart_view_cache import direct_view_reads
from Common.test_m5_observation_history_reader import OBSERVATION_PERIOD_API
from Common.test_m5_observation_history_reader import ROOT, DRAWER, observation_drawer_source, extracted_methods, run_csharp, navigation_fixture, navigation_action_fixture, observation_limit_fixture


class M5ObservationH1Tests(unittest.TestCase):
    def test_visible_range_limits_and_invalid_chart_history(self):
        from Common.test_m5_observation_history_reader import method
        path = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Display/M5ObservationDisplayRange.mqh"
        source = path.read_text(encoding="utf-8-sig")

        def adapt(name):
            return direct_view_reads(method(source, name)).replace("datetime", "long").replace("NULL", "null")

        body = adapt("getVisibleRange").replace("first, last,", "ref first, ref last,", 1)
        body = body.replace("oldest, newest, fromTiming", "ref oldest, ref newest, fromTiming")
        body = body.replace("fromStart, fromEnd, fromLimited", "ref fromStart, ref fromEnd, ref fromLimited")
        fixture = r'''
using System;
public class Context {public string symbolName="USDJPY";public int timeFrame=5;}
public class RangeFixture {
 const int PERIOD_H1=16385,CHART_FIRST_VISIBLE_BAR=1,CHART_VISIBLE_BARS=2;
 int centerIndex;
 int iBarShift(string symbol,int period,long time,bool exact){return exact?centerIndex:-1;}
 long[] series;
''' + OBSERVATION_PERIOD_API + r'''
 const int observationPrepare=0,observationSeries=5,observationChartRange=6,observationVisibleBars=12;
 class Timing {public int phase;public void enter(int next,ulong time){phase=next;}}
 Timing fromTiming=new Timing();ulong GetMicrosecondCount(){return 0;}
 int total=3000,first=2500,visible=2501;long newest=900000,oldest=150000;
 int Bars(string symbol,int period){return total;}
 long ChartGetInteger(int chart,int key){return key==1 ? first : visible;}
 long iTime(string symbol,int period,int index){return series!=null ? series[index] : index==0 ? newest : oldest;}
 static int MathMin(int left,int right){return Math.Min(left,right);}
 static int MathMax(int left,int right){return Math.Max(left,right);}
 bool getVisibleRange(Context fromMarketContext,ref long fromStart,ref long fromEnd,ref bool fromLimited,long fromSelectedBar=0){
''' + body + r'''}
 bool readVisibleBars(Context fromMarketContext,ref int fromFirst,ref int fromLast,Timing fromTiming){
''' + adapt("readVisibleBars") + r'''}
 bool readVisibleBarTimes(Context fromMarketContext,int fromFirst,int fromLast,ref long fromOldest,ref long fromNewest,Timing fromTiming){
''' + adapt("readVisibleBarTimes") + r'''}
 long MathMin(long left,long right){return Math.Min(left,right);}
 long MathMax(long left,long right){return Math.Max(left,right);}
 bool resolveM5Range(long fromOldest,long fromNewest,ref long fromStart,ref long fromEnd,ref bool fromLimited,long fromSelectedBar=0){
''' + adapt("resolveM5Range") + r'''}
''' + observation_limit_fixture() + r'''
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var context=new Context();long start=0,end=0;bool limited=false;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && limited && end-start==600000 && end==900300,"M5 capped at 2000 slots");
  oldest=newest-1999*300;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && !limited && start==oldest,"exact M5 limit");
  first=1;visible=2;oldest=newest-300;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && !limited && start==oldest,"short range");
  Check(resolveM5Range(300,900000,ref start,ref end,ref limited,600) && limited && start==300 && end==600300,"early M5 in large range");
context.timeFrame=PERIOD_H1;first=2000;visible=2001;series=new long[2001];
for(int i=0;i<series.Length;i++)series[i]=9000000-i*3600;
Check(getVisibleRange(context,ref start,ref end,ref limited) && limited && end-start==2000*3600 && end==9003600,"H1 capped at 2000 openings");
first=1999;
Check(getVisibleRange(context,ref start,ref end,ref limited) && !limited && start==series[1999],"exact H1 limit");
series=null;
  Check(resolveM5Range(301,899,ref start,ref end,ref limited) && start==300 && end==900 && !limited,"M5 bounds align to M5 slots");
  context.timeFrame=1;oldest=3660;newest=3840;first=3;visible=4;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && start==3600 && end==3900,"M1 includes the M5 opening before the visible left edge");
  const long day=86400;
  context.timeFrame=16408;series=new long[]{20*day,19*day,18*day,17*day,16*day,13*day,12*day,11*day,10*day,9*day};
  first=9;visible=10;centerIndex=5;
  Check(getVisibleRange(context,ref start,ref end,ref limited,13*day) && !limited && start==9*day && end==21*day,"D1 ten trading days across weekend");
  centerIndex=9;
  Check(getVisibleRange(context,ref start,ref end,ref limited,9*day) && start==9*day && end==21*day,"oldest visible D1 always included");
  centerIndex=0;
  Check(getVisibleRange(context,ref start,ref end,ref limited,20*day) && start==9*day && end==21*day,"newest D1");
series=new long[2401];first=2400;visible=2401;centerIndex=1200;
for(int i=0;i<series.Length;i++)series[i]=(3000-i)*day;
Check(getVisibleRange(context,ref start,ref end,ref limited,series[1200]) && limited && start==series[2199] && end==series[200]+day,"centered D1 limit");
  series=null;first=1;visible=2;context.timeFrame=PERIOD_H1;
  total=0;Check(!getVisibleRange(context,ref start,ref end,ref limited),"no history");total=3000;
  first=-1;Check(!getVisibleRange(context,ref start,ref end,ref limited),"invalid first bar");first=1;
  visible=0;Check(!getVisibleRange(context,ref start,ref end,ref limited),"no visible bars");visible=2;
  oldest=0;Check(!getVisibleRange(context,ref start,ref end,ref limited),"missing oldest");
  oldest=newest+3600;Check(!getVisibleRange(context,ref start,ref end,ref limited),"reversed timestamps");
  Check(fromTiming.phase==observationPrepare,"early return restores preparation phase");
  fromTiming=null;oldest=newest-3600;
  Check(getVisibleRange(context,ref start,ref end,ref limited),"optional timing preserves range result");
  return "PASS range";
 }
}'''
        self.assertIn("PASS range", run_csharp(fixture, "(New-Object RangeFixture).Run()"))

    def test_bar_click_selection_and_line_follow_saved_time_without_markers(self):
        from Common.test_m5_observation_history_reader import record_search_fixture

        def production(name, methods):
            text = DRAWER.with_name(name + ".mqh").read_text(encoding="utf-8-sig")
            return extracted_methods(text, methods).replace("ENUM_TIMEFRAMES", "int")

        config = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotConfig.mqh").read_text(encoding="utf-8-sig")
        support = extracted_methods(config, ("supportsM5ObservationDisplay",)).replace("ENUM_TIMEFRAMES", "int")
        click = production("M5ObservationBarSelection", ("clickedBar", "findBar"))
        click = click.replace("DrawSyncTiming.inverse(0, fromX, fromY, window, clicked, price)",
                              "inverse(0, fromX, fromY, out window, out clicked, out price)")
        controller = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Display/M5ObservationDisplayController.mqh"
        actions = extracted_methods(controller.read_text(encoding="utf-8-sig"), ("onBarClick", "showBar", "syncSelectionLine", "selectRecord", "navigatePanel"))
        actions = actions.replace("ENUM_TIMEFRAMES", "int").replace("NULL", "null")
        label = production("M5ObservationSelectionTime", ("sync", "needsLayout", "formatTime", "create",
                                                          "hide", "remove", "reset", "noticeDeletion", "rowName", "setVisibility"))
        label = label.replace("center, ignored)", "out center, out ignored)")
        actions = actions.replace("M5ObservationHistoryStrength strength;", "var strength=new M5ObservationHistoryStrength();")
        source = r'''
using System;
public class M5ObservationSummary {
 public long barTime,captureTime,id;public int correctionTimeFrame;public string correctionState="";
}
public class Fixture {
 const int PERIOD_H1=16385,PERIOD_M1=1,PERIOD_M15=15,PERIOD_H4=16388,PERIOD_D1=16408,_Symbol=1;
 class ZigZagElliotConfig {''' + support + r'''}
''' + OBSERVATION_PERIOD_API + r'''
 static int window,conversions;
 static long clickedTime;
 static bool gap,failed;
 static bool inverse(long chart,int x,int y,out int sub,out long time,out double price){
  conversions++;sub=window;time=clickedTime;price=0;return !failed;
 }

 static int iBarShift(int symbol,int period,long time,bool exact){return gap||!exact?-1:1;}
 static int ArraySize<T>(T[] data){return data.Length;}
 class M5ObservationBarSelection {''' + click + r'''}
 class M5ObservationBarTarget {''' + production("M5ObservationBarTarget", ("targetTime",)) + r'''}
 const int OBJ_VLINE=1,OBJPROP_COLOR=2,OBJPROP_STYLE=3,OBJPROP_WIDTH=4,OBJPROP_RAY=5,
  OBJPROP_BACK=6,OBJPROP_SELECTABLE=7,OBJPROP_HIDDEN=8,OBJPROP_TOOLTIP=9,clrYellow=10,STYLE_DOT=11;
 const int OBJ_EDIT=12,OBJPROP_TIMEFRAMES=13,OBJ_NO_PERIODS=0,OBJ_ALL_PERIODS=1,OBJPROP_CORNER=14,
  CORNER_LEFT_UPPER=0,OBJPROP_ALIGN=15,ALIGN_CENTER=1,OBJPROP_READONLY=16,clrBlack=0,OBJPROP_BGCOLOR=17,
  OBJPROP_BORDER_COLOR=18,OBJPROP_FONTSIZE=19,OBJPROP_FONT=20,OBJPROP_TEXT=21,OBJPROP_XSIZE=22,
  OBJPROP_YSIZE=23,OBJPROP_XDISTANCE=24,OBJPROP_YDISTANCE=25,TERMINAL_SCREEN_DPI=26,
  CHART_WIDTH_IN_PIXELS=27,CHART_HEIGHT_IN_PIXELS=28,CHART_PRICE_MIN=29,CHART_PRICE_MAX=30,TIME_DATE=1,TIME_MINUTES=2;
 static int px=200,py=600,screenWidth=800,dpi=96,boxLeft,boxTop,boxWidth,boxHeight,layoutReads,timeCreates,timeDeletes,writes;
 static long revision;
 static string caption,serverCaption;
 static bool shown,serverShown,projectFailed;
 static int serverTop,serverLeft,serverWidth,textWrites;
 const string serverName="owned-SelectionTimeSvr";
 static int MathMax(int a,int b){return Math.Max(a,b);}
 static int MathMin(int a,int b){return Math.Min(a,b);}
 static double MathRound(double v){return Math.Round(v);}
 static int TerminalInfoInteger(int key){return dpi;}
 static string StringSubstr(string s,int start,int count=-1){return count<0?s.Substring(start):s.Substring(start,count);}
 static string TimeToString(long stamp,int format){return new DateTime(2026,12,29).AddSeconds(stamp).ToString("yyyy.MM.dd HH:mm");}
 static class TimeJapanUtil {public static long getJapanTime(long stamp){return stamp+7*3600;}}
 static class DrawChartViewCache {
  public static long getRangeRevision(){return revision;}
  public static int getInteger(int chart,int key,int sub){layoutReads++;return key==CHART_WIDTH_IN_PIXELS?screenWidth:py;}
  public static double getDouble(int chart,int key,int sub){return key==CHART_PRICE_MIN?100:101;}
 }
 static class DrawSyncTiming {
  public static bool project(int chart,int sub,long bar,double price,out int x,out int y){
   Check(bar==lineTime && sub==0,"same bar as selection");x=px;y=0;return !projectFailed;
  }
 }
 class SelectionTime {
  long bar,revision;bool[] created=new bool[2];bool visible;int drawnLeft,drawnTop,drawnWidth;
''' + label + r'''}
 SelectionTime selectionTime=new SelectionTime();
 static long lineTime;static int creates,moves,deletes;
 static bool ObjectCreate(int chart,string name,int type,int sub,long time,double price){
  if(name=="owned-SelectionTime"||name==serverName){Check(type==OBJ_EDIT&&sub==0,"main chart time");timeCreates++;return true;}
  Check(name=="owned-Selection" && type==OBJ_VLINE && sub==0,"owned main line");
  lineTime=time;creates++;return true;
 }
 static bool ObjectMove(int chart,string name,int point,long time,double price){lineTime=time;moves++;return true;}
 static bool ObjectDelete(int chart,string name){
  if(name==serverName){serverShown=false;timeDeletes++;return true;}
  if(name=="owned-SelectionTime"){shown=false;timeDeletes++;return true;}
  lineTime=0;deletes++;return true;
 }
 static bool ObjectSetInteger(int chart,string name,int prop,object value){
  if(name==serverName){
   writes++;
   if(prop==OBJPROP_XDISTANCE)serverLeft=(int)value;
   if(prop==OBJPROP_YDISTANCE)serverTop=(int)value;
   if(prop==OBJPROP_XSIZE)serverWidth=(int)value;
   if(prop==OBJPROP_TIMEFRAMES)serverShown=(int)value==OBJ_ALL_PERIODS;
   if(prop==OBJPROP_COLOR)Check((int)value==clrBlack,"server text");
   if(prop==OBJPROP_BGCOLOR)Check((int)value==clrYellow,"server background");
   if(prop==OBJPROP_FONTSIZE)Check((int)value==10,"server font size");
  }
  if(name=="owned-SelectionTime"){
   writes++;
   if(prop==OBJPROP_XDISTANCE)boxLeft=(int)value;
   if(prop==OBJPROP_YDISTANCE)boxTop=(int)value;
   if(prop==OBJPROP_XSIZE)boxWidth=(int)value;
   if(prop==OBJPROP_YSIZE)boxHeight=(int)value;
   if(prop==OBJPROP_TIMEFRAMES)shown=(int)value==OBJ_ALL_PERIODS;
   if(prop==OBJPROP_COLOR)Check((int)value==clrBlack,"text");
   if(prop==OBJPROP_BGCOLOR)Check((int)value==clrYellow,"background");
   if(prop==OBJPROP_FONTSIZE)Check((int)value==10,"font size");
  }
  return true;
 }
 static bool ObjectSetString(int chart,string name,int prop,string value){
  if(prop==OBJPROP_TEXT){writes++;textWrites++;if(name==serverName)serverCaption=value;else caption=value;}return true;
 }
 class Line {long drawnBar;
''' + production("M5ObservationSelectionLine", ("sync", "createLine", "noticeDeletion", "getDrawnBar")) + r'''}
 Line selectionLine=new Line();
 class Panel {
  public long time;public bool visible=true;public bool isVisible(){return visible;}
  public bool containsPoint(int x,int y){return x==10;}
  public bool isSavedObservationMode(){return time>0;}
  public long getSavedTime(){return time;}
 }
 Panel panel=new Panel();
 class Context {public string symbolName="USDJPY";public int timeFrame=5,digits=3;}
 Context marketContext=new Context();
 const int observationSelection=1,observationPrepare=0;
 class Timing {
  public bool active;
  public void begin(ulong tick,bool changed){Check(!active,"previous click closed");active=true;}
  public void enter(int phase,ulong tick){if(!active)return;}
 }
 Timing updateTiming=new Timing();
 ulong GetMicrosecondCount(){return 1;}
 bool finishBarClick(long bar,bool selected){Check(updateTiming.active,"click started");updateTiming.active=false;return selected;}
 class Correction {public int invalidated;public void invalidate(){invalidated++;}}
 Correction savedCorrection=new Correction();
 class DrawChartRedrawBatch {public static void request(int chart){}}
 string objectPrefix="owned-";
Fixture drawer;
const int observationStrength=3;object config=new object();
class ReadState {public long getLastKnownTime(){return 1234567;}}
ReadState readState=new ReadState();
class M5ObservationHistoryStrength {public long barTime;public void clear(){barTime=0;}}
class Strength {public long last;public bool update(object cfg,string symbol,long bar,long known,M5ObservationHistoryStrength strength){last=strength.barTime=bar;return true;}}
Strength strengthLoader=new Strength();
long invalidated;
void invalidateSavedPanel(long start,long end){Check(end==start+1,"selected only");invalidated=start;}
int navigationTarget(M5ObservationSummary[] rows,int direction){return direction<0?0:-1;}
 M5ObservationSummary[] records;
 void showRecord(M5ObservationSummary[] data,int index,int digits,M5ObservationHistoryStrength strength){
    panel.time=data[index].barTime;
    if(data[index].id>0)Check(strength.barTime==panel.time && strengthLoader.last==panel.time && invalidated==panel.time,"selected strength");
    else Check(strength.barTime==0,"no previous strength on missing observation");
}
 int loads;
 bool mixedYears=false;
 int firstYear=2027,selectedYear=2027;
 class DatabaseYear { public static int resolve(long bar,int year){return 0;} }
 bool discardInvalidSelection(){return false;}
 bool loadObservations(long bar){loads++;return bar==clickedTime/PeriodSeconds(marketContext.timeFrame)*PeriodSeconds(marketContext.timeFrame);}
 void redraw(){syncSelectionLine();}
 void redrawSelection(int index){Check(records[index].barTime==panel.time,"redraw uses selected index");redraw();}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public string Run(){
  drawer=this;
  records=new[]{new M5ObservationSummary{barTime=3600,id=1,captureTime=7010},
                new M5ObservationSummary{barTime=3900,id=2,captureTime=6990},
                new M5ObservationSummary{barTime=7200,id=0}};
  clickedTime=4199;
  Check(!onBarClick(10,100) && conversions==0,"panel");
  window=1;Check(!onBarClick(20,100),"subwindow");
  window=0;gap=true;Check(!onBarClick(20,100),"no chart bar");
  gap=false;failed=true;Check(!onBarClick(20,100),"conversion failed");
  Check(loads==0 && strengthLoader.last==0,"no DB access for invalid clicks");
  failed=false;Check(onBarClick(20,100) && loads==1 && panel.time==3900 && lineTime==3900,"M5 exact");
  Check(shown && serverShown && caption=="JST 12/29 08:05" && serverCaption=="SVR 12/29 01:05","same bar in two zones");
  Check(boxLeft+boxWidth/2==200 && serverLeft==boxLeft && serverWidth==boxWidth
   && boxTop+boxHeight==serverTop && serverTop+boxHeight==550,"centered pair");
  int before=writes;
  Check(onBarClick(20,400) && creates==1 && moves==0 && writes==before && layoutReads==2,"same bar at another height");
  revision++;syncSelectionLine();Check(writes==before,"unchanged geometry");
  px=1;revision++;syncSelectionLine();Check(boxLeft==0,"left edge");
  dpi=144;px=799;py=400;revision++;syncSelectionLine();
  Check(boxLeft+boxWidth==800 && boxWidth==192 && serverLeft==boxLeft && serverWidth==boxWidth
   && boxTop+boxHeight==serverTop && serverTop+boxHeight==350 && textWrites==2,"resize without reformatting");
  px=800;revision++;syncSelectionLine();Check(!shown && !serverShown,"outside chart");
  px=420;revision++;syncSelectionLine();Check(shown && serverShown && boxLeft+boxWidth/2==420 && timeCreates==2,"reuse after scroll");
  projectFailed=true;revision++;syncSelectionLine();Check(!shown && !serverShown,"hide stale time on failed projection");
  projectFailed=false;syncSelectionLine();Check(shown && serverShown && timeCreates==2,"retry");
  Check(!selectionTime.noticeDeletion(objectPrefix,"other-SelectionTime"),"foreign time");
  Check(selectionTime.noticeDeletion(objectPrefix,"owned-SelectionTime"),"repair time");
  syncSelectionLine();Check(timeCreates==3 && creates==1,"repair only JST");
  serverShown=false;serverCaption="";
  Check(selectionTime.noticeDeletion(objectPrefix,serverName),"repair server time");
  syncSelectionLine();Check(timeCreates==4 && creates==1 && serverShown && serverCaption=="SVR 12/29 01:05","repair only SVR");
  panel.time=23*3600+55*60;syncSelectionLine();
  Check(caption=="JST 12/30 06:55" && serverCaption=="SVR 12/29 23:55","JST crosses midnight");
  panel.time=3900;syncSelectionLine();moves=0;
  clickedTime=4200;Check(!onBarClick(20,100) && panel.time==3900 && moves==0,"no adjacent fallback");
  clickedTime=7200;Check(onBarClick(20,100) && lineTime==7200 && moves==1 && strengthLoader.last==3900 && invalidated==3900,"missing row skips strength");
  marketContext.timeFrame=PERIOD_H1;
  clickedTime=6900;Check(onBarClick(20,100) && panel.time==3600 && lineTime==3600,"exact H1 opening");
  records[1].captureTime=7020;
  Check(onBarClick(20,100) && panel.time==3600 && lineTime==3600 && moves==2,"later capture never replaces opening");
  clickedTime=10800;Check(!onBarClick(20,100) && panel.time==3600,"unloaded hour");
  marketContext.timeFrame=PERIOD_M1;
  clickedTime=4199;Check(onBarClick(20,100) && panel.time==3900 && lineTime==3900,"last second of M5 on M1");
  clickedTime=4200;Check(!onBarClick(20,100) && savedCorrection.invalidated==6,"M1 missing slot does not select previous");
  for(int minute=0;minute<10;minute++){
   clickedTime=3600+minute*60;
   long expected=minute<5 ? 3600 : 3900;
   Check(onBarClick(20,100) && panel.time==expected && lineTime==expected,"M1 selects the containing M5");
  }
  clickedTime=7380;Check(onBarClick(20,100) && panel.time==7200 && lineTime==7200,"M1 missing M5 placeholder");
  clickedTime=3900;Check(onBarClick(20,100) && panel.time==3900 && lineTime==3900,"M1 exact observation");
  marketContext.timeFrame=30;Check(!onBarClick(20,100),"unsupported period");
  marketContext.timeFrame=PERIOD_H1;
  Check(!selectionLine.noticeDeletion(objectPrefix,"other-Selection"),"foreign object");
  Check(selectionLine.noticeDeletion(objectPrefix,"owned-Selection"),"repair");
  syncSelectionLine();Check(creates==2,"single repair");
  panel.visible=false;syncSelectionLine();syncSelectionLine();
  Check(lineTime==0 && deletes==1 && timeDeletes==2 && !shown && !serverShown,"close removes line even if saved mode is retained");
  panel.visible=true;syncSelectionLine();Check(lineTime==3600 && creates==3,"reopen restores the line");
  panel.time=0;syncSelectionLine();syncSelectionLine();
  Check(lineTime==0 && deletes==2 && timeDeletes==4 && !shown && !serverShown,"return to live");
  const long anchor=864000;
  records=new[]{new M5ObservationSummary{barTime=anchor,id=1},
                new M5ObservationSummary{barTime=anchor+300,id=2},
                new M5ObservationSummary{barTime=anchor+600,id=3},
                new M5ObservationSummary{barTime=anchor+14100,id=4},
                new M5ObservationSummary{barTime=anchor+86100,id=5}};
  clickedTime=anchor+799;
  foreach(int frame in new[]{PERIOD_M15,PERIOD_H1,PERIOD_H4,PERIOD_D1}){
   marketContext.timeFrame=frame;
   records[0].id=1;
   Check(onBarClick(20,100) && panel.time==anchor && lineTime==anchor,"exact opening even with later observations");
   records[0].id=0;strengthLoader.last=0;
   Check(onBarClick(20,100) && panel.time==anchor && lineTime==anchor && strengthLoader.last==0,"empty opening never uses a later observation");
  }
marketContext.timeFrame=PERIOD_M5;records[0].id=1;panel.time=anchor+300;strengthLoader.last=0;
Check(navigatePanel(-1) && strengthLoader.last==anchor && caption=="JST 01/08 07:00" && serverCaption=="SVR 01/08 00:00","previous refreshes selected row");
mixedYears=true;clickedTime=anchor;panel.time=anchor+300;int beforeYear=loads;
Check(navigatePanel(-1) && loads==beforeYear+1 && panel.time==anchor && !updateTiming.active,"year change reloads and closes timing");
strengthLoader.last=0;Check(!navigatePanel(1) && strengthLoader.last==0,"no next, no refresh");
  return "PASS";
 }
''' + actions
        source += record_search_fixture() + navigation_fixture() + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_navigation_uses_hour_representatives_and_skips_missing_hours(self):
        source = r'''
using System;
public class M5ObservationSummary { public long id,barTime,captureTime;public string correctionState="";public int correctionTimeFrame; }
public class Panel {
 public int filter;public int getSavedCorrectionFilter(){return filter;}
 public long savedTime;public bool isSavedMode(){return true;}
 public long getSavedTime(){return savedTime;}public bool isSavedObservationMode(){return true;}
}
public class Fixture {
 const int PERIOD_H1=16385;long chartId=0;
 Panel panel=new Panel();int shows;
 static int period=PERIOD_H1;static int ChartPeriod(long chart){return period;}
 static int ArraySize<T>(T[] values){return values.Length;}
 static int MathMin(int first,int second){return Math.Min(first,second);}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 void showRecord(M5ObservationSummary[] rows,int index,int digits){panel.savedTime=rows[index].barTime;shows++;}
 public string Run(){
  var rows=new M5ObservationSummary[61];
  for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationSummary{barTime=3600+i*300};
  rows[0].id=2;rows[0].captureTime=7002;
  rows[11].id=11;rows[11].captureTime=7001;
  rows[12].id=13;rows[12].captureTime=8000;
  rows[23].id=23;rows[23].captureTime=8000;
  rows[36].id=36;rows[47].id=47;rows[25].id=25;
  rows[60].id=60;
  panel.savedTime=rows[12].barTime;
  int previousIndex=99,nextIndex=99;
  M5ObservationNavigation.findAdjacent(rows,panel.savedTime,ChartPeriod(chartId),ref previousIndex,ref nextIndex,panel.getSavedCorrectionFilter());
  Check(previousIndex==0 && nextIndex==36,"one H1 search returns representatives on both sides and skips current and empty hours");
  rows[11].correctionState="APPLIED";rows[11].correctionTimeFrame=16388;
  rows[36].correctionState="APPLIED";rows[36].correctionTimeFrame=15;
  rows[60].correctionState="APPLIED";rows[60].correctionTimeFrame=16388;
  panel.filter=16388;
  M5ObservationNavigation.findAdjacent(rows,panel.savedTime,ChartPeriod(chartId),ref previousIndex,ref nextIndex,panel.getSavedCorrectionFilter());
  Check(previousIndex==-1 && nextIndex==60,"H4 filter ignores non-representative match and skips M15");
  panel.filter=-1;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,1)==36,"all corrections include M15 on H1 chart");
  panel.filter=0;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,-1)==0,"previous uses exact opening record");
  Check(findAdjacentRecordIndex(rows,panel.savedTime,1)==36,"next skips a missing opening even with later observations");
  Check(navigatePanel(rows,-1,3) && panel.savedTime==rows[0].barTime,"previous selects opening");
  Check(!navigatePanel(rows,-1,3) && shows==1,"first hour has no previous");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[12].barTime,"later ID never displaces opening");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[36].barTime,"next skips empty hour");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[60].barTime,"partial newest hour is navigable");
  Check(!navigatePanel(rows,1,3) && shows==4,"last hour has no next");
  panel.savedTime=rows[24].barTime;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,-1)==12 && findAdjacentRecordIndex(rows,panel.savedTime,1)==36,"missing hour can navigate both directions");
  Check(findAdjacentRecordIndex(rows,0,1)==-1 && findAdjacentRecordIndex(rows,3600,0)==-1,"invalid inputs rejected");
  Check(findAdjacentRecordIndex(new M5ObservationSummary[0],3600,1)==-1,"empty range disables navigation");
  rows[12].captureTime=9000;
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==12,"capture time cannot change the opening slot");
  rows[12].id=0;
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==0,"deleted hour is skipped by navigation");
  rows[24].id=99;rows[24].captureTime=11000;
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==24,"late insert becomes navigable");
  foreach(int frame in new[]{15,16388,16408}){
   period=frame;int step=frame==15?900:frame==16388?14400:86400;
   long anchor=864000;
   var sample=new[]{new M5ObservationSummary{barTime=anchor,id=1},
                    new M5ObservationSummary{barTime=anchor+300,id=2},
                    new M5ObservationSummary{barTime=anchor+step},
                    new M5ObservationSummary{barTime=anchor+2*step,id=3}};
   Check(findAdjacentRecordIndex(sample,anchor,1)==3 && findAdjacentRecordIndex(sample,anchor+2*step,-1)==0,"skip empty and select one per bar");
  }
  return "PASS";
 }
'''
        source += extracted_methods(observation_drawer_source(), (
            "findAdjacentRecordIndex", "navigationTarget",
        )).replace("NULL", "null") + navigation_action_fixture() + navigation_fixture() + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_representatives_keep_empty_openings_and_ignore_capture_order(self):
        source = r'''
using System;
public class M5ObservationSummary { public long id,barTime,captureTime; }
public class Fixture {
    static int ArraySize<T>(T[] values) { return values.Length; }
    static void Check(bool ok) { if(!ok) throw new Exception("hour representative mismatch"); }
    public static string Run() {
        var rows=new M5ObservationSummary[25];
        for(int i=0;i<rows.Length;i++) rows[i]=new M5ObservationSummary {barTime=3600+i*300};
        rows[2].id=20;rows[2].captureTime=7001;
        rows[10].id=10;rows[10].captureTime=7000;
        Check(hourRepresentativeIndex(rows,0)==0);
        rows[10].captureTime=7001;rows[10].id=21;
        Check(hourRepresentativeIndex(rows,0)==0);
        Check(hourRepresentativeIndex(rows,10)==-1);
        rows[0].id=1;
        Check(hourRepresentativeIndex(rows,0)==0);
        rows[0].barTime+=300;
        Check(hourRepresentativeIndex(rows,0)==-1);
        rows[0].barTime-=300;
        Check(hourRepresentativeIndex(rows,12)==12);
        rows[24].id=25;
        Check(hourRepresentativeIndex(rows,24)==24);
        rows[2].captureTime=0;rows[10].captureTime=0;
        Check(hourRepresentativeIndex(rows,0)==0);
        Check(hourRepresentativeIndex(rows,-1)==-1 && hourRepresentativeIndex(rows,25)==-1);
        return "PASS";
    }
'''
        source += extracted_methods((ROOT / "Include/Mstng/Database/Query/H1ObservationRepresentative.mqh").read_text(encoding="utf-8-sig"), ("hourRepresentativeIndex",)) + "}"
        self.assertIn("PASS", run_csharp(source, "[Fixture]::Run()"))

    def test_h1_slots_use_h1_series_and_exclude_unknown_future(self):
        controller = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Display/M5ObservationDisplayRange.mqh"
        methods = extracted_methods(controller.read_text(encoding="utf-8-sig"), ("copyDisplayBarTimes",))
        methods = methods.replace("public static int", "public int").replace("MarketContext fromMarketContext, ", "").replace("fromMarketContext", "this.marketContext")
        methods = methods.replace("long[] fromTimes", "ref long[] fromTimes")
        methods = methods.replace("ENUM_TIMEFRAMES", "int")
        methods = methods.replace("last, fromTimes)", "last, ref fromTimes)").replace("MathMin(", "Math.Min(")
        source = r'''
using System;
public class Context {public string symbolName="USDJPY"; public int timeFrame=16385;}
public class Fixture {
    const int PERIOD_H1=16385;
''' + OBSERVATION_PERIOD_API + r'''
    Context marketContext=new Context();
    static long[] input={3600,7200};
    static int lastPeriod;
    static int CopyTime(string symbol,int period,long start,long end,ref long[] times) {
        lastPeriod=period;times=Array.FindAll(input, bar=>bar>=start && bar<=end);return times.Length;
    }
    static void Check(bool ok) {if(!ok) throw new Exception("H1 slots mismatch");}
    public string Run() {
        long[] times=new long[0];
        Check(copyDisplayBarTimes(3600,10800,7500,ref times)==2 && times[0]==3600 && times[1]==7200);
        Check(copyDisplayBarTimes(3600,10800,7199,ref times)==1 && times[0]==3600);
        input=new long[2000];for(int i=0;i<input.Length;i++) input[i]=3600+i*3600;
        Check(copyDisplayBarTimes(3600,7203600,7203600,ref times)==2000);
        Array.Resize(ref input,2001);input[2000]=7203600;
        Check(copyDisplayBarTimes(3600,7207200,7207200,ref times)==-1);
        input=new long[0];Check(copyDisplayBarTimes(3600,7200,7200,ref times)==-1);
        input=new long[]{86400};
        foreach(int frame in new[]{15,16388,16408}) {
            marketContext.timeFrame=frame;
            Check(copyDisplayBarTimes(86400,172800,86700,ref times)==1 && lastPeriod==frame);
            Check(copyDisplayBarTimes(86400,172800,172799,ref times)==1 && times[0]==86400);
        }
        marketContext.timeFrame=1;input=new long[]{3600};
        Check(copyDisplayBarTimes(3600,3900,3780,ref times)==1 && times[0]==3600 && lastPeriod==PERIOD_M5);
        input=new long[]{3600,3900};marketContext.timeFrame=PERIOD_M5;
        Check(copyDisplayBarTimes(3600,7200,7200,ref times)==2 && lastPeriod==PERIOD_M5);
        return "PASS";
    }
'''
        source += observation_limit_fixture() + methods + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
