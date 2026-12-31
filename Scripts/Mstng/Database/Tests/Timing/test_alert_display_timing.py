"""Exercise production alert timing and peak selection with a deterministic clock."""
import sys
import re
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import draw_sync_policy_fixture, method, run_csharp
from Timing.test_wave_draw_timing import API, DIRECTORY, STATS, timing_fixture


class AlertDisplayTimingTests(unittest.TestCase):
    def test_timer_display_state_sampling(self):
        unit = (STATS.parent.parent / 'Draw/Cache/DrawChartActivity.mqh').read_text(encoding='utf-8-sig')
        sample = method(unit, 'recordTimer').replace('DrawWorkload::', '')
        chart = (STATS.parent.parent / 'Draw/Cache/DrawChartVisibility.mqh').read_text(encoding='utf-8-sig')
        view = chart[chart.index('class DrawChartVisibility'):chart.rindex('};') + 1]
        view = view.replace("public:", "").replace("private:", "").replace("ENUM_DRAW_WORKLOAD_GROUP", "int")
        view = view.replace(") const {", ") {").replace("const ulong", "ulong").replace("const bool", "bool")
        view = re.sub(r"^    (?=(?:void |int |bool |DrawChartVisibility\())", "    public ", view, flags=re.M)
        view = view.replace('DrawSyncTiming::chartInteger', 'ChartGetInteger')
        view = view.replace(', 0, value)', ', 0, out value)').replace(', 0, maximized)', ', 0, out maximized)')
        for key, value in re.findall(r'^const ulong (drawActivity\w+) = (\d+);', chart, re.M):
            view = view.replace(key, value)
        read = view + '\n static DrawChartVisibility visibility=new DrawChartVisibility();'
        queue = (STATS.parent.parent / 'Draw/Cache/DrawRegularWaveQueue.mqh').read_text(encoding='utf-8-sig')
        read += '\n' + re.search(r'enum RegularWaveRequest \{[^}]+\}', queue)[0]
        read += '\n const RegularWaveRequest regularWaveNewBar=RegularWaveRequest.regularWaveNewBar;'
        read += '\n const RegularWaveRequest regularWaveSameBar=RegularWaveRequest.regularWaveSameBar;'
        body = queue[queue.index('class DrawRegularWaveQueue'):queue.rindex('};') + 1]
        body = body.replace('public:', '').replace('private:', '').replace('const ', '').replace('datetime ', 'long ')
        body = re.sub(r'^    (?=(?:void|bool) )', '    public ', body, flags=re.M)
        for key, value in re.findall(r'^const ulong (regularWave\w+) = (\d+);', queue, re.M):
            body = body.replace(key, value)
        read += '\n' + body.replace('DrawWorkload::', '').replace('DrawSyncPolicy::', '')
        read += '\n static DrawRegularWaveQueue regular=new DrawRegularWaveQueue();'
        for name, signature in [
            ('pollDisplay', 'ulong pollDisplay(ulong fromNow)'), ('noticeInteraction', 'void noticeInteraction()'),
            ('queueRegular', 'bool queueRegular(long fromBar,RegularWaveRequest fromRequest=regularWaveNewBar)'), ('takeRegular', 'bool takeRegular()'),
            ('cancelRegular', 'void cancelRegular()'),
            ('behind', 'bool behind()'), ('minimized', 'bool minimized()'),
            ('isBackground', 'bool isBackground()'), ('deferIdleFit', 'bool deferIdleFit()'),
            ('deferWaveDraw', 'bool deferWaveDraw()'), ('deferWaves', 'bool deferWaves(bool fromFitOnly)'), ('deferPanel', 'bool deferPanel()'),
            ('needsWaves', 'bool needsWaves()'), ('wavesDrawn', 'void wavesDrawn(bool fromComplete)'),
            ('panelDrawn', 'void panelDrawn(bool fromComplete)'), ('beginRestore', 'void beginRestore()'),
            ('finishDisplay', 'void finishDisplay()')]:
            body = method(unit, name).replace('DrawWorkload::', '').replace('DrawSyncPolicy::', '').replace('datetime ', 'long ')
            read += '\n static ' + signature + '{' + body + '}'
        program = r'''
using System;
public class Fixture {
 const int CHART_IS_MINIMIZED=1,CHART_BRING_TO_TOP=2,CHART_IS_MAXIMIZED=5;
 static bool wavesPending,panelPending,waveRestoreIncomplete;
 static ulong restoreStartedUs;
 const int backgroundWaveSkip=0,backgroundFitSkip=1,backgroundPanelSkip=2,frontRestoreCount=3,frontRestoreUs=4,frontRestoreMaxUs=5;
 const int backgroundVisibleWave=6,unknownDisplayWave=7;
 const int regularDrawQueued=8,regularDrawMerged=9,regularDrawExpired=10,regularDrawWaitUs=11,regularDrawWaitMaxUs=12;
 static long bar=1200;
 static ulong shift;
 const int _Symbol=1,_Period=1;
 static long iTime(int symbol,int frame,int index){return bar;}
 static ulong getDisplayShift(){return shift;}
 const int backgroundRepeatQueued=13,backgroundRepeatTaken=14;
 static int[] metrics=new int[15];
 static void recordCheck(int key){metrics[key]++;}
 static void recordStatus(int key,int peak,ulong us){metrics[key]+=(int)us;}
 static ulong GetMicrosecondCount(){return now*1000;}
 const int workloadTimerMinimized=1,workloadTimerTop=2,workloadTimerBehind=3,workloadTimerUnknown=4;
 static ulong now=1;static int reads,mode=2,last;
 static ulong GetTickCount64(){return now;}
 static bool isActive(){return true;}
 static double MathRound(double value){return Math.Round(value);}
 static bool ChartGetInteger(int chart,int key,int window,out long value){
  reads++;value=key==mode?1:0;return mode!=4;
 }
 static void recordOperation(int group,ulong elapsed){if(elapsed!=1250)throw new Exception("time");last=group;}
''' + read + r'''
 static void recordTimer(double fromMilliseconds){''' + sample + r'''}
 public static string Run(){
  pollDisplay(now);recordTimer(1.25);if(last!=2||reads!=2)throw new Exception("top");
  mode=1;now+=4999;pollDisplay(now);recordTimer(1.25);if(last!=2||reads!=2)throw new Exception("cached");
  now++;pollDisplay(now);recordTimer(1.25);if(last!=1||reads!=3||!deferIdleFit())throw new Exception("minimized");
  mode=5;now+=749;pollDisplay(now);if(reads!=3)throw new Exception("deferred cache");
  now++;pollDisplay(now);recordTimer(1.25);
  if(last!=3||!isBackground()||!deferWaveDraw()||!deferPanel()||!deferPanel()||needsWaves())throw new Exception("behind");
  mode=2;now+=1000;ulong start=pollDisplay(now);
  if(start==0||!needsWaves()||deferPanel())throw new Exception("restore");
  wavesDrawn(false);panelDrawn(false);now++;finishDisplay();
  if(needsWaves()||pollDisplay(now)!=start||metrics[3]!=0)throw new Exception("failed batch");
  wavesDrawn(true);finishDisplay();
  if(metrics[3]!=0||deferPanel())throw new Exception("panel still pending");
  panelDrawn(true);now++;finishDisplay();finishDisplay();
  if(pollDisplay(now)!=0||metrics[0]!=1||metrics[1]!=2||metrics[2]!=1||metrics[3]!=1||metrics[4]!=2000)
    throw new Exception("once");
  mode=3;now+=5000;pollDisplay(now);if(!isBackground()||deferWaveDraw()||metrics[6]!=1)throw new Exception("tiled");
  int tiledReads=reads;now+=5000;pollDisplay(now);now+=5000;pollDisplay(now);
  if(reads!=tiledReads+2||deferWaveDraw())throw new Exception("reuse only non-maximized");
  now+=5000;pollDisplay(now);if(reads!=tiledReads+5)throw new Exception("tiled expiry");
  mode=1;now+=5000;pollDisplay(now);noticeInteraction();if(deferPanel())throw new Exception("click");
  mode=1;now+=5000;pollDisplay(now);deferPanel();noticeInteraction();
  panelDrawn(true);now+=3;finishDisplay();
  if(metrics[3]!=2||metrics[4]!=5000)throw new Exception("click restored panel");
  pollDisplay(now);deferWaveDraw();noticeInteraction();wavesDrawn(false);now++;finishDisplay();
  if(metrics[3]!=2||needsWaves())throw new Exception("label retry");
  now++;pollDisplay(now);finishDisplay();
  if(restoreStartedUs!=0||metrics[3]!=2)throw new Exception("interrupted");
  deferWaveDraw();mode=2;now+=1000;pollDisplay(now);wavesDrawn(true);now++;finishDisplay();
  if(metrics[3]!=3||metrics[4]!=6000)throw new Exception("new restore");
  if(queueRegular(bar))throw new Exception("front queued");
  mode=3;now+=5000;pollDisplay(now);
  for(shift=0;shift<5;shift++){
   if(!queueRegular(bar))throw new Exception("missing queue");
   now+=249+shift*1000;if(takeRegular())throw new Exception("early");
   now++;if(!takeRegular()||takeRegular())throw new Exception("once");
  }
  queueRegular(bar);wavesDrawn(true);now+=3000;if(takeRegular()||metrics[9]!=1)throw new Exception("merged");
  queueRegular(bar);now+=3000;bar+=60;if(takeRegular()||metrics[10]!=1)throw new Exception("stale");
  queueRegular(bar);noticeInteraction();if(!takeRegular())throw new Exception("foreground");
  mode=3;pollDisplay(now);queueRegular(bar);mode=1;now+=5000;pollDisplay(now);
  if(takeRegular()||queueRegular(bar)||metrics[9]!=1)throw new Exception("minimized");
  noticeInteraction();if(!needsWaves())throw new Exception("restore queued");wavesDrawn(true);finishDisplay();
  mode=3;pollDisplay(now);shift=0;wavesDrawn(true);now+=15000;
  if(!queueRegular(bar,regularWaveSameBar)||takeRegular())throw new Exception("repeat wait");
  now+=6000;cancelRegular();if(!queueRegular(bar,regularWaveSameBar))throw new Exception("replace");
  now+=999;if(takeRegular())throw new Exception("repeat early");
  now++;if(!takeRegular()||takeRegular()||metrics[13]!=2||metrics[14]!=1)throw new Exception("repeat once");
  if(queueRegular(bar,regularWaveSameBar))throw new Exception("overdue draws immediately");
  wavesDrawn(false);if(queueRegular(bar,regularWaveSameBar))throw new Exception("retry without throttle");
  wavesDrawn(true);queueRegular(bar,regularWaveSameBar);noticeInteraction();
  if(!takeRegular()||queueRegular(bar,regularWaveSameBar))throw new Exception("flush repeat on foreground");
  mode=3;pollDisplay(now);now+=5000;pollDisplay(now);wavesDrawn(true);
  if(!queueRegular(bar,regularWaveSameBar))throw new Exception("stable window repeat");
  mode=2;now+=5000;pollDisplay(now);if(!takeRegular())throw new Exception("regular poll when pending");
  noticeInteraction();mode=3;pollDisplay(now);
  for(shift=0;shift<5;shift++){
   wavesDrawn(true);now+=15000;
   if(!queueRegular(bar,regularWaveSameBar))throw new Exception("repeat not scheduled");
   now+=6999+shift*1000;
   if(takeRegular())throw new Exception("repeat slot early");
   now++;if(!takeRegular()||takeRegular())throw new Exception("repeat slot deadline");
  }
  wavesDrawn(true);queueRegular(bar,regularWaveSameBar);bar+=60;now+=26000;
  if(takeRegular()||metrics[10]!=2||regular.isPending())throw new Exception("expired repeat");
  wavesDrawn(true);queueRegular(bar,regularWaveSameBar);mode=1;now+=5000;pollDisplay(now);
  if(takeRegular()||regular.isPending()||needsWaves())throw new Exception("hidden repeat");
  mode=2;now+=750;pollDisplay(now);
  if(!needsWaves()||takeRegular())throw new Exception("one restore instead of repeat");
  wavesDrawn(true);finishDisplay();
  if(needsWaves()||restoreStartedUs!=0||takeRegular())throw new Exception("restored once");
  mode=4;now=2;pollDisplay(now);recordTimer(1.25);if(last!=4||isBackground()||deferIdleFit())throw new Exception("unknown");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(program, '[Fixture]::Run()'))

    def test_chart_integer_waits_split_by_property(self):
        workload = STATS.with_name('DrawWorkload.mqh').read_text(encoding='utf-8-sig')
        body = method(workload, 'recordInteger').replace('ENUM_DRAW_CHECK_DETAIL', 'int')
        peak = method(workload, 'addAndTrackPeak')
        status = method(workload, 'recordStatus')
        program = '''
