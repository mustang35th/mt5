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
from Common.test_m5_observation_history_reader import ROOT, DRAWER, observation_drawer_source, extracted_methods, run_csharp, hour_cache_fixture, observation_limit_fixture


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
  context.timeFrame=PERIOD_H1;oldest=306000;newest=900000;first=166;visible=167;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && limited && end-start==166*3600 && end==903600,"H1 capped at whole hours");
  first=165;oldest=newest-165*3600;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && !limited && start==oldest,"exact H1 limit");
  Check(resolveM5Range(301,899,ref start,ref end,ref limited) && start==300 && end==900 && !limited,"M5 bounds align to M5 slots");
  context.timeFrame=1;oldest=3660;newest=3840;first=3;visible=4;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && start==3600 && end==3900,"M1 includes the M5 opening before the visible left edge");
  const long day=86400;
  context.timeFrame=16408;series=new long[]{20*day,19*day,18*day,17*day,16*day,13*day,12*day,11*day,10*day,9*day};
  first=9;visible=10;centerIndex=5;
  Check(getVisibleRange(context,ref start,ref end,ref limited,13*day) && limited && start==11*day && end==19*day,"D1 six trading days across weekend");
  centerIndex=9;
  Check(getVisibleRange(context,ref start,ref end,ref limited,9*day) && start==9*day && end==17*day,"oldest visible D1 always included");
  centerIndex=0;
  Check(getVisibleRange(context,ref start,ref end,ref limited,20*day) && start==13*day && end==21*day,"newest D1");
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
        actions = extracted_methods(controller.read_text(encoding="utf-8-sig"), ("onBarClick", "syncSelectionLine"))
        actions = actions.replace("ENUM_TIMEFRAMES", "int").replace("NULL", "null")
        drawer = extracted_methods(observation_drawer_source(), ("selectBar", "hasPanel"))
        source = r'''
using System;
public class M5ObservationHistoryRecord {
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
 class M5ObservationMarkerTarget {''' + production("M5ObservationMarkerTarget", ("targetTime",)) + r'''}
 const int OBJ_VLINE=1,OBJPROP_COLOR=2,OBJPROP_STYLE=3,OBJPROP_WIDTH=4,OBJPROP_RAY=5,
  OBJPROP_BACK=6,OBJPROP_SELECTABLE=7,OBJPROP_HIDDEN=8,OBJPROP_TOOLTIP=9,clrYellow=10,STYLE_DOT=11;
 static long lineTime;static int creates,moves,deletes;
 static bool ObjectCreate(int chart,string name,int type,int sub,long time,double price){
  Check(name=="owned-Selection" && type==OBJ_VLINE && sub==0,"owned main line");
  lineTime=time;creates++;return true;
 }
 static bool ObjectMove(int chart,string name,int point,long time,double price){lineTime=time;moves++;return true;}
 static bool ObjectDelete(int chart,string name){lineTime=0;deletes++;return true;}
 static bool ObjectSetInteger(int chart,string name,int prop,object value){return true;}
 static bool ObjectSetString(int chart,string name,int prop,string value){return true;}
 class Line {long drawnBar;
''' + production("M5ObservationSelectionLine", ("sync", "createLine", "noticeDeletion")) + r'''}
 Line selectionLine=new Line();
 class Panel {
  public long time;public bool visible=true;public bool isVisible(){return visible;}
  public bool containsPoint(int x,int y){return x==10;}
  public bool isSavedObservationMode(){return time>0;}
  public long getSavedTime(){return time;}
 }
 Panel panel=new Panel();
 class Context {public int timeFrame=5,digits=3;}
 Context marketContext=new Context();
 const int observationSelection=1,observationPrepare=0;
 class Timing {
  public bool active;
  public void begin(ulong tick,bool changed){Check(!active,"previous click closed");active=true;}
  public void enter(int phase,ulong tick){Check(active,"inside click");}
 }
 Timing updateTiming=new Timing();
 ulong GetMicrosecondCount(){return 1;}
 bool finishBarClick(long bar,bool selected){Check(updateTiming.active,"click started");updateTiming.active=false;return selected;}
 class Correction {public int invalidated;public void invalidate(){invalidated++;}}
 Correction savedCorrection=new Correction();
 class DrawChartRedrawBatch {public static void request(int chart){}}
 string objectPrefix="owned-";
 Fixture drawer;
 M5ObservationHistoryRecord[] records;
 void showRecord(M5ObservationHistoryRecord[] data,int index,int digits){panel.time=data[index].barTime;}
 static readonly bool showM5ObservationMarkers=false;
 int loads;
 bool discardInvalidSelection(){return false;}
 bool loadObservations(bool view,bool restore,long bar){loads++;return view && !restore && bar==clickedTime/PeriodSeconds(marketContext.timeFrame)*PeriodSeconds(marketContext.timeFrame);}
 void redraw(){syncSelectionLine();}
 void redrawSelection(){redraw();}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public string Run(){
  drawer=this;
  records=new[]{new M5ObservationHistoryRecord{barTime=3600,id=1,captureTime=7010},
                new M5ObservationHistoryRecord{barTime=3900,id=2,captureTime=6990},
                new M5ObservationHistoryRecord{barTime=7200,id=0}};
  clickedTime=4199;
  Check(!onBarClick(10,100) && conversions==0,"panel");
  window=1;Check(!onBarClick(20,100),"subwindow");
  window=0;gap=true;Check(!onBarClick(20,100),"no chart bar");
  gap=false;failed=true;Check(!onBarClick(20,100),"conversion failed");
  Check(loads==0,"no DB access for invalid clicks");
  failed=false;Check(onBarClick(20,100) && loads==1 && panel.time==3900 && lineTime==3900,"M5 exact");
  Check(onBarClick(20,400) && creates==1 && moves==0,"same bar at another height");
  clickedTime=4200;Check(!onBarClick(20,100) && panel.time==3900 && moves==0,"no adjacent fallback");
  clickedTime=7200;Check(onBarClick(20,100) && lineTime==7200 && moves==1,"missing row");
  marketContext.timeFrame=PERIOD_H1;
  clickedTime=6900;Check(onBarClick(20,100) && panel.time==3600 && lineTime==3600,"exact H1 opening");
  records[1].captureTime=7020;invalidateHourRepresentatives();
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
  Check(lineTime==0 && deletes==1,"close removes line even if saved mode is retained");
  panel.visible=true;syncSelectionLine();Check(lineTime==3600 && creates==3,"reopen restores the line");
  panel.time=0;syncSelectionLine();syncSelectionLine();
  Check(lineTime==0 && deletes==2,"return to live");
  const long anchor=864000;
  records=new[]{new M5ObservationHistoryRecord{barTime=anchor,id=1},
                new M5ObservationHistoryRecord{barTime=anchor+300,id=2},
                new M5ObservationHistoryRecord{barTime=anchor+600,id=3},
                new M5ObservationHistoryRecord{barTime=anchor+14100,id=4},
                new M5ObservationHistoryRecord{barTime=anchor+86100,id=5}};
  clickedTime=anchor+799;
  foreach(int frame in new[]{PERIOD_M15,PERIOD_H1,PERIOD_H4,PERIOD_D1}){
   marketContext.timeFrame=frame;
   records[0].id=1;
   Check(onBarClick(20,100) && panel.time==anchor && lineTime==anchor,"exact opening even with later observations");
   records[0].id=0;invalidateHourRepresentatives();
   Check(onBarClick(20,100) && panel.time==anchor && lineTime==anchor,"empty opening never uses a later observation");
  }
  return "PASS";
 }
''' + actions + drawer.replace("ENUM_TIMEFRAMES", "int").replace("NULL", "null")
        source += record_search_fixture() + hour_cache_fixture() + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_navigation_uses_hour_representatives_and_skips_missing_hours(self):
        source = r'''
using System;
public class M5ObservationHistoryRecord { public long id,barTime,captureTime;public string correctionState="";public int correctionTimeFrame; }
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
 void showRecord(M5ObservationHistoryRecord[] rows,int index,int digits){panel.savedTime=rows[index].barTime;shows++;}
 public string Run(){
  var rows=new M5ObservationHistoryRecord[61];
  for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationHistoryRecord{barTime=3600+i*300};
  rows[0].id=2;rows[0].captureTime=7002;
  rows[11].id=11;rows[11].captureTime=7001;
  rows[12].id=13;rows[12].captureTime=8000;
  rows[23].id=23;rows[23].captureTime=8000;
  rows[36].id=36;rows[47].id=47;rows[25].id=25;
  rows[60].id=60;
  panel.savedTime=rows[12].barTime;
  int previousIndex=99,nextIndex=99;
  findAdjacentRecordIndexes(rows,panel.savedTime,ref previousIndex,ref nextIndex);
  Check(previousIndex==0 && nextIndex==36,"one H1 search returns representatives on both sides and skips current and empty hours");
  rows[11].correctionState="APPLIED";rows[11].correctionTimeFrame=16388;
  rows[36].correctionState="APPLIED";rows[36].correctionTimeFrame=15;
  rows[60].correctionState="APPLIED";rows[60].correctionTimeFrame=16388;
  panel.filter=16388;
  findAdjacentRecordIndexes(rows,panel.savedTime,ref previousIndex,ref nextIndex);
  Check(previousIndex==-1 && nextIndex==60,"H4 filter ignores non-representative match and skips M15");
  panel.filter=-1;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,1)==36,"all corrections include M15 on H1 chart");
  panel.filter=0;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,-1)==0,"previous uses exact opening record");
  Check(findAdjacentRecordIndex(rows,panel.savedTime,1)==36,"next skips a missing opening even with later observations");
  Check(navigatePanel(rows,-1,3) && panel.savedTime==rows[0].barTime,"previous selects marker representative");
  Check(!navigatePanel(rows,-1,3) && shows==1,"first hour has no previous");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[12].barTime,"later ID never displaces opening");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[36].barTime,"next skips empty hour");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[60].barTime,"partial newest hour is navigable");
  Check(!navigatePanel(rows,1,3) && shows==4,"last hour has no next");
  panel.savedTime=rows[24].barTime;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,-1)==12 && findAdjacentRecordIndex(rows,panel.savedTime,1)==36,"missing hour can navigate both directions");
  Check(findAdjacentRecordIndex(rows,0,1)==-1 && findAdjacentRecordIndex(rows,3600,0)==-1,"invalid inputs rejected");
  Check(findAdjacentRecordIndex(new M5ObservationHistoryRecord[0],3600,1)==-1,"empty range disables navigation");
  Check(hourBuilds==2,"navigation and button lookups reuse one list until record count changes");
  Check(hourRepresentatives.prepare(rows) && hourRepresentatives.getCount()==6,"missing hours remain in marker list");
  int before=hourBuilds;
  rows[12].captureTime=9000;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==12 && hourBuilds==before+1,"capture time cannot change the opening slot");
  rows[12].id=0;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==0,"deleted hour is skipped by navigation");
  rows[24].id=99;rows[24].captureTime=11000;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==24,"late insert becomes navigable");
  hourAllocationFails=true;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==-1 && !hourRepresentatives.hourRepresentativesReady,"allocation failure never reuses stale list");
  Check(hourRepresentatives.getCount()==0 && hourRepresentatives.getRecordIndex(0)==-1,"failed cache exposes no stale indexes");
  hourAllocationFails=false;
  Check(findAdjacentRecordIndex(rows,rows[36].barTime,-1)==24 && hourRepresentatives.hourRepresentativesReady,"allocation retry rebuilds");
  Check(hourRepresentatives.getRecordIndex(-1)==-1 && hourRepresentatives.getRecordIndex(6)==-1,"invalid list position rejected");
  Check(hourRepresentatives.getRecordIndex(0)==0 && hourRepresentatives.getRecordIndex(2)==24,"cache returns observation indexes");
  var separate=new H1ObservationRepresentativeCache();
  Check(separate.getCount()==0 && separate.getRecordIndex(0)==-1,"new cache empty");
  Check(separate.prepare(rows),"second cache prepared");
  invalidateHourRepresentatives();
  Check(hourRepresentatives.getCount()==0 && hourRepresentatives.getRecordIndex(0)==-1 && separate.getCount()==6,"invalidation isolated");
  before=hourBuilds;Check(hourRepresentatives.prepare(rows) && hourBuilds==before+1,"invalidation rebuilds");
  hourRepresentatives.clear();
  Check(hourRepresentatives.getCount()==0 && hourRepresentatives.getRecordIndex(0)==-1 && hourRepresentatives.hourRepresentativeIndexes.Length==0,"clear frees cache");
  Check(hourRepresentatives.prepare(rows) && hourBuilds==before+2,"clear rebuilds");
  foreach(int frame in new[]{15,16388,16408}){
   period=frame;int step=frame==15?900:frame==16388?14400:86400;
   long anchor=864000;
   var sample=new[]{new M5ObservationHistoryRecord{barTime=anchor,id=1},
                    new M5ObservationHistoryRecord{barTime=anchor+300,id=2},
                    new M5ObservationHistoryRecord{barTime=anchor+step},
                    new M5ObservationHistoryRecord{barTime=anchor+2*step,id=3}};
   invalidateHourRepresentatives();
   Check(findAdjacentRecordIndex(sample,anchor,1)==3 && findAdjacentRecordIndex(sample,anchor+2*step,-1)==0,"skip empty and select one per bar");
  }
  return "PASS";
 }
'''
        source += extracted_methods(observation_drawer_source(), (
            "findAdjacentRecordIndex", "findAdjacentRecordIndexes", "navigationTarget", "navigatePanel",
        )).replace("NULL", "null") + hour_cache_fixture() + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_representatives_keep_empty_openings_and_ignore_capture_order(self):
        source = r'''
using System;
public class M5ObservationHistoryRecord { public long id,barTime,captureTime; }
public class Fixture {
    static int ArraySize<T>(T[] values) { return values.Length; }
    static void Check(bool ok) { if(!ok) throw new Exception("hour representative mismatch"); }
    public static string Run() {
        var rows=new M5ObservationHistoryRecord[25];
        for(int i=0;i<rows.Length;i++) rows[i]=new M5ObservationHistoryRecord {barTime=3600+i*300};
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
        methods = methods.replace("long bars[];", "long[] bars=new long[0];")
        methods = re.sub(r"ArrayResize\((fromTimes),", r"ArrayResize(ref \1,", methods)
        methods = methods.replace("last, fromTimes)", "last, ref fromTimes)").replace("MathMin(", "Math.Min(")
        methods = methods.replace("fromEnd - 1, bars)", "fromEnd - 1, ref bars)")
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
        lastPeriod=period;times=(long[])input.Clone();return times.Length;
    }
    static int ArrayResize(ref long[] values,int count) {Array.Resize(ref values,count);return count;}
    static void Check(bool ok) {if(!ok) throw new Exception("H1 slots mismatch");}
    public string Run() {
        long[] times=new long[0];
        Check(copyDisplayBarTimes(3600,10800,7500,ref times)==14 && lastPeriod==PERIOD_H1);
        Check(times[0]==3600 && times[11]==6900 && times[12]==7200 && times[13]==7500);
        Check(copyDisplayBarTimes(3600,10800,7500,ref times,true)==2 && times[0]==3600 && times[1]==7200);
        Check(copyDisplayBarTimes(3600,10800,7199,ref times,true)==1 && times[0]==3600);
        Check(copyDisplayBarTimes(3600,10800,7499,ref times)==13 && times[12]==7200);
        input=new long[166];for(int i=0;i<input.Length;i++) input[i]=3600+i*3600;
        Check(copyDisplayBarTimes(3600,601200,601200,ref times)==1992);
        input=new long[167];Check(copyDisplayBarTimes(3600,604800,604800,ref times)==-1);
        input=new long[0];Check(copyDisplayBarTimes(3600,7200,7200,ref times)==-1);
        input=new long[]{86400};
        foreach(int frame in new[]{15,16388,16408}) {
            marketContext.timeFrame=frame;
            Check(copyDisplayBarTimes(86400,172800,172799,ref times)==PeriodSeconds(frame)/300 && lastPeriod==frame);
            Check(copyDisplayBarTimes(86400,172800,86700,ref times)==2 && times[1]==86700);
            Check(copyDisplayBarTimes(86400,172800,172799,ref times,true)==1 && times[0]==86400);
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
