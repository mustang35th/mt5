"""Execute production update paths with recorded side effects and failure injection."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import chart_event_fixture, draw_scope_source, saved_display_fixture, scoped_class_fixture, strength_batch_scope, syntax
from Common.elliot_controller_fixture import delegate, new_bar_methods
from Common.test_m5_observation_history_reader import entry_ranks_fixture, layer_order_fixture, ROOT, m5_bar_time_fixture, method, run_csharp


def strength_batch_fixture():
    source = draw_scope_source()
    source = source.replace("CurrencyStrengthPairRankController *", "Strength ").replace("ElliotChartController *", "Chart ")
    return scoped_class_fixture(source, "ZigZagElliotStrengthBatch").replace(": MqlApi,", ": Api,")


def slow_operation_methods(source):
    return ('ulong startSlowOperation(){' + syntax(method(source, 'startSlowOperation')) + '}'
            + 'void completeSlowOperation(int fromStage,ulong fromStarted){'
            + syntax(method(source, 'completeSlowOperation')) + '}')


def update_methods():
    controller = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotController.mqh').read_text(encoding='utf-8-sig')
    source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotAnalysisExecutor.mqh').read_text(encoding='utf-8-sig')
    status = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotUpdateResult.mqh').read_text(encoding='utf-8-sig')
    enum = re.search(r'enum ElliotUpdateResult\s*\{([^}]+)\}', status)
    methods = entry_ranks_fixture(direction=False, target=True) + m5_bar_time_fixture() + '\nclass ElliotUpdateStatus {\n'
    for name in ('isSuccess', 'isAnalysisPending', 'shouldMarkProcessed', 'shouldRetryM1'):
        methods += 'public static bool ' + name + '(ElliotUpdateResult fromResult){' + method(status, name) + '}\n'
    methods += 'public static string getText(ElliotUpdateResult fromResult){' + method(status, 'getText') + '}}\n'
    wait = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Strength/CurrencyStrengthWaitState.mqh').read_text(encoding='utf-8-sig')
    methods += 'class CurrencyStrengthWaitState {public static long getM5BarTime(long fromTime){' + syntax(method(wait, 'getM5BarTime')) + '}}\n'
    decision = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotBarDecision.mqh').read_text(encoding='utf-8-sig')
    mapped = decision.replace('ElliotUpdateResult resolve', 'int resolve')
    methods += 'class ElliotBarDecision : Api {\n'
    methods += 'public static long m1Deadline(long fromBar){' + syntax(method(decision, 'm1Deadline')) + '}\n'
    methods += 'public static long serverNow(){' + syntax(method(decision, 'serverNow')) + '}\n'
    inputs = 'long fromStartBarTime,long fromCurrentBarTime,CurrencyStrengthExecutionInfo fromExecutionInfo,'
    wait_inputs = 'Requirements fromRequirements,WaitState fromWaitState'
    for name, args in (
        ('resolve', 'bool fromProcessed,' + inputs + wait_inputs + ',bool fromLiveM1,bool fromRequireRanks,ref long fromM1DecisionTime,bool fromLiveM5'),
        ('resolveLiveM5', inputs + 'bool fromRequireRanks,long fromNow'),
        ('resolveLiveM1', inputs + 'bool fromRequireRanks,long fromNow'),
        ('resolveWindow', 'int fromFrame,long fromStartBarTime,long fromCurrentBarTime,long fromNow'),
        ('resolveGapWait', inputs + wait_inputs),
    ):
        body = syntax(method(mapped, name)).replace('ENUM_CURRENCY_STRENGTH_WAIT_RESULT', 'int')
        methods += 'public static ElliotUpdateResult ' + name + '(' + args + '){' + body + '}\n'
    methods += '}\n'
    bar_state = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotAnalysisBarState.mqh').read_text(encoding='utf-8-sig')
    prepare = syntax(method(bar_state, 'prepareStrength'))
    resolve = syntax(method(bar_state.replace('ElliotUpdateResult resolveBar', 'int resolveBar'), 'resolveBar'))
    resolve = resolve.replace('fromRequireRanks, decisionTime,', 'fromRequireRanks, ref decisionTime,')
    methods += r'''
 class ElliotAnalysisBarState {
  public ElliotBarProcessingState bars=new ElliotBarProcessingState();
  public DecisionTrace diagnostics=new DecisionTrace();
  public Requirements gapRequirements=new Requirements();
  public WaitState strengthWait=new WaitState();
  public void reset(){''' + syntax(method(bar_state, 'reset')) + r'''}
  public void prepareStrength(ElliotAnalysisUpdate fromUpdate){''' + prepare + r'''}
  public ElliotUpdateResult resolveBar(ElliotAnalysisUpdate fromUpdate,bool fromRequireRanks){''' + resolve + r'''}
 }
'''
    methods += slow_operation_methods(source)
    bar_methods = new_bar_methods(source)
    bar_methods['execute'] = method(controller, 'execute')
    bar_methods['drawAnalyzedWaves'] = delegate(method(source, 'drawAnalyzedWaves'),
                                                'ElliotAnalysisDrawController', 'drawAnalyzedWaves')
    bar_methods['releaseChartCorrection'] = delegate(method(source, 'releaseChartCorrection'),
                                                      'ElliotAnalysisDrawController', 'releaseCorrection')
    decision_draw = method(source, 'drawDecisionWaves')
    bind = delegate(decision_draw, 'ElliotAnalysisDrawController', 'applyDecisionCorrection')
    methods += ('void applyDecisionCorrection(ElliotAnalysisUpdate fromUpdate){'
                + syntax(bind).replace('ElliotAll *', 'ElliotAll ') + '}\n')
    bar_methods['drawDecisionWaves'] = re.sub(
        r'ElliotAnalysisDrawController::applyDecisionCorrection\([^;]+\);', 'applyDecisionCorrection(fromUpdate);', decision_draw)
    finish = method(source, 'finishAnalysisUpdate')
    result = delegate(finish, 'ElliotAnalysisCompletion', 'finishBar')
    methods += ('bool finishBar(ElliotAnalysisUpdate fromUpdate,ElliotUpdateResult fromResult,'
                'ZigZagElliotStrengthBatch fromStrengthBatch){' + syntax(result) + '}\n')
    bar_methods['finishAnalysisUpdate'] = re.sub(
        r'ElliotAnalysisCompletion::finishBar\([^;]+\);', 'finishBar(fromUpdate, fromResult, fromStrengthBatch);', finish)
    failure = method(source, 'handleAnalysisFailure')
    invalidate = delegate(failure, 'ElliotAnalysisCompletion', 'handleAnalysisFailure')
    bar_methods['handleAnalysisFailure'] = re.sub(
        r'ElliotAnalysisCompletion::handleAnalysisFailure\([^;]+\);', lambda _: invalidate, failure)
    record = method(source, 'recordUpdateProcessingTime')
    timing = delegate(record, 'ElliotUpdateDiagnostics', 'recordUpdateProcessingTime')
    methods += 'string measure(ElliotAnalysisUpdate fromUpdate,ElliotUpdateResult fromResult){' + syntax(timing) + '}\n'
    record = re.sub(r'ElliotUpdateDiagnostics::recordUpdateProcessingTime\([^;]+\)', 'measure(fromUpdate, fromResult)', record)
    methods += 'void recordUpdateProcessingTime(ElliotAnalysisUpdate fromUpdate,ElliotUpdateResult fromResult){' + syntax(record) + '}\n'
    update = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotAnalysisUpdate.mqh').read_text(encoding='utf-8-sig')
    outcomes = re.search(r'enum ElliotAnalysisOutcome\s*\{([^}]+)\}', update)[1].split(',')
    methods += ''.join(f'const int {name.strip()}={i};' for i, name in enumerate(outcomes))
    fields = re.findall(r'^    (\w+ \w+;)', update.replace('ElliotAnalysisOutcome ', 'int '), re.M)
    methods += 'class ElliotAnalysisUpdate {' + ''.join('public ' + field.replace('datetime ', 'long ').replace('ElliotAnalysisSource ', 'int ') for field in fields) + '}\n'
    for name, signature in (
        ('execute', 'bool execute(int fromSource,bool fromAnalysisDataReady=false)'),
        ('executeAnalysis', 'bool executeAnalysis(int fromSource,bool fromAnalysisDataReady,string fromMethod)'),
        ('beginAnalysisUpdate', 'bool beginAnalysisUpdate(ElliotAnalysisUpdate fromUpdate,string fromMethod)'),
        ('updateCurrencyStrengthForAnalysis', 'void updateCurrencyStrengthForAnalysis()'),
        ('prepareAnalysisUpdate', 'bool prepareAnalysisUpdate(bool fromAnalysisDataReady,ElliotAnalysisUpdate fromUpdate)'),
        ('analyzeAndDrawUpdate', 'void analyzeAndDrawUpdate(ElliotAnalysisUpdate fromUpdate)'),
        ('runWaveAnalysis', 'bool runWaveAnalysis(CurrencyStrengthExecutionInfo fromExecutionInfo)'),
        ('drawAnalyzedWaves', 'void drawAnalyzedWaves(ElliotAll fromElliotAll,bool fromReused,bool fromDeferDraw)'),
        ('isLiveM1', 'bool isLiveM1()'),
        ('recordWaveDuration', 'void recordWaveDuration(int fromSource,ulong fromStarted)'),
        ('flushFallbackDraw', 'void flushFallbackDraw(bool fromTimer,long fromBar)'),
        ('queueTimerWaves', 'bool queueTimerWaves(ElliotAnalysisUpdate fromUpdate,long fromBar,RegularWaveRequest fromRequest)'),
        ('drawDecisionWaves', 'void drawDecisionWaves(ElliotAnalysisUpdate fromUpdate,ElliotUpdateResult fromResult)'),
        ('expireChartCorrection', 'bool expireChartCorrection(long fromBarTime)'),
        ('releaseChartCorrection', 'bool releaseChartCorrection(bool fromRestore,long fromKeepBarTime=0)'),
        ('processAnalyzedBar', 'ElliotUpdateResult processAnalyzedBar(ElliotAnalysisUpdate fromUpdate)'),
        ('processNewBar', 'ElliotUpdateResult processNewBar(ElliotAll fromElliotAll,string fromMethod,bool fromRetryCorrection)'),
        ('executeNewBarAlert', 'ElliotUpdateResult executeNewBarAlert(ElliotAll fromElliotAll)'),
        ('handleAnalysisFailure', 'void handleAnalysisFailure(ElliotAnalysisUpdate fromUpdate)'),
        ('finishAnalysisUpdate', 'void finishAnalysisUpdate(ElliotAnalysisUpdate fromUpdate,ElliotUpdateResult fromResult)'),
    ):
        mapped = source.replace('ElliotUpdateResult ' + name + '(', 'int ' + name + '(')
        raw = bar_methods[name] if name in bar_methods else method(mapped, name)
        body = syntax(raw).replace('ElliotAll *', 'ElliotAll ').replace('ENUM_CURRENCY_STRENGTH_WAIT_RESULT', 'int')
        if name in ('executeAnalysis', 'flushFallbackDraw'):
            body = strength_batch_scope(body).replace("DrawChartActivity::", "DrawChartActivity.")
        if name in ('handleAnalysisFailure', 'processAnalyzedBar'):
            body = 'capturedOutcome=fromUpdate.outcome;' + body
        if name in ('prepareAnalysisUpdate',
                    'handleAnalysisFailure', 'finishAnalysisUpdate'):
            signature = signature[:-1] + ',ZigZagElliotStrengthBatch fromStrengthBatch)'
        methods += signature + '{' + body + '}\n'
    timing = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Timing/ElliotAnalysisDebugTiming.mqh').read_text(encoding='utf-8-sig')
    methods += 'class ElliotAnalysisDebugTiming : Api {bool enabled;long startTime;'
    for operation in ('begin', 'finish'):
        methods += 'public void ' + operation + '(Logger fromLogger,string fromMethod){' + method(timing, operation) + '}'
    methods += '}'
    state = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotBarProcessingState.mqh').read_text(encoding='utf-8-sig')
    methods += 'class ElliotBarProcessingState {long lastProcessedTime;'
    for name, signature in (
        ('reset', 'void reset()'),
        ('isProcessed', 'bool isProcessed(long fromBarTime)'),
        ('finish', 'void finish(long fromBarTime,ElliotUpdateResult fromResult)'),
        ('getLastProcessedTime', 'long getLastProcessedTime()'),
    ):
        methods += 'public ' + signature + '{' + syntax(method(state, name)) + '}\n'
    methods += '}'
    # C# requires the enum type on each member reference.
    for key in enum[1].split(','):
        name = key.strip()
        methods = re.sub(r'\b' + name + r'\b', 'ElliotUpdateResult.' + name, methods)
    stats = (ROOT / 'Include/Mstng/Common/ProcessingTimeStats.mqh').read_text(encoding='utf-8-sig')
    metrics = re.search(r'enum ProcessingTimeMetric\s*\{([^}]+)\}', stats)[1].split(',')
    return enum[0] + ''.join(f'const int {key.strip()}={i};' for i, key in enumerate(metrics)) + methods


def prepare_signal_fixture():
    source = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/Mtf3In3AlertController.mqh'
    judgment = source.with_name("ZigZagElliotJudgmentResult.mqh").read_text(encoding="utf-8-sig")
    capture = syntax(method(judgment, "captureSource")).replace("ZigZagPoint *", "ZigZagPoint ")
    return ("class Judgment { public long signalTime; public bool signalIsBuy;"
            "public bool captureSource(ElliotAll fromOriginal){" + capture + "}}"
            "bool prepareSignal(ElliotAll fromElliotAll, Judgment fromJudgment){"
            + syntax(method(source.read_text(encoding="utf-8-sig"), "prepareSignal")) + "}")


API = r'''
using System;using System.Collections.Generic;
public class Api {
 public const int CURRENCY_STRENGTH_WAIT_READY=0,CURRENCY_STRENGTH_WAIT_PENDING=1,CURRENCY_STRENGTH_WAIT_EXPIRED=2;
 public static List<string> events=new List<string>();
 public static long startBar=1200,endBar=1200,now=1250;public static int timeReads;public static long afterDraw=-1;
 public static bool ready=true,analysisOk=true,gap,waiting,expired;
 public const int PERIOD_M1=1,PERIOD_M5=5;
 public const int stageStrengthUpdate=1,stageElliotAnalysis=2,stageRedraw=3,TIME_SECONDS=1;
 public static ulong GetMicrosecondCount(){return 100;}
 public static ulong GetTickCount64(){return 10;}
 public static int tickReads;
 public static long GetTickCount(){return 10+125*++tickReads;}
 public static long TimeTradeServer(){return server;}public static long server;
 public static long TimeCurrent(){return now;}
 public static long iTime(string symbol,int frame,int shift){return timeReads++==0?startBar:(timeReads==2 || afterDraw<0?endBar:afterDraw);}
 public static string TimeToString(long time,int mode){return "time";}
 public static string StringFormat(string format,params object[] args){
  if(format.Contains("Total Elapsed Time"))Check((long)args[0]==125 && (double)args[1]==0.125,"elapsed units");
  return format;
 }
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message+": "+string.Join(",",events));}
}
public class MarketContext {public string symbolName="USDJPY";public int timeFrame=5;}
public class CurrencyStrengthExecutionInfo {
 public long targetM5BarTime=1200;public bool ready=true;
 public bool longReady=true;
 public bool isExactMediumShortM5Bar(){return ready;}
 public bool isExactLongMediumM5Bar(){return longReady;}
 public bool isExactM5Bar(){return ready && longReady;}
}
public class DrawChartRedrawBatch : Api {public static void request(int id){events.Add("fallback");}}
public class Strength : Api {
 public void beginRedrawBatch(){events.Add("begin");}
 public virtual void endRedrawBatch(bool force){events.Add("release");}
 public CurrencyStrengthExecutionInfo info=new CurrencyStrengthExecutionInfo();
 public void update(){events.Add("strength");}
 public CurrencyStrengthExecutionInfo getExecutionInfo(){return info;}
}
public class ZigZagPoint {public long barTime=900;}
public class Current {
 public long currentOhlcBarTime=1200;public bool isBuy;
 public ZigZagPoint getLatestPoint2(){return new ZigZagPoint();}
}
public class ElliotAll {public Current elliotCurrent=new Current();public bool isCurrencyStrengthEntryFilterEnabled=true;}
public class Analysis : Api {
 public ElliotAll data=new ElliotAll();
 public void retainJudgmentOriginal(){events.Add("retain");}
 public void releaseJudgmentOriginal(){events.Add("releaseOriginal");}
 public bool analyze(CurrencyStrengthExecutionInfo info,int seconds){events.Add("analyze");return analysisOk;}
 public ElliotAll getElliotAll(){return data;}
 public void writeCsv(){events.Add("csv");}
}
public class Conversion : Api {public void clear(){events.Add("clear");}}
public class JpyPipConversionCapture : Api {public static void capture(string symbol,Conversion value){events.Add("capture");}}
public class Stats {
 public void finishAttempt(ulong tick,ulong elapsed,bool ok,string state){}
}
public class AlertDisplayTiming {}
public class Chart : Api {
 public AlertDisplayTiming beginAlertDisplayTiming(){return new AlertDisplayTiming();}
 public void completeAlertDisplayTiming(AlertDisplayTiming timing){Check(timing!=null,"alert timing");}
 public void recordProcessingTime(int index,ulong elapsed,bool ok,string state){Check(index==0,"analysis metric");events.Add("status:"+ok+":"+state);}
 public int redrawMeasurements;
 public ulong startSlowOperation(){return 10;}
 public void completeSlowOperation(int stage,ulong started){
  Check(started==10,"all timed stages use the chart clock");
  if(stage==stageRedraw){redrawMeasurements++;}
 }
 public bool reused;
 public long correctionBar;
 public long correctionBarTime(){return correctionBar;}
 public void clearCorrection(){correctionBar=0;events.Add("clearChart");}
 public void beginCorrection(ElliotAll original,ElliotAll corrected,string label){
  Check(original!=corrected,"paired waves");correctionBar=startBar;events.Add("select");
 }
 public bool recovery;
 public void setRecoveryDrawing(bool enabled){recovery=enabled;}
 public void drawAll(ElliotAll value,bool fromReused=false){reused=fromReused;if(recovery)events.Add("recoveryDraw");events.Add("draw");}
 public bool backgroundEnabled=true;
 public bool isEntryBackgroundEnabled(){return backgroundEnabled;}
 public void updateEntryBackground(long bar,ElliotEntryBackgroundResult result){events.Add("background");}
}
public class ElliotEntryBackgroundResult {public bool isBuy,isPreparing,isEntry;}
public class ZigZagElliotAlertExecutionResult {
 public ElliotEntryBackgroundResult background=new ElliotEntryBackgroundResult();
 public bool correctionPending,signalRestorePending,barChanged;
}
public static class Mtf3In3AlertDatabaseSession {
 public static bool supportsSignalRestore(bool enabled,int frame){return enabled && (frame==5 || frame==16385);}
}
public class Alert : Api {
 public MarketContext marketContext=new MarketContext();
 public bool pending,restoreFailed,config;
 public bool correct,roll;
 public ElliotAll getChartCorrection(ElliotAll original,string label){
  if(roll)afterDraw=endBar+300;
  return correct?new ElliotAll():null;
 }
 public void clearPanelComparison(){events.Add("clearPanel");}
 public long duringRestore=-1;
 ZigZagElliotAlertExecutionResult lastExecution;
 bool canAnalyze(ElliotAll value){return value!=null;}
 bool restoreAlertSignalCount(long bar,bool buy){
  if(restoreFailed)events.Add("restoreFailed");
  if(duringRestore>=0)afterDraw=duringRestore;
  return !restoreFailed;
 }
''' + prepare_signal_fixture() + r'''
 public void setPanelJpyConversion(Conversion value){events.Add("conversion");}
 public ZigZagElliotAlertExecutionResult executeWithResult(ElliotAll value,bool show){
  value.elliotCurrent.currentOhlcBarTime=startBar;
  lastExecution=new ZigZagElliotAlertExecutionResult();
  if(!prepareSignal(value,new Judgment()))return lastExecution;
  events.Add("alert");return new ZigZagElliotAlertExecutionResult{correctionPending=pending};
 }
}
public class Requirements {public int resets; public void reset(){resets++;} public bool longMediumEnabled,mediumShortEnabled=true; public bool needsWait(){return Api.gap;}}
public class WaitState : Api {public int resets; public void reset(){resets++;} public void prepare(bool gap,long start,long previous,CurrencyStrengthExecutionInfo info){events.Add("prepare");}
 public int evaluate(long bar,long m5,CurrencyStrengthExecutionInfo info,bool lm,bool ms){
  Check(!lm && ms,"requested periods forwarded");
  events.Add("defer");
  if(expired){return CURRENCY_STRENGTH_WAIT_EXPIRED;}
  return waiting?CURRENCY_STRENGTH_WAIT_PENDING:CURRENCY_STRENGTH_WAIT_READY;
 }
}
public class Schedule {
 public long observed;public bool observeM1Bar(long bar){observed=bar;return true;}
 public int getIntervalSeconds(){return 20;}public int retries;public void requestM1Retry(){retries++;}}
public class Logger : Api {
 public bool enabled;
 public bool isDebugOutputEnabled(){return enabled;}
 public void debug(string method,string message){
  if(message=="exec EA!!!")return;
  Check(enabled && method=="execute","debug enabled and original method");
  if(message.Contains("Start Time:"))events.Add("debugStart");
  else if(message.Contains("End Time:"))events.Add("debugEnd");
  else if(message.Contains("Total Elapsed Time:"))events.Add("debugElapsed");
  else throw new Exception(message);
 }
 public void info(string method,string message){events.Add("retryLog");}
}
public class LogUtil : Api {
 public static void printMethodStart(Logger logger,string method){events.Add("start");}
 public static void printMethodEnd(Logger logger,string method,bool ok){Check(method=="execute","log source retained");events.Add(ok?"endOk":"endFail");}
}
'''


class UpdateFlowTests(unittest.TestCase):
    def test_alert_text_uses_same_source_bar_as_entry_line(self):
        source = ROOT / 'Include/Mstng/ExpertAdvisor/AbstractExpertAdvisor.mqh'
        draw = method(source.read_text(encoding='utf-8-sig'), 'drawArrow')
        self.assertIn('sourceAnalysis = this.getSourceElliotAll()', draw)
        self.assertIn('drawDatetime = sourceAnalysis.elliotCurrent.currentOhlcBarTime;', draw)
        self.assertIn('drawPrice = sourceAnalysis.elliotCurrent.currentOhlcInfo.open;', draw)
        self.assertNotIn('iTime(', draw)
        self.assertNotIn('iOpen(', draw)

    def test_background_preparation_uses_judge_step_wave_and_original_signal(self):
        source = (ROOT / 'Include/Mstng/ExpertAdvisor/ExpertAdvisorMTF_3in3.mqh').read_text(encoding='utf-8-sig')
        body = syntax(method(source, 'getBackgroundPreparationDirection')).replace('SignalCount *', 'Fixture ')
        body = body.replace('Mtf3In3JudgeStep ', 'int ').replace('ElliotAll *', 'Fixture ').replace('ZigZagPoint *', 'Fixture ')
        fixture = r'''
using System;
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M5=5,MTF3IN3_JUDGE_ZIGZAG=1,MTF3IN3_JUDGE_GMMA_TREND=2,MTF3IN3_JUDGE_GMMA_CROSS=3;
 Fixture marketContext,analysisSignalCount,source,elliotCurrent;
 int timeFrame,blocked,count,entryCountResult=1;bool isBuy,wave;long barTime=300;
 int getJudgeStep(){return blocked;}
 bool isTimeFrameWaveConditionMatched(){return wave;}
 Fixture getSourceElliotAll(){return source;}
 Fixture getLatestPoint2(){return this;}
 int getCount(long bar,bool buy){if(bar!=300 || !buy)throw new Exception("wrong source signal");return count;}
 int prepare(Fixture fromSignalCount=null){
''' + body + r'''
 }
 void Check(int expected){if(prepare()!=expected)throw new Exception("preparation "+expected);}
 public string Run(){
  marketContext=analysisSignalCount=this;source=new Fixture{isBuy=true};source.elliotCurrent=source;
  foreach(int frame in new[]{1,5}){
   timeFrame=frame;isBuy=false;blocked=1;wave=false;count=0;Check(0);
   wave=true;Check(-1);isBuy=true;Check(1);
   blocked=2;Check(1);blocked=3;Check(1);
   var confirmed=new Fixture{count=1};
   if(prepare(confirmed)!=0)throw new Exception("consumed monitor signal");
   count=1;Check(0);confirmed.count=0;
   if(prepare(confirmed)!=1 || count!=1 || confirmed.count!=0)throw new Exception("read only monitor count");
   count=0;blocked=0;Check(0);
  }
  timeFrame=15;blocked=1;Check(0);
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))

    def test_m1_m5_background_preparation_and_alert_result(self):
        source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ElliotEntryBackground.mqh').read_text(encoding='utf-8-sig')
        source += (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/ElliotEntryBackgroundResult.mqh').read_text(encoding='utf-8-sig')
        palette = re.findall(r"const color (ZZE_BACKGROUND_\w+) = C'(\d+),(\d+),(\d+)';", source)
        constants = ''.join(f'const int {key}=({red}<<16)+({green}<<8)+{blue};' for key, red, green, blue in palette)
        source = source.replace('color resolveColor(', 'int resolveColor(')
        fixture = r'''
using System;
public class Mtf3In3AlertResult { public bool isAlert=true,isEntry,isBuy; public string entryResult; }
public class ElliotEntryBackgroundResult {
 public bool isEntry,isPreparing,isBuy,isH1RangeRejected;
 public void applyPreparation(int fromDirection){
''' + method(source, 'applyPreparation') + r'''
 }
 public void applyAlert(Mtf3In3AlertResult fromResult){
''' + method(source, 'applyAlert') + r'''
 }
}
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M5=5,MQL_PROGRAM_NAME=10,MQL_VISUAL_MODE=11;
 string program="ZigZagElliot";bool visual;
 string MQLInfoString(int key){return program;}
 bool MQLInfoInteger(int key){return visual;}
 const int clrBlack=0,clrMidnightBlue=1,clrMaroon=2,clrNONE=-1,CHART_COLOR_BACKGROUND=3;
 string symbolName;bool enabled,decisionConfirmed;long barTime,now;int appliedColor=clrNONE,timeFrame,expected,writes;
 long iTime(string symbol,int frame,int shift){
  if(frame!=expected || shift!=0)throw new Exception("wrong timeframe");
  return now;
 }
 bool ChartSetInteger(int chart,int prop,int value){writes++;return true;}
 void Check(bool ok){if(!ok)throw new Exception("frame "+expected+", time "+now+", color "+appliedColor);}
''' + constants
        for name, signature in (
            ('supportsChart', 'bool supportsChart(int fromTimeFrame,bool fromTester)'),
            ('initialize', 'void initialize(string fromSymbolName,bool fromEnabled,int fromTimeFrame)'),
            ('update', 'void update(long fromBarTime,ElliotEntryBackgroundResult fromResult)'),
            ('resolveColor', 'int resolveColor(ElliotEntryBackgroundResult fromResult)'),
            ('apply', 'void apply(long fromBarTime,int fromColor,bool fromConfirmed=false)'),
            ('expire', 'void expire(long fromCurrentBarTime=0)'),
            ('destroy', 'void destroy()'),
        ):
            fixture += signature + '{' + syntax(method(source, name)) + '}'
        fixture += r'''
 public string Run(){
  Check(!supportsChart(15,false) && !supportsChart(60,false));
  var result=new ElliotEntryBackgroundResult();
  foreach(int frame in new[]{1,5}){
   visual=false;Check(supportsChart(frame,false) && !supportsChart(frame,true));
   visual=true;Check(supportsChart(frame,true) && !supportsChart(15,true));
   program="ZigZagElliotMonitor";Check(!supportsChart(frame,false) && !supportsChart(frame,true));
   program="ZigZagElliot";
   expected=frame;now=600;initialize("USDJPY",true,frame);Check(appliedColor==clrBlack);
   foreach(bool buy in new[]{true,false}){
    result.applyPreparation(buy?1:-1);update(now,result);
    Check(result.isPreparing && appliedColor==(buy?0x0c0c38:0x400000));
    int before=writes;update(now,result);Check(writes==before);
    result.applyAlert(new Mtf3In3AlertResult{isBuy=buy,entryResult="H1_RANGE_REJECTED"});
    update(now,result);Check(!result.isPreparing && appliedColor==0x502800);
    result.applyPreparation(0);update(now,result);Check(appliedColor==0x502800);
    now+=60*frame;expire();Check(appliedColor==clrBlack);
    result.applyAlert(new Mtf3In3AlertResult{isBuy=buy,entryResult="ELLIOT_LABEL_REJECTED"});
    update(now,result);Check(appliedColor==clrBlack);
    result.applyAlert(new Mtf3In3AlertResult{isAlert=false,entryResult="H1_RANGE_REJECTED"});
    update(now,result);Check(appliedColor==clrBlack);
    result.applyAlert(new Mtf3In3AlertResult{isBuy=buy,isEntry=true});
    update(now,result);result.applyPreparation(1);update(now,result);Check(appliedColor==(buy?clrMidnightBlue:clrMaroon));
    now+=60*frame;expire(now);update(now-60*frame,result);Check(appliedColor==clrBlack);
   }
   update(now,result);destroy();Check(appliedColor==clrNONE && !enabled);
  }
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))

    def test_indicator_update_skips_and_retry_labels(self):
        chart = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        auxiliary = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ElliotAuxiliaryDisplayController.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
public class Fixture {
 const int processingEma200=1,processingGmma=2,stageEma200=11,stageGmma=12;
 class Indicator {
  public bool performed,ok;public string mode;
  public bool update(bool timer,bool reset,long bar){return ok;}
  public bool update(int previous,int total,long bar){return ok;}
  public bool wasUpdatePerformed(){return performed;}
  public string getLastUpdateMode(){if(!performed)throw new Exception("skipped mode");return mode;}
 }
 Fixture auxiliary {get{return this;}}
 Indicator ema200Indicator,gmmaIndicator;
 class Background {public void expire(long bar){}}
 Background entryBackground=new Background();
 class Draw {public void clearLabelPositions(){}public void invalidateRates(){}}
 Draw verticalFit=new Draw();
 Draw draw=new Draw();
 class Axis {public bool pending;public void requestFullUpdate(){pending=true;}}
 Axis timeAxis=new Axis();
 ulong clock;ulong GetMicrosecondCount(){clock+=25;return clock;}
 int stage,metric;string state;bool success;
 void recordSlowOperation(int id,ulong elapsed){if(elapsed!=25)throw new Exception("duration");stage=id;}
 void recordProcessingTime(int id,ulong elapsed,bool ok,string label){
  if(elapsed!=25 || stage!=id+10)throw new Exception("shared duration and stage");
  metric=id;state=label;success=ok;
 }
'''
        args = 'bool fromTimerMode,int fromPrevCalculated,int fromRatesTotal,long fromCurrentBarTime'
        calculate = syntax(method(chart, 'updateOnCalculate')).replace('GetPointer(this)', 'this')
        source += 'void updateOnCalculate(' + args + '){' + calculate + '}\n'
        for name, args in (
            ('updateOnCalculate', args),
            ('updateGmmaIndicator', 'int fromPrevCalculated,int fromRatesTotal,long fromCurrentBarTime'),
            ('updateEma200Indicator', 'bool fromTimerMode,bool fromResetBuffers,long fromCurrentBarTime'),
            ('recordIndicatorUpdate', 'Indicator fromIndicator,int fromStage,int fromMetric,ulong fromStarted,bool fromSucceeded'),
        ):
            source += 'void ' + name + '(Fixture fromTiming,' + args + '){' + syntax(method(auxiliary, name)) + '}\n'
        source += r'''
 public string Run(){
  for(int id=1;id<=2;id++){
   var indicator=new Indicator();
   ema200Indicator=id==1?indicator:null;gmmaIndicator=id==2?indicator:null;
   for(int i=0;i<4;i++){
    metric=stage=0;indicator.performed=i!=0;indicator.ok=i==3;indicator.mode=i==1?"準備中":"差分";
    updateOnCalculate(true,0,100,300);
    if(clock!=50UL*(ulong)((id-1)*4+i+1))throw new Exception("two clock reads per update");
    if(!timeAxis.pending || stage!=10+id || metric!=(i==0?0:id))throw new Exception("metric or skip");
    if(i!=0 && (success!=indicator.ok || state!=(i==2?"再試行":indicator.mode)))throw new Exception("mode");
   }
  }
  return "OK";
 }
}'''
        self.assertIn("OK", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_timer_updates_axis_remaining_and_ema_in_order(self):
        from Timing.test_auxiliary_update_schedule import schedule_class

        axis = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ElliotJapanTimeAxisController.mqh').read_text(encoding='utf-8-sig')

        chart = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        auxiliary = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ElliotAuxiliaryDisplayController.mqh').read_text(encoding='utf-8-sig')
        source = 'using System;\n' + schedule_class() + r'''
public class Fixture {
 class Util {public static bool isStrategyTester(){return true;}}
 class Axis {
  public bool ok=true;
  public void updateTimeAxis(bool force){trace+=force?"full ":"reuse ";}
  public void updateRemainingTime(){trace+="remaining ";}
  public bool isTimeAxisUpdateSucceeded(){return true;}
  public bool isRemainingTimeUpdateSucceeded(){return ok;}
  public string getLastUpdateMode(){return "通常";}
 }
 class Background {public void expire(){trace+="expire ";}}
 Background entryBackground=new Background();
 Axis japanTimeAxisView=new Axis();
 Fixture draw {get{return this;}}
 bool checkDue=false;
 bool isBidAskCheckDue(){return checkDue;}
 void drawBidAsk(bool timer){if(!timer)throw new Exception("timer flag");trace+=" quotes";}
 const int stageJapanTimeAxis=1,processingJapanTime=2;
 bool timeAxisFullUpdatePending;
 ulong lastTimeAxisFullUpdateTick,now=1000,clock,initialDelayMs;
 static string trace;
 long ChartID(){return 1;}
 ulong GetTickCount64(){return now;}
 ulong GetMicrosecondCount(){clock+=25;return clock;}
 void recordSlowOperation(int id,ulong elapsed){if(id!=1 || elapsed!=25)throw new Exception("axis duration");}
 void recordProcessingTime(int id,ulong elapsed,bool ok,string label){
  if(id!=2 || elapsed!=25 || ok!=japanTimeAxisView.ok)throw new Exception("axis metric");
  trace+=label+" ";
 }
 Fixture auxiliary {get{return this;}}
 void updateEma200Indicator(Fixture timing,bool timer){if(timer && timing==this)trace+="ema";}
 void updateOnTimer(Fixture fromTiming,bool fromTimerMode,bool fromDeferAuxiliary=false){
''' + syntax(method(auxiliary, 'updateOnTimer')) + r'''
 }
 Fixture timeAxis {get{return this;}}
 void requestFullUpdate(){
''' + syntax(method(axis, 'requestFullUpdate')) + r'''
 }
 void update(Fixture fromTiming){
''' + syntax(method(axis, 'update')) + r'''
 }
 void updateOnTimer(bool fromTimerMode,bool fromDeferAuxiliary=false){
''' + syntax(method(chart, 'updateOnTimer')).replace('GetPointer(this)', 'this') + r'''
 }
 void Check(string expected){
  trace="";updateOnTimer(true);
  if(trace!=expected || timeAxisFullUpdatePending)throw new Exception(trace);
 }
 public string Run(){
  Check("expire full remaining 通常 ema");
  now=60999;Check("expire reuse remaining 通常 ema");
  now=61000;Check("expire full remaining 通常 ema");
  now++;requestFullUpdate();japanTimeAxisView.ok=false;checkDue=true;
  trace="";updateOnTimer(true,true);
  if(trace!="expire ema" || !timeAxisFullUpdatePending)throw new Exception("defer axis only: "+trace);
  Check("expire full remaining 再試行 ema quotes");checkDue=false;
  initialDelayMs=2000;requestFullUpdate();now+=1000;trace="";updateOnTimer(true);
  if(trace!="expire ema" || !timeAxisFullUpdatePending)throw new Exception("first axis deferred: "+trace);
  now+=1000;Check("expire full remaining 再試行 ema");
  japanTimeAxisView=null;Check("expire ema");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_analysis_and_chart_redraw_order(self):
        controller = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotController.mqh').read_text(encoding='utf-8-sig')
        executor = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotAnalysisExecutor.mqh').read_text(encoding='utf-8-sig')
        source = API + strength_batch_fixture() + r'''
public class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
public static class DrawWorkload {
 public static void recordPanelFrontSkip(){}
 public static void recordStatusRestoreSkip(){}
}
public class Layer : Strength {
 public bool stable;
 public bool canKeepFront(){return stable;}
 public bool canKeepAfterAnalysis(){return kept;}
 public override void endRedrawBatch(bool force){events.Add(force?"flush":"end");}
 public bool saved;
 long pending;
 public bool created=true,kept;
 public bool keptChartView(){return kept;}
 public bool hasCreatedMarkers(){return created;}
 public bool deferUpdate(long bar,long now,string server){pending=bar;events.Add("queue");return true;}
 public long takePendingBar(ulong tick,bool busy){long bar=pending;pending=0;return bar;}
 public void updateVisible(long bar,long now,string server,AlertDisplayTiming timing){events.Add("db");}
 public void redraw(long now){events.Add("labels");}
 public void redrawOnTop(){events.Add("strength");}
 public void redraw(){events.Add("status");}
 public void requestBringToFront(){events.Add("front");}
 public bool isSavedMode(){return saved;}
 public void draw(){events.Add("saved");}
}
public class Layers : Api {
 const int ACCOUNT_SERVER=0,stageAlertDatabaseDisplay=0;
 string AccountInfoString(int key){return "server";}
 Chart chartController=new Chart();
 Layer databaseAlertDisplayController=new Layer(),currencyStrengthController=new Layer();
 Layer m5ObservationDisplayController=new Layer(),elliotPanel=new Layer();
 Layers savedDisplays {get{return this;}}
 bool batchStatus,statusRestorePending,timerMode;
 void drawAnalysis(){
  using(var batch=new ZigZagElliotStrengthBatch(currencyStrengthController,chartController)){
   completeAnalysisDraw(1200,batch);
  }
 }
 void updateElliotPanelLive(){events.Add("live");}
'''
        source += slow_operation_methods(executor)
        layers = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotLayerController.mqh').read_text(encoding='utf-8-sig')
        writer = (ROOT / 'Include/Mstng/Draw/Wave/DrawWaveObjectWriter.mqh').read_text(encoding='utf-8-sig')
        create = syntax(method(writer, 'create')).replace('double levels[]', 'double[] levels').replace('string texts[]', 'string[] texts')
        source += r'''
 class DrawWaveObjectWriter {
  const int waveTextCreates=1,waveTrendCreates=2,waveFeCreates=3;
  static class DrawWorkload {public static void recordCheck(int key){}}
  const int OBJ_TEXT=1,OBJ_TREND=2,OBJ_EXPANSION=3,OBJPROP_BACK=4,OBJPROP_ANCHOR=5,ANCHOR_CENTER=6,
   OBJPROP_RAY_RIGHT=7,OBJPROP_SELECTABLE=8,OBJPROP_SELECTED=9,OBJPROP_RAY_LEFT=10,OBJPROP_LEVELS=11,
   OBJPROP_LEVELVALUE=12,OBJPROP_LEVELTEXT=13;
  public int type=1;public string name="wave";
  public long timeFrom=100,timeTo=200,timeThird=300;public double priceFrom=100,priceTo=101,priceThird=102;
  static class DrawSyncTiming {public static bool command(bool ok){return ok;}}
  static bool ObjectCreate(params object[] args){return true;}
  static bool ObjectSetInteger(params object[] args){return true;}
  static bool ObjectSetDouble(params object[] args){return true;}
  static bool ObjectSetString(params object[] args){return true;}
  static bool update(params object[] args){return true;}
  public static bool create(DrawWaveObjectWriter fromValue){
''' + create + '}}'
        source += layer_order_fixture()
        source += saved_display_fixture(
            "bool hasAlerts()", "void updateAlerts(long fromBarTime,Chart fromChart,bool fromDefer=false)",
            "bool flushAlerts(ulong fromNow,bool fromBusy,Chart fromChart,Layer fromStrength,Layer fromPanel)",
            "bool hasObservations()", "void batchStatusRestore(bool fromEnabled)",
            "void restoreAnalysisLayers(Layer fromStrength,Layer fromPanel)",
            "bool restoreFixedLayers(bool fromNeedsRedraw,Layer fromStrength,Layer fromPanel)").replace("AlertDisplayTiming *timing", "AlertDisplayTiming timing")
        source = source.replace("ZigZagElliotStrengthBatch strengthBatch(fromStrength, fromChart);",
                                "var strengthBatch=new ZigZagElliotStrengthBatch(fromStrength, fromChart);")
        source += chart_event_fixture("Layers", "Chart", "Layer", "Layer")
        source += 'class ZigZagElliotLayerController : Api {\n'
        source += 'static bool keepPanelFront(Layer fromPanel){' + syntax(method(layers, 'keepPanelFront')) + '}'
        source += 'public static bool restoreAfterAnalysis(Layer fromStrength,Layer fromObservations,Layer fromPanel,bool fromBatchStatus){' + syntax(method(layers, 'restoreAfterAnalysis')) + '}'
        source += 'public static bool restoreAfterChartChange(bool fromNeedsRedraw,Layer fromAlerts,Layer fromStrength,Layer fromPanel,bool fromKeptView=false){' + syntax(method(layers, 'restoreAfterChartChange')) + '}'
        for name, args in (('restorePanelOrder', 'Layer fromStrength,Layer fromObservations,Layer fromPanel'),
                           ('redrawFixedLayers', 'Layer fromAlerts,Layer fromStrength,Layer fromPanel')):
            source += 'public static void ' + name + '(' + args + '){' + syntax(method(layers, name)) + '}\n'
        source += '}\n'
        for name, args in (('completeAnalysisDraw', 'long fromBarTime,ZigZagElliotStrengthBatch fromStrengthBatch'),
                           ('completeRedraw', '')):
            raw = method(executor if name == 'completeAnalysisDraw' else controller, name)
            if name == 'completeAnalysisDraw':
                panels = delegate(raw, 'ElliotAnalysisDrawController', 'restorePanels')
                panels = re.sub(r'updateElliotPanelLive\([^;]+\);', 'this.updateElliotPanelLive();', panels)
                raw = re.sub(r'ElliotAnalysisDrawController::restorePanels\([^;]+\);', lambda _: panels, raw)
            body = syntax(raw)
            if name == 'completeRedraw':
                body = body.replace('ZigZagElliotChartEventController.', 'this.')
            source += 'void ' + name + '(' + args + '){' + body + '}\n'
        source += r'''
 public static string Run(){
  var detached=new Layers();detached.chartController=null;
  Check(detached.startSlowOperation()==0,"no timer without chart");
  detached.completeSlowOperation(stageAlertDatabaseDisplay,0);
  var layers=new Layers();layers.elliotPanel.saved=true;layers.drawAnalysis();
  Check(string.Join(",",events)=="begin,db,strength,status,front,live,saved,flush","saved analysis");
  events.Clear();layers.timerMode=true;layers.drawAnalysis();
  Check(string.Join(",",events)=="begin,queue,status,front,live,saved,flush","panel recovery keeps rank while DB update is queued");
  events.Clear();
  Check(layers.flushAlerts(3000,false,layers.chartController,layers.currencyStrengthController,layers.elliotPanel),"due");
  Check(!layers.flushAlerts(4000,false,layers.chartController,layers.currencyStrengthController,layers.elliotPanel),"consume once");
  Check(string.Join(",",events)=="begin,db,strength,status,front,flush","restore layers after scheduled read");
  layers.databaseAlertDisplayController.created=false;
  layers.drawAnalysis();events.Clear();
  layers.flushAlerts(5000,false,layers.chartController,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="begin,db,flush","unchanged order avoids panel replacement");
  layers.timerMode=false;
  events.Clear();layers.elliotPanel.stable=true;layers.m5ObservationDisplayController.kept=true;layers.drawAnalysis();
  Check(string.Join(",",events)=="begin,db,live,saved,flush","stable layers retain live update");
  events.Clear();Check(DrawWaveObjectWriter.create(new DrawWaveObjectWriter()) && DrawLayerOrder.reason=="frontWave","wave creation");layers.drawAnalysis();
  Check(string.Join(",",events)=="begin,db,strength,front,live,saved,flush","new wave restores fixed layers and keeps stable status");
  events.Clear();layers.batchStatusRestore(true);DrawWaveObjectWriter.create(new DrawWaveObjectWriter());layers.drawAnalysis();
  Check(!layers.statusRestorePending && string.Join(",",events)=="begin,db,strength,front,live,saved,flush","stable status need no batch");
  layers.batchStatusRestore(false);
  events.Clear();layers.elliotPanel.stable=false;layers.drawAnalysis();
  Check(string.Join(",",events)=="begin,db,front,live,saved,flush","panel-only repair keeps rank and status");
  layers.elliotPanel.stable=true;
  events.Clear();layers.m5ObservationDisplayController.kept=false;layers.drawAnalysis();
  Check(string.Join(",",events)=="begin,db,status,live,saved,flush","status-only fallback");
  events.Clear();layers.batchStatusRestore(true);layers.drawAnalysis();
  Check(layers.statusRestorePending && string.Join(",",events)=="begin,db,live,saved,flush","status-only batch");
  layers.m5ObservationDisplayController.kept=true;layers.drawAnalysis();
  Check(layers.statusRestorePending,"stable analysis does not cancel a pending batch");
  layers.statusRestorePending=false;layers.m5ObservationDisplayController.kept=false;
  layers.elliotPanel.stable=false;
  DrawWaveObjectWriter.create(new DrawWaveObjectWriter());
  events.Clear();layers.batchStatusRestore(true);layers.drawAnalysis();layers.batchStatusRestore(false);
  Check(layers.statusRestorePending && string.Join(",",events)=="begin,db,strength,front,live,saved,flush",
   "batch only observation status, retain alerts and fixed layers");
  events.Clear();layers.completeRedraw();
  Check(string.Join(",",events)=="begin,labels,strength,front,flush","chart redraw does not redraw status");
  events.Clear();var originalObservations=layers.m5ObservationDisplayController;
  layers.m5ObservationDisplayController=null;
  layers.restoreFixedLayers(false,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="labels","unchanged chart without observations avoids panel replacement");
  layers.m5ObservationDisplayController=originalObservations;
  events.Clear();layers.m5ObservationDisplayController.kept=true;
  layers.restoreFixedLayers(false,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="labels","same view still checks alerts without moving fixed layers");
  events.Clear();layers.databaseAlertDisplayController.created=true;
  layers.restoreFixedLayers(false,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="labels,strength,front","new alert restores fixed order");
  events.Clear();layers.databaseAlertDisplayController.created=false;
  layers.restoreFixedLayers(true,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="labels,strength,front","redrawn waves always restore fixed order");
  layers.elliotPanel.stable=true;
  events.Clear();layers.restoreFixedLayers(true,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="labels,saved","stable view checks layout without replacing panel");
  DrawWaveObjectWriter.create(new DrawWaveObjectWriter());
  events.Clear();layers.restoreFixedLayers(true,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="labels,strength,front" && !DrawLayerOrder.take(),"restore once after wave creation");
  layers.databaseAlertDisplayController.created=true;
  events.Clear();layers.restoreFixedLayers(true,layers.currencyStrengthController,layers.elliotPanel);
  Check(string.Join(",",events)=="labels,strength,front","new alert over stable panel");
  layers.databaseAlertDisplayController.created=false;layers.elliotPanel.stable=false;
  layers.m5ObservationDisplayController.kept=false;
  events.Clear();ZigZagElliotLayerController.restorePanelOrder(null,layers.m5ObservationDisplayController,null);
  Check(string.Join(",",events)=="status","independent observation layer");
  events.Clear();ZigZagElliotLayerController.redrawFixedLayers(layers.databaseAlertDisplayController,null,layers.elliotPanel);
  Check(string.Join(",",events)=="labels,front","panel remains above alerts without strength");
  events.Clear();layers.elliotPanel.saved=false;Util.tester=true;layers.drawAnalysis();
  Check(string.Join(",",events)=="begin,db,strength,status,front,live,end","tester live analysis");
  events.Clear();layers.databaseAlertDisplayController=layers.currencyStrengthController=layers.elliotPanel=null;
  layers.completeRedraw();Check(string.Join(",",events)=="fallback","disabled layers request chart redraw");
  events.Clear();
  var strength=new Layer();var chart=new Chart();
  using(var outer=new ZigZagElliotStrengthBatch(strength,chart)){
   using(var inner=new ZigZagElliotStrengthBatch(strength,chart)){inner.finish(true);inner.finish();}
  }
  Check(string.Join(",",events)=="begin,begin,flush,end" && chart.redrawMeasurements==2,"nested scopes release and time exactly once");
  events.Clear();
  using(var batch=new ZigZagElliotStrengthBatch(null,null)){batch.finish(true);batch.finish(true);}
  Check(string.Join(",",events)=="fallback","forced fallback is idempotent");
  return "OK";
 }
}'''
        self.assertIn("OK", run_csharp(source, "[Layers]::Run()"))

    def test_failure_retry_completion_order_and_processed_bar(self):
        source = API + strength_batch_fixture() + r'''
public class Fixture : Api {
 const string __FUNCTION__="execute";
 const string timerUpdate="update",timerAnalysis="analysis",timerWaveDraw="draw";
 class TimerTrace { public string phases="";public void markTimer(string phase){phases+=phase+" ";} }
 TimerTrace eventTiming=new TimerTrace();
 MarketContext marketContext=new MarketContext();Logger logger=new Logger();
 Strength currencyStrengthController=new Strength();Analysis analysisController=new Analysis();
 Chart chartController=new Chart();Alert alertController=new Alert();Conversion liveJpyConversion=new Conversion();
 Schedule analysisSchedule=new Schedule();
 class Config {public bool useIndicatorDirectionCorrection;}
 Config config=new Config();
 class Idle {
  public bool allow;public int resets;
  public void reset(){allow=false;resets++;}
  public void finishUpdate(ElliotUpdateResult result){if(result!=ElliotUpdateResult.updateNormal){reset();}}
  public bool tryReuse(ElliotAnalysisUpdate update,bool processed,ElliotAll previous,Logger logger){
   return allow && processed && update.source==analysisTimer;
  }
 }
 Idle idleAnalysis=new Idle();
 ElliotAnalysisBarState analysisState=new ElliotAnalysisBarState();
 ElliotBarProcessingState barProcessingState {get{return analysisState.bars;}}
 bool timerMode=true;
 class DecisionTrace {
  public int resets; public void reset(){resets++;}
  public int calls;public long previous,current,started,decided;
  public string getExpiryText(long bar){return decided>0 && started==bar?"M1期限切れ（初回検知時）":"順位待機期限終了";}
  public void beginM1Analysis(long bar){started=bar;}
  public void recordM1Time(long bar,long time){decided=time;}
  public int lastSource=-1;
  public void recordAttempt(int source,ElliotUpdateResult result,ulong elapsed){calls++;lastSource=source;}
  public void recordDecision(long prior,long bar,ElliotUpdateResult result,Logger log){
   calls++;previous=prior;current=bar;
  }
 }
 DecisionTrace barDiagnostics {get{return analysisState.diagnostics;}}
 const int analysisTimer=0,analysisCalculateFallback=1,analysisTester=2;
 public enum RegularWaveRequest {regularWaveNewBar,regularWaveSameBar}
 const RegularWaveRequest regularWaveNewBar=RegularWaveRequest.regularWaveNewBar;
 const RegularWaveRequest regularWaveSameBar=RegularWaveRequest.regularWaveSameBar;
 bool deferFallback;
 long pendingDrawBar;
 ulong pendingDrawTick,tick;
 long ChartID(){return 16;}
 static class DrawSyncPolicy {
  public static ulong shift;
  public static ulong getDisplayShift(){return shift;}
 }
 static class DrawChartActivity {
  public static bool background;
  public static bool isBackground(){return background;}
  public static long reserved;
  public static RegularWaveRequest request;
  public static bool queueRegular(long bar,RegularWaveRequest kind){request=kind;if(background)reserved=bar;return background;}
  public static void cancelRegular(){reserved=0;}
  public static bool minimized(){return false;}
 }
 new ulong GetTickCount64(){return tick;}
 const int fallbackLatencyUs=12,fallbackLatencyMaxUs=13;
 const int fallbackSuperseded=8,fallbackExpired=9,fallbackRecoveryTimer=10,fallbackRecoveryTick=11;
 const int fallbackQueued=1,fallbackDrawUs=2,fallbackDrawMaxUs=3,regularDrawUs=4,regularDrawMaxUs=5,fallbackFlushUs=6,fallbackFlushMaxUs=7;
 static class DrawWorkload {public static void recordCheck(int key){} public static void recordStatus(int a,int b,ulong us){}}
 DecisionTrace timingDiagnostics=new DecisionTrace();
 class Panel {public int comparisonInvalidations;}
 Panel elliotPanel=new Panel();
 class ZigZagElliotLivePanelController {
  public static void invalidateComparison(Panel panel,Alert alerts){panel.comparisonInvalidations++;}
 }
 bool isAnalysisDataReady(){events.Add("readiness");return ready;}
 void completeAnalysisDraw(long bar,ZigZagElliotStrengthBatch batch){events.Add("completeDraw");batch.finish();}
 Stats updateTimingStats=new Stats();
 void logTesterProgress(string reason){
  if(events.Count==0){events.Add("progress");return;}
  string status=events[events.Count-1];
  Check(status.StartsWith("status:True:")?reason=="":status=="status:False:"+reason,"tester reason follows status");
 }
''' + update_methods() + r'''
 int capturedOutcome=-1;
 void RunCase(int test){
  events.Clear();timeReads=0;startBar=endBar=1200;now=1250;
  ready=analysisOk=true;gap=waiting=expired=false;
  if(test==1)startBar=0;
  if(test==2){timerMode=false;barProcessingState.finish(1200,ElliotUpdateResult.updateNewBar);}
  if(test==3)analysisController=null;
  if(test==4)ready=false;
  if(test==5)analysisOk=false;
  if(test==6)endBar=0;
  if(test==7)barProcessingState.finish(1200,ElliotUpdateResult.updateNewBar);
  if(test>=8 && test<=12)gap=true;
  if(test==8)endBar=1500;
  if(test==9){marketContext.timeFrame=15;currencyStrengthController.info.targetM5BarTime=900;}
  if(test==10)waiting=true;
  if(test==11)expired=true;
  if(test==13)timerMode=false;
  if(test==14)currencyStrengthController=null;
  if(test==15)alertController=null;
  if(test==16)chartController.backgroundEnabled=false;
  if(test==17){marketContext.timeFrame=15;gap=true;now=0;}
  int source=timerMode ? (test%2==1?analysisCalculateFallback:analysisTimer) : analysisTester;
  bool drawn=execute(source);
  if(test==1 || test==5 || test==6)Check(idleAnalysis.resets==1,"invalidate once including early failure");
  if(test==3||test==14)Check(capturedOutcome==analysisDependenciesMissing,"missing dependency");
  if(test==4)Check(capturedOutcome==analysisHistoryWaiting,"history wait");
  if(test==5)Check(capturedOutcome==analysisWaveFailed,"wave failure");
  if(test==6)Check(capturedOutcome==analysisEndBarMissing,"missing end bar");
  if(test==8)Check(capturedOutcome==analysisBarChanged && !events.Contains("draw"),"changed bar before drawing");
  if(drawn)Check(capturedOutcome==analysisWavesDrawn,"drawn before entry checks");
  Check(timingDiagnostics.calls==(timerMode?1:0) && timingDiagnostics.lastSource==(timerMode?source:-1),"attempt source including early return");
  Check(barDiagnostics.calls==(timerMode && drawn?1:0),"only analyzed live bars have decisions");
  if(test==0)Check(eventTiming.phases=="update analysis update draw ","analysis and drawing measured separately");
  if(test==5||test==6)Check(eventTiming.phases=="update analysis ","failed analysis never records drawing");
  Check(elliotPanel.comparisonInvalidations==((test==5||test==6||test==8)?1:0),"failed analysis or missing bar expires comparison");
  Check(events.FindAll(value=>value.StartsWith("status:")).Count==(test==2?0:1),"one status per attempted analysis");
  if(test==3||test==4||test==14)Check(!events.Contains("endFail") && !events.Contains("endOk")
    && events[events.Count-1]=="status:False:準備中","preparation skips end log");
  int releases=events.FindAll(value=>value=="release").Count;
  int scopes=(test==1||test==2)?0:1;
  Check(chartController.redrawMeasurements==scopes,"exactly one redraw measurement per scope");
  Check(releases==(test==14?0:scopes) && events.FindAll(value=>value=="begin").Count==releases,"balanced strength batch");
  bool completes=test==0||test==7||test>=9&&test<=13||test>=15;
  Check(events.Contains("completeDraw")==completes,"draw completion coverage");
  Check(drawn==completes,"deferred view follows actual drawing, not alert status");
  bool entry=test==0||test==12||test==13||test==16||test==17;
  Check(events.Contains("alert")==entry,"no duplicate or premature alert");
  Check(barProcessingState.getLastProcessedTime()==((entry||test==2||test==7||test==11||test==15)?1200:0),"processed bar only on intended paths");
  Check(events.Contains("csv")== (test==13),"tester CSV only on a new completed bar");
  if(test==1)Check(events.Count==1 && events[0]=="status:False:準備中","no-bar exit");
  if(test==2)Check(events.Count==1 && events[0]=="progress","tester duplicate exit");
  if(test==5)Check(string.Join(",",events).EndsWith("retryLog,endFail,release,status:False:再試行"),"failure logging before release");
  if(test==6)Check(!events.Contains("retryLog") && !events.Contains("endFail")
    && string.Join(",",events).EndsWith("release,status:False:再試行"),"missing time retries without analysis failure log");
  if(test==9)Check(string.Join(",",events).EndsWith("completeDraw,release,status:False:順位更新待ち,endFail"),"deferred log after status");
  if(test==10||test==11)Check(events[events.Count-2]=="status:False:"+(test==10?"順位データ待ち":"順位待機期限終了"),"waiting outcome");
  if(entry||test==7||test==15)Check(string.Join(",",events).EndsWith("completeDraw,release,endOk,status:True:"+(test==7?"通常更新":"新しい足")),"success log before status");
  if(entry)Check(events.IndexOf("prepare")<events.IndexOf("analyze") && events.IndexOf("capture")<events.IndexOf("draw") && events.IndexOf("conversion")>=0 && events.IndexOf("conversion")<events.IndexOf("alert"),"analysis and alert ordering");
  Check(events.Contains("background")== (entry && test!=16),"optional background");
  if(events.Contains("background"))Check(events.IndexOf("alert")<events.IndexOf("background"),"background follows alert");
  if(test==13)Check(events.IndexOf("csv")<events.IndexOf("conversion"),"CSV precedes alert");
  if(test==17)Check(events.Contains("defer"),"missing clock falls back to current bar");
 }
 bool autoM5Ranks=true;
 void Attempt(long first,long last,long clock){
  if(autoM5Ranks && marketContext.timeFrame==5)currencyStrengthController.info.targetM5BarTime=first;
  events.Clear();timeReads=0;startBar=first;endBar=last;now=clock;execute(analysisTimer,true);
 }
 static void CheckRestoreRetry(){
  ready=analysisOk=true;gap=waiting=expired=false;
  foreach(int frame in new[]{5,16385}){
   var test=new Fixture();test.marketContext.timeFrame=frame;
   test.alertController.config=true;test.alertController.marketContext=test.marketContext;
   test.alertController.restoreFailed=true;
   test.Attempt(3600,3600,3601);
   Check(events.Contains("restoreFailed") && events.Contains("status:False:通知回数復元待ち")
      && !events.Contains("background") && !test.barProcessingState.isProcessed(3600)
      && test.analysisSchedule.retries==0,"restore wait without M1 retry or background");
   test.alertController.restoreFailed=false;
   test.alertController.duringRestore=0;
   test.Attempt(3600,3600,3611);
   Check(!events.Contains("alert") && !events.Contains("background") && !test.barProcessingState.isProcessed(3600),
     "missing time after DB access");
   test.alertController.duringRestore=afterDraw=-1;
   test.Attempt(3600,3600,3621);
   Check(events.Contains("alert") && test.barProcessingState.isProcessed(3600),"retry same bar");
   test.Attempt(3600,3600,3641);
   Check(!events.Contains("alert"),"no duplicate after restore");
   test.alertController.restoreFailed=true;
   test.Attempt(7200,7200,7201);
   test.alertController.restoreFailed=false;test.alertController.duringRestore=10800;
   test.Attempt(7200,7200,7221);
   Check(!events.Contains("alert") && !test.barProcessingState.isProcessed(7200),"switch during DB access");
   test.alertController.duringRestore=afterDraw=-1;
   test.Attempt(10800,10800,10801);
   Check(test.barProcessingState.isProcessed(10800) && events.FindAll(x=>x=="alert").Count==1,
      "do not replay the previous bar");
  }
 }
 static void CheckDeferred(){
  ready=analysisOk=true;gap=waiting=expired=false;afterDraw=-1;
  var regular=new Fixture();regular.marketContext.timeFrame=1;regular.config.useIndicatorDirectionCorrection=true;
  DrawChartActivity.background=true;regular.Attempt(1200,1200,1201);
  Check(DrawChartActivity.reserved==1200 && DrawChartActivity.request==regularWaveNewBar && events.Contains("alert") && !events.Contains("draw")
    && events.Contains("completeDraw") && regular.barProcessingState.isProcessed(1200),"queue waves only after judgment");
  regular.Attempt(1200,1200,1216);
  Check(DrawChartActivity.reserved==1200 && DrawChartActivity.request==regularWaveSameBar && !events.Contains("alert") && !events.Contains("draw"),"only repeat drawing queued");
  DrawChartActivity.background=false;regular.Attempt(1200,1200,1231);
  Check(DrawChartActivity.reserved==0 && !events.Contains("alert") && events.Contains("draw"),"next analysis supersedes reservation");
  foreach(bool correction in new[]{false,true}){
   var test=new Fixture();test.config.useIndicatorDirectionCorrection=correction;test.alertController.correct=true;
   test.deferFallback=true;
   events.Clear();timeReads=0;startBar=endBar=1200;now=1201;
   test.execute(analysisCalculateFallback,true);
   Check(events.Contains("alert") && !events.Contains("draw") && !events.Contains("completeDraw")
    && test.barProcessingState.getLastProcessedTime()==1200 && test.pendingDrawBar==1200,"decision saved before display");
   test.deferFallback=false;
   test.tick=999;test.flushFallbackDraw(false,1200);
   Check(!events.Contains("draw"),"wait for another tick");
   test.tick=1000;test.flushFallbackDraw(false,1200);test.flushFallbackDraw(true,0);
   Check(events.FindAll(x=>x=="draw").Count==1 && events.FindAll(x=>x=="alert").Count==1
    && events.Contains("completeDraw") && events.Contains("select")==correction,"one delayed draw with correction");
   Check(events.Contains("recoveryDraw") && !test.chartController.recovery,"tick recovery is scoped");
   test.pendingDrawBar=1200;test.pendingDrawTick=1000;events.Clear();test.flushFallbackDraw(true,0);
   Check(events.Contains("draw") && !events.Contains("alert"),"timer resumes immediately");
   Check(events.Contains("recoveryDraw") && !test.chartController.recovery,"timer recovery is scoped");
   DrawChartActivity.background=true;test.pendingDrawBar=1200;events.Clear();test.tick=2000;
   test.flushFallbackDraw(true,0);test.flushFallbackDraw(false,1200);
   Check(test.pendingDrawBar==1200 && !events.Contains("draw"),"background spread");
   test.tick=2478;test.flushFallbackDraw(true,0);test.flushFallbackDraw(true,0);
   Check(test.pendingDrawBar==0 && events.FindAll(x=>x=="draw").Count==1,"bounded recovery");
   DrawSyncPolicy.shift=1;test.pendingDrawBar=1200;test.pendingDrawTick=2500;events.Clear();
   test.tick=2649;test.flushFallbackDraw(true,0);
   Check(test.pendingDrawBar==1200 && !events.Contains("draw"),"terminal offset lower bound");
   test.tick=2650;test.flushFallbackDraw(true,0);
   Check(test.pendingDrawBar==0 && events.Contains("draw"),"same chart on another terminal resumes in its own slot");
   DrawSyncPolicy.shift=0;
   DrawChartActivity.background=false;
   test.pendingDrawBar=1200;events.Clear();test.tick=2000;test.flushFallbackDraw(false,1260);
   Check(!events.Contains("draw") && test.pendingDrawBar==0,"expired display discarded");
   test.pendingDrawBar=1200;events.Clear();timeReads=0;test.execute(analysisTimer,true);test.flushFallbackDraw(true,0);
   Check(events.FindAll(x=>x=="draw").Count==1 && test.pendingDrawBar==0 && !events.Contains("alert"),"new analysis supersedes queued draw");
  }
 }
 static void CheckCorrection(){
  ready=analysisOk=true;gap=waiting=expired=false;afterDraw=-1;
  var test=new Fixture();test.config.useIndicatorDirectionCorrection=true;test.alertController.correct=true;
  test.Attempt(1200,1200,1201);
  Check(events.FindAll(x=>x=="capture").Count==1 && events.IndexOf("capture")<events.IndexOf("alert")
    && events.IndexOf("alert")<events.IndexOf("select")
    && events.IndexOf("select")<events.IndexOf("draw") && events.Contains("retain")
    && events.FindAll(x=>x=="draw").Count==1 && events.FindAll(x=>x=="analyze").Count==1,"decision before one draw");
  for(int i=0;i<100;i++){
   test.Attempt(1200,1200,1205+i);
   Check(test.chartController.correctionBar==1200 && !events.Contains("alert") && !events.Contains("retain")
     && events.FindAll(x=>x=="draw").Count==1,"no repeated decision or additional draw in bar");
  }
  test.alertController.correct=false;test.Attempt(1500,1500,1501);
  Check(test.chartController.correctionBar==0 && events.IndexOf("clearChart")<events.IndexOf("releaseOriginal")
   && events.IndexOf("releaseOriginal")<events.IndexOf("alert") && events.Contains("draw"),"expire before next judgment");
  test.alertController.correct=true;test.alertController.roll=true;test.Attempt(1800,1800,1801);
  Check(events.Contains("clearPanel")&&!events.Contains("retain")&&!events.Contains("select"),"bar expired during decision");
  afterDraw=-1;test.alertController.roll=false;test.Attempt(2100,2100,2101);
  analysisOk=false;test.Attempt(2100,2100,2102);analysisOk=true;
  Check(events.Contains("releaseOriginal")&&test.chartController.correctionBar==0&&test.elliotPanel.comparisonInvalidations==1,"failure releases display");
  test.Attempt(2400,2400,2401);
  Check(test.chartController.correctionBar==2400 && events.Contains("retain"),"recover on next bar");
  test.Attempt(2700,2700,2701);
  Check(test.chartController.correctionBar==2700 && events.FindAll(x=>x=="releaseOriginal").Count==1
   && events.IndexOf("clearChart")>=0 && events.IndexOf("clearChart")<events.IndexOf("releaseOriginal")
   && events.IndexOf("releaseOriginal")<events.IndexOf("retain") && events.IndexOf("retain")<events.IndexOf("select")
   && events.FindAll(x=>x=="draw").Count==1,"consecutive corrections release before rebind");
  events.Clear();
  Check(!test.expireChartCorrection(2700) && !test.expireChartCorrection(0) && events.Count==0,"same bar retains comparison");
  Check(test.expireChartCorrection(3000) && string.Join(",",events)=="clearChart,releaseOriginal,draw",
   "expiry restores live only after detaching the chart");
  events.Clear();
  Check(!test.expireChartCorrection(3000) && !test.releaseChartCorrection(false) && events.Count==0
   && test.elliotPanel.comparisonInvalidations==2,
   "expiry is idempotent");
  test.Attempt(3300,3300,3301);
  ready=false;events.Clear();timeReads=0;
  test.execute(analysisTimer);
  Check(test.chartController.correctionBar==3300 && !events.Contains("releaseOriginal")
   && test.elliotPanel.comparisonInvalidations==2,"same-bar history wait preserves correction");
  startBar=endBar=3600;now=3601;events.Clear();timeReads=0;
  test.execute(analysisTimer);
  Check(test.chartController.correctionBar==0 && test.elliotPanel.comparisonInvalidations==3
   && events.Contains("releaseOriginal") && !events.Contains("alert"),"new bar expires while history is pending");
  ready=true;test.Attempt(3600,3600,3602);events.Clear();
  Check(test.releaseChartCorrection(false) && string.Join(",",events)=="clearChart,releaseOriginal",
   "shutdown detaches without repaint");
  test.chartController=null;
  Check(!test.releaseChartCorrection(false),"partial initialization skips chart release");
 }
 static void CheckDrawSwitch(){
  ready=analysisOk=true;gap=waiting=expired=false;
  foreach(int frame in new[]{1,5,15,16385}){
   foreach(bool live in new[]{true,false}){
    foreach(long changed in new long[]{0,1260}){
     var test=new Fixture();test.marketContext.timeFrame=frame;test.timerMode=live;
     afterDraw=changed;
     test.Attempt(1200,1200,1201);
     Check(events.Contains("draw") && !events.Contains("csv") && !events.Contains("alert")
       && test.capturedOutcome==analysisBarChanged && test.barProcessingState.getLastProcessedTime()==0,
       "bar switched or missing during draw");
     Check(test.analysisSchedule.retries==(live && frame==1?1:0),"retry only live M1 immediately");
     afterDraw=-1;
     long next=frame==5?1500:1260;test.Attempt(next,next,next+1);
     Check(events.Contains("alert") && test.barProcessingState.isProcessed(next),"next bar after draw switch");
    }
   }
  }
 }
 static void CheckBarSwitch(){
  foreach(int frame in new[]{5,15,16385}){
   foreach(bool live in new[]{true,false}){
    var test=new Fixture();test.marketContext.timeFrame=frame;test.timerMode=live;
    ready=analysisOk=true;gap=waiting=expired=false;
    test.Attempt(3600,7200,7200);
    Check(!events.Contains("draw") && !events.Contains("alert") && !events.Contains("csv")
      && test.capturedOutcome==analysisBarChanged && test.barProcessingState.getLastProcessedTime()==0,
      "bar switch without rank gap must not consume new bar");
    Check(test.analysisSchedule.retries==0,"no M1 retry on higher timeframe");
    test.Attempt(7200,7200,7201);
    Check(test.barProcessingState.isProcessed(7200) && events.Contains("alert") && events.Contains("csv")!=live,
      "analyze new bar on next attempt");
    test.Attempt(7200,7200,7202);
    Check(!events.Contains("alert") && !events.Contains("csv"),"new bar fires once");
   }
  }
 }
 static void CheckM1Retry(){
  foreach(ElliotUpdateResult result in Enum.GetValues(typeof(ElliotUpdateResult))){
   bool retry=result==ElliotUpdateResult.updateRankDataWaiting || result==ElliotUpdateResult.updateRankRefreshWaiting
    || result==ElliotUpdateResult.updateCorrectionWaiting;
   bool success=result==ElliotUpdateResult.updateNormal || result==ElliotUpdateResult.updateNewBar;
   bool pending=result==ElliotUpdateResult.updatePreparing || result==ElliotUpdateResult.updateRetry;
   bool processed=result==ElliotUpdateResult.updateNewBar || result==ElliotUpdateResult.updateRankExpired;
   Check(ElliotUpdateStatus.isSuccess(result)==success,"success: "+result);
   Check(ElliotUpdateStatus.isAnalysisPending(result)==pending,"pending: "+result);
   Check(ElliotUpdateStatus.shouldMarkProcessed(result)==processed,"processed: "+result);
   Check(ElliotUpdateStatus.shouldRetryM1(result)==retry,"retry decision: "+result);
  }
  ready=analysisOk=true;gap=waiting=expired=false;
  var test=new Fixture();test.marketContext.timeFrame=1;
  var ranks=test.currencyStrengthController.info;
  ranks.ready=false;test.Attempt(1200,1200,1201);
  Check(!events.Contains("alert") && events.Contains("status:False:順位データ待ち") &&
   test.barProcessingState.getLastProcessedTime()==0 && test.analysisSchedule.retries==1,"missing M1 ranks wait");
  Check(test.analysisSchedule.observed==1200,"timer marks the M1 bar before waiting for ranks");
  ranks.ready=true;ranks.targetM5BarTime=900;test.Attempt(1200,1200,1206);
  Check(!events.Contains("alert") && test.analysisSchedule.retries==2,"stale ranks wait");
  ranks.targetM5BarTime=1200;test.alertController.pending=true;test.Attempt(1200,1200,1211);
  Check(events.Contains("alert") && string.Join(",",events).EndsWith("completeDraw,release,status:False:補正待ち,endFail") &&
   test.barProcessingState.getLastProcessedTime()==0 && test.analysisSchedule.retries==3,"correction waits");
  test.alertController.pending=false;test.Attempt(1200,1200,1216);
  Check(events.Contains("alert") && test.barProcessingState.isProcessed(1200),"recovered on same bar");
  test.idleAnalysis.allow=true;test.Attempt(1200,1200,1231);
  Check(!events.Contains("analyze") && events.Contains("strength") && events.Contains("capture")
   && test.chartController.reused && events.Contains("draw") && events.Contains("completeDraw"),"reuse keeps rank and drawing work");
  Check(!events.Contains("alert") && test.analysisSchedule.retries==3,"no duplicate after recovery");
  test.Attempt(1200,1260,1259);
  Check(!test.idleAnalysis.allow && !events.Contains("alert") && !events.Contains("draw")
   && test.barProcessingState.isProcessed(1200),"never use old waves on a new bar");
  test.idleAnalysis.allow=true;test.Attempt(1260,1320,1320);
  Check(events.Contains("analyze"),"unprocessed bar always analyzed");
  Check(!events.Contains("alert") && test.analysisSchedule.retries==4,"bar changed during analysis");
  test.Attempt(1320,1320,1325);
  Check(!test.chartController.reused && events.Contains("alert") && test.barProcessingState.isProcessed(1320),"new bar within same M5");
  Check(test.barDiagnostics.previous==1200 && test.barDiagnostics.current==1320,"observe before commit");
  var boundary=new Fixture();boundary.marketContext.timeFrame=1;
  boundary.currencyStrengthController.info.targetM5BarTime=1200;
  boundary.currencyStrengthController.info.ready=true;
  var early=new Fixture();early.marketContext.timeFrame=1;
  server=1319;early.Attempt(1320,1320,1325);
  Check(!events.Contains("alert") && early.analysisSchedule.retries==1 &&
   !early.barProcessingState.isProcessed(1320),"server before M1 start must wait");
  server=1379;boundary.Attempt(1320,1320,1325);
  Check(events.Contains("alert"),"server time at 59 seconds remains eligible");
  server=1440;boundary.Attempt(1380,1380,1385);
  Check(events.Contains("status:False:M1期限切れ（初回検知時）"),"M1 expiry detail reaches chart");
  Check(boundary.barDiagnostics.started==1380 && boundary.barDiagnostics.decided==1440,"log uses decision clock");
  Check(!events.Contains("alert") && boundary.barProcessingState.isProcessed(1380)
    && boundary.analysisSchedule.retries==0,"server time at 60 seconds expires the bar");
  server=1501;int retries=test.analysisSchedule.retries;test.Attempt(1440,1440,1445);server=0;
  Check(!events.Contains("alert") && test.analysisSchedule.retries==retries && test.barProcessingState.isProcessed(1440),
   "stale quotes cannot consume first signal or retry forever");
  test.Attempt(1500,1500,1506);Check(!events.Contains("alert"),"new M5 cannot use old ranks");
  ranks.targetM5BarTime=1500;test.Attempt(1500,1500,1511);
  Check(events.Contains("alert") && test.barProcessingState.isProcessed(1500),"fresh M5 accepted");
  ranks.ready=false;test.analysisController.data.isCurrencyStrengthEntryFilterEnabled=false;
  test.Attempt(1560,1560,1561);Check(test.barProcessingState.isProcessed(1560),"filter off skips wait");
  test.timerMode=false;test.analysisController.data.isCurrencyStrengthEntryFilterEnabled=true;test.alertController.pending=true;
  int traceCalls=test.barDiagnostics.calls;
  test.Attempt(1620,1620,1621);Check(test.barProcessingState.isProcessed(1620) && events.Contains("csv"),"tester unchanged");
  Check(test.barDiagnostics.calls==traceCalls,"no tester bar diagnostics");
 }
 static void CheckM5Retry(){
  var test=new Fixture();test.marketContext.timeFrame=5;test.autoM5Ranks=false;
  var ranks=test.currencyStrengthController.info;
  ranks.targetM5BarTime=1800;ranks.longReady=false;
  test.Attempt(1800,1800,1801);
  Check(!events.Contains("alert") && test.analysisSchedule.retries==1,"M5 needs long-medium ranks");
  ranks.longReady=true;ranks.ready=false;test.Attempt(1800,1800,1806);
  Check(!events.Contains("alert") && test.analysisSchedule.retries==2,"M5 needs medium-short ranks");
  ranks.ready=true;ranks.targetM5BarTime=1500;test.Attempt(1800,1800,1811);
  Check(!events.Contains("alert") && test.analysisSchedule.retries==3,"M5 stale target");
  ranks.targetM5BarTime=2100;test.Attempt(1800,1800,1816);
  Check(!events.Contains("alert") && test.analysisSchedule.retries==4,"M5 future target");
  ranks.targetM5BarTime=1800;test.alertController.pending=true;test.Attempt(1800,1800,1861);
  Check(events.Contains("alert") && !test.barProcessingState.isProcessed(1800)
    && test.analysisSchedule.retries==5,"M5 correction can wait past 60 seconds");
  test.alertController.pending=false;test.Attempt(1800,1800,2099);
  Check(events.Contains("alert") && test.barProcessingState.isProcessed(1800),"M5 recovers at 299 seconds");
  test.Attempt(1800,1800,2099);
  Check(!events.Contains("alert") && test.analysisSchedule.retries==5,"M5 no duplicate after recovery");
  ranks.targetM5BarTime=2100;server=2400;test.Attempt(2100,2100,2311);server=0;
  Check(!events.Contains("alert") && test.barProcessingState.isProcessed(2100)
    && test.analysisSchedule.retries==5,"expired M5 cannot consume signal");
  test.analysisController.data.isCurrencyStrengthEntryFilterEnabled=false;test.Attempt(2400,2400,2401);
  Check(events.Contains("alert") && test.barProcessingState.isProcessed(2400),"M5 filter disabled");
  test.timerMode=false;test.analysisController.data.isCurrencyStrengthEntryFilterEnabled=true;
  test.alertController.pending=true;test.Attempt(2700,2700,2701);
  Check(events.Contains("csv") && events.Contains("alert") && test.barProcessingState.isProcessed(2700)
    && test.analysisSchedule.retries==5,"M5 tester unchanged");
 }
 public static string Run(){
  CheckRestoreRetry();
  CheckDeferred();
  CheckCorrection();
  CheckDrawSwitch();
  CheckBarSwitch();
  CheckM1Retry();
  CheckM5Retry();
  for(int i=0;i<=17;i++)new Fixture().RunCase(i);
  Check(tickReads==0,"disabled debug skips clock reads");
  var debugCase=new Fixture();debugCase.logger.enabled=true;debugCase.RunCase(0);
  Check(tickReads==2 && events.IndexOf("debugStart")>=0 && events.IndexOf("debugStart")<events.IndexOf("prepare")
    && events.IndexOf("debugEnd")>events.IndexOf("draw") && events.IndexOf("debugElapsed")>events.IndexOf("debugEnd")
    && events.IndexOf("debugElapsed")<events.IndexOf("alert"),"debug boundaries");
  foreach(int failed in new[]{4,5,6}){
   tickReads=0;debugCase=new Fixture();debugCase.logger.enabled=true;debugCase.RunCase(failed);
   Check(tickReads==1 && events.Contains("debugStart") && !events.Contains("debugEnd")
    && !events.Contains("debugElapsed"),"incomplete update logs start only");
  }
  var expiredCase=new Fixture();expiredCase.RunCase(11);events.Clear();timeReads=0;expired=false;
  expiredCase.execute(analysisTimer,true);Check(!events.Contains("alert") && !events.Contains("defer"),"expired bar stays consumed");
  expiredCase.analysisState.reset();
  Check(expiredCase.analysisState.gapRequirements.resets==1 && expiredCase.analysisState.strengthWait.resets==1
    && expiredCase.analysisState.diagnostics.resets==1,"reset clears rank requirements, pending wait and diagnostics once");
  Check(expiredCase.barProcessingState.getLastProcessedTime()==0,"reset clears processed time");
  events.Clear();timeReads=0;expiredCase.execute(analysisTimer,true);Check(events.Contains("alert"),"same bar allowed after reset");
  var test=new Fixture();test.RunCase(5);events.Clear();timeReads=0;analysisOk=true;
  test.execute(analysisTimer,true);Check(events.Contains("alert") && !events.Contains("readiness") && test.barProcessingState.getLastProcessedTime()==1200,"same-bar retry and readiness forwarding");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
