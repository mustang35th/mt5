"""Exercise the production vertical-fit lifecycle with chart and price-axis stubs."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, draw_sync_policy_fixture, extracted_methods, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def fit_fixture():
    source = (DIRECTORY / 'Chart/ElliotVerticalFitController.mqh').read_text(encoding='utf-8-sig')
    body = source[source.index('class ElliotVerticalFitController'):source.rindex('};')]
    body = body.replace('class ElliotVerticalFitController {', 'public class ElliotVerticalFitController : Api {')
    body = body.replace('public:', '').replace('private:', '').replace('NULL', 'null').replace('::', '.')
    body = body.replace('~ElliotVerticalFitController()', 'void Dispose()')
    body = re.sub(r'^    (?=(?:bool |void |ElliotVerticalFitController\())', '    public ', body, flags=re.M)
    body = body.replace('const int', 'int').replace('const bool', 'bool').replace('delete this.fit;', 'this.fit.release();')
    body = re.sub(r'(ElliotAll|DrawElliotVerticalFit|DrawElliotButtons|Logger) [*&]', r'\1 ', body)
    body = body.replace('const string fromMethod', 'string fromMethod')
    body = body.replace('bool &fromButtonState', 'ref bool fromButtonState')
    body = body.replace('__FUNCTION__, buttonState))', '__FUNCTION__, ref buttonState))')
    body = body.replace('buttonStateValue))', 'ref buttonStateValue))')
    body = body.replace('(bool)buttonStateValue', 'buttonStateValue != 0').replace('(string)', '')
    return body + '}\n'


class VerticalFitTests(unittest.TestCase):
    def test_visible_rate_cache_rechecks_latest_and_invalidates(self):
        src = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitRateCache.mqh').read_text(encoding='utf-8-sig')
        body = extracted_methods(src, ("getVisibleRateRange", "tryReuseCurrentBar", "tryAdvanceOneBar",
                                       "loadFullRange", "storeClosedRange"))
        body = body.replace("public ", "").replace("Logger fromLogger", "int fromLogger")
        body = body.replace("double toPrice", "ref double toPrice").replace("getVisibleRateRange(", "range(")
        body = body.replace("int fromLogger,", "").replace("this.loadFullRange(fromLogger,", "this.loadFullRange(")
        body = body.replace("MqlRates rates[];", "var rates=new MqlRates[3];")
        body = body.replace("DrawSyncTiming.copyRates", "copyRates")
        body = body.replace('MathMin(', 'Math.Min(').replace('MathMax(', 'Math.Max(')
        body = body.replace('Util.isStrategyTester()', 'tester')
        retry = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitRetryState.mqh').read_text(encoding='utf-8-sig')
        body = body.replace('this.retry.', 'this.')
        body = body.replace("ElliotFitChartRange.", "")
        body = re.sub(r"(\b(?:request|tryReuseCurrentBar|tryAdvanceOneBar|loadFullRange)\([^;]*?)toPriceMin, toPriceMax\)",
                      r"\1ref toPriceMin, ref toPriceMax)", body)
        chart = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitChartRange.mqh').read_text(encoding='utf-8-sig')
        capture = method(chart, 'capture').replace('MathMin(', 'Math.Min(').replace('MathMax(', 'Math.Max(')
        capture = capture.replace('ArrayGetAsSeries(fromHigh)', 'highSeriesFlag').replace('ArrayGetAsSeries(fromLow)', 'lowSeriesFlag')
        wait = method(retry, 'shouldWait').replace('Util::isStrategyTester()', 'tester')
        recovered = method(retry, 'recordSuccess').replace('fromLogger.info(__FUNCTION__,', 'info(')
        record = method(retry, 'recordFailure').replace('fromLogger.error(__FUNCTION__,', 'error(').replace('(int)synced', 'synced')
        source = r'''
using System;
public class Fixture {
 const int TERMINAL_MAXBARS=1;
 const double EMPTY_VALUE=double.MaxValue;
 int leftShift=-1,rightShift,capturedTotal,limit=50000;
 bool ready,highSeriesFlag,lowSeriesFlag;
 long capturedBar;
 double rangeMin,rangeMax;
 int TerminalInfoInteger(int key){return limit;}
 int ArraySize(double[] data){return data.Length;}
 void clear(){''' + method(chart,'clear') + r'''}
 bool request(int fromRight,int fromLeft,ref double toMin,ref double toMax){''' + method(chart,'request') + r'''}
 void capture(int fromTotal,int fromPrevious,long fromBarTime,double[] fromHigh,double[] fromLow){''' + capture + r'''}
 int failureCount,failedRight,failedCount,failedError,errors,recovered;
 bool failedSync,synced,tester,fail;
 long failedBars,bars=10;
 ulong retryTick;
 const int SERIES_SYNCHRONIZED=1,SERIES_BARS_COUNT=2;
 int fromLogger=0;
 long SeriesInfoInteger(string symbol,int frame,int key){return key==2?bars:(synced?1:0);}
 int GetLastError(){return 4401;}
 void ResetLastError(){}
 void info(string text){recovered++;}
 string StringFormat(string format,params object[] args){return format;}
 string EnumToString(int frame){return frame.ToString();}
 bool shouldWait(MarketContext fromMarketContext,int fromRightVisibleBar,int fromCount,ulong fromNow){''' + wait + r'''}
 void resume(){''' + method(retry,'resume') + r'''}
 void recordSuccess(int fromLogger,int fromCopiedCount){''' + recovered + r'''}
 bool historyReady(MarketContext fromMarket){''' + method(retry,'historyReady') + r'''}
 void recordFailure(int fromLogger,MarketContext fromMarket,int fromRight,int fromCount,int fromError,ulong fromNow){
 ''' + record + r'''}
 class MarketContext { public string symbolName="USDJPY"; public int timeFrame=1; }
 struct MqlRates { public long time; public double low,high; }
 long rangeBar,leftTime,nextLeftTime,current=300; double innerLow,innerHigh; bool roll; int pairs; int rangeCount,rangeRight,full,single;
 ulong rangeTick,now; double closedLow,closedHigh,latest=120;
 ulong GetTickCount64(){return now;}
 void error(string text){errors++;}
 bool MathIsValidNumber(double value){return !double.IsNaN(value);}
 int copyRates(string symbol,int frame,int start,int count,MqlRates[] rates){
  if(count==1)single++;else if(count==2)pairs++;else full++;
  if(fail)return -1;
  for(int i=0;i<count;i++){
   bool last=i==count-1;
   rates[i]=new MqlRates{time=current-(start+count-1-i)*60,low=last?95:90,high=last?latest:110};
   if(roll && count==3 && i==0){rates[i].low=70;rates[i].high=150;}
   if(roll && count==2 && i==0){rates[i].low=85;rates[i].high=125;}
  }
  return count;
 }
 bool validRate(MqlRates fromRate){''' + method(src, 'validRate') + r'''}
 bool hasFreshRange(){''' + method(src, 'hasFreshRange') + r'''}
 void invalidateRates(){''' + method(src, 'invalidateRates').replace('this.retry.', 'this.') + r'''}
 ''' + body + r'''
 void Check(int expected,double high,int shift=0){
  double lo=0,hi=0;
  if(!range(new MarketContext(),shift,shift+2,ref lo,ref hi)||lo!=90||hi!=high||full!=expected)
   throw new Exception("range "+full+" "+hi);
 }
 public string Run(){
  if(hasFreshRange())throw new Exception("empty cache must not permit fit reuse");
  Check(1,120);latest=105;Check(1,110);latest=122;Check(1,122);
  if(single!=2 || leftTime!=180)throw new Exception("reuse");
  current+=120;Check(2,122);invalidateRates();Check(3,122);
  now=60000;Check(4,122);Check(5,122,1);
  latest=125;Check(5,125,1);
  if(single!=4 || leftTime!=current-180)throw new Exception("historical right edge rechecked");
  latest=122;Check(6,122);
  fail=true;double low=0,high=0;var market=new MarketContext();
  foreach(ulong tick in new ulong[]{60000,60999,61000,65999,66000,95999}){
   now=tick;if(range(market,0,2,ref low,ref high))throw new Exception("failure");
  }
  if(full!=9||errors!=1||retryTick!=96000)throw new Exception("backoff");
  synced=true;range(market,0,2,ref low,ref high);
  range(market,1,3,ref low,ref high);
  if(full!=11||errors!=3)throw new Exception("sync or scroll");
  invalidateRates();fail=false;Check(12,122);
  if(recovered!=1||failureCount!=0)throw new Exception("manual recovery");
  tester=true;fail=true;
  for(int i=0;i<3;i++)range(market,0,2,ref low,ref high);
  if(full!=15)throw new Exception("tester");
  tester=false;fail=false;invalidateRates();
  Check(16,122,49997);
  low=10;high=20;
  for(int i=0;i<60;i++){
   if(range(market,117408,117799,ref low,ref high))throw new Exception("unavailable");
  }
  if(full!=16||low!=10||high!=20||leftTime!=0)throw new Exception("old range requested via CopyRates");
  double[] highs=new double[200605],lows=new double[200605];
  highSeriesFlag=true;lowSeriesFlag=false;
  for(int i=117408;i<=117799;i++){highs[i]=106;lows[200604-i]=95;}
  highs[117408]=120;lows[200604-117799]=88;
  highs[117407]=200;lows[200604-117800]=2;
  capture(200605,0,300,highs,lows);
  if(!range(market,117408,117799,ref low,ref high)||low!=88||high!=120)throw new Exception("visible extremes");
  highs[117408]=EMPTY_VALUE;capture(200605,200605,300,highs,lows);
  if(!range(market,117408,117799,ref low,ref high)||high!=120)throw new Exception("closed bar reuse");
  capture(200605,0,300,highs,lows);
  if(range(market,117408,117799,ref low,ref high)||high!=120)throw new Exception("missing data");
  highs[117408]=130;capture(200605,200605,360,highs,lows);
  if(!range(market,117408,117799,ref low,ref high)||high!=130)throw new Exception("recovered");
  if(range(market,117409,117800,ref low,ref high))throw new Exception("stale range");
  capture(50000,0,360,new double[50000],new double[50000]);
  if(range(market,117409,117800,ref low,ref high)||low!=88||high!=130)throw new Exception("short history");
  if(range(market,49998,50000,ref low,ref high))throw new Exception("straddles limit");
  lowSeriesFlag=true;highSeriesFlag=false;
  for(int i=49998;i<=50000;i++){highs[200604-i]=134;lows[i]=99;}
  capture(200605,0,360,highs,lows);
  if(!range(market,49998,50000,ref low,ref high)||low!=99||high!=134)throw new Exception("reverse indices");
  Check(17,122);
  if(leftShift!=-1||ready)throw new Exception("latest view");
  tester=true;Check(18,122,50000);
  tester=false;invalidateRates();roll=true;
  if(!range(market,0,2,ref low,ref high)||low!=70||high!=150||full!=19)throw new Exception("old extremes");
  current+=60;now+=100;
  if(!range(market,0,2,ref low,ref high)||low!=85||high!=125||full!=19||leftTime!=current-120)
   throw new Exception("drop oldest, refresh closed bar");
  latest=140;
  if(!range(market,0,2,ref low,ref high)||low!=85||high!=140||full!=19)throw new Exception("live price");
  current+=60;roll=false;Check(20,140);
  if(pairs!=2)throw new Exception("one roll per complete capture plus skipped bar probe");
  now+=60000;current+=60;Check(21,140);
  ulong captured=rangeTick;
  now=captured+59999;if(!hasFreshRange())throw new Exception("fresh before original full-range deadline");
  now=captured+60000;if(hasFreshRange())throw new Exception("full-range deadline is inclusive");
  now=captured-1;if(hasFreshRange())throw new Exception("clock rollback invalidates reuse");
  invalidateRates();if(hasFreshRange())throw new Exception("history invalidation removes fit reuse");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))
    def test_reuse_requires_same_extremes_layout_view_and_scale(self):
        src = (ROOT / 'Include/Mstng/Draw/Chart/DrawElliotVerticalFit.mqh').read_text(encoding='utf-8-sig')
        result = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitCalculationResult.mqh').read_text(encoding='utf-8-sig')
        names = re.search(r"enum ENUM_ELLIOT_FIT_RESULT \{([^}]+)", result)[1].split(",")
        result_type = "\n".join(f"const int {name.strip()}={i};" for i, name in enumerate(names))
        result_type += "\nclass ElliotFitCalculationResult {\n"
        result_type += re.sub(r"^    (int|double|ENUM_ELLIOT_FIT_RESULT) ", r"    public \1 ",
                              result.split('struct ElliotFitCalculationResult {')[1].split('};')[0], flags=re.M)
        result_type = result_type.replace('ENUM_ELLIOT_FIT_RESULT', 'int') + '}'
        update = method(src, 'update').replace('result.visibleBars,\n            result.chartHeight, this.scale, fromReusePrice);',
                                               'result.visibleBars, result.chartHeight, this, fromReusePrice);')
        update = update.replace('result.firstVisibleBar, result.visibleBars, result.chartHeight',
                                               'ref result.firstVisibleBar, ref result.visibleBars, ref result.chartHeight', 1)
        update = update.replace("result = {};", "result = new ElliotFitCalculationResult();")
        update = update.replace("DrawSyncScope syncScope(syncFit);", "")
        update = update.replace('this.rateCache.hasFreshRange()', 'this.hasFreshRange()')
        update = update.replace('this.scale.isFixedMode()', 'this.isFixedMode()')
        update = update.replace("this.scale.applyFixedRange(this.logger, ", "this.applyFixedRange(")
        calculator = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitRangeCalculator.mqh').read_text(encoding='utf-8-sig')
        padding = method(calculator, 'addPadding')
        calculate = method(src, 'calculateFixedRange').replace('this.rangeCalculator.', 'this.').replace('this.rateCache.', 'this.')
        calculate = calculate.replace("result.chartHeight, result.fixedMin, result.fixedMax", "result.chartHeight, ref result.fixedMin, ref result.fixedMax")
        calculate = re.sub(r'(?m)^( +)(priceMin|priceMax)(,?)$', r'\1ref \2\3', calculate)
        timing = r"(?:ulong )?started = GetMicrosecondCount\(\);|DrawWorkload::recordStatus\([^;]+;"
        update = re.sub(timing, "", update)
        calculate = re.sub(timing, "", calculate)
        view = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitViewState.mqh').read_text(encoding='utf-8-sig')
        view = view[view.index('class ElliotFitViewState'):view.rindex('};') + 1]
        view = re.sub(timing, "", view).replace("DrawWorkload::recordCheck(fitPriceSkip);", "")
        view = re.sub(r'this.readPrice\((CHART_\w+), [^)]*\)', r'DrawChartViewCache::getDouble(0, \1, 0)', view)
        view = re.sub(r'double readPrice\([^}]+}', '', view)
        view = view.replace('public:', '').replace('private:', '').replace('const ', '').replace(') const', ')')
        view = re.sub(r'^    (?=(?:bool|void) )', '    public ', view, flags=re.M)
        view = view.replace('int &to', 'ref int to').replace('ElliotFitScaleController &fromScale', 'Fixture fromScale')
        view = view.replace('this.readGeometry(toFirstVisibleBar, toVisibleBars, toChartHeight)',
                            'this.readGeometry(ref toFirstVisibleBar, ref toVisibleBars, ref toChartHeight)')
        view = view.replace('MathAbs(', 'Math.Abs(').replace('SymbolInfoDouble(fromSymbol, SYMBOL_POINT)', '0.01')
        update = update.replace('fromElliotAll.marketContext.symbolName', '"USDJPY"')
        calculate = calculate.replace('this.scale)', 'this)').replace(
            'this.viewState.readGeometry(result.firstVisibleBar, result.visibleBars, result.chartHeight)',
            'this.viewState.readGeometry(ref result.firstVisibleBar, ref result.visibleBars, ref result.chartHeight)')
        scale = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitScaleController.mqh').read_text(encoding='utf-8-sig')
        mode = method(scale, 'isFixedMode').replace(', mode)', ', out mode)')
        rates = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitRateCache.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Fixture {
 const int CHART_FIRST_VISIBLE_BAR=0,CHART_VISIBLE_BARS=1,CHART_HEIGHT_IN_PIXELS=2,
     CHART_SCALEFIX=3,CHART_SCALEFIX_11=4,CHART_SCALE_PT_PER_BAR=5;
 const int CHART_PRICE_MIN=6,CHART_PRICE_MAX=7,CHART_FIXED_MIN=8,CHART_FIXED_MAX=9;
 ''' + view + r'''
 ElliotFitViewState viewState=new ElliotFitViewState();
 int chartId=0,layout=2,sets,rateReads,waveScans,fullRateLoads;
 ulong now=1000,rangeTick;long rangeBar;
 ulong GetTickCount64(){return now;}
 bool hasFreshRange(){''' + method(rates, 'hasFreshRange') + r'''}
 double high=110,low=100,wave=109;
 bool isEnabledValue=true,useLabelClamp=false,fail,previousFail,unchangedView;
 class ElliotAll {public int marketContext=0;}
 class Metrics {public int fontPixelHeight=12,elliotFontSize=10,elliotPixelDistance=2;}
 Metrics drawProperties=new Metrics();
 static bool MathIsValidNumber(double value){return !Double.IsNaN(value);}
 class DrawChartViewCache {
  public static long[] values={99,100,800,1,0,0};
  public static double priceMin,priceMax,fixedMin,fixedMax;
  public static int reads;
  public static double getDouble(int id,int prop,int win){reads++;if(prop==CHART_FIXED_MIN)return fixedMin;if(prop==CHART_FIXED_MAX)return fixedMax;return prop==CHART_PRICE_MIN?priceMin:priceMax;}
  public static int geometryReads;
  public static long getInteger(int id,int prop,int win){geometryReads++;return values[prop];}
  public static bool getInteger(int id,int prop,int win,out long mode){mode=values[prop];return true;}
 }
 int logger=0,higherTimeFrameDisplayCount=3;
 long getLeftTime(){return 0;}
 bool addPadding(double priceMin,double priceMax,int layoutHigherTimeFrameDisplayCount,
  int fromChartHeight,ref double toFixedMin,ref double toFixedMax){''' + padding + r'''}
 int getLayoutHigherTimeFrameDisplayCount(ElliotAll data,int configured){return layout;}
 bool getVisibleRateRange(int log,int market,int right,int first,ref double min,ref double max){
  rateReads++;if(!hasFreshRange()){fullRateLoads++;rangeTick=now;rangeBar=1;}
  min=low;max=high;return true;
 }
 void addVisibleElliotRange(ElliotAll data,int right,int first,ref double min,ref double max,int count,long left){waveScans++;max=Math.Max(max,wave);}
 bool applyFixedRange(double min,double max,bool allowDiff){if(previousFail && allowDiff)throw new Exception("failed write must retry all");previousFail=fail;sets++;DrawChartViewCache.fixedMin=DrawChartViewCache.priceMin=min;DrawChartViewCache.fixedMax=DrawChartViewCache.priceMax=max;return !fail;}
 bool update(ElliotAll fromElliotAll,bool fromForce,bool fromReused=false,bool fromReusePrice=false){''' + update + r'''}
 ''' + result_type + r'''
 void calculateFixedRange(ElliotAll fromElliotAll,ElliotFitCalculationResult result,
  bool fromChartViewReady,bool fromCanReuse){''' + calculate + r'''}
 bool isFixedMode(){''' + mode + r'''}
 public string Run(){
  var data=new ElliotAll();
  if(!update(data,true)||DrawChartViewCache.reads!=0||update(data,true)||sets!=1)throw new Exception("unchanged fit");
  if(!unchangedView)throw new Exception("analysis verified the fixed view");
  int priceReads=DrawChartViewCache.reads,geometry=DrawChartViewCache.geometryReads;
  if(update(data,false,true,true)||DrawChartViewCache.reads!=priceReads)throw new Exception("verified view avoids both price reads");
  if(DrawChartViewCache.geometryReads!=geometry)throw new Exception("shared analysis skips geometry");
  int scansBefore=waveScans;
  if(update(data,true,false,true)||DrawChartViewCache.reads!=priceReads||waveScans!=scansBefore+1)
    throw new Exception("shared price retains fresh wave scan");
  if(DrawChartViewCache.geometryReads!=geometry)throw new Exception("fresh analysis uses verified geometry");
  if(update(data,false,true)||DrawChartViewCache.reads!=priceReads+2)throw new Exception("backup reads both chart bounds");
  int reads=rateReads,scans=waveScans;
  if(update(data,false,true)||rateReads!=reads||waveScans!=scans)throw new Exception("reused analysis skips rate and wave ranges");
  now=21000;if(update(data,true,true)||fullRateLoads!=1||rangeTick!=1000)throw new Exception("forced check must not extend full-range lifetime");
  reads=rateReads;scans=waveScans;now=60999;
  if(update(data,false,true)||rateReads!=reads||waveScans!=scans)throw new Exception("skip just before full-range expiry");
  now=61000;
  if(update(data,false,true,true)||rateReads!=reads+1||waveScans!=scans+1||fullRateLoads!=2)throw new Exception("original full-range deadline refreshes FIT");
  now=60999;
  if(update(data,false,true)||fullRateLoads!=3)throw new Exception("rollback refreshes FIT range");
  rangeBar=0;
  if(update(data,false,true)||fullRateLoads!=4)throw new Exception("invalidated history refreshes FIT range");
  DrawChartViewCache.values[0]++;
  if(!update(data,false)||unchangedView||sets!=1||update(data,false)||!unchangedView)throw new Exception("horizontal only");
  DrawChartViewCache.values[0]++;DrawChartViewCache.priceMin+=0.02;
  if(!update(data,false)||sets!=2)throw new Exception("horizontal with manual scale");
  DrawChartViewCache.values[0]++;DrawChartViewCache.values[2]++;
  if(!update(data,false)||sets!=3)throw new Exception("horizontal with resize");
  high=111;if(!update(data,true))throw new Exception("new high");
  wave=113;if(!update(data,true,false,true))throw new Exception("new upper wave");
  layout=3;if(!update(data,true))throw new Exception("padding");
  DrawChartViewCache.priceMin+=0.005;if(update(data,false))throw new Exception("point tolerance");
  DrawChartViewCache.priceMin+=0.01;
  if(update(data,false))throw new Exception("delayed rendering must not reapply the same fixed range");
  int delayedReads=DrawChartViewCache.reads;
  if(update(data,true)||DrawChartViewCache.reads!=delayedReads+2)throw new Exception("verify only the fixed pair on repeated delay");
  DrawChartViewCache.fixedMin+=0.01;if(!update(data,false))throw new Exception("manual view");
  reads=rateReads;scans=waveScans;DrawChartViewCache.values[3]=0;
  if(!update(data,false,true,true)||rateReads!=reads+1||waveScans!=scans+1)throw new Exception("same-price unlocked mode cannot reuse FIT");
  DrawChartViewCache.values[3]=1;low=90;fail=true;if(update(data,true)||unchangedView)throw new Exception("failed");
  fail=false;if(!update(data,true)||update(data,true))throw new Exception("retry");
  return "PASS";
 }
}'''
        fixture = fixture.replace('::', '.').replace('MathCeil(', 'Math.Ceiling(').replace('NULL','null')
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_differential_range_and_full_fallback(self):
        src = (ROOT / 'Include/Mstng/Draw/Chart/ElliotFitScaleController.mqh').read_text(encoding='utf-8-sig')
        src = src.replace('DrawSyncTiming::command', '')
        apply = method(src, 'applyFixedRange').replace('::', '.').replace('__FUNCTION__', '"apply"')
        restore = method(src, 'restore').replace('::', '.').replace('__FUNCTION__', '"restore"')
        restore = restore.replace("this.applyFixedRange(fromLogger, ", "this.applyFixedRange(")
        apply = apply.replace(', currentMin)', ', out currentMin)').replace(', currentMax)', ', out currentMax)')
        fixture = r'''
using System;
public class Fixture {
 const int CHART_PRICE_MIN=0,CHART_PRICE_MAX=1,CHART_FIXED_MIN=2,CHART_FIXED_MAX=3,
   CHART_SCALEFIX_11=4,CHART_SCALE_PT_PER_BAR=5,CHART_SCALEFIX=6;
 int chartId=0;bool locked=true;string writes="";int fail=-1;
 class Log {public void error(string name,string text){}}
 Log fromLogger=new Log();
 bool isOriginalScaleSaved=true,originalScaleFix=true,originalScaleFix11=true,originalScalePointsPerBar=true;
 double originalFixedMin=95,originalFixedMax=125,originalPointsPerBar=1;
 const int CHART_POINTS_PER_BAR=7;
 bool restore(){''' + restore + r'''}
 class DrawChartViewCache {
  public static bool ready=true;public static int invalidations;
  public static bool getDouble(int id,int prop,int win,out double value){value=prop==0?100:120;return ready;}
  public static void invalidate(){invalidations++;}
  public static void invalidatePriceRange(){invalidations++;}
 }
 bool isFixedMode(){return locked;}
 bool MathIsValidNumber(double value){return !Double.IsNaN(value);}
 bool ChartSetInteger(int id,int prop,bool value){writes+=prop;return prop!=fail;}
 bool ChartSetDouble(int id,int prop,double value){writes+=prop;return prop!=fail;}
 bool applyFixedRange(double fromFixedMin,double fromFixedMax,bool fromAllowDiff=false){''' + apply + r'''}
 void Verify(double min,double max,bool diff,string expected){
  writes="";DrawChartViewCache.invalidations=0;
  if(applyFixedRange(min,max,diff)!=(fail<0)||writes!=expected||
    DrawChartViewCache.invalidations!=(expected==""?0:1))throw new Exception("writes "+writes+" expected "+expected);
 }
 public string Run(){
  Verify(100,120,true,"");Verify(99,120,true,"2");Verify(100,121,true,"3");
  Verify(80,90,true,"23");Verify(101,122,true,"32");Verify(100,120,false,"45632");
  locked=false;Verify(100,120,true,"45632");locked=true;
  DrawChartViewCache.ready=false;Verify(100,120,true,"45632");DrawChartViewCache.ready=true;
  fail=3;Verify(99,122,true,"3");fail=5;Verify(99,122,false,"45");
  writes="";if(restore()||!isOriginalScaleSaved)throw new Exception("retain settings on failure");
  fail=-1;writes="";if(!restore()||isOriginalScaleSaved||writes!="64545632457")throw new Exception("restore order "+writes);
  writes="";if(!restore()||writes!="")throw new Exception("restore once");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_button_sync_initial_retry_and_restoration(self):
        chart = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Api {
 public static ulong now;
 public static ulong GetTickCount64(){return now;}
 public class DrawChartViewCache {public static long revision;public static long getViewRevision(){return revision;}}
 public static bool tester,visual,button,missing,failRead;
 public const int MQL_VISUAL_MODE=1,OBJPROP_STATE=2;
 public const int fitIdleChecked=1,fitIdleSkipped=2,fitIdleChanged=3,fitViewReuse=4,fitSharedChecks=5;
 public static class DrawChartActivity {public static bool skip;public static bool deferIdleFit(){return skip;}public static bool behind(){return false;}public static bool minimized(){return false;}}
 public class DrawWorkload {public static void recordStatus(int part,int peak,ulong elapsed){} public static int[] checks=new int[6];public static void recordCheck(int index){checks[index]++;}}
 public const string __FUNCTION__="fit";
 public static int ObjectFind(int chart,string name){if(missing)return -1;return 0;}
 public static bool ObjectGetInteger(int chart,string name,int prop,int index,ref long value){
  if(failRead)return false;value=Convert.ToInt64(button);return true;
 }
 public static bool MQLInfoInteger(int field){return visual;}
 public static void ResetLastError(){}
 public static int GetLastError(){return 1;}
 public static string StringFormat(string format,params object[] args){return format;}
 public static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
}
public class Util:Api {public static bool isStrategyTester(){return tester;}}
public class ElliotFitChartRange {
 public static bool pending;
 public static bool isPending(){return pending;}
 public static void clear(){pending=false;}
}
public class Ohlc {public double high=2,low=1;}
    public class Current {public long currentOhlcBarTime=1;public Ohlc currentOhlcInfo=new Ohlc();}
    public class ElliotAll {public bool isAnalysisSucceeded;public Current elliotCurrent=new Current();}
public class Logger {
 public int errors;
 public void error(string method,string text){errors++;}
 public void debug(string method,string text){}
 public void info(string method,string text){}
}
public class DrawElliotButtons:Api {
 public string getElliotVerticalFitButtonName(){return "Fit";}
 public void updateElliotVerticalFitButton(bool value){button=value;}
}
public class DrawElliotVerticalFit:Api {
 public static DrawElliotVerticalFit latest;
 public void invalidateRates(){stable=false;}
 public bool enabled,clamp,failEnable,failRestore,failUpdate,changed,stable,lastReused;
 public bool hasUnchangedView(){return enabled && stable;}
 public int count,forced,views,attempts,restores,releases;
 public DrawElliotVerticalFit(bool mode,int frames){latest=this;clamp=mode;count=frames;}
 public bool isEnabled(){return enabled;}
 public bool enable(ElliotAll data){attempts++;if(failEnable)return false;enabled=true;return true;}
 public bool restore(){restores++;if(failRestore)return false;enabled=false;return true;}
 public void release(){releases++;}
 public bool reusePrice;public bool update(ElliotAll data,bool force,bool reused=false,bool shared=false){reusePrice=shared;
  lastReused=reused;if(force){forced++;}else{views++;}
  if(failUpdate){stable=false;return false;}if(changed)stable=false;
  return enabled && changed;
 }
}
''' + draw_sync_policy_fixture() + fit_fixture() + r'''
public class Chart:Api {
 Chart waveSelection {get{return this;}}
 ElliotAll resolve(ElliotAll live){return live;}
 const int statusFitUs=1,statusFitMaxUs=2,statusRedrawUs=3,statusRedrawMaxUs=4;
 ulong GetMicrosecondCount(){return 1;}
 const int waveSourceChart=1;
 class Drawing {public bool resumeDrawing(ElliotAll data,int source){return false;}}
 Drawing draw=new Drawing();
 ElliotVerticalFitController verticalFit=new ElliotVerticalFitController();
 Logger logger=new Logger();DrawElliotButtons buttons=new DrawElliotButtons();
 int redraws;void redraw(ElliotAll data,int source=waveSourceChart){redraws++;}
'''
        for name in ('updateIdle', 'syncVerticalFitButtonState'):
            fixture += 'bool ' + name + '(ElliotAll fromElliotAll){' + method(chart, name).replace('::','.').replace('WaveDrawSource source', 'int source') + '}\n'
        fixture += r'''
 public string Run(){
  var data=new ElliotAll();
  Check(!updateIdle(data) && !syncVerticalFitButtonState(data),"before initialization");
  Check(verticalFit.initialize(3),"initialize");
  var fit=DrawElliotVerticalFit.latest;
  Check(!fit.clamp && fit.count==3 && !verticalFit.isEnabled(),"chart options");
  verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(fit.forced==1 && fit.attempts==0,"incomplete analysis");
  data.isAnalysisSucceeded=true;fit.failEnable=true;
  verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(fit.attempts==1 && !button && !verticalFit.updateView(data) && fit.attempts==1,"view does not retry initial fit");
  fit.failEnable=false;
  DrawChartActivity.skip=true;
  Check(!updateIdle(data) && fit.attempts==1,"background waits for foreground");
  DrawChartActivity.skip=false;
  Check(updateIdle(data) && fit.attempts==2 && button && redraws==1 && fit.views==1,"retry once on idle");
  Check(!updateIdle(data) && !syncVerticalFitButtonState(data) && redraws==1,"unchanged view and button");
  now=4999;Check(!updateIdle(data) && fit.views==2,"stable idle skips view reads");
  now=5000;Check(!updateIdle(data) && fit.views==3,"periodic recheck");
  fit.stable=true;now=10000;Check(!updateIdle(data) && fit.views==3,"stable fit skips five seconds");
  now=15000;Check(!updateIdle(data) && fit.views==4,"stable fit backup at ten seconds");
  Check(DrawWorkload.checks[fitIdleChecked]==3 && DrawWorkload.checks[fitIdleSkipped]==2,"fit diagnostics");
  now=24000;verticalFit.updateAfterAnalysis(data,buttons,logger);
  now=25000;Check(!updateIdle(data) && fit.views==4,"analysis already checked the same view");
  now=1;Check(!updateIdle(data) && fit.views==5,"clock rollback");
  verticalFit.invalidateRates();Check(!updateIdle(data) && fit.views==6,"history change");
  fit.stable=false;
  DrawChartViewCache.revision++;
  fit.changed=true;
  Check(updateIdle(data) && redraws==2 && !verticalFit.isLabelClampEnabled(),"view change on live chart");
  button=false;missing=true;
  Check(!syncVerticalFitButtonState(data) && logger.errors==0 && fit.enabled && redraws==2,"missing button");
  missing=false;failRead=true;Check(!syncVerticalFitButtonState(data) && logger.errors==1 && fit.enabled && redraws==2,"read error");
  failRead=false;fit.failRestore=true;
  Check(!syncVerticalFitButtonState(data) && button && redraws==2,"failed restore resets button");
  fit.failRestore=false;button=false;
  Check(syncVerticalFitButtonState(data) && !button && redraws==3,"manual disable");
  verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(!updateIdle(data) && fit.attempts==2 && fit.forced==4 && !button,"manual disable retained");
  fit.failEnable=true;button=true;
  Check(!syncVerticalFitButtonState(data) && !button && redraws==3,"failed enable resets button");
  fit.failEnable=false;button=true;
  Check(syncVerticalFitButtonState(data) && redraws==4,"manual enable");
  button=false;Check(syncVerticalFitButtonState(data),"disable before waiting");
  int previousErrors=logger.errors;
  button=true;fit.failEnable=true;ElliotFitChartRange.pending=true;
  Check(!syncVerticalFitButtonState(data) && !button && logger.errors==previousErrors,"wait without error");
  fit.failEnable=false;ElliotFitChartRange.pending=false;
  Check(updateIdle(data) && button && fit.enabled,"deferred manual enable");
  tester=true;visual=true;verticalFit.initialize(2);
  Check(fit.restores==4 && fit.releases==1 && !fit.enabled,"reinitialization restores scale");
  fit=DrawElliotVerticalFit.latest;
  Check(fit.clamp && !verticalFit.isLabelClampEnabled(),"visual tester starts disabled");
  Check(updateIdle(data) && verticalFit.isLabelClampEnabled(),"visual label clamp");
  verticalFit.destroy();verticalFit.destroy();verticalFit.Dispose();
  Check(fit.restores==1 && fit.releases==1 && !verticalFit.isEnabled(),"idempotent cleanup");
  tester=visual=false;CheckReusedFit(data);
  return "PASS";
 }
 void CheckReusedFit(ElliotAll data){
  verticalFit.initialize(2);var fit=DrawElliotVerticalFit.latest;fit.failEnable=true;
  verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==1 && fit.attempts==1 && !fit.enabled,"reuse still retries initial FIT");
  fit.failEnable=false;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==2 && fit.attempts==2 && fit.enabled,"initial FIT recovery");
  fit.stable=true;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==3,"successful apply needs one unchanged verification");
  for(int i=0;i<4;i++)verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==3 && fit.views==4 && fit.lastReused && fit.reusePrice,"verified analysis reuse checks only view");
  verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(fit.forced==4 && !fit.lastReused,"new analysis always forces price and wave checks");

  fit.changed=true;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.views==5 && !fit.stable,"reused analysis still processes a changed view");
  fit.changed=false;fit.stable=true;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==5,"changed view must be verified before reuse resumes");
  fit.failUpdate=true;verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(fit.forced==6 && !fit.stable,"failed forced check is not verified");
  fit.failUpdate=false;fit.stable=true;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==7,"failure cannot inherit previous successful verification");
  verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.views==6,"successful verification resumes reuse");

  verticalFit.invalidateRates();fit.stable=true;
  verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==8,"history or correction switch invalidates analysis FIT even after idle view check");
  fit.failUpdate=true;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.views==7,"reused view failure reached the view check");
  fit.failUpdate=false;fit.stable=true;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==9,"failed reused view check must retry full FIT");

  tester=true;
  verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==11,"tester retains forced updates even with reuse flag");
  tester=false;verticalFit.destroy();verticalFit.initialize(2);fit=DrawElliotVerticalFit.latest;
  fit.enabled=fit.stable=true;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.forced==1,"reinitialization clears previous verification");
        now+=200;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
        Check(fit.reusePrice,"stable chart shares the verified price");
        now+=50000;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
        Check(!fit.reusePrice,"backup check cannot be postponed by reuse");
  now+=10000;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(!fit.reusePrice,"second independent check");
  now+=10000;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(fit.reusePrice,"stable analysis shares the verified view for twenty seconds");
  now+=10000;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
  Check(!fit.reusePrice,"stable view still has a deadline");
        data.elliotCurrent.currentOhlcInfo.high++;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
        Check(fit.reusePrice && fit.forced==2,"new high forces extrema but reuses verified axis");
        data.elliotCurrent.currentOhlcInfo.low--;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
        Check(fit.reusePrice && fit.forced==3,"new low rechecks extrema");
        data.elliotCurrent.currentOhlcBarTime++;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
        Check(!fit.reusePrice && fit.forced==4,"new bar rechecks axis");
        DrawChartViewCache.revision++;verticalFit.updateAfterAnalysis(data,buttons,logger,true);
        Check(!fit.reusePrice,"view invalidation");
  verticalFit.destroy();
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Chart).Run()'))

    def test_chart_routes_fit_before_wave_drawing_and_button_cleanup(self):
        source = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        redraw = method(source, 'redraw')
        self.assertLess(redraw.index('this.verticalFit.updateAfterAnalysis('), redraw.index('waveDrawFit'))
        self.assertLess(redraw.index('waveDrawFit'), redraw.index('this.displaySettings.buildDrawOptions(options, this.panelDisplay,'))
        self.assertLess(redraw.index('this.verticalFit.isLabelClampEnabled()'), redraw.index('this.draw.drawAll('))
        settings = (DIRECTORY / 'Chart/ElliotChartDisplaySettings.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('fromOptions.clampVertical = fromClampVertical;', method(settings, 'buildDrawOptions'))
        self.assertIn('this.verticalFit.updateView(this.waveSelection.resolve(fromElliotAll))', method(source, 'onChartChange'))
        self.assertIn('this.syncVerticalFitButtonState(fromElliotAll)', method(source, 'onObjectClick'))
        destroy = method(source, 'destroy')
        self.assertLess(destroy.index('this.verticalFit.destroy()'), destroy.index('this.buttons.clear()'))


if __name__ == '__main__':
    unittest.main()
