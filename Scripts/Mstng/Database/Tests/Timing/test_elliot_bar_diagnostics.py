"""Validate live bar diagnostics with simulated chart series and production code adapted to C#."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.elliot_controller_fixture import delegate
from Common.test_m5_observation_history_reader import method, run_csharp
from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class, with_attempt_stats
from Timing.test_zigzag_elliot_event_timing import API, event_timing_fixture


def fixture():
    controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
    decision = (DIRECTORY / "Analysis/ElliotBarDecision.mqh").read_text(encoding="utf-8-sig")
    path = DIRECTORY / "Timing/ElliotBarDiagnostics.mqh"
    source = path.read_text(encoding="utf-8-sig")
    state = source.split("struct ElliotM1BarDiagnostics {", 1)[1].split("};", 1)[0]
    state = re.sub(r"^    (?=(?:datetime|string|int|bool|void) )", "    public ", state, flags=re.M)
    state = re.sub(r"\bconst\s+", "", state)
    body = "public class ElliotM1BarDiagnostics : Api {" + state + "}\n"
    body += csharp_class(path, "ElliotBarDiagnostics").replace(
        "ElliotM1BarDiagnostics m1;", "ElliotM1BarDiagnostics m1=new ElliotM1BarDiagnostics();")
    body = body.replace("Logger &", "Logger ").replace("datetime &fromTimes[]", "long[] fromTimes")
    body = body.replace("datetime ", "long ").replace("ElliotUpdateResult ", "int ").replace("::", ".")
    body = body.replace("ArrayGetAsSeries(", "Series(").replace("ArraySize(", "Size(")
    body = body.replace("this.firstSkipped, this.lastSkipped", "ref this.firstSkipped, ref this.lastSkipped")
    body = body.replace("__FUNCTION__", '"diagnostic"')
    observe = method(controller, "recordLiveCalculation")
    record = delegate(observe, "ElliotUpdateDiagnostics", "recordLiveCalculation").replace("datetime ", "long ")
    observe = re.sub(r"ElliotUpdateDiagnostics::recordLiveCalculation\([^;]+;", lambda _: record, observe)
    diagnostics = (DIRECTORY / "Timing/ElliotUpdateDiagnostics.mqh").read_text(encoding="utf-8-sig")
    fields = diagnostics.split("struct ElliotLiveCalculation {", 1)[1].split("};", 1)[0]
    body += "public struct ElliotLiveCalculation {" + re.sub(
        r"^    (int|datetime|ENUM_TIMEFRAMES) ", lambda match: "    public long " if match[1] == "datetime"
        else "    public int ", fields, flags=re.M) + "}"
    return with_attempt_stats(API) + event_timing_fixture() + body + r"""
