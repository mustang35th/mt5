"""Exercise production event/gap correlation with a deterministic microsecond clock."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.elliot_controller_fixture import delegate
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp
from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class


def event_timing_fixture():
    path = DIRECTORY / 'Timing/ZigZagElliotEventTiming.mqh'
    text = (DIRECTORY / "Timing/ZigZagElliotGapTiming.mqh").read_text(encoding="utf-8-sig")
    start = text.index("struct ZigZagElliotGapDetail")
    detail = text[start:text.index("};", start) + 1]
    detail = re.sub(r'^    (ulong|long|int|datetime|ZigZagElliotEventType) ', r'    public \1 ', detail, flags=re.M)
    start = text.index("struct ZigZagElliotGapSnapshot")
    snapshot = text[start:text.index("};", start) + 1].replace("struct ", "class ")
    snapshot = re.sub(r'^    (ulong|ZigZagElliotGapDetail) ', r'    public \1 ', snapshot, flags=re.M)
    source = detail + '\n' + snapshot + '\n' + csharp_class(path, 'ZigZagElliotEventTiming')
    timer_path = DIRECTORY / 'Timing/ZigZagElliotTimerTiming.mqh'
    totals = csharp_class(timer_path, 'ZigZagElliotSlowTimerTotals').split('class ZigZagElliotTimerTiming')[0]
    source += totals.replace('ulong &fromElapsed[]', 'ulong[] fromElapsed')
    for name, field in (("ZigZagElliotTimerTiming", "timer"), ("ZigZagElliotGapTiming", "gaps"),
                        ("ZigZagElliotGapActivity", "activity")):
        source += csharp_class(DIRECTORY / "Timing" / (name + ".mqh"), name)
        source = source.replace(f"{name} {field};", f"{name} {field}=new {name}();")
    update = csharp_class(DIRECTORY / "Timing/ElliotUpdateDetail.mqh", "ElliotUpdateDetail")
    update = re.sub(r"^    static (void|ulong) ", r"    public static \1 ", update, flags=re.M)
    source += update.replace("ElliotUpdatePart", "int")
    source = source.replace('ZigZagElliotSlowTimerTotals slowTotals;',
                            'ZigZagElliotSlowTimerTotals slowTotals=new ZigZagElliotSlowTimerTotals();')
    source = source.replace("ElliotUpdateDetail::", "ElliotUpdateDetail.")
    source = source.replace("DrawWorkload::", "DrawWorkload.")
    common = ROOT / "Include/Mstng/Common"
    timing = common / "AlertSaveTiming.mqh"
    names = re.findall(r"^    (alertSave\w+),?$", timing.read_text(encoding="utf-8-sig"), re.M)
    parts = ",".join(f"{name}={index}" for index, name in enumerate(names))
    scope = csharp_class(timing, "AlertSaveTiming").replace("ENUM_ALERT_SAVE_PART", "int")
    scope = scope.replace("class AlertSaveTiming : Api {", "class AlertSaveTiming : Api, IDisposable {public const int " + parts + ";")
    scope = re.sub(r"ulong (\w+)\[alertSavePartCount\]", r"ulong[] \1=new ulong[alertSavePartCount]", scope)
    scope = scope.replace("~AlertSaveTiming()", "public void Dispose()")
    source += re.sub(r"^    static (void reset|string format)", r"    public static \1", scope, flags=re.M)
    counters = (common / "DrawWorkloadCounters.mqh").read_text(encoding="utf-8-sig")
    names = re.findall(r"^    ((?:pointCopy|alertRetry)\w+),", counters, re.M)
    constants = ",".join(f"{name}={index}" for index, name in enumerate(names))
    workload = (common / "DrawWorkload.mqh").read_text(encoding="utf-8-sig")
    source += "public class DrawWorkload : Api {public const int " + constants + ";"
    source += """
 public class Totals {public ulong[] checkDetails=new ulong[32];}
 public static Totals totals=new Totals();
 static bool active=true;
