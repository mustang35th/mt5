"""Exercise fixed M5 wait targets and controller handling of expiry."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.elliot_controller_fixture import delegate, new_bar_methods
from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, m5_bar_time_fixture, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def adapt(source):
    return syntax(source).replace('ENUM_CURRENCY_STRENGTH_WAIT_RESULT', 'int')


def fixture():
    state = (DIRECTORY / 'Strength/CurrencyStrengthWaitState.mqh').read_text(encoding='utf-8-sig')
    constants = re.findall(r'(CURRENCY_STRENGTH_WAIT_\w+) = (\d+)', state)
    source = 'using System;\n' + m5_bar_time_fixture() + 'public class Api {\n'
    source += ''.join('public const int ' + name + '=' + value + ';\n' for name, value in constants)
    source += r'''
 public static long now;public static int clockReads;
 public static long TimeCurrent(){clockReads++;return now;}
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
}
public class GapInfo {public bool enabled=true,waiting;public long targetM5BarTime;public int direction;}
public class CurrencyStrengthExecutionInfo {
 public long targetM5BarTime;
 public GapInfo longMediumGapDirection=new GapInfo(),mediumShortGapDirection=new GapInfo();
}
public class Requirements {public bool longMediumEnabled=true,mediumShortEnabled=true;}
public class CurrencyStrengthWaitState:Api {
 long gapWaitingChartBarTime,gapWaitingM5BarTime;
'''
    source += 'public CurrencyStrengthWaitState(){' + adapt(method(state, 'CurrencyStrengthWaitState')) + '}\n'
    source += 'static bool isGapReady(bool fromEnabled,GapInfo fromGap,long fromM5BarTime){' + adapt(method(state, 'isGapReady')) + '}\n'
    for match in re.finditer(r'^    (static datetime|void|ENUM_CURRENCY_STRENGTH_WAIT_RESULT) (\w+)\(([^)]*)\)\s*\{', state, re.M):
        # The common extractor supports primitive return types; map this enum only.
        mapped = state.replace('ENUM_CURRENCY_STRENGTH_WAIT_RESULT evaluate(', 'int evaluate(')
        source += 'public ' + adapt(match[0].strip()) + adapt(method(mapped, match[2])) + '}\n'
    source += '}\npublic class Fixture:Api {\n'
    source += r'''
 CurrencyStrengthWaitState currencyStrengthWaitState=new CurrencyStrengthWaitState();
 Requirements gapRequirements=new Requirements();
 CurrencyStrengthExecutionInfo Info(long time){
  var info=new CurrencyStrengthExecutionInfo();info.targetM5BarTime=time;
  info.longMediumGapDirection.targetM5BarTime=time;info.mediumShortGapDirection.targetM5BarTime=time;return info;
 }
 int evaluateWait(long bar,long m5,CurrencyStrengthExecutionInfo info){
  return currencyStrengthWaitState.evaluate(bar,m5,info,gapRequirements.longMediumEnabled,gapRequirements.mediumShortEnabled);
 }
 public string Lifecycle(){
  Check(!M5BarTime.isBarTime(0) && !M5BarTime.isBarTime(1799) && M5BarTime.isBarTime(1800)
   && M5BarTime.getPreviousBarTime(1800)==1500 && M5BarTime.getPreviousBarTime(300)==0,"exact M5 boundaries");
  Check(CurrencyStrengthWaitState.getM5BarTime(0)==0 && CurrencyStrengthWaitState.getM5BarTime(1799)==1500
   && CurrencyStrengthWaitState.getM5BarTime(1800)==1800 && CurrencyStrengthWaitState.getM5BarTime(1801)==1800,
   "M5 boundary before, at and after the new bar");
  var info=Info(1800);info.longMediumGapDirection.waiting=true;
  currencyStrengthWaitState.prepare(true,1800,0,info);
  Check(evaluateWait(1800,1800,info)==CURRENCY_STRENGTH_WAIT_PENDING,"same M5 pending");
  info.longMediumGapDirection.waiting=false;
  Check(evaluateWait(1800,1800,info)==CURRENCY_STRENGTH_WAIT_READY,"data arrives within fixed slot");
  // READY clears the target; a fresh preparation can use a different M5.
  info=Info(2100);currencyStrengthWaitState.prepare(true,1800,0,info);
  Check(evaluateWait(1800,2100,info)==CURRENCY_STRENGTH_WAIT_READY,"ready resets fixed target");
  info=Info(1800);currencyStrengthWaitState.prepare(true,1800,0,info);
  // Analysis fails before evaluate; its next attempt must keep the first target.
  info=Info(2100);currencyStrengthWaitState.prepare(true,1800,0,info);
  Check(evaluateWait(1800,2100,info)==CURRENCY_STRENGTH_WAIT_EXPIRED,"retry cannot shift target after analysis failure");
  info=Info(2700);currencyStrengthWaitState.prepare(true,2700,1800,info);
  Check(evaluateWait(2700,2700,info)==CURRENCY_STRENGTH_WAIT_READY,"next chart bar starts normally");
  currencyStrengthWaitState.prepare(true,2700,1800,info);
  info=Info(2400);Check(evaluateWait(2700,2400,info)==CURRENCY_STRENGTH_WAIT_EXPIRED,"changed M5 including rewind expires");
  currencyStrengthWaitState.prepare(true,3600,2700,Info(3600));
  Check(evaluateWait(4500,4500,Info(4500))==CURRENCY_STRENGTH_WAIT_READY,"different chart bar discards old wait without expiry");
  currencyStrengthWaitState.prepare(true,4500,2700,Info(4500));
  currencyStrengthWaitState.reset();currencyStrengthWaitState.reset();
  Check(evaluateWait(4500,4800,Info(4800))==CURRENCY_STRENGTH_WAIT_READY,"reset clears pinned M5");
  clockReads=0;now=2099;currencyStrengthWaitState.prepare(true,5400,0,Info(0));
  Check(clockReads==1 && evaluateWait(5400,1800,Info(1800))==CURRENCY_STRENGTH_WAIT_READY,"clock fallback floors M5");
  now=0;currencyStrengthWaitState.prepare(true,5499,0,Info(0));
  Check(evaluateWait(5499,5400,Info(5400))==CURRENCY_STRENGTH_WAIT_READY,"chart-time fallback floors M5");
  clockReads=0;currencyStrengthWaitState.prepare(true,6000,0,Info(6299));
  Check(clockReads==0 && evaluateWait(6000,6000,Info(6000))==CURRENCY_STRENGTH_WAIT_READY,"execution target has priority and floors M5");
  currencyStrengthWaitState.prepare(false,6300,0,Info(0));
  currencyStrengthWaitState.prepare(true,6300,6300,Info(0));
  Check(clockReads==0 && evaluateWait(6300,6600,Info(6600))==CURRENCY_STRENGTH_WAIT_READY,"disabled and already-processed preparation do not pin or read clock");
  return "PASS wait lifecycle";
 }
 public string Readiness(){
  for(int mask=0;mask<4;mask++){
   gapRequirements.longMediumEnabled=(mask&1)!=0;gapRequirements.mediumShortEnabled=(mask&2)!=0;
   for(int fault=0;fault<7;fault++){
    currencyStrengthWaitState.reset();var info=Info(1800);
    if(fault==1)info.longMediumGapDirection.waiting=true;
    if(fault==2)info.longMediumGapDirection.enabled=false;
    if(fault==3)info.longMediumGapDirection.targetM5BarTime=1500;
    if(fault==4)info.mediumShortGapDirection.waiting=true;
    if(fault==5)info.mediumShortGapDirection.enabled=false;
    if(fault==6)info.mediumShortGapDirection.targetM5BarTime=1500;
    bool expected=(fault>=1 && fault<=3 && gapRequirements.longMediumEnabled) || (fault>=4 && gapRequirements.mediumShortEnabled);
    Check((evaluateWait(1800,1800,info)==CURRENCY_STRENGTH_WAIT_PENDING)==expected,"only enabled period readiness gates judgment");
   }
  }
  currencyStrengthWaitState.reset();gapRequirements.longMediumEnabled=gapRequirements.mediumShortEnabled=false;
  Check(evaluateWait(1800,1800,Info(1500))==CURRENCY_STRENGTH_WAIT_PENDING,"execution target must match even with no period enabled");
  currencyStrengthWaitState.reset();gapRequirements.longMediumEnabled=gapRequirements.mediumShortEnabled=true;
  var ready=Info(1800);ready.longMediumGapDirection.direction=0;ready.mediumShortGapDirection.direction=-1;
  Check(evaluateWait(1800,1800,ready)==CURRENCY_STRENGTH_WAIT_READY,"unknown or opposite direction proceeds to normal judgment");
  return "PASS wait readiness";
 }
}
'''
    return source


class CurrencyStrengthWaitStateTests(unittest.TestCase):
    def test_pinned_target_expiry_fallbacks_and_period_readiness(self):
        output = run_csharp(fixture(), '(New-Object Fixture).Lifecycle(); (New-Object Fixture).Readiness()')
        self.assertIn('PASS wait lifecycle', output)
        self.assertIn('PASS wait readiness', output)

    def test_controller_preserves_analysis_boundaries_and_reset_lifecycle(self):
        source = (DIRECTORY / 'ZigZagElliotController.mqh').read_text(encoding='utf-8-sig')
        controller = source + (DIRECTORY / 'Chart/ZigZagElliotChartLifecycle.mqh').read_text(encoding='utf-8-sig')
        source = (DIRECTORY / 'Analysis/ElliotAnalysisExecutor.mqh').read_text(encoding='utf-8-sig')
        state_source = (DIRECTORY / 'Analysis/ElliotAnalysisBarState.mqh').read_text(encoding='utf-8-sig')
        state_source = state_source.replace('ElliotUpdateResult resolveBar', 'int resolveBar')
        entry = method(source, 'executeAnalysis')
        self.assertEqual(entry.count('this.analysisState.prepareStrength(update);'), 1)
        entry = entry.replace('this.analysisState.prepareStrength(update);', method(state_source, 'prepareStrength'))
        self.assertLess(entry.index('this.prepareAnalysisUpdate('), entry.index('this.strengthWait.prepare('))
        self.assertLess(entry.index('this.analyzeAndDrawUpdate('), entry.index('this.processAnalyzedBar('))
        mapped = source.replace('ElliotUpdateResult process', 'int process')
        bar = method(mapped, 'processAnalyzedBar')
        self.assertEqual(bar.count('this.analysisState.resolveBar(fromUpdate, requireRanks)'), 1)
        bar = bar.replace('this.analysisState.resolveBar(fromUpdate, requireRanks)', method(state_source, 'resolveBar'))
        self.assertIn('result = this.processNewBar(elliotAll, fromUpdate.methodName, retryCorrection);', bar)
        self.assertNotIn('fromStrengthBatch', bar)
        bar_methods = new_bar_methods(source)
        bar = bar.replace('this.processNewBar(', bar_methods['processNewBar'])
        self.assertLess(bar.index('ElliotBarDecision::resolve('), bar.index('this.analysisController.writeCsv()'))
        self.assertLess(bar.index('this.analysisController.writeCsv()'), bar.index('this.executeNewBarAlert('))
        self.assertNotIn('bars.finish(', bar)
        finish = method(source, 'finishAnalysisUpdate')
        self.assertLess(finish.index('ElliotAnalysisCompletion::finishBar('), finish.index('this.completeAnalysisDraw('))
        apply = delegate(finish, 'ElliotAnalysisCompletion', 'finishBar')
        self.assertLess(apply.index('this.analysisSchedule.requestM1Retry('), apply.index('this.analysisState.diagnostics.recordDecision('))
        self.assertLess(apply.index('this.analysisState.diagnostics.recordDecision('), apply.index('this.analysisState.bars.finish(fromUpdate.endBarTime, fromResult);'))
        decision = (DIRECTORY / 'Analysis/ElliotBarDecision.mqh').read_text(encoding='utf-8-sig')
        mapped_decision = decision.replace('ElliotUpdateResult resolve', 'int resolve')
        resolve = method(mapped_decision, 'resolve')
        self.assertLess(resolve.index('if (fromProcessed)'), resolve.index('resolveLiveM1('))
        self.assertLess(resolve.index('resolveLiveM1('), resolve.index('fromRequirements.needsWait()'))
        self.assertLess(resolve.index('fromRequirements.needsWait()'), resolve.index('resolveGapWait('))
        for step in ('resolveLiveM1', 'resolveM1Window', 'resolveGapWait'):
            resolve = resolve.replace(step + '(', method(mapped_decision, step))
        self.assertNotIn('finishAnalysisUpdate', resolve)
        self.assertNotIn('this.finishAnalysisUpdate(', bar)
        self.assertEqual(entry.count('this.finishAnalysisUpdate('), 1)
        self.assertLess(entry.index('this.processAnalyzedBar('), entry.index('this.finishAnalysisUpdate('))
        bar = bar.replace('ElliotBarDecision::resolve(', resolve)
        bar = bar.replace('this.executeNewBarAlert(', bar_methods['executeNewBarAlert'])
        update = method(source, 'analyzeAndDrawUpdate')
        self.assertEqual(update.count('this.runWaveAnalysis(fromUpdate.executionInfo)'), 1)
        execute = entry + update.replace('this.runWaveAnalysis(fromUpdate.executionInfo)', method(source, 'runWaveAnalysis')) + bar
        prepare = execute.index('this.strengthWait.prepare(')
        analyze = execute.index('this.analysisController.analyze(')
        changed = execute.index('if (fromStartBarTime != fromCurrentBarTime')
        rank = execute.index('ZigZagElliotEntryRanks::hasRanksAt(')
        self.assertLess(changed, rank)
        defer = execute.index('fromWaitState.evaluate(')
        alert = execute.index('this.alertController.executeWithResult(')
        self.assertLess(prepare, analyze)
        self.assertLess(analyze, changed)
        self.assertLess(changed, defer)
        self.assertLess(defer, execute.index('this.analysisController.writeCsv()'))
        self.assertLess(defer, alert)
        self.assertIn('fromExecutionInfo.targetM5BarTime != evaluationM5Time', execute[changed:defer])
        self.assertNotIn('bars.finish(', execute[analyze:defer])
        reset = method(controller, 'resetRuntimeState')
        self.assertEqual(reset.count('this.analysisState.reset();'), 1)
        state_reset = method(state_source, 'reset')
        for state in ('bars', 'diagnostics', 'gapRequirements', 'strengthWait'):
            self.assertEqual(state_reset.count(f'this.{state}.reset();'), 1)
        for state in ('updateTimingStats', 'timingDiagnostics', 'eventTiming'):
            self.assertEqual(reset.count(f'this.{state}.reset();'), 1)
        self.assertIn('this.normalTimerEvent = false;', reset)
        self.assertEqual(reset.count('this.analysisSchedule.reset(fromIntervalSeconds);'), 1)
        self.assertLess(reset.index('this.analysisSchedule.reset('), reset.index('this.updateTimingStats.reset()'))
        self.assertNotIn('historyReadiness', reset)
        initialize = method(controller, 'initialize')
        self.assertEqual(initialize.count('this.initializeRuntime();'), 1)
        self.assertLess(initialize.index('this.initializeRuntime();'), initialize.index('this.prepareInitialization('))
        self.assertEqual(method(controller, 'ZigZagElliotController').strip(), 'this.initializeDefaults();')
        for name in ('initializeDefaults', 'initializeRuntime', 'destroy'):
            body = method(controller, name)
            interval = 'this.analysisSchedule.getIntervalSeconds()' if name == 'destroy' else 'ZZE_DEFAULT_ANALYSIS_SECONDS'
            call = f'this.resetRuntimeState({interval});'
            self.assertEqual(body.count(call), 1)
            if name != 'initializeRuntime':
                self.assertLess(body.index(call), body.index('this.historyReadiness.reset();'))
            else:
                self.assertNotIn('historyReadiness.reset()', body)


if __name__ == '__main__':
    unittest.main()
