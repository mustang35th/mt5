"""Check Elliott label order, shared point projections and right-edge positioning."""
import re
import unittest

from test_chart_view_cache import direct_view_reads
from test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp
from test_wave_draw_timing import label_fixture
from test_m5_observation_marker_rates import position_cache_fixture

DRAW = ROOT / "Include/Mstng/Draw"



def label_cache_fixture():
    source = (DRAW / "ElliotLabelPositionCache.mqh").read_text(encoding="utf-8-sig")
    index = (DRAW / "ElliotLabelPositionIndex.mqh").read_text(encoding="utf-8-sig")
    scale = (DRAW / "ElliotLabelPriceScale.mqh").read_text(encoding="utf-8-sig")
    index_methods = extracted_methods(index, (
        "reset", "first", "nextCandidate", "markUsed", "allocate", "rebuildIndex", "bucket", "link"))
    prepare = direct_view_reads(method(source, "begin"))
    prepare = re.sub(r'(ChartGetInteger\(.*?, 0, )(\w+)\)', r'\1out \2)', prepare)
    project = method(source, "project").replace("this.points.get(i, fromTime, fromPrice, fromX, fromY)",
                                               "this.points.get(i, fromTime, fromPrice, ref fromX, ref fromY)")
    project = project.replace("this.projectPoint(fromTime, fromPrice, fromX, fromY)",
                              "this.projectPoint(fromTime, fromPrice, out fromX, out fromY)")
    point = method(source, "projectPoint").replace("ChartTimePriceToXY(0, 0, fromTime, fromPrice, fromX, fromY)",
                              "ChartTimePriceToXY(0, 0, fromTime, fromPrice, out fromX, out fromY)")
    offset = method(source, "offsetPrice").replace("window, time, fromPrice)", "out window, out time, out fromPrice)")
    offset = offset.replace("calculateRowPrice(targetY, fromPrice)", "calculateRowPrice(targetY, out fromPrice)")
    prepare_scale = method(scale, "preparePriceScale").replace("getPriceRange(minimum, maximum)", "getPriceRange(ref minimum, ref maximum)")
    capacity = re.search(r'ELLIOT_LABEL_POSITION_CAPACITY (\d+)', index)[1]
    slots = re.search(r'int rowKeys\[(\d+)\]', source)[1]
    price_range = method(source, "getPriceRange").replace("fromMinimum, fromMaximum)", "ref fromMinimum, ref fromMaximum)")
    buckets = re.search(r'int heads\[(\d+)\]', index)[1]
    marker = position_cache_fixture()
    return r'''
public class LabelPositions : Chart {
''' + marker[marker.index(" public class MarkerPositionCache"):]+ r'''
 struct ElliotLabelOffset {public bool ready;public int distance,timeFrame;public double price;}
 public MarkerPositionCache points=new MarkerPositionCache();
 ElliotLabelOffset[] offsets=new ElliotLabelOffset[''' + capacity + r'''];
 const int slots=''' + slots + r''';
 int[] rowKeys=new int[slots];double[] rowPrices=new double[slots];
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
 long iTime(int symbol,int frame,int shift){return latest;}
 int Bars(int symbol,int frame){return count;}
 bool ChartGetInteger(int chart,int field,int window,out long value){value=field==1?width:height;return true;}
 public bool hasConversionFailure(){
''' + method(source, "hasConversionFailure") + r'''}
 public void clear(){
''' + method(source, "clear") + r'''}
 bool conversionFailed;
 PriceScale priceScale=new PriceScale();
 class PriceScale {
 int chartHeight;
 int scaleMatches,firstRow,lastRow;
 double topPrice,rowStep;
 const int _Digits=3;
 const double _Point=0.001;
 bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 public void disable(){
''' + method(scale, "disable") + r'''}
 public void preparePriceScale(MarkerPositionCache fromPoints,int fromHeight){
''' + prepare_scale + r'''}
 public void verifyRowPrice(int fromRow,double fromPrice){
''' + method(scale, "verifyRowPrice").replace("MathMin(", "Math.Min(").replace("MathMax(", "Math.Max(") + r'''}
 public bool calculateRowPrice(int fromRow,out double fromPrice){
  fromPrice=0;
''' + method(scale, "calculateRowPrice").replace("MathAbs(", "Math.Abs(") + r'''}
 }
 WaveDrawTiming timing;
 bool projectPoint(long fromTime,double fromPrice,out int fromX,out int fromY){
''' + point + r'''}
 public void begin(WaveDrawTiming fromTiming=null){
''' + prepare + r'''}
 public bool project(long fromTime,double fromPrice,ref int fromX,ref int fromY,ref int fromIndex,int fromTimeFrame=0){
''' + project + r'''}
 public bool offsetPrice(int fromIndex,int fromX,int fromY,int fromDistance,out double fromPrice){
''' + offset + r'''}
}
'''