""" + extracted_methods(workload, ("startPointCopy", "recordPointCopy", "recordAlertRetry",
                                   "reset")).replace("ZeroMemory(totals);", "totals=new Totals();") + "}"
    source = re.sub(r"ulong (\w+)\[detailPartCount\];", r"ulong[] \1=new ulong[detailPartCount];", source)
    source = source.replace('ZigZagElliotGapSnapshot peak;', 'ZigZagElliotGapSnapshot peak=new ZigZagElliotGapSnapshot();')
    source = source.replace('ZeroMemory(this.peak);', 'this.peak = new ZigZagElliotGapSnapshot();')
    source = re.sub(r'ZeroMemory\((this\.\w+)\);', r'\1 = new ZigZagElliotGapDetail();', source)
    source = source.replace('ZigZagElliotEventType', 'int').replace('ZigZagElliotTimerPhase', 'int')
    source = re.sub(r'ulong (\w+)\[timerPhaseCount\];', r'ulong[] \1=new ulong[timerPhaseCount];', source)
    source = re.sub(r'ulong (\w+)\[elliotEventTypeCount\];', r'ulong[] \1=new ulong[7];', source)
    source = source.replace('    static int chartEventType(', '    public static int chartEventType(')
    source += csharp_class(DIRECTORY / "Analysis/ElliotPendingBarRange.mqh", "ElliotPendingBarRange")
    source = source.replace("ElliotPendingBarRange::", "ElliotPendingBarRange.")
    source = re.sub(r"^    static (datetime timeAt|int countPending|bool resolveSkipped)\(", r"    public static \1(", source, flags=re.M)
    source = source.replace("datetime &firstSkipped", "ref long firstSkipped").replace("datetime &lastSkipped", "ref long lastSkipped")
    source = source.replace("datetime ", "long ")
    source = re.sub(r"long &(fromTimes|fromVolumes)\[\]", r"long[] \1", source)
    source = re.sub(r"^    (?=(?:int|long) get(?:PendingBars|TickDelta)\()", "    public ", source, flags=re.M)
    source = source.replace("ArrayGetAsSeries(", "Series(").replace("ArraySize(", "Size(")
    return source.replace("(int)this.peakRedrawRequested", "Convert.ToInt32(this.peakRedrawRequested)")


API = r'''
using System;using System.Globalization;using System.Text.RegularExpressions;
public class Api {
 public const int detailAnalysisPrepare=0,detailStrengthWait=1,detailAlertDecision=2,detailAlertSave=3,
  detailAlertDisplay=4,detailPanelRestore=5,detailStatusRestore=6,
  detailChangePrepare=7,detailChangeView=8,detailChangeFit=9,detailChangeHorizontal=10,
  detailChangeWaves=11,detailChangeLayers=12,detailPartCount=13;
 public const int timerSavedDisplay=0,timerChartChange=1,timerAuxiliary=2,timerUpdate=3,timerAnalysis=4,
  timerWaveDraw=5,timerStatus=6,timerPanel=7,timerViewCache=8,timerChartRedraw=9,timerDiagnostics=10,timerPhaseCount=11;
 public const int elliotTimerEvent=0,elliotCalculateEvent=1,elliotMouseEvent=2,elliotClickEvent=3,
  elliotChartChangeEvent=4,elliotOtherChartEvent=5,elliotDiagnosticEvent=6,elliotEventTypeCount=7;
 public const int CHARTEVENT_MOUSE_MOVE=1,CHARTEVENT_CLICK=2,CHARTEVENT_OBJECT_CLICK=3,CHARTEVENT_CHART_CHANGE=4;
 public const int TIME_DATE=1,TIME_SECONDS=4;
 public static long[] seriesTimes,seriesVolumes;
 public static bool Series(long[] values){return values==seriesTimes || values==seriesVolumes;}
 public static int Size(long[] values){return values.Length;}
 public static string TimeToString(long value,int format){return value.ToString();}
 public static ulong clock;
 public static ulong GetMicrosecondCount(){return clock;}
 protected static void ArrayInitialize(ulong[] values,int value){Array.Clear(values,0,values.Length);}
 protected static string StringFormat(string format,params object[] args){
  int index=0;return Regex.Replace(format,@"%I64[du]|%\.1f|%s|%d",match=>{
   object value=args[index++];return match.Value=="%.1f"?Convert.ToDouble(value).ToString("F1",CultureInfo.InvariantCulture):Convert.ToString(value,CultureInfo.InvariantCulture);
  });
 }
 protected static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
'''


class EventTimingTests(unittest.TestCase):
    def test_alert_save_scopes_follow_workload_windows(self):
        source = API + event_timing_fixture() + r"""
