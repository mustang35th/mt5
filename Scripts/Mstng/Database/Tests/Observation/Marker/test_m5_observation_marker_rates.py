"""Exercise production bulk marker lookup and coordinate bookkeeping with API stubs."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_chart_view_cache import direct_view_reads
from Common.test_m5_observation_history_reader import marker_name_fixture, marker_symbol_fixture, DRAWER, observation_drawer_source, extracted_methods, method, run_csharp, marker_hit_fixture
from Observation.Display.test_m5_observation_update_timing import TIMING_API, draw_timing_class, position_result_syntax


def marker_layout_source():
    """Extract rendering and positioning methods from their respective owners."""
    layout = DRAWER.with_name("M5ObservationMarkerLayout.mqh").read_text(encoding="utf-8-sig")
    target = DRAWER.with_name("M5ObservationMarkerTarget.mqh").read_text(encoding="utf-8-sig")
    return observation_drawer_source() + "\n" + layout.replace("M5ObservationMarkerTarget::", "") + "\n" + target


def marker_renderer_source():
    renderer = DRAWER.with_name("M5ObservationMarkerRenderer.mqh").read_text(encoding="utf-8-sig")
    return renderer.replace("M5ObservationMarkerTarget::", "")


def position_cache_fixture(markers=False):
    source = DRAWER.with_name("MarkerPositionCache.mqh").read_text(encoding="utf-8-sig")
    view = DRAWER.with_name("MarkerViewKeyCache.mqh").read_text(encoding="utf-8-sig")
    source = source.replace("this.view.", "this.") + "\n" + view.replace(") const {", ") {")
    methods = extracted_methods(source, ("invalidateView", "getShape",
                                        "clear", "prepare", "preparePoints", "get", "store", "getViewKey", "readPrices", "getPriceRange", "matchesView", "stillInvalid"))
    if markers:
        unchanged = extracted_methods(source, ("matchesUnshiftedPoints",))
        unchanged = unchanged.replace("MarkerProjection samples[3];", "MarkerProjection[] samples=new MarkerProjection[3];")
        methods += unchanged.replace("MarkerScrollVerifier verifier;", "var verifier=new MarkerScrollVerifier{owner=owner};")
        extra = extracted_methods(source.replace("ENUM_MARKER_POSITION_MODE", "int"), (
            "getMarker", "prepareMarkers", "prepareDirectMarkers", "missingMarkerView", "matchesPartialView",
            "matchesPendingLow"))
        extra = extra.replace("int fromX, int fromY,", "ref int fromX, ref int fromY,")
        extra = extra.replace("MarkerPositionResult fromResult", "ref int fromResult")
        extra = extra.replace("this.scroll.find(fromTime, fromLow, fromX, fromY, fromResult)",
                              "this.scroll.find(fromTime, fromLow, ref fromX, ref fromY, ref fromResult)")
        extra = extra.replace("DrawWorkload.recordMarkerProjectionSkip();", "refreshHits++;")
        cache = DRAWER.with_name("MarkerScrollCache.mqh").read_text(encoding="utf-8-sig")
        cache = extracted_methods(cache, ("clear", "capture", "align", "validate", "find", "verifyShift", "findPreviousIndex"))
        cache = cache.replace("this.previous[this.previousCount] = fromPoints[i];",
                              "parent.copiedPoints++; this.previous[this.previousCount] = fromPoints[i];")
        cache = cache.replace("int right = this.previousCount", "parent.coordinateSearches++; int right = this.previousCount")
        cache = cache.replace("int fromX, int fromY,", "ref int fromX, ref int fromY,")
        cache = cache.replace("MarkerPositionResult fromResult", "ref int fromResult")
        cache = cache.replace("ArrayFree(this.previous)", "this.previous=new MarkerProjection[0]")
        cache = cache.replace("ArrayResize(this.previous,", "parent.ArrayResize(ref this.previous,")
        cache = cache.replace("ArraySize(fromPoints)", "fromPoints.Length")
        cache = cache.replace("MarkerScrollVerifier verifier;", "var verifier=new MarkerScrollVerifier{owner=parent.owner};")
        verifier = DRAWER.with_name("MarkerScrollVerifier.mqh").read_text(encoding="utf-8-sig")
        verifier = extracted_methods(verifier, ("verify", "verifyPoint", "getShiftX"))
        verifier = verifier.replace("DrawSyncTiming.project(fromChartId,", "owner.ChartTimePriceToXY((int)fromChartId,")
        verifier = verifier.replace("point.low, pointX, pointY)", "point.low, ref pointX, ref pointY)")
        methods += """
 public Fixture owner;
 int lookupResult;
 MarkerScrollCache scroll;
 public int refreshHits,coordinateSearches,copiedPoints;
 public MarkerPositionCache(){scroll=new MarkerScrollCache{parent=this};}
 class MarkerScrollVerifier { public Fixture owner; int shiftX;
 """ + verifier + """}
 class DrawWorkload {public static void recordAdvance(){} public static void recordMarker(bool series,bool shape,bool shift){}}
 class MarkerScrollCache { public MarkerPositionCache parent;
 int unavailable;
 MarkerProjection[] previous=new MarkerProjection[0];int previousCount,shiftX,nextIndex;string markerShape="";
 """ + position_result_syntax(cache + "}" + extra)
    else:
        methods = methods.replace("this.scroll.clear();", "")
    methods = methods.replace("this.get(fromIndex, fromTime, fromLow, fromX, fromY)", "this.get(fromIndex, fromTime, fromLow, ref fromX, ref fromY)")
    methods = methods.replace("DrawWorkload.recordMarkerCopySkip();", "skips++;")
    methods = direct_view_reads(methods).replace("DrawChartViewCache.getProjectionRevision(fromChartId)", "revisionId")
    methods = methods.replace("DrawWorkload.recordMarkerViewReuse();", "viewHits++;")
    methods = methods.replace("DrawWorkload.recordInvalidRange", "recordInvalidRange")
    methods = methods.replace("DrawWorkload.isActive()", "diagnostics")
    methods = methods.replace("DrawChartViewCache.beginPriceRetry(fromChartId)", "beginPriceRetry()")
    methods = methods.replace("this.readPrices(fromChartId, minimum, maximum)", "this.readPrices(fromChartId, ref minimum, ref maximum)")
    methods = re.sub(r'DrawWorkload\.(recordViewError|recordCheck)\((view\w+|markerViewResumed)', r'\1("\2"', methods)
    for name in ("minimumPrice", "maximumPrice"):
        methods += "public double " + name + "(){" + re.search(r"double " + name + r"\(\) \{([^}]+)\}", source)[1] + "}"
    methods += "public long firstBar(){" + method(source, "firstBar") + "}"
    methods += 'public long getFirstVisibleBar(){' + method(source, "getFirstVisibleBar") + '}'
    methods += 'public string getProjectionKey(){' + method(source, "getProjectionKey") + '}'
    methods += 'public long getBarTime(int fromIndex){' + method(source, "getBarTime") + '}'
    methods = methods.replace("double fromMinimum, double fromMaximum", "ref double fromMinimum, ref double fromMaximum")
    methods = methods.replace("ArrayFree(this.points)", "this.points=new MarkerProjection[0]")
    methods = methods.replace("ArrayResize(this.points,", "ArrayResize(ref this.points,")
    methods = methods.replace("ArraySize(this.points)", "this.points.Length")
    methods = methods.replace("int fromX, int fromY) {", "ref int fromX, ref int fromY) {", 1)
    methods = re.sub(r"(ChartGet(?:Integer|Double)\(.*?, 0, )(\w+)\)", r"\1out \2)", methods)
    return r'''
 MarkerPositionCache markerPositionCache=new MarkerPositionCache();
 public class MarkerPositionCache {
  public struct MarkerProjection {public long barTime;public double low;public int positionX,positionY;}
  public string readShape="",readKey="",invalidRangeKey="";
  bool invalidRange;
  public string invalidPriceRange(){return invalidRangeKey;}
  public int ranges;
  void recordInvalidRange(params object[] args){ranges++;}
  public long revisionId,readRevision,readChart;
  public int viewHits,readWidth,readHeight,skips;
  public bool direct,refreshed;
  MarkerProjection[] points=new MarkerProjection[0];string viewKey="",pendingLabelKey="";long firstVisibleBar;double priceMinimum,priceMaximum;
  public string pendingMarkerKey="";
  const int CHART_FIRST_VISIBLE_BAR=0,CHART_VISIBLE_BARS=1,CHART_SCALE=2,CHART_SHIFT=3,
   CHART_SCALEFIX_11=4,CHART_SCALE_PT_PER_BAR=5,CHART_SHIFT_SIZE=6,CHART_PRICE_MIN=7,CHART_PRICE_MAX=8;
  public long[] settings={400,390,2,1,0,0};public double[] prices={10,1,2};
  public bool failRead,failResize,diagnostics=true;
  public int failedField=-1,lastError,lastCode,viewReads,issues;
  public string lastField="";
  public int retries;
  public bool fixRange;
  bool beginPriceRetry(){retries++;if(fixRange){prices[1]=1;prices[2]=2;}return true;}
  void ResetLastError(){lastError=0;}
  int GetLastError(){return lastError;}
  void recordViewError(string field,int error){lastCode=error;recordCheck(field);}
  public int resumed;
  void recordCheck(string field){lastField=field;issues++;if(field=="markerViewResumed")resumed++;}
  bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
  bool read(int field){
   viewReads++;
   if(failRead || field==failedField){lastError=4200+field;return false;}
   return true;
  }
  bool ChartGetInteger(long chart,int field,int window,out long value){value=settings[field];return read(field);}
  bool ChartGetDouble(long chart,int field,int window,out double value){value=prices[field-6];return read(field);}
  int ArrayResize(ref MarkerProjection[] data,int size){if(failResize)return -1;Array.Resize(ref data,size);return size;}
  string StringFormat(string format,params object[] values){return string.Join("/",values);}
''' + methods + "}\n"


class ProjectionRevisionTests(unittest.TestCase):
    def test_view_issue_identifies_the_first_failed_property(self):
        code = 'using System; public class Fixture {' + position_cache_fixture() + r'''
 public static void Run(){
  string[] keys={"FirstBar","VisibleBars","Scale","Shift","ScaleFix11","ScalePoints","ShiftSize","PriceMin","PriceMax"};
  for(int i=0;i<keys.Length;i++){
   var cache=new MarkerPositionCache{failedField=i};
   cache.prepare(0,500,300,391,false);
   if(cache.getProjectionKey()!="" || cache.issues!=1 || cache.lastCode!=4200+i ||
      cache.lastField!="viewApi"+keys[i] || cache.viewReads!=i+1)throw new Exception(keys[i]);
  }
  var view=new MarkerPositionCache{failedField=6};
  view.settings[3]=0;view.prepare(0,500,300,391,false);
  if(view.issues!=0 || view.viewReads!=8 || view.getProjectionKey()=="")throw new Exception("shift disabled");
  view.settings[0]=-1;view.prepare(0,500,300,391,false);
  if(view.lastField!="viewInvalidFirst")throw new Exception("first");
  view.settings[0]=0;view.settings[1]=0;view.prepare(0,500,300,391,false);
  if(view.lastField!="viewInvalidVisible" || view.lastCode!=0)throw new Exception("visible");
 }
}'''
        run_csharp(code, "[Fixture]::Run()")

    def test_invalid_price_pair_has_only_one_retry(self):
        code = 'using System; public class Fixture {' + position_cache_fixture() + r'''
 public static void Run(){
  foreach(double high in new double[]{1,0,double.NaN,double.PositiveInfinity}){
   var cache=new MarkerPositionCache();
   cache.prices[2]=high;cache.prepare(0,500,300,391,false);
   if(cache.viewReads!=11 || cache.retries!=1 || cache.getProjectionKey()!="" ||
      cache.lastField!="viewRangeRetry" || cache.ranges!=1 || cache.invalidRangeKey=="")throw new Exception("bounded retry");
   cache.fixRange=true;cache.prices[1]=4;cache.prices[2]=3;
   cache.prepare(0,500,300,391,false);
   if(cache.viewReads!=22 || cache.retries!=2 || cache.getProjectionKey()=="" || cache.lastField!="viewRangeRecovered" || cache.ranges!=1 || cache.invalidRangeKey!=""
      || cache.minimumPrice()!=1 || cache.maximumPrice()!=2)throw new Exception("both limits refreshed");
  }
 }
}'''
        run_csharp(code, "[Fixture]::Run()")

    def test_same_scope_only_and_failed_read_retry(self):
        code = 'using System; public class Fixture {' + position_cache_fixture() + r'''
 public static void Run(){
  var cache=new MarkerPositionCache();
  cache.revisionId=1;cache.prepare(0,500,300,4,false);
  cache.failRead=true;
  if(!cache.matchesView(0,500,300)||cache.viewHits!=1)throw new Exception("reuse");
  if(cache.matchesView(0,501,300)||cache.matchesView(0,500,300))throw new Exception("invalid dimensions");
  cache.failRead=false;
  if(!cache.matchesView(0,500,300))throw new Exception("retry");
  cache.prices[2]=3;cache.revisionId++;
  if(cache.matchesView(0,500,300))throw new Exception("FIT changed");
  cache.prepare(0,500,300,4,false);
  if(cache.viewHits!=2)throw new Exception("compare then prepare");
  cache.revisionId=0;cache.failRead=true;
  if(cache.matchesView(0,500,300))throw new Exception("outside scope");
 }
}'''
        run_csharp(code,"[Fixture]::Run()")


def position_syntax(methods):
    methods = position_result_syntax(methods.replace("MarkerPositionResult result;", "int result=0;"))
    methods = methods.replace("low, positionX, positionY, result)", "low, ref positionX, ref positionY, ref result)")
    methods = methods.replace("long fromStartTime, long fromEndTime", "ref long fromStartTime, ref long fromEndTime")
    methods = methods.replace("resolveRateRange(fromRecords, fromPeriod, startTime, endTime)",
                              "resolveRateRange(fromRecords, fromPeriod, ref startTime, ref endTime)")
    methods = methods.replace("DrawChartViewCache.getProjectionRevision(this.chartId)", "markerPositionCache.revisionId")
    methods = methods.replace("DrawSyncTiming.project", "ChartTimePriceToXY").replace("DrawSyncTiming::project", "ChartTimePriceToXY")
    methods = methods.replace("M5ObservationWaveFormatter.waveColor(", "waveColor(")
    return re.sub(r"((?:ChartTimePriceToXY|markerPositionCache\.getMarker)\([^\n]+, )positionX, positionY\)",
                  r"\1ref positionX, ref positionY)", methods)


def rate_cache_fixture():
    """Run the production cache as a separate object; forward only terminal APIs."""
    source = DRAWER.with_name("MarkerPriceCache.mqh").read_text(encoding="utf-8-sig")
    fields = re.findall(r"^    (string|ENUM_TIMEFRAMES|datetime|long|ulong|int|bool|MqlRates) (markerRate\w+);", source, re.M)
    types = {"ENUM_TIMEFRAMES": "int", "datetime": "long"}
    declarations = "\n".join("public "+types.get(kind, kind)+" "+name+('="";' if kind == "string" else ";")
                             for kind, name in fields)
    checked = source.split("struct MarkerRateCheck {", 1)[1].split("\n};", 1)[0]
    declarations += "\nMarkerRateCheck checkedRate;\npublic struct MarkerRateCheck {\n"
    declarations += "\n".join("public " + field for field in re.findall(r"^    ((?:long|ulong|int|MqlRates) \w+;)", checked, re.M))
    declarations += "\n" + extracted_methods(checked, ("capture", "consumeRevision")) + "}\n"
    methods = extracted_methods(source, ("clear", "prepare", "resetLookup", "loadSeriesState", "reuseCurrentRates", "capturePreviousTimes",
                                         "canRefreshLows", "refreshUnchangedLows", "canResumeLows", "updateUnusedLow",
                                         "matchesPreviousTimes", "reloadRates", "isSeriesReused", "hasAdvanced", "hasRefreshed", "canReusePositions", "getLow", "findMarkerRateIndex", "canKeepLows"))
    series = DRAWER.with_name("MarkerSeriesState.mqh").read_text(encoding="utf-8-sig")
    fields = re.findall(r"^    (string|ENUM_TIMEFRAMES|datetime|long|ulong) (\w+);", series, re.M)
    declarations += "\nMarkerSeriesState series;\npublic struct MarkerSeriesState {\n"
    declarations += "\n".join(f"public {types.get(kind, kind)} {name};" for kind, name in fields)
    declarations += "\npublic int compare(MarkerSeriesState fromPrevious,int fromCachedCount){" + method(series.replace("ENUM_MARKER_SERIES_CHANGE", "int"), "compare") + "} }\n"
    categories = re.search(r"enum ENUM_MARKER_SERIES_CHANGE \{([^}]+)", series)[1].split(",")
    declarations += "\n".join(f"const int {name.strip()}={i};" for i, name in enumerate(categories))
    methods = methods.replace("int right = this.markerRateCount", "rateSearches++; int right = this.markerRateCount")
    methods = methods.replace("long priorTimes[];", "long[] priorTimes=null;")
    methods = methods.replace("capturePreviousTimes(long[]", "capturePreviousTimes(ref long[]")
    methods = methods.replace("capturePreviousTimes(priorTimes)", "capturePreviousTimes(ref priorTimes)")
    methods = methods.replace("ArrayResize(fromTimes, count)", "(fromTimes=new long[count]).Length")
    methods = methods.replace("MarkerSeriesState current;", "var current=new MarkerSeriesState();")
    methods = methods.replace("loadSeriesState(MarkerSeriesState", "loadSeriesState(ref MarkerSeriesState")
    methods = methods.replace("loadSeriesState(current,", "loadSeriesState(ref current,")
    methods = methods.replace("fromCurrent.endTime, this.markerRates)", "fromCurrent.endTime, ref this.markerRates)")
    methods = methods.replace("MqlRates rates[];", "MqlRates[] rates=null;")
    methods = methods.replace("this.series.endTime, rates)", "this.series.endTime, ref rates)")
    methods = methods.replace("ZeroMemory(this.series)", "this.series=new MarkerSeriesState()")
    methods = methods.replace("ZeroMemory(this.checkedRate)", "this.checkedRate=new MarkerRateCheck()")
    methods = methods.replace("ENUM_MARKER_SERIES_CHANGE", "int")
    methods = rate_cache_syntax(methods).replace("double fromLow", "ref double fromLow")
    methods = methods.replace("ENUM_TIMEFRAMES", "int")
    methods = methods.replace("ArrayFree(this.markerRates)", "ArrayFree(ref this.markerRates)")
    positions = DRAWER.with_name("MarkerPositionCache.mqh").read_text(encoding="utf-8-sig")
    modes = re.search(r"enum ENUM_MARKER_POSITION_MODE \{([^}]+)", positions)[1].split(",")
    constants = "\n".join(f"const int {name.strip()}={i};" for i, name in enumerate(modes))
    return constants + position_cache_fixture(True) + r'''
 MarkerPriceCache markerPriceCache;
 public Fixture(){markerPositionCache.owner=this;markerPriceCache=new MarkerPriceCache(this);}
 public class MarkerPriceCache {
  const int PERIOD_M5=5;
  Fixture owner;
  public int rateSearches;
  public MqlRates[] markerRates=new MqlRates[0];
  public MarkerPriceCache(Fixture value){owner=value;clear();}
  static void ArrayFree<T>(ref T[] values){values=new T[0];}
  long SeriesInfoInteger(string symbol,int period,int property){return owner.SeriesInfoInteger(symbol,period,property);}
  static int PeriodSeconds(int period){return period*60;}
  long iTime(string symbol,int period,int shift){return SeriesInfoInteger(symbol,period,SERIES_LASTBAR_DATE)-shift*period*60;}
  ulong GetTickCount64(){return owner.GetTickCount64();}
  int CopyRates(string symbol,int period,long start,long end,ref MqlRates[] values){return owner.CopyRates(symbol,period,start,end,ref values);}
  int CopyRates(string symbol,int period,long start,int count,ref MqlRates[] values){return owner.CopyRates(symbol,period,start,count,ref values);}
'''+declarations+methods+"}\n"


def rate_cache_syntax(methods):
    return methods.replace("MqlRates latestRate[1];", "MqlRates[] latestRate=new MqlRates[1];").replace(
        "lastBar, 1, latestRate)", "lastBar, 1, ref latestRate)")


class MarkerRatesTests(unittest.TestCase):
    def test_bulk_lookup_failure_refresh_and_hourly_coordinates(self):
        methods = extracted_methods(marker_layout_source(), ("targetTime", "resolveRateRange", "prepareMarkerRates", "prepareMarkerPosition"))
        methods += extracted_methods(marker_renderer_source(), ("isSelectedMarker", "getMarkerColor", "drawMarker"))
        methods = methods.replace("ENUM_TIMEFRAMES", "int").replace("M5ObservationDrawTiming *", "M5ObservationDrawTiming ")
        methods = methods.replace("getLow(markerTime, low)", "getLow(markerTime, ref low)")
        methods = position_syntax(methods)
        methods = rate_cache_syntax(methods)
        source = r'''
using System;
using System.Linq;
using System.Globalization;
using System.Text.RegularExpressions;
'''+TIMING_API[TIMING_API.index('public class Api'):]+draw_timing_class()+marker_symbol_fixture()+r'''
public struct MqlRates { public long time; public double low; }
public class M5ObservationHistoryRecord {
    public string correctionState="";
    public long barTime,id=1; public bool isPreviousRun;
    public int[] frames={0,1,2,3,4,5,6};
}
public class Fixture : Api {
    class Projection { public void capture(long time,double low,int x,int y){} }
    Projection projection=new Projection();
    public bool markerLayoutComplete;
    MarkerHitIndex markerPositions=new MarkerHitIndex();
    bool renderMarker(M5ObservationHistoryRecord row,int index,int width,int height,int period) {
        markerPositions.reserve(1);
        if(!prepareMarkerPosition(row,index,width,height,period))return false;
        return drawMarker(row,index,markerPositions.getX(0),markerPositions.getY(0),period,
                          isSelectedMarker(row,period,selectedTime),markerHits);
    }
    static int PeriodSeconds(int period){return period==16385?3600:period*60;}
    const int PERIOD_CURRENT=0,PERIOD_M5=5,PERIOD_H1=16385,clrSilver=10,clrDimGray=11,clrGold=12,ANCHOR_CENTER=0;
    int chartId=0,calls,lastPeriod,lastColor;
    long selectedTime,lastStart,lastEnd,convertedTime;
    double convertedLow;
    bool fail;
    const int SERIES_LASTBAR_DATE=1,SERIES_FIRSTDATE=2,SERIES_BARS_COUNT=3,SERIES_SYNCHRONIZED=4;
    long seriesLast,seriesFirst,seriesCount;bool synchronized;
    ulong tick;
    int bulkCalls,singleCalls;
    long SeriesInfoInteger(string symbol,int period,int property){
        if(property==SERIES_LASTBAR_DATE)return seriesLast;
        if(property==SERIES_FIRSTDATE)return seriesFirst;
        if(property==SERIES_BARS_COUNT)return seriesCount;
        return synchronized ? 1 : 0;
    }
    ulong GetTickCount64(){return tick;}
    int nextX=30,nextY=40;
    string lastName,lastText;
    MqlRates[] input=new MqlRates[0];
    static int ArraySize<T>(T[] values) {return values.Length;}
    static int MathMax(int left,int right) {return Math.Max(left,right);}
    static int MathMin(int left,int right) {return Math.Min(left,right);}
    static string IntegerToString(long value) {return value.ToString();}
    static int waveColor(int value) {return value;}
    int CopyRates(string symbol,int period,long start,long end,ref MqlRates[] rates) {
        calls++;bulkCalls++;lastPeriod=period;lastStart=start;lastEnd=end;
        if(fail) return -1;
        rates=input.Where(rate=>rate.time>=start && rate.time<=end).ToArray();return rates.Length;
    }
    int CopyRates(string symbol,int period,long start,int count,ref MqlRates[] rates){
        calls++;singleCalls++;if(fail)return -1;
        rates=input.Where(rate=>rate.time==start).Take(count).ToArray();return rates.Length;
    }
    bool ChartTimePriceToXY(int chart,int pane,long time,double low,ref int x,ref int y) {
        convertedTime=time;convertedLow=low;x=nextX;y=nextY;return true;
    }
    bool drawLabel(string name,string text,int x,int y,int size,int color,string tip,int z,int anchor) {
        lastName=name;lastText=text;lastColor=color;return true;
    }
    static void Check(bool ok) {if(!ok) throw new Exception("marker rates mismatch");}
    public string Run() {
        markerHits.reserve(20);
        var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},
            new M5ObservationHistoryRecord{barTime=3900},new M5ObservationHistoryRecord{barTime=4200}};
        input=new[]{new MqlRates{time=3600,low=1.1},new MqlRates{time=4200,low=1.2}};
        Check(prepareMarkerRates(rows,"EURUSD",5) && calls==1 && lastStart==3600 && lastEnd==4200);
        Check(renderMarker(rows[0],0,100,100,5) && !renderMarker(rows[1],1,100,100,5));
        Check(renderMarker(rows[2],2,100,100,5) && calls==1 && markerCount==2);
        Check(markerIndexes[1]==2 && markerXs[1]==30 && markerYs[1]==52);
        Check(convertedTime==4200 && convertedLow==1.2 && lastColor==6);
        input[1].low=0.9;
        Check(prepareMarkerRates(rows,"EURUSD",1) && lastPeriod==1 && calls==2);
        nextY=200;Check(renderMarker(rows[2],2,100,100,1) && convertedLow==0.9 && markerYs[2]==76);
        nextY=-200;Check(renderMarker(rows[0],0,100,100,1) && markerYs[3]==18);
        nextX=4;Check(!renderMarker(rows[0],0,100,100,1) && markerCount==4);nextX=30;
        fail=true;Check(!prepareMarkerRates(rows,"EURUSD",5) && findMarkerRateIndex(3600)==-1);
        Check(!renderMarker(rows[0],0,100,100,5));fail=false;
        input=new MqlRates[0];Check(!prepareMarkerRates(rows,"EURUSD",5));
        int before=calls;Check(!prepareMarkerRates(new M5ObservationHistoryRecord[0],"EURUSD",5) && calls==before);
        input=new[]{new MqlRates{time=3600,low=1.3}};
        var hourly=new[]{rows[1],rows[2]};
        Check(prepareMarkerRates(hourly,"EURUSD",PERIOD_H1) && lastPeriod==PERIOD_H1);
        Check(lastStart==3600 && lastEnd==3600 && renderMarker(rows[2],2,100,100,PERIOD_H1));
        Check(convertedTime==3600 && lastName=="Marker-4200" && lastColor==4);
        Check(isSelectedMarker(rows[2],PERIOD_H1,6900) && !isSelectedMarker(rows[2],PERIOD_H1,7200));
        Check(!isSelectedMarker(rows[2],5,6900) && isSelectedMarker(rows[2],5,4200));
        selectedTime=3900;Check(renderMarker(rows[2],2,100,100,PERIOD_H1) && lastColor==clrGold);
        Check(lastText=="●");
        rows[2].isPreviousRun=true;
        Check(renderMarker(rows[2],2,100,100,PERIOD_H1) && lastText=="○");
        rows[2].correctionState="APPLIED";
        Check(renderMarker(rows[2],2,100,100,PERIOD_H1) && lastText=="◆");
        rows[2].correctionState="ANALYSIS_FAILED";
        Check(renderMarker(rows[2],2,100,100,PERIOD_H1) && lastText=="×");
        selectedTime=0;rows[2].id=0;
        Check(renderMarker(rows[2],2,100,100,PERIOD_H1) && lastText=="?" && lastColor==clrDimGray);
        input[0].low=0;prepareMarkerRates(hourly,"EURUSD",PERIOD_H1);
        Check(!renderMarker(rows[2],2,100,100,PERIOD_H1));
        return "PASS";
    }
    public string RunCache(){
        var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
        input=new[]{new MqlRates{time=3600,low=1.1},new MqlRates{time=3900,low=1.2}};
        seriesLast=4200;seriesFirst=3600;seriesCount=3;synchronized=true;tick=100;
        Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==1);
        for(int i=0;i<10;i++)Check(prepareMarkerRates(rows,"EURUSD",5));
        Check(bulkCalls==1 && singleCalls==0);
        input[0].low=0.8;tick=60099;Check(prepareMarkerRates(rows,"EURUSD",5) && markerRates[0].low==1.1);
        tick=60100;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==2 && markerRates[0].low==0.8);
        seriesLast=3900;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==3);
        input[1].low=0.7;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==3 && singleCalls==1 && markerRates[1].low==0.7);
        fail=true;Check(!prepareMarkerRates(rows,"EURUSD",5) && markerRateCount==0);
        fail=false;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==4);
        seriesLast=4200;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==5);
        seriesCount++;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==6);
        seriesFirst=3300;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==7);
        synchronized=false;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==8);
        synchronized=true;Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==9);
        Check(prepareMarkerRates(rows,"USDJPY",5) && bulkCalls==10);
        Check(prepareMarkerRates(rows,"USDJPY",1) && bulkCalls==11);
        Check(prepareMarkerRates(new[]{rows[1]},"USDJPY",1) && bulkCalls==12);
        tick=1;Check(prepareMarkerRates(new[]{rows[1]},"USDJPY",1) && bulkCalls==13);
        Check(!prepareMarkerRates(new M5ObservationHistoryRecord[0],"USDJPY",1) && markerRateCount==0);
        Check(prepareMarkerRates(rows,"USDJPY",1) && bulkCalls==14);
        fail=true;seriesCount++;Check(!prepareMarkerRates(rows,"USDJPY",1) && markerRateCount==0);
        fail=false;Check(prepareMarkerRates(rows,"USDJPY",1) && bulkCalls==16);
        seriesLast=4500;seriesCount++;tick+=61000;
        Check(prepareMarkerRates(rows,"USDJPY",5) && !markerPriceCache.hasAdvanced());
        seriesLast+=300;seriesCount++;
        Check(prepareMarkerRates(rows,"USDJPY",5) && markerPriceCache.hasAdvanced()
            && markerPriceCache.canReusePositions() && !markerPriceCache.isSeriesReused());
        seriesLast+=600;seriesCount++;
        Check(prepareMarkerRates(rows,"USDJPY",5) && !markerPriceCache.canReusePositions());
        // H1 uses only its own current bar, even when the observation is at xx:55.
        var hourly=new[]{new M5ObservationHistoryRecord{barTime=6900}};
        seriesLast=3600;Check(prepareMarkerRates(hourly,"USDJPY",PERIOD_H1));
        int bulk=bulkCalls,single=singleCalls;input[0].low=0.5;
        Check(prepareMarkerRates(hourly,"USDJPY",PERIOD_H1) && bulkCalls==bulk && singleCalls==single+1 && markerRates[0].low==0.5);
        // Missing latest bar in a partial copy forces a full retry.
        markerRateCount=0;input=new[]{new MqlRates{time=3300,low=1}};
        hourly=new[]{new M5ObservationHistoryRecord{barTime=3300},new M5ObservationHistoryRecord{barTime=3600}};
        Check(prepareMarkerRates(hourly,"USDJPY",5));bulk=bulkCalls;
        input=new[]{input[0],new MqlRates{time=3600,low=0.6}};
        Check(prepareMarkerRates(hourly,"USDJPY",5) && bulkCalls==bulk+1 && findMarkerRateIndex(3600)>=0);
        double low=99;
        Check(markerPriceCache.getLow(3600,ref low) && low==0.6);
        Check(!markerPriceCache.getLow(3500,ref low) && low==0);
        var refreshed=new MarkerPriceCache(this);
        input=new[]{new MqlRates{time=2700,low=1},new MqlRates{time=3000,low=1},new MqlRates{time=3600,low=1}};
        Check(refreshed.prepare("USDJPY",5,2700,3600));
        tick+=60000;input=new[]{input[0],new MqlRates{time=3300,low=1},input[2]};
        Check(refreshed.prepare("USDJPY",5,2700,3600) && !refreshed.canReusePositions());
        input=new[]{input[1],new MqlRates{time=3600,low=0.6}};
        var otherCache=new MarkerPriceCache(this);
        Check(!otherCache.getLow(3600,ref low));
        Check(otherCache.prepare("USDJPY",5,3300,3600));
        markerPriceCache.clear();
        Check(!markerPriceCache.getLow(3600,ref low) && low==0 && markerPriceCache.markerRates.Length==0);
        Check(otherCache.getLow(3600,ref low) && low==0.6);
        bulk=bulkCalls;Check(prepareMarkerRates(hourly,"USDJPY",5) && bulkCalls==bulk+1);
        return "PASS cache";
    }
    public void RunResumeRates(){
        input=new[]{new MqlRates{time=3600,low=1.1},new MqlRates{time=3900,low=1.2}};
        seriesFirst=300;seriesCount=12;seriesLast=3900;synchronized=true;tick=10;
        Check(markerPriceCache.prepare("EURUSD",5,3600,3900));
        double low=0;
        Check(markerPriceCache.getLow(3600,ref low));
        input[1].low=0.9;Check(markerPriceCache.canResumeLows("EURUSD",5,0) && markerRates[1].low==0.9);
        input[1].low=0.8;Check(markerPriceCache.canResumeLows("EURUSD",5,1) && markerRates[1].low==0.8);
        Check(markerPriceCache.getLow(3900,ref low) && low==0.8);
        input[1].low=0.7;Check(!markerPriceCache.canResumeLows("EURUSD",5,2) && markerRates[1].low==0.8);
        tick+=60000;Check(!markerPriceCache.canResumeLows("EURUSD",5,3) && markerRates[1].low==0.8);
        Check(markerPriceCache.prepare("EURUSD",5,3600,3900) && markerRates[1].low==0.7);
        tick+=60000;input[0].low=0.5;input[1].low=0.6;
        Check(!markerPriceCache.canResumeLows("EURUSD",5,4) && markerRates[1].low==0.7);
        input[0].low=1.1;input[1].time++;
        Check(!markerPriceCache.canResumeLows("EURUSD",5,5) && markerRates[1].low==0.7);
        input[1].time--;Check(markerPriceCache.canResumeLows("EURUSD",5,6) && markerRates[1].low==0.6);
        seriesLast+=300;seriesCount++;Check(!markerPriceCache.canResumeLows("EURUSD",5,7));
    }
    public void RunCheckedRates(){
        var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
        input=new[]{new MqlRates{time=3600,low=1.1},new MqlRates{time=3900,low=1.2}};
        seriesFirst=300;seriesCount=12;seriesLast=3900;synchronized=true;tick=10;
        markerPositionCache.revisionId=11;
        Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==1);
        input[1].low=0.8;
        Check(!markerPriceCache.canKeepLows("EURUSD",5,11) && markerRates[1].low==1.2);
        Check(prepareMarkerRates(rows,"EURUSD",5) && singleCalls==1 && markerRates[1].low==0.8);
        input[1].low=0.7;
        Check(prepareMarkerRates(rows,"EURUSD",5) && singleCalls==2 && markerRates[1].low==0.7);
        Check(markerPriceCache.canKeepLows("EURUSD",5,11));
        Check(prepareMarkerRates(rows,"EURUSD",5) && singleCalls==3);
        Check(markerPriceCache.canKeepLows("EURUSD",5,11));
        markerPositionCache.revisionId++;input[1].low=0.6;
        Check(prepareMarkerRates(rows,"EURUSD",5) && singleCalls==5 && markerRates[1].low==0.6);
        tick+=100;Check(markerPriceCache.canKeepLows("EURUSD",5,12));
        tick--;input[1].low=0.55;
        Check(prepareMarkerRates(rows,"EURUSD",5) && singleCalls==7 && markerRates[1].low==0.55);
        Check(markerPriceCache.canKeepLows("EURUSD",5,12));
        seriesCount++;input[1].low=0.5;
        Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==2 && markerRates[1].low==0.5);
        Check(markerPriceCache.canKeepLows("EURUSD",5,12));
        tick+=60000;
        Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==3);
        Check(markerPriceCache.canKeepLows("EURUSD",5,12));
        synchronized=false;fail=true;
        Check(!prepareMarkerRates(rows,"EURUSD",5) && markerRateCount==0);
        synchronized=true;fail=false;
        Check(prepareMarkerRates(rows,"EURUSD",5) && bulkCalls==5);
        Check(markerPriceCache.canKeepLows("EURUSD",5,12));
        var incomplete=new[]{new M5ObservationHistoryRecord(),rows[0],rows[1],new M5ObservationHistoryRecord()};
        int before=singleCalls;
        Check(prepareMarkerRates(incomplete,"EURUSD",5) && singleCalls==before+1);
        long start=1,end=1;
        Check(!resolveRateRange(new[]{rows[1],rows[0]},5,ref start,ref end) && start==3600 && end==3900);
        Check(!resolveRateRange(incomplete,PERIOD_H1,ref start,ref end) && start==3600 && end==3600);
        Check(!resolveRateRange(new M5ObservationHistoryRecord[0],5,ref start,ref end) && start==0 && end==0);
        Check(resolveRateRange(new[]{rows[0],null,rows[1]},5,ref start,ref end) && start==3600 && end==3900);
        Check(markerPriceCache.canKeepLows("EURUSD",5,12));
        Check(prepareMarkerRates(new[]{rows[1]},"EURUSD",5) && lastStart==3900 && lastEnd==3900);
        Check(markerPriceCache.canKeepLows("EURUSD",5,12));
        Check(prepareMarkerRates(rows,"EURUSD",PERIOD_H1) && lastPeriod==PERIOD_H1 && lastStart==3600 && lastEnd==3600);
    }
'''
        fixture_start = source.index("public class Fixture")
        source = source[:fixture_start] + re.sub(r"(?<!\.)\b(markerRates|markerRateCount|findMarkerRateIndex)\b",
                                               r"markerPriceCache.\1", source[fixture_start:])
        self.assertIn("PASS cache", run_csharp(source + rate_cache_fixture() + marker_hit_fixture() + marker_name_fixture() + methods + "}",
                                               "(New-Object Fixture).RunResumeRates(); (New-Object Fixture).RunCheckedRates(); (New-Object Fixture).Run(); (New-Object Fixture).RunCache()"))


if __name__ == "__main__":
    unittest.main()
