"""Exercise actual retry diagnostics and controller logging with stubbed List results.

This validates transitions and wiring, not MT5 recovery or native drawing.
"""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp
from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class


API = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int TIME_DATE=1,TIME_SECONDS=2,PERIOD_H1=60;
 public const string __FUNCTION__="logRetryOutcome";
 protected static string TimeToString(long value,int flags){return value.ToString();}
 protected static string IntegerToString(int value){return value.ToString();}
 protected static void Check(bool ok,string label){if(!ok)throw new Exception(label);}
}
public class TimeUtil {public static string convertTimeFrameToString(int frame){return "M5";}}
public class Context {public string symbolName="EURUSD";public int timeFrame=5;}
public class ElliotAll {public Context marketContext=new Context();public bool ready=true,h1Ready=true;}
public class Items {
 public List<ElliotAll> items=new List<ElliotAll>();
 public int Total(){return items.Count;}public ElliotAll At(int i){return items[i];}
}
public class ElliotAllList {public Items elliotAllList=new Items();public int targetCount=1;}
public class Decision {public bool isReady(ElliotAll item,int frame){return item!=null && item.ready && (frame!=60 || item.h1Ready);}}
public class Logger {
 public List<string> logs=new List<string>();
 public void info(string method,string text){logs.Add("INFO "+text);}
 public void error(string method,string text){logs.Add("ERROR "+text);}
}
'''


def diagnostics():
    return csharp_class(DIRECTORY / 'List/ZigZagElliotListRetryDiagnostics.mqh',
                        'ZigZagElliotListRetryDiagnostics').replace('datetime', 'long')


class ListRetryDiagnosticsTests(unittest.TestCase):
    def test_recovery_limit_reset_and_bar_boundaries(self):
        source = API + diagnostics() + r'''