using System;
public class Waits {
 static bool active=true;
 class Totals {public ulong[] checkDetails=new ulong[21];}
 static Totals totals=new Totals();
 const int CHART_IS_MINIMIZED=0,CHART_BRING_TO_TOP=1,CHART_IS_MAXIMIZED=2,CHART_WIDTH_IN_PIXELS=3,
   CHART_HEIGHT_IN_PIXELS=4,CHART_SCALE=5,CHART_FIRST_VISIBLE_BAR=6,CHART_VISIBLE_BARS=7,CHART_SHIFT=8;
 const int integerMinimizedUs=0,integerTopUs=1,integerMaximizedUs=2,integerWidthUs=3,integerHeightUs=4,
   integerScaleUs=5,integerFirstUs=6,integerVisibleUs=7,integerShiftUs=8,integerOtherUs=9,
   integerVisibilityCalls=10,integerVisibilityMaxUs=11,integerRangeCalls=12,integerRangeMaxUs=13;
 const int chartIntegerWaitUs=14,chartDoubleWaitUs=15,slowInteger100=16,slowDouble100=17,
   regularDrawUs=18,regularDrawMaxUs=19,regularDrawPeakStartMs=20;
 static ulong tick=1000;
 static ulong GetTickCount64(){return tick;}
 static bool addAndTrackPeak(int fromTotal,ulong fromAmount,int fromPeak,ulong fromElapsed){''' + peak + '''}
 static void recordStatus(int fromTotal,int fromPeak,ulong fromElapsed){''' + status + '''}
 static void recordInteger(int fromProperty,ulong fromElapsed){''' + body + '''}
 public static string Run(){
  recordInteger(CHART_IS_MINIMIZED,9);recordInteger(CHART_BRING_TO_TOP,11);recordInteger(CHART_IS_MAXIMIZED,3);
  recordInteger(CHART_FIRST_VISIBLE_BAR,8);recordInteger(CHART_VISIBLE_BARS,0);recordInteger(CHART_SCALE,200);
  recordStatus(regularDrawUs,regularDrawMaxUs,5000);
  tick+=100;recordStatus(regularDrawUs,regularDrawMaxUs,5000);
  active=false;recordInteger(CHART_VISIBLE_BARS,90);recordStatus(regularDrawUs,regularDrawMaxUs,6000);
  var values=totals.checkDetails;
  if(values[regularDrawUs]!=10000||values[regularDrawMaxUs]!=5000||values[regularDrawPeakStartMs]!=995)
    throw new Exception("first peak start and cumulative time");
  if(values[integerVisibilityCalls]!=3||values[integerVisibilityMaxUs]!=11
    ||values[integerRangeCalls]!=2||values[integerRangeMaxUs]!=8||values[integerScaleUs]!=200)
    throw new Exception("wait groups");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(program, '[Waits]::Run()'))