public class Fixture : DrawWorkload {
 public string Run(){
  clock=100;reset(true);
  using(new AlertSaveTiming(AlertSaveTiming.alertSaveFrames)){clock+=30;}
  using(new AlertSaveTiming(AlertSaveTiming.alertSaveFrames,true)){clock+=15;}
  using(new AlertSaveTiming(AlertSaveTiming.alertSavePoints,true)){clock+=10;}
  using(new AlertSaveTiming(AlertSaveTiming.alertSaveFrames)){clock+=20;}
  Check(AlertSaveTiming.format()==" alertFramesCalls=2 alertFramesUs=50 alertCorrectedFramesCalls=1 alertCorrectedFramesUs=15 alertCorrectedPointsCalls=1 alertCorrectedPointsUs=10","separate corrected data");
  reset(false);
  using(new AlertSaveTiming(AlertSaveTiming.alertSaveJpy)){clock+=90;}
  Check(AlertSaveTiming.format()=="","disabled window");
  reset(true);
  Check(AlertSaveTiming.format()=="","new window");
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_timer_paths_and_independent_workload_counters(self):
        source = API + event_timing_fixture() + r'''
public class Fixture : DrawWorkload {
 public string Run(){
  var timing=new ZigZagElliotEventTiming();
  timing.record(elliotTimerEvent,0,1000,false);
  clock=1000;timing.beginTimer(true);timing.record(elliotTimerEvent,1000,2000,false);
  clock=2000;timing.beginTimer(true);timing.record(elliotTimerEvent,2000,3000,true);
  clock=3000;timing.beginTimer(false);timing.record(elliotTimerEvent,3000,4000,true);
  var values=totals.checkDetails;
  ulong launched=startPointCopy();clock+=35;recordPointCopy(launched,8);
  recordPointCopy(clock+1,4);
  Check(values[pointCopyCalls]==1 && values[pointCopyCount]==8 && values[pointCopyUs]==35,"point copies");
  recordAlertRetry(clock-80,false);recordAlertRetry(clock-30,true);recordAlertRetry(clock+1,false);
  Check(values[alertRetryCalls]==2 && values[alertRetryFailed]==1 && values[alertRetryUs]==110
    && values[alertRetryMaxUs]==80,"retry costs");
  reset(false);
  recordPointCopy(launched,8);recordAlertRetry(launched,false);
  Check(startPointCopy()==0 && totals.checkDetails[pointCopyCalls]==0 && totals.checkDetails[alertRetryCalls]==0,"disabled");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_detail_scope_closes_on_return_and_ignores_disabled_intervals(self):
        scope = csharp_class(DIRECTORY / "Timing/ElliotUpdateDetailScope.mqh", "ElliotUpdateDetailScope")
        scope = scope.replace(": Api", ": Api, IDisposable").replace("~ElliotUpdateDetailScope()", "public void Dispose()")
        scope = scope.replace("ElliotUpdatePart", "int").replace("ElliotUpdateDetail::", "ElliotUpdateDetail.")
        source = API + event_timing_fixture() + scope + r'''
public class Fixture : Api {
 void Prepare(bool enabled) {
  using(var prepare=new ElliotUpdateDetailScope(detailAnalysisPrepare,enabled)){
   clock+=25;
   if(enabled)return;
   clock+=100;
  }
 }
 public string Run(){
  clock=100;
  ElliotUpdateDetail.begin();
  Prepare(true);Prepare(false);Prepare(true);
  ElliotUpdateDetail.stop();Prepare(true);
  Check(ElliotUpdateDetail.read(detailAnalysisPrepare)==50,"early return and disabled scope");
  Check(ElliotUpdateDetail.read(detailStrengthWait)==0,"unrelated phase");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_activity_keeps_pre_recovery_snapshot_of_largest_gap(self):
        source = API + event_timing_fixture() + r'''
public class Fixture : Api {
 public string Run(){
  var timing=new ZigZagElliotEventTiming();
  timing.recordCalculation(2,0,120,new long[]{60,120},new long[]{50,7},60);
  timing.captureNormalTimer(1000,-1,20000);
  timing.recordAnalysis(1001);
  timing.record(elliotTimerEvent,0,100000,true);
  timing.recordCalculation(2,2,120,new long[]{60,120},new long[]{50,10},120);
  timing.record(elliotCalculateEvent,200000,300000,false);
  timing.record(elliotTimerEvent,400000,450000,false);
  seriesTimes=new long[]{180,120,60};
  timing.recordCalculation(3,2,180,seriesTimes,new long[]{50,12,5},120);
  timing.record(elliotCalculateEvent,500000,600000,false);
  seriesVolumes=new long[]{2,6,12,50};
  timing.recordCalculation(4,3,86400,new long[]{60,120,180,86400},seriesVolumes,120);
  timing.record(elliotCalculateEvent,700000,800000,false);
  timing.captureNormalTimer(1010,4321,30000);
  timing.recordAnalysis(1011);
  timing.record(elliotTimerEvent,10000000,10100000,true);
  timing.captureNormalTimer(1016,0);
  timing.record(elliotTimerEvent,16000000,16100000,true);
  string log=timing.takeLog(16100000);
  Check(log.Contains("gapCount=2 gapMs=9900.0") && log.Contains("betweenCalculate(count=3"),log);
  Check(log.Contains("GapClock(startTickMs=20000 endTickMs=30000)"),log);
  Check(log.Contains("GapActivity(prevTimerLocal=1000 prevAnalysisLocal=1001 analysisOverdueMs=4321 tickDelta=13 pendingBars=2)"),log);
  timing.reset();
  timing.captureNormalTimer(2000,-1);
  timing.record(elliotTimerEvent,0,100000,true);
  timing.captureNormalTimer(2006,-1);
  timing.record(elliotTimerEvent,6000000,6100000,true);
  log=timing.takeLog(6100000);
  Check(log.Contains("prevTimerLocal=2000 prevAnalysisLocal=- analysisOverdueMs=-1 tickDelta=0 pendingBars=-1"),log);
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_activity_unknowns_and_new_baseline(self):
        source = API + event_timing_fixture() + r'''
public class Fixture : Api {
 public string Run(){
  var activity=new ZigZagElliotGapActivity();
  activity.reset();
  var bars=new long[]{60,120};
  activity.observe(2,0,120,bars,new long[]{1,8},0);
  Check(activity.getTickDelta()==-1 && activity.getPendingBars()==-1,"missing baseline");
  activity.beginWindow();
  activity.observe(2,2,120,bars,new long[]{1,9},120);
  Check(activity.getTickDelta()==1 && activity.getPendingBars()==0,"processed current bar");
  activity.observe(2,2,120,bars,new long[]{1,2},120);
  Check(activity.getTickDelta()==-1,"volume rollback");
  activity.beginWindow();
  activity.observe(2,0,120,bars,new long[]{1,99},60);
  Check(activity.getTickDelta()==-1 && activity.getPendingBars()==1,"history reload");
  activity.beginWindow();
  seriesTimes=new long[]{240,180,120,60};
  activity.observe(4,2,240,seriesTimes,new long[]{1,99,5,2},60);
  Check(activity.getTickDelta()==-1 && activity.getPendingBars()==3,"multiple bars skipped");
  activity.beginWindow();
  activity.observe(4,4,240,seriesTimes,new long[0],30);
  Check(activity.getTickDelta()==-1 && activity.getPendingBars()==-1,"missing processed bar and volume");
  activity.observe(0,0,0,new long[0],new long[0],30);
  Check(activity.getPendingBars()==-1,"missing chart series");
  activity.reset();
  activity.observe(2,0,120,bars,new long[]{5,8},120);
  activity.beginWindow();
  seriesVolumes=new long[]{3,10,5};
  activity.observe(3,2,180,new long[]{60,120,180},seriesVolumes,120);
  Check(activity.getTickDelta()==5 && activity.getPendingBars()==1,"independent volume series on bar change");
  seriesTimes=new long[]{240,180,120,60};
  activity.observe(4,3,240,seriesTimes,new long[]{5,10,2,1},180);
  Check(activity.getTickDelta()==-1,"previous bar volume rolled back");
  activity.observe(4,4,240,seriesTimes,new long[]{5,10,2,3},180);
  Check(activity.getTickDelta()==-1,"invalid delta persists until next window");
  activity.beginWindow();
  activity.observe(4,4,240,seriesTimes,new long[]{5,10,2,4},180);
  Check(activity.getTickDelta()==1,"next window uses latest volume");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_timer_detail_uses_only_the_longest_timer_and_its_own_end_time(self):
        source = API + event_timing_fixture() + r'''
public class Fixture : Api {
 public string Run(){
  var timing=new ZigZagElliotEventTiming();
  clock=0;timing.beginTimer(false);
  clock=45000;timing.markTimer(timerSavedDisplay);
  timing.record(elliotTimerEvent,0,49999,true);
  Check(timing.takeLog(49999)=="","below 50ms stays quiet");
  timing.record(elliotTimerEvent,150000,200000,true);
  Check(timing.takeLog(200000).Contains("Timer(count=1 maxMs=50.0)"),"50ms event boundary");
  timing.reset();
  clock=1000000;timing.beginTimer(true);
  clock+=600000;timing.markTimer(timerSavedDisplay);
  clock+=300000;timing.markTimer(timerChartChange);
  clock+=100000;timing.markTimer(timerPanel);
  timing.record(elliotTimerEvent,1000000,clock,false);
  string log=timing.takeLog(clock);
  Check(log.Contains("Timer(count=1 maxMs=1000.0) TimerDetail(path=chart ageMs=0.0 savedMs=600.0 chartMs=300.0")
    && log.Contains("panelMs=100.0 diagnosticsMs=0.0 otherMs=0.0)"),"exact threshold and chart-only panel");
  timing.recordDiagnostic(clock,clock);
  clock=3000000;timing.beginTimer(false);
  clock+=500000;timing.markTimer(timerUpdate);
  timing.record(elliotTimerEvent,3000000,4100000,true);
  clock=5010000;timing.beginTimer(true);
  clock+=400000;timing.markTimer(timerSavedDisplay);
  for(int part=detailChangePrepare;part<=detailChangeLayers;part++){
   ulong before=ElliotUpdateDetail.start();
   clock+=(ulong)(part-detailChangePrepare+1)*4000;
   ElliotUpdateDetail.finish(part,before);
  }
  clock+=16000;timing.markTimer(timerChartChange);
  clock+=20000;timing.markTimer(timerAuxiliary);
  clock+=20000;timing.markTimer(timerUpdate);
  clock+=140000;timing.markTimer(timerAnalysis);
  clock+=500000;timing.markTimer(timerWaveDraw);
  ulong start=ElliotUpdateDetail.start();
  clock+=10000;ulong save=ElliotUpdateDetail.start();
  clock+=30000;ElliotUpdateDetail.finish(detailAlertSave,save);
  ElliotUpdateDetail.finish(detailAlertDecision,start);timing.markTimer(timerUpdate);
  clock+=50000;timing.markTimer(timerStatus);
  clock+=15000;timing.markTimer(timerPanel);
  clock+=1000;timing.markTimer(timerViewCache);
  clock+=64000;timing.markTimer(timerChartRedraw);
  clock+=10000;timing.markTimer(timerDiagnostics);
  timing.record(elliotTimerEvent,5000000,6400000,true);
  clock=7000000;timing.beginTimer(false);
  clock+=990000;timing.markTimer(timerAnalysis);
  timing.record(elliotTimerEvent,7000000,8200000,true);
  Check(timing.takeLog(61999999)=="","wait for log window");
  log=timing.takeLog(62000000);
  Check(log.Contains("Timer(count=3 maxMs=1400.0) TimerDetail(path=combined ageMs=55600.0 savedMs=400.0 chartMs=100.0 auxMs=20.0 updateMs=60.0 analysisMs=140.0 drawMs=500.0 statusMs=50.0 panelMs=80.0 diagnosticsMs=10.0 otherMs=40.0) DrawFinish(panelDrawMs=15.0 viewCacheMs=1.0 chartRedrawMs=64.0 redrawRequested=1)"),log);
  Check(log.Contains("SlowTotal(analysisUs=1130000 drawUs=500000 statusUs=50000 panelUs=80000 auxUs=20000 updateUs=560000"),log);
  Check(log.Contains("alertDecisionMs=40.0 alertSaveMs=30.0"),"nested save stays in peak event");
  Check(log.Contains("ChartChangeDetail(prepareMs=4.0 viewMs=8.0 fitMs=12.0 horizontalMs=16.0 wavesMs=20.0 layersMs=24.0)"),
   "chart subphases belong to the peak event and do not inflate chartMs");
  timing.reset();clock=0;timing.beginTimer(false);
  clock=1000000;timing.markTimer(timerAnalysis);
  timing.record(elliotTimerEvent,0,clock,true);
  Check(timing.takeLog(clock).Contains("TimerDetail(path=normal"),"normal timer");
  timing.markTimer(timerPanel);
  timing.record(elliotTimerEvent,2000000,3000000,false);
  log=timing.takeLog(61000000);
  Check(log.Contains("alertDecisionMs=0.0 alertSaveMs=0.0"),"no stale nested save");
  Check(!log.Contains("ChartChangeDetail("),"no stale chart detail on early return");
  Check(log.Contains("TimerDetail(path=early") && log.Contains("analysisMs=0.0") && log.Contains("otherMs=1000.0") && log.Contains("redrawRequested=0"),"no stale detail on early return");
  timing.record(elliotCalculateEvent,62000000,64000000,false);
  Check(!timing.takeLog(121000000).Contains("TimerDetail"),"other events never inherit timer detail");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_gap_snapshot_throttle_and_unmeasured_time(self):
        source = API + event_timing_fixture() + r'''
public class Fixture : Api {
 public string Run(){
  var timing=new ZigZagElliotEventTiming();
  Check(timing.takeLog(0)=="","initial state");
  timing.record(elliotCalculateEvent,0,500000,false);
  timing.record(elliotTimerEvent,1000000,1200000,true);
  timing.record(elliotCalculateEvent,1300000,2800000,false);
  timing.record(elliotMouseEvent,3000000,3200000,false);
  timing.record(elliotClickEvent,3300000,3600000,false);
  timing.record(elliotChartChangeEvent,3700000,3800000,false);
  timing.record(elliotOtherChartEvent,3900000,4000000,false);
  timing.record(elliotTimerEvent,4100000,4500000,false);
  timing.recordDiagnostic(4600000,4700000);
  timing.record(elliotTimerEvent,7200000,7500000,true);
  string log=timing.takeLog(7500000);
  Check(log.Contains("Calculate(count=2 maxMs=1500.0)"),"whole slow calculate recorded");
  Check(log.Contains("gapCount=1 gapMs=6000.0 coveredMs=2700.0 unattributedMs=3300.0 entryIntervalMs=6200.0 previousTimerMs=200.0 currentTimerMs=300.0 gapAgeMs=300.0"),"gap excludes both adjacent timers");
  Check(log.Contains("betweenCalculate(count=1 totalMs=1500.0 maxMs=1500.0)"),"pre-first-timer calculation excluded");
  Check(log.Contains("betweenTimer(count=1 totalMs=400.0 maxMs=400.0)"),"partial timer belongs to gap");
  Check(log.Contains("GapDetail(timerWaitMaxMs=2900.0 quietMaxMs=2500.0 after=Diagnostic before=Timer quietEndAgeMs=300.0)"),log);
  Check(log.Contains("betweenDiagnostic(count=1 totalMs=100.0 maxMs=100.0)"),"diagnostic cost is explicit");
  timing.recordDiagnostic(7500000,8000000);
  timing.record(elliotMouseEvent,8100000,9200000,false);
  timing.record(elliotTimerEvent,14000000,14200000,true);
  timing.record(elliotClickEvent,15000000,16000000,false);
  timing.record(elliotTimerEvent,20000000,20100000,true);
  Check(timing.takeLog(67999999)=="","60 seconds measured after log completion");
  log=timing.takeLog(68000000);
  Check(log.Contains("gapCount=2 gapMs=6500.0 coveredMs=1600.0 unattributedMs=4900.0"),"maximum gap keeps its own snapshot");
  Check(log.Contains("GapDetail(timerWaitMaxMs=6500.0 quietMaxMs=4800.0 after=MouseMove before=Timer quietEndAgeMs=54000.0)"),log);
  Check(log.Contains("betweenMouseMove(count=1 totalMs=1100.0") && !log.Contains("betweenClick("),"later smaller gap does not replace matching events");
  Check(log.Contains("Click(count=1 maxMs=1000.0)"),"slow event counts are independent of gap snapshot");
  Check(timing.takeLog(128000000)=="","no duplicate output");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_longest_unmeasured_interval_between_events_and_timer_wait(self):
        source = API + event_timing_fixture() + r'''
public class Fixture : Api {
 public string Run(){
  var timing=new ZigZagElliotEventTiming();
  timing.record(elliotTimerEvent,0,200000,true);
  timing.record(elliotCalculateEvent,400000,500000,false);
  timing.record(elliotChartChangeEvent,4600000,4900000,false);
  timing.record(elliotTimerEvent,5100000,5200000,false);
  timing.record(elliotTimerEvent,6200000,6400000,true);
  string log=timing.takeLog(6500000);
  Check(log.Contains("GapDetail(timerWaitMaxMs=4900.0 quietMaxMs=4100.0 after=Calculate before=ChartChange quietEndAgeMs=1900.0)"),log);
  timing.reset();
  timing.record(elliotTimerEvent,0,100000,true);
  timing.record(elliotTimerEvent,5100000,5200000,true);
  log=timing.takeLog(5200000);
  Check(log.Contains("GapDetail(timerWaitMaxMs=5000.0 quietMaxMs=5000.0 after=Timer before=Timer quietEndAgeMs=100.0)"),log);
  timing.reset();
  timing.record(elliotTimerEvent,0,100000,true);
  timing.record(elliotCalculateEvent,100000,5100000,false);
  timing.record(elliotTimerEvent,5100000,5200000,true);
  log=timing.takeLog(5200000);
  Check(log.Contains("GapDetail(timerWaitMaxMs=5000.0 quietMaxMs=0.0)") && !log.Contains(" after="),log);
  timing.reset();
  timing.record(elliotTimerEvent,0,100000,true);
  timing.record(elliotCalculateEvent,3000000,3100000,false);
  timing.record(elliotTimerEvent,2000000,2100000,false);
  timing.record(elliotTimerEvent,7100000,7200000,true);
  Check(!timing.takeLog(7200000).Contains("gapMs="),"clock rollback inside a gap discards the incomplete window");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_mid_gap_log_slow_timer_boundaries_and_reset(self):
        source = API + event_timing_fixture() + r'''
public class Fixture : Api {
 public string Run(){
  var timing=new ZigZagElliotEventTiming();
  timing.record(elliotTimerEvent,0,100000,true);
  timing.record(elliotCalculateEvent,200000,1200000,false);
  Check(timing.takeLog(1200000).Contains("Calculate(count=1 maxMs=1000.0)"),"slow events can log between timers");
  timing.recordDiagnostic(1200000,1300000);
  timing.record(elliotTimerEvent,5100000,5300000,true);
  string log=timing.takeLog(61300000);
  Check(log.Contains("gapMs=5000.0 coveredMs=1100.0 unattributedMs=3900.0"),"mid-gap output does not erase coverage");
  timing.reset();
  timing.record(elliotTimerEvent,0,20000000,true);
  timing.record(elliotTimerEvent,20100000,20200000,true);
  log=timing.takeLog(20200000);
  Check(log.Contains("Timer(count=2 maxMs=20000.0)") && !log.Contains("gapMs="),"slow timer is not mislabeled as an external gap");
  timing.reset();
  timing.record(elliotTimerEvent,10000000,11000000,true);
  timing.record(elliotMouseEvent,10,5,false);
  timing.record(elliotTimerEvent,100,200,true);
  timing.record(elliotTimerEvent,300,400,true);
  log=timing.takeLog(400);
  Check(!log.Contains("gapMs="),"clock rollback cannot underflow gap");
  timing.reset();
  timing.record(elliotTimerEvent,50001,100000,true);
  timing.record(elliotClickEvent,250000,299999,false);
  timing.record(elliotTimerEvent,5099999,5100000,true);
  Check(timing.takeLog(5100000)=="","below-threshold events and gaps are quiet");
  Check(ZigZagElliotEventTiming.chartEventType(CHARTEVENT_MOUSE_MOVE)==elliotMouseEvent,"mouse classification");
  Check(ZigZagElliotEventTiming.chartEventType(CHARTEVENT_OBJECT_CLICK)==elliotClickEvent,"object click classification");
  Check(ZigZagElliotEventTiming.chartEventType(CHARTEVENT_CLICK)==elliotClickEvent,"chart click classification");
  Check(ZigZagElliotEventTiming.chartEventType(CHARTEVENT_CHART_CHANGE)==elliotChartChangeEvent,"resize classification");
  Check(ZigZagElliotEventTiming.chartEventType(999)==elliotOtherChartEvent,"other classification");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_indicator_memory_local_windows_and_aggregation(self):
        src=(ROOT / 'Include/Mstng/Common/IndicatorMemoryTiming.mqh').read_text(encoding='utf-8-sig')
        body=method(src,'recordTimer')
        fields='\n'.join(re.findall(r'(?m)^ +static .*?;',body))
        body=re.sub(r'(?m)^ +static .*?;','',body)
        body=body.replace('Logger logger(LOG_INFO);','').replace('__FUNCTION__','"Timer"').replace('Util::','').replace('datetime ','long ')
        code="""using System;
public class Fixture {
 static long now,chart=43;static int logged;static bool tester;
 static ulong end;const int MQL_MEMORY_USED=1;
 static long TimeLocal(){return now;}
 static ulong GetMicrosecondCount(){return end;}
 static long ChartID(){return chart;}
 static bool isStrategyTester(){return tester;}
 static int MQLInfoInteger(int n){return 16;}
 static string StringFormat(string fmt,long id,int mem,int count,ulong total,ulong maximum){return count+"/"+total+"/"+maximum;}
 class Logger { public string last;public void info(string n,string msg){logged++;last=msg;} }
 static Logger logger=new Logger();
 static void Check(bool ok){if(!ok)throw new Exception("time="+now+" log="+logger.last);}
"""+fields.replace("datetime ","long ")+"""
 static bool inWindow(long fromTime){"""+method(src,'inWindow')+"""}
 static void recordTimer(ulong fromStart){"""+body+"""}
 public static string Run(){
  for(int i=0;i<86400;i++){
   int minute=i/60;
   Check(inWindow(i)==((minute>=400 && minute<436)||(minute>=1120 && minute<1156)));
  }
  now=24000; tester=true;end=120;recordTimer(100);Check(logged==0);
  tester=false;recordTimer(100);Check(logger.last=="1/20/20");
  now++;recordTimer(10);now++;recordTimer(110);Check(logged==1);
  now++;recordTimer(80);Check(logged==2 && logger.last=="3/160/110");
  now+=100;recordTimer(100);Check(logged==3 && logger.last=="1/20/20");
  now--;recordTimer(100);Check(logged==4);
  now=26160;recordTimer(100);Check(logged==4);
  now=67200;recordTimer(90);Check(logged==5 && logger.last=="1/30/30");
  return "OK";
 }
}"""
        self.assertIn('OK', run_csharp(code, '[Fixture]::Run()'))

    def test_outer_event_wrappers_include_preparation_and_returned_draws(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        methods = extracted_methods(indicator, ('OnCalculate', 'OnTimer', 'OnChartEvent'))
        methods = methods.replace('int32_t', 'int')
        source = API + event_timing_fixture() + r'''
public class Controller : Api {
 public ulong measured;public int lastType;public bool early;
 public void recordLiveCalculation(int total,int previous,long bar,long[] times,long[] volumes){
  Check(total==1 && bar==123 && volumes[0]==1,"chart input forwarded");
 }
 public void updateRankDeltaBand(int total,int previous,long[] times){clock+=200000;}
 public int onCalculate(int total,int previous,long time){clock+=300000;clock+=400000;return early?0:total;}
 public void onTimer(){clock+=500000;}
 public void onChartEvent(int id,string name,int x,int y){clock+=600000;}
 public void completeEventTiming(int type,ulong start){measured=clock-start;lastType=type;}
}
public class Fixture : Api {
 static class ElliotFitChartRange {
  public static void capture(int total,int previous,long bar,double[] high,double[] low){
   Check(total==1 && previous==0 && bar==123 && high[0]==3 && low[0]==2,"FIT chart input forwarded");
   clock+=10000;
  }
 }
 static class IndicatorMemoryTiming {
  public static int samples;
  public static void recordTimer(ulong start){Check(clock-start==500000,"memory sample covers timer");samples++;}
 }
 Controller gController=new Controller();
 static int ArraySize<T>(T[] values){return values.Length;}
 static bool ArrayGetAsSeries(long[] times){return false;}
 public string Run(){
  var times=new long[]{123};var prices=new double[]{1};var volumes=new long[]{1};var spreads=new int[]{1};
  var highs=new double[]{3};var lows=new double[]{2};
  Check(OnCalculate(1,0,times,prices,highs,lows,prices,volumes,volumes,spreads)==1 && gController.measured==910000,"preparation and returned drawing included");
  gController.early=true;
  Check(OnCalculate(1,0,times,prices,highs,lows,prices,volumes,volumes,spreads)==0 && gController.measured==910000,"early controller return is still measured");
  OnTimer();Check(gController.measured==500000 && gController.lastType==elliotTimerEvent,"raw timer measured");
  OnChartEvent(CHARTEVENT_MOUSE_MOVE,0,0,"");Check(gController.measured==600000 && gController.lastType==elliotMouseEvent,"mouse measured");
  gController=null;OnTimer();OnChartEvent(999,0,0,"");
  Check(IndicatorMemoryTiming.samples==1,"only the bound timer contributes to memory samples");
  Check(OnCalculate(1,0,times,prices,highs,lows,prices,volumes,volumes,spreads)==1,"unbound controller safe");
  return "PASS";
 }
'''+methods+'}'
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_controller_reports_log_cost_without_recursive_output(self):
        controller = (DIRECTORY / 'ZigZagElliotController.mqh').read_text(encoding='utf-8-sig')
        body = delegate(method(controller, 'completeEventTiming'), 'ElliotUpdateDiagnostics',
                        'completeEventTiming', keep_params=2)
        completion = 'void completeEventTiming(int fromType,ulong fromStarted){' + body + '}'
        source = API + event_timing_fixture() + r'''
public class Logger : Api {
 public string message;public int calls;
 public void info(string method,string text){calls++;message=text;clock+=2000000;}
}
public class Fixture : Api {
 const string __FUNCTION__="completeEventTiming";
 bool timerMode=true,normalTimerEvent=true;
 ZigZagElliotEventTiming eventTiming=new ZigZagElliotEventTiming();
 Logger logger=new Logger();
 public string Run(){
  clock=100000;completeEventTiming(elliotTimerEvent,60000);
  clock=1200000;completeEventTiming(elliotCalculateEvent,200000);
  Check(logger.calls==1,"one slow calculation logs once");
  clock=6200000;completeEventTiming(elliotTimerEvent,6100000);
  Check(logger.calls==1,"slow diagnostic write cannot recurse");
  clock=63300000;normalTimerEvent=false;completeEventTiming(elliotTimerEvent,63300000);
  Check(logger.calls==2 && logger.message.Contains("gapMs=6000.0 coveredMs=3000.0 unattributedMs=3000.0"),"actual controller captures its diagnostic write in the gap");
  Check(logger.message.Contains("betweenDiagnostic(count=1 totalMs=2000.0 maxMs=2000.0)"),"diagnostic contribution identified");
  timerMode=false;clock=999000000;completeEventTiming(elliotCalculateEvent,0);
  Check(logger.calls==2,"tester path remains quiet");
  return "PASS";
 }
'''+completion+'}'
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
