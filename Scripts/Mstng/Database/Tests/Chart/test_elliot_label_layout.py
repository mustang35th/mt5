"""Check Elliott label order, shared point projections and right-edge positioning."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_chart_view_cache import direct_view_reads
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp
from Timing.test_wave_draw_timing import label_fixture
from Chart.test_elliot_label_coordinates import position_cache_fixture

DRAW = ROOT / "Include/Mstng/Draw"



def label_cache_fixture():
    source = (DRAW / "Wave/Label/ElliotLabelPositionCache.mqh").read_text(encoding="utf-8-sig")
    conversion = (DRAW / "Wave/Label/ElliotLabelConversionState.mqh").read_text(encoding="utf-8-sig")
    conversion_methods = extracted_methods(conversion.replace(") const", ")"), (
        "reset", "beginFrame", "markFailure", "hasFailure", "shouldSkip", "recordInverse"))
    index = (DRAW / "Wave/Label/ElliotLabelPositionIndex.mqh").read_text(encoding="utf-8-sig")
    scale = (DRAW / "Wave/Label/ElliotLabelPriceScale.mqh").read_text(encoding="utf-8-sig")
    source = source.replace("NULL", "null").replace("DrawSyncTiming::project", "ChartTimePriceToXY")
    source = source.replace("DrawSyncTiming::inverse", "ChartXYToTimePrice")
    scale = scale.replace("NULL", "null").replace("MathAbs(", "Math.Abs(").replace("this.interpolateMeasured(fromRow, fromPrice)", "this.interpolateMeasured(fromRow, ref fromPrice)")
    rows = (DRAW / "Wave/Label/ElliotLabelRowPriceCache.mqh").read_text(encoding="utf-8-sig")
    row_methods = extracted_methods(rows, ("clear", "begin", "slotFor", "tryRowPrice", "store", "canReuseRow"))
    row_methods = row_methods.replace("ElliotLabelPriceScale ", "PriceScale ").replace("WaveDrawTiming *", "WaveDrawTiming ")
    row_methods = row_methods.replace("double fromPrice) {", "ref double fromPrice) {").replace("NULL", "null")
    index_methods = extracted_methods(index, (
        "reset", "first", "nextCandidate", "markUsed", "retainFrame", "allocate", "rebuildIndex", "bucket", "link")).replace("ENUM_TIMEFRAMES", "int")
    right_cache = (DRAW / "Wave/Label/ElliotLabelRightPositionCache.mqh").read_text(encoding="utf-8-sig")
    right = method(right_cache, "resolve").replace("DrawSyncTiming::project", "ChartTimePriceToXY")
    right = right.replace("DrawSyncTiming::inverse", "ChartXYToTimePrice")
    wrapper = method(source, "resolveRightPosition").replace(", toTime, toX)", ", ref toTime, ref toX)")
    right = right.replace("window, toTime, ignoredPrice)", "out window, out toTime, out ignoredPrice)")
    right = right.replace("fromPrice, toX, ignoredY)", "fromPrice, out toX, out ignoredY)")
    prepare = method(source, "begin").replace("readView(latest, count)", "readView(ref latest, ref count)")
    prepare = prepare.replace("DrawWorkload::recordCheck", "recordCheck")
    read_view = direct_view_reads(method(source, "readView"))
    projection = method(source, "prepareProjection").replace(
        "ElliotLabelViewDiagnostics diagnostics;", "var diagnostics=new ViewDiagnostics();")
    diagnostics = (DRAW / "Wave/Label/ElliotLabelViewDiagnostics.mqh").read_text(encoding="utf-8-sig")
    view_change = extracted_methods(diagnostics, ("capture", "recordViewChange"))
    view_change = view_change.replace("getPriceRange(this.previousMinimum, this.previousMaximum)",
                                      "getPriceRange(ref this.previousMinimum, ref this.previousMaximum)")
    view_change = view_change.replace("getPriceRange(minimum, maximum)", "getPriceRange(ref minimum, ref maximum)")
    retain = extracted_methods(source, ("retainFrame",)).replace("ENUM_TIMEFRAMES", "int")
    read_view = re.sub(r'(ChartGetInteger\(.*?, 0, )(\w+)\)', r'\1out \2)', read_view)
    project = method(source, "project").replace("this.points.get(i, fromTime, fromPrice, fromX, fromY)",
                                               "this.points.get(i, fromTime, fromPrice, ref fromX, ref fromY)")
    project = project.replace("this.projectPoint(fromTime, fromPrice, fromX, fromY)",
                              "this.projectPoint(fromTime, fromPrice, out fromX, out fromY)")
    point = method(source, "projectPoint").replace("ChartTimePriceToXY(0, 0, fromTime, fromPrice, fromX, fromY)",
                              "ChartTimePriceToXY(0, 0, fromTime, fromPrice, out fromX, out fromY)")
    offset = "  fromPrice=0;\n" + method(source, "offsetPrice")
    offset = re.sub(r"((?:tryOffsetPrice|tryRowPrice|tryCalculatedPrice)\(.*?, )fromPrice\)", r"\1ref fromPrice)", offset)
    offset = offset.replace("targetY, fromPrice, cacheable)", "targetY, ref fromPrice, ref cacheable)")
    price_methods = extracted_methods(source, ("tryOffsetPrice", "tryCalculatedPrice", "convertOffsetPrice"))
    price_methods = price_methods.replace("double fromPrice", "ref double fromPrice").replace("bool fromCacheable", "ref bool fromCacheable")
    price_methods = price_methods.replace("window, time, fromPrice)", "out window, out time, out fromPrice)")
    price_methods = price_methods.replace("calculateRowPrice(fromTargetY, fromPrice,", "calculateRowPrice(fromTargetY, out fromPrice,")
    price_methods = price_methods.replace("DrawSyncTiming.recordOffscreenSkip()", "skips++")
    price_methods += extracted_methods(source, ("storeOffsetPrice", "skipOutsideView", "recordInvalidInverse", "registerPoint"))
    price_methods = price_methods.replace("ENUM_TIMEFRAMES", "int")
    prepare_scale = method(scale, "preparePriceScale").replace("getPriceRange(minimum, maximum)", "getPriceRange(ref minimum, ref maximum)")
    capacity = re.search(r'ELLIOT_LABEL_POSITION_CAPACITY (\d+)', index)[1]
    slots = re.search(r'int rowKeys\[(\d+)\]', rows)[1]
    price_range = method(source, "getPriceRange").replace("fromMinimum, fromMaximum)", "ref fromMinimum, ref fromMaximum)")
    buckets = re.search(r'int heads\[(\d+)\]', index)[1]
    projection = direct_view_reads(projection)
    coordinate = (DRAW / 'Wave/Label/ElliotLabelCoordinateCache.mqh').read_text(encoding='utf-8-sig')
    shift = method(coordinate, 'shiftBar').replace('ArraySize(this.points)', 'this.points.Length').replace('this.view.', 'this.')
    shift = shift.replace('DrawSyncTiming::project', 'ChartTimePriceToXY').replace('actualX, actualY)', 'out actualX, out actualY)')
    shift = shift.replace('WaveDrawTiming::', 'WaveDrawTiming.').replace('NULL', 'null')
    marker = position_cache_fixture().replace('public class ElliotLabelCoordinateCache {',
        'public class ElliotLabelCoordinateCache { public bool shiftBar(int fromWidth,int fromHeight,long fromPrevious,WaveDrawTiming fromTiming){' + shift + '}')
    return r'''
public class LabelPositions : Chart {
''' + marker[marker.index(" public class ElliotLabelCoordinateCache"):]+ r'''
 struct ElliotLabelOffset {public bool ready;public int distance,timeFrame;public double price;}
 public ElliotLabelCoordinateCache points=new ElliotLabelCoordinateCache();
 ElliotLabelOffset[] offsets=new ElliotLabelOffset[''' + capacity + r'''];
 RowCache rows=new RowCache();
 class RowCache {
 const int slots=''' + slots + r''';
 int[] rowKeys=new int[slots];double[] rowPrices=new double[slots];
 int confirmed,lowRow,highRow;int rowGeneration;int[] rowGenerations=new int[slots];bool[] rowMeasured=new bool[slots];
 const int INT_MAX=int.MaxValue;
''' + row_methods + r'''
 }
 bool pointsReady;
 string rightKey="";
 const int labelViewUnavailable=1,labelKeyUnavailable=2;
 public int unavailable;
 void recordCheck(int reason){unavailable=reason;}
 string StringFormat(string format,params object[] values){return string.Join("/",values);}
 public string getFrameView(){''' + method(source, "getFrameView") + r'''}
 long latestBar;int barCount,chartWidth,chartHeight;
 PositionIndex positionIndex=new PositionIndex();
 class PositionIndex {
 int nextIndex,firstFree;
 int[] links=new int[''' + capacity + r'''];
 bool[] used=new bool[''' + capacity + r'''];
 int[] heads=new int[''' + buckets + r'''];
''' + index_methods + r'''
 }
 static void ArrayInitialize(int[] values,int value){for(int i=0;i<values.Length;i++)values[i]=value;}
 public bool getPriceRange(ref long fromHeight,ref double fromMinimum,ref double fromMaximum){
''' + price_range + r'''}
 public long latest=600,width=1000,height=501;public int count=10000;
 const int _Symbol=1,_Period=5,CHART_WIDTH_IN_PIXELS=1,CHART_HEIGHT_IN_PIXELS=2;
 static int ArraySize<T>(T[] values){return values.Length;}
 public long previous;long iTime(int symbol,int frame,int shift){return shift==1?previous:latest;}
 int Bars(int symbol,int frame){return count;}
 bool ChartGetInteger(int chart,int field,int window,out long value){value=field==1?width:height;return true;}
 public void beginFrame(){''' + method(source, "beginFrame") + r'''}
 public bool hasConversionFailure(){
''' + method(source, "hasConversionFailure") + r'''}
 public void clear(){
''' + method(source, "clear") + r'''}
 class Conversion {
  bool conversionFailed;
  int[] failedX=new int[8],failedY=new int[8],failedAttempts=new int[8];
  int nextSlot;
  void ArrayInitialize(int[] values,int value){Array.Clear(values,0,values.Length);}
''' + conversion_methods + r'''
 }
 Conversion conversion=new Conversion();
 public int skips;
 RightCache rightCache=new RightCache(),localRight=new RightCache();
 string failedView="",retryView="";
 ulong retryTick,retryDelay;
 public bool waitForRange(ulong fromNow){''' + method(source, 'waitForRange').replace('datetime latest','long latest').replace('this.readView(latest, count)', 'this.readView(ref latest, ref count)') + r'''}
 int localCount;
 long[] localTimes=new long[32]; double[] localPrices=new double[32];
 int[] localX=new int[32],localY=new int[32];
 public bool resolveRightPosition(int fromX,int fromY,double fromPrice,ref long toTime,ref int toX){
''' + wrapper + r'''}
 class RightCache:Chart {
 public void clear(){''' + method(right_cache, "clear") + r'''}
 int rightCount,mainHeight;
 bool canShareRow(int fromRow,int fromY){''' + method(right_cache, "canShareRow") + r'''}
 public void beginDraw(int fromHeight){''' + method(right_cache, "beginDraw") + r'''}
 int[] rightTargets=new int[32],rightRows=new int[32],rightPositions=new int[32];
 long[] rightTimes=new long[32];
 public bool resolve(int fromX,int fromY,double fromPrice,bool fromReady,Conversion fromConversion,ref long toTime,ref int toX){
''' + right + r'''}
 }
 public bool canCheckMeasured(){return priceScale.canCheckMeasured();}
 PriceScale priceScale=new PriceScale();
 class PriceScale {
 int chartHeight;
 int sampleCount;
 int[] sampleRows=new int[8]; double[] samplePrices=new double[8];
 void sampleRow(int fromRow,double fromPrice){''' + method(scale,"sampleRow") + r'''}
 bool interpolateMeasured(int fromRow,ref double fromPrice){''' + method(scale,"interpolateMeasured") + r'''}
 int scaleMatches,firstRow,lastRow;
 bool measuredOnly;
 public bool canCheckMeasured(){
''' + method(scale, "canCheckMeasured") + r'''}
 double bottomPrice,topPrice,rowStep;
 const int _Digits=3;
 const double _Point=0.001;
 bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 public void disable(){
''' + method(scale, "disable") + r'''}
 public bool hasVerifiedRows(){
''' + method(scale, "hasVerifiedRows") + r'''}
 public bool preparePriceScale(ElliotLabelCoordinateCache fromPoints,int fromHeight){
''' + prepare_scale + r'''}
 public void verifyRowPrice(int fromRow,double fromPrice,WaveDrawTiming fromTiming){
''' + method(scale, "verifyRowPrice") + r'''}
 public void includeVerifiedRow(int fromRow){
''' + method(scale, "includeVerifiedRow").replace("MathMin(", "Math.Min(").replace("MathMax(", "Math.Max(") + r'''}
 public bool calculateRowPrice(int fromRow,out double fromPrice,WaveDrawTiming fromTiming){
  fromPrice=0;
''' + method(scale, "calculateRowPrice").replace("MathAbs(", "Math.Abs(") + r'''}
 }
 WaveDrawTiming timing;
 class ViewDiagnostics {
 string previousKey;long previousFirst,latestBar;int barCount;double previousMinimum,previousMaximum;
''' + view_change + r'''
 }
''' + retain + price_methods + r'''
 bool projectPoint(long fromTime,double fromPrice,out int fromX,out int fromY){
''' + point + r'''}
 public void begin(WaveDrawTiming fromTiming=null){
''' + prepare + r'''}
 bool readView(ref long fromLatest,ref int fromCount){
''' + read_view + r'''}
 void prepareProjection(long fromLatest,int fromCount){
''' + projection + r'''}
 void preparePriceRows(){
''' + method(source, "preparePriceRows") + r'''}
 public bool project(long fromTime,double fromPrice,ref int fromX,ref int fromY,ref int fromIndex,int fromTimeFrame=0){
''' + project + r'''}
 public bool offsetPrice(int fromIndex,int fromX,int fromY,int fromDistance,out double fromPrice){
''' + offset + r'''}
}
'''


class ElliotLabelLayoutTests(unittest.TestCase):
    def test_right_boundary_reuses_only_successful_chart_projections(self):
        source = (DRAW / 'Cache/DrawChartTextBounds.mqh').read_text(encoding='utf-8-sig')
        body = method(source, 'shouldAdjustRightBoundary')
        fields = re.findall(r'        static [^\n]+;', body)
        for field in fields:
            body = body.replace(field, '')
        body = body.replace('::', '.').replace('NULL', 'null').replace('datetime ', 'long ')
        body = body.replace('DrawChartTextContext drawContext;', 'var drawContext = new DrawChartTextContext();')
        body = body.replace('latestBarX, latestBarY)', 'out latestBarX, out latestBarY)')
        program = r'''
using System;
public class Boundary {
 const string _Symbol="EURJPY"; const int _Period=5;
 static int calls,x; static long revision;
 static bool success=true;
 class Positions { public string view="a";public string getFrameView(){return view;} }
 class DrawChartTextContext {
  public int chartWidth=100;public double priceMin=1,priceMax=2;
  public bool loadChartWidth(){return true;} public bool loadPriceRange(){return true;}
 }
 class DrawChartViewCache {
  public static long getRangeRevision(){return revision;}
  public static long barTime(string symbol,int frame,int shift){return 1;}
 }
 class DrawSyncTiming {
  public static bool project(int chart,int window,long time,double price,out int px,out int py){
   calls++;px=x;py=0;return success;
  }
 }
''' + '\n'.join(fields) + r'''
 static bool adjust(Positions fromPositions,int fromTimeFrame=5,string fromSymbolName=_Symbol){''' + body + r'''}
 public static string Run(){
  var p=new Positions();x=120;
  if(adjust(p)||adjust(p)||calls!=1)throw new Exception("repeat");
  revision++;x=70;if(!adjust(p)||calls!=2)throw new Exception("scroll");
  p.view="b";x=150;success=false;if(!adjust(p))throw new Exception("failure");
  success=true;if(adjust(p)||calls!=4)throw new Exception("retry");
  adjust(p,60);adjust(p,60);adjust(null);adjust(null);
  p.view="";adjust(p);adjust(p);if(calls!=10)throw new Exception("invalid key");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(program, '[Boundary]::Run()'))

    def run_layout(self, checks):
        """Build a fresh chart and counters for each independent set of assertions."""
        source = (DRAW / "Cache/DrawChartTextBounds.mqh").read_text(encoding="utf-8-sig")
        draw = (DRAW / "Wave/Label/ElliotWaveLabelPosition.mqh").read_text(encoding="utf-8-sig")
        source = source.replace("DrawSyncTiming::project", "ChartTimePriceToXY").replace("DrawSyncTiming::inverse", "ChartXYToTimePrice")
        point = method(source, "loadPoint").replace("this.pointX, this.pointY)", "out this.pointX, out this.pointY)")
        point = point.replace("NULL", "null").replace("this.pointX, this.pointY, this.pointIndex, this.labelTimeFrame)",
                                                       "ref this.pointX, ref this.pointY, ref this.pointIndex, this.labelTimeFrame)")
        offset = method(source, "loadOffsetPrice").replace("NULL", "null")
        offset = offset.replace("window, time, fromPrice)", "out window, out time, out fromPrice)")
        offset = offset.replace("fromDistance, fromPrice)", "fromDistance, out fromPrice)")
        price_range = direct_view_reads(method(source, "loadPriceRange")).replace("NULL", "null")
        price_range = price_range.replace("this.chartHeight, this.priceMin, this.priceMax)", "ref this.chartHeight, ref this.priceMin, ref this.priceMax)")
        price_range = re.sub(r'(ChartGetDouble\(.*?, 0, )(this\.\w+)\)', r'\1out \2)', price_range)
        anchor = method(source, "loadAnchorX").replace("fromX, ignoredY)", "out fromX, out ignoredY)")
        fit = method(source[source.rindex("static bool fitTime("):], "fitTime")
        fit = fit.replace("NULL", "null").replace("fromPrice, adjustedTime, adjustedX)", "fromPrice, ref adjustedTime, ref adjustedX)")
        fit = fit.replace("fromPrice, originalX)", "fromPrice, out originalX)")
        fit = fit.replace("fromText, textWidth, textHeight)", "fromText, out textWidth, out textHeight)")
        fit = fit.replace("subwindow, adjustedTime, ignoredPrice)", "out subwindow, out adjustedTime, out ignoredPrice)")
        fit = fit.replace("adjustedX, ignoredY)", "out adjustedX, out ignoredY)").replace("MathMax(", "Math.Max(")
        clamp = method(draw[draw.index("double clampDrawPrice(") + len("double "):], "clampDrawPrice")
        price = method(draw[draw.index("double getDrawPrice(") + len("double "):], "getDrawPrice")
        price = price.replace("xPosition, yPosition)", "out xPosition, out yPosition)")
        price = price.replace("pixelDistance, convertedPrice)", "pixelDistance, out convertedPrice)")
        program = r'''
using datetime=System.Int64;
public class Chart {
 public static int projections,measurements,inverse,subwindow,shiftX,failPoint;
 public static bool failInverse,snap;
 public static double axisTop,axisStep;
 public static double NormalizeDouble(double value,int digits){return Math.Round(value,digits,MidpointRounding.AwayFromZero);}
 public static bool fail;
 public static bool ChartTimePriceToXY(int chart,int window,long time,double price,out int x,out int y){
  Api.clock+=2000;projections++;x=(int)time+shiftX;y=(int)price+(time==failPoint && time>0?1:0);return !fail;
 }
 public static bool ChartXYToTimePrice(int chart,int x,int y,out int window,out long time,out double price){
  Api.clock+=3000;inverse++;window=subwindow;time=snap?x/2*2:x;price=y;
  if(axisStep>0)price=NormalizeDouble(axisTop-y*axisStep,3);
  return !failInverse;
 }
 public static bool TextGetSize(string text,out uint width,out uint height){
  measurements++;width=100;height=12;return true;
 }
}
''' + label_cache_fixture() + r'''
public class Context : Chart {
 public LabelPositions labelPositions;public int labelTimeFrame;int pointIndex=-1;
 public bool loadOffsetPrice(int fromDistance,out double fromPrice){
  fromPrice=0;
''' + offset + r'''}

 bool pointReady;long pointTime;double pointPrice;int pointX,pointY;
 public int chartWidth=1000,measuredRightWidth;public long chartHeight=501;public double priceMin=0,priceMax=500,pricePerPixel;
 public bool loadChartWidth(){return true;}public bool loadChartHeight(){return chartHeightReady=rangeReady;}
 const int CHART_PRICE_MIN=1,CHART_PRICE_MAX=2;
 public bool rangeReady=true,priceRangeReady,chartHeightReady;public int rangeReads;
 bool ChartGetDouble(int chart,int field,int window,out double value){rangeReads++;value=field==1?0:500;return rangeReady;}
 public bool loadPriceRange(){
''' + price_range + r'''}
 public bool prepareFont(string name,int size){return true;}
 public bool loadPoint(long fromTime,double fromPrice,out int fromX,out int fromY){
  fromX=fromY=0;
''' + point + r'''
 }
 public bool loadAnchorX(long fromTime,double fromPrice,out int fromX){
''' + anchor + r'''
 }
}
public class Fixture : Chart {
 public Fixture drawProperties;public int fontPixelHeight=10,elliotPixelDistance=2;
 public bool clampVertical=false;public int elliotFontSize=10;
 static double clampDrawPrice(double fromPrice,int fromFontSize,int fromEdgeLane,Context fromContext,
     Fixture fromDrawProperties,int fromHigherCount){
''' + clamp + r'''
 }
 double DrawPrice(long fromTime,double fromPrice,double fromLevel,int fromFontSize,int fromEdgeLane,Context fromContext){
  Fixture fromDrawProperties=drawProperties;bool fromClampVertical=clampVertical;int fromHigherCount=3;
''' + price + r'''
 }
 bool Fit(ref long fromTime,double fromPrice,Context fromContext,bool fromAdjustRightBoundary=true,WaveDrawTiming fromTiming=null){
  int fromReservedRightWidth=100,fromFontSize=12;string fromText="wave",fromFont="font";
  bool fromHideRightOutsideAnchor=true,fromCenterAnchor=true;
''' + fit + r'''
 }
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 void DrawBatch(LabelPositions cache,int size,int expected,double level=-1,int expectedInverse=-1){
  projections=inverse=0;
  cache.begin();
  var context=new Context{labelPositions=cache};
  for(int i=1;i<=size;i++){
   if(i==251)context=new Context{labelPositions=cache};
   double price=DrawPrice(i,200,level,12,0,context);
   Check(price==(level==-1?188:176),"unchanged vertical price");
  }
  if(expectedInverse<0)expectedInverse=expected==0?0:1;
  Check(projections==expected && inverse==expectedInverse,
        "unexpected conversion calls "+projections+"/"+inverse+" expected "+expected+"/"+expectedInverse);
 }
 void DrawBatchFallback(LabelPositions cache,int expected,int expectedInverse){
  projections=inverse=0;cache.begin();
  var context=new Context{labelPositions=cache};
  double scale=(cache.points.prices[2]-cache.points.prices[1])/(cache.height-1);
  Check(DrawPrice(1,200,-1,12,0,context)==200+12*scale && projections==expected && inverse==expectedInverse,
    "fallback uses the active chart price scale");
 }
 public string Run(){
  drawProperties=this;
''' + checks + r'''
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(label_fixture(program), "(New-Object Fixture).Run()"))

    def test_view_changes_and_cache_diagnostics(self):
        self.run_layout(r'''
  var cache=new LabelPositions();
  var timing=new WaveDrawTiming();timing.begin(true);cache.begin(timing);
  var measured=new Context{labelPositions=cache};
  DrawPrice(1,200,-1,12,0,measured);
  DrawPrice(2,200,-1,12,0,measured);
  DrawPrice(1,200,-1,12,0,measured);
  timing.keepPeak();string detail=timing.takeLog();
  Check(detail.Contains("LabelCache(cold=1 invalid=0 view=0") && detail.Contains("pointHits=1 offsetHits=1 rowHits=1"),"cache reuse");
  Check(detail.Contains("projectCalls=2 projectMs=4.0 projectMaxMs=2.0 inverseCalls=1 inverseMs=3.0 inverseMaxMs=3.0"),"skip point and row cache hits");
  failInverse=true;timing.begin(false);cache.begin(timing);
  DrawPrice(3,250,-1,12,0,measured);
  failInverse=false;fail=true;
  DrawPrice(4,250,-1,12,0,measured);
  fail=false;timing.keepPeak();detail=timing.takeLog();
  Check(detail.Contains("projectFail=1 inverseFail=1"),"failed conversions");
  Check(cache.hasConversionFailure(),"failed frame cannot be cached");
  cache.beginFrame();Check(!cache.hasConversionFailure(),"following frame is independent");
  cache.clear();cache.beginFrame();Check(cache.hasConversionFailure(),"invalid chart cannot be reused");
  cache.begin();
  Check(detail.Contains("projectCalls=2 projectMs=4.0 projectMaxMs=2.0 inverseCalls=1 inverseMs=3.0 inverseMaxMs=3.0"),"include failed calls");
  cache.points.settings[0]++;cache.points.prices[2]++;cache.latest+=300;cache.count++;
  timing.begin(true);cache.begin(timing);timing.keepPeak();
  Check(timing.takeLog().Contains("cold=0 invalid=0 view=1 price=1 first=1 bar=1 bars=1"),"simultaneous changes");
  cache.width++;timing.begin(true);cache.begin(timing);timing.keepPeak();
  Check(timing.takeLog().Contains("cold=0 invalid=0 view=1 price=0 first=0 bar=0 bars=0"),"resize only");
  cache.latest+=300;timing.begin(true);cache.begin(timing);timing.keepPeak();
  Check(timing.takeLog().Contains("view=0 price=0 first=0 bar=1 bars=0"),"new bar at history limit");
  cache.points.failRead=true;timing.begin(true);cache.begin(timing);
  Check(timing.labelCache.invalid==1 && cache.unavailable==2,"missing projection key");
  cache.points.failRead=false;timing.begin(true);cache.begin(timing);
  Check(timing.labelCache.cold==1,"recovered after missing view");
  cache.clear();
  DrawBatch(cache,500,500);
  DrawBatch(cache,500,0);
  DrawBatch(cache,500,0,-2,1);
  DrawBatch(cache,500,0,-2,0);
  cache.points.settings[0]++;DrawBatch(cache,500,500);
  cache.points.settings[2]++;DrawBatch(cache,500,500);
  cache.points.prices[2]++;DrawBatch(cache,500,1);
  cache.width++;DrawBatch(cache,500,500);
  cache.height++;DrawBatch(cache,500,500);
  cache.latest+=300;DrawBatch(cache,500,500);
  cache.count++;DrawBatch(cache,500,500);
  cache.clear();DrawBatch(cache,520,520);DrawBatch(cache,520,8);
  cache.points.failRead=true;DrawBatch(cache,10,10);DrawBatch(cache,10,10);
  cache.points.failRead=false;DrawBatch(cache,10,10);DrawBatch(cache,10,0);
  cache.begin();var changed=new Context{labelPositions=cache};
  Check(DrawPrice(1,240,-1,12,0,changed)==228 && projections==1 && inverse==1,"changed price");
  Check(DrawPrice(222,200,-1,12,0,changed)==188 && projections==2 && inverse==2,"changed time");
''')

    def test_one_missing_view_preserves_only_matching_coordinates(self):
        self.run_layout(r'''
  var cache=new LabelPositions();
  DrawBatch(cache,500,500);DrawBatch(cache,500,0);
  cache.points.failRead=true;DrawBatch(cache,500,500,-2);
  Check(cache.hasConversionFailure() && cache.points.getProjectionKey()=="" && cache.points.getBarTime(0)==0,
        "suspended points cannot escape");
  cache.points.failRead=false;DrawBatch(cache,500,0);
  Check(cache.points.lastField=="viewLabelResumed","same key and series recovered");
  foreach(Action change in new Action[]{()=>cache.points.prices[2]++,()=>cache.points.settings[0]++,
      ()=>cache.latest+=300,()=>cache.count++,()=>cache.width++,()=>cache.clear()}){
   cache.points.failRead=true;DrawBatch(cache,500,500);
   cache.points.failRead=false;change();DrawBatch(cache,500,500);DrawBatch(cache,500,0);
  }
  cache.points.failRead=true;DrawBatch(cache,500,500);DrawBatch(cache,500,500);
  cache.points.failRead=false;DrawBatch(cache,500,500);DrawBatch(cache,500,0);
''')

    def test_missing_dimensions_suspend_only_one_draw_with_the_same_series(self):
        self.run_layout(r'''
  var cache=new LabelPositions();
  DrawBatch(cache,500,500);
  string key=cache.getFrameView();
  foreach(Action unavailable in new Action[]{()=>cache.width=0,()=>cache.height=1}){
   unavailable();DrawBatch(cache,5,5,-2,5);
   long height=0;double low=0,high=0;
   Check(cache.unavailable==1 && cache.hasConversionFailure() && cache.getFrameView()==""
      && !cache.getPriceRange(ref height,ref low,ref high),"no stale dimensions, frame or price range");
   cache.width=1000;cache.height=501;DrawBatch(cache,500,0);
   Check(key!="" && cache.getFrameView()==key && !cache.hasConversionFailure(),"matching dimensions restored");
  }
  cache.width=0;DrawBatch(cache,5,5,-1,5);
  cache.width=1000;cache.points.prices[2]++;DrawBatch(cache,500,1);DrawBatch(cache,500,0);
  foreach(Action change in new Action[]{()=>cache.points.settings[0]++,
      ()=>cache.latest+=300,()=>cache.count++,()=>cache.height++,()=>cache.clear()}){
   cache.width=0;DrawBatch(cache,5,5,-1,5);
   cache.width=1000;change();DrawBatch(cache,500,500);DrawBatch(cache,500,0);
  }
  cache.width=0;DrawBatch(cache,5,5,-1,5);DrawBatch(cache,5,5,-1,5);
  cache.width=1000;DrawBatch(cache,500,500);
  cache.width=0;cache.begin();cache.width=1000;cache.points.failRead=true;cache.begin();
  cache.points.failRead=false;DrawBatch(cache,500,500);
  int count=cache.count;cache.count=0;cache.begin();cache.count=count;DrawBatch(cache,500,500);
''')

    def test_conversion_failures_and_recovery(self):
        self.run_layout(r'''
  var cache=new LabelPositions();
  cache.clear();cache.begin();inverse=0;
  double result;
  Check(!cache.offsetPrice(-1,25,5,-6,out result) && !cache.offsetPrice(-1,25,(int)cache.height-2,2,out result)
    && inverse==0 && !cache.hasConversionFailure(),"skip vertical overflow with valid view");
  Check(cache.offsetPrice(-1,25,5,-5,out result) && inverse==1,"first visible row");
  cache.clear();failInverse=true;
  cache.begin();inverse=0;double ignored;
  for(int i=0;i<5;i++)Check(!cache.offsetPrice(-1,25,80,0,out ignored),"failed inverse");
  Check(inverse==2 && cache.hasConversionFailure(),"only retry once per failed point");
  cache.begin();inverse=0;
  for(int i=0;i<8;i++)Check(!cache.offsetPrice(-1,25+i%2,80,0,out ignored),"alternate failures");
  Check(inverse==4,"two attempts per distinct point");
  cache.begin();failInverse=false;
  Check(cache.offsetPrice(-1,25,80,0,out ignored) && inverse==5,"recover next draw");
  cache.clear();failInverse=true;
  DrawBatchFallback(cache,1,1);
  failInverse=false;DrawBatch(cache,1,0,-1,1);DrawBatch(cache,1,0);
  cache.clear();fail=true;DrawBatchFallback(cache,1,0);
  fail=false;DrawBatch(cache,1,1);
  cache.clear();subwindow=1;DrawBatch(cache,1,1);DrawBatch(cache,1,0,-1,1);
  subwindow=0;DrawBatch(cache,1,0,-1,1);DrawBatch(cache,1,0);
''')

    def test_invalid_range_draw_local_only_and_bounded_retries(self):
        self.run_layout(r'''
  var cache=new LabelPositions();
  cache.points.prices[2]=1;
  cache.begin();
  int x=0,y=0,index=-1;
  long time=0;
  for(int i=0;i<2;i++){
   cache.beginFrame();
   Check(cache.project(123,100,ref x,ref y,ref index) && index==-1,"temporary point");
   Check(cache.resolveRightPosition(848,250,100,ref time,ref x),"temporary right");
  }
  Check(projections==2 && inverse==1 && cache.hasConversionFailure(),"shared only in draw");
  Check(!cache.waitForRange(1000),"first retry");
  cache.begin();
  Check(cache.project(123,100,ref x,ref y,ref index) && projections==3,"fresh draw");
  Check(cache.resolveRightPosition(848,250,100,ref time,ref x) && inverse==2,"fresh inverse");
  Check(cache.waitForRange(10999) && !cache.waitForRange(11000),"10 seconds");
  Check(cache.waitForRange(30999) && !cache.waitForRange(31000),"20 seconds");
  Check(cache.waitForRange(60999) && !cache.waitForRange(61000) && !cache.waitForRange(91000),"30 seconds");
  Check(!cache.waitForRange(500) && cache.waitForRange(501),"rollback");
  cache.points.settings[0]++;
  Check(!cache.waitForRange(510),"scroll");
  cache.begin();
  Check(!cache.waitForRange(520) && cache.waitForRange(530),"new range");
  cache.points.prices[2]=2;
  Check(!cache.waitForRange(540),"immediate recovery");
  cache.begin();
  Check(!cache.waitForRange(550) && !cache.hasConversionFailure(),"valid");
''')

    def test_shared_coordinates_and_frame_offsets(self):
        self.run_layout(r'''
  var cache=new LabelPositions();
  int[] frames={60,15,5,1};
  for(int pass=0;pass<3;pass++){
   if(pass==2)cache.points.settings[0]++;
   cache.begin();projections=inverse=0;
   for(int i=0;i<frames.Length;i++){
    int index=pass==1 ? frames.Length-1-i : i;
    var context=new Context{labelPositions=cache,labelTimeFrame=frames[index]};
    int x,y;
    Check(context.loadPoint(100,200,out x,out y) && x==100 && y==200,"shared anchor");
    Check(DrawPrice(100,200,-1-index,12,0,context)==200-12*(index+1),"frame-specific offset");
   }
   Check(projections==(pass==1 ? 0 : 1) && inverse==(pass==1 ? 0 : 4),"one projection, four independent offsets per view");
  }
  cache.clear();cache.begin();projections=0;fail=true;
  int xpos,ypos;
  var first=new Context{labelPositions=cache,labelTimeFrame=60};
  Check(!first.loadPoint(100,200,out xpos,out ypos),"projection failure");
  fail=false;
  var second=new Context{labelPositions=cache,labelTimeFrame=5};
  Check(second.loadPoint(100,200,out xpos,out ypos) && projections==2,"retry failed projection in another frame");
  Check(first.loadPoint(100,200,out xpos,out ypos) && projections==2,"use successful retry");
''')

    def test_retained_frames(self):
        self.run_layout(r'''
  var cache=new LabelPositions();
  for(int pass=0;pass<6;pass++){
   if(pass==5)cache.points.settings[0]++;
   cache.begin();projections=inverse=0;
   if(pass>0 && pass<4){
    cache.retainFrame(15);
    Check(projections==0 && inverse==0,"no conversions during frame reuse");
    continue;
   }
   var ctx=new Context{labelPositions=cache,labelTimeFrame=15};
   for(int i=1;i<=300;i++){
    int rate=30+i;
    if(pass>=4 && i==300)rate++;
    Check(DrawPrice(i,rate,-1,12,0,ctx)==rate-12,"retained point price");
   }
   int expected=pass==4?1:300;
   Check(projections==expected && inverse==expected,"only changed point until view changes");
  }

  // Keep only one frame even when both have the same anchor and hash collisions.
  cache.clear();cache.begin();
  var higher=new Context{labelPositions=cache,labelTimeFrame=15};
  var lower=new Context{labelPositions=cache,labelTimeFrame=5};
  DrawPrice(1,100,-1,12,0,higher);
  DrawPrice(522,150,-1,12,0,higher);
  DrawPrice(1,100,-2,12,0,lower);
  cache.begin();cache.retainFrame(15);
  cache.begin();projections=inverse=0;
  higher=new Context{labelPositions=cache,labelTimeFrame=15};
  lower=new Context{labelPositions=cache,labelTimeFrame=5};
  Check(DrawPrice(522,150,-1,12,0,higher)==138 && DrawPrice(1,100,-1,12,0,higher)==88
    && projections==0 && inverse==0,"retain all chained higher points");
  Check(DrawPrice(1,100,-2,12,0,lower)==76 && projections==0 && inverse==1,"dropped frame shares only XY");
  cache.begin();higher=new Context{labelPositions=cache,labelTimeFrame=15};
  DrawPrice(1,100,-1,12,0,higher);
  cache.begin();cache.retainFrame(15);
  cache.begin();projections=inverse=0;
  higher=new Context{labelPositions=cache,labelTimeFrame=15};
  Check(DrawPrice(522,150,-1,12,0,higher)==138 && projections==1 && inverse==1,"free slot stays free");
''')

    def test_reordered_points_and_capacity(self):
        self.run_layout(r'''
  var cache=new LabelPositions();cache.begin();
  var context=new Context{labelPositions=cache,labelTimeFrame=5};
  for(int i=1;i<=500;i++)DrawPrice(i,100+i%300,-1,12,0,context);
  projections=inverse=0;cache.begin();
  context=new Context{labelPositions=cache,labelTimeFrame=5};
  Check(DrawPrice(522,300,-1,12,0,context)==288,"new point collides with time 1");
  for(int i=500;i>0;i--){
   double price=100+i%300;
   Check(DrawPrice(i,price,-1,12,0,context)==price-12,"reordered offsets");
   int x,y;
   Check(context.loadPoint(i,price,out x,out y) && x==i && y==price,"reordered XY");
  }
  Check(projections==1 && inverse==1,"one inserted point with 500 reversed points");
  cache.begin();projections=inverse=0;
  context=new Context{labelPositions=cache,labelTimeFrame=5};
  for(int i=1;i<=500;i+=2)DrawPrice(i,100+i%300,-1,12,0,context);
  Check(projections==0 && inverse==0,"deletion preserves other points");
  Check(DrawPrice(1,102,-1,12,0,context)==90 && projections==1,"changed price at same time");
  context=new Context{labelPositions=cache,labelTimeFrame=15};
  Check(DrawPrice(1,101,-2,12,0,context)==77 && projections==1,"reuse XY across frames with a different offset");
  cache.begin();projections=inverse=0;
  context=new Context{labelPositions=cache,labelTimeFrame=5};
  Check(DrawPrice(1,101,-1,12,0,context)==89 && DrawPrice(1,102,-1,12,0,context)==90,"both prices survive");
  context=new Context{labelPositions=cache,labelTimeFrame=15};
  Check(DrawPrice(1,101,-2,12,0,context)==77 && projections==0 && inverse==0,"frame offset preserved");
  cache.clear();DrawBatch(cache,512,512);
  var timing=new WaveDrawTiming();timing.begin(false);cache.begin(timing);
  context=new Context{labelPositions=cache};projections=0;
  var higher=new Context{labelPositions=cache,labelTimeFrame=15};
  Check(DrawPrice(512,200,-2,12,0,higher)==176 && projections==0,"share XY when full without replacing the original offset");
  Check(DrawPrice(700,250,-1,12,0,context)==238,"direct fallback when full");
  for(int i=512;i>=2;i--)DrawPrice(i,200,-1,12,0,context);
  Check(projections==1,"full cache does not evict reordered points");
  Check(timing.labelCache.full==2 && timing.labelCache.pointHits==512,"full cache and cross-frame hits");
  cache.begin();context=new Context{labelPositions=cache};DrawPrice(700,250,-1,12,0,context);
  cache.begin();context=new Context{labelPositions=cache};DrawPrice(700,250,-1,12,0,context);
  Check(projections==2,"unused slot recovered next draw");
''')

    def test_price_scale_rounding_and_fallback(self):
        self.run_layout(r'''
  var cache=new LabelPositions{height=470};
  cache.points.prices[1]=161.32;cache.points.prices[2]=161.51;
  axisTop=161.51;axisStep=(axisTop-161.32)/470;
  var timing=new WaveDrawTiming();timing.begin(true);
  double value;cache.begin(timing);inverse=0;
  // USDJPY M5 main window. Check the two edges first, then the remaining rows.
  Check(cache.offsetPrice(-1,10,-12,12,out value) && value==161.510,"first row");
  Check(cache.offsetPrice(-1,10,481,-12,out value) && value==161.320,"last row");
  for(int row=1;row<469;row++){
   Check(cache.offsetPrice(-1,55,row-12,12,out value) && value==NormalizeDouble(161.51-0.19*row/470,3),"all rows");
  }
  Check(inverse==3,"three real samples suffice across the visible scale");
  Check(!cache.offsetPrice(-1,-1,155,0,out value) && cache.offsetPrice(-1,10,471,0,out value) && inverse==4,"only outside Y needs API");
  Check(timing.labelCache.scaleHits==467 && timing.labelCache.sample==3 && timing.labelCache.outside==2 && timing.labelCache.outsideX==1 && timing.labelCache.outsideY==1,"scale and outside");
  timing.begin(false);cache.begin(timing);inverse=0;
  for(int row=20;row<25;row++)cache.offsetPrice(-1,10,row,0,out value);
  Check(inverse==5,"clustered matches do not validate the scale");
  axisTop+=0.01;
  cache.offsetPrice(-1,10,300,0,out value);
  axisTop-=0.01;
  cache.offsetPrice(-1,10,310,0,out value);
  cache.offsetPrice(-1,10,320,0,out value);
  Check(inverse==8,"a mismatch disables interpolation until next draw");
  Check(timing.labelCache.mismatch==1 && timing.labelCache.disabled==2 && timing.labelCache.sample==6,"mismatch fallback");
  cache.height=400;axisTop=1.2;axisStep=0.0005;
  cache.points.prices[1]=1.0;cache.points.prices[2]=axisTop;timing.begin(false);cache.begin(timing);inverse=0;
  for(int row=0;row<=200;row+=100)cache.offsetPrice(-1,10,row,0,out value);
  Check(cache.offsetPrice(-1,10,102,0,out value) && value==1.149 && inverse==3,"new scale validated");
  Check(cache.offsetPrice(-1,10,101,0,out value) && inverse==4,"rounding boundary needs API");
  Check(cache.offsetPrice(-1,10,250,0,out value) && inverse==5,"extend the verified range only via API");
  Check(cache.offsetPrice(-1,10,230,0,out value) && inverse==5,"interpolate inside verified range");
  Check(timing.labelCache.rounding==1 && timing.labelCache.sample==4 && timing.labelCache.scaleHits==2,"rounding fallback");
  cache.height=1024;axisStep=0.001;cache.points.prices[1]=0.176;cache.begin();inverse=0;
  foreach(int row in new[]{0,512,0,250})cache.offsetPrice(-1,10,row,0,out value);
  Check(inverse==3,"collision keeps both rows and the repeated hit is not a third sample");
  cache.height=400;axisStep=0.0005;cache.points.prices[1]=1.0;
  for(int mode=0;mode<3;mode++){
   cache.points.failRead=mode==0;cache.begin();inverse=0;
   failInverse=mode==1;if(mode==2){subwindow=1;}
   cache.offsetPrice(-1,10,0,0,out value);
   failInverse=false;subwindow=0;
   for(int row=50;row<=300;row+=50)cache.offsetPrice(-1,10,row,0,out value);
   Check(inverse==7,"invalid range, failed API or subwindow disables scale");
  }
  axisStep=0;
''')

    def test_price_only_change_reuses_horizontal_axis(self):
        self.run_layout(r'''
  var cache=new LabelPositions{height=500};
  int x=0,y=0,idx=-1;
  cache.begin();cache.project(10,100,ref x,ref y,ref idx);
  cache.points.prices[2]+=0.1;cache.begin();projections=0;
  cache.project(20,200,ref x,ref y,ref idx);
  Check(cache.project(10,200,ref x,ref y,ref idx) && x==10 && y==200 && projections==1,"keep X only");
  cache.points.settings[0]++;cache.begin();projections=0;
  cache.project(20,201,ref x,ref y,ref idx);
  Check(cache.project(10,201,ref x,ref y,ref idx) && projections==2,"scroll discards X");
''')

    def test_single_bar_translation_requires_matching_samples(self):
        self.run_layout(r'''
  for(int mode=0;mode<10;mode++){
   var cache=new LabelPositions();var timing=new WaveDrawTiming();
   int x=0,y=0,idx=-1;shiftX=0;failPoint=0;cache.begin();
   for(int i=1;i<=12;i++)cache.project(10*i,200,ref x,ref y,ref idx);
   shiftX=-4;cache.previous=cache.latest;cache.latest+=300;cache.count++;
   if(mode==1)failPoint=120;
   if(mode==2)cache.points.prices[1]+=0.01;
   if(mode==3)cache.previous-=300;
   if(mode==4)cache.count++;
   if(mode==5)cache.count--;
   if(mode==6||mode==7||mode==9)shiftX=0;
   if(mode>=7)cache.points.settings[0]+=mode==9?2:1;
   projections=0;timing.begin(true);cache.begin(timing);
   for(int i=1;i<=12;i++){
    Check(cache.project(10*i,200,ref x,ref y,ref idx) && x==10*i+shiftX && y==(10*i==failPoint?201:200),"exact translated point");
   }
   if(mode==7)Check(timing.labelCache.first==1 && timing.labelCache.shiftRejected==0,"stationary scroll");
   if(mode==8)Check(timing.labelCache.shiftRejected==4,"scroll position mismatch");
   if(mode==9)Check(timing.labelCache.shiftRejected==5,"different viewport");
   Check(mode==0||(mode>=5&&mode<=7)?projections==3 && timing.labelCache.shiftedPoints==12:projections>=12 && timing.labelCache.shiftedPoints==0,"full fallback");
  }
''')

    def test_recheck_measured_rows_without_interpolation(self):
        self.run_layout(r'''
  var cache=new LabelPositions{height=500};
  var timing=new WaveDrawTiming();
  axisTop=2.01;axisStep=0.002;
  double value;
  for(int pass=0;pass<3;pass++){
   if(pass==2)axisTop+=0.01;
   timing.begin(true);cache.begin(timing);inverse=0;
   foreach(int row in new[]{10,410,50,150,250,450}){
    Check(cache.offsetPrice(-1,10,row,0,out value) && value==NormalizeDouble(axisTop-row*axisStep,3),"exact measured price");
   }
   Check(inverse==(pass==1?4:6) && timing.labelCache.scaleHits==0,"verified interior only");
   Check(timing.labelCache.mismatchRow==10 && timing.labelCache.mismatchMilliPoints>9000,"scale diagnosis");
  }
''')

    def test_rebuild_price_bounds_and_share_axes(self):
        self.run_layout(r'''
 var cache=new LabelPositions{height=500};
 var timing=new WaveDrawTiming();timing.begin(true);cache.begin(timing);
 int x=0,y=0,idx=-1;projections=0;
 cache.project(10,100,ref x,ref y,ref idx,5);
 cache.project(20,200,ref x,ref y,ref idx,15);
 Check(cache.project(10,200,ref x,ref y,ref idx,60) && x==10 && y==200 && projections==2 && timing.labelCache.axisHits==1,"measured axes");
 axisTop=2.0132;axisStep=0.001637;
 double value;inverse=0;
 foreach(int row in new[]{10,410,50,350,270,40,460,80}){
  cache.offsetPrice(-1,10,row,0,out value);
 }
 for(int row=90;row<=340;row++){
  Check(cache.offsetPrice(-1,10,row,0,out value) && value==NormalizeDouble(axisTop-row*axisStep,3),"bounded interpolation "+row);
 }
 Check(timing.labelCache.measuredHits>0 && timing.labelCache.scaleDrift==1,"recovered rows");
 axisStep=0;
''')

    def test_inconsistent_price_bounds_disable_interpolation(self):
        self.run_layout(r'''
 var cache=new LabelPositions{height=500};
 var timing=new WaveDrawTiming();timing.begin(true);cache.begin(timing);
 axisTop=2.0132;axisStep=0.001637;
 double value;
 foreach(int row in new[]{10,410,50,350}){
  if(row==50){axisTop+=0.01;}
  cache.offsetPrice(-1,10,row,0,out value);
 }
 Check(cache.canCheckMeasured(),"measured price scale");
 inverse=0;
 Check(cache.offsetPrice(-1,10,270,0,out value) && value==NormalizeDouble(axisTop-270*axisStep,3),"fallback");
 Check(!cache.canCheckMeasured() && inverse==1,"inconsistent bounds stop interpolation");
 axisStep=0;
''')

    def test_previous_draw_measured_rows(self):
        self.run_layout(r'''
  var cache=new LabelPositions{height=500};
  var timing=new WaveDrawTiming();
  double value;
  axisTop=2;axisStep=0.002;
  for(int pass=0;pass<3;pass++){
   if(pass==1)cache.points.settings[0]++;
   if(pass==2){cache.latest+=300;cache.count++;}
   timing.begin(false);cache.begin(timing);inverse=0;
   for(int row=0;row<300;row++){
    Check(cache.offsetPrice(-1,10+pass,row,0,out value) && value==NormalizeDouble(2-row*0.002,3),"same vertical price");
   }
   Check(inverse==(pass==0?300:3),"three fresh checks after scroll or new bar");
   Check(timing.labelCache.previousHits==(pass==0?0:297),"previous row count");
   cache.offsetPrice(-1,42,50,0,out value);
   Check(timing.labelCache.rowHits==timing.labelCache.previousHits+1,"same row counted only once as previous");
   timing.keepPeak();
   Check(timing.takeLog().Contains(pass==0?"previousHits=0)":"previousHits=297)"),"previous rows in peak log");
  }
  value=0;
  // Keep measured rows across partial draws only while the same axis is reverified.
  cache.begin();inverse=0;
  for(int row=0;row<3;row++)cache.offsetPrice(-1,10,row,0,out value);
  cache.begin();inverse=0;
  for(int row=0;row<4;row++)cache.offsetPrice(-1,10,row,0,out value);
  Check(inverse==3 && value==NormalizeDouble(2-3*0.002,3),"two draws old");
  for(int pass=0;pass<3;pass++){
   cache.begin();inverse=0;
   for(int row=0;row<3;row++)cache.offsetPrice(-1,10,row,0,out value);
   if(pass==1)cache.offsetPrice(-1,10,4,0,out value);
   if(pass==2)cache.offsetPrice(-1,10,5,0,out value);
   Check(inverse==(pass==2?4:3),"four draw retention and expiry");
  }

  // Carried measurements must still delimit the range for interpolation.
  cache=new LabelPositions{height=500};
  for(int pass=0;pass<3;pass++){
   cache.points.settings[0]++;
   timing.begin(false);cache.begin(timing);inverse=0;
   for(int i=0;i<300;i++){
    int row=(i*37)%300;
    Check(cache.offsetPrice(-1,10,row,0,out value) && value==NormalizeDouble(2-row*0.002,3),"mixed rows");
   }
   Check(inverse==(pass==0?12:3),"carried endpoints keep interpolation available");
   Check(timing.labelCache.scaleHits==288 && timing.labelCache.previousHits==(pass==0?0:9),"only measured rows carried");
  }

  for(int mode=0;mode<8;mode++){
   cache=new LabelPositions{height=500};
   axisTop=2;axisStep=0.002;
   cache.begin();
   for(int row=0;row<6;row++)cache.offsetPrice(-1,10,row,0,out value);
   if(mode==0)cache.points.prices[1]=0.5;
   if(mode==1)cache.points.prices[2]=2.5;
   if(mode==2)cache.height=400;
   if(mode==3)cache.clear();
   if(mode==4)cache.points.failRead=true;
   axisTop=cache.points.prices[2];axisStep=(axisTop-cache.points.prices[1])/cache.height;
   timing.begin(true);cache.begin(timing);inverse=0;
   for(int row=0;row<6;row++){
    failInverse=mode==5 && row==1;
    subwindow=mode==6 && row==1?1:0;
    if(mode==7 && row==1)axisTop+=0.1;
    bool ok=cache.offsetPrice(-1,10,row,0,out value);
    Check(ok==!failInverse && (!ok || value==NormalizeDouble(axisTop-row*axisStep,3)),"fresh price after invalidation");
   }
   Check(inverse==6 && timing.labelCache.previousHits==0,"invalidated previous rows "+mode);
  }
  axisStep=0;
''')

    def test_shared_rows_and_collisions(self):
        self.run_layout(r'''
  var cache=new LabelPositions{height=1025};cache.points.prices[1]=10;cache.points.prices[2]=522;
  cache.begin();inverse=0;
  var context=new Context{labelPositions=cache};
  Check(context.loadPriceRange() && context.rangeReads==0 && context.chartHeight==1025
    && context.priceMin==10 && context.priceMax==522 && context.pricePerPixel==0.5,"shared main price scale");
  double value;
  Check(cache.offsetPrice(-1,5,50,10,out value) && value==60 && inverse==1,"initial row");
  Check(cache.offsetPrice(-1,700,72,-12,out value) && value==60 && inverse==1,"same row at different x and offset");
  Check(cache.offsetPrice(-1,7,572,0,out value) && value==572 && inverse==2,"row collision");
  Check(cache.offsetPrice(-1,7,60,0,out value) && value==60 && inverse==2,"collision retains primary row");
  for(int i=0;i<100;i++){
   int row=60+(i%2)*512;
   Check(cache.offsetPrice(-1,7,row,0,out value) && value==row && inverse==2,"alternating rows stay cached");
  }
  Check(!cache.offsetPrice(-1,-1,60,0,out value) && !cache.offsetPrice(-1,1000,60,0,out value) && inverse==2,"outside x");
  Check(cache.skips==2 && !cache.hasConversionFailure(),"both edges keep frame eligible");
  Check(cache.offsetPrice(-1,50,-1,0,out value) && cache.offsetPrice(-1,20,-1,0,out value) && inverse==4,"outside y");
  cache.points.failRead=true;cache.begin();
  Check(!cache.offsetPrice(-1,-1,60,1,out value) && !cache.offsetPrice(-1,1000,60,1,out value)
        && inverse==4,"known horizontal edges do not require a valid price key");
  cache.points.failRead=false;cache.begin();failInverse=true;
  Check(!cache.offsetPrice(-1,2,60,0,out value) && inverse==5 && cache.hasConversionFailure(),"no stale rows or failed conversion");
  failInverse=false;subwindow=1;
  Check(cache.offsetPrice(-1,2,60,0,out value) && inverse==6,"subwindow price not shared");
  subwindow=0;Check(cache.offsetPrice(-1,2,60,0,out value) && inverse==7,"main retry");
  cache.begin();inverse=0;
  foreach(int row in new[]{60,316,572,60,316,572}){
   Check(cache.offsetPrice(-1,7,row,0,out value) && value==row,"three-way collision must not return another row");
  }
  Check(inverse==3,"three colliding rows each read once");
  cache.begin();inverse=0;clampVertical=true;
  Check(DrawPrice(10,520,1,12,0,context)==518 && DrawPrice(20,520,1,12,2,context)==500
    && inverse==1,"shared price must be clamped independently for each timeframe");
  clampVertical=false;cache.begin();inverse=0;
  for(int i=0;i<500;i++){
   double anchor=30+(i*37)%300;
   Check(DrawPrice(i+1,anchor,-1,12,0,context)==anchor-12,"mixed row prices");
  }
  Check(inverse==300,"mixed rows must convert once per distinct visible height");
  cache.points.failRead=true;cache.begin();context=new Context{labelPositions=cache};
  Check(context.loadPriceRange() && context.rangeReads==2 && context.pricePerPixel==1,"range failure falls back");
''')

    def test_right_edge_and_offscreen_reuse_across_frames(self):
        self.run_layout(r'''
  var cache=new LabelPositions();cache.begin();
  foreach(int frame in new[]{60,15,5,1}){
   var context=new Context{labelPositions=cache,labelTimeFrame=frame};
   long stamp=975;int x,y;
   Check(context.loadPoint(stamp,250,out x,out y) && Fit(ref stamp,200+frame,context) && stamp==848,"same verified edge");
  }
  Check(projections==2 && inverse==1,"one anchor, one verification and one inverse");
  long time=0;int pos=0;
  snap=true;
  Check(cache.resolveRightPosition(849,250,100,ref time,ref pos) && time==848 && pos==848,"shared snapped time");
  Check(projections==2 && inverse==2,"skip redundant verification for identical time");
  snap=false;
  Check(cache.resolveRightPosition(848,251,100,ref time,ref pos) && inverse==2 && projections==2,"same draw shares interior X");
  cache.begin();failInverse=true;
  Check(cache.resolveRightPosition(848,250,115,ref time,ref pos) && time==848 && pos==848
    && inverse==2 && projections==2,"same view reuses right edge across draws");
  for(int i=0;i<6;i++){
   cache.beginFrame();
   Check(cache.resolveRightPosition(848,251,100,ref time,ref pos) && pos==848,"same view shares interior across draws");
   Check(!cache.resolveRightPosition(848,0,100,ref time,ref pos) && cache.hasConversionFailure(),"retry failed boundary");
  }
  Check(cache.resolveRightPosition(848,250,100,ref time,ref pos) && inverse==4 && projections==2,
    "two attempts per draw and no eviction of other verified targets");
  cache.begin();
  failInverse=false;subwindow=1;
  Check(!cache.resolveRightPosition(848,0,100,ref time,ref pos) && inverse==5,"subwindow rejected after reset");
  subwindow=0;fail=true;
  Check(!cache.resolveRightPosition(848,0,100,ref time,ref pos),"reprojection failure not cached");
  fail=false;
  Check(cache.resolveRightPosition(848,0,100,ref time,ref pos) && time==848 && pos==848,"retry");
  foreach(Action change in new Action[]{()=>cache.points.settings[0]++,()=>cache.points.prices[2]+=1,
     ()=>cache.width++,()=>cache.height++,()=>cache.count++,()=>cache.latest+=300,()=>cache.clear(),
     ()=>cache.points.failRead=true,()=>cache.points.failRead=true,()=>cache.points.failRead=false}){
   int before=inverse;
   change();cache.begin();
   Check(cache.resolveRightPosition(848,250,100,ref time,ref pos) && inverse==before+1,"changed or missing projection");
  }
  cache.width=1000;cache.height=501;cache.points.prices[2]-=1;
  foreach(Action unavailable in new Action[]{()=>cache.width=0,()=>cache.height=1,()=>cache.latest=0,()=>cache.count=0}){
   cache.begin();Check(cache.resolveRightPosition(848,250,100,ref time,ref pos),"prepare recovery");
   unavailable();cache.begin();failInverse=true;
   Check(cache.hasConversionFailure() && !cache.resolveRightPosition(848,250,100,ref time,ref pos),
     "early return cannot retain an edge");
   cache.width=1000;cache.height=501;cache.latest=900;cache.count=10001;failInverse=false;
  }
  cache.clear();cache.begin();projections=inverse=0;
  foreach(int frame in new[]{60,15,5,1}){
   var context=new Context{labelPositions=cache,labelTimeFrame=frame};
   Check(DrawPrice(1100,200,-1,12,0,context)==200+12.0/500,"offscreen uses view price scale");
  }
  Check(projections==1 && inverse==0 && !cache.hasConversionFailure(),"offscreen keeps frame cache");
  cache.width=1200;cache.begin();
  var visible=new Context{labelPositions=cache,labelTimeFrame=5};
  Check(DrawPrice(1100,200,-1,12,0,visible)==188 && inverse==1,"resize restores exact conversion");
''')

    def test_right_edge_rechecks_view_before_using_suspended_targets(self):
        self.run_layout(r'''
  var cache=new LabelPositions();cache.begin();
  int pos=0;long time=0;
  snap=true;
  Check(cache.resolveRightPosition(849,250,100,ref time,ref pos) && time==848 && pos==848,"verified snapped edge");
  foreach(Action unavailable in new Action[]{()=>cache.width=0,()=>cache.height=1,()=>cache.points.failRead=true}){
   unavailable();cache.begin();snap=false;
   int before=inverse;
   Check(cache.resolveRightPosition(849,250,100,ref time,ref pos) && time==849 && pos==849 && inverse==before+1,
       "unverified view must use direct conversion");
   cache.width=1000;cache.height=501;cache.points.failRead=false;cache.begin();snap=true;
   Check(cache.resolveRightPosition(849,250,100,ref time,ref pos) && time==848 && pos==848 && inverse==before+1,
       "unverified result cannot overwrite the suspended edge");
  }
  foreach(Action change in new Action[]{()=>cache.width++,()=>cache.height++,()=>cache.points.prices[2]++,
      ()=>cache.points.settings[0]++,()=>cache.latest+=300,()=>cache.count++,()=>cache.clear(),()=>cache.begin()}){
   cache.points.failRead=true;cache.begin();change();cache.points.failRead=false;cache.begin();
   int before=inverse;
   Check(cache.resolveRightPosition(849,250,100,ref time,ref pos) && inverse==before+1,
       "changed view or consecutive failures invalidate suspended targets");
  }
''')

    def test_anchor_projection_and_right_edge(self):
        self.run_layout(r'''
  var context=new Context();int x,y;
  for(long i=1;i<=500;i++){
   long time=i;
   Check(context.loadPoint(time,200,out x,out y),"parent");
   double price=DrawPrice(time,200,-1,12,0,context);
   Check(price==188 && Fit(ref time,price,context) && time==i,"anchor and pixel offset");
  }
  Check(projections==500 && measurements==500,"one projection per point");
  Check(context.loadPoint(500,250,out x,out y) && y==250 && projections==501,"price change");
  long stamp=975;
  Check(context.loadPoint(stamp,250,out x,out y) && Fit(ref stamp,238,context) && stamp==848,"center anchored edge");
  Check(context.measuredRightWidth==52,"measured half width includes rounding margin");
  stamp=1000;Check(!Fit(ref stamp,238,context) && measurements==501,"offscreen anchor");
  Check(context.measuredRightWidth==0,"hidden label cannot inherit previous width");
  stamp=500;Check(Fit(ref stamp,238,context) && context.measuredRightWidth==52,"new measured label");
  stamp=975;Check(Fit(ref stamp,238,context,false) && stamp==975 && measurements==502 && context.measuredRightWidth==0,"history skips width");
  fail=true;Check(!context.loadPoint(600,200,out x,out y),"failure");
  Check(DrawPrice(600,200,-1,12,0,context)==212,"price range fallback");
  stamp=600;Check(!Fit(ref stamp,212,context),"do not reuse stale projection");
  fail=false;Check(Fit(ref stamp,212,context) && stamp==600,"retry on recovery");
  int before=projections;var next=new Context();
  Check(next.loadPoint(600,200,out x,out y) && projections==before+1,"fresh draw");
''')

    def test_vertical_clamp_and_missing_range(self):
        self.run_layout(r'''
  clampVertical=true;
  var edges=new Context();
  Check(DrawPrice(1,500,1,12,0,edges)==492,"top edge inset");
  Check(DrawPrice(1,0,-1,12,-1,edges)==8,"negative lane uses base inset");
  Check(DrawPrice(1,500,1,12,2,edges)==456,"two higher lanes at top");
  Check(DrawPrice(1,0,-1,12,2,edges)==44,"two higher lanes at bottom");
  Check(DrawPrice(1,500,1,12,99,edges)==250,"inset capped at chart midpoint");
  edges=new Context{rangeReady=false};
  Check(DrawPrice(1,500,1,12,2,edges)==502,"missing range keeps converted price");
  fail=true;Check(DrawPrice(2,500,1,12,2,edges)==500,"missing range and coordinates keep anchor");
''')

    def test_production_draw_preserves_original_higher_to_current_order(self):
        source = (DRAW / "Wave/DrawElliot.mqh").read_text(encoding="utf-8-sig")
        body = method(source, "draw").replace("::", ".").replace("NULL", "null")
        body = body.replace("Elliot *elliot", "Elliot elliot")
        body = body.replace("ElliotWaveFrameLayout layout;", "var layout=new ElliotWaveFrameLayout();")
        frame = (DRAW / "Wave/ElliotWaveFrameLayout.mqh").read_text(encoding="utf-8-sig")
        resolve = method(frame, "resolveHigherCount").replace("NULL", "null")
        program = r'''
using System.Collections.Generic;
public class Market {public int timeFrame=5;public string symbolName="USDJPY";}
public class Elliot {public Market marketContext=new Market();public int index;public Elliot(int value){index=value;}}
public class ElliotAll {
 public Market marketContext=new Market();public int missing=-1;
 public Elliot getElliot(int frame,int higher){return higher==missing ? null : new Elliot(higher);}
}
public struct ElliotWaveFrameLayout {
 public int fontSizeIncrease,edgeLane;public double upLevel,downLevel;
 public static int resolveHigherCount(ElliotAll fromAll,int fromCount){''' + resolve + r'''}
 public void configure(int fromIndex,int fromHigherCount){''' + method(frame, "configure") + r'''}
}
public class Logger {public void setMarketContext(Market context){}}
public class LogUtil {
 public static void printMethodStart(Logger logger,string method){}
 public static void printMethodEnd(Logger logger,string method,bool result){}
}
public class DrawWaveObjectCache {}
public class Viewport {public int resets;public void reset(){resets++;}}
public class DrawChartTextBounds {public static bool shouldAdjustRightBoundary(string symbol,int frame,object positions){return true;}}
public class Fixture {
 public ElliotAll elliotAll;public DrawWaveObjectCache waveObjectCache;
 public object labelPositions;
 public Viewport labelViewport=new Viewport();
 public bool labelsComplete,clampVertical,adjustRightBoundary;public int layoutHigherTimeFrameDisplayCount,reservedRightWidth=100;
 public Logger logger=new Logger();public const string __FUNCTION__="draw";
 public List<string> events=new List<string>();
 public int higherTimeFrameDisplayCount=3;
 public static int PeriodSeconds(int frame){return frame*60;}
 public void setLabel(){}public void setElliotTable(){}
 public static string IntegerToString(int value){return value.ToString();}
 public void setElliot(Elliot elliot,string name,int size,double up,double down,int lane,WaveDrawTiming timing){
  int index=elliot.index;
  if(size!=index*2 || lane!=layoutHigherTimeFrameDisplayCount-index ||
     up!=new double[]{0,2,3,4.5}[index] || down!=new double[]{1.5,3,4.5,7.5}[index])
   throw new Exception("frame layout");
  events.Add("wave"+elliot.index);Api.clock+=(ulong)(elliot.index+1)*1000;
 }
 public bool parentInfoVisible;public int parentDisplayRange;
 public class Constant {public const string PREFIX="Legacy-";}
 public static void ObjectsDeleteAll(int chart,string prefix,int window,int type){}
 public void draw(ElliotAll fromElliotAll,bool fromIsElliotInfoVisible,bool fromClampVertical,
 DrawWaveObjectCache fromWaveObjectCache,bool fromParentInfoVisible,int fromParentDisplayRange,WaveDrawTiming fromTiming=null){
''' + body + r'''
 }
 public static string Run(){
  var fixture=new Fixture();var all=new ElliotAll();
  fixture.draw(all,true,false,null,true,2);
  if(String.Join(",",fixture.events)!="wave3,wave2,wave1,wave0")throw new Exception("original higher-first order");
  fixture.events.Clear();fixture.draw(all,true,false,null,false,2);
  if(String.Join(",",fixture.events)!="wave3,wave2,wave1,wave0")throw new Exception("parent hidden preserves original order");
  var timing=new WaveDrawTiming();timing.begin(true);WaveDrawTiming.mark(timing,Api.waveDrawZigZag);
  fixture.events.Clear();all.missing=1;fixture.draw(all,true,false,null,true,2,timing);
  if(String.Join(",",fixture.events)!="wave3,wave2,wave0")throw new Exception("missing timeframe keeps original order");
  if(fixture.labelViewport.resets!=3)throw new Exception("reset bounds once per draw");
  all.missing=3;
  if(ElliotWaveFrameLayout.resolveHigherCount(all,3)!=2)throw new Exception("missing third");
  all.missing=-1;
  if(ElliotWaveFrameLayout.resolveHigherCount(all,2)!=2)throw new Exception("two requested");
  WaveDrawTiming.mark(timing,Api.waveDrawElliot);timing.keepPeak();
  if(!timing.takeLog().Contains("higherMs=7.0 currentMs=1.0"))throw new Exception("timeframe totals");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(label_fixture(program), "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
