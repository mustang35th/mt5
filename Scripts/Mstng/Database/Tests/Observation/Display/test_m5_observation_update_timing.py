"""Verify production per-update timings and bounded logging with a controlled clock."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class
from Common.test_m5_observation_history_reader import run_csharp


TIMING_API = r'''
using System;using System.Globalization;using System.Text.RegularExpressions;
public class Api {
 public const int markerLayout=0,markerPrepare=1,markerRates=2,markerPosition=3,markerLabels=4,markerCleanup=5,markerPanel=6,markerHover=7,markerHeight=8,markerCheck=9,markerView=10,markerProjection=11,markerPhaseCount=12;
 public static ulong clock;
 public static ulong GetMicrosecondCount(){return ++clock;}
 protected static M5ObservationDrawTiming GetPointer(M5ObservationDrawTiming value){return value;}
 public const int observationPrepare=0,observationDatabase=1,observationRecords=2,observationStrength=3,observationDraw=4,observationSeries=5,observationChartRange=6,observationMouseSubscription=7,observationDbOpen=8,observationDbCorrection=9,observationSourceCheck=10,observationMarkerCheck=11,observationVisibleBars=12,observationSelection=13,observationPhaseCount=14;
 protected static void ArrayInitialize(ulong[] values,int value){Array.Clear(values,0,values.Length);}
 protected static void ArrayInitialize(int[] values,int value){Array.Clear(values,0,values.Length);}
 protected static string StringFormat(string format,params object[] args){
  int index=0;return Regex.Replace(format,@"%\.1f|%s|%d|%I64u",match=>{
   object value=args[index++];return match.Value=="%.1f"?Convert.ToDouble(value).ToString("F1",CultureInfo.InvariantCulture):Convert.ToString(value,CultureInfo.InvariantCulture);
  });
 }
}
'''

projection = (DIRECTORY.parents[1] / 'Draw/Observation/MarkerProjection.mqh').read_text(encoding='utf-8-sig')
position_results = re.findall(r'\bmarker\w+', re.search(r'enum MarkerPositionResult\s*\{([^}]+)', projection)[1])
TIMING_API = TIMING_API.replace('public class Api {', 'public class Api { public const int ' +
                                ','.join(f'{name}={i}' for i, name in enumerate(position_results)) + ';')


def position_result_syntax(source):
    """Expose production position codes in the independent chart and timing stubs."""
    return re.sub(r'\b(' + '|'.join(position_results) + r')\b', r'Api.\1', source.replace('MarkerPositionResult', 'int'))


def with_read_paths(source):
    """Use the production enum and qualify its members for C#."""
    timing = (DIRECTORY / 'Observation/Update/M5ObservationUpdateTiming.mqh').read_text(encoding='utf-8-sig')
    declaration = re.search(r'enum ENUM_M5_OBSERVATION_READ_PATH\s*\{[^}]+\}', timing)[0]
    source = re.sub(r'\bM5_OBSERVATION_PATH_\w+', r'ENUM_M5_OBSERVATION_READ_PATH.\g<0>', source)
    return source + '\npublic ' + declaration + '\n'


def draw_timing_class():
    timing = csharp_class(DIRECTORY.parents[1] / 'Draw/Observation/M5ObservationDrawTiming.mqh', 'M5ObservationDrawTiming')
    timing = timing.replace('M5ObservationDrawPhase', 'int')
    timing = timing.replace('ulong elapsed[markerPhaseCount];', 'ulong[] elapsed=new ulong[markerPhaseCount];')
    timing = timing.replace('M5ObservationDrawTiming *', 'M5ObservationDrawTiming ').replace('NULL', 'null')
    timing = timing.replace('    static ulong record(', '    public static ulong record(')
    timing = timing.replace('int positions[markerPositionResultCount];', 'int[] positions=new int[markerPositionResultCount];')
    timing = timing.replace('string names[markerPositionResultCount]', 'string[] names')
    return position_result_syntax(timing)