public class ElliotBarDecision {
 public static long now;
 public static long serverNow(){return now;}
 public static long m1Deadline(long fromBar){""" + method(decision, "m1Deadline") + r"""}
}
public class Logger {
 public System.Collections.Generic.List<string> lines=new System.Collections.Generic.List<string>();
 public void info(string method,string message){lines.Add(message);}
}
public class Fixture:Api {
 const int PERIOD_M1=1;
 class Market {public int timeFrame=5;}
 Market marketContext=new Market();
 bool timerMode=true;
 ZigZagElliotEventTiming eventTiming=new ZigZagElliotEventTiming();
 ElliotBarDiagnostics barDiagnostics=new ElliotBarDiagnostics();
 Logger logger=new Logger();
 class State {public long previous;public long getLastProcessedTime(){return previous;}}
 State barProcessingState=new State();
 Fixture analysisState {get{return this;}}
 State bars {get{return barProcessingState;}}
 ElliotBarDiagnostics diagnostics {get{return barDiagnostics;}}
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
  marketContext.timeFrame=PERIOD_M1;
  ElliotBarDecision.now=3050;observe(2940,3000,new long[]{2940,3000});
  ElliotBarDecision.now=3054;observe(2940,3000,new long[]{2940,3000});
  barDiagnostics.beginM1Analysis(3000);
  result(2940,3000,updateRankDataWaiting);result(2940,3000,updateRankDataWaiting);
  result(2940,3000,updateCorrectionWaiting);
  result(2880,2940,updateRankRefreshWaiting);
  ElliotBarDecision.now=3062;barDiagnostics.beginM1Analysis(3000);
  barDiagnostics.recordM1Time(3000,3062);result(2940,3000,updateRankExpired);
  Check(lines[13].Contains("firstSeenSrv=3050 firstSeenBy=CALCULATE firstAnalysisSrv=3054 decisionSrv=3062 barAgeSec=62 rankWaits=2 refreshWaits=0 correctionWaits=1"),lines[13]);
  barDiagnostics.recordM1Time(3060,3063);result(3000,3060,updateRankRefreshWaiting);
  ElliotBarDecision.now=3121;barDiagnostics.beginM1Analysis(3060);
  barDiagnostics.recordM1Time(3060,3121);result(3000,3060,updateRankExpired);
  Check(lines[14].Contains("firstSeenSrv=3063 firstSeenBy=ANALYSIS_END firstAnalysisSrv=3121 decisionSrv=3121 barAgeSec=61 rankWaits=0 refreshWaits=1 correctionWaits=0"),lines[14]);
  barDiagnostics.reset();
  ElliotBarDecision.now=3182;barDiagnostics.beginM1Analysis(3120);
  barDiagnostics.recordM1Time(3120,3182);result(3060,3120,updateRankExpired);
  Check(lines[15].Contains("firstSeenSrv=3182 firstSeenBy=ANALYSIS firstAnalysisSrv=3182"),lines[15]);
  Check(lines[13].Contains("expiryReason=順位・補正待ち後"),lines[13]);
  Check(lines[14].Contains("expiryReason=初回分析開始時"),lines[14]);
  Check(lines[15].Contains("expiryReason=初回検知時") && barDiagnostics.getExpiryText(3120)=="M1期限切れ（初回検知時）",lines[15]);
  Check(barDiagnostics.getExpiryText(3000)=="順位待機期限終了","different timeframe or bar keeps old label");
  foreach(int wait in new[]{updateRankRefreshWaiting,updateRankDataWaiting,updateCorrectionWaiting,updateNormal}){
   barDiagnostics.reset();ElliotBarDecision.now=3239;
   observe(3120,3180,new long[]{3120,3180});barDiagnostics.beginM1Analysis(3180);
   result(3120,3180,wait);
   barDiagnostics.recordM1Time(3180,3240);result(3120,3180,updateRankExpired);
   string reason=wait==updateRankRefreshWaiting?"更新待ち後":wait==updateRankDataWaiting?"順位待ち後":wait==updateCorrectionWaiting?"補正待ち後":"分析開始後";
   Check(lines[lines.Count-1].Contains("expiryReason="+reason),reason);
  }
  barDiagnostics.recordM1Time(3240,3299);result(3180,3240,updateRankExpired);
  Check(lines[lines.Count-1].Contains("expiryReason=M5枠変更"),"M5 window expiry");
  barDiagnostics.recordFallback(3300,250,"waiting",logger,true);
  Check(lines[lines.Count-1]=="CALCULATE_FALLBACK currentSrv=3300 gapMs=250 state=waiting reason=M1_DEADLINE",
    "distinguish M1 deadline from timer gap");
  barDiagnostics.reset();
  observe(3600,3900,new long[]{3600,3900});result(3600,3900,updateSignalRestoreWaiting);
  observe(3600,4200,new long[]{3600,3900,4200});result(3600,4200,updateNewBar);
  Check(lines[lines.Count-1].Contains("lastWaitSrv=3900 lastWait=通知回数復元待ち"),"missed bar after failed restore");
  var attempts=new ElliotAnalysisAttemptStats();attempts.reset();
  attempts.recordAttempt(analysisTester,updateNewBar,1000);
  attempts.recordAttempt(analysisTimer,updateNewBar,200);
  foreach(int state in new[]{updateRankDataWaiting,updateRankDataWaiting,updateCorrectionWaiting,
    updateNewBar,updateRankExpired,updateRetry,updatePreparing,updateNormal}){
   attempts.recordAttempt(analysisCalculateFallback,state,50);
  }
  Check(attempts.takeAttemptLog(42)==" chart=42 regular=1 regularUs=200 fallback=8 fallbackUs=400 processed=1 expired=1 waiting=3 retry=1 preparing=1 regularProcessed=1 regularExpired=0 regularWaiting=0 regularRetry=0 regularPreparing=0","all attempts including suppressed states");
  foreach(int timerResult in new int[]{updateRankExpired,updateCorrectionWaiting,updateRetry,updatePreparing,updateSignalRestoreWaiting})
   attempts.recordAttempt(analysisTimer,timerResult,1);
  Check(attempts.takeAttemptLog(42).Contains("regularProcessed=0 regularExpired=1 regularWaiting=2 regularRetry=1 regularPreparing=1"),"timer outcomes independent of fallback");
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
