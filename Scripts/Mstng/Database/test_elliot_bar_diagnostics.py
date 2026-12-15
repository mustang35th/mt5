"""Validate live bar diagnostics with simulated chart series and production code adapted to C#."""
import re
import unittest

from test_m5_observation_history_reader import method, run_csharp
from test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class
from test_zigzag_elliot_event_timing import API, event_timing_fixture


def fixture():
    controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
    status = (DIRECTORY / "ElliotUpdateResult.mqh").read_text(encoding="utf-8-sig")
    names = re.search(r"enum ElliotUpdateResult\s*\{([^}]+)\}", status)[1].split(",")
    constants = ",".join(f"{name.strip()}={index}" for index, name in enumerate(names))
    api = API.replace("public class Api {", "public class Api {public const int " + constants + ";")
    body = csharp_class(DIRECTORY / "ElliotBarDiagnostics.mqh", "ElliotBarDiagnostics")
    body += csharp_class(DIRECTORY / "ElliotAnalysisAttemptStats.mqh", "ElliotAnalysisAttemptStats")
    body = body.replace("ElliotAnalysisSource ", "int ")
    api = api.replace("public class Api {", "public class Api {public const int analysisTimer=0,analysisCalculateFallback=1,analysisTester=2;")
    body = body.replace("Logger &", "Logger ").replace("datetime &fromTimes[]", "long[] fromTimes")
    body = body.replace("datetime ", "long ").replace("ElliotUpdateResult ", "int ").replace("::", ".")
    body = body.replace("ArrayGetAsSeries(", "Series(").replace("ArraySize(", "Size(")
    body = body.replace("this.firstSkipped, this.lastSkipped", "ref this.firstSkipped, ref this.lastSkipped")
    body = body.replace("__FUNCTION__", '"diagnostic"')
    policy = "public class ElliotUpdateStatus : Api {"
    for result_type, name in (("bool", "shouldMarkProcessed"), ("bool", "shouldRetryM1"), ("string", "getText")):
        policy += f"public static {result_type} {name}(int fromResult){{" + method(status, name) + "}"
    observe = method(controller, "recordLiveCalculation").replace("datetime ", "long ")
    return api + event_timing_fixture() + policy + "}" + body + r"""
public class Logger {
 public System.Collections.Generic.List<string> lines=new System.Collections.Generic.List<string>();
 public void info(string method,string message){lines.Add(message);}
}
public class Fixture:Api {
 bool timerMode=true;
 ZigZagElliotEventTiming eventTiming=new ZigZagElliotEventTiming();
 ElliotBarDiagnostics barDiagnostics=new ElliotBarDiagnostics();
 Logger logger=new Logger();
 class State {public long previous;public long getLastProcessedTime(){return previous;}}
 State barProcessingState=new State();
 void recordLiveCalculation(int fromTotal,int fromPrevious,long fromBar,long[] fromTimes,long[] fromVolumes){
""" + observe + r"""
 }
 void observe(long previous,long current,long[] times,int calculated=1){
  barProcessingState.previous=previous;
  recordLiveCalculation(times.Length,calculated,current,times,new long[times.Length]);
 }
 void result(long prior,long bar,int state){
  barDiagnostics.recordDecision(prior,bar,state,logger);
 }
 public string Run(){
  long first=0,last=0;
  Check(!ElliotPendingBarRange.resolveSkipped(new long[]{60,120},60,120,2,ref first,ref last),"short history");
  Check(!ElliotPendingBarRange.resolveSkipped(new long[]{60,120,180},60,240,2,ref first,ref last),"stale current bar");
  Check(!ElliotPendingBarRange.resolveSkipped(new long[]{60,180,120,240},60,240,3,ref first,ref last),"reversed endpoints");
  Check(ElliotPendingBarRange.countPending(new long[0],60)==-1,"empty history");
  var lines=logger.lines;
  barDiagnostics.reset();
  observe(0,60,new long[]{60});result(0,60,updateNewBar);
  observe(60,120,new long[]{60,120});result(60,120,updateRankDataWaiting);
  result(60,120,updateCorrectionWaiting);result(60,120,updateNewBar);
  Check(lines.Count==0,"startup and same-bar retry");
  observe(120,180,new long[]{60,120,180});result(120,180,updateRankRefreshWaiting);
  var times=new long[]{60,120,180,240};
  observe(120,240,times);observe(120,240,times);observe(120,240,times,0);
  Check(lines.Count==1 && lines[0]=="BAR_PENDING previousSrv=120 currentSrv=240 pendingBars=2","once");
  eventTiming.captureNormalTimer(500,0);
  result(120,240,updateCorrectionWaiting);result(120,240,updateRetry);
  Check(lines.Count==1,"nothing finalized while waiting");
  result(120,240,updateNewBar);result(240,240,updateNormal);
  Check(lines.Count==2 && lines[1].Contains("pendingBars=2 skippedBars=1 result=PROCESSED") &&
    lines[1].Contains("firstSkippedSrv=180 lastSkippedSrv=180 lastWaitSrv=240 lastWait=補正待ち"),"gap after retry");
  observe(240,86400,new long[]{180,240,86400});result(240,86400,updateNewBar);
  Check(lines.Count==2,"weekend is one actual bar");
  seriesTimes=new long[]{86640,86580,86520,86460,86400};
  observe(86400,86640,seriesTimes);
  result(86400,86640,updateRankExpired);
  Check(lines.Count==4 && lines[3].Contains("skippedBars=3 result=EXPIRED firstSkippedSrv=86460 lastSkippedSrv=86580")
    && !lines[3].Contains("lastWait"),"reverse array and expiry");
  observe(86640,86700,new long[]{86640,86700});result(86640,86700,updateRankExpired);
  Check(lines.Count==5 && lines[4].Contains("skippedBars=0 result=EXPIRED"),"no skipped bar at expiry");
  observe(86700,86940,new long[]{86880,86940});result(86700,86940,updateNewBar);
  Check(lines[5].Contains("pendingBars=-1 skippedBars=-1") && !lines[5].Contains("firstSkipped"),"unknown history");
  observe(86940,87060,new long[]{86940,87000,87060});result(86940,87120,updateNewBar);
  Check(lines[7].Contains("skippedBars=-1") && !lines[7].Contains("lastSkipped"),"stale snapshot");
  barDiagnostics.reset();eventTiming.reset();
  timerMode=false;observe(60,180,new long[]{60,120,180});
  Check(lines.Count==8,"tester disabled");
  timerMode=true;observe(60,180,new long[]{60,120,180});
  observe(60,180,new long[]{60,180},0);result(60,180,updateNewBar);
  Check(lines.Count==9 && lines[8].Contains("BAR_PENDING"),"reloaded history invalidates earlier count");
  barDiagnostics.recordFallback(180,5000,"waiting",logger);
  barDiagnostics.recordFallback(180,10000,"waiting",logger);
  barDiagnostics.recordFallback(180,15000,"processed",logger);
  barDiagnostics.recordFallback(240,20000,"processed",logger);
  Check(lines.Count==12 && lines[9]=="CALCULATE_FALLBACK currentSrv=180 gapMs=5000 state=waiting"
    && lines[10].Contains("state=processed") && lines[11].Contains("currentSrv=240"),"report only bar or state changes");
  barDiagnostics.reset();barDiagnostics.recordFallback(240,5000,"processed",logger);
  Check(lines.Count==13,"reinitialization clears fallback diagnostic");
  var attempts=new ElliotAnalysisAttemptStats();attempts.reset();
  attempts.recordAttempt(analysisTester,updateNewBar,1000);
  attempts.recordAttempt(analysisTimer,updateNewBar,200);
  foreach(int state in new[]{updateRankDataWaiting,updateRankDataWaiting,updateCorrectionWaiting,
    updateNewBar,updateRankExpired,updateRetry,updatePreparing,updateNormal}){
   attempts.recordAttempt(analysisCalculateFallback,state,50);
  }
  Check(attempts.takeAttemptLog(42)==" chart=42 regular=1 regularUs=200 fallback=8 fallbackUs=400 processed=1 expired=1 waiting=3 retry=1 preparing=1","all attempts including suppressed states");
  Check(attempts.takeAttemptLog(42).Contains("regular=0 regularUs=0 fallback=0 fallbackUs=0"),"no double counting");
  return "PASS";
 }
}
"""


class BarDiagnosticsTests(unittest.TestCase):
    def test_pending_and_skipped_bars(self):
        self.assertIn("PASS", run_csharp(fixture(), "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
