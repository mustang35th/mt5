"""Verify the MQL drawing cache against a changing chart with counted API calls."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

def direct_view_reads(source):
    """Route isolated consumers without a drawing scope to their existing per-chart API stubs."""
    for name, api in (("getInteger", "ChartGetInteger"), ("getDouble", "ChartGetDouble"),
                      ("barTime", "iTime"), ("barCount", "Bars")):
        source = re.sub(r"DrawChartViewCache(?:::|\.)" + name + r"\(", api + "(", source)
    return source


def chart_view_fixture():
    from Common.test_elliot_panel import DRAW, scoped_class_fixture, syntax
    view = (DRAW / 'Cache/DrawVisibleRangeCache.mqh').read_text(encoding='utf-8-sig')
    for key, value in re.findall(r'^const ulong (drawVisibleRange\w+) = (\d+);', view, re.M):
        view = view.replace(key, value)
    view = view[view.index('class DrawVisibleRangeCache'):view.rindex('};') + 1]
    view = view.replace("public:", "").replace("private:", "").replace("ENUM_CHART_PROPERTY_INTEGER", "int")
    view = view.replace("DrawSyncTiming::chartInteger", "ChartGetInteger")
    view = view.replace("DrawSyncTiming::recordRangeHit()", "rangeHits++")
    view = view.replace("DrawChartActivity::isBackground()", "(viewBehind || viewMinimized)")
    view = syntax(view).replace("bool fromReuse, long fromValue", "bool fromReuse, out long fromValue")
    view = view.replace("fromProperty, 0, fromValue)", "fromProperty, 0, out fromValue)")
    view = re.sub(r"^    (?=(?:void |bool |DrawVisibleRangeCache\())", "    public ", view, flags=re.M)
    view = view.replace("class DrawVisibleRangeCache {", "public class DrawVisibleRangeCache : ChartViewApi {")
    source = (DRAW / 'Cache/DrawChartViewCache.mqh').read_text(encoding='utf-8-sig')
    source = source.replace("DrawSyncTiming::chartInteger", "ChartGetInteger").replace("DrawSyncTiming::chartDouble", "ChartGetDouble")
    source = source.replace("reuseSize, fromValue)", "reuseSize, out fromValue)")
    source = source.replace("DrawVisibleRangeCache visibleRange;", "DrawVisibleRangeCache visibleRange = new DrawVisibleRangeCache();")
    source = re.sub(r'ENUM_CHART_PROPERTY_(INTEGER|DOUBLE)', 'int', source)
    source = source.replace('long &fromValue', 'out long fromValue').replace('double &fromValue', 'out double fromValue')
    source = re.sub(r', fromWindow, (value|fromValue)\)', r', fromWindow, out \1)', source)
    source = source.replace('ArraySize(integerKeys)', 'integerKeys.Length').replace('ArraySize(doubleKeys)', 'doubleKeys.Length')
    source = source.replace("DrawChartActivity::isBackground()", "(viewBehind || viewMinimized)")
    source = source.replace("DrawWorkload::recordCheck(fitModeReuse)", "modeRetained++")
    for key, value in re.findall(r'^const ulong (drawView\w+) = (\d+);', source, re.M):
        source = source.replace(key, value)
    body = scoped_class_fixture(source, 'DrawChartViewCache')
    body = body.replace('    static double getDouble(', '    public static double getDouble(')
    return view + body.replace(': MqlApi, IDisposable', ': ChartViewApi, IDisposable') + r'''
public class ChartViewApi : MqlApi {
 public const int CHART_FIRST_VISIBLE_BAR=3,CHART_VISIBLE_BARS=4,CHART_SCALE=5,CHART_SHIFT=6,
    CHART_SCALEFIX_11=7,CHART_SCALE_PT_PER_BAR=8,CHART_PRICE_MIN=9,CHART_PRICE_MAX=10,CHART_SHIFT_SIZE=11,CHART_SCALEFIX=12,CHART_FIXED_MIN=13,CHART_FIXED_MAX=14;
 public const string _Symbol="USDCHF";
 public const int _Period=5;
 public static int integerCalls, doubleCalls, timeCalls, barCalls, rangeHits, modeRetained;
 public static ulong cacheTick;
 public static bool viewBehind,viewMinimized;
 public static ulong GetTickCount64(){return cacheTick;}
 public static bool failed;
 public static double minimum=0.8;
 public static int bars=900;
 public static long firstBar=3,visibleBars=4;
 public static long latestValue=123;
 public static bool MathIsValidNumber(double value){return !double.IsInfinity(value)&&!double.IsNaN(value);}
 public static bool ChartGetInteger(long chart,int key,int window,out long value){
  integerCalls++;
  if(key==CHART_FIRST_VISIBLE_BAR)value=firstBar;
  else if(key==CHART_VISIBLE_BARS)value=visibleBars;
  else value=key<=2?MqlApi.ChartGetInteger(chart,key,window):key;
  return !failed;
 }
 public static bool ChartGetDouble(long chart,int key,int window,out double value){
  doubleCalls++;value=key==CHART_PRICE_MIN?minimum:key;return !failed;
 }
 public static long iTime(string symbol,int period,int shift){timeCalls++;return latestValue-shift;}
 public static int Bars(string symbol,int period){barCalls++;return bars;}
}
'''


class ChartViewTests(unittest.TestCase):
    def test_pair_rank_avoids_panel_only_if_it_fits_above_controls(self):
        from Common.test_m5_observation_history_reader import ROOT, extracted_methods, run_csharp
        validator = ROOT / "Include/Mstng/Strength/Rank/CurrencyStrengthRankValidator.mqh"
        path = ROOT / "Include/Mstng/Draw/Strength/PairRank/CurrencyStrengthRankLayout.mqh"
        methods = extracted_methods(path.read_text(encoding='utf-8-sig'), (
            'initialize', 'reserve', 'calculateYDistance', 'getColumnCenter', 'getRankTopOffset',
            'getM5BarTimeTopOffset', 'getModeBadgeTopOffset', 'isValidRank',
        ))
        source = r'''
using System;
public static class CurrencyStrengthRankValidator {
''' + extracted_methods(validator.read_text(encoding='utf-8-sig'), ('isValidRank',)) + r'''}
public class DrawZigZagElliotInfoLayout {
 public static int getStrengthTop(){return 100;}
 public static int getMinimumRightDistance(){return 12;}
 public static int getWidth(){return 240;}
}
public class Fixture {
 const int CORNER_RIGHT_UPPER=1,CHART_HEIGHT_IN_PIXELS=2,CHART_WIDTH_IN_PIXELS=3;
 long chartId=0;
 int height=800,corner,xDistance,yDistance,lastPositionXDistance,lastPositionYDistance;
 int reservedLeft,reservedRight,reservedTop,reservedBottom,panelWidth,panelHeight,rankTopOffset,rankRowHeight;
 bool positionsReady,reservedAreaEnabled;
 int ChartGetInteger(long id,int prop,int window){return prop==CHART_HEIGHT_IN_PIXELS?height:1000;}
 public string Run(){
  initialize(2);calculateYDistance();
  if(corner!=CORNER_RIGHT_UPPER || positionsReady || lastPositionXDistance!=0 || lastPositionYDistance!=0)
   throw new Exception("initial position");
  if(xDistance!=12 || yDistance!=100 || getColumnCenter(true)!=60 || getColumnCenter(false)!=180)
   throw new Exception("initial layout");
  reserve(800,20,900,350);calculateYDistance();
  if(yDistance!=358)throw new Exception("overlap");
  height=704;calculateYDistance();
  if(yDistance!=100)throw new Exception("bottom control area");
  height=705;calculateYDistance();
  if(yDistance!=358)throw new Exception("exact fit");
  reserve(0,20,748,350);calculateYDistance();
  if(yDistance!=100)throw new Exception("side-by-side");
  if(isValidRank(0)||!isValidRank(1)||!isValidRank(8)||isValidRank(9)||getRankTopOffset(8)!=202
     ||getM5BarTimeTopOffset()!=224||getModeBadgeTopOffset()!=248)throw new Exception("rows");
  return "PASS";
 }
''' + direct_view_reads(methods) + '}'
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_invalid_price_pair_refresh_once_per_projection(self):
        from Common.test_elliot_panel import API
        from Common.test_m5_observation_history_reader import run_csharp
        program = "using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n" + API + chart_view_fixture() + r'''
public class Fixture : ChartViewApi {
 public static void Run(){
  using(var outer=new DrawChartViewCache()){
   double price;
   minimum=10;
   for(int i=9;i<=11;i++)DrawChartViewCache.getDouble(0,i,0,out price);
   minimum=0.8;
   if(!DrawChartViewCache.beginPriceRetry(0))throw new Exception("first retry");
   using(var inner=new DrawChartViewCache()){
    if(DrawChartViewCache.beginPriceRetry(42))throw new Exception("nested retry");
    if(DrawChartViewCache.getDouble(0,9,0)!=0.8)throw new Exception("minimum");
    for(int i=9;i<=11;i++)DrawChartViewCache.getDouble(42,i,0,out price);
    if(doubleCalls!=5)throw new Exception("only price pair");
  for(int i=13;i<=14;i++){
   DrawChartViewCache.getDouble(0,i,0,out price);
   DrawChartViewCache.getDouble(42,i,0,out price);
  }
  if(doubleCalls!=7)throw new Exception("fixed bounds shared within event");
   }
   DrawChartViewCache.invalidatePriceRange();
   for(int i=13;i<=14;i++)DrawChartViewCache.getDouble(0,i,0,out price);
  if(doubleCalls!=9)throw new Exception("fixed bounds cleared on price invalidation");
  if(!DrawChartViewCache.beginPriceRetry(0))throw new Exception("new projection");
  }
 }
}'''
        run_csharp(program, "[Fixture]::Run()")

    def test_lazy_nested_reads_invalidation_and_retries(self):
        from Common.test_elliot_panel import API
        from Common.test_m5_observation_history_reader import run_csharp
        program = "using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n" + API + chart_view_fixture() + r'''
public class Fixture : ChartViewApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static void ReadView(){
  long n;double price;
  for(int i=1;i<=8;i++)Check(DrawChartViewCache.getInteger(0,i,0,out n),"integer");
  for(int i=9;i<=11;i++)Check(DrawChartViewCache.getDouble(42,i,0,out price),"price");
  DrawChartViewCache.barTime(_Symbol,_Period,0);DrawChartViewCache.barCount(_Symbol,_Period);
 }
 public static string Run(){
  using(var outer=new DrawChartViewCache()){
   long before=DrawChartViewCache.getProjectionRevision(0);
   Check(before>0 && DrawChartViewCache.getProjectionRevision(99)==0,"current chart only");
   Check(integerCalls+doubleCalls+timeCalls+barCalls==0,"lazy");
   ReadView();
   using(var inner=new DrawChartViewCache()){ReadView();inner.finish();}
   ReadView();
   Check(integerCalls==8 && doubleCalls==3 && timeCalls==1 && barCalls==1,"one read per property");
   Width=900;minimum=0.85;
   Check(DrawChartViewCache.getInteger(42,1)==1400 && DrawChartViewCache.getDouble(0,9,0)==0.8,"current chart aliases");
   Check(DrawChartViewCache.getInteger(99,1)==900 && DrawChartViewCache.getInteger(0,1,1)==900,"other chart or window");
   Check(before==DrawChartViewCache.getProjectionRevision(42),"nested scope");
   DrawChartViewCache.invalidatePriceRange();
   Check(before!=DrawChartViewCache.getProjectionRevision(0),"price invalidation");
   DrawChartViewCache.invalidate();ReadView();
   Check(integerCalls==18 && doubleCalls==6 && timeCalls==1 && barCalls==1,"FIT invalidates only chart properties");
   Check(DrawChartViewCache.getDouble(0,9,0)==0.85,"fresh price");
   latestValue=124;bars=901;
   Check(DrawChartViewCache.barTime("USDJPY",5,0)==124 && DrawChartViewCache.barTime(_Symbol,5,2)==122
         && DrawChartViewCache.barCount(_Symbol,60)==901,"other symbol, historical or other period");
   Check(DrawChartViewCache.barTime(_Symbol,5,0)==123 && DrawChartViewCache.barCount(_Symbol,5)==900,"own series");
  }
  Check(DrawChartViewCache.getProjectionRevision(0)==0,"outside projection scope");
  Width=777;Check(DrawChartViewCache.getInteger(0,1)==777,"outside scope");
  using(var next=new DrawChartViewCache()){
   failed=true;long n;double price;
   Check(!DrawChartViewCache.getInteger(0,1,0,out n)&&!DrawChartViewCache.getDouble(0,9,0,out price),"failed read");
   failed=false;Width=0;bars=0;latestValue=0;
   Check(DrawChartViewCache.getInteger(0,1)==0 && DrawChartViewCache.barCount(_Symbol,5)==0 &&
         DrawChartViewCache.barTime(_Symbol,5,0)==0,"unready");
   Width=1234;bars=902;latestValue=125;minimum=0.88;
   Check(DrawChartViewCache.getInteger(0,1)==1234 && DrawChartViewCache.getDouble(0,9,0)==0.88 &&
         DrawChartViewCache.barCount(_Symbol,5)==902 && DrawChartViewCache.barTime(_Symbol,5,0)==125,"retry");
  }
  cacheTick=100;DrawChartViewCache.setSizeReuse(true);integerCalls=0;doubleCalls=0;
  using(var first=new DrawChartViewCache()){ReadView();}
  Width=812;cacheTick=5099;
  using(var second=new DrawChartViewCache()){
   ReadView();
   Check(integerCalls==10 && doubleCalls==5 && DrawChartViewCache.getInteger(0,1)==1234,"reuse settings but refresh viewport and price range");
  }
  cacheTick=5100;
  using(var next=new DrawChartViewCache()){
   ReadView();
   Check(DrawChartViewCache.getInteger(0,1)==1234 && integerCalls==16 && doubleCalls==8,"periodic refresh");
   long version=DrawChartViewCache.getViewRevision();
   long horizontal=DrawChartViewCache.getRangeRevision();
   minimum=0.91;DrawChartViewCache.invalidatePriceRange();ReadView();
   Check(integerCalls==16 && doubleCalls==10 && DrawChartViewCache.getDouble(0,9,0)==0.91,"FIT keeps geometry and shift only");
   Check(DrawChartViewCache.getViewRevision()!=version,"FIT invalidates coordinates");
   Check(DrawChartViewCache.getRangeRevision()==horizontal,"FIT retains time range");
   DrawChartViewCache.invalidate();Width=0;
   Check(DrawChartViewCache.getRangeRevision()!=horizontal,"view change invalidates time range");
   ReadView();
   Check(integerCalls==24 && doubleCalls==13,"change event clears all retained settings");
   Check(DrawChartViewCache.getInteger(0,1)==0,"zero not retained");
   Width=840;Check(DrawChartViewCache.getInteger(0,1)==840,"resize immediate retry");
  }
  DrawChartViewCache.observeSeries(125,902,0);integerCalls=0;
  using(var initial=new DrawChartViewCache()){ReadView();}
  cacheTick=20099;
  using(var stable=new DrawChartViewCache()){ReadView();ReadView();}
  Check(integerCalls==12 && rangeHits==1,"complete range reused once per event");
  cacheTick=20100;
  using(var expired=new DrawChartViewCache()){ReadView();}
  Check(integerCalls==14 && rangeHits==1,"non-sliding range expiry");
  DrawChartViewCache.observeSeries(126,902,902);
  using(var newBar=new DrawChartViewCache()){ReadView();}
  DrawChartViewCache.observeSeries(126,903,902);
  using(var history=new DrawChartViewCache()){ReadView();}
  DrawChartViewCache.observeSeries(126,903,0);
  using(var reset=new DrawChartViewCache()){ReadView();}
  Check(integerCalls==38 && rangeHits==1,"bar rollover, history and reset invalidate");
  DrawChartViewCache.invalidate();
  using(var partial=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,3);}
  using(var complete=new DrawChartViewCache()){ReadView();}
  Check(integerCalls==47 && rangeHits==1,"incomplete pair cannot cross events");
  cacheTick=6590;
  using(var rewind=new DrawChartViewCache()){ReadView();}
  Check(integerCalls==55 && rangeHits==1,"backward clock");
  DrawChartViewCache.invalidate();integerCalls=0;
  using(var retry=new DrawChartViewCache()){
   firstBar=-1;visibleBars=0;long value;
   Check(DrawChartViewCache.getInteger(0,3)==-1 && DrawChartViewCache.getInteger(0,4)==0,"invalid range returned");
   firstBar=0;visibleBars=350;failed=true;
   Check(!DrawChartViewCache.getInteger(0,4,0,out value),"failed read remains retryable");
   failed=false;
   Check(DrawChartViewCache.getInteger(0,4)==350 && DrawChartViewCache.getInteger(0,3)==0,"retry in reverse order");
  }
  using(var retained=new DrawChartViewCache()){
   Check(DrawChartViewCache.getInteger(0,3)==0 && DrawChartViewCache.getInteger(0,4)==350
       && integerCalls==5 && rangeHits==2,"index zero is valid and a complete pair shares one hit");
  }
  DrawChartViewCache.invalidate();integerCalls=0;
  using(var fixedMode=new DrawChartViewCache()){ReadView();DrawChartViewCache.getInteger(0,12);}
  using(var unchanged=new DrawChartViewCache()){ReadView();DrawChartViewCache.getInteger(0,12);}
  Check(integerCalls==9,"scale fix shared alongside all six settings and visible range");
  DrawChartViewCache.invalidate();
  using(var changed=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,12);}
  Check(integerCalls==10,"chart change refreshes fixed mode");
  DrawChartViewCache.invalidate();integerCalls=0;
  using(var size=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,1);}
  cacheTick+=4900;
  using(var late=new DrawChartViewCache()){ReadView();}
  cacheTick+=100;
  using(var settings=new DrawChartViewCache()){ReadView();}
  Check(integerCalls==12,"size refresh retains a recent time range");
  cacheTick+=14900;
  using(var due=new DrawChartViewCache()){ReadView();}
  Check(integerCalls==18,"size refresh never extends range expiry");
  Width=841;cacheTick+=10100;
  using(var resize=new DrawChartViewCache()){Check(DrawChartViewCache.getInteger(0,1)==841,"30s dimension expiry");}
  viewBehind=true;DrawChartViewCache.invalidate();integerCalls=0;
  using(var first=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,3);DrawChartViewCache.getInteger(0,4);}
  cacheTick+=59999;
  using(var reused=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,3);}
  Check(integerCalls==2,"background range retained");
  cacheTick++;
  using(var dueBack=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,3);DrawChartViewCache.getInteger(0,4);}
  Check(integerCalls==4,"bounded background reuse");
  DrawChartViewCache.invalidate();
  using(var moved=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,3);DrawChartViewCache.getInteger(0,4);}
  Check(integerCalls==6,"scroll invalidation in background");
  viewBehind=false;cacheTick+=15000;
  using(var frontAgain=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,3);}
  Check(integerCalls==7,"foreground uses shorter expiry");
  DrawChartViewCache.invalidate();integerCalls=modeRetained=0;viewBehind=true;
  using(var initialMode=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,12);}
  cacheTick+=5000;
  using(var backMode=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,12);}
  Check(integerCalls==1 && modeRetained==1,"reuse fixed mode in background");
  cacheTick+=25000;
  using(var expiredMode=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,12);}
  Check(integerCalls==2,"fixed mode expiry not extended");
  viewBehind=false;
  using(var frontMode=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,12);}
  Check(integerCalls==3,"recheck fixed mode on return");
  viewBehind=true;integerCalls=0;DrawChartViewCache.invalidate();
  using(var startScale=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,5);}
  cacheTick+=5000;
  using(var keepScale=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,5);}
  Check(integerCalls==1,"background scale reuse");
  DrawChartViewCache.invalidate();
  using(var zoomScale=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,5);}
  viewBehind=false;
  using(var returnScale=new DrawChartViewCache()){DrawChartViewCache.getInteger(0,5);}
  Check(integerCalls==3,"zoom and foreground invalidate scale");
  DrawChartViewCache.setSizeReuse(false);Width=999;
  using(var next=new DrawChartViewCache()){Check(DrawChartViewCache.getInteger(0,1)==999,"disabled");}
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(program, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
