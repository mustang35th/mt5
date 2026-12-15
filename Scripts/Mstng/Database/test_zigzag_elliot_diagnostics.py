"""Run production timing diagnostics with controlled clock and recorded stats."""
import re
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp

DIRECTORY = ROOT / "Include/Mstng/Indicator/ZigZagElliot"


def csharp_class(path, name):
    source = path.read_text(encoding="utf-8-sig")
    source = source[source.index("class " + name):source.rindex("};") + 2]
    source = source.replace("class " + name, "public class " + name + " : Api")
    source = re.sub(r"^\s*(public|private):\s*$", "", source, flags=re.M)
    source = re.sub(r"\bconst\s+", "", source).replace("&fromStats", "fromStats")
    source = re.sub(r"^    (?=(?:(?:bool|void|ulong|double|string)\s+\w+|" + name + r")\()", "    public ", source, flags=re.M)
    return source.replace("MathMax(", "Math.Max(")


class TimingDiagnosticsTests(unittest.TestCase):
    def test_log_content_interval_reset_and_output_measurement(self):
        controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        source = r'''
using System;
using System.Globalization;
using System.Text.RegularExpressions;
public class Api {
 protected static string StringFormat(string format,params object[] args){
  int index=0;
  return Regex.Replace(format,@"%I64d|%\.1f|%s",match=>{
   object value=args[index++];
   return match.Value=="%.1f"?Convert.ToDouble(value).ToString("F1",CultureInfo.InvariantCulture):Convert.ToString(value,CultureInfo.InvariantCulture);
  });
 }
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
        source += csharp_class(DIRECTORY / "ZigZagElliotTimingDiagnostics.mqh", "ZigZagElliotTimingDiagnostics")
        source += r'''
public class Fixture {
 bool timerMode=true;
 const string __FUNCTION__="logTimingDiagnostics";const int stageLogOutput=5;
 class BarDiagnostics { public string takeAttemptLog(long chart){return " chart="+chart;} }
 BarDiagnostics barDiagnostics=new BarDiagnostics();
 long ChartID(){return 12;}
 UpdateTimingStats updateTimingStats=new UpdateTimingStats();
 ZigZagElliotTimingDiagnostics timingDiagnostics=new ZigZagElliotTimingDiagnostics();
 Logger logger=new Logger();ChartController chartController=new ChartController();
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 void logTimingDiagnostics(ulong fromCurrentTick){
''' + method(controller, "logTimingDiagnostics") + r'''
 }
 public string Run(){
  logTimingDiagnostics(1000);
  Check(logger.calls==1 && logger.text=="TIMING timerMs=0.0 labelsMs=0.0 maxTimerMs=0.0 maxLabelsMs=0.0 gapMs=-- mode=idle attemptIntervalMs=-- timerDelayMs=-- state=未計測 chart=12","initial unmeasured log");
  logTimingDiagnostics(60999);Check(logger.calls==1 && chartController.starts==1,"no early log or measurement");
  updateTimingStats.beginAttempt(100,110,1,10000);
  updateTimingStats.finishAttempt(120,10000,true,"ready");
  updateTimingStats.recordTimer(100,120,20000,1000,true);
  updateTimingStats.beginAttempt(1200,1210,1,10000);
  updateTimingStats.finishAttempt(1220,10000,true,"ready");
  updateTimingStats.recordTimer(1200,1220,15000,500,true);
  logTimingDiagnostics(61000);
  Check(logger.calls==2 && logger.text=="TIMING timerMs=15.0 labelsMs=0.5 maxTimerMs=20.0 maxLabelsMs=1.0 gapMs=1080 mode=analysis attemptIntervalMs=1100 timerDelayMs=90 state=ready chart=12","measured log and 60-second boundary");
  timerMode=false;logTimingDiagnostics(121000);logTimingDiagnostics(1);Check(logger.calls==2,"tester disabled including rewind");
  timerMode=true;logTimingDiagnostics(1);Check(logger.calls==3,"clock rollback emits");
  timingDiagnostics.reset();logTimingDiagnostics(1);Check(logger.calls==4,"reset permits immediate output");
  Check(chartController.starts==4 && chartController.ends==4,"each output measured once");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
