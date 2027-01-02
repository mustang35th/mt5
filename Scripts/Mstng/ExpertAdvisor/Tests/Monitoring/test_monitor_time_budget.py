"""Execute the production Monitor loop with a fake clock and evaluator."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax
from Monitor.test_monitor_scan_cycle import scan_cycle_fixture
from Monitor.test_monitor_selection import selection_fixture, PRIORITY_API, with_chart_status

MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


class MonitorTimeBudgetTests(unittest.TestCase):
    def test_production_loop_budget_fairness_and_notifications(self):
        controller = (MONITOR / 'ZigZagElliotMonitorController.mqh').read_text(encoding='utf-8-sig')

        runner = (MONITOR / 'Scan/ZigZagElliotMonitorScanRunner.mqh').read_text(encoding='utf-8-sig')

        def controller_method(name):
            body = syntax(method(runner if name == 'runScan' else controller, name))
            body = body.replace('ZigZagElliotMonitorSymbolState *', 'ZigZagElliotMonitorSymbolState ')
            body = body.replace('evaluate(*state,', 'evaluate(state,')
            body = body.replace('*this.selectedStates', 'this.selectedStates')
            body = body.replace('__FUNCTION__', '"processNext"')
            body = body.replace('ZigZagElliotMonitorResult result;',
                                'ZigZagElliotMonitorResult result = new ZigZagElliotMonitorResult();')
            body = body.replace("(*state,", "(state,")
            return body
        applier = syntax((MONITOR / "Evaluation/ZigZagElliotMonitorResultApplier.mqh").read_text(encoding="utf-8-sig"))
        applier = applier[applier.index("class ZigZagElliotMonitorResultApplier"):applier.rindex("};") + 1]
        applier = applier.replace("public:", "").replace("static ", "public static ")
        applier = applier.replace("ResultApplier {", "ResultApplier : Api {").replace("ENUM_ZIGZAG_MONITOR_NOTIFY", "int")
        auto = syntax((MONITOR / "Chart/ZigZagElliotMonitorAutoDisplay.mqh").read_text(encoding="utf-8-sig"))
        auto = auto[auto.index("class ZigZagElliotMonitorAutoDisplay"):auto.rindex("};") + 1]
        auto = auto.replace("public:", "").replace("static bool", "public static bool")
        auto = auto.replace("CArrayObj", "States").replace("ZigZagElliotMonitorEvaluator", "Evaluator")
        auto = auto.replace("ZigZagElliotMonitorChartManager", "Charts")
        auto = auto.replace("ZigZagElliotMonitorSymbolState *", "ZigZagElliotMonitorSymbolState ")
        auto = auto.replace("prepareAutoDisplay(*selected,", "prepareAutoDisplay(selected,")
        source = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int ZIGZAG_MONITOR_ENTRY=2,ZIGZAG_MONITOR_TARGET_GMO=1;
 public static ulong now;
 public static ulong GetTickCount64(){return now;}
 public static object GetPointer(object value){return value;}
 public const double EMPTY_VALUE=2147483647;
 public static double MathAbs(double value){return Math.Abs(value);}
 public static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}
 public static int StringCompare(string first,string second){return String.CompareOrdinal(first,second);}
 public static string StringFormat(string format,params object[] values){return format;}
 public static string TimeToString(long value){return value.ToString();}
}
''' + scan_cycle_fixture() + PRIORITY_API + selection_fixture('ZigZagElliotMonitorPriority') + selection_fixture().replace('CArrayObj', 'States').replace('ZigZagElliotMonitorEvaluator', 'Evaluator') + r'''
public class Context {public void setSymbolName(string name){}}
public class EvaluationState {public ulong nextRetryTick;public long processed;public bool isRetryDue(ulong now){return now>=nextRetryTick;}public bool isProcessed(long bar){return processed==bar;}}
public class ZigZagElliotMonitorResult {
 public bool analysisAttempted,completed,isBuy;public int status;
 public long evaluatedAtSrv,barTime;public double durationMs;
 public ZigZagElliotMonitorPriority priority=new ZigZagElliotMonitorPriority();
 public void reset(){analysisAttempted=completed=isBuy=false;status=0;}
}
public class ZigZagElliotMonitorSymbolState {
 public string symbolName="USDJPY",canonicalSymbolName="USDJPY";public ZigZagElliotMonitorChartStatus chartStatus=new ZigZagElliotMonitorChartStatus();
 public Context marketContext=new Context();public ulong cost=10;
 public EvaluationState evaluationState=new EvaluationState();
 public bool baselineReady,lastEntryIsBuy,skip,heavy,displayDirty,complete=true;public int id,status;
 public long lastEntryTime;public ZigZagElliotMonitorResult result=new ZigZagElliotMonitorResult();
}
public class States : List<ZigZagElliotMonitorSymbolState> {
 public int Total(){return Count;}
 public ZigZagElliotMonitorSymbolState At(int index){return this[index];}
}
public class ZigZagElliotMonitorProgress {
 public long targetBarTime=1;public string activeSymbol,lastSymbol;public double lastDurationMs;
 public static long bar=1;public static long getCurrentBarTime(){return bar;}
}
public class PriceHistorySymbolResolver {public static string resolve(string name){return name;}}
public class Config {public int entryNotificationMode;}
public class Selector {public bool isSelected(string name,int mode){return true;}}
public class Charts {
 public int opens,begins,ends,reads;public bool sharing;
 public void beginChartListSharing(){begins++;sharing=true;}
 public void endChartListSharing(){ends++;sharing=false;}
 public int getOpenCount(){reads++;return opens;}
 public ENUM_ZIGZAG_MONITOR_CHART_STATUS openEntry(string name,ZigZagElliotMonitorResult result){opens++;return ZIGZAG_MONITOR_CHART_OPENED;}
}
public class ZigZagElliotMonitorNotification {
 public static int calls;public static void notify(int mode,string name,bool gmo,ZigZagElliotMonitorResult result){calls++;}
}
public class Evaluator : Api {
 public List<int> visits=new List<int>();public int heavyCalls;public bool rollover;
 public bool prepareAutoDisplay(ZigZagElliotMonitorSymbolState state,long bar){return true;}
 public bool evaluate(ZigZagElliotMonitorSymbolState state,ZigZagElliotMonitorResult result,object observer){
  visits.Add(state.id);now+=state.cost;
  if(rollover)ZigZagElliotMonitorProgress.bar=2;
  if(state.skip)return false;
  result.analysisAttempted=state.heavy;result.completed=state.complete;
  result.status=state.status;result.isBuy=true;result.evaluatedAtSrv=123;
  result.barTime=1;if(result.completed)state.evaluationState.processed=1;
  if(state.heavy)heavyCalls++;
  return true;
 }
}
public class Logger {public void info(string method,string message){}}
''' + applier + auto + r'''
public class Controller : Api {
 public class MonitorFrame {public static string label(){return "M1";}}
 public bool initialized=true,executing,monitoring=true,autoOpen=true;
 public ZigZagElliotMonitorScanCycle scanCycle=new ZigZagElliotMonitorScanCycle();
 public ZigZagElliotMonitorSelection selection=new ZigZagElliotMonitorSelection();public Logger logger=new Logger();
 public int nextIndex {get{return scanCycle.nextIndex;}set{scanCycle.nextIndex=value;}}
 public int lastOpenCount,updates,resultChecks;public long lastEvaluationTime;
 Controller view {get{return this;}}
 void beforeResultUpdate(ZigZagElliotMonitorSymbolState state,ZigZagElliotMonitorResult result){resultChecks++;}
 public States selectedStates=new States();public Evaluator evaluator=new Evaluator();
 public ZigZagElliotMonitorProgress progress=new ZigZagElliotMonitorProgress();
 public Config config=new Config();public Selector targetRegistry=new Selector();public Charts chartManager=new Charts();
 public void updateView(bool refresh=true,bool forceRows=true){updates++;if(refresh)lastOpenCount=chartManager.getOpenCount();}
 public void processNext(){
''' + controller_method('processNext') + r'''
 }
 bool runScan(int fromTotal,ulong fromStartedTick,long fromBarTime){
''' + controller_method('runScan') + r'''
 }
 bool evaluateSymbol(int fromIndex){
''' + controller_method('evaluateSymbol') + r'''
 }
 void resolveSymbol(ZigZagElliotMonitorSymbolState fromState){
''' + controller_method('resolveSymbol') + r'''
 }
}
public class Fixture : Api {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static Controller Make(int count,ulong cost=10){
  ZigZagElliotMonitorProgress.bar=1;now=0;ZigZagElliotMonitorNotification.calls=0;var controller=new Controller();
  for(int i=0;i<count;i++)controller.selectedStates.Add(new ZigZagElliotMonitorSymbolState{id=i,cost=cost});
  return controller;
 }
 public static string Run(){
  var controller=Make(28);
  controller.processNext();
  Check(controller.evaluator.visits.Count==15 && controller.nextIndex==15,"exact budget boundary");
  Check(controller.chartManager.begins==1 && controller.chartManager.ends==1 && !controller.chartManager.sharing && controller.chartManager.reads==1,"one count read and bounded sharing scope");
  controller.processNext();
  Check(controller.evaluator.visits[15]==15 && controller.evaluator.visits[27]==27 && controller.nextIndex==2,"resume and wrap fairly");
  controller=Make(28,0);controller.nextIndex=7;controller.processNext();
  Check(controller.evaluator.visits.Count==28 && controller.nextIndex==7,"at most one round with zero cost");
  controller=Make(4,80);controller.selectedStates[0].skip=true;controller.processNext();
  Check(controller.evaluator.visits.Count==2 && controller.nextIndex==2,"skips also consume budget and advance cursor");
  controller=Make(3,200);controller.processNext();
  Check(controller.evaluator.visits.Count==1 && controller.nextIndex==1 && !controller.executing,"slow operation finishes without starting next");
  foreach(bool completed in new[]{false,true}) foreach(int status in new[]{0,1,2,3}){
   controller=Make(4,0);controller.selectedStates[1].heavy=true;
   controller.selectedStates[1].complete=completed;controller.selectedStates[1].status=status;
   controller.selectedStates[2].heavy=true;controller.processNext();
   Check(controller.evaluator.visits.Count==2 && controller.evaluator.heavyCalls==1 && controller.nextIndex==2,"stop after heavy even waiting/error");
   Check(controller.resultChecks==2 && controller.selectedStates[1].baselineReady==completed,"completion preserved");
   Check(controller.chartManager.opens==0 && ZigZagElliotMonitorNotification.calls==(status==2?1:0),"notify immediately but defer open until all complete");
   Check(controller.lastOpenCount==controller.chartManager.opens && controller.chartManager.reads==1,"new open count displayed without another lookup");
   controller.processNext();Check(controller.evaluator.visits[2]==2 && controller.evaluator.heavyCalls==2,"resume after heavy");
  }
  controller=Make(3,0);foreach(var state in controller.selectedStates)state.skip=true;
  controller.processNext();Check(controller.evaluator.visits.Count==3 && controller.updates==0,"all skipped no repeated pass or redraw");
  controller=Make(2,0);controller.selectedStates[0]=null;controller.processNext();
  Check(controller.evaluator.visits.Count==1 && controller.nextIndex==0,"null state safe");
  controller=Make(1,0);var unresolved=controller.selectedStates[0];unresolved.symbolName="";
  unresolved.evaluationState.nextRetryTick=20;controller.processNext();
  Check(unresolved.symbolName=="","skip resolution before retry");
  now=20;controller.processNext();Check(unresolved.symbolName=="USDJPY","resolve when retry due");
  controller=Make(0);controller.processNext();Check(!controller.executing,"empty safe");
  controller=Make(2);controller.monitoring=false;controller.processNext();Check(controller.evaluator.visits.Count==0,"monitor paused");
  controller.monitoring=true;controller.executing=true;controller.processNext();Check(controller.evaluator.visits.Count==0,"reentry blocked");
  Check(controller.chartManager.begins==1 && controller.chartManager.ends==1,"reentry does not start sharing");
  controller=Make(3,80);controller.processNext();controller.monitoring=false;controller.processNext();
  Check(controller.nextIndex==2 && controller.evaluator.visits.Count==2,"pause retains cursor without evaluation");
  controller.monitoring=true;controller.processNext();Check(controller.evaluator.visits[2]==2,"resume uses preserved cursor");
  controller=Make(2);controller.initialized=false;controller.processNext();
  Check(controller.chartManager.begins==0 && controller.nextIndex==0,"uninitialized guard leaves cycle alone");
  controller.initialized=true;controller.selectedStates=null;controller.processNext();
  Check(controller.chartManager.begins==0 && controller.nextIndex==0,"missing targets guard leaves cycle alone");
  controller=Make(3,0);foreach(var state in controller.selectedStates){state.status=2;state.heavy=true;}
  controller.processNext();controller.processNext();Check(controller.chartManager.opens==0,"two of three cannot open");
  controller.processNext();Check(controller.chartManager.opens==1 && ZigZagElliotMonitorNotification.calls==3,"one auto display after three entries");
  foreach(var state in controller.selectedStates)state.skip=true;
  controller.processNext();Check(controller.chartManager.opens==1 && ZigZagElliotMonitorNotification.calls==3,"processed entries never notified or opened twice");
  controller=Make(3,0);controller.evaluator.rollover=true;controller.processNext();
  Check(controller.evaluator.visits.Count==1 && controller.nextIndex==1 && controller.chartManager.opens==0,"M1 rollover stops old scan");
  Check(!controller.executing && !controller.chartManager.sharing && controller.chartManager.ends==1,"rollover closes shared list");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(with_chart_status(source), '[Fixture]::Run()'))

    def test_analysis_flag_lifetime(self):
        evaluator = (MONITOR / 'Evaluation/ZigZagElliotMonitorEvaluator.mqh').read_text(encoding='utf-8-sig')
        evaluate = method(evaluator, 'evaluate')
        runner = (MONITOR / 'Evaluation/ZigZagElliotMonitorAnalysisRunner.mqh').read_text(encoding='utf-8-sig')
        self.assertRegex(evaluate, r'fromResult.analysisAttempted = true;\s*ZigZagElliotMonitorAnalysisRunner::evaluateAnalysis\(')
        self.assertNotIn('analysisAttempted = false', method(runner, 'evaluateAnalysis'))
        self.assertNotIn('fromResult.reset()', method(runner, 'evaluateAnalysis'))
        reset = method((MONITOR / 'ZigZagElliotMonitorTypes.mqh').read_text(encoding='utf-8-sig'), 'reset')
        self.assertIn('this.analysisAttempted = false;', reset)


if __name__ == '__main__':
    unittest.main()
