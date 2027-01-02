"""Exercise production Monitor evaluation timing, retry and completion state."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, m5_bar_time_fixture, method, run_csharp


MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def state_class():
    source = (MONITOR / 'Evaluation/ZigZagElliotMonitorEvaluationState.mqh').read_text(encoding='utf-8-sig')
    fields = re.findall(r'^    (datetime|ulong) (\w+);', source, re.M)
    result = m5_bar_time_fixture() + 'public class EvaluationState {\n'
    result += ''.join(syntax(kind) + ' ' + name + ';\n' for kind, name in fields)
    result += 'public EvaluationState(){' + syntax(method(source, 'ZigZagElliotMonitorEvaluationState')) + '}\n'
    for match in re.finditer(r'^    (void|bool|datetime) (\w+)\(([^)]*)\)\s*(?:const\s*)?\{', source, re.M):
        result += 'public ' + syntax(match[0].strip()) + syntax(method(source, match[2])) + '}\n'
    return result + '}\n'


class MonitorEvaluationStateTests(unittest.TestCase):
    def test_retry_boundary_fixed_m5_missing_time_completion_and_reset(self):
        guard = (MONITOR / 'Evaluation/ZigZagElliotMonitorEvaluationGuard.mqh').read_text(encoding='utf-8-sig')
        evaluator = (MONITOR / 'Evaluation/ZigZagElliotMonitorEvaluator.mqh').read_text(encoding='utf-8-sig')
        state = (MONITOR / 'Scan/ZigZagElliotMonitorSymbolState.mqh').read_text(encoding='utf-8-sig')
        policy = MONITOR.parent / 'ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh'
        limits = '\n'.join(line for line in policy.read_text(encoding='utf-8-sig').splitlines()
                           if 'const double ZZE_M' in line and '_SPREAD_LIMIT_PIPS' in line)
        decision = (MONITOR.parent / 'ZigZagElliot/Analysis/ElliotBarDecision.mqh').read_text(encoding='utf-8-sig')
        rate = (ROOT / 'Include/Mstng/Util/RateUtil.mqh').read_text(encoding='utf-8-sig')
        policy_code = policy.read_text(encoding='utf-8-sig')
        # Use the actual acceptance prefix, up to the first observable evaluation-start event.
        begin = method(evaluator, 'beginEvaluation').split('        if (fromObserver != NULL)')[0]
        source = 'using System;using System.Collections.Generic;\n' + state_class() + r'''
public class Priority {public double spreadPips;}
public class Result {
 const int ZIGZAG_MONITOR_ENTRY=2;
 public bool isCurrentEntry(long fromBarTime){
'''+syntax(method((MONITOR / 'ZigZagElliotMonitorTypes.mqh').read_text(encoding='utf-8-sig'), 'isCurrentEntry'))+r'''}
 public bool completed;public long barTime,evaluatedAtSrv;public double durationMs;public int status;public Priority priority=new Priority();public void reset(){completed=false;barTime=0;}}
public class Context {public double pipSize=0.01;}

public class State {
 public Context marketContext=new Context();
 public EvaluationState evaluationState=new EvaluationState();public string symbolName="USDJPY",canonicalSymbolName="USDJPY";
 public bool displayDirty,baselineReady;public long lastAttemptBarTime,lastEntryTime=42;public int signalCount=7;public Result result=new Result();
 public void resetForMonitoring(){
'''+syntax(method(state, 'resetForMonitoring'))+r'''}
}
public class MqlTick {public double bid=150,ask=151;public long time=3600;}
public class Config {public int retrySeconds=5;}
public class Fixture {
 static int _Period=PERIOD_M1;
 class RateUtil {
  const double EMPTY_VALUE=double.MaxValue;
  public static double getPoint(Context context){return context.pipSize;}
  public static double getPipInPoints(Context context){return 1;}
  public static bool isValidQuote(MqlTick fromQuoteTick){''' + syntax(method(rate,'isValidQuote')) + r'''}
  public static bool tryQuoteSpread(Context fromMarketContext,MqlTick fromQuoteTick,ref double toSpreadPips){
   ''' + syntax(method(rate,'tryQuoteSpread')) + r'''}
 }
 int PeriodSeconds(int frame){return frame*60;}
 class ZigZagElliotEntryPolicy {
  ''' + limits + r'''
  public static double spreadLimit(int fromFrame){''' + syntax(method(policy_code, 'spreadLimit')) + r'''}
  public static bool acceptsSpread(int fromFrame,double fromSpread){''' + syntax(method(policy_code, 'acceptsSpread')) + r'''}
 }
 const int updateNewBar=1,updateRankExpired=2,updateRankRefreshWaiting=3;
 class CurrencyStrengthWaitState {public static long getM5BarTime(long time){return M5BarTime.getBarTime(time);}}
 long m1Deadline(long fromBar){''' + syntax(method(decision, 'm1Deadline')) + r'''}
 long serverNow(){''' + syntax(method(decision, 'serverNow')) + r'''}
 int resolveWindow(int fromFrame,long fromStartBarTime,long fromCurrentBarTime,long fromNow){
 ''' + syntax(method(decision.replace('ElliotUpdateResult resolveWindow','int resolveWindow'), 'resolveWindow')) + r'''}
 const int PERIOD_M1=1,PERIOD_M5=5,ZIGZAG_MONITOR_ENTRY=2;bool initialized=true;Config config=new Config();
 ulong now=1000,evaluationStartedMicros=100;long bar=3600,server=3600,m5=3600;MqlTick quote=new MqlTick();
 ulong GetTickCount64(){return now;}ulong GetMicrosecondCount(){return 2100;}long TimeCurrent(){return server;}
 long TimeTradeServer(){return server;}long iTime(string symbol,int frame,int shift){return frame==PERIOD_M1?bar:m5;}
 bool SymbolInfoTick(string symbol,MqlTick value){value.time=quote.time;value.bid=quote.bid;value.ask=quote.ask;return true;}
 static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 bool begin(State fromState){
'''+syntax(begin)+r'''return true;}
 bool finish(State fromState,Result fromResult){
'''+syntax(method(evaluator, 'finish'))+r'''}
 bool getFreshQuote(State fromState,MqlTick fromQuote){
'''+syntax(method(guard, 'getFreshQuote')).replace('ElliotBarDecision.', 'this.')+r'''}
 bool prepareAutoDisplay(State fromState,long fromBarTime){
'''+syntax(method(evaluator, 'prepareAutoDisplay')).replace('ZigZagElliotMonitorEvaluationGuard.prepareAutoDisplay(', 'checkDisplay(')+r'''}
 bool checkDisplay(State fromState,long fromBarTime){
'''+syntax(method(guard, 'prepareAutoDisplay')).replace('quote, spread)', 'quote, ref spread)').replace('ZigZagElliotMonitorEvaluationGuard.', 'this.').replace('MqlTick quote;', 'MqlTick quote = new MqlTick();')+r'''}
 public string Run(){
  var state=new State();var timing=state.evaluationState;
  Check(timing.isRetryDue(0) && !timing.isProcessed(0) && timing.getEvaluationBarTime()==0 && timing.getTargetM5BarTime()==0,"initial values");
  initialized=false;Check(!begin(state) && timing.isRetryDue(0),"uninitialized evaluator leaves state alone");initialized=true;
  Check(begin(state) && timing.getEvaluationBarTime()==3600 && timing.getTargetM5BarTime()==3600,"first M1 fixes M5");
  now=5999;Check(!begin(state) && !timing.isRetryDue(now),"before deadline skips");
  now=6000;Check(begin(state) && timing.isRetryDue(11000) && !timing.isRetryDue(10999),"deadline equality retries and advances deadline");
  now=6001;bar=3660;Check(begin(state) && timing.getTargetM5BarTime()==3600,"new M1 bypasses deadline within M5");
  now=6002;bar=3900;Check(begin(state) && timing.getTargetM5BarTime()==3900,"new M5 follows new M1");
  bar=0;now=6003;Check(!begin(state),"missing time respects retry interval");
  now=11002;Check(begin(state) && timing.getEvaluationBarTime()==3900 && timing.getTargetM5BarTime()==3900,"missing time retains target");
  Check(!timing.isRetryDue(16001) && timing.isRetryDue(16002),"missing time updates retry deadline");
  now=11003;bar=3600;Check(begin(state) && timing.getEvaluationBarTime()==3600,"different positive bar also handles rewind");
  var result=new Result{barTime=3600,completed=false};
  Check(finish(state,result) && !timing.isProcessed(3600) && result.evaluatedAtSrv==server && result.durationMs==2,"waiting preserves retry and duration");
  result.completed=true;result.barTime=0;finish(state,result);Check(!timing.isProcessed(3600),"zero time cannot complete");
  result.barTime=3600;finish(state,result);now=99999;Check(timing.isProcessed(3600) && !begin(state),"completed bars never rerun at deadline");
  Check(!timing.isRetryDue(100),"clock rewind retains original deadline semantics");
  state.lastAttemptBarTime=3600;state.baselineReady=true;state.result=result;state.resetForMonitoring();
  Check(!timing.isProcessed(3600) && timing.isRetryDue(0) && timing.getTargetM5BarTime()==0 && timing.getEvaluationBarTime()==0,"monitor reset clears all timing");
  Check(state.signalCount==7 && state.lastEntryTime==42 && !state.baselineReady && state.lastAttemptBarTime==0 && state.displayDirty,"reset preserves signals and previous entry");
  now=100;Check(begin(state),"same bar can be confirmed after reset");
  Check(getFreshQuote(state,new MqlTick()),"fresh quote reads consolidated targets");
  server=3660;Check(!getFreshQuote(state,new MqlTick()),"next M1 cannot finalize old evaluation");
  server=3600;m5=3300;Check(!getFreshQuote(state,new MqlTick()),"M5 mismatch rejects");
  m5=3600;server=3631;Check(!getFreshQuote(state,new MqlTick()),"stale quote rejects");
  server=3630;Check(getFreshQuote(state,new MqlTick()),"30-second boundary remains valid");
  state.result.completed=true;state.result.barTime=3600;state.result.status=2;quote.ask=150.03;
  initialized=false;Check(!prepareAutoDisplay(state,3600),"not initialized");initialized=true;
  Check(prepareAutoDisplay(state,3600) && Math.Abs(state.result.priority.spreadPips-3)<0.000000001,"fresh exact 3pip spread passes");
  quote.ask=double.MaxValue;Check(!prepareAutoDisplay(state,3600),"EMPTY_VALUE ask");
  quote.ask=149.99;Check(!prepareAutoDisplay(state,3600),"inverted quote");
  quote.ask=150;Check(prepareAutoDisplay(state,3600) && state.result.priority.spreadPips==0,"zero spread");
  quote.ask=150.0301;Check(!prepareAutoDisplay(state,3600),"3.01pips not rounded down to pass");
  quote.ask=150.01;server=3631;Check(!prepareAutoDisplay(state,3600),"stale winning quote rejected");
  server=3630;Check(!prepareAutoDisplay(state,3660),"old result never used for next round");
  state.result.barTime=3660;Check(!prepareAutoDisplay(state,3660),"evaluation clock must also match");
  state.result.barTime=3600;state.result.status=1;Check(!prepareAutoDisplay(state,3600),"not ENTRY excluded");
  state.result.status=2;state.result.completed=false;Check(!prepareAutoDisplay(state,3600),"incomplete excluded");
  state.result.completed=true;state.marketContext.pipSize=0;Check(!prepareAutoDisplay(state,3600),"unknown pip size not zero spread");
  state.marketContext.pipSize=0.01;quote.ask=double.NaN;Check(!prepareAutoDisplay(state,3600),"invalid quote rejected");
  _Period=PERIOD_M5;bar=3840;server=quote.time=3899;quote.ask=150.05;
  Check(prepareAutoDisplay(state,3600),"M5 allows 5 pips at final second regardless of M1");
  quote.ask=150.0501;Check(!prepareAutoDisplay(state,3600),"M5 rejects more than 5 pips");
  server=3900;Check(!getFreshQuote(state,new MqlTick()),"next M5 rejects old selection");
  _Period=PERIOD_M1;bar=3600;
  var other=new State();Check(other.evaluationState.isRetryDue(0) && other.evaluationState.getEvaluationBarTime()==0,"symbols own independent timing");
  other.symbolName="";now=100;Check(begin(other) && other.evaluationState.getEvaluationBarTime()==0,"unresolved symbol is throttled without pinning bar");
  now=5099;Check(!begin(other),"unresolved symbol waits");now=5100;Check(begin(other),"unresolved symbol retries at deadline");
  return "PASS timing lifecycle";
 }
}
'''
        self.assertIn('PASS timing lifecycle', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_progress_uses_completed_timing_and_keeps_checking_priority(self):
        progress = (MONITOR / 'Scan/ZigZagElliotMonitorProgress.mqh').read_text(encoding='utf-8-sig')
        body = syntax(method(progress, 'updateCounts')).replace('ZigZagElliotMonitorSymbolState *', 'State ')
        source = 'using System;using System.Collections.Generic;\n' + state_class() + r'''
public class Result {public long barTime;public int status;}
public class State {public string canonicalSymbolName;public long lastAttemptBarTime;public EvaluationState evaluationState=new EvaluationState();public Result result=new Result();}
public class States:List<State>{public int Total(){return Count;}public State At(int index){return this[index];}}
public class Progress {
 int _Period=1;long server=3899;
 int PeriodSeconds(int frame){return frame*60;}
 long TimeCurrent(){return server;}
 long getCurrentBarTime(){''' + syntax(method(progress, 'getCurrentBarTime')) + r'''}
 const int ZIGZAG_MONITOR_ENTRY=2,ZIGZAG_MONITOR_ERROR=3;
 long targetBarTime;string activeSymbol="";int totalCount,completedCount,waitingCount,errorCount,uncheckedCount,checkingCount,entryCount;
 void clearCounts(){
'''+syntax(method(progress, 'clearCounts'))+r'''}
 void updateCounts(States fromStates,long fromTargetBarTime){
'''+body+r'''}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public string Run(){
  Check(getCurrentBarTime()==3840,"M1 progress rolls each minute");
  _Period=5;Check(getCurrentBarTime()==3600,"M5 progress keeps one five-minute round");
  server=3900;Check(getCurrentBarTime()==3900,"new M5 round starts on boundary");
  var done=new State{canonicalSymbolName="USDJPY"};done.evaluationState.complete(true,3600);done.result.barTime=3600;done.result.status=2;
  var wait=new State{canonicalSymbolName="EURJPY",lastAttemptBarTime=3600};var error=new State{canonicalSymbolName="GBPJPY",lastAttemptBarTime=3600};error.result.status=3;
  var states=new States{done,wait,error,new State(),null};updateCounts(states,3600);
  Check(totalCount==4 && completedCount==1 && entryCount==1 && waitingCount==1 && errorCount==1 && uncheckedCount==1,"counts from shared completion state");
  activeSymbol="USDJPY";updateCounts(states,3600);Check(checkingCount==1 && completedCount==0 && entryCount==0,"checking priority");
  activeSymbol="";done.evaluationState.reset();updateCounts(states,3600);Check(completedCount==0 && uncheckedCount==2,"reset removes completion");
  updateCounts(states,0);Check(uncheckedCount==4 && completedCount==0 && waitingCount==0,"unknown target is not completed");
  return "PASS progress state";
 }
}
'''
        self.assertIn('PASS progress state', run_csharp(source, '(New-Object Progress).Run()'))


if __name__ == '__main__':
    unittest.main()