class ObservationTimingTests(unittest.TestCase):
    def test_breakdown_early_exit_reset_and_log_throttle(self):
        path = DIRECTORY / 'Observation/Update/M5ObservationUpdateTiming.mqh'
        fields = path.read_text(encoding='utf-8-sig').split('struct M5ObservationTimingTotals {', 1)[1].split('};', 1)[0]
        totals = 'public class M5ObservationTimingTotals {' + fields.replace('    ulong ', '    public ulong ') + '}'
        timing = csharp_class(path, 'M5ObservationUpdateTiming').replace('&fromTotals', 'fromTotals')
        timing = timing.replace('M5ObservationTimingTotals totals;', 'var totals=new M5ObservationTimingTotals();')
        timing = timing.replace('M5ObservationTimingPhase', 'int')
        timing = timing.replace('ulong elapsed[observationPhaseCount];', 'ulong[] elapsed=new ulong[observationPhaseCount];')
        timing = timing.replace('(int)this.viewChanged', 'Convert.ToInt32(this.viewChanged)')
        timing = timing.replace('M5ObservationDrawTiming *getDrawTiming()', 'public M5ObservationDrawTiming getDrawTiming()')
        timing = timing.replace('M5ObservationDrawTiming drawTiming;', 'M5ObservationDrawTiming drawTiming=new M5ObservationDrawTiming();').replace('NULL', 'null')
        peak = csharp_class(path.with_name('M5ObservationPeakTiming.mqh'), 'M5ObservationPeakTiming').replace('&fromDetail', 'fromDetail')
        timing = timing.replace('M5ObservationPeakTiming peak;', 'M5ObservationPeakTiming peak=new M5ObservationPeakTiming();')
        source = TIMING_API + draw_timing_class() + totals + peak + timing + r'''
public class Fixture : Api {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var timing=new M5ObservationUpdateTiming();
  timing.enter(observationDraw,999);Check(timing.finish(1000,1,0)=="","inactive calls do not log");
  timing.begin(1000,true);timing.setPath(M5_OBSERVATION_PATH_FULL);timing.setFullReason("run");
  timing.enter(observationDbOpen,101000);timing.enter(observationDatabase,111000);
  timing.setQueryTimes(20000,30000,40000);
  timing.enter(observationDbCorrection,251000);timing.enter(observationRecords,301000);
  timing.enter(observationStrength,601000);timing.enter(observationDraw,1001000);
  Check(timing.finish(1501000,2000,7)=="","first peak awaits window end");
  timing.begin(1501000,false);timing.enter(observationSelection,1502000);
  string click=timing.finishClick(1503000,4,"10:00",1);
  Check(click.StartsWith("M5_OBS_CLICK bar=10:00 selected=1 path=skip records=4 totalMs=2.0 prepareMs=1.0") && click.Contains("selectMs=1.0"),"click selection");
  Check(timing.finishClick(1504000,0,"10:00",0)=="","click closed");
  timing.begin(1600000,false);Check(timing.finish(1800000,5000,3)=="","shorter update retained only if largest");
  timing.begin(1900000,false);string text=timing.finish(1900001,62000,1);
  Check(text.Contains("fullReason=run"),"reason stays with the slowest update");
  Check(text.EndsWith("peakAgeMs=60000"),"fast completion emits previous peak");
  Check(text.StartsWith("M5_OBS_TIMING totalMs=1500.0 prepareMs=100.0 dbMs=200.0 recordsMs=300.0 strengthMs=400.0 drawMs=500.0 path=full viewChanged=1 records=7 seriesMs=0.0 chartRangeMs=0.0 mouseMs=0.0 prepareOtherMs=100.0"),"one update has disjoint exhaustive phases");
  Check(text.Contains("dbOpenMs=10.0 dbRunMs=20.0 dbSqlMs=30.0 dbRestoreMs=40.0 dbCorrectionMs=50.0 dbOtherMs=50.0"),"database details sum to dbMs");
  Check(timing.finish(1601000,62000,7)=="","completion is idempotent");
  timing.begin(2000000,false);Check(timing.finish(2099999,62001,7)=="","fast update does not consume logging interval");
  timing.begin(3000000,false);timing.enter(observationDatabase,3100000);timing.setPath(M5_OBSERVATION_PATH_READ_FAILED);
  Check(timing.finish(3999999,121999,0)=="","slow update before interval is suppressed");
  timing.begin(5000000,false);timing.setPath(M5_OBSERVATION_PATH_CACHE);timing.enter(observationStrength,5100000);
  text=timing.finish(6000000,122000,9);
  Check(text.Contains("totalMs=1000.0 prepareMs=100.0 dbMs=0.0 recordsMs=0.0 strengthMs=900.0 drawMs=0.0 path=cache viewChanged=0 records=9"),"60-second boundary and per-update reset");
  Check(text.Contains("dbOpenMs=0.0 dbRunMs=0.0 dbSqlMs=0.0 dbRestoreMs=0.0 dbCorrectionMs=0.0 dbOtherMs=0.0"),"cached reads do not inherit database times");
  timing.begin(7000000,false);timing.enter(observationDatabase,7000000);timing.setPath(M5_OBSERVATION_PATH_READ_FAILED);
  Check(timing.finish(8000000,1,0)=="","clock rollback starts a fresh window");
  timing.begin(8000000,false);text=timing.finish(8000001,60001,0);
  Check(text.Contains("dbMs=1000.0") && text.Contains("path=read-failed"),"early failed read and clock rollback are reported");
  timing.begin(9000000,false);timing.enter(observationDatabase,9100000);timing.enter(observationPrepare,9300000);
  timing.enter(observationDatabase,9500000);timing.enter(observationDraw,9800000);
  text=timing.finish(10000000,120001,2);
  Check(text.Contains("prepareMs=300.0 dbMs=500.0 recordsMs=0.0 strengthMs=0.0 drawMs=200.0"),"repeated phases accumulate without overlap");
  timing.begin(11000000,false);timing.setPath(M5_OBSERVATION_PATH_RANGE);
  timing.enter(observationSeries,11100000);timing.enter(observationChartRange,11300000);
  timing.enter(observationVisibleBars,11600000);
  timing.enter(observationMouseSubscription,11800000);timing.enter(observationSourceCheck,11900000);
  timing.enter(observationMarkerCheck,11930000);timing.enter(observationPrepare,11990000);
  text=timing.finish(12000000,180001,2);
  Check(text.Contains("totalMs=1000.0 prepareMs=1000.0 dbMs=0.0"),"preparation total preserves existing semantics");
  Check(text.Contains("seriesMs=200.0 chartRangeMs=500.0 mouseMs=100.0 prepareOtherMs=200.0"),"preparation details are disjoint and exhaustive");
  Check(text.Contains("sourceCheckMs=30.0 markerCheckMs=60.0 firstBarMs=300.0 visibleBarsMs=200.0"),"preparation subtotals");
  timing.begin(13000000,false);text=timing.finish(14000000,240001,2);
  Check(text.Contains("seriesMs=0.0 chartRangeMs=0.0 mouseMs=0.0 prepareOtherMs=1000.0"),"preparation details reset each update");
  Check(text.Contains("sourceCheckMs=0.0 markerCheckMs=0.0 firstBarMs=0.0 visibleBarsMs=0.0"),"preparation subtotals reset");
  Check(timing.getDrawTiming()==null,"finished update exposes no timing sink");
  timing.begin(15000000,false);timing.enter(observationDraw,15000000);
  var draw=timing.getDrawTiming();Check(draw!=null,"active update exposes timing sink");
  draw.add(markerLayout,0,40000);draw.add(markerHeight,40000,100000);draw.add(markerPrepare,100000,200000);
  draw.add(markerRates,200000,300000);draw.add(markerView,300000,330000);draw.add(markerProjection,330000,380000);draw.add(markerPosition,380000,400000);
  draw.add(markerCheck,400000,420000);draw.add(markerLabels,420000,500000);draw.add(markerLabels,500000,600000);
  draw.add(markerCleanup,600000,700000);draw.add(markerPanel,700000,800000);
  draw.add(markerHover,800000,900000);draw.add(markerHover,1000,999);
  draw.countMarker(true);draw.countMarker(false);draw.countMarker(true);
  draw.countPosition(markerHitDirect);draw.countPosition(markerNoPrice);draw.countPosition(markerMissLow);
  text=timing.finish(16000000,300001,3);
  Check(text.Contains("drawMs=1000.0"),"draw details remain inside draw total");
  Check(text.Contains("MarkerPos(direct=1 low=1 noPrice=1)") && text.Length<920,"compact per-position reasons");
  Check(text.Contains("drawLayoutMs=100.0 drawPrepareMs=100.0 drawRatesMs=100.0 drawPositionMs=100.0 drawLabelsMs=200.0 drawCleanupMs=100.0 drawPanelMs=100.0 drawHoverMs=100.0 drawOtherMs=100.0 positionsReused=1 markerAttempts=3 markersVisible=2 drawWidthMs=40.0 drawHeightMs=60.0 drawCheckMs=20.0 drawViewMs=30.0 drawProjectionMs=50.0"),"accumulation, residual, failed attempts and rollback");
  timing.begin(17000000,false);timing.enter(observationDraw,17000000);
  draw=timing.getDrawTiming();draw.add(markerRates,0,99999);draw.countMarker(true);
  Check(timing.finish(17099999,360000,1)=="","fast draw does not log");
  timing.begin(18000000,false);text=timing.finish(19000000,360001,0);
  Check(!text.Contains("MarkerPos("),"position reasons belong only to the selected update");
  Check(text.Contains("drawLayoutMs=0.0 drawPrepareMs=0.0 drawRatesMs=0.0 drawPositionMs=0.0 drawLabelsMs=0.0 drawCleanupMs=0.0 drawPanelMs=0.0 drawHoverMs=0.0 drawOtherMs=0.0 positionsReused=0 markerAttempts=0 markersVisible=0 drawWidthMs=0.0 drawHeightMs=0.0 drawCheckMs=0.0 drawViewMs=0.0 drawProjectionMs=0.0"),"no previous draw carried to early exit");
  timing.begin(20000000,false);timing.setQueryTimes(700000,400000,100000);
  timing.enter(observationDatabase,20000000);
  Check(timing.finish(21000000,1,0)=="","rewind");
  timing.begin(0,false);
  Check(timing.finish(0,60001,0).Contains("dbOtherMs=0.0"),"database residual cannot underflow");
  timing.begin(0,false);Check(timing.finish(99999,120001,0)=="","exclude below 100ms");
  timing.begin(0,false);Check(timing.finish(100000,120002,1)=="","include exactly 100ms");
  timing.begin(0,false);text=timing.finish(1,180001,0);
  Check(text.Contains("totalMs=100.0") && text.Contains("records=1 ") && text.EndsWith("peakAgeMs=59999"),"threshold");
  timing.begin(1,false);Check(timing.finish(0,240001,0)=="","invalid elapsed and no repeated peak");
  string[] paths={"skip","range","cache","full","incremental","range-delta","read-failed"};
  var values=(ENUM_M5_OBSERVATION_READ_PATH[])Enum.GetValues(typeof(ENUM_M5_OBSERVATION_READ_PATH));
  Check(values.Length==paths.Length,"all paths covered");
  for(int i=0;i<paths.Length;i++){
   timing.begin(20000000,false);
   if(i!=0)timing.setPath(values[i]);
   text=timing.finish(21000000,420001+(ulong)i*60000,0);
   Check(text.Contains(" path="+paths[i]+" "),"path label "+paths[i]);
  }
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(with_read_paths(source), '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
