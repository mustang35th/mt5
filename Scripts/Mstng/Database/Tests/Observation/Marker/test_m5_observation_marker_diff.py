"""Exercise production marker draw passes and registry writes with chart API stubs."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_chart_view_cache import direct_view_reads
from Common.test_elliot_panel import API
from Observation.Display.test_m5_observation_update_timing import TIMING_API, draw_timing_class
from Observation.Marker.test_m5_observation_marker_rates import marker_layout_source, marker_renderer_source, position_syntax, rate_cache_fixture
from Common.test_m5_observation_history_reader import marker_name_fixture, marker_symbol_fixture, DRAWER, record_search_fixture, extracted_methods, registry_fixture, run_csharp, hour_cache_fixture, saved_panel_cache_fixture, cached_label_fixture


class MarkerDiffTests(unittest.TestCase):
    def test_reuse_scroll_selection_missing_rates_and_retry(self):
        symbols = DRAWER.with_name("M5ObservationMarkerSymbol.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("const bool showM5ObservationMarkers = false;", symbols)
        source = marker_layout_source().replace("ENUM_TIMEFRAMES markerPeriod() const", "int markerPeriod()")
        source = source.replace("string markerSymbol() const", "string markerSymbol()")
        source = source.replace("ENUM_MARKER_POSITION_MODE", "int")
        source = source.replace("ENUM_DRAW_CHECK_DETAIL &fromReason", "ref int fromReason")
        methods = extracted_methods(source, (
            "draw", "needsRedraw", "prepareMarkerDraw", "readMarkerDimensions", "prepareMarkerData",
            "getSelectedObservationTime", "clearMarkerDisplay", "prepareMarkerPositions", "syncSavedPanel",
            "matchesMarkerRecords", "positionMode", "preparePositionCache", "countVerifiedPositions", "collectMarkerPositions",
            "noticeMarkerDeletion", "checkMarkerObjects", "canKeepMarkers", "syncSelectedPanel", "clear",
            "targetIndex", "targetTime", "countTargets", "resolveRateRange", "markerPeriod", "markerSymbol",
            "prepareMarkerRates", "prepareMarkerPosition", "canKeepLayout", "invalidateLayout", "clearLayout",
            "cancelPartialLayout", "canResumeProjection",
            "prepareMarkerSearch", "showRecord", "prepareSelection", "showSelection", "requiresUpdate", "clearHover"))
        layout = DRAWER.with_name("M5ObservationMarkerLayout.mqh").read_text(encoding="utf-8-sig")
        methods += extracted_methods(layout, ("hasPendingProjection", "hasMarkerSlice"))
        schedule = DRAWER.with_name("MarkerProjectionSchedule.mqh").read_text(encoding="utf-8-sig")
        schedule = schedule.replace("ENUM_DRAW_CHECK_DETAIL &fromReason", "ref int fromReason")
        schedule = extracted_methods(schedule, ("setTimer", "reset", "cancel", "clearSlice", "holdView", "hasPending", "cursor", "alreadyDeferred",
                                                 "matchesRange", "capture", "matchesAnchors", "pauseIfDue", "finishSlice", "matchesPoint",
                                                 "canVerifyView", "rememberRange", "withinRetryInterval"))
        schedule = schedule.replace("MarkerProjection fromPoint", "MarkerPositionCache.MarkerProjection fromPoint")
        schedule = schedule.replace("GetMicrosecondCount()", "Api.GetMicrosecondCount()").replace("DrawSyncTiming.project(", "owner.ChartTimePriceToXY(")
        methods += """class MarkerProjectionSchedule {
  public Fixture owner;public static bool enabled;static ulong timerId;ulong pausedTimer,firstSliceStarted;
  int failures,nextTarget,width,height,count;long viewRevision;ulong attemptTick;bool waiting;
  MarkerPositionCache.MarkerProjection first,last;
""" + schedule + "}"
        methods = methods.replace("DrawChartViewCache.getViewRevision()", "viewRevision")
        methods = methods.replace("ENUM_DRAW_CHECK_DETAIL", "int")
        methods = methods.replace("targetCount, reason)", "targetCount, ref reason)").replace("viewRevision, fromReason)", "viewRevision, ref fromReason)")
        methods = methods.replace("this.layout.", "this.")
        methods = direct_view_reads(methods).replace("M5ObservationDrawTiming *", "M5ObservationDrawTiming ")
        self.assertIn("this.ownedMarkers = M5ObservationObjectName::isGenerationPrefix(fromPrefix);", marker_renderer_source())
        renderer = extracted_methods(marker_renderer_source(), (
            "begin", "drawPreparedMarkers", "drawStatus", "finish", "noticeMarkerDeletion", "checkMarkerObjects",
            "hasCreatedObjects", "hasChanges", "clear", "isSelectedMarker", "getMarkerColor", "drawMarker", "drawLabel"))
        methods += """
 class M5ObservationMarkerRenderer : MqlApi {
  long chartId=0,auditChartId=0;
  string prefix="Saved-";
  bool labelsSucceeded=true,ownedMarkers=true;
  DrawChartObjectRegistry markerObjects=new DrawChartObjectRegistry(true);
  ulong GetMicrosecondCount(){return Api.GetMicrosecondCount();}
""" + renderer.replace("M5ObservationDrawTiming *", "M5ObservationDrawTiming ") + "}\n"
        indicator = DRAWER.parents[2] / "Indicator/ZigZagElliot"
        controller = (indicator / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        deletion = controller.split("case CHARTEVENT_OBJECT_DELETE:", 1)[1].split("break;", 1)[0]
        self.assertIn("ZigZagElliotChartEventController::processObjectDelete(fromObjectName, this.savedDisplays,", deletion)
        display = (indicator / "Observation/Display/M5ObservationDisplayController.mqh").read_text(encoding="utf-8-sig")
        saved = (indicator / "Chart/ZigZagElliotSavedDisplays.mqh").read_text(encoding="utf-8-sig")
        selection = (DRAWER.parent / "M5ObservationSelectionLine.mqh").read_text(encoding="utf-8-sig")
        methods += "class Selection { public long drawnBar;" + extracted_methods(selection, ("noticeDeletion",)) + "}"
        methods += """class Display { public Fixture drawer; public Selection selectionLine=new Selection();
            string objectPrefix="Saved-"; public int selectionSyncs;
            void syncSelectionLine(){selectionSyncs++;}""" + extracted_methods(display, ("noticeMarkerDeletion",)) + "}\n"
        methods += "class Saved { public Display m5ObservationDisplayController; public bool markerRestorePending;"
        methods += extracted_methods(saved.replace("hasObservations() const", "hasObservations()"),
                                     ("noticeMarkerDeletion", "hasObservations")) + "}\n"
        methods = methods.replace("ElliotTableFormatter.shorten(", "shorten(")
        methods += extracted_methods((DRAWER.parents[1] / "Panel/Table/ElliotTableValueFormatter.mqh").read_text(encoding="utf-8-sig"), ("shorten",))
        methods = re.sub(r"ENUM_(?:TIMEFRAMES|ANCHOR_POINT|OBJECT)", "int", methods)
        methods = methods.replace("int fromPeriod, M5ObservationDrawTiming fromTiming)",
                                  "ref int fromPeriod, M5ObservationDrawTiming fromTiming)", 1)
        methods = methods.replace("prepareMarkerDraw(fromRecords, period,", "prepareMarkerDraw(fromRecords, ref period,")
        methods = methods.replace("prepareMarkerData(M5ObservationHistoryRecord[] fromRecords, int fromPeriod)",
                                  "prepareMarkerData(M5ObservationHistoryRecord[] fromRecords, ref int fromPeriod)")
        methods = methods.replace("prepareMarkerData(fromRecords, fromPeriod)", "prepareMarkerData(fromRecords, ref fromPeriod)")
        methods = re.sub(r"Array(Resize|Free)\((this\.\w+)", r"Array\1(ref \2", methods)
        methods = methods.replace("getLow(markerTime, low)", "getLow(markerTime, ref low)")
        methods = methods.replace("getLow(time, low)", "getLow(time, ref low)")
        methods = position_syntax(methods).replace("drawAuditRecentCount", "AuditSettings.drawAuditRecentCount")
        api = API.replace('return Objects.ContainsKey(name) ? 0 : -1;',
                          'Events.Add("find:"+name);return Objects.ContainsKey(name) ? 0 : -1;')
        api = api.replace('SetIntegerCalls++;', 'SetIntegerCalls++;Events.Add("write:"+name);')
        api = api.replace('SetStringCalls++;', 'SetStringCalls++;Events.Add("write:"+name);')
        api = api.replace('public class MqlApi {', 'public class MqlApi { public static string FailDeleteName="";')
        api = api.replace('DeleteCalls++;bool removed=', 'DeleteCalls++;if(name==FailDeleteName)return false;bool removed=')
        labels = cached_label_fixture().replace('class DrawCachedLabel : MqlApi {',
                                                'class DrawCachedLabel : MqlApi { public static int settingPasses;')
        labels = labels.replace('return fromObjects.setInteger(', 'settingPasses++;return fromObjects.setInteger(')
        source = r'''
using System;using System.Linq;using System.Globalization;using System.Collections.Generic;using System.Text.RegularExpressions;
'''+TIMING_API[TIMING_API.index('public class Api'):]+draw_timing_class()+marker_symbol_fixture()+api+registry_fixture()+labels+r'''
public class MqlRates { public long time; public double low=1; }
public class HoverStub {public void clear(){}}
public class M5ObservationHistoryRecord {
 public string correctionState="";public int correctionTimeFrame;
 public long barTime,id=1,captureTime;public bool isPreviousRun;public int strength;public string strengthStatus="ready";
 public int[] frames={0,1,2,3,4,5,6};
}
public class SavedData { public bool canPrevious,canNext;public long savedTime,id;public string hint="",strengthStatus="",symbol="";public int strength,digits,frame; }
public class Panel {
 public bool pending,deletionPending;public bool isDrawPending(){return pending || deletionPending;}
 public bool hasDrawRequest(){return pending;}
 public bool saved;public long time;public int frontRequests,updates,draws;
 public bool isSavedMode(){return saved;}public bool isSavedObservationMode(){return saved;}
 public long getSavedTime(){return time;}public void beginDrawBatch(){}public void endDrawBatch(){}
 public void requestBringToFront(){frontRequests++;}public void updateSaved(SavedData data){updates++;}public void draw(){draws++;}
 public void showSaved(SavedData data){saved=true;time=data.savedTime;}
}
public class ElliotPanelSavedAdapter {
 public static int builds;
 public static void build(M5ObservationHistoryRecord row,string symbol,int digits,SavedData data){
  builds++;data.savedTime=row.barTime;data.id=row.id;data.frame=row.frames[4];data.symbol=symbol;data.digits=digits;
  data.strength=row.strength;data.strengthStatus=row.strengthStatus;
 }
 public static void setDisplayBar(SavedData data,int period){}
}
public class Fixture : MqlApi {
 static int PeriodSeconds(int period){return period==PERIOD_H1?3600:period*60;}
 const int markerLayout=0,markerPrepare=1,markerRates=2,markerPosition=3,markerLabels=4,markerCleanup=5,markerPanel=6,markerHover=7,markerHeight=8,markerCheck=9,markerView=10,markerProjection=11;
 ulong GetMicrosecondCount(){return Api.GetMicrosecondCount();}
 const int ANCHOR_CENTER=4,clrDimGray=20;
 public long chartId=0,selectedTime,hoverTime,drawnSelection; string drawnStatus="";
 string prefix="Saved-";
 M5ObservationMarkerRenderer markers=new M5ObservationMarkerRenderer();
 MarkerHitIndex markerPositions=new MarkerHitIndex();
 HoverStub hover=new HoverStub();
 Panel panel=new Panel();
 public int chartWidth,chartHeight,mouseX=-1,mouseY=-1,period=5,offset;
 const int markerViewHold=4,markerViewVerified=9;
 const int markerCancelRecords=5,markerCancelView=6,markerCancelPrice=7,markerCancelOther=8;
 MarkerProjectionSchedule projection=new MarkerProjectionSchedule();
 const int markerRetryFailure=0,markerRetryPanel=1,markerRetryLayout=2,markerRetryMissing=3;
 new class DrawWorkload {
  public static int passes,failures,reason,deferred,remaining;
  public static int[] checks=new int[10];
  public static List<ulong> completions=new List<ulong>();
  public static int applied;
  static bool applying;
  public static void recordMarkerCompletion(ulong elapsedMs){completions.Add(elapsedMs);applying=true;}
  public static void finishMarkerApply(bool success){if(applying && success)applied++;applying=false;}
  public static void recordMarkerDeferred(int count){deferred++;remaining+=count;}
  public static void recordMarkerPass(){passes++;}
  public static void recordMarkerFailures(int count){failures=count;}
  public static void recordCheck(int code){reason=code;checks[code]++;}
 }
 bool showM5ObservationMarkers=true;
 bool drawingSucceeded=true,failRates,overlayChanged,hoverChanged,markerLayoutComplete;
 long viewRevision=1;
 ulong coordinateDelay;
 const int SERIES_LASTBAR_DATE=1,SERIES_FIRSTDATE=2,SERIES_BARS_COUNT=3,SERIES_SYNCHRONIZED=4;
 long latest,failedPoint;
 long seriesCount=1;
 double latestLow=1;
 long changedTime,changedLow;
 int fullReads,priceReads,projections;
 ulong tick;
 long SeriesInfoInteger(string symbol,int frame,int property){
  if(latest==0)return 0;
  if(property==SERIES_BARS_COUNT)return seriesCount;
  return property==SERIES_LASTBAR_DATE ? latest : 1;
 }
 ulong GetTickCount64(){return tick;}
 string chartSymbol="EURUSD";
 string _Symbol {get{return chartSymbol;}}
 int _Period {get{return period;}}
 string ChartSymbol(long chart){return chartSymbol;}int ChartPeriod(long chart){return period;}
 bool canNext;
 bool updatePanelNavigation(M5ObservationHistoryRecord[] rows,bool outside=false){return savedPanelCache.updateNavigation(false,canNext,"navigate",outside);}
 bool onMouseMove(int x,int y,M5ObservationHistoryRecord[] rows,bool refresh=false){return hoverChanged;}
 static int waveColor(int frame){return frame;}
 int CopyRates(string symbol,int frame,long start,long end,ref MqlRates[] rates){
  priceReads++;if(failRates)return -1;
  var values=new List<MqlRates>();int step=frame==PERIOD_H1 ? 3600 : 300;
  for(long time=start;time<=end;time+=step)values.Add(new MqlRates{time=time,low=time==latest ? latestLow : 1});
   if(end>start)fullReads++;
   foreach(var rate in values){
    if(rate.time==changedLow)rate.low=0.75;
    if(rate.time==changedTime)rate.time++;
   }
  rates=values.ToArray();return rates.Length;
 }
 int CopyRates(string symbol,int frame,long start,int count,ref MqlRates[] rates){
  return CopyRates(symbol,frame,start,start,ref rates);
 }
 bool ChartTimePriceToXY(long chart,int pane,long time,double price,ref int x,ref int y){
  projections++;Events.Add("position:"+time);
  Api.clock+=coordinateDelay;
  x=30+(int)(time/300)+offset;y=(int)(80*price);return time!=failedPoint;
 }
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string RunHidden(){
  showM5ObservationMarkers=false;Objects.Clear();Width=1400;Height=900;ResetCounts();
  int passes=DrawWorkload.passes;
  var rows=new M5ObservationHistoryRecord[2000];
  for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationHistoryRecord{barTime=3600+i*300};
  hoverChanged=true;
  Check(draw(rows,"ready",5) && Objects.Count==1 && Objects.ContainsKey("Saved-Status"),"only status remains");
  Check(canKeepMarkers() && !hasMarkerSlice() && markerCount==0,"no marker schedule or hits");
  ResetCounts();Check(draw(rows,"ready",5) && !needsRedraw(),"idle pass skips hover");
  Height-=10;Check(!canKeepMarkers() && draw(rows,"ready",5) && needsRedraw(),"status follows chart resize");
  showRecord(rows,2,5);Check(draw(rows,"ready",5) && panel.time==4200 && drawnSelection==4200,"panel survives");
  Check(DrawWorkload.passes==passes && priceReads==0 && projections==0,"no price layout");
  return "PASS hidden";
 }
 public string Run(){
  var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
  chartId=5;
  Check(markerPeriod()==period && markerSymbol()==chartSymbol,"explicit chart uses its own market");
  chartId=0;
  Check(draw(rows,"ready",5) && needsRedraw(),"initial draw");
  Check(DrawCachedLabel.settingPasses==3,"new markers and status require all attributes");
  Check(!Events.Any(e=>e.StartsWith("find:Saved-")),"unique first generation creates without synchronous lookup");
  Check(panel.frontRequests==1,"new markers bring the panel above them once");
  var first=Objects["Saved-Marker-3600"];var second=Objects["Saved-Marker-3900"];
  ObjectCreate(0,"Other",OBJ_LABEL,0,0,0);
  ResetCounts();Check(draw(rows,"ready",5) && !needsRedraw(),"repeat draw");
  Check(DrawCachedLabel.settingPasses==4 && markerCount==2,"only status rechecks attributes, both hits kept");
  panel.pending=true;Check(draw(rows,"ready",5) && needsRedraw(),"pending panel flush");panel.pending=false;
  hoverChanged=true;Check(draw(rows,"ready",5) && needsRedraw(),"hover refresh");hoverChanged=false;
  Check(draw(rows,"ready",5) && !needsRedraw(),"no stale redraw request");
  Check(CreateCalls==0 && DeleteCalls==0 && SetIntegerCalls==0 && SetStringCalls==0,"unchanged pass sends no marker writes");
  Check(panel.frontRequests==1 && panel.draws==0,"unchanged markers skip current panel");
  Check(ReferenceEquals(first,Objects["Saved-Marker-3600"]),"identity retained");
  offset=8;ResetCounts();Check(draw(rows,"ready",5),"scroll");
  Check(SetIntegerCalls==2 && SetStringCalls==0 && CreateCalls==0,"only two x coordinates change");
  Check(panel.frontRequests==1,"moving existing markers preserves panel generation");
  Check(markerXs[0]==50 && markerIndexes[1]==1 && markerXsSorted,"hit coordinates refreshed");
  DrawCachedLabel.settingPasses=0;
  panel.saved=true;panel.time=3900;ResetCounts();Check(draw(rows,"ready",5),"selection");
  Check(DrawCachedLabel.settingPasses==2,"selection updates the changed marker and status");
  Check(SetIntegerCalls==1 && second.numbers[OBJPROP_COLOR]==clrGold,"selection changes only color");
  Check(panel.frontRequests==1,"selection does not rebuild the panel");
  DrawChartObjectRegistry.registryTick+=10000;offset+=3;ResetCounts();Check(draw(rows,"ready",5),"changed coordinates with all existence checks due");
  int firstWrite=Events.FindIndex(value=>value.StartsWith("write:"));
  Check(firstWrite>=0 && Events.Take(firstWrite).Count(value=>value.StartsWith("position:"))==2,"both coordinates precede writes");
  Check(Events.Take(firstWrite).Count(value=>value.StartsWith("find:"))==3,"two markers and status are checked before writes");
  Check(!Events.Skip(firstWrite).Any(value=>value.StartsWith("find:") || value.StartsWith("position:")),"no read/write alternation for existing markers");
  panel.saved=false;rows[0].id=0;rows[1].isPreviousRun=true;
  Check(draw(rows,"ready",5) && first.texts[OBJPROP_TEXT]=="?" && second.texts[OBJPROP_TEXT]=="○","missing and previous run symbols");
  rows[0].id=2;Check(draw(rows,"ready",5) && first.texts[OBJPROP_TEXT]=="●","missing record arrives");
  rows[0].correctionState="APPLIED";rows[1].correctionState="ANALYSIS_FAILED";
  ResetCounts();Check(draw(rows,"ready",5) && first.texts[OBJPROP_TEXT]=="◆" && second.texts[OBJPROP_TEXT]=="×","correction overrides run shape");
  Check(SetIntegerCalls==0 && CreateCalls==0 && DeleteCalls==0,"correction preserves marker color and object");
  rows[0].id=0;rows[1].correctionState="NOT_APPLICABLE";
  Check(draw(rows,"ready",5) && first.texts[OBJPROP_TEXT]=="?" && second.texts[OBJPROP_TEXT]=="○","missing and non-applicable markers");
  rows[0].id=2;rows[0].correctionState="";
  ResetCounts();Check(draw(new[]{rows[1]},"ready",5),"trim window");
  Check(needsRedraw() && DeleteCalls==1 && !Objects.ContainsKey("Saved-Marker-3600") && ReferenceEquals(second,Objects["Saved-Marker-3900"]),"only departed marker removed");
  Check(markerIndexes[0]==0 && markerCount==1,"index changes with record array");
  Check(panel.frontRequests==1,"record arrival and marker deletion preserve panel generation");
  failRates=true;Check(draw(rows,"waiting",5) && markerCount==0,"rates failure has no stale hits");
  Check(!Objects.ContainsKey("Saved-Marker-3900") && Objects.ContainsKey("Saved-Status"),"rates failure removes stale markers");
  failRates=false;Check(draw(rows,"ready",5),"rates recover");
  Check(panel.frontRequests==2,"recreated markers restore panel foreground");
  FailSetName="Saved-Marker-3600";FailSetProperty=OBJPROP_COLOR;rows[0].frames[6]=77;
  Check(!draw(rows,"ready",5),"write failure propagated");
  FailSetName="";Check(draw(rows,"ready",5) && needsRedraw() && Objects["Saved-Marker-3600"].numbers[OBJPROP_COLOR]==77,"write retry");
  Check(panel.frontRequests==2,"property retry alone does not recreate panel");
  ObjectDelete(0,"Saved-Marker-3600");DrawChartObjectRegistry.registryTick+=10000;
  Check(draw(rows,"ready",5) && Objects.ContainsKey("Saved-Marker-3600"),"deleted marker restored at audit");
  Check(panel.frontRequests==3,"externally deleted marker recovery restores panel foreground");
  Check(draw(rows,"ready",5) && panel.frontRequests==3,"creation state resets after recovery");
  period=PERIOD_H1;rows[0].captureTime=4000;rows[1].captureTime=4100;
  Check(draw(rows,"ready",5) && markerCount==1 && markerIndexes[0]==0,"hour opening slot");
  Check(hourBuilds==1,"first H1 draw builds representatives once");
  Check(draw(rows,"ready",5) && hourBuilds==1,"repeated H1 draw reuses representatives");
  rows[0].captureTime=4200;invalidateHourRepresentatives();Check(draw(rows,"ready",5),"capture changes keep the opening slot");
  Check(hourBuilds==2,"same-size record update rebuilds representatives");
  Check(Objects.ContainsKey("Saved-Marker-3600") && !Objects.ContainsKey("Saved-Marker-3900") && markerIndexes[0]==0,"only the opening slot remains");
  FailSetName="Saved-Status";FailSetProperty=OBJPROP_TEXT;
  Check(!draw(new M5ObservationHistoryRecord[0],"empty",5) && !canKeepMarkers(),"status failure must trigger retry");
  Check(markerCount==0 && !Objects.ContainsKey("Saved-Marker-3600"),"status failure still removes obsolete markers");
  FailSetName="";
  Check(draw(new M5ObservationHistoryRecord[0],"empty",5) && markerCount==0,"empty result");
  Check(Objects["Saved-Status"].texts[OBJPROP_TEXT]=="empty","status text retries after failure");
  Check(!Objects.Keys.Any(name=>name.StartsWith("Saved-Marker-")),"empty clears all markers");
  Check(draw(rows,"ready",5),"restore");Width=0;Check(!draw(rows,"ready",5) && markerCount==0,"invalid dimensions clear");Width=1400;
  Check(draw(rows,"ready",5) && markerCount==1,"dimensions recover");
  hoverTime=3600;Height=0;
  Check(!draw(rows,"ready",5) && markerCount==0 && hoverTime==0 && !Objects.ContainsKey("Saved-Marker-3600"),"height failure clears markers and hover");
  Height=900;Check(draw(rows,"ready",5) && markerCount==1,"height recovers");clear();
  Check(Objects.Count==1 && Objects.ContainsKey("Other") && markerCount==0,"clear only owned objects");
  Check(draw(rows,"ready",5),"reuse after clear");
  var timing=new M5ObservationDrawTiming();
  Check(draw(rows,"ready",5,timing),"instrumented draw");
  Check(timing.format(1000000).Contains("markerAttempts=1 markersVisible=1 drawWidthMs="),"H1 only counts representatives");
  period=5;offset=-10000;timing.reset();draw(rows,"ready",5,timing);
  Check(timing.format(1000000).Contains("markerAttempts=2 markersVisible=0 drawWidthMs="),"offscreen attempts are counted");
  failRates=true;timing.reset();draw(rows,"waiting",5,timing);
  Check(timing.format(1000000).Contains("markerAttempts=0 markersVisible=0 drawWidthMs="),"failed rates attempt no markers");
  failRates=false;offset=0;timing.reset();coordinateDelay=200000;Api.clock=0;draw(rows,"ready",5,timing);
  Check(timing.format(1000000).Contains("markerAttempts=2 markersVisible=2 drawWidthMs="),"M5 counts successful hits");
  Check(timing.format(Api.clock).Contains("drawPositionMs=400.0"),"two delayed coordinate calls accumulate in the position phase");
  Check(timing.format(Api.clock).Contains("drawProjectionMs=400.0"),"projection excludes view preparation");
  timing.reset();offset=-10000;Api.clock=0;draw(rows,"ready",5,timing);
  Check(timing.format(Api.clock).Contains("drawPositionMs=400.0"),"offscreen coordinate calls retain their elapsed time");
  timing.reset();offset=0;Api.clock=0;FailSetName="Saved-Marker-3600";FailSetProperty=OBJPROP_COLOR;
  Check(!draw(rows,"ready",5,timing),"instrumented failed label is still propagated");
  Check(timing.format(Api.clock).Contains("markerAttempts=2 markersVisible=1 drawWidthMs="),"failed labels do not count as visible hits");
  FailSetName="";Width=0;timing.reset();draw(rows,"ready",5,timing);Width=1400;
  Check(timing.format(1000000).Contains("markerAttempts=0 markersVisible=0 drawWidthMs="),"layout failure carries no prior marker counts");
  markerPositions.failAllocation=true;Check(!draw(rows,"ready",5) && markerCount==0,"position allocation failure clears stale hits");
  markerPositions.failAllocation=false;Check(draw(rows,"ready",5),"position allocation recovers");
  foreach(string status in new[]{"M5保存 LIVE Run 1 / 1件（補完0件）", "M5観測：読込待ち", "M5観測：読取失敗 DB"}){
   Check(draw(rows,status,5),"status redraw");
   var label=Objects["Saved-Status"];
   Check(label.texts[OBJPROP_TEXT]==status && label.texts[OBJPROP_TOOLTIP]==status,"single status heading: "+status);
  }
  CheckLabelAttributes();
  return "PASS";
 }
 void CheckLabelAttributes(){
  var registry=new DrawChartObjectRegistry(true);
  const string name="Saved-Style",font="MS Gothic";
  registry.begin(0,false,true);
  Check(DrawCachedLabel.draw(registry,name,"●",15,25,9,clrGold,"tip",10,ANCHOR_CENTER,true),"style setup");
  registry.setAuditPriority(true,3600);
  Check(registry.finish(),"style setup complete");
  registry.begin(0,false,true);
  Check(registry.ensure(name,OBJ_LABEL) && registry.matchesMarkerLabel("●",15,25,9,clrGold,font,"tip",10,ANCHOR_CENTER),
    "all marker attributes match");
  Check(!registry.matchesMarkerLabel("●",15,25,10,clrGold,font,"tip",10,ANCHOR_CENTER)
    && !registry.matchesMarkerLabel("●",15,25,9,clrGold,"Arial","tip",10,ANCHOR_CENTER)
    && !registry.matchesMarkerLabel("●",15,25,9,clrGold,font,"tip",10,ANCHOR_UPPER)
    && !registry.matchesMarkerLabel("●",15,25,9,clrGold,font,"tip",11,ANCHOR_CENTER)
    && !registry.matchesMarkerLabel("●",15,25,9,clrGold,font,"new",10,ANCHOR_CENTER),"style changes require normal pass");
  Check(registry.setString(name,OBJPROP_FONT,"Arial") && registry.finish(),"different previous font");
  registry.begin(0,false,true);ResetCounts();
  Check(DrawCachedLabel.draw(registry,name,"●",15,25,9,clrGold,"tip",10,ANCHOR_CENTER,true) && registry.finish()
    && SetStringCalls==1 && Objects[name].texts[OBJPROP_FONT]==font,"restore changed font");
  registry.begin(0);
  Check(registry.ensure(name,OBJ_LABEL) && !registry.matchesMarkerLabel("●",15,25,9,clrGold,font,"tip",10,ANCHOR_CENTER),
    "ordinary label cannot use marker checks");
 }
 public string RunDeletion(){
  Objects.Clear();Width=1400;Height=900;
  var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
  Check(draw(rows,"ready",5),"initial markers for deletion events");
  var saved=new Saved();
  string name="Saved-Marker-3600";
  saved.noticeMarkerDeletion(name);
  saved.m5ObservationDisplayController=new Display();
  saved.noticeMarkerDeletion(name);
  saved.m5ObservationDisplayController.drawer=this;
  saved.m5ObservationDisplayController.selectionLine.drawnBar=3600;
  saved.noticeMarkerDeletion("Saved-Selection");
  Check(saved.m5ObservationDisplayController.selectionSyncs==1 && !saved.markerRestorePending,"selection line recovery is independent of markers");
  saved.noticeMarkerDeletion("Other-Marker-3600");
  saved.noticeMarkerDeletion("Saved-HoverTitle");
  saved.noticeMarkerDeletion("Saved-Marker-9999");
  Check(!saved.markerRestorePending,"inactive, unrelated and unregistered names are ignored");
  ObjectDelete(0,name);ObjectDelete(0,"Saved-Status");ResetCounts();
  DrawChartObjectRegistry.markerRestored=0;
  saved.noticeMarkerDeletion(name);
  saved.noticeMarkerDeletion("Saved-Status");
  Check(saved.markerRestorePending && !noticeMarkerDeletion(name),"batch recovery and duplicate event suppression");
  Check(Events.Count==0,"event notification does not call chart APIs");
  Check(draw(rows,"ready",5) && CreatedCount==2 && Objects.ContainsKey(name)
      && Objects.ContainsKey("Saved-Status"),"recreate only deleted marker and status without waiting for audit");
  saved.markerRestorePending=false;
  Check(draw(new[]{rows[1]},"ready",5),"trim old marker");
  saved.noticeMarkerDeletion(name);
  Check(!saved.markerRestorePending,"own deletion does not request a redraw");
  Check(draw(rows,"ready",5),"marker returns into view");
  var replacement=Objects[name];ResetCounts();
  saved.noticeMarkerDeletion(name);
  Check(draw(rows,"ready",5) && ReferenceEquals(replacement,Objects[name]) && DeleteCalls==0 && CreateCalls==0,
      "delayed event does not delete or recreate a same-name replacement");
  Check(DrawChartObjectRegistry.markerRestored==2,"count only successful recreations");
  return "PASS deletion";
 }
 public string RunBulkSwitch(){
  Objects.Clear();Width=1400;Height=900;
  var rows=Enumerable.Range(0,782).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  var left=rows.Take(391).ToArray();var right=rows.Skip(391).ToArray();latest=rows.Last().barTime;
  Func<int> finds=()=>Events.Count(e=>e.StartsWith("find:"));
  ObjectCreate(0,"Other-Marker-3600",OBJ_LABEL,0,0,0);
  ResetCounts();Check(draw(left,"ready",5) && finds()==0 && CreatedCount==392,"initial marker batch");
  var status=Objects["Saved-Status"];
  ResetCounts();Check(draw(right,"ready",5) && markerCount==391,"switch 391 markers");
  Check(finds()==0,"full switch lookups "+finds());
  Check(CreatedCount==391 && DeletedCount==391 && Objects.Count==393
       && ReferenceEquals(status,Objects["Saved-Status"]) && Objects.ContainsKey("Other-Marker-3600"),"only owned departed markers removed");
  ResetCounts();Check(draw(right,"ready",5) && !needsRedraw() && finds()==0 && CreateCalls==0
       && DeleteCalls==0 && SetIntegerCalls==0 && SetStringCalls==0,"same window remains idle");
  string first="Saved-Marker-3600",second="Saved-Marker-3900";
  string departed="Saved-Marker-"+right[0].barTime;
  ObjectCreate(0,first,OBJ_LABEL,0,0,0);
  var residual=Objects[first];residual.texts[OBJPROP_TEXT]="old";
  ResetCounts();Check(draw(left,"ready",5) && finds()==0 && CreatedCount==390 && DeletedCount==391
       && ReferenceEquals(residual,Objects[first]) && residual.texts[OBJPROP_TEXT]=="●" && Objects.Count==393,
       "returning to a residual owned name reapplies properties without duplication");
  ObjectDelete(0,second);FailDeleteName=first;FailName=departed;
  ResetCounts();Check(!draw(right,"ready",5) && markerCount==390 && finds()==2
       && Events.Contains("find:"+first) && Events.Contains("find:"+second) && Objects.ContainsKey(first)
       && !Objects.ContainsKey(second) && !Objects.ContainsKey(departed),"failed deletion and creation plus external removal");
  FailDeleteName="";FailName="";
  ResetCounts();Check(draw(right,"ready",5) && markerCount==391 && finds()==1 && Events.Contains("find:"+departed)
       && CreateCalls==1 && DeleteCalls==1 && Objects.Count==393 && !Objects.ContainsKey(first)
       && Objects.ContainsKey(departed),"retry only retained failure slots, no stale ownership");
  ResetCounts();Check(draw(right,"ready",5) && !needsRedraw() && finds()==0 && CreateCalls==0 && DeleteCalls==0,
       "successful retry settles");
  var regular=new DrawChartObjectRegistry(true);
  regular.begin(0);ResetCounts();Check(regular.ensure("Other-Marker-3600",OBJ_LABEL) && regular.finish()
       && finds()==1 && CreateCalls==0,"ordinary registries still check existing names");
  regular.begin(0);ResetCounts();Check(regular.finish() && finds()==1 && DeleteCalls==1,"ordinary cleanup keeps precheck");
  clear();FailName=first;ResetCounts();
  var fresh=new Fixture();
  Check(!fresh.draw(left,"ready",5) && finds()==0 && CreatedCount==391 && !Objects.ContainsKey(first),
       "initial batch propagates failed creation");
  FailName="";ResetCounts();
  Check(fresh.draw(left,"ready",5) && finds()==1 && Events.Contains("find:"+first) && CreateCalls==1
       && CreatedCount==1 && Objects.Count==392,"initial failure rechecks and repairs only one registration");
  return "PASS bulk";
 }
 public string RunPositions(){
    var sweep=new DrawChartObjectRegistry.DrawObjectAuditSchedule();
    sweep.reset();
    Check(sweep.begin(391,15000,true,true,0),"marker sweep");
    int visits=0;
    for(int pos=sweep.nextIndex();pos>=0;pos=sweep.nextIndex()){
      visits++;
      sweep.isDue(pos,15000,14000,pos>=379);
    }
    Check(visits==391,"fresh history skips reverse sweep");
  Objects.Clear();Width=1400;Height=900;
  var rows=Enumerable.Range(0,391).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  latest=rows.Last().barTime;
  var timing=new M5ObservationDrawTiming();
  Action<int> verify=expected=>{
   ResetCounts();timing.reset();
   Check(draw(rows,"ready",5,timing),"position draw");
   Check(Events.Count(e=>e.StartsWith("position:"))==expected,"expected projections "+expected+" got "+Events.Count(e=>e.StartsWith("position:")));
   Check(timing.format(1000000).Contains("positionsReused="+(rows.Length-(expected==3?0:expected))+" "),"position reuse count");
  };
  Action<string> reasons=expected=>{
   string text=timing.format(1000000);
   Check(text.Contains("MarkerPos("+expected+")"),"expected position reasons "+expected+" got "+text);
  };
  verify(391);reasons("cold=391");
  DrawCachedLabel.settingPasses=0;
  verify(0);reasons("direct=391");
  Check(DrawCachedLabel.settingPasses==1 && markerCount==391,"391 unchanged markers bypass attribute setters");
  Check(markerPositionCache.skips>0,"unchanged records skip copy");
  Check(canKeepMarkers(),"stable series and layout skip");
  panel.deletionPending=true;
  Check(canKeepMarkers(true) && !syncSavedPanel(rows,-1,5,false),"pending panel probes preserve marker reuse");
  panel.deletionPending=false;
  Width--;Check(!canKeepMarkers(),"resized view");Width++;
  markerPositionCache.prices[2]+=1;Check(!canKeepMarkers(),"price scale");markerPositionCache.prices[2]-=1;
  latestLow=0.8;Check(!canKeepMarkers() && !canKeepMarkers(),"new low remains dirty until drawn");latestLow=1;
  hoverTime=3900;Check(!canKeepMarkers(true) && DrawWorkload.reason==markerRetryPanel,"hover active");hoverTime=0;
  panel.saved=true;Check(!canKeepMarkers(),"selection active");panel.saved=false;
  tick=60000;failRates=true;Check(!canKeepMarkers(),"failed refresh forces draw");failRates=false;tick=0;
  DrawChartObjectRegistry.registryTick+=15000;verify(0);
  var audited=new HashSet<string>(Events.Where(e=>e.StartsWith("find:")));
  Check(audited.Count==8 && Events.Count(e=>e.StartsWith("find:"))==8,"first slice bounds lookups including ensure");
  Check(audited.Contains("find:Saved-Status") && audited.Contains("find:Saved-Marker-"+latest)
      && !audited.Contains("find:Saved-Marker-3600"),"priority uses latest times and status");
  ResetCounts();Check(!checkMarkerObjects() && Events.Count==0,"same tick does not advance audit");
  for(int i=1;i<=150;i++){
   DrawChartObjectRegistry.registryTick+=1000;
   ResetCounts();Check(!checkMarkerObjects(),"idle slice needs no redraw");
   Check(Events.Count<=8,"bounded idle lookups");
   foreach(string entry in Events.Where(e=>e.StartsWith("find:")))audited.Add(entry);
  }
  Check(audited.Count==392,"one sweep covers 391 markers and status");
  ObjectDelete(0,"Saved-Marker-3600");bool oldMissing=false;
  for(int i=0;i<150 && !oldMissing;i++){
   DrawChartObjectRegistry.registryTick+=1000;
   oldMissing=checkMarkerObjects();
  }
  Check(oldMissing,"history sweep eventually finds old deletion");
  verify(0);Check(Objects.ContainsKey("Saved-Marker-3600"),"history recovery");
  string removed="Saved-Marker-"+rows.Last().barTime;
  ObjectDelete(0,removed);bool missing=false;
  for(int i=0;i<16 && !missing;i++){
   DrawChartObjectRegistry.registryTick+=1000;
   missing=checkMarkerObjects();
  }
  Check(missing,"missing last marker found without a DB redraw");
  verify(0);Check(Objects.ContainsKey(removed) && CreateCalls==1 && markerCount==391,"immediate recovery during throttle");
  DrawChartObjectRegistry.registryTick+=1000;verify(0);
  Check(Events.Count(e=>e.StartsWith("find:"))<=8,"ensure does not rescan deferred markers");
  panel.saved=true;panel.time=3900;rows[0].correctionState="APPLIED";verify(0);
  Check(Objects["Saved-Marker-3600"].texts[OBJPROP_TEXT]=="◆" && Objects["Saved-Marker-3900"].numbers[OBJPROP_COLOR]==clrGold,
   "correction and selection refresh even on cached positions");
  latestLow=0.75;verify(1);
  reasons("direct=390 low=1");
  Check(Events.Contains("position:"+latest) && markerYs[390]==72,"latest low updates only its own hit");
  markerPositionCache.copiedPoints=0;
  offset=8;markerPositionCache.settings[0]++;verify(3);
  reasons("scroll=391");
  Check(markerPositionCache.copiedPoints==391,"horizontal scroll keeps the old coordinates for lookup");
  markerPositionCache.copiedPoints=0;
  verify(0);
  Check(markerXs[0]==50,"scroll moves hits");
  for(int i=1;i<6;i++){markerPositionCache.settings[i]++;verify(391);reasons("shape=391");}
  for(int i=0;i<3;i++){markerPositionCache.prices[i]+=0.01;verify(391);reasons("shape=391");}
  Width--;verify(391);Height--;verify(391);verify(0);
  Check(markerPositionCache.copiedPoints==0,"zoom and price range changes skip unusable backups");
  markerPriceCache.rateSearches=markerPositionCache.coordinateSearches=0;
  tick=60000;verify(3);
  reasons("refresh=391");
  Check(markerPriceCache.rateSearches==0 && markerPositionCache.coordinateSearches==0,
    "391 ordered rates and coordinates need no binary searches on refresh");
  double low=1;
  Check(!markerPriceCache.getLow(rows[1].barTime+1,ref low) && low==0,"absent bar returns no stale price");
  Check(markerPriceCache.getLow(rows[1].barTime,ref low) && low==1
    && markerPriceCache.getLow(rows[2].barTime,ref low) && markerPriceCache.rateSearches==2,
    "missing and backward times use search then resume sequential prices");
  verify(0);
  Check(markerPositionCache.refreshHits==391,"refresh verifies three samples then reuses identical bars");
  tick=120000;latestLow=0.65;ResetCounts();draw(rows,"ready",5);
  Check(Events.Count(e=>e.StartsWith("position:"))==4 && markerYs[390]==64,"changed low projects separately");
  Check(markerPositionCache.copiedPoints==0,"aligned refresh verifies in place, including changed low");
  tick=180000;Width++;verify(391);verify(0);
  offset+=6;tick=240000;verify(3);verify(0);
  Check(markerPositionCache.copiedPoints==0 && markerXs[0]==56 && markerXs[390]==446,
    "uniform translation on aligned refresh updates every position without copies");
  offset-=6;tick=300000;failedPoint=rows[195].barTime;ResetCounts();timing.reset();draw(rows,"ready",5,timing);
  reasons("verify=391");
  Check(Events.Count(e=>e.StartsWith("position:"))==393 && markerCount==390 && markerXs[0]==50,
    "failed middle probe invalidates all cached coordinates and leaves no stale hit");
  failedPoint=0;tick=360000;markerPositionCache.copiedPoints=0;
  ResetCounts();timing.reset();Check(draw(rows,"ready",5,timing),"recover a missing coordinate on refresh");
  reasons("refresh=390 time=1");
  Check(markerPositionCache.copiedPoints==390 && markerCount==391
    && Events.Count(e=>e.StartsWith("position:"))==4 && timing.format(1000000).Contains("positionsReused=390 "),
    "sparse refresh verifies three samples and projects the one missing point");
  verify(0);
  latest+=300;verify(391);verify(0);
  chartSymbol="GBPJPY";verify(391);reasons("series=391");verify(0);
  period=1;verify(391);verify(0);
  markerPositionCache.failRead=true;verify(391);verify(391);
  reasons("view=391");
  markerPositionCache.failRead=false;verify(391);verify(0);
  markerPositionCache.failResize=true;verify(391);
  reasons("storage=391");
  markerPositionCache.failResize=false;verify(391);verify(0);
  failedPoint=3900;Width++;verify(391);verify(1);
  Check(markerCount==390 && !Objects.ContainsKey("Saved-Marker-3900"),"failed projection not retained");
  failedPoint=0;verify(1);verify(0);
  Check(markerCount==391,"retry restores projection and hit");
  rows=rows.Concat(new[]{new M5ObservationHistoryRecord{barTime=latest}}).ToArray();
  verify(1);verify(0);
  rows=rows.Take(391).ToArray();verify(0);verify(0);
  markerPositionCache.coordinateSearches=0;
  var original=rows;rows=rows.Skip(1).ToArray();verify(0);
  reasons("overlap=390");
  Check(markerPositionCache.coordinateSearches==1,"trim realigns once then resumes sequential lookup");
  Check(markerIndexes[0]==0 && markerXs[0]==51,"position follows timestamp after trim");
  rows=original;verify(1);
  failedPoint=rows[195].barTime;markerPositionCache.settings[0]++;
  ResetCounts();timing.reset();draw(rows,"ready",5,timing);reasons("verify=391");
  Check(Events.Count(e=>e.StartsWith("position:"))==393 && markerCount==390,"middle probe fails, redraw all");
  failedPoint=0;verify(1);
  latest+=60;seriesCount++;verify(3);reasons("advance=391");
  rows[1].barTime++;timing.reset();draw(rows,"ready",5,timing);reasons("overlap=390 noPrice=1");rows[1].barTime--;
  period=PERIOD_H1;rows=rows.Take(2).ToArray();rows[1].captureTime=4000;
  invalidateHourRepresentatives();draw(rows,"ready",5);ResetCounts();draw(rows,"ready",5);
  Check(!Events.Any(e=>e.StartsWith("position:")) && markerCount==1 && markerIndexes[0]==0,"cached H1 opening slot");
  rows[0].captureTime=4100;invalidateHourRepresentatives();ResetCounts();draw(rows,"ready",5);
  Check(!Events.Contains("position:3600") && markerCount==1 && markerIndexes[0]==0,"opening slot reuses the hourly low");
  return "PASS positions";
 }
 public string RunViewRecovery(){
  Objects.Clear();Width=1400;Height=900;
  var rows=Enumerable.Range(0,391).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  latest=rows.Last().barTime;
  Action<bool,int,int> verify=(missing,expected,resumed)=>{
   ResetCounts();markerPositionCache.failRead=missing;
   Check(draw(rows,"ready",5),"view recovery draw");
   int projections=Events.Count(e=>e.StartsWith("position:"));
   Check(projections==expected && markerPositionCache.resumed==resumed,
     "expected "+expected+" projections and "+resumed+" recoveries, got "+projections+" and "+markerPositionCache.resumed);
  };
  verify(false,391,0);
  offset=5;verify(true,391,0);
  Check(markerXs[0]==47 && !canKeepMarkers(),"unknown view uses only direct projections");
  offset=0;verify(false,3,1);
  Check(markerXs[0]==42 && markerCount==391,"restore the last valid positions");
  verify(false,0,1);
  verify(true,391,1);latestLow=0.75;verify(false,4,2);
  Check(markerYs[390]==72 && Events.Count(e=>e=="position:"+latest)==2,"changed low after three probes is projected again");
  verify(true,391,2);verify(true,391,2);verify(false,391,2);
  verify(true,391,2);offset=4;verify(false,394,2);
  Check(markerXs[0]==46,"even a uniform shift invalidates a missing view");
  verify(true,391,2);failedPoint=rows[195].barTime;verify(false,393,2);
  Check(markerCount==390,"failed middle probe cannot retain an old hit");
  failedPoint=0;verify(false,1,2);
  verify(true,391,2);Width++;verify(false,391,2);
  verify(true,391,2);seriesCount++;verify(false,391,2);
  verify(true,391,2);rows[20].barTime++;verify(false,390,2);
  Check(markerCount==390,"changed time outside probes cannot retain its old point");
  rows[20].barTime--;verify(false,1,2);
  verify(true,391,2);rows=rows.Skip(1).ToArray();verify(false,390,2);
  period=PERIOD_H1;latest=18000;
  rows=Enumerable.Range(0,60).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  invalidateHourRepresentatives();verify(false,5,2);verify(true,5,2);verify(false,3,3);
  Check(markerCount==5 && Events.Where(e=>e.StartsWith("position:")).SequenceEqual(
    new[]{"position:3600","position:10800","position:18000"}),"sparse hourly representatives choose the three probes");
  viewRevision++;MarkerProjectionSchedule.setTimer(true);coordinateDelay=11000;verify(true,2,3);
  Check(hasMarkerSlice() && markerCount==0,"no hits published while view is missing");
  MarkerProjectionSchedule.setTimer(true);coordinateDelay=0;verify(false,5,3);
  Check(!hasPendingProjection() && markerCount==5,"a cancelled slice discards the pending view");
  MarkerProjectionSchedule.setTimer(false);
  return "PASS view recovery";
 }
 public string RunVerifiedLayout(){
  Objects.Clear();Width=1400;Height=900;
  var rows=Enumerable.Range(0,391).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  latest=rows.Last().barTime;
  var timing=new M5ObservationDrawTiming();
  Action<bool,int> verify=(missing,expected)=>{
   ResetCounts();timing.reset();MarkerProjectionSchedule.setTimer(true);markerPositionCache.failRead=missing;
   Check(draw(rows,"ready",5,timing) && !hasPendingProjection(),"verified layout or immediate fallback");
   int calls=Events.Count(e=>e.StartsWith("position:"));
   Check(calls==expected,"expected "+expected+" projections, got "+calls+" at "+tick);
  };
  verify(false,391);tick=1000;verify(true,3);
  Check(markerCount==391 && markerXs[390]==432 && markerPositionCache.getProjectionKey()==""
    && !canKeepMarkers() && !needsRedraw(),"verified layout keeps hits without claiming a valid view");
  ObjectDelete(0,"Saved-Marker-3600");noticeMarkerDeletion("Saved-Marker-3600");rows[1].correctionState="APPLIED";
  tick+=1000;verify(true,3);
  Check(Objects.ContainsKey("Saved-Marker-3600") && Objects["Saved-Marker-3900"].texts[OBJPROP_TEXT]=="◆"
    && DrawWorkload.checks[markerViewVerified]==2,"reused layout still repairs deletions and updates marker content");
  verify(false,3);
  Check(markerPositionCache.resumed==1 && canKeepMarkers(),"valid key resumes after consecutive verified failures");
  tick+=100;verify(true,3);tick+=2999;verify(true,3);tick++;verify(true,391);
  Check(markerCount==391 && DrawWorkload.checks[markerViewVerified]==4,"verification deadline does not slide");
  verify(false,391);verify(true,3);latestLow=0.75;verify(true,391);
  Check(markerYs[390]==72,"latest low bypasses hold");
  verify(false,4);verify(true,3);offset=7;verify(true,394);
  Check(markerXs[0]==49,"uniform scroll bypasses hold");
  verify(false,394);verify(true,3);failedPoint=rows[195].barTime;verify(true,393);
  Check(markerCount==390,"failed probe cannot retain a missing hit");
  failedPoint=0;verify(false,3);verify(true,3);viewRevision++;verify(true,391);
  verify(false,391);verify(true,3);Width--;verify(true,391);
  verify(false,391);verify(true,3);Height--;verify(true,391);
  verify(false,391);verify(true,3);rows[20].barTime++;verify(true,390);
  Check(markerCount==390 && !Objects.ContainsKey("Saved-Marker-9600"),"changed non-sample time invalidates layout");
  rows[20].barTime--;verify(false,391);verify(true,3);rows=rows.Skip(1).ToArray();verify(true,390);
  Check(markerCount==390 && markerIndexes[0]==0 && markerXs[0]==50,"trim rebuilds hit indexes");
  verify(false,390);verify(true,3);seriesCount++;latest+=300;verify(true,390);
  verify(false,390);verify(true,3);tick+=60000;changedLow=rows[20].barTime;verify(true,390);
  Check(markerYs[20]==72,"expired history compares all lows");
  Width=200;verify(false,390);verify(true,3);
  Check(timing.format(1000000).Contains("positionsReused=390 ") &&
    timing.format(1000000).Contains("markerAttempts=390 markersVisible=144 "),"count reused and offscreen markers");
  MarkerProjectionSchedule.setTimer(false);ResetCounts();
  Check(draw(rows,"ready",5) && !hasPendingProjection() && Events.Count(e=>e.StartsWith("position:"))==390,
    "off-timer operations cannot inherit the temporary layout");
  Width=1400;verify(false,390);verify(true,3);
  coordinateDelay=11000;failedPoint=rows[0].barTime;ResetCounts();MarkerProjectionSchedule.setTimer(true);
  Check(draw(rows,"ready",5) && projection.cursor()==1 && markerCount==0 &&
    Events.Count(e=>e.StartsWith("position:"))==2,"failed sample and first direct point use the same 20ms budget");
  failedPoint=0;coordinateDelay=0;verify(false,390);
  Check(markerCount==390,"valid view restarts the failed sample slice");
  period=PERIOD_H1;latest=18000;changedLow=0;
  rows=Enumerable.Range(0,60).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  invalidateHourRepresentatives();verify(false,5);verify(true,3);
  Check(markerCount==5 && markerIndexes[0]==0 && markerIndexes[4]==48
    && Events.Where(e=>e.StartsWith("position:")).SequenceEqual(new[]{"position:3600","position:10800","position:18000"}),
    "verified hourly layout samples the actual representatives");
  rows[11].captureTime=99999;invalidateHourRepresentatives();verify(true,3);
  Check(markerIndexes[0]==0,"capture changes never shift the opening slot");
  MarkerProjectionSchedule.setTimer(false);
  return "PASS verified layout";
 }
 public string RunSlices(){
  Width=1400;Height=900;Objects.Clear();ResetCounts();
  var rows=Enumerable.Range(0,5).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  latest=rows.Last().barTime;coordinateDelay=11000;Api.clock=0;
  Action timer=()=>{tick+=250;Api.clock+=250000;MarkerProjectionSchedule.setTimer(true);};
  timer();
  Check(draw(rows,"ready",5) && hasPendingProjection() && markerPositions.getCount()==2
    && markerCount==0 && Objects.Count==0 && !canKeepMarkers(),"partial positions stay private");
  Check(draw(rows,"ready",5) && markerPositions.getCount()==2 && Events.Count(e=>e.StartsWith("position:"))==2,
    "same timer cannot spend a second slice");
  tick+=60000;Api.clock+=60000000;timer();Check(draw(rows,"ready",5) && projection.cursor()==4 && markerCount==0 && Objects.Count==0
    && fullReads==2,"resume after full price recheck at expiry");
  Check(DrawWorkload.completions.Count==0 && DrawWorkload.applied==0,"deferred work is not complete");
  timer();Check(draw(rows,"ready",5) && !hasPendingProjection() && markerCount==5 && Objects.Count==6
    && markerXs[0]==42 && markerYs[4]==92 && Events.Count(e=>e.StartsWith("position:"))==5
    && DrawWorkload.deferred==2 && DrawWorkload.remaining==4,"one complete publication");
  Check(DrawWorkload.completions.SequenceEqual(new ulong[]{60555}) && DrawWorkload.applied==1,
    "include 55ms projection and 60500ms waiting, then publish once");
  markerPositionCache.prices[2]++;offset=3;ResetCounts();timer();
  Check(draw(rows,"ready",5) && projection.cursor()==2 && markerCount==0 && !needsRedraw()
    && !Events.Any(e=>e.StartsWith("write:")),"keep old objects without stale redraw request");
  offset=5;Width++;timer();Check(draw(rows,"ready",5) && projection.cursor()==2,"width change restarts");
  offset=6;viewRevision++;timer();Check(draw(rows,"ready",5) && projection.cursor()==2,"chart change restarts");
  offset=7;markerPositionCache.prices[2]++;timer();Check(draw(rows,"ready",5) && projection.cursor()==2,"scale change restarts");
  changedLow=3900;tick+=60000;timer();Check(draw(rows,"ready",5) && projection.cursor()==2,"historical change restarts at expiry");
  latestLow=0.75;ResetCounts();timer();
  Check(draw(rows,"ready",5) && projection.cursor()==4 && Events.SequenceEqual(new[]{"position:4200","position:4500"}),
    "unprocessed latest low preserves completed positions");
  coordinateDelay=0;timer();Check(draw(rows,"ready",5) && markerXs[0]==49 && markerYs[1]==72 && markerYs[4]==72 && markerCount==5,"no old coordinates");
  Check(DrawWorkload.checks[markerCancelView]==3 && DrawWorkload.checks[markerCancelPrice]==1
    && DrawWorkload.completions.SequenceEqual(new ulong[]{60555,544}),"only the historical change resets elapsed time");
  viewRevision++;markerPositionCache.failRead=true;coordinateDelay=11000;timer();
  Check(draw(rows,"ready",5) && projection.cursor()==2,"failed view can pause");
  ResetCounts();timer();Check(draw(rows,"ready",5) && projection.cursor()==3
    && Events.SequenceEqual(new[]{"position:3600","position:3900","position:4200"}),
    "22ms anchor checks still allow exactly one new target");
  offset=10;timer();Check(draw(rows,"ready",5) && projection.cursor()==1,"failed anchor check counts toward restart budget");
  markerPositionCache.failRead=false;timer();Check(draw(rows,"ready",5) && projection.cursor()==2,"valid view restarts");
  invalidateHourRepresentatives();Check(projection.cursor()==0 && markerPositions.getCount()==0,"replaced records cancel staging");
  markerPositionCache.failResize=true;timer();
  Check(draw(rows,"ready",5) && !hasPendingProjection() && markerCount==5 && markerXs[0]==52,"storage failure completes directly");
  Check(DrawWorkload.checks[markerCancelView]==5 && DrawWorkload.checks[markerCancelRecords]==1
    && DrawWorkload.completions.Count==2 && DrawWorkload.applied==2,"anchor changes, record replacement and unsplit fallback");
  markerPositionCache.failResize=false;period=PERIOD_H1;
  rows=Enumerable.Range(0,36).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  latest=10800;invalidateHourRepresentatives();timer();
  Check(draw(rows,"ready",5) && projection.cursor()==2 && markerCount==0,"H1 pauses by representative");
  latestLow=0.5;tick+=60000;ResetCounts();timer();
  Check(draw(rows,"ready",5) && markerCount==3 && markerIndexes[0]==0 && markerIndexes[2]==24
    && markerYs[2]==52 && Events.Count(e=>e.StartsWith("position:"))==1,
    "H1 resumes sparse targets with the refreshed hourly low at expiry");
  markerPositionCache.prices[2]++;timer();Check(draw(rows,"ready",5) && hasMarkerSlice(),"H1 restart");
  MarkerProjectionSchedule.setTimer(false);
  Check(draw(rows,"ready",5) && !hasPendingProjection() && markerCount==3,"off-timer call completes immediately");
  clear();Objects.Clear();ResetCounts();period=5;tick=0;offset=0;
  Check(DrawWorkload.checks[markerCancelOther]==1 && DrawWorkload.completions.Count==3,
    "off-timer restart cancels once and clear does not count completed work");
  rows=Enumerable.Range(0,301).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  latest=rows.Last().barTime;latestLow=1;changedLow=0;
  int cycles=0;
  do{
   tick+=100;MarkerProjectionSchedule.setTimer(true);cycles++;
   Check(cycles<=151 && draw(rows,"ready",5),"large run makes progress");
   if(hasMarkerSlice())Check(markerCount==0 && Objects.Count==0,"no partial publication");
  }while(hasMarkerSlice());
  MarkerProjectionSchedule.setTimer(false);
  Check(cycles==151 && DrawWorkload.applied==4 && markerCount==301 && Objects.Count==302 && markerXs[300]==342
    && Events.Count(e=>e.StartsWith("position:"))==301,"301 projections remain linear over idle slices");
  return "PASS slices";
 }
 public string RunIdleRefresh(){
  Objects.Clear();Width=1400;Height=900;
  var rows=Enumerable.Range(0,391).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i}).ToArray();
  latest=rows.Last().barTime;
  Check(draw(rows,"ready",5) && fullReads==1,"initial full read");
  tick=59999;ResetCounts();Check(canKeepMarkers() && fullReads==1 && Events.Count==0,"not due yet");
  tick=60000;panel.pending=true;Check(!canKeepMarkers(),"pending panel");panel.pending=false;
  hoverTime=3600;Check(!canKeepMarkers(),"hover at expiry");hoverTime=0;
  panel.saved=true;Check(!canKeepMarkers(),"selection at expiry");panel.saved=false;
  Width--;Check(!canKeepMarkers(),"different view at expiry");Width++;
  Check(fullReads==1 && Events.Count==0,"invalid candidates keep the deadline");
  offset++;Check(!canKeepMarkers(),"uniform shift needs placement");offset--;
  failedPoint=rows[195].barTime;Check(!canKeepMarkers(),"failed projection invalidates placement");failedPoint=0;
  Check(fullReads==1,"failed samples do not extend freshness");
  changedTime=rows[20].barTime;Check(!canKeepMarkers(),"changed time outside the samples");changedTime=0;
  changedLow=rows[25].barTime;Check(!canKeepMarkers(),"changed low outside the samples");changedLow=0;
  ResetCounts();
  Check(canKeepMarkers() && fullReads==4 && Events.Count(e=>e.StartsWith("position:"))==3,
    "full comparison plus three fixed projections retains layout");
  Check(markerCount==391 && markerXs[0]==42 && markerYs[25]==92 && Objects.Count==392,
    "unchanged placement preserves hits, labels and status");
  tick=119999;ResetCounts();Check(canKeepMarkers() && Events.Count==0 && fullReads==4,"confirmed deadline renewed");
  tick=120000;changedLow=rows[25].barTime;
  Check(!canKeepMarkers() && draw(rows,"ready",5) && markerYs[25]==72,"history correction reaches hit index");
  tick=180000;DrawChartObjectRegistry.registryTick+=15000;
  string last="Saved-Marker-"+latest;
  ObjectDelete(0,last);ResetCounts();
  Check(!canKeepMarkers() && draw(rows,"ready",5) && Objects.ContainsKey(last),"audit restores a missing marker at expiry");
  period=PERIOD_H1;latest=10800;changedLow=0;
  rows=Enumerable.Range(0,36).Select(i=>new M5ObservationHistoryRecord{barTime=3600+300*i,captureTime=3600+300*i}).ToArray();
  invalidateHourRepresentatives();
  Check(draw(rows,"ready",5) && markerCount==3 && markerIndexes[0]==0 && markerIndexes[2]==24,"sparse hourly layout");
  tick+=60000;ResetCounts();
  Check(canKeepMarkers() && Events.Where(e=>e.StartsWith("position:")).SequenceEqual(
    new[]{"position:3600","position:7200","position:10800"}),"idle refresh samples the displayed hourly representatives");
  tick+=60000;changedLow=7200;
  Check(!canKeepMarkers() && draw(rows,"ready",5) && markerYs[1]==72,"corrected hourly low reaches hit index");
  MarkerProjectionSchedule.enabled=true;
  markerPositionCache.failRead=true;ResetCounts();tick+=1000;
  Check(draw(rows,"ready",5) && !hasPendingProjection() && markerCount==3,"first failure draws directly");
  ResetCounts();int passes=DrawWorkload.passes;tick+=1000;
  Check(draw(rows,"ready",5) && hasPendingProjection() && markerCount==0 && DrawWorkload.passes==passes
    && !hasMarkerSlice() && !Events.Any(e=>e.StartsWith("position:")) && DrawWorkload.failures==2,"hold without stale hits");
  tick+=1999;Check(draw(rows,"ready",5) && hasPendingProjection(),"hold for less than 3s");
  tick++;Check(draw(rows,"ready",5) && !hasPendingProjection() && markerCount==3,"forced recovery draw");
  tick++;Check(draw(rows,"ready",5) && hasPendingProjection(),"repeated invalid view");
  markerPositionCache.failRead=false;
  Check(draw(rows,"ready",5) && !hasPendingProjection() && markerCount==3,"recovered view draws immediately");
  MarkerProjectionSchedule.enabled=false;
  return "PASS idle refresh";
 }
 public string RunSelection(){
  Objects.Clear();Width=1400;Height=900;latest=3900;
  var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
  showRecord(rows,0,5);Check(!canKeepMarkers(true,true,"ready"),"first selection requires draw");
  Check(draw(rows,"ready",5),"draw selection");
  int passes=DrawWorkload.passes;ResetCounts();
  Check(canKeepMarkers(true,true,"ready") && !canKeepMarkers(),"selection only reused with sync");
  panel.deletionPending=true;
  Check(!syncSelectedPanel(rows,5) && panel.updates==0,"pending probes do not redraw an unchanged selection");
  panel.deletionPending=false;
  canNext=true;syncSelectedPanel(rows,5);
  Check(panel.updates==1 && DrawWorkload.passes==passes && markerCount==2,"navigation synced without marker pass");
  Check(!canKeepMarkers(false,true,"new run"),"status changed");
  hoverTime=3600;Check(!canKeepMarkers(true,true,"ready"),"selection with hover");hoverTime=0;
  latestLow=0.9;Check(!canKeepMarkers(false,true,"ready"),"changed low");latestLow=1;
  showRecord(rows,1,5);Check(!canKeepMarkers(true,true,"ready"),"new selection must be drawn");
  return "PASS selection";
 }
 public string RunPanelCache(){
  Objects.Clear();Width=1400;Height=900;ElliotPanelSavedAdapter.builds=0;
  var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
  showRecord(rows,0,5);Check(ElliotPanelSavedAdapter.builds==1,"first selection builds once");
  draw(rows,"ready",5);draw(rows,"ready",5);showRecord(rows,0,5);
  Check(ElliotPanelSavedAdapter.builds==1 && panel.updates==0,"redraw and repeated selection reuse display data");
  canNext=true;draw(rows,"ready",5);draw(rows,"ready",5);
  Check(panel.updates==1,"only changed navigation updates saved panel");
  invalidateSavedPanel(3900,4200);draw(rows,"ready",5);
  Check(ElliotPanelSavedAdapter.builds==1,"unrelated updated suffix does not rebuild selected record");
  rows[0].frames[4]=44;invalidateSavedPanel(3600,4200);draw(rows,"ready",5);
  Check(panel.updates==2 && ElliotPanelSavedAdapter.builds==2 && savedPanelCache.data.frame==44,"same-ID observation correction reaches cache");
  rows[0].strength=7;invalidateSavedPanel(3300,3900);draw(rows,"ready",5);
  Check(ElliotPanelSavedAdapter.builds==3 && savedPanelCache.data.strength==7,"independent strength correction rebuilds");
  rows[0].strength=0;rows[0].strengthStatus="failed";invalidateSavedPanel(3600,3900);draw(rows,"ready",5);
  Check(savedPanelCache.data.strength==0 && savedPanelCache.data.strengthStatus=="failed","failed strength hides old value");
  rows[0].strength=8;rows[0].strengthStatus="ready";invalidateSavedPanel(3600,3900);draw(rows,"ready",5);
  Check(savedPanelCache.data.strength==8 && savedPanelCache.data.strengthStatus=="ready","strength recovery updates cache");
  rows[0].id=0;invalidateSavedPanel(3600,3900);draw(rows,"ready",5);Check(savedPanelCache.data.id==0,"deletion is visible");
  int before=ElliotPanelSavedAdapter.builds;
  invalidateSavedPanel();draw(new[]{rows[1]},"outside",5);
  Check(savedPanelCache.data.savedTime==3600 && ElliotPanelSavedAdapter.builds==before,"outside range retains selected snapshot");
  int outsideUpdates=panel.updates;
  draw(new[]{rows[1]},"outside",5);
  Check(panel.updates==outsideUpdates && savedPanelCache.data.hint=="navigate / 選択時刻は表示範囲外、または読込待ち","outside hint stays stable");
  rows[0].id=2;draw(rows,"ready",5);
  Check(savedPanelCache.data.hint=="navigate","return clears outside hint");
  Check(savedPanelCache.data.id==2 && ElliotPanelSavedAdapter.builds==before+1,"returning record rebuilds pending cache");
  showRecord(rows,1,5);before=ElliotPanelSavedAdapter.builds;
  draw(rows,"ready",5);Check(ElliotPanelSavedAdapter.builds==before,"new selection is cached");
  period=PERIOD_H1;draw(rows,"ready",5);Check(ElliotPanelSavedAdapter.builds==before+1,"timeframe switch rebuilds");
  draw(rows,"ready",3);Check(savedPanelCache.data.digits==3 && ElliotPanelSavedAdapter.builds==before+2,"price digits rebuild");
  chartSymbol="USDJPY";draw(rows,"ready",3);Check(savedPanelCache.data.symbol=="USDJPY" && ElliotPanelSavedAdapter.builds==before+3,"symbol switch rebuilds");
  clear();draw(rows,"ready",3);Check(ElliotPanelSavedAdapter.builds==before+4,"clear invalidates cached data");
  var separate=new M5ObservationPanelCache();
  separate.prepare(rows[1],chartSymbol,period,3);before=ElliotPanelSavedAdapter.builds;
  separate.invalidate(3600,3900);separate.prepare(rows[1],chartSymbol,period,3);
  Check(ElliotPanelSavedAdapter.builds==before,"update end is exclusive");
  separate.invalidate(3900,4200);
  Check(separate.data.savedTime==3900 && separate.data.id==rows[1].id,"invalidation preserves snapshot");
  draw(rows,"ready",3);Check(ElliotPanelSavedAdapter.builds==before,"separate cache invalidation is isolated");
  separate.prepare(rows[1],chartSymbol,period,3);
  Check(ElliotPanelSavedAdapter.builds==before+1,"update start is inclusive");
  var details=new M5ObservationDetailSource();
  savedPanelCache.setDetailSource(details);
  draw(rows,"ready",3);draw(rows,"ready",3);
  Check(details.calls==1 && savedPanelCache.data.id==rows[1].id+10,"selected detail cached");
  details.fail=true;invalidateSavedPanel(3900,4200);draw(rows,"ready",3);
  Check(savedPanelCache.data.hint=="詳細取得待ち / navigate","retry adds detail hint");
  Check(details.calls==2 && savedPanelCache.isDetailPending() && savedPanelCache.data.id==rows[1].id,"failed detail replaces old values");
  details.fail=false;draw(rows,"ready",3);
  Check(details.calls==3 && !savedPanelCache.isDetailPending() && savedPanelCache.data.id==rows[1].id+10,"retry recovers");
  rows[0].id=0;showRecord(rows,0,3);
  Check(details.calls==3 && savedPanelCache.data.id==0,"missing marker skips detail query");
  return "PASS panel cache";
 }
'''+rate_cache_fixture().replace("markerPositionCache.owner=this;", "markerPositionCache.owner=this;projection.owner=this;")+record_search_fixture()+marker_name_fixture()+methods+hour_cache_fixture(with_layout=True)+saved_panel_cache_fixture("SavedData")+"}\n"
        result = run_csharp(source, "(New-Object Fixture).Run(); (New-Object Fixture).RunSelection(); (New-Object Fixture).RunPanelCache(); (New-Object Fixture).RunPositions(); (New-Object Fixture).RunDeletion(); (New-Object Fixture).RunBulkSwitch(); (New-Object Fixture).RunIdleRefresh(); (New-Object Fixture).RunSlices(); (New-Object Fixture).RunViewRecovery(); (New-Object Fixture).RunVerifiedLayout(); (New-Object Fixture).RunHidden()")
        self.assertIn("PASS hidden", result)
        self.assertIn("PASS verified layout", result)
        self.assertIn("PASS view recovery", result)
        self.assertIn("PASS slices", result)
        self.assertIn("PASS idle refresh", result)
        self.assertIn("PASS bulk", result)
        self.assertIn("PASS deletion", result)
        self.assertIn("PASS positions", result)
        self.assertIn("PASS selection", result)
        self.assertIn("PASS panel cache", result)


if __name__ == "__main__":
    unittest.main()