class ElliotLabelLayoutTests(unittest.TestCase):
    def test_shared_point_coordinates_conversion_failure_and_right_edge(self):
        source = (DRAW / "DrawChartTextBounds.mqh").read_text(encoding="utf-8-sig")
        draw = (DRAW / "ElliotWaveLabelPosition.mqh").read_text(encoding="utf-8-sig")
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
 public static int projections,measurements,inverse,subwindow;
 public static bool failInverse;
 public static double axisTop,axisStep;
 public static double NormalizeDouble(double value,int digits){return Math.Round(value,digits,MidpointRounding.AwayFromZero);}
 public static bool fail;
 public static bool ChartTimePriceToXY(int chart,int window,long time,double price,out int x,out int y){
  Api.clock+=2000;projections++;x=(int)time;y=(int)price;return !fail;
 }
 public static bool ChartXYToTimePrice(int chart,int x,int y,out int window,out long time,out double price){
  Api.clock+=3000;inverse++;window=subwindow;time=x;price=y;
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
 void CheckCache(){
  var cache=new LabelPositions();
  var timing=new WaveDrawTiming();timing.begin(true);cache.begin(timing);
  var measured=new Context{labelPositions=cache};
  DrawPrice(1,200,-1,12,0,measured);
  DrawPrice(2,200,-1,12,0,measured);
  DrawPrice(1,200,-1,12,0,measured);
  timing.keepPeak();
  Check(timing.takeLog().Contains("projectCalls=2 projectMs=4.0 projectMaxMs=2.0 inverseCalls=1 inverseMs=3.0 inverseMaxMs=3.0"),"skip point and row cache hits");
  failInverse=true;timing.begin(false);cache.begin(timing);
  DrawPrice(3,250,-1,12,0,measured);
  failInverse=false;fail=true;
  DrawPrice(4,250,-1,12,0,measured);
  fail=false;timing.keepPeak();
  Check(timing.takeLog().Contains("projectCalls=2 projectMs=4.0 projectMaxMs=2.0 inverseCalls=1 inverseMs=3.0 inverseMaxMs=3.0"),"include failed calls");
  cache.clear();
  DrawBatch(cache,500,500);
  DrawBatch(cache,500,0);
  DrawBatch(cache,500,0,-2,1);
  DrawBatch(cache,500,0,-2,0);
  cache.points.settings[0]++;DrawBatch(cache,500,500);
  cache.points.settings[2]++;DrawBatch(cache,500,500);
  cache.points.prices[2]++;DrawBatch(cache,500,500);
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
  cache.clear();failInverse=true;
  DrawBatchFallback(cache,1,1);
  failInverse=false;DrawBatch(cache,1,0,-1,1);DrawBatch(cache,1,0);
  cache.clear();fail=true;DrawBatchFallback(cache,1,0);
  fail=false;DrawBatch(cache,1,1);
  cache.clear();subwindow=1;DrawBatch(cache,1,1);DrawBatch(cache,1,0,-1,1);
  subwindow=0;DrawBatch(cache,1,0,-1,1);DrawBatch(cache,1,0);
 }
 void CheckFrameCoordinates(){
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
 }
 void CheckReorderedPoints(){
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
  cache.begin();context=new Context{labelPositions=cache};projections=0;
  var higher=new Context{labelPositions=cache,labelTimeFrame=15};
  Check(DrawPrice(512,200,-2,12,0,higher)==176 && projections==0,"share XY when full without replacing the original offset");
  Check(DrawPrice(700,250,-1,12,0,context)==238,"direct fallback when full");
  for(int i=512;i>=2;i--)DrawPrice(i,200,-1,12,0,context);
  Check(projections==1,"full cache does not evict reordered points");
  cache.begin();context=new Context{labelPositions=cache};DrawPrice(700,250,-1,12,0,context);
  cache.begin();context=new Context{labelPositions=cache};DrawPrice(700,250,-1,12,0,context);
  Check(projections==2,"unused slot recovered next draw");
 }
 void CheckPriceScale(){
  var cache=new LabelPositions{height=470};
  cache.points.prices[1]=161.32;cache.points.prices[2]=161.51;
  axisTop=161.51;axisStep=(axisTop-161.32)/470;
  double value;cache.begin();inverse=0;
  // USDJPY M5 main window. Check the two edges first, then the remaining rows.
  Check(cache.offsetPrice(-1,10,-12,12,out value) && value==161.510,"first row");
  Check(cache.offsetPrice(-1,10,481,-12,out value) && value==161.320,"last row");
  for(int row=1;row<469;row++){
   Check(cache.offsetPrice(-1,55,row-12,12,out value) && value==NormalizeDouble(161.51-0.19*row/470,3),"all rows");
  }
  Check(inverse==3,"three real samples suffice across the visible scale");
  Check(cache.offsetPrice(-1,-1,155,0,out value) && cache.offsetPrice(-1,10,471,0,out value) && inverse==5,"outside always uses API");
  cache.begin();inverse=0;
  for(int row=20;row<25;row++)cache.offsetPrice(-1,10,row,0,out value);
  Check(inverse==5,"clustered matches do not validate the scale");
  axisTop+=0.01;
  cache.offsetPrice(-1,10,300,0,out value);
  axisTop-=0.01;
  cache.offsetPrice(-1,10,310,0,out value);
  cache.offsetPrice(-1,10,320,0,out value);
  Check(inverse==8,"a mismatch disables interpolation until next draw");
  cache.height=400;axisTop=1.2;axisStep=0.0005;
  cache.points.prices[1]=1.0;cache.points.prices[2]=axisTop;cache.begin();inverse=0;
  for(int row=0;row<=200;row+=100)cache.offsetPrice(-1,10,row,0,out value);
  Check(cache.offsetPrice(-1,10,102,0,out value) && value==1.149 && inverse==3,"new scale validated");
  Check(cache.offsetPrice(-1,10,101,0,out value) && inverse==4,"rounding boundary needs API");
  Check(cache.offsetPrice(-1,10,250,0,out value) && inverse==5,"extend the verified range only via API");
  Check(cache.offsetPrice(-1,10,230,0,out value) && inverse==5,"interpolate inside verified range");
  cache.height=1024;axisStep=0.001;cache.points.prices[1]=0.176;cache.begin();inverse=0;
  foreach(int row in new[]{0,512,0,250})cache.offsetPrice(-1,10,row,0,out value);
  Check(inverse==4,"slot collisions cannot qualify two rows as three samples");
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
 }
 void CheckSharedRows(){
  var cache=new LabelPositions{height=1025};cache.points.prices[1]=10;cache.points.prices[2]=522;
  cache.begin();inverse=0;
  var context=new Context{labelPositions=cache};
  Check(context.loadPriceRange() && context.rangeReads==0 && context.chartHeight==1025
    && context.priceMin==10 && context.priceMax==522 && context.pricePerPixel==0.5,"shared main price scale");
  double value;
  Check(cache.offsetPrice(-1,5,50,10,out value) && value==60 && inverse==1,"initial row");
  Check(cache.offsetPrice(-1,700,72,-12,out value) && value==60 && inverse==1,"same row at different x and offset");
  Check(cache.offsetPrice(-1,7,572,0,out value) && value==572 && inverse==2,"row collision");
  Check(cache.offsetPrice(-1,7,60,0,out value) && value==60 && inverse==3,"replaced row");
  Check(cache.offsetPrice(-1,-1,60,0,out value) && cache.offsetPrice(-1,1000,60,0,out value) && inverse==5,"outside x");
  Check(cache.offsetPrice(-1,50,-1,0,out value) && cache.offsetPrice(-1,20,-1,0,out value) && inverse==7,"outside y");
  cache.begin();failInverse=true;
  Check(!cache.offsetPrice(-1,2,60,0,out value) && inverse==8,"no stale rows or failed conversion");
  failInverse=false;subwindow=1;
  Check(cache.offsetPrice(-1,2,60,0,out value) && inverse==9,"subwindow price not shared");
  subwindow=0;Check(cache.offsetPrice(-1,2,60,0,out value) && inverse==10,"main retry");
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
 }
 void DrawBatchFallback(LabelPositions cache,int expected,int expectedInverse){
  projections=inverse=0;cache.begin();
  var context=new Context{labelPositions=cache};
  double scale=(cache.points.prices[2]-cache.points.prices[1])/(cache.height-1);
  Check(DrawPrice(1,200,-1,12,0,context)==200+12*scale && projections==expected && inverse==expectedInverse,
    "fallback uses the active chart price scale");
 }
 public string Run(){
  CheckPriceScale();inverse=0;
  drawProperties=this;var context=new Context();int x,y;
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
  CheckCache();
  CheckFrameCoordinates();
  CheckReorderedPoints();
  CheckSharedRows();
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
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(label_fixture(program), "(New-Object Fixture).Run()"))

    def test_production_draw_preserves_original_higher_to_current_order(self):
        source = (DRAW / "DrawElliot.mqh").read_text(encoding="utf-8-sig")
        body = method(source, "draw").replace("::", ".").replace("NULL", "null")
        body = body.replace("Elliot *elliot", "Elliot elliot")
        program = r'''
using System.Collections.Generic;
public class Market {public int timeFrame=5;public string symbolName="USDJPY";}
public class Elliot {public int index;public Elliot(int value){index=value;}}
public class ElliotAll {
 public Market marketContext=new Market();public int missing=-1;
 public Elliot getElliot(int frame,int higher){return higher==missing ? null : new Elliot(higher);}
}
public class Logger {public void setMarketContext(Market context){}}
public class LogUtil {
 public static void printMethodStart(Logger logger,string method){}
 public static void printMethodEnd(Logger logger,string method,bool result){}
}
public class DrawWaveObjectCache {}
public class Viewport {public int resets;public void reset(){resets++;}}
public class DrawChartTextBounds {public static bool shouldAdjustRightBoundary(string symbol,int frame){return true;}}
public class Fixture {
 public ElliotAll elliotAll;public DrawWaveObjectCache waveObjectCache;
 public Viewport labelViewport=new Viewport();
 public bool clampVertical,adjustRightBoundary;public int layoutHigherTimeFrameDisplayCount,reservedRightWidth=100;
 public Logger logger=new Logger();public const string __FUNCTION__="draw";
 public List<string> events=new List<string>();
 public int getLayoutHigherTimeFrameDisplayCount(){return 3;}
 public void setLabel(){}public void setElliotTable(){}
 public static string IntegerToString(int value){return value.ToString();}
 public void setElliot(Elliot elliot,string name,int size,double up,double down,int lane,WaveDrawTiming timing){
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
  WaveDrawTiming.mark(timing,Api.waveDrawElliot);timing.keepPeak();
  if(!timing.takeLog().Contains("higherMs=7.0 currentMs=1.0"))throw new Exception("timeframe totals");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(label_fixture(program), "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
