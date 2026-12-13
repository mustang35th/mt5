"""Check Elliott label order, shared point projections and right-edge positioning."""
import re
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp
from test_wave_draw_timing import label_fixture
from test_m5_observation_marker_rates import position_cache_fixture

DRAW = ROOT / "Include/Mstng/Draw"



def label_cache_fixture():
    source = (DRAW / "ElliotLabelPositionCache.mqh").read_text(encoding="utf-8-sig")
    prepare = method(source, "begin")
    prepare = re.sub(r'(ChartGetInteger\(.*?, 0, )(\w+)\)', r'\1out \2)', prepare)
    project = method(source, "project").replace("this.points.get(fromIndex, fromTime, fromPrice, fromX, fromY)",
                                               "this.points.get(fromIndex, fromTime, fromPrice, ref fromX, ref fromY)")
    project = project.replace("ChartTimePriceToXY(0, 0, fromTime, fromPrice, fromX, fromY)",
                              "ChartTimePriceToXY(0, 0, fromTime, fromPrice, out fromX, out fromY)")
    offset = method(source, "offsetPrice").replace("window, time, fromPrice)", "out window, out time, out fromPrice)")
    capacity = re.search(r'ElliotLabelOffset offsets\[(\d+)\]', source)[1]
    marker = position_cache_fixture()
    return r'''
public class LabelPositions : Chart {
''' + marker[marker.index(" public class MarkerPositionCache"):]+ r'''
 struct ElliotLabelOffset {public bool ready;public int distance;public double price;}
 public MarkerPositionCache points=new MarkerPositionCache();
 ElliotLabelOffset[] offsets=new ElliotLabelOffset[''' + capacity + r'''];
 long latestBar;int barCount,nextIndex;
 public long latest=600,width=1000,height=501;public int count=10000;
 const int _Symbol=1,_Period=5,CHART_WIDTH_IN_PIXELS=1,CHART_HEIGHT_IN_PIXELS=2;
 int ArraySize(ElliotLabelOffset[] values){return values.Length;}
 long iTime(int symbol,int frame,int shift){return latest;}
 int Bars(int symbol,int frame){return count;}
 bool ChartGetInteger(int chart,int field,int window,out long value){value=field==1?width:height;return true;}
 public void clear(){
''' + method(source, "clear") + r'''}
 public void begin(){
''' + prepare + r'''}
 public bool project(long fromTime,double fromPrice,ref int fromX,ref int fromY,ref int fromIndex){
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
        point = point.replace("NULL", "null").replace("this.pointX, this.pointY, this.pointIndex)",
                                                       "ref this.pointX, ref this.pointY, ref this.pointIndex)")
        offset = method(source, "loadOffsetPrice").replace("NULL", "null")
        offset = offset.replace("window, time, fromPrice)", "out window, out time, out fromPrice)")
        offset = offset.replace("fromDistance, fromPrice)", "fromDistance, out fromPrice)")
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
 public static bool fail;
 public static bool ChartTimePriceToXY(int chart,int window,long time,double price,out int x,out int y){
  projections++;x=(int)time;y=(int)price;return !fail;
 }
 public static bool ChartXYToTimePrice(int chart,int x,int y,out int window,out long time,out double price){
  inverse++;window=subwindow;time=x;price=y;return !failInverse;
 }
 public static bool TextGetSize(string text,out uint width,out uint height){
  measurements++;width=100;height=12;return true;
 }
}
''' + label_cache_fixture() + r'''
public class Context : Chart {
 public LabelPositions labelPositions;int pointIndex=-1;
 public bool loadOffsetPrice(int fromDistance,out double fromPrice){
  fromPrice=0;
''' + offset + r'''}

 bool pointReady;long pointTime;double pointPrice;int pointX,pointY;
 public int chartWidth=1000,chartHeight=501;public double priceMin=0,priceMax=500;
 public bool loadChartWidth(){return true;}public bool loadChartHeight(){return true;}
 public bool rangeReady=true;
 public bool loadPriceRange(){return rangeReady;}public bool prepareFont(string name,int size){return true;}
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
  Check(projections==expected && inverse==(expectedInverse<0?expected:expectedInverse),
        "unexpected conversion calls "+projections+"/"+inverse+" expected "+expected+"/"+expectedInverse);
 }
 void CheckCache(){
  var cache=new LabelPositions();
  DrawBatch(cache,500,500);
  DrawBatch(cache,500,0);
  DrawBatch(cache,500,0,-2,500);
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
 void DrawBatchFallback(LabelPositions cache,int expected,int expectedInverse){
  projections=inverse=0;cache.begin();
  var context=new Context{labelPositions=cache};
  Check(DrawPrice(1,200,-1,12,0,context)==212 && projections==expected && inverse==expectedInverse,"fallback");
 }
 public string Run(){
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
  stamp=1000;Check(!Fit(ref stamp,238,context) && measurements==501,"offscreen anchor");
  stamp=975;Check(Fit(ref stamp,238,context,false) && stamp==975 && measurements==501,"history skips width");
  fail=true;Check(!context.loadPoint(600,200,out x,out y),"failure");
  Check(DrawPrice(600,200,-1,12,0,context)==212,"price range fallback");
  stamp=600;Check(!Fit(ref stamp,212,context),"do not reuse stale projection");
  fail=false;Check(Fit(ref stamp,212,context) && stamp==600,"retry on recovery");
  int before=projections;var next=new Context();
  Check(next.loadPoint(600,200,out x,out y) && projections==before+1,"fresh draw");
  CheckCache();
  clampVertical=true;
  var edges=new Context();
  Check(DrawPrice(1,500,1,12,0,edges)==492,"top edge inset");
  Check(DrawPrice(1,0,-1,12,-1,edges)==8,"negative lane uses base inset");
  Check(DrawPrice(1,500,1,12,2,edges)==456,"two higher lanes at top");
  Check(DrawPrice(1,0,-1,12,2,edges)==44,"two higher lanes at bottom");
  Check(DrawPrice(1,500,1,12,99,edges)==250,"inset capped at chart midpoint");
  edges.rangeReady=false;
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
public class DrawChartTextBounds {public static bool shouldAdjustRightBoundary(string symbol,int frame){return true;}}
public class Fixture {
 public ElliotAll elliotAll;public DrawWaveObjectCache waveObjectCache;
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
  WaveDrawTiming.mark(timing,Api.waveDrawElliot);timing.keepPeak();
  if(!timing.takeLog().Contains("higherMs=7.0 currentMs=1.0"))throw new Exception("timeframe totals");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(label_fixture(program), "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
