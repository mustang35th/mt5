"""Verify production per-update timings and bounded logging with a controlled clock."""
import unittest

from test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class
from test_m5_observation_history_reader import run_csharp


class ObservationTimingTests(unittest.TestCase):
    def test_breakdown_early_exit_reset_and_log_throttle(self):
        timing = csharp_class(DIRECTORY / 'M5ObservationUpdateTiming.mqh', 'M5ObservationUpdateTiming')
        timing = timing.replace('M5ObservationTimingPhase', 'int')
        timing = timing.replace('ulong elapsed[observationPhaseCount];', 'ulong[] elapsed=new ulong[8];')
        timing = timing.replace('(int)this.viewChanged', 'Convert.ToInt32(this.viewChanged)')
        source = r'''
using System;using System.Globalization;using System.Text.RegularExpressions;
public class Api {
 public const int observationPrepare=0,observationDatabase=1,observationRecords=2,observationStrength=3,observationDraw=4,observationSeries=5,observationChartRange=6,observationMouseSubscription=7;
 protected static void ArrayInitialize(ulong[] values,int value){Array.Clear(values,0,values.Length);}
 protected static string StringFormat(string format,params object[] args){
  int index=0;return Regex.Replace(format,@"%\.1f|%s|%d",match=>{
   object value=args[index++];return match.Value=="%.1f"?Convert.ToDouble(value).ToString("F1",CultureInfo.InvariantCulture):Convert.ToString(value,CultureInfo.InvariantCulture);
  });
 }
}
''' + timing + r'''
public class Fixture : Api {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var timing=new M5ObservationUpdateTiming();
  timing.enter(observationDraw,999);Check(timing.finish(1000,1,0)=="","inactive calls do not log");
  timing.begin(1000,true);timing.setPath("full");
  timing.enter(observationDatabase,101000);timing.enter(observationRecords,301000);
  timing.enter(observationStrength,601000);timing.enter(observationDraw,1001000);
  string text=timing.finish(1501000,2000,7);
  Check(text=="M5_OBS_TIMING totalMs=1500.0 prepareMs=100.0 dbMs=200.0 recordsMs=300.0 strengthMs=400.0 drawMs=500.0 path=full viewChanged=1 records=7 seriesMs=0.0 chartRangeMs=0.0 mouseMs=0.0 prepareOtherMs=100.0","one update has disjoint exhaustive phases");
  Check(timing.finish(1601000,62000,7)=="","completion is idempotent");
  timing.begin(2000000,false);Check(timing.finish(2999999,62000,7)=="","fast update does not consume logging interval");
  timing.begin(3000000,false);timing.enter(observationDatabase,3100000);timing.setPath("read-failed");
  Check(timing.finish(4000000,61999,0)=="","slow update before interval is suppressed");
  timing.begin(5000000,false);timing.setPath("cache");timing.enter(observationStrength,5100000);
  text=timing.finish(6000000,62000,9);
  Check(text.Contains("totalMs=1000.0 prepareMs=100.0 dbMs=0.0 recordsMs=0.0 strengthMs=900.0 drawMs=0.0 path=cache viewChanged=0 records=9"),"60-second boundary and per-update reset");
  timing.begin(7000000,false);timing.enter(observationDatabase,7000000);timing.setPath("read-failed");
  text=timing.finish(8000000,1,0);
  Check(text.Contains("dbMs=1000.0") && text.Contains("path=read-failed"),"early failed read and clock rollback are reported");
  timing.begin(9000000,false);timing.enter(observationDatabase,9100000);timing.enter(observationPrepare,9300000);
  timing.enter(observationDatabase,9500000);timing.enter(observationDraw,9800000);
  text=timing.finish(10000000,60001,2);
  Check(text.Contains("prepareMs=300.0 dbMs=500.0 recordsMs=0.0 strengthMs=0.0 drawMs=200.0"),"repeated phases accumulate without overlap");
  timing.begin(11000000,false);timing.setPath("range");
  timing.enter(observationSeries,11100000);timing.enter(observationChartRange,11300000);
  timing.enter(observationMouseSubscription,11800000);timing.enter(observationPrepare,11900000);
  text=timing.finish(12000000,120001,2);
  Check(text.Contains("totalMs=1000.0 prepareMs=1000.0 dbMs=0.0"),"preparation total preserves existing semantics");
  Check(text.EndsWith("seriesMs=200.0 chartRangeMs=500.0 mouseMs=100.0 prepareOtherMs=200.0"),"preparation details are disjoint and exhaustive");
  timing.begin(13000000,false);text=timing.finish(14000000,180001,2);
  Check(text.EndsWith("seriesMs=0.0 chartRangeMs=0.0 mouseMs=0.0 prepareOtherMs=1000.0"),"preparation details reset each update");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
