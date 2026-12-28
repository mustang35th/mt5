"""Run production timing diagnostics with controlled clock and recorded stats."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.elliot_controller_fixture import delegate
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

DIRECTORY = ROOT / "Include/Mstng/Indicator/ZigZagElliot"


def csharp_class(path, name):
    source = path.read_text(encoding="utf-8-sig")
    source = source[source.index("class " + name):source.rindex("};") + 2]
    source = source.replace("class " + name, "public class " + name + " : Api")
    source = re.sub(r"^\s*(public|private):\s*$", "", source, flags=re.M)
    source = re.sub(r"\bconst\s+", "", source).replace("&fromStats", "fromStats")
    source = re.sub(r"^    (?=(?:(?:bool|void|ulong|double|string)\s+\w+|" + name + r")\()", "    public ", source, flags=re.M)
    return source.replace("MathMax(", "Math.Max(")


def with_attempt_stats(api):
    """Use the production attempt counters and update policy in both diagnostic fixtures."""
    status = (DIRECTORY / "Analysis/ElliotUpdateResult.mqh").read_text(encoding="utf-8-sig")
    names = re.search(r"enum ElliotUpdateResult\s*\{([^}]+)\}", status)[1].split(",")
    constants = ",".join(f"{name.strip()}={index}" for index, name in enumerate(names))
    api = api.replace("public class Api {", "public class Api {public const int " + constants + ";")
    update = (DIRECTORY / "Analysis/ElliotAnalysisUpdate.mqh").read_text(encoding="utf-8-sig")
    sources = re.search(r"enum ElliotAnalysisSource\s*\{([^}]+)\}", update)[1].split(",")
    constants = ",".join(f"{name.strip()}={index}" for index, name in enumerate(sources))
    api = api.replace("public class Api {", "public class Api {public const int " + constants + ";")
    attempts = csharp_class(DIRECTORY / "Timing/ElliotAnalysisAttemptStats.mqh", "ElliotAnalysisAttemptStats")
    attempts = attempts.replace("ElliotAnalysisSource ", "int ").replace("ElliotUpdateResult ", "int ").replace("::", ".")
    attempts = re.sub(r"int &(\w+Count)", r"ref int \1", attempts)
    attempts = re.sub(r"this\.recordResult\(([^;]+)\);",
                      lambda m: m[0].replace("this.", "ref this.").replace("ref this.recordResult", "this.recordResult"), attempts)
    policy = "public class ElliotUpdateStatus : Api {"
    for result_type, name in (("bool", "shouldMarkProcessed"), ("bool", "shouldRetryM1"), ("string", "getText")):
        policy += f"public static {result_type} {name}(int fromResult){{" + method(status, name) + "}"
    return api + policy + "}" + attempts


class TimingDiagnosticsTests(unittest.TestCase):
    def test_log_content_interval_reset_and_output_measurement(self):
        controller = (DIRECTORY / "Schedule/ElliotTimerExecutor.mqh").read_text(encoding="utf-8-sig")
        flush = delegate(method(controller, "flushTimerDiagnostics"), "ElliotUpdateDiagnostics", "flushTimerDiagnostics")
        log = delegate("ElliotUpdateDiagnostics::" + flush.strip().replace("fromEndTick", "fromCurrentTick"),
                       "ElliotUpdateDiagnostics", "logTimingDiagnostics")
        log = log.replace('DrawWorkload::', 'DrawWorkload.')
        source = r'''
using System;
using System.Globalization;
using System.Text.RegularExpressions;
public class Api {
 protected static string StringFormat(string format,params object[] args){
  int index=0;
  return Regex.Replace(format,@"%I64d|%\.1f|%s|%d",match=>{
   object value=args[index++];
   return match.Value=="%.1f"?Convert.ToDouble(value).ToString("F1",CultureInfo.InvariantCulture):Convert.ToString(value,CultureInfo.InvariantCulture);
  });
 }
}
public static class DrawChartActivity {
 public static int calls;
 public static void recordTimer(double milliseconds){calls++;}
}
public static class DrawWorkload {
 public const string suffix=" Work(panelDraw=1 panelSkip=2 panelBuildUs=3 buttonWrites=4 labelViewReuse=5 markerCopySkip=6 auditDeferred=7)";
 public static int calls;
 public static string takeLog(){calls++;return suffix;}
}
public class Logger {
 public int calls;public string text;
 public void info(string method,string message){calls++;text=message;}
}
public class ChartController {
 public int starts,ends;
 public ulong startSlowOperation(){starts++;return 123;}
 public void completeSlowOperation(int stage,ulong start){if(stage!=5 || start!=123)throw new Exception("log timing boundary");ends++;}
}
''' + csharp_class(ROOT / "Include/Mstng/Common/UpdateTimingStats.mqh", "UpdateTimingStats")
        timing = csharp_class(DIRECTORY / "Timing/ZigZagElliotTimingDiagnostics.mqh", "ZigZagElliotTimingDiagnostics")
        timing = timing.replace("DrawChartActivity::", "DrawChartActivity.")
        timing = timing.replace("ElliotAnalysisSource ", "int ").replace("ElliotUpdateResult ", "int ")
        timing = timing.replace("ElliotAnalysisAttemptStats attemptStats;", "ElliotAnalysisAttemptStats attemptStats=new ElliotAnalysisAttemptStats();")
        source = with_attempt_stats(source) + timing
        source += r'''
public class Fixture : Api {
 bool timerMode=true;
 const string __FUNCTION__="logTimingDiagnostics";const int stageLogOutput=5;
 long ChartID(){return 12;}
 UpdateTimingStats updateTimingStats=new UpdateTimingStats();
 ZigZagElliotTimingDiagnostics timingDiagnostics=new ZigZagElliotTimingDiagnostics();
 Logger logger=new Logger();ChartController chartController=new ChartController();
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 void logTimingDiagnostics(ulong fromCurrentTick){
''' + log + r'''
 }
 public string Run(){
  const string empty=" chart=12 regular=0 regularUs=0 fallback=0 fallbackUs=0 processed=0 expired=0 waiting=0 retry=0 preparing=0 regularProcessed=0 regularExpired=0 regularWaiting=0 regularRetry=0 regularPreparing=0 timerBuckets=0,0,0,0,0 deferSaved=0 deferAux=0 windowMaxMs=0.0";
  logTimingDiagnostics(1000);
  Check(logger.calls==1 && logger.text=="TIMING timerMs=0.0 labelsMs=0.0 maxTimerMs=0.0 maxLabelsMs=0.0 gapMs=-- mode=idle attemptIntervalMs=-- timerDelayMs=-- state=未計測"+empty+DrawWorkload.suffix,"initial unmeasured log");
  timingDiagnostics.recordAttempt(analysisTimer,updateNormal,150);
  foreach(double ms in new double[]{0,49.999,50,99.999,100,499.999,500,999.999,1000}){
   timingDiagnostics.recordTimerWindow(ms,ms==100,ms>=500);
  }
  Check(DrawChartActivity.calls==9,"each timer window recorded once");
  timingDiagnostics.recordAttempt(analysisCalculateFallback,updateCorrectionWaiting,200);
  logTimingDiagnostics(60999);Check(logger.calls==1 && chartController.starts==1,"no early log or measurement");
  updateTimingStats.beginAttempt(100,110,1,10000);
  updateTimingStats.finishAttempt(120,10000,true,"ready");
  updateTimingStats.recordTimer(100,120,20000,1000,true);
  updateTimingStats.beginAttempt(1200,1210,1,10000);
  updateTimingStats.finishAttempt(1220,10000,true,"ready");
  updateTimingStats.recordTimer(1200,1220,15000,500,true);
  logTimingDiagnostics(61000);
  Check(logger.calls==2 && logger.text=="TIMING timerMs=15.0 labelsMs=0.5 maxTimerMs=20.0 maxLabelsMs=1.0 gapMs=1080 mode=analysis attemptIntervalMs=1100 timerDelayMs=90 state=ready chart=12 regular=1 regularUs=150 fallback=1 fallbackUs=200 processed=0 expired=0 waiting=1 retry=0 preparing=0 regularProcessed=0 regularExpired=0 regularWaiting=0 regularRetry=0 regularPreparing=0 timerBuckets=2,2,2,2,1 deferSaved=1 deferAux=3 windowMaxMs=1000.0"+DrawWorkload.suffix,"measured log and 60-second boundary");
  timerMode=false;logTimingDiagnostics(121000);logTimingDiagnostics(1);Check(logger.calls==2,"tester disabled including rewind");
  timerMode=true;logTimingDiagnostics(1);Check(logger.calls==3 && logger.text.EndsWith(empty+DrawWorkload.suffix),"clock rollback emits a fresh window");
  timingDiagnostics.recordAttempt(analysisTimer,updateNormal,100);
  timingDiagnostics.reset();logTimingDiagnostics(1);
  Check(logger.calls==4 && logger.text.EndsWith(empty+DrawWorkload.suffix),"reset clears pending attempts and permits immediate output");
  Check(chartController.starts==4 && chartController.ends==4 && DrawWorkload.calls==4,"each output measured once");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