public class Fixture : Api {
 public string Run(){
  var state=new ZigZagElliotListRetryDiagnostics();
  Check(state.record(100,0,3,false,"")=="","initial success is silent");
  Check(state.record(100,0,3,true,"EURUSD")=="","initial failure is silent");
  Check(state.record(100,1,3,true,"GBPUSD")=="","intermediate retry is silent");
  string text=state.record(100,2,3,false,"");
  Check(text=="LIST_RETRY_RECOVERED barServer=100 retries=2/3 lastPending={GBPUSD}","recovery retains most recent pending symbols");
  Check(state.record(100,2,3,false,"")=="","no duplicate recovery");
  state.record(200,0,3,true,"EURUSD");
  state.record(200,1,3,true,"EURUSD");
  Check(state.record(200,2,3,true,"EURUSD")=="","retry below limit");
  text=state.record(200,3,3,true,"EURUSD");
  Check(text.Contains("EXHAUSTED")&&text.Contains("retries=3/3"),"last failed retry emits exhaustion");
  Check(state.record(200,3,3,true,"EURUSD")=="","no repeated exhaustion");
  Check(state.record(300,0,3,false,"")=="","next bar is not a recovery");
  state.record(400,0,3,true,"EURUSD");
  Check(state.record(350,0,3,false,"")=="","rewind resets");
  state.record(500,0,3,true,"EURUSD");state.reset();
  Check(state.record(500,1,3,false,"")=="","reinitialize resets");
  state.record(600,0,3,true,"EURUSD");
  Check(state.record(600,3,3,false,"").Contains("RECOVERED"),"success at limit is recovery");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_controller_symbols_draw_failures_tester_and_wiring(self):
        controller = (DIRECTORY / 'List/ZigZagElliotListController.mqh').read_text(encoding='utf-8-sig')
        retry = (DIRECTORY / 'List/ZigZagElliotListRetry.mqh').read_text(encoding='utf-8-sig')
        methods = extracted_methods(retry, ('begin', 'skip', 'complete', 'logRetryOutcome', 'buildPendingAnalysisDetails'))
        methods = re.sub(r'\b(ElliotAllList|ElliotAll)\s*\*', r'\1 ', methods)
        source = API + diagnostics() + r'''
public class Fixture : Api {
 long lastProcessedBarTime=0;
 bool isTester=false,hasPendingAnalysis=false,h1M5IndependentModeEnabled=false;
 int pendingRetryCount=0,maxPendingRetryCount=3,updateTimeFrame=5;
 Context marketContext=new Context();Decision alignmentDecision=new Decision(),h1AlignmentDecision=new Decision();
 Logger logger=new Logger();ZigZagElliotListRetryDiagnostics retryDiagnostics=new ZigZagElliotListRetryDiagnostics();
''' + methods + r'''
 public string Run(){
  Check(begin(50,false),"first bar");
  hasPendingAnalysis=true;complete(50);
  Check(!begin(50,false) && pendingRetryCount==0,"retry permission");
  Check(begin(50,true) && begin(50,true) && begin(50,true) && !begin(50,true),"retry limit");
  Check(begin(60,true) && pendingRetryCount==0,"next bar");
  skip(60);Check(!begin(60,true) && !hasPendingAnalysis,"skip is final");
  var list=new ElliotAllList();var item=new ElliotAll();list.elliotAllList.items.Add(item);
  hasPendingAnalysis=true;item.ready=false;logRetryOutcome(100,list);
  item.ready=true;hasPendingAnalysis=false;pendingRetryCount=1;logRetryOutcome(100,list);
  Check(logger.logs.Count==1 && logger.logs[0].StartsWith("INFO LIST_RETRY_RECOVERED") && logger.logs[0].Contains("symbols=EURUSD"),"actual controller recovery logging");
  logRetryOutcome(100,list);Check(logger.logs.Count==1,"controller duplicate suppressed");
  hasPendingAnalysis=true;pendingRetryCount=0;logRetryOutcome(200,list);
  pendingRetryCount=3;logRetryOutcome(200,list);
  Check(logger.logs.Count==2 && logger.logs[1].StartsWith("ERROR LIST_RETRY_EXHAUSTED") && logger.logs[1].Contains("reason=DRAW"),"draw failure is not mislabeled analysis");
  Check(buildPendingAnalysisDetails(null).Contains("BATCH_ALLOCATION"),"null batch");
  list.targetCount=2;Check(buildPendingAnalysisDetails(list).Contains("reason=ANALYSIS symbols=-- analyzed=1/2"),"missing objects counted");
  list.targetCount=1;h1M5IndependentModeEnabled=true;item.h1Ready=false;
  Check(buildPendingAnalysisDetails(list).Contains("symbols=EURUSD"),"independent H1 readiness included");
  list.elliotAllList.items[0]=null;Check(buildPendingAnalysisDetails(list).Contains("symbols=UNKNOWN"),"null item safe");
  isTester=true;logRetryOutcome(300,null);Check(logger.logs.Count==2,"tester logs disabled");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))
        self.assertIn('this.executeAnalysis(currentBarTime, alertAnchorStatus);', method(controller, 'execute'))
        execute = method(controller, 'executeAnalysis')
        self.assertLess(execute.index('this.applyAnalysis('), execute.index('this.panels.draw('))
        self.assertIn('!drawn && this.alertAllController == NULL', execute)
        self.assertLess(execute.index('redrawBatch.finish();'), execute.index('this.retry.logRetryOutcome(currentBarTime, elliotAllList);'))
        self.assertLess(execute.index('this.retry.logRetryOutcome(currentBarTime, elliotAllList);'), execute.index('delete elliotAllList;'))
        self.assertIn('this.retry.logRetryOutcome(currentBarTime, NULL);', execute)
        self.assertIn('this.retry.reset();', method(controller, 'destroy'))
        self.assertIn('this.retryDiagnostics.reset();', method(retry, 'reset'))


    def test_first_draw_cleanup_protects_other_instances(self):
        panels = (DIRECTORY / 'List/ZigZagElliotListPanels.mqh').read_text(encoding='utf-8-sig')
        draw = method(panels, 'draw')
        self.assertLess(draw.index('this.cleanupOrphanedPanelObjects('), draw.index('this.drawer.draw('))
        cleanup = method(panels, 'cleanupOrphanedPanelObjects')
        self.assertLess(cleanup.index('if (this.initialPanelCleanupAttempted)'), cleanup.index('ChartIndicatorsTotal('))
        self.assertLess(cleanup.index('this.initialPanelCleanupAttempted = true;'), cleanup.index('ChartIndicatorsTotal('))
        self.assertLess(cleanup.index('listIndicatorCount != 1'), cleanup.index('ObjectsDeleteAll('))
        self.assertIn('Constant::PREFIX_FIXED + "ZzElList_"', cleanup)
        self.assertIn('this.initialPanelCleanupAttempted = false;', method(panels, 'destroy'))


if __name__ == '__main__':
    unittest.main()