    def test_workload_log_names_and_owner_precedence(self):
        group = STATS.with_name('DrawWorkloadGroup.mqh').read_text(encoding='utf-8-sig')
        keys = re.findall(r'^    (workload\w+),', group, re.M)
        labels = dict(re.findall(r'case (workload\w+): return "(\w+)";', group))
        self.assertEqual(set(keys), set(labels))
        self.assertEqual(len(keys), len(set(labels.values())))
        program = r'''
using System;
public class Groups {
 const int syncPanel=1,syncStatistics=2,syncOther=3,syncWave=4,syncAxis=5,syncObservationStatus=6;
 static int StringFind(string text,string part){return text.IndexOf(part,StringComparison.Ordinal);}
''' + ''.join('const int '+key+'='+str(i)+';' for i,key in enumerate(keys))
        for name in ('findGroup', 'panelGroup', 'auxiliaryGroup', 'alertGroup'):
            args = 'int fromOwner,string fromName' if name == 'findGroup' else 'string fromName'
            program += 'static int '+name+'('+args+'){'+method(group,name)+'}'
        workload = STATS.with_name('DrawWorkload.mqh').read_text(encoding='utf-8-sig')
        record = method(workload, 'recordFind').replace('DrawWorkloadGroup::', '').replace('(ENUM_DRAW_WORKLOAD_GROUP)', '')
        program += 'static int auditGroup(int fromTarget){'+method(group,'auditGroup')+'}'
        program += 'static bool isFindPurpose(int fromPurpose){'+method(group,'isFindPurpose')+'}'
        program += 'static void recordFind(int fromOwner,string fromName,ulong fromElapsed,int fromPurpose){'+record+'}'
        program += 'static string logName(int fromGroup){'+method(group,'logName')+'}'+r'''
 const int findMaxUs=0,auditFindMaxUs=1,slowFindCount=2;
 class Totals {public string slowFindObject;public ulong[] checkDetails=new ulong[3],findPeakUs=new ulong[''' + str(len(keys)) + r'''];}
 static Totals totals=new Totals();
 static bool active=true;
 static ulong[] times=new ulong[''' + str(len(keys)) + r'''];
 static void recordOperation(int group,ulong elapsed){times[group]+=elapsed;}
 public static string Run(){
  recordFind(syncWave,"ZigZagLine-1",10,workloadAuditFind);
  recordFind(syncObservationStatus,"Saved-1",20,workloadRepairFind);
  recordFind(syncOther,"WaveObject-1",4,workloadStatusFind);
  active=false;recordFind(syncObservationStatus,"Saved-1",10,workloadAuditFind);
  if(totals.checkDetails[findMaxUs]!=20 || totals.checkDetails[auditFindMaxUs]!=10)throw new Exception("single call peaks");
  if(times[workloadAllFind]!=34 || times[workloadAuditFind]!=10 || times[workloadRepairFind]!=20
    || times[workloadAuditZigZag]!=10 || times[workloadAuditStatus]!=0 || times[workloadAuditOther]!=0
    || times[workloadZigZagFind]!=10 || times[workloadStatusFind]!=20 || times[workloadWaveFind]!=4)
    throw new Exception("target and purpose are breakdowns of the same search");
  recordFind(syncObservationStatus,"Saved-1",90,workloadAuditFind);
  active=true;recordFind(syncObservationStatus,"Saved-1",3,workloadAuditFind);
  if(totals.findPeakUs[workloadZigZagFind]!=10 || totals.findPeakUs[workloadStatusFind]!=20
    || totals.findPeakUs[workloadWaveFind]!=4)throw new Exception("peaks by object group");
  if(logName(findGroup(syncPanel,"ZzePanel-1-Row0Background"))!="panelRow"
   || logName(findGroup(syncPanel,"ZzePanel-1-Close"))!="panelButton"
   || logName(findGroup(syncStatistics,"ZzePanel-1-Close"))!="panelStats"
   || logName(findGroup(syncOther,"ZzeDbAlert-EntryLine-1"))!="entryLine"
   || logName(findGroup(syncOther,"ZzeDbAlert-Marker-1"))!="alertMarker"
   || logName(findGroup(syncWave,"WaveObject-1"))!="waveFind"
   || logName(findGroup(syncWave,"ZigZagLine-1"))!="zigZagFind"
   || logName(findGroup(syncObservationStatus,"Saved-1"))!="statusFind"
   || logName(findGroup(syncAxis,"Time"))!="axisFind"
   || findGroup(99,"ZzePanel-1-Close")!=-1)throw new Exception("classification");
  recordFind(syncWave,"WaveObject-3",50000,workloadAuditFind);
  recordFind(syncWave,"WaveObject-5",200000,workloadAuditFind);
  recordFind(syncWave,"WaveObject-1",49999,workloadAuditFind);
  if(totals.slowFindObject!="WaveObject-5" || totals.checkDetails[slowFindCount]!=2)throw new Exception("slowest object");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(program, '[Groups]::Run()'))

    def test_processing_labels_format_only_dirty_rows_on_timer(self):
        timing = (DIRECTORY / 'Timing/ElliotChartTiming.mqh').read_text(encoding='utf-8-sig')
        end = method(timing, 'endProcessingTimeUpdateBatch').replace('(ProcessingTimeMetric)', '(int)')
        source = r'''
using System;
public class Fixture {
 const int processingMetricCount=2,stageLabels=0;
 class Stats {
  public int calls;
  public void record(ulong us,bool ok,string state){calls++;}
  public void reset(){calls=0;}
 }
 class Draw {
  public int writes,total;
  public void updateRow(int index,Stats stats){writes++;total+=stats.calls;}
  public void endUpdateBatch(bool defer=false){}
  public void clear(){writes=total=0;}
 }
 Draw processingTimeDraw=new Draw();
 bool slowTimingEnabled=true;
 Stats[] processingTimes={new Stats(),new Stats()};
 bool[] pendingRows=new bool[2];
 ulong startSlowOperation(){return 0;}
 void completeSlowOperation(int stage,ulong start){}
 void record(int fromIndex,ulong fromElapsedMicroseconds,bool fromSucceeded,string fromState){
 ''' + method(timing, 'recordProcessingTime') + r'''}
 void end(bool fromDeferLabels){''' + end + r'''}
 void reset(){''' + method(timing, 'clearProcessingTime') + r'''}
 public string Run(){
  for(int i=0;i<100;i++){record(0,10,true,"ok");end(true);}
  if(processingTimeDraw.writes!=0)throw new Exception("formatted during tick");
  record(1,20,false,"retry");end(false);end(false);
  if(processingTimeDraw.writes!=2 || processingTimeDraw.total!=101)throw new Exception("metric snapshots");
  record(0,30,true,"ok");reset();end(false);
  if(processingTimeDraw.writes!=0)throw new Exception("stale pending rows");
  slowTimingEnabled=false;record(0,20,true,"ok");
  if(processingTimeDraw.writes!=1)throw new Exception("tester immediate");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_synchronous_calls_count_time_and_reset(self):
        src = STATS.with_name('DrawSyncTiming.mqh').read_text(encoding='utf-8-sig')
        stats = STATS.with_name('DrawSyncStatistics.mqh').read_text(encoding='utf-8-sig')
        formatter = STATS.with_name('DrawSyncLogFormatter.mqh').read_text(encoding='utf-8-sig')
        log = method(formatter, 'format').replace("string names[syncMetricCount] =", "string[] names =").replace("ArraySize(names)", "names.Length")
        log = log.replace("DrawSyncPolicy::", "DrawSyncPolicy.")
        log = re.sub(r"\(ENUM_CHART_PROPERTY_\w+\)", "", log)
        names = re.search(r"enum WaveReuseResult\s*\{([^}]+)\}", stats)[1].split(",")
        for value, name in enumerate(names):
            log = log.replace(name.strip(), str(value))
        src = src.replace("DrawWorkload::", "DrawWorkload.").replace("DrawSyncLogFormatter::", "").replace("DrawSyncPolicy::", "DrawSyncPolicy.")
        budget = STATS.with_name("DrawSyncBudget.mqh").read_text(encoding="utf-8-sig")
        budget = budget[budget.index("class DrawSyncBudget {"):budget.rindex("};") + 2]
        budget = budget.replace("DrawSyncPolicy::", "DrawSyncPolicy.")
        src = src[src.index("class DrawSyncTiming {"):]
        budget = budget.replace("public:", "").replace("private:", "").replace("const ", "").replace(") const {", ") {")
        budget = re.sub(r"^    (?=(?:bool|void) \w+\()", "    public ", budget, flags=re.M)
        source = r'''
using System;
''' + budget + draw_sync_policy_fixture() + r'''
public class Fixture {
 static class DrawWorkload {
  public static ulong waits,audit,repair;
  public static int[] checks=new int[2];
  public static void recordCheck(int key){checks[key]++;}
  public static void recordFind(int group,string name,ulong us,int purpose){
   waits+=us;
   if(purpose==workloadAuditFind)audit+=us;
   if(purpose==workloadRepairFind)repair+=us;
  }
  public static void reset(bool active){waits=0;}
  public static void recordOutside(){}
 }
 const int syncWait100=0,syncWait500=1;
 static bool enabled;static ulong now=10;
 static DrawSyncBudget budget=new DrawSyncBudget();
 struct DrawSyncSample {public ulong calls,totalUs,maxUs,propertyWrites;public int peakProperty;}
 const int syncChartInteger=3,syncChartDouble=4;
 static string EnumToString(int key){return "property"+key;}
 const int syncFindObject=0,syncOther=9,syncChangePrepare=17,syncObservationStatus=12,syncAxis=16,syncMetricCount=20;
 static int owner=9;
 class DrawSyncStatistics {
  public int peakApi;
  public ulong[] findCalls=new ulong[syncMetricCount],findUs=new ulong[syncMetricCount];
  public ulong unchangedViews,fitChanges;
  public ulong[] waveReuse=new ulong[5];
  void ArrayInitialize(ulong[] items,int value){Array.Clear(items,0,items.Length);}
  public ulong cumulativeLimits,frameChecks,frameHits,offscreenSkips,axisFinds,statusFinds,rangeHits,syncDefers;
  public ulong started,pendingWrites,peakSyncUs,peakWrites;
  public DrawSyncSample[] samples=new DrawSyncSample[syncMetricCount];
  public void reset(){''' + method(stats,'reset') + r'''}
  public void countWrite(){''' + method(stats,'countWrite') + r'''}
  public void recordApi(int fromIndex,int fromOwner,ulong fromBefore,ulong fromNow,int fromProperty=-1){''' + method(stats,'recordApi') + r'''}
  public void recordPhase(int fromPhase,ulong fromStarted,ulong fromNow){''' + method(stats,'recordPhase') + r'''}
  void addSample(int fromIndex,ulong elapsed){''' + method(stats,'addSample') + r'''}
 }
 static DrawSyncStatistics statistics=new DrawSyncStatistics();
 static void setTimerBudgetActive(bool fromActive){''' + method(src,'setTimerBudgetActive') + r'''}
 static bool hasSlowReadSince(ulong fromStarted){''' + method(src,'hasSlowReadSince') + r'''}
 static void recordFrame(bool fromReused){''' + method(src,'recordFrame') + r'''}
 static void recordViewChange(bool fromValid,bool fromHorizontal,bool fromFit){''' + method(src,'recordViewChange') + r'''}
 static void recordOffscreenSkip(){''' + method(src,'recordOffscreenSkip') + r'''}
 static void recordRangeHit(){''' + method(src,'recordRangeHit') + r'''}
 static void recordSyncDeferral(){''' + method(src,'recordSyncDeferral') + r'''}
 static bool command(bool fromSuccess){''' + method(src, 'command') + r'''}
 static void markPhase(int fromPhase,ref ulong fromStarted){''' + method(src, 'markPhase') + r'''}
 static int selectOwner(int fromOwner){''' + method(src.replace('DrawSyncOwner', 'int'), 'selectOwner') + r'''}
 static string format(DrawSyncStatistics fromStats,ulong fromNow){''' + log + r'''}
 static string StringFormat(string fmt,params object[] values){return string.Join(" ",values);}
 static int ObjectFind(long chart,string name){now+=name=="busy"?20000UL:name=="slow"?20UL:1UL;return -1;}
 static int reads;
 static ulong GetMicrosecondCount(){reads++;return now;}
 static void reset(bool fromEnabled){''' + method(src, 'reset') + r'''}
 static ulong begin(){''' + method(src, 'begin') + r'''}
 static ulong record(int fromIndex,ulong fromBefore,int fromProperty=-1){''' + method(src, 'record') + r'''}
 const int workloadAuditFind=1,workloadRepairFind=2,workloadGroupCount=3;
 static int findObject(long fromChart,string fromName,int fromPurpose=workloadGroupCount){''' + method(src, 'findObject') + r'''}
 static string takeLog(ulong fromNow){''' + method(src,'takeLog') + r'''}
 public static string Run(){
  reset(true);
  now=600000;record(syncFindObject,500001);record(syncFindObject,500000);record(syncChartInteger,100000);
  if(DrawWorkload.checks[0]!=2 || DrawWorkload.checks[1]!=1)throw new Exception("sync wait thresholds");
  now=10;reset(false);reads=0;
  for(int slot=0;slot<5;slot++){
   DrawSyncPolicy.setAnalysisSlot(slot,5);
   for(int second=0;second<5;second++){
    ulong tick=(ulong)(second+10)*1000;
    ulong previous=tick;
    for(ulong sampleTick=tick+1000;sampleTick<=tick+12000;sampleTick+=1000){
     if(DrawSyncPolicy.isAxisDue(sampleTick,previous,42)){
      if(sampleTick-previous<3000||sampleTick-previous>5000)throw new Exception("audit cadence");
      previous=sampleTick;
     }
    }
    if(!DrawSyncPolicy.isAxisSlot(previous,42))throw new Exception("slot alignment after startup");
    bool axis=second==(slot+1)%5;
    if(DrawSyncPolicy.isAxisSlot(tick,42)!=axis||DrawSyncPolicy.skipStatusSlot(tick,42)!=(axis||second==slot))
     throw new Exception("terminal chart assignment");
   }
  }
  DrawSyncPolicy.setAnalysisSlot(6,7);
  if(!DrawSyncPolicy.isAxisSlot(7000,42)||!DrawSyncPolicy.skipStatusSlot(13000,42))
   throw new Exception("analysis window wraps at configured period");
  DrawSyncPolicy.setDisplayShift("test-terminal",42);
  if(DrawSyncPolicy.getDisplayShift()==0)throw new Exception("missing chart phase");
  for(ulong slot=1;slot<=3;slot++){
   ulong tick=11000;
   if(DrawSyncPolicy.auditDue(tick-1,1000,10000,slot))throw new Exception("early periodic audit");
   while(tick<16000 && !DrawSyncPolicy.auditDue(tick,1000,10000,slot))tick++;
   if(tick>=16000 || ((tick+DrawSyncPolicy.getDisplayShift())/1000)%5!=slot ||
       !DrawSyncPolicy.auditDue(tick+2000,1000,10000,slot) || !DrawSyncPolicy.auditDue(1,1000,10000,slot))
    throw new Exception("staggered slots, missed tick and clock rewind");
  }
  DrawSyncPolicy.setAnalysisSlot(-1,5);
  if(!DrawSyncPolicy.isAxisSlot(9000,42)||DrawSyncPolicy.isAxisSlot(10000,42))
   throw new Exception("standalone uses three-second cadence");
  if(DrawSyncPolicy.isSlow(19999)||!DrawSyncPolicy.isSlow(20000))throw new Exception("20ms boundary");
  reset(false);if(findObject(0,"slow")!=-1 || reads!=0)throw new Exception("disabled");
  reset(true);ulong phase=now;now+=3;markPhase(17,ref phase);
  if(!command(true)||command(false)||statistics.pendingWrites!=1)throw new Exception("accepted writes");
  selectOwner(10);int outer=selectOwner(11);findObject(0,"slow",workloadAuditFind);selectOwner(outer);findObject(0,"fast",workloadRepairFind);
  if(DrawWorkload.audit!=20||DrawWorkload.repair!=1)throw new Exception("find purpose");
  recordViewChange(true,false,false);recordViewChange(false,false,false);recordViewChange(true,true,true);
  if(DrawWorkload.waits!=21||statistics.unchangedViews!=1||statistics.fitChanges!=1||statistics.findCalls[10]!=1
    ||statistics.findUs[10]!=1||statistics.findUs[11]!=20)throw new Exception("view and owner");
  string log=takeLog(now);
  if(statistics.findCalls[10]!=0||statistics.findUs[11]!=0||statistics.fitChanges!=0)throw new Exception("scope reset");
  if(!log.Contains("ObjectFind 2 21 20") || !log.Contains("Panel 1 1 1")
     || !log.Contains("Statistics 1 20 20") || !log.Contains("ChangePrepare 1 3 3") || !log.Contains("ObjectFind 20 1") || takeLog(now)!="")throw new Exception("counters");
  selectOwner(syncAxis);findObject(0,"fast");recordFrame(true);recordFrame(false);
  recordOffscreenSkip();recordRangeHit();recordSyncDeferral();
  selectOwner(syncObservationStatus);findObject(0,"fast");
  string next=takeLog(now);
  if(!next.Contains("ObjectFind 2 2 1")||!next.EndsWith("2 1 1 1 1 1 1"))throw new Exception("reuse counts");
  selectOwner(9);findObject(0,"fast");
  if(!takeLog(now).EndsWith("0 0 0 0 0 0 0"))throw new Exception("reset window");
  if(hasSlowReadSince(1))throw new Exception("short wait");
  command(true);now+=20000;record(syncChartInteger,now-20000,11);
  command(true);command(true);now+=45000;record(syncChartDouble,now-45000,12);
  now+=25000;record(syncChartDouble,now-25000,13);
  string peaks=takeLog(now);
  if(!peaks.Contains("property11 1") || !peaks.Contains("property12 2") || peaks.Contains("property13")
     || statistics.samples[4].peakProperty!=-1)throw new Exception("property peak and writes");
  ulong start=now;findObject(0,"busy");
  if(!hasSlowReadSince(start)||hasSlowReadSince(now))throw new Exception("only same timer");
  start=now;setTimerBudgetActive(true);
  now+=12000;record(0,start);
  if(hasSlowReadSince(start))throw new Exception("below timer budget");
  now+=8000;record(0,now-8000);
  if(!hasSlowReadSince(start)||statistics.cumulativeLimits!=1)throw new Exception("combined timer wait");
  setTimerBudgetActive(false);setTimerBudgetActive(true);start=now;
  now+=15000;record(0,start);
  if(hasSlowReadSince(start))throw new Exception("no carry across timers");
  now+=20000;record(0,now-20000);
  if(!hasSlowReadSince(start)||statistics.cumulativeLimits!=1)throw new Exception("single wait counted separately");
  start=now;now+=12000;record(0,start);now+=9000;record(0,now-9000);
  if(hasSlowReadSince(start)||statistics.cumulativeLimits!=1)throw new Exception("do not count a second crossing");
  if(!budget.reached(50000)||budget.reached(100000))throw new Exception("continue after first threshold");
  now+=44000;record(0,now-44000);
  if(!budget.reached(100000))throw new Exception("100ms threshold");
  setTimerBudgetActive(false);
  if(budget.reached(20000))throw new Exception("release budget");
  reset(false);if(hasSlowReadSince(start))throw new Exception("disabled");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "[Fixture]::Run()"))
    def test_same_call_breakdown_and_reset(self):
        phases, timing = timing_fixture(STATS.with_name('AlertDisplayTiming.mqh'),
                                        'AlertDisplayTiming', 'AlertDisplayPhase')
        timing = timing.replace('static void mark(AlertDisplayTiming *', 'public static void mark(AlertDisplayTiming ')
        timing = timing.replace('ArrayCopy(this.peak, this.elapsed);', 'this.elapsed.CopyTo(this.peak,0);')
        stages, stats = timing_fixture(STATS, 'SlowOperationTimingStats', 'SlowOperationTimingStage')
        api = API.replace('public static ulong clock;', phases + stages + '''
 public static ulong clock,reads;
 public static ulong GetTickCount64(){return clock/1000;}
''').replace('return clock;', 'reads++;return clock;')
        chart = (DIRECTORY / 'Timing/ElliotChartTiming.mqh').read_text(encoding='utf-8-sig')
        begin = method(chart.replace('AlertDisplayTiming *beginAlertDisplayTiming(', 'void beginAlertDisplayTiming('),
                       'beginAlertDisplayTiming').replace('NULL', 'null')
        begin = begin.replace('GetPointer(this.alertDisplayTiming)', 'this.alertDisplayTiming')
        complete = method(chart, 'completeAlertDisplayTiming').replace('NULL', 'null').replace('::', '.')
        source = api + timing + stats + r'''
public class Fixture : Api {
 bool slowTimingEnabled;
 AlertDisplayTiming alertDisplayTiming=new AlertDisplayTiming();
 SlowOperationTimingStats slowOperationTimes=new SlowOperationTimingStats();
 AlertDisplayTiming beginAlertDisplayTiming(){''' + begin + r'''}
 void completeAlertDisplayTiming(AlertDisplayTiming fromTiming){''' + complete + r'''}
 void Mark(int phase,ulong duration){clock+=duration;AlertDisplayTiming.mark(alertDisplayTiming,phase);}
 public string Run(){
  var disabled=beginAlertDisplayTiming();
  AlertDisplayTiming.mark(disabled,alertDisplayOther);completeAlertDisplayTiming(disabled);
  Check(disabled==null && reads==0 && alertDisplayTiming.takeLog()=="","disabled timing must not read clock");
  slowTimingEnabled=true;
  var timer=beginAlertDisplayTiming();
  Mark(alertDisplayQuery,99999);completeAlertDisplayTiming(timer);
  Check(!slowOperationTimes.isLogDue(100) && timer.takeLog()=="","fast path");
  beginAlertDisplayTiming();Mark(alertDisplayQuery,100000);completeAlertDisplayTiming(timer);
  beginAlertDisplayTiming();
  Mark(alertDisplayOther,1000);Mark(alertDisplayConnection,2000);Mark(alertDisplayRange,3000);
  Mark(alertDisplayQuery,125000);Mark(alertDisplayMerge,4000);Mark(alertDisplayLabels,5000);
  Mark(alertDisplayEntry,6000);Mark(alertDisplayLabels,7000);Mark(alertDisplayNavigation,8000);
  clock+=9000;completeAlertDisplayTiming(timer);
  Check(timer.total()==170000,"non-overlapping total");
  beginAlertDisplayTiming();Mark(alertDisplayEntry,170000);completeAlertDisplayTiming(timer);
  beginAlertDisplayTiming();Mark(alertDisplayRange,150000);completeAlertDisplayTiming(timer);
  string log=slowOperationTimes.takeLog(clock/1000)+timer.takeLog();
  Check(log.Contains("AlertDatabaseDisplay(count=4 maxMs=170.0 ageMs=320)"),log);
  Check(log.Contains("AlertDisplayDetail(connectMs=2.0 rangeMs=3.0 queryMs=125.0 mergeMs=4.0 entryMs=6.0 labelsMs=12.0 navigationMs=8.0 otherMs=10.0)"),log);
  Check(timer.takeLog()=="","no duplicate details");
  beginAlertDisplayTiming();Mark(alertDisplayEntry,110000);completeAlertDisplayTiming(timer);
  Check(timer.takeLog().Contains("queryMs=0.0 mergeMs=0.0 entryMs=110.0 labelsMs=0.0"),"same bar skip");
  beginAlertDisplayTiming();Mark(alertDisplayConnection,150000);completeAlertDisplayTiming(timer);
  timer.reset();Check(timer.takeLog()=="","reset drops peak");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
