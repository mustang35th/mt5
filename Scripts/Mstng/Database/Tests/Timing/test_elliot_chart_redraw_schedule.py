"""Run production redraw scheduling and timer gates with a controlled clock."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_chart_view_cache import direct_view_reads
from Common.elliot_controller_fixture import delegate
from Common.test_m5_observation_history_reader import ROOT, draw_sync_policy_fixture, method, run_csharp

from Timing.test_elliot_analysis_schedule import analysis_schedule_fixture, resolve_update_intervals

DIRECTORY = ROOT / "Include/Mstng/Indicator/ZigZagElliot"


def schedule_fixture():
    source = (DIRECTORY / "Chart/ElliotChartRedrawSchedule.mqh").read_text(encoding="utf-8-sig")
    result = "public class ElliotTimerTasks {public bool timerUpdateDue,chartChangeDue;}\n"
    state = (DIRECTORY / "Schedule/ElliotDisplayDeferralState.mqh").read_text(encoding="utf-8-sig")
    state = state[state.index("class ElliotDisplayDeferralState"):state.rindex("};") + 1]
    state = state.replace("public:", "").replace("private:", "").replace("const bool", "bool")
    result += re.sub(r"^    (?=(?:bool|void) \w+\()", "    public ", state, flags=re.M) + "\n"
    result += "public class ChangeApi {public static int waits;public static bool behind,minimized;public static ulong shift;}\n"
    for name in ("ElliotChartChangeSchedule", "ElliotRegularTimerSchedule"):
        part = (DIRECTORY / "Schedule" / (name + ".mqh")).read_text(encoding="utf-8-sig")
        part = part[part.index("class " + name):part.rindex("};") + 1]
        part = part.replace("DrawChartActivity::isBackground()", "(ChangeApi.behind || ChangeApi.minimized)")
        part = part.replace("DrawSyncPolicy::getDisplayShift()", "ChangeApi.shift")
        part = part.replace("DrawWorkload::recordCheck(recoveryDrawWait);", "ChangeApi.waits++;")
        part = part.replace("public:", "").replace("private:", "").replace("const ulong", "ulong")
        result += re.sub(r"^    (?=(?:bool|void) \w+\()", "    public ", part, flags=re.M) + "\n"
    result += "public class ElliotChartRedrawSchedule {\n"
    result += "ElliotChartChangeSchedule chartChanges=new ElliotChartChangeSchedule();\n"
    result += "ElliotRegularTimerSchedule regularTimer=new ElliotRegularTimerSchedule();\n"
    result += "ElliotDisplayDeferralState deferrals=new ElliotDisplayDeferralState();\n"
    for name, signature in (
        ("reset", "void reset(ulong fromNow)"), ("request", "void request(ulong fromNow)"),
        ("isPending", "bool isPending()"), ("takeChartChange", "bool takeChartChange(ulong fromNow)"),
        ("resolveTimerTasks", "bool resolveTimerTasks(ulong fromNow,bool fromBatching,ElliotTimerTasks fromTasks)"),
        ("takeTimerUpdate", "bool takeTimerUpdate(ulong fromNow)"),
        ("hasDeferredSaved", "bool hasDeferredSaved()"),
        ("deferSavedDisplay", "bool deferSavedDisplay(bool fromChartChange,bool fromSlow)"),
        ("resumeSavedFirst", "bool resumeSavedFirst(bool fromDelayed,bool fromChartChange)"),
        ("deferAuxiliary", "bool deferAuxiliary(bool fromSlow)"),
        ("deferIdleDisplay", "bool deferIdleDisplay(bool fromChartChange,bool fromSlow)"),
    ):
        result += "public " + signature + " {" + method(source, name) + "}\n"
    return resolve_update_intervals(result) + "}\n"


class ChartRedrawScheduleTests(unittest.TestCase):
    def test_view_changes_and_failed_capture_keep_last_valid_state(self):
        state = (DIRECTORY / "Chart/ElliotChartViewState.mqh").read_text(encoding="utf-8-sig")
        auxiliary = (DIRECTORY / "Chart/ElliotAuxiliaryDisplayController.mqh").read_text(encoding="utf-8-sig")
        chart = (DIRECTORY / "Chart/ElliotChartController.mqh").read_text(encoding="utf-8-sig")
        capture = direct_view_reads(method(state, "capture")).replace(", 0, this.", ", 0, out this.")
        declaration = "ElliotChartViewState view;"
        create_view = "var view=new ElliotChartViewState();"
        change = method(chart, "onChartChange").replace("DrawWorkload::recordViewSame();", "").replace(
            "DrawWorkload::recordViewMoved();", "").replace(declaration, create_view).replace(
            "DrawSyncTiming::recordViewChange(view.valid, horizontalChanged, verticalChanged);", "")
        change = change.replace("DrawChartActivity::deferWaveDraw()", "background")
        change = re.sub(r"ElliotUpdateDetailScope \w+\([^;]+\);", "", change)
        redraw = method(chart, "redraw")
        after_draw = redraw[redraw.index(declaration):redraw.index("WaveDrawTiming::mark(timing, waveDrawView)")].replace(
            declaration, create_view)
        source = r'''
using System;
public class ElliotChartViewState {
 public bool valid;
 long width,firstVisibleBar,visibleBars,scale,chartShift,scaleFix11,scalePointsPerBar,height,latestBarTime;
 double shiftSize,minimumPrice,maximumPrice;
 const int CHART_WIDTH_IN_PIXELS=0,CHART_FIRST_VISIBLE_BAR=1,CHART_VISIBLE_BARS=2,CHART_SCALE=3,
  CHART_SHIFT=4,CHART_SCALEFIX_11=5,CHART_SCALE_PT_PER_BAR=6,CHART_HEIGHT_IN_PIXELS=7,
  CHART_SHIFT_SIZE=8,CHART_PRICE_MIN=9,CHART_PRICE_MAX=10;
 public static double[] values={1000,20,100,3,0,0,0,500,10,100,110,3600};
 public static int fail=-1;
 bool ChartGetInteger(int id,int key,int window,out long value){value=(long)values[key];return key!=fail;}
 bool ChartGetDouble(int id,int key,int window,out double value){value=values[key];return key!=fail;}
 long iTime(string symbol,int period,int shift){return (long)values[11];}
 public bool capture(string fromSymbol,int fromTimeFrame){
''' + capture + r'''
 }
 public bool captureChange(string fromSymbol,int fromTimeFrame,ElliotChartViewState fromPrevious){
''' + method(state, "captureChange") + r'''
 }
 public bool matches(ElliotChartViewState fromOther){
''' + method(state, "matches") + r'''
 }
}
public class Chart {
 public bool background;
 public string symbolName="USDJPY";public int timeFrame=5;
 public Chart marketContext,ema200Indicator,verticalFit;
 Chart waveSelection {get{return this;}}
 object resolve(object live){return live;}
 ElliotChartViewState lastHorizontalView=new ElliotChartViewState();
 int labels,draws;bool vertical;
 bool updateView(object data){return vertical;}
 Chart auxiliary {get{return this;}}
 void refreshLabels(){labels++;}
 void refreshEmaLabels(){
''' + method(auxiliary, "refreshEmaLabels").replace("NULL", "null") + r'''
 }
 void redraw(object data){
  draws++;
''' + after_draw + r'''
 }
 void updateHorizontalView(ElliotChartViewState fromView){
''' + method(chart, "updateHorizontalView").replace("NULL", "null") + r'''
 }
 bool onChartChange(object fromElliotAll,bool fromDeferRedraw=false){
''' + change + r'''
 }
 void Check(bool expect,string reason){
  int before=labels,oldDraws=draws;
  if(onChartChange(null)!=(expect||vertical) || labels-before!=(expect?1:0)
    || draws-oldDraws!=((expect||vertical)?1:0))throw new Exception(reason);
 }
 public string Run(){
  marketContext=ema200Indicator=verticalFit=this;var v=ElliotChartViewState.values;
  Check(true,"first");Check(false,"stable");v[7]++;v[8]++;v[9]++;v[10]++;Check(false,"normal scale");
  v[4]=1;v[5]=1;Check(true,"enable shift and special scale");
  for(int i=0;i<12;i++){v[i]+=i==9 ? 0.0000001 : 1;Check(true,"field "+i);Check(false,"stable "+i);}
  v[0]=0;Check(false,"invalid width");v[0]=1001;Check(false,"last valid view retained");
  v[2]++;ElliotChartViewState.fail=9;Check(false,"failed price read");
  vertical=true;Check(false,"vertical only");vertical=false;
  ElliotChartViewState.fail=-1;Check(true,"retry");
  v[5]=0;Check(true,"points per bar only");v[7]++;Check(true,"height matters");
  v[6]=0;v[4]=0;Check(true,"normal again");v[10]++;v[8]++;Check(false,"irrelevant");
  int oldDraws=draws,oldLabels=labels;v[2]++;
  if(!onChartChange(null,true)||draws!=oldDraws||labels!=oldLabels+1)throw new Exception("defer only waves");
  Check(false,"horizontal state was captured");
  v[1]++;ElliotChartViewState.fail=1;redraw(null);
  if(labels!=oldLabels+1)throw new Exception("failed redraw keeps last view");
  ElliotChartViewState.fail=-1;redraw(null);redraw(null);
  if(labels!=oldLabels+2)throw new Exception("redraw retries once");
  Check(false,"redraw and chart events share last view");
  oldDraws=draws;
  vertical=true;
  if(!onChartChange(null,true)||draws!=oldDraws)throw new Exception("deferred vertical change");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "(New-Object Chart).Run()"))

    def test_live_timer_fallback_tester_and_shutdown(self):
        controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        lifecycle = (DIRECTORY / "Chart/ZigZagElliotChartLifecycle.mqh").read_text(encoding="utf-8-sig")
        timer_block = method(lifecycle, "initializeTimer")
        manager = (DIRECTORY / "Schedule/ZigZagElliotTimerManager.mqh").read_text(encoding="utf-8-sig")
        manager_code = "class ZigZagElliotTimerManager {bool batchingEnabled;"
        for name, signature in (
            ("ZigZagElliotTimerManager", "ZigZagElliotTimerManager()"),
            ("start", "string start(bool fromTimerMode,int fromAutoReturnSeconds,ElliotAnalysisSchedule fromAnalysis,ElliotChartRedrawSchedule fromRedraw)"),
            ("stop", "void stop(ElliotChartRedrawSchedule fromRedraw)"),
            ("isBatchingEnabled", "bool isBatchingEnabled()"),
        ):
            manager_code += "public " + signature + "{" + resolve_update_intervals(method(manager, name)) + "}"
        manager_code = manager_code.replace("::", ".") + "}"
        shutdown = method(controller, "destroy").split("this.releaseControllers();")[0].replace("DrawChartActivity::", "DrawChartActivity.")
        source = "using System;\n" + schedule_fixture() + analysis_schedule_fixture() + r'''
public class Logger {public int errors;public void error(string method,string text){errors++;}}
public static class DrawSyncPolicy {public static int slot,period;public static void setDisplayShift(string path,long chart){} public static void setAnalysisSlot(int value,int seconds){slot=value;period=seconds;}}
public class ResetState {public void reset(){}public void clear(){}}
public class Fixture {
 static class DrawChartActivity {
  public static bool queued=true;
  public static void cancelRegular(){queued=false;}
 }
 ulong closeClickDeadline;
 bool deferFallback;long pendingDrawBar;
 ResetState panelIdleReturn=new ResetState(),liveJpyConversion=new ResetState();
 const int INIT_FAILED=1,MQL_VISUAL_MODE=1;const string __FUNCTION__="initializeTimer";
 class Config {public int savedPanelAutoReturnSeconds=60;}
 Config config=new Config();static bool visual;
 static bool MQLInfoInteger(int field){return visual;}
 const int TERMINAL_DATA_PATH=3;static int terminalReads;
 static string TerminalInfoString(int field){Check(field==TERMINAL_DATA_PATH,"terminal key");terminalReads++;return "terminal-01";}
 static long ChartID(){return 42;}
''' + manager_code + r'''
 ZigZagElliotTimerManager timerManager=new ZigZagElliotTimerManager();
 bool timerMode;ElliotAnalysisSchedule analysisSchedule=new ElliotAnalysisSchedule();
 ElliotChartRedrawSchedule chartRedrawSchedule=new ElliotChartRedrawSchedule();Logger logger=new Logger();
 static ulong now=1000;static int fastCalls,slowCalls,kills;
 static bool fastSuccess=true,slowSuccess=true;
 static ulong GetTickCount64(){return now;}
 static bool EventSetMillisecondTimer(int milliseconds){Check(milliseconds==100,"fast interval");fastCalls++;return fastSuccess;}
 static bool EventSetTimer(int seconds){Check(seconds==1,"fallback interval");slowCalls++;return slowSuccess;}
 static void EventKillTimer(){kills++;}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 void Stop(){
''' + shutdown + "}\nint Start(bool live){Stop();this.timerMode=live;if(!initializeTimer()){return INIT_FAILED;}return 0;}\nbool initializeTimer(){" + timer_block + r'''
 }
 public static string Run(){
  var test=new Fixture();Check(test.Start(true)==0 && test.timerManager.isBatchingEnabled() && fastCalls==1 && slowCalls==0,"live fast timer");
  test.closeClickDeadline=now+300;test.chartRedrawSchedule.request(now);test.Stop();
  Check(!DrawChartActivity.queued && !test.deferFallback && test.pendingDrawBar==0 && test.closeClickDeadline==0,"shutdown clears pending close click");
  Check(!test.timerManager.isBatchingEnabled() && !test.chartRedrawSchedule.isPending(),"shutdown clears queued view");
  Check(DrawSyncPolicy.slot==test.analysisSchedule.getLiveSlot() && DrawSyncPolicy.slot>=0 && DrawSyncPolicy.period==5,"drawing follows live analysis slot");
  fastSuccess=false;Check(test.Start(true)==0 && !test.timerManager.isBatchingEnabled() && slowCalls==1,"millisecond failure falls back to immediate events and one-second timer");
  slowSuccess=false;Check(test.Start(true)==INIT_FAILED && test.logger.errors==1,"both timers failing reports initialization failure");
  int before=fastCalls+slowCalls;Check(test.Start(false)==0 && !test.timerManager.isBatchingEnabled() && fastCalls+slowCalls==before,"tester does not register either timer");
  Check(DrawSyncPolicy.slot==-1,"tester clears live slot");
  Check(terminalReads==3,"one slot assignment per live startup, none in tester");
  Check(kills==5,"each lifecycle clears old timer");
  visual=true;Check(test.Start(false)==INIT_FAILED && slowCalls==before-fastCalls+1,"visual timer failure");
  slowSuccess=true;Check(test.Start(false)==0 && slowCalls==before-fastCalls+2,"visual timer starts");
  test.config.savedPanelAutoReturnSeconds=0;
  Check(test.Start(false)==0 && slowCalls==before-fastCalls+2,"disabled return does not set a timer");
  fastSuccess=true;
  Check(test.Start(true)==0 && test.timerManager.isBatchingEnabled() && fastCalls==4,"live timer restored after tester");
  test.Stop();test.Stop();
  Check(!test.timerManager.isBatchingEnabled() && !test.chartRedrawSchedule.isPending(),"repeat stop");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_bursts_continuous_scroll_idle_cadence_and_clock_rollback(self):
        source = "using System;\n" + schedule_fixture() + analysis_schedule_fixture() + r'''
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var delayed=new ElliotChartRedrawSchedule();
  ChangeApi.behind=true;
  for(ulong group=0;group<4;group++){
   ChangeApi.shift=group*1000;
   delayed.reset(0);delayed.request(900);delayed.request(950);
   Check(delayed.takeTimerUpdate(1000),"regular timer unchanged");
   ulong due=1000+group*100;
   Check(!delayed.takeChartChange(due-1) && delayed.takeChartChange(due),"background group");
  }
  for(ulong group=0;group<4;group++){
   ChangeApi.shift=group*1000;
   delayed.reset(0);delayed.request(100);
   Check(delayed.takeTimerUpdate(5100),"analysis still due");
   Check(delayed.takeChartChange(5100)==(group==0),"expired background slots restart once");
   if(group==0)continue;
   delayed.request(5150);
   Check(!delayed.takeChartChange(5099+group*100) && delayed.takeChartChange(5100+group*100),"bounded recovery");
  }
  Check(ChangeApi.waits==3,"one wait per delayed chart");
  delayed.reset(0);delayed.request(100);
  Check(!delayed.takeChartChange(5100),"last slot pending");
  ChangeApi.behind=false;Check(delayed.takeChartChange(5101),"foreground bypasses recovery delay");
  ChangeApi.minimized=true;
  delayed.reset(0);delayed.request(100);Check(!delayed.takeChartChange(200),"minimized delay");
  ChangeApi.minimized=false;Check(delayed.takeChartChange(200),"foreground resumes immediately");
  var both=new ElliotChartRedrawSchedule();both.reset(0);both.request(900);
  var tasks=new ElliotTimerTasks();
  Check(both.resolveTimerTasks(1000,true,tasks) && tasks.timerUpdateDue && tasks.chartChangeDue,"consume both at deadline");
  Check(!both.resolveTimerTasks(1000,true,tasks) && !tasks.timerUpdateDue && !tasks.chartChangeDue,"no repeat");
  both.request(1100);
  Check(both.resolveTimerTasks(1200,false,tasks) && tasks.timerUpdateDue && !tasks.chartChangeDue && both.isPending(),"fallback skips scheduling");
  var schedule=new ElliotChartRedrawSchedule();schedule.reset(1000);
  Check(!schedule.takeChartChange(2000),"idle does not request drawing");
  schedule.request(1010);schedule.request(1040);schedule.request(1100);
  Check(!schedule.takeChartChange(1109) && schedule.takeChartChange(1110),"burst uses first request time");
  Check(!schedule.isPending() && !schedule.takeChartChange(1200),"one flush per burst");
  schedule.reset(0);int draws=0,regular=0;
  for(ulong time=0;time<=3000;time+=10){
   schedule.request(time);
   if(time%100==0){if(schedule.takeChartChange(time))draws++;if(schedule.takeTimerUpdate(time))regular++;}
  }
  Check(draws==10 && regular==3 && schedule.isPending(),"continuous scroll draws periodically without speeding regular work");
  Check(schedule.takeChartChange(3100) && !schedule.isPending(),"final request draws without more events");
  schedule.reset(1000);Check(!schedule.takeTimerUpdate(1999) && schedule.takeTimerUpdate(2000),"one-second boundary");
  Check(schedule.takeTimerUpdate(4500) && !schedule.takeTimerUpdate(4501) && schedule.takeTimerUpdate(5000),"late callback skips missed intervals and preserves phase");
  schedule.request(6000);Check(schedule.takeChartChange(5) && schedule.takeTimerUpdate(5),"clock rollback handled");
  schedule.request(50);schedule.request(4);Check(!schedule.takeChartChange(103) && schedule.takeChartChange(104),"request rollback resets pending origin");
  schedule.request(200);schedule.reset(250);Check(!schedule.isPending() && !schedule.takeTimerUpdate(1249),"reinitialization clears pending work");
  Check(schedule.deferSavedDisplay(false,true) && schedule.deferAuxiliary(true),"both displays can defer");
  schedule.reset(1000);
  Check(schedule.deferSavedDisplay(false,true) && schedule.deferAuxiliary(true),"reset clears previous deferrals");
  Check(!schedule.deferSavedDisplay(false,true) && !schedule.deferAuxiliary(true),"no consecutive deferrals");
  Check(!schedule.deferSavedDisplay(true,true) && schedule.deferAuxiliary(true),"chart change always restores saved layout");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_timer_coalesces_latest_view_and_keeps_analysis_interval(self):
        controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        controller += (DIRECTORY / "Schedule/ElliotTimerExecutor.mqh").read_text(encoding="utf-8-sig")
        executor = (DIRECTORY / "Analysis/ElliotAnalysisExecutor.mqh").read_text(encoding="utf-8-sig")
        band = (DIRECTORY / "Strength/ZigZagElliotRankDeltaBandController.mqh").read_text(encoding="utf-8-sig")
        from Common.test_elliot_panel import chart_change_layers_fixture, chart_event_fixture, draw_scope_source, saved_display_fixture, scoped_class_fixture
        batch = scoped_class_fixture(draw_scope_source().replace("ElliotChartController *", "Dependency "),
                                     "ZigZagElliotProcessingBatch").replace(": MqlApi,", ": Api,")
        stats = (ROOT / "Include/Mstng/Common/UpdateTimingStats.mqh").read_text(encoding="utf-8-sig")
        decision = (DIRECTORY / "Analysis/ElliotBarDecision.mqh").read_text(encoding="utf-8-sig")
        timer = (DIRECTORY / "Schedule/ElliotTimerAnalysis.mqh").read_text(encoding="utf-8-sig")
        timer = timer.replace("ElliotScheduledAnalysisResult attemptedResult", "int attemptedResult")
        request = (DIRECTORY / "Schedule/ElliotAnalysisRequest.mqh").read_text(encoding="utf-8-sig")
        request = resolve_update_intervals(request[request.index("struct ElliotAnalysisRequest"):request.rindex("};") + 1])
        request = request.replace("struct ElliotAnalysisRequest", "public class ElliotAnalysisRequest")
        request = request.replace("ElliotAnalysisSource", "int").replace("ENUM_TIMEFRAMES", "int")
        request = request.replace("UpdateTimingStats", "Stats").replace("ElliotBarProcessingState", "Controller")
        request = request.replace("ElliotAnalysisController *", "Dependency ").replace("datetime ", "long ")
        request = request.replace("iTime(", "fromBars.iTime(").replace("fromSchedule, this.advanceM1)", "fromSchedule, ref this.advanceM1)")
        request = request.replace("const ", "").replace("private:", "").replace("&from", "from")
        request = request.replace("NULL", "null").replace("::", ".")
        request = re.sub(r"^    (?=(?:int|bool|void|ulong) )", "    public ", request, flags=re.M)
        measurement = (DIRECTORY / "Schedule/ElliotTimerMeasurement.mqh").read_text(encoding="utf-8-sig")
        deferred = (DIRECTORY / "Schedule/ElliotDeferredWaveRedraw.mqh").read_text(encoding="utf-8-sig")
        deferred = deferred.replace("ElliotChartController *", "Dependency ")
        batch += scoped_class_fixture(deferred.replace("ElliotAnalysisController *", "Dependency "),
                                      "ElliotDeferredWaveRedraw").replace(": MqlApi,", ": Api,")
        budget = (DIRECTORY / "Schedule/ElliotTimerBudgetScope.mqh").read_text(encoding="utf-8-sig")
        batch += scoped_class_fixture(budget, "ElliotTimerBudgetScope").replace(": MqlApi,", ": Api,")
        restore_source = (DIRECTORY / "Schedule/ElliotStatusRestoreBatch.mqh").read_text(encoding="utf-8-sig")
        batch += scoped_class_fixture(restore_source.replace("ZigZagElliotSavedDisplays *", "Controller "),
                                      "ElliotStatusRestoreBatch").replace(": MqlApi,", ": Api,")
        plan = (DIRECTORY / "Schedule/ElliotTimerDisplayPlan.mqh").read_text(encoding="utf-8-sig")
        plan = resolve_update_intervals(plan[plan.index("struct ElliotTimerDisplayPlan"):plan.rindex("};") + 1])
        plan = plan.replace("struct ElliotTimerDisplayPlan", "public class ElliotTimerDisplayPlan").replace("::", ".")
        plan = plan.replace("UpdateTimingStats", "Stats").replace("ZigZagElliotSavedDisplays", "Controller")
        plan = re.sub(r"^    (?=(?:bool|void) )", "    public ", plan, flags=re.M)
        plan = plan.replace("private:", "").replace("&from", "from").replace("const bool", "bool")
        plan = plan.replace("const ElliotScheduledAnalysisResult ", "int ").replace("const ulong ", "ulong ")
        band_methods = ""
        for name, signature in (
            ("draw", "public void draw(bool fromPending)"),
            ("onTimer", "public void onTimer(ulong fromEntryTick,bool fromPending)"),
            ("isDue", "bool isDue(ulong fromTick)"),
        ):
            body = method(band, name).replace("NULL", "null").replace("::", ".")
            band_methods += signature + "{" + body + "}\n"
        source = r'''
using System;
public static class DrawChartViewCache {
 public static void observeSeries(long bar,int count,int previous){}
}
public static class DrawWorkload {
 public static void recordStatus(int part,int peak,ulong elapsed){}
}
public static class DrawAuditBudget {
 public static bool active;
 public static int starts;
 public static void setActive(bool value){
  if(active==value)throw new Exception("unpaired audit budget");
  active=value;if(value)starts++;
 }
}
public static class DrawSyncTiming {
 public static bool regular;
 public static void setTimerBudgetActive(bool active){
  if(!DrawAuditBudget.active || regular==active)throw new Exception("unpaired regular budget");
  regular=active;
 }
 public static bool slow;
 public static int deferred;
 public static ulong wait;
 public static bool waitReached(ulong limit){return wait>=limit;}
 public static bool hasSlowReadSince(ulong tick){return slow;}
 public static void recordSyncDeferral(){deferred++;}
}
public class ElliotTimerMeasurement : Api {
 public ulong startMicroseconds,entryTick,labelMicroseconds;
 public bool analysisAttempted,deferIdle;
 public void start(){''' + method(measurement, "start") + r'''}
 public bool hasElapsed(int fromBudgetMs){''' + method(measurement, "hasElapsed") + r'''}
 public bool isSlow(){''' + resolve_update_intervals(method(measurement, "isSlow")) + r'''}
}
public class Api {
 public static ulong now,elapsed;public static int position;
 public static string trace="";
 public const int stageM5ObservationUpdate=1,stageChartEvent=2,stageLogOutput=3,stageCalculate=4,stageTimerGap=5;
 public static ulong GetTickCount64(){return now;}
 public static ulong GetMicrosecondCount(){return now*1000+elapsed;}
 public static long ChartID(){return 42;}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Util {public static bool isStrategyTester(){return false;}}
public class AuxiliaryUpdateSchedule {public static bool isDue(ulong now,ulong last,int interval,long chart,int slot,bool tester){return now-last>=(ulong)interval;}}
public class ZigZagElliotDrawBatch : Api, IDisposable {
 public ZigZagElliotDrawBatch(object panel){}
 public void finishPanel(bool fromTimer){Check(fromTimer,"timer flush checks panel deletions");trace+="finish ";elapsed+=17;}
 public void finishViewCache(){}
 public bool finishRedraw(){return true;}
 const string timerPanel="panel",timerViewCache="view",timerChartRedraw="flush";
 public void finish(Controller.TimerTrace fromTiming){''' + method(draw_scope_source(), "finish").replace("NULL", "null") + r'''}
 public void Dispose(){}
}
public class Stats : Api {
 public ulong auxiliary;public int interval,records;
 public double getTimerMilliseconds(){return 1.0;}
 bool timerRecorded;ulong lastTimerEndTick;
 public ulong getElapsedSinceTimer(ulong fromNowTick){''' + method(stats, "getElapsedSinceTimer") + r'''}
 public string getLastState(){return "status";}
 public void recordTimer(ulong entry,ulong end,ulong duration,ulong label,bool executed){
  Check(label==11 && duration>=label+17,"label excludes idle and total includes draw completion");
  Check(entry==now && end==now,"timer entry and completion ticks");
  if(executed){trace+="done-analysis";}else{trace+="done-idle";}
  records++;timerRecorded=true;lastTimerEndTick=end;
 }
 public bool hasTimerGap(){return records>1;}
 public ulong getTimerGapMilliseconds(){return 123;}
 public void beginAttempt(ulong entry,ulong started,int seconds,ulong aux){trace+="attempt ";auxiliary=aux;interval=seconds;}
}
public class Dependency : Api {
 public int recoveries;public bool recovering;
 public void setRecoveryDrawing(bool delayed){recovering=delayed;if(delayed)recoveries++;}
 public int timerCalls,viewCalls,lastView,m5Calls,bandCalls,cleanupCalls;
 public int changedCalls,calculateCalls,quotes;
 public bool warming;
 public bool isWarmingUp(){return warming;}
 public void updateOnCalculate(bool mode,int previous,int total,long bar){calculateCalls++;}
 public void drawBidAsk(){quotes++;}
 public bool isInfoWidthPressed(){return false;}
 public bool syncVerticalFitButtonState(object data){return false;}
 public ulong startSlowOperation(){return GetMicrosecondCount();}
 public void completeSlowOperation(int stage,ulong started){}
 public int begins,ends;
 public void beginProcessingTimeUpdateBatch(){begins++;}
 public int deferredLabels;
 public void endProcessingTimeUpdateBatch(bool defer=false){ends++;if(defer)deferredLabels++;}
 public int diagnosticFlushes,gaps;
 public void recordSlowOperation(int stage,ulong micros){
  Check(stage==stageTimerGap && micros==123000,"gap measured in microseconds");gaps++;
 }
 public void flushSlowOperationDiagnostics(){diagnosticFlushes++;}
 public bool redrawOnIdle;
 public int deferredCalls;
 public void updateOnTimer(bool mode,bool defer){
  timerCalls++;if(defer){deferredCalls++;trace+="defer ";return;}trace+="aux ";elapsed+=23;
 }
 public void updateTimingStatus(Stats stats,int seconds,ulong tick){trace+="label ";elapsed+=11;}
 public bool updateIdle(object data){trace+="idle ";elapsed+=7;return redrawOnIdle;}
 public Dependency current;
 public bool isAnalysisSucceeded;
 public Dependency getElliotAll(){return current;}
 public bool redrawView=true;
 public int strengthStarts,strengthEnds,forceRedraws;
 public int waveDraws,holds,commits,rollbacks;
 public bool canHold=true;
 public bool canHoldChartResult(){return canHold;}
 public void holdChartResult(){holds++;}
 public void finishChartResult(bool drawn){if(drawn)commits++;else rollbacks++;}
 public void redrawDeferredWaves(object data){waveDraws++;}
 public void drawAll(object data){waveDraws++;Controller.DrawChartActivity.pending=false;}
 public bool onChartChange(object data,bool defer){trace+="waves ";viewCalls++;lastView=position;if(redrawView&&!defer)waveDraws++;return redrawView;}
 public void reposition(){trace+="position ";}
 public bool retained,createdMarkers;
 public bool keptChartView(){return retained;}
 public void redraw(long now){trace+="alerts ";}
 public bool hasCreatedMarkers(){return createdMarkers;}
 public ulong savedUs;
 public int restoreCalls;
 public void update(bool changed,bool restore){
  trace+="saved ";elapsed+=savedUs;m5Calls++;if(changed)changedCalls++;if(restore)restoreCalls++;lastView=position;
 }
 public string completeUpdateTiming(ulong ended,ulong tick){return "";}
 public void info(string method,string text){}
 public void draw(object history){bandCalls++;lastView=position;trace+="band ";elapsed+=5;}
 public void acquire(long chart){}
}
''' + batch + draw_sync_policy_fixture() + schedule_fixture() + analysis_schedule_fixture() + r'''
public class MarketContext {public int timeFrame=5;public string symbolName="GBPUSD";}
public class Band : Api {
 public Dependency rankDeltaRibbon=new Dependency(),rankDeltaBandMouseMove=new Dependency();
 object rankDeltaBandHistory=new object();
 ulong lastRankDeltaBandCheck;
''' + band_methods + r'''
}
public class Controller : Api {
 void toggleInfoWidth(){}
 public static class DrawChartActivity {
  public static bool pending=false;
  public static ulong pollDisplay(ulong tick){return 0;}
  public static bool needsWaves(){return pending;}
  public static bool takeRegular(){return false;}
 }
''' + plan + r'''
 const string __FUNCTION__="updateM5ObservationDisplay";
 Dependency logger=new Dependency();
 public bool chartChangeBatchingEnabled=true,timerMode=true,normalTimerEvent;
 public class AlertController {
  public int checks;
  public void retryPendingSnapshotIfDue(){checks++;}
 }
 public AlertController alertController=new AlertController();
 const int statusLabelUs=1,statusLabelMaxUs=2,statusCompleteUs=3,statusCompleteMaxUs=4;
 const int regularDrawUs=5,regularDrawMaxUs=6;
 const string timerWaveDraw="wave",timerSavedDisplay="saved",timerChartChange="chart",timerAuxiliary="aux",
  timerUpdate="update",timerStatus="status",timerPanel="panel",timerViewCache="view",timerChartRedraw="flush",timerDiagnostics="diagnostics";
 static long TimeLocal(){return (long)now/1000;}
 const int PERIOD_M1=1;
 public static long server;
 static class ElliotBarDecision {
  static long serverNow(){return server;}
  static long m1Deadline(long fromBar){''' + method(decision, "m1Deadline") + r'''}
  const int ZZE_TIMER_SECONDS=1;
  public static bool wouldMissM1Deadline(long fromBar,ulong fromDelayMs){
''' + method(decision, "wouldMissM1Deadline").replace("datetime ", "long ") + r'''}
 }
 ''' + request + r'''
 static class ElliotTimerAnalysis {
  public static bool shouldCalculateFallback(long fromCurrentBarTime,ulong fromNow,ulong fromGap,
      int fromTimeFrame,ElliotAnalysisSchedule fromSchedule,ref bool advanceM1){
''' + resolve_update_intervals(method(timer, "shouldCalculateFallback").replace("::", ".")) + r'''}
  public static bool beginIfDue(ElliotAnalysisSchedule fromSchedule,Stats fromStats,int fromTimeFrame,
      ulong fromEntryTick,ulong fromAuxiliaryMicroseconds,bool fromForceAttempt){
''' + method(timer, "beginIfDue") + r'''}
  public static int attemptedResult(bool fromDrawn){
''' + method(timer, "attemptedResult") + r'''}
  public static bool finish(ElliotDeferredWaveRedraw fromRedraw,TimerTrace fromTiming,bool fromDrawn){
''' + method(timer, "finish") + r'''}
 }
 public class TimerTrace {
  public int captures,successes;
  public void captureNormalTimer(long local,long delay,ulong tick){captures++;}
  public void recordAnalysis(long local){successes++;}
  public string phases="";
  public void beginTimer(bool chart){phases=chart?"view ":"normal ";}
  public void markTimer(string phase){phases+=phase+" ";}
 }
 public TimerTrace eventTiming=new TimerTrace();
 public ElliotAnalysisSchedule analysisSchedule=new ElliotAnalysisSchedule();
 public MarketContext marketContext=new MarketContext();
 public ElliotChartRedrawSchedule chartRedrawSchedule=new ElliotChartRedrawSchedule();
 public Dependency chartController=new Dependency(),analysisController=new Dependency(),
  m5ObservationDisplayController=new Dependency(),currencyStrengthController=new Dependency();
 public Band rankDeltaBand=new Band();
 public object elliotPanel=new object();public Dependency databaseAlertDisplayController=new Dependency();
 Controller savedDisplays {get{return this;}}
 public bool pendingAlerts,alertBusy;
 public ulong alertUs;
 bool hasPendingAlerts(){return pendingAlerts;}
 public int alertChecks;
 bool flushAlerts(ulong tick,bool busy,Dependency chart,Dependency strength,object panel){
  alertChecks++;alertBusy=busy;
  if(!pendingAlerts || busy)return false;
  pendingAlerts=false;elapsed+=alertUs;
  if(batchStatus)statusRestorePending=true;
  return true;
 }
 public bool batchStatus;
 public bool statusRestorePending;
 public long currentBar;
 long iTime(string symbol,int frame,int shift){return currentBar;}
 public int executions,completions,redraws;
 class Idle { public void reset(){} }
 Idle idleAnalysis=new Idle();
 Controller analysisState {get{return this;}}
 Controller bars {get{return this;}}
 Controller diagnostics {get{return this;}}
 public long processed,fallbackBar;public ulong fallbackGap;public int fallbackCalls;
 long getLastProcessedTime(){return processed;}
 public const int analysisTimer=0,analysisCalculateFallback=1,analysisTester=2;
 const int scheduledAnalysisSkipped=0,scheduledAnalysisAttempted=1,scheduledAnalysisDrawn=2;
 public int lastSource=-1;
 public bool advanced;
 void recordFallback(long bar,ulong gap,string state,Dependency log,bool advance=false){
  advanced=advance;fallbackCalls++;fallbackBar=bar;fallbackGap=gap;
 }
 public Stats updateTimingStats=new Stats();
 Controller timingDiagnostics {get{return this;}}
 public int savedHolds,auxHolds;
 void recordTimerWindow(double ms,bool saved,bool aux){if(saved)savedHolds++;if(aux)auxHolds++;}
 public int idleReturnChecks;
 bool deferFallback;
 const int fallbackCalculateUs=1,fallbackCalculateMaxUs=2;
 void flushFallbackDraw(bool fromTimer,long fromBar){}
 public int optionPolls;
 void pollPanelOptions(){optionPolls++;}
 void restoreLivePanelIfDue(){idleReturnChecks++;}
 bool expireChartCorrection(long bar){return false;}
 public Dependency historyReadiness=new Dependency();
 public bool historyAvailable,receivedReady;
 bool isAnalysisDataReady(){return historyAvailable;}
 void logTesterProgress(string message){}
 public bool drawSuccess=true;
 public ulong executionUs=31;
 bool execute(int source,bool ready=false){
  receivedReady=ready;lastSource=source;executions++;trace+="execute ";elapsed+=executionUs;
  if(drawSuccess){chartController.waveDraws++;if(batchStatus)statusRestorePending=true;}return drawSuccess;
 }
 void logTimingDiagnostics(ulong tick){
  Check(chartController.begins==chartController.ends,"label batch closed before diagnostics");
  Check(tick==now && updateTimingStats.records==completions+1,"record before log");
  Check(chartController.diagnosticFlushes==completions,"flush after periodic log");
  completions++;
 }
 long TimeCurrent(){return 1;}
 void restorePanelOrder(object strength,object observations,object panel){trace+="order ";}
 void redrawFixedLayers(object alerts,object strength,object panel){redraws++;trace+="redraw ";}
 void cleanupSavedDisplaysIfPending(){logger.cleanupCalls++;}
 public int cleanupCount(){return logger.cleanupCalls;}
 class ZigZagElliotStrengthBatch : IDisposable {
  Dependency chart;
  public ZigZagElliotStrengthBatch(Dependency strength,Dependency chart){
   this.chart=chart;chart.strengthStarts++;
  }
  public void finish(bool force=false){
   if(chart==null)return;
   chart.strengthEnds++;
   if(force)chart.forceRedraws++;
   chart=null;
  }
  public void Dispose(){finish();}
 }
'''
        source += chart_change_layers_fixture("Band", "Dependency", "object")
        source += chart_event_fixture("Controller", "Dependency", "Dependency", "object", "Band", recovery=True)
        source += saved_display_fixture(
            "public void batchStatusRestore(bool fromEnabled)",
            "bool hasObservations()",
            "string updateObservations(bool fromViewChanged)",
            "void refreshObservations(bool fromViewChanged,ElliotChartRedrawSchedule fromSchedule,"
            "Dependency fromChart,Dependency fromLogger,string fromMethod)")
        for name, signature in (
            ("onCalculate", "int onCalculate(int fromRatesTotal,int fromPrevCalculated,long fromCurrentBarTime)"),
            ("prepareCalculate", "bool prepareCalculate()"),
            ("checkWarmup", "bool checkWarmup(ref bool fromAnalysisDataReady)"),
            ("processLiveCalculate", "void processLiveCalculate(long fromCurrentBarTime,bool fromAnalysisDataReady)"),
            ("processTesterCalculate", "void processTesterCalculate(bool fromAnalysisDataReady)"),
            ("onTimer", "void onTimer()"),
            ("prepareTimerTasks", "bool prepareTimerTasks(ulong fromEntryTick,ElliotTimerTasks fromTasks)"),
            ("updateTimerDisplays", "bool updateTimerDisplays(ElliotTimerTasks fromTasks,bool fromWavesHandled=false)"),
            ("prioritizeBar", "void prioritizeBar(ElliotTimerMeasurement fromMeasurement,bool fromChartChange,ElliotTimerDisplayPlan fromPlan)"),
            ("processChartChange", "bool processChartChange(bool fromDeferWaves=false)"),
            ("completeRedraw", "void completeRedraw()"),
            ("updateTimerContent", "void updateTimerContent(ElliotTimerMeasurement fromMeasurement,ElliotTimerTasks fromTasks,ElliotTimerDisplayPlan fromPlan)"),
            ("updateTimerAnalysisAndAlerts", "void updateTimerAnalysisAndAlerts(ElliotTimerMeasurement fromMeasurement,ElliotTimerDisplayPlan fromPlan)"),
            ("restorePendingWaves", "void restorePendingWaves()"),
            ("executeTimerUpdate", "void executeTimerUpdate(ElliotTimerMeasurement fromMeasurement,ZigZagElliotDrawBatch fromDrawBatch,ElliotTimerTasks fromTasks)"),
            ("finishTimerUpdate", "void finishTimerUpdate(ElliotTimerMeasurement fromMeasurement,ElliotTimerDisplayPlan fromPlan,ZigZagElliotProcessingBatch fromBatch,ZigZagElliotDrawBatch fromDrawBatch)"),
            ("updateTimerAuxiliaryDisplays", "ulong updateTimerAuxiliaryDisplays(ElliotTimerMeasurement fromMeasurement,ElliotTimerDisplayPlan fromPlan)"),
            ("updateTimerStatus", "ulong updateTimerStatus(bool fromSkipIdle)"),
            ("completeTimerTiming", "ulong completeTimerTiming(ElliotTimerMeasurement fromMeasurement,ZigZagElliotProcessingBatch fromBatch,ZigZagElliotDrawBatch fromDrawBatch)"),
            ("flushTimerDiagnostics", "void flushTimerDiagnostics(ulong fromEndTick)"),
            ("updateTimerAuxiliary", "ulong updateTimerAuxiliary(ulong fromEntryTick,bool fromDeferAuxiliary)"),
            ("tryCalculateFallback", "bool tryCalculateFallback(long fromCurrentBarTime,bool fromAnalysisDataReady)"),
            ("executeScheduledAnalysis", "int executeScheduledAnalysis(ElliotAnalysisRequest fromRequest)"),
            ("updateSavedDisplays", "void updateSavedDisplays(bool fromViewChanged=false)"),
            ("startSlowOperation", "ulong startSlowOperation()"),
            ("completeSlowOperation", "void completeSlowOperation(int fromStage,ulong fromStarted)"),
            ("updateM5ObservationDisplay", "void updateM5ObservationDisplay(bool fromViewChanged=false)"),
        ):
            mapped = controller.replace("ElliotScheduledAnalysisResult ", "int ")
            timer_params = {"updateTimerAuxiliary": 2, "updateTimerStatus": 1, "completeTimerTiming": 3}
            timer_class = "ZigZagElliotTimerUpdateController"
            if name == "prepareTimerTasks":
                body = delegate(method(mapped, "onTimer"), timer_class, name, keep_params=2)
            elif name == "onTimer":
                body = re.sub(timer_class + r"::prepareTimerTasks\(measurement\.entryTick, tasks,[^;]+?\)\) \{",
                              "this.prepareTimerTasks(measurement.entryTick, tasks)) {", method(mapped, name))
                self.assertIn("this.prepareTimerTasks(measurement.entryTick, tasks)", body)
            elif name in timer_params:
                caller = "updateTimerAuxiliaryDisplays" if name == "updateTimerAuxiliary" else "finishTimerUpdate"
                body = delegate(method(mapped, caller), timer_class, name, keep_params=timer_params[name])
                body = body.replace("ZigZagElliotChartEventController::completeRedraw(this.chartController, "
                                    "this.currencyStrengthController, this.savedDisplays, this.elliotPanel);",
                                    "this.completeRedraw();")
            else:
                body = method(executor if name in ("startSlowOperation", "completeSlowOperation") else mapped, name)
            if name in ("prioritizeBar", "updateTimerContent"):
                body = body.replace("ElliotStatusRestoreBatch statusBatch(GetPointer(this.savedDisplays), ",
                                    "using(var statusBatch=new ElliotStatusRestoreBatch(this.savedDisplays, ")
                body = re.sub(r"(using\(var statusBatch=[^;]+);", r"\1) {", body) + "}"
            if name == "executeTimerUpdate":
                body = body.replace("ElliotTimerDisplayPlan plan;", "var plan=new ElliotTimerDisplayPlan();")
            if name == "restorePendingWaves":
                body = body.replace("ElliotAll *latest", "var latest")
                body = re.sub(r"ZigZagElliotChartEventController::completeRedraw\([^;]+\);", "this.completeRedraw();", body)
            if name in ("finishTimerUpdate", "updateTimerAuxiliaryDisplays"):
                body = resolve_update_intervals(body)
                # Preserve the runtime arguments. The remaining controller fields are bound above.
                for step, count in timer_params.items():
                    if (step == "updateTimerAuxiliary") != (name == "updateTimerAuxiliaryDisplays"):
                        continue
                    call = re.search(timer_class + "::" + step + r"\(([^)]+)\)", body)
                    args = call[1].split(",")
                    self.assertTrue(all(arg.strip().startswith("this.") for arg in args[count:]))
                    body = body.replace(call[0], "this." + step + "(" + ",".join(args[:count]) + ")")
            if name == "flushTimerDiagnostics":
                body = delegate(body, "ElliotUpdateDiagnostics", name)
                body = re.sub(r"logTimingDiagnostics\(([^,]+),[^;]+\);", r"logTimingDiagnostics(\1);", body)
            body = body.replace("NULL", "null").replace("::", ".")
            body = body.replace("GetPointer(this.eventTiming)", "this.eventTiming")
            body = body.replace("this.timerManager.isBatchingEnabled()", "this.chartChangeBatchingEnabled")
            if name in ("processChartChange", "completeRedraw", "executeScheduledAnalysis"):
                body = body.replace("ZigZagElliotChartEventController.", "this.")
            body = body.replace("ElliotAnalysisRequest request;", "var request=new ElliotAnalysisRequest();")
            if name == "executeScheduledAnalysis":
                body = resolve_update_intervals(body)
                body = body.replace("ElliotDeferredWaveRedraw waveRedraw(this.analysisController, fromRequest.deferredWaves);",
                                    "using(var waveRedraw=new ElliotDeferredWaveRedraw(this.analysisController, fromRequest.deferredWaves)) {") + "}"
            if name == "onCalculate":
                body = body.replace("checkWarmup(isAnalysisDataReady)", "checkWarmup(ref isAnalysisDataReady)")
            if name in ("executeTimerUpdate", "onCalculate"):
                body = body.replace("ZigZagElliotProcessingBatch processingBatch(this.chartController);",
                                    "using(var processingBatch=new ZigZagElliotProcessingBatch(this.chartController)) {") + "}"
            if name == "onTimer":
                body = body.replace("ElliotTimerBudgetScope budgetScope(tasks.timerUpdateDue);",
                                    "using(var budgetScope=new ElliotTimerBudgetScope(tasks.timerUpdateDue)) {") + "}"
            if name in ("onTimer", "onCalculate"):
                body = body.replace("ElliotTimerMeasurement measurement;", "var measurement=new ElliotTimerMeasurement();")
                body = body.replace("ElliotTimerTasks tasks;", "var tasks=new ElliotTimerTasks();")
                body = body.replace("ZigZagElliotDrawBatch drawBatch(this.elliotPanel);",
                                    "using(var drawBatch=new ZigZagElliotDrawBatch(this.elliotPanel)) {") + "}"
            visibility = "private " if name in (
                "updateTimerContent", "updateTimerAnalysisAndAlerts", "finishTimerUpdate", "updateTimerAuxiliaryDisplays"
            ) else "public "
            source += visibility + signature + " {" + body + "}\n"
        source += r'''
}
public class Fixture : Api {
 public static string Run(){
  var plan=new Controller.ElliotTimerDisplayPlan();
  var slots=new ElliotChartRedrawSchedule();
  var measure=new ElliotTimerMeasurement();
  DrawSyncPolicy.setAnalysisSlot(0,5);
  plan.prepare(measure,false,new Stats(),slots,new Controller());
  plan.resolveAuxiliary(measure,slots);
  Check(plan.deferAuxiliary && !plan.deferSaved,"live slot only defers auxiliary");
  plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary,"resume even when the next timer hits the same slot");
  plan.prepare(measure,true,new Stats(),slots,new Controller());
  plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary,"chart changes bypass slot");
  plan.prepare(measure,false,new Stats(),slots,new Controller());
  slots.request(0);
  plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary,"pending chart bypasses slot");
  slots.reset(0);
  DrawSyncPolicy.setAnalysisSlot(1,5);
  plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary,"other charts can draw");
  DrawSyncPolicy.setAnalysisSlot(-1,5);
  var regular=new Controller.ElliotAnalysisRequest();
  plan.resolvePriority(measure,1,true);
  Check(plan.wavesHandled && !plan.prepareRegularAnalysis(measure,0,regular),"priority recovery prevents double analysis");
  plan.resolvePriority(measure,1,false);
  Check(!plan.wavesHandled && measure.analysisAttempted,"failed without deferred waves");
  plan.resolvePriority(measure,0,false);
  Check(!plan.wavesHandled && plan.prepareRegularAnalysis(measure,0,regular),"normal analysis after skipped priority");
  plan.recordAnalysisResult(measure,1);
  Check(measure.analysisAttempted && !plan.wavesHandled,"failed regular analysis blocks saved alerts");
  plan.recordAnalysisResult(measure,0);
  Check(!measure.analysisAttempted,"skipped regular analysis allows saved alerts");
  plan.prepare(measure,false,new Stats(),slots,new Controller());
  Check(!plan.deferSaved,"no delay before saved display");
  elapsed=49999;plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary,"below auxiliary budget");
  elapsed=50000;plan.resolveAuxiliary(measure,slots);
  Check(plan.deferAuxiliary && !measure.isSlow(),"50ms defers auxiliary only");
  elapsed=99999;plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary && !measure.isSlow(),"resume after one deferral");
  elapsed=100000;Check(measure.isSlow() && !measure.hasElapsed(200),"100ms saved display budget");
  elapsed=200000;Check(plan.resolveIdle(measure,slots) && measure.deferIdle,"200ms idle deferral");
  Check(!plan.resolveIdle(measure,slots) && !measure.deferIdle && !slots.deferIdleDisplay(true,true),"idle resume and chart change");
  elapsed=0;
  DrawSyncTiming.slow=true;
  var savedTarget=new Controller();var savedPlan=new Controller.ElliotTimerDisplayPlan();
  savedPlan.prepare(measure,false,new Stats(),slots,savedTarget);
  Check(savedPlan.deferSaved,"slow sync defers saved display");
  savedPlan.prepare(measure,false,new Stats(),slots,savedTarget);
  Check(!savedPlan.deferSaved,"next timer resumes saved display");
  savedPlan.prepare(measure,true,new Stats(),slots,savedTarget);
  Check(!savedPlan.deferSaved,"chart change bypasses saved deferral");
  plan.resolveAuxiliary(measure,slots);
  Check(plan.deferAuxiliary && DrawSyncTiming.deferred==1,"slow sync defers auxiliary only");
  plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary && DrawSyncTiming.deferred==1,"no repeated deferral");
  slots.request(100);
  plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary,"pending chart change has priority");
  DrawSyncTiming.slow=false;
  slots.reset(0);
  plan.prepare(measure,false,new Stats(),slots,new Controller());
  plan.resolveAuxiliary(measure,slots);
  Check(!plan.deferAuxiliary && !plan.isAlertBusy(measure,slots),"light timer before auxiliary drawing");
  elapsed=20000;DrawSyncTiming.slow=true;
  Check(!measure.isSlow() && plan.isAlertBusy(measure,slots),"late sync wait defers alert read below 100ms");
  Check(plan.resolveIdle(measure,slots) && measure.deferIdle,"late sync wait defers idle work below 200ms");
  measure.start();
  Check(!plan.resolveIdle(measure,slots) && !measure.deferIdle,"idle resumes after one busy timer");
  measure.analysisAttempted=true;
  Check(plan.resolveIdle(measure,slots) && !measure.deferIdle,"analysis keeps normal processing labels");
  measure.analysisAttempted=false;
  plan.prepare(measure,true,new Stats(),slots,new Controller());
  Check(!plan.resolveIdle(measure,slots),"chart change keeps idle work");
  slots.request(100);
  plan.prepare(measure,false,new Stats(),slots,new Controller());
  Check(!plan.resolveIdle(measure,slots),"pending view keeps idle work");
  slots.reset(0);elapsed=0;DrawSyncTiming.slow=false;
  DrawSyncTiming.wait=100000;measure.start();measure.analysisAttempted=true;
  plan.prepare(measure,false,new Stats(),slots,new Controller());
  Check(plan.resolveIdle(measure,slots) && measure.deferIdle,"100ms defers optional status even during analysis");
  Check(plan.resolveIdle(measure,slots) && !measure.deferIdle,"resume after a single deferral");
  DrawSyncTiming.wait=0;measure.analysisAttempted=false;
  var test=new Dependency();
  using(var batch=new ZigZagElliotProcessingBatch(test)){}
  Check(test.begins==1 && test.ends==1,"scope exit closes outstanding batch");
  using(var batch=new ZigZagElliotProcessingBatch(test)){batch.finish();batch.finish();}
  Check(test.begins==2 && test.ends==2,"explicit finish and disposal close once");
  for(int i=0;i<8;i++){
   var view=new Controller();var chart=view.chartController;
   chart.redrawView=(i&1)!=0;
   if((i&2)==0)view.elliotPanel=null;
   if((i&4)==0)view.databaseAlertDisplayController=null;
   trace="";view.processChartChange();
   Check(trace=="saved band position waves "+(i==0?"":"redraw "),"observation status, band, strength, waves and fixed layers in order");
   Check(chart.strengthStarts==1 && chart.strengthEnds==1,"single strength batch per chart change");
   Check(chart.forceRedraws==(i==0?0:1) && view.redraws==chart.forceRedraws,"restore only changed or visible layers");
   view.completeRedraw();
   Check(chart.strengthStarts==2 && chart.strengthEnds==2 && chart.forceRedraws==view.redraws,"standalone redraw owns its batch");
  }
  var restore=new Controller();restore.drawSuccess=false;Controller.DrawChartActivity.pending=true;
  restore.analysisController.current=new Dependency();
  now=1000;restore.onTimer();
  Check(restore.chartController.waveDraws==0 && Controller.DrawChartActivity.pending,"failed analysis remains pending");
  restore.analysisController.current=new Dependency{isAnalysisSucceeded=true};
  now=2000;restore.onTimer();now=3000;restore.onTimer();
  Check(restore.chartController.waveDraws==1 && !Controller.DrawChartActivity.pending,"one restore after success");
  var same=new Controller();same.m5ObservationDisplayController.retained=true;
  same.chartController.redrawView=false;trace="";same.processChartChange();
  Check(trace=="saved band position waves alerts ","unchanged view keeps fixed objects");
  same.databaseAlertDisplayController.createdMarkers=true;trace="";same.processChartChange();
  Check(trace=="saved band position waves alerts order ","new alert restores foreground");
  same.databaseAlertDisplayController=null;trace="";same.processChartChange();
  Check(trace=="saved band position waves ","no alerts or geometry changes");
  var noStrength=new Controller();noStrength.currencyStrengthController=null;
  trace="";noStrength.processChartChange();
  Check(trace=="saved band waves redraw ","chart change without strength still restores fixed layers");
  var statusOwner=new Controller();
  using(var statusBatch=new ElliotStatusRestoreBatch(statusOwner,true)){
   Check(statusOwner.batchStatus,"priority hold starts");
   statusOwner.statusRestorePending=true;
  }
  Check(!statusOwner.batchStatus && statusOwner.statusRestorePending,"scope exit releases hold and preserves request");
  using(var statusBatch=new ElliotStatusRestoreBatch(statusOwner,false)){
   Check(!statusOwner.batchStatus,"no hold for separate updates");
  }
  var held=new Dependency();
  using(var scope=new ElliotDeferredWaveRedraw(held,false)){
   scope.beginRecovery(held);
   Check(held.recovering,"recovery applies inside analysis");
  }
  Check(!held.recovering,"early exit restores drawing mode");
  using(var scope=new ElliotDeferredWaveRedraw(held,true)){
   scope.beginRecovery(held);
   Check(!held.recovering,"held wave excludes recovery mode");
  }
  Check(held.holds==1 && held.rollbacks==1 && held.commits==0,"abandoned analysis restores result");
  using(var scope=new ElliotDeferredWaveRedraw(held,true)){
   Check(scope.finish(false) && !scope.finish(false),"redraw restored result once");
  }
  Check(held.holds==2 && held.rollbacks==2,"disposal after restore is harmless");
  var direct=new Controller();direct.chartRedrawSchedule.reset(0);direct.analysisController.canHold=false;
  direct.chartRedrawSchedule.request(800);now=1000;direct.drawSuccess=false;direct.onTimer();
  Check(!DrawAuditBudget.active && !DrawSyncTiming.regular && DrawAuditBudget.starts>0,"audit budget scoped to timer");
  Check(direct.eventTiming.successes==0,"failed attempt preserves previous analysis");
  Check(direct.chartController.waveDraws==1 && direct.analysisController.holds==0 && direct.executions==1,
   "without a previous result the chart draws directly");
  foreach(bool success in new[]{true,false}){
   var merged=new Controller();merged.chartRedrawSchedule.reset(0);
   merged.drawSuccess=success;merged.chartRedrawSchedule.request(800);now=1000;merged.onTimer();
   var analysis=merged.analysisController;var chart=merged.chartController;
   Check(merged.executions==1 && chart.waveDraws==1 && chart.viewCalls==1,"one combined wave draw");
   Check(merged.eventTiming.phases.Contains("update chart update ")==!success,"charge recovery to chart phase only after failure");
   Check(chart.strengthStarts==chart.strengthEnds && chart.strengthStarts==(success?1:2),"recovered waves restore fixed layers once");
   Check(analysis.holds==1 && analysis.commits==(success?1:0) && analysis.rollbacks==(success?0:1),"finish matching result");
   Check(merged.m5ObservationDisplayController.changedCalls==1 && merged.rankDeltaBand.rankDeltaRibbon.bandCalls==1,"retain chart layers");
   Check(merged.analysisSchedule.getLastAttemptTick()==1000,"attempt tick");
   Check(merged.alertChecks==0,"no saved alert reads during analysis, including failures");
   merged.pendingAlerts=true;
   merged.chartRedrawSchedule.request(1800);now=2000;merged.onTimer();
   Check(merged.alertChecks==1 && merged.alertBusy && merged.pendingAlerts,"defer during chart change");
   int reads=merged.m5ObservationDisplayController.m5Calls;
   int restores=merged.m5ObservationDisplayController.restoreCalls;
   now=3000;merged.onTimer();
   Check(!merged.pendingAlerts && merged.eventTiming.phases.Contains("update saved "),"idle timer handles saved alerts");
   Check(merged.m5ObservationDisplayController.m5Calls==reads+1 && !merged.statusRestorePending
    && merged.m5ObservationDisplayController.restoreCalls==restores+1,"one observation pass including status restore");
   Check(merged.executions==1 && chart.waveDraws==2 && analysis.holds==1,"not due draws directly");
   chart.redrawView=false;merged.chartRedrawSchedule.request(20800);now=21000;merged.onTimer();
   Check(merged.executions==2 && analysis.holds==1 && chart.waveDraws==(success?3:2),"stable viewport reuses analysis object");
  }
  var live=new Controller();live.chartRedrawSchedule.reset(0);
  var saved=live.m5ObservationDisplayController;
  int previous=0;
  for(int i=0;i<1000;i++){
   now=(ulong)i;
   previous=live.onCalculate(100,previous,300);
   Check(previous==100,"tick result");
  }
  Check(live.chartController.deferredLabels==1000,"all normal ticks defer timing labels");
  Check(saved.m5Calls==0 && live.chartController.calculateCalls==1000 && live.chartController.quotes==1000,
   "live ticks update quotes without polling observations");
  Check(live.cleanupCount()==1000 && live.chartController.ends==1000,"preserve orphan cleanup and batch completion");
  now=1000;live.onTimer();
  Check(saved.m5Calls==1 && saved.changedCalls==0,"first regular timer loads saved observations");
  now=1900;live.chartRedrawSchedule.request(now);
  now=2000;live.onTimer();
  Check(saved.m5Calls==2 && saved.changedCalls==1 && live.chartController.timerCalls==2 && live.cleanupCount()==1002,
   "simultaneous timer and viewport update saved observations once using the latest view");
  live.chartChangeBatchingEnabled=false;now=3000;live.onCalculate(101,100,600);live.onTimer();
  Check(saved.m5Calls==3 && saved.changedCalls==1,"fallback timer owns the same periodic work");
  var delay=new Controller();delay.chartRedrawSchedule.reset(0);delay.marketContext.timeFrame=1;
  now=10000;delay.onCalculate(100,99,60);
  Check(delay.executions==0,"no fallback before first normal timer");
  delay.onTimer();delay.processed=60;
  now=20000;delay.onCalculate(101,100,120);
  Check(delay.executions==1,"long timer gap alone does not advance the analysis deadline");
  delay.onTimer();
  now=24999;delay.onCalculate(101,101,120);
  now=25000;delay.onCalculate(101,101,0);delay.onCalculate(101,101,60);delay.onCalculate(101,101,30);
  Check(delay.executions==1,"missing, consumed and historical bars cannot trigger fallback");
  delay.onCalculate(101,101,120);
  Check(delay.lastSource==Controller.analysisCalculateFallback && delay.executions==2 && delay.fallbackCalls==1 && delay.fallbackBar==120 && delay.fallbackGap==5000
    && delay.chartController.quotes==6 && delay.updateTimingStats.auxiliary==0,"due tick draws waves and quotes once");
  Check(delay.eventTiming.captures==2 && delay.eventTiming.successes==2 && delay.updateTimingStats.records==2
    && delay.chartController.timerCalls==2 && delay.m5ObservationDisplayController.m5Calls==1
    && delay.chartController.deferredCalls==1,"tick preserves timer window and delayed timer defers display once");
  for(int i=0;i<100;i++)delay.onCalculate(101,101,120);
  delay.processed=120;delay.onTimer();
  Check(delay.executions==2 && delay.completions==3 && delay.fallbackCalls==1,"no immediate duplicate on ticks or timer resume");
  now=40000;delay.onCalculate(101,101,120);
  Check(delay.executions==2,"same processed bar blocked even after next deadline");
  delay.onTimer();
  Check(delay.lastSource==Controller.analysisTimer && delay.executions==3,"ordinary timer keeps periodic wave updates on processed bars");
  Check(delay.chartController.recoveries>0 && !delay.chartController.recovering,"delay applies to analysis only");

  // GBPUSD 2026-12-18 first ticks in ms, assuming the last timer analysis at :54.000.
  foreach(int firstTickMs in new int[]{54081,57190,55140}){
   var late=new Controller();late.chartRedrawSchedule.reset(0);late.marketContext.timeFrame=1;
   now=1000;late.onTimer();late.processed=60;
   Controller.server=120+firstTickMs/1000;now=1000+(ulong)(firstTickMs-54000);
   late.onCalculate(101,100,120);
   Check(late.executions==2 && late.advanced && late.fallbackGap<5000 && late.fallbackBar==120
    && late.analysisSchedule.getLastAttemptTick()==now,"late M1 tick advances next analysis");
   late.analysisSchedule.requestM1Retry();Controller.server=179;
   now+=100;late.onCalculate(101,101,120);late.onTimer();
   Check(late.executions==2 && late.fallbackCalls==1 && late.analysisSchedule.getIntervalSeconds()==5,
    "no repeat while waiting, timer resumes without consuming retry");
  }
  foreach(int second in new int[]{-1,0,44,45,46,59,60,61}){
   var edge=new Controller();edge.chartRedrawSchedule.reset(0);edge.marketContext.timeFrame=1;
   now=1000;edge.onTimer();edge.processed=60;Controller.server=120+second;
   edge.onCalculate(101,100,120);
   Check(edge.advanced==(second>=45 && second<60),"next attempt vs exclusive M1 deadline");
  }
  foreach(int second in new int[]{58,59,60}){
   var due=new Controller();due.chartRedrawSchedule.reset(0);due.marketContext.timeFrame=1;
   now=1000;due.onTimer();due.processed=60;
   now=15500;due.onTimer();Controller.server=120+second;
   now=16000;due.onCalculate(101,100,120);
   int expected=Convert.ToInt32(second==59);
   Check(due.executions==1+expected && due.advanced==(second==59),
    "an already due M1 attempt can still miss the final timer tick");
   now=16050;due.onCalculate(101,101,120);
   Check(due.fallbackCalls==expected,"only one fallback on the first tick of a due bar");
  }
  var early=new Controller();early.chartRedrawSchedule.reset(0);early.marketContext.timeFrame=1;
  now=1000;early.onTimer();early.processed=60;now=1001;Controller.server=165;early.onCalculate(101,100,120);
  Check(early.executions==2 && early.advanced,"less than a timer cycle before deadline advances");
  Controller.server=179;now=1100;early.onCalculate(101,101,120);
  Check(early.executions==2,"later ticks do not re-evaluate a previously seen bar");
  var pendingRetry=new Controller();pendingRetry.chartRedrawSchedule.reset(0);pendingRetry.marketContext.timeFrame=1;
  now=1000;pendingRetry.onTimer();pendingRetry.analysisSchedule.requestM1Retry();
  now=1100;Controller.server=174;pendingRetry.onCalculate(101,100,120);
  Check(pendingRetry.executions==1 && pendingRetry.analysisSchedule.getIntervalSeconds()==5,"pending retry fits before expiry");
  Controller.server=179;
  var firstTimer=new Controller();firstTimer.chartRedrawSchedule.reset(0);firstTimer.marketContext.timeFrame=1;
  now=1000;firstTimer.onTimer();firstTimer.analysisSchedule.observeM1Bar(120);firstTimer.analysisSchedule.requestM1Retry();
  now=1100;firstTimer.onCalculate(101,100,120);
  Check(firstTimer.executions==1,"timer already attempted this bar");
  var other=new Controller();other.chartRedrawSchedule.reset(0);now=1000;other.onTimer();now=1100;
  other.onCalculate(101,100,120);Check(other.executions==1,"no deadline bypass on M5");
  Controller.server=0;
  var waiting=new Controller();waiting.chartRedrawSchedule.reset(0);waiting.marketContext.timeFrame=1;
  now=1000;waiting.onTimer();waiting.analysisSchedule.requestM1Retry();
  now=5999;waiting.onCalculate(100,100,60);
  Check(waiting.executions==1 && waiting.analysisSchedule.getIntervalSeconds()==5,"retry not consumed early");
  now=6000;waiting.onCalculate(100,100,60);
  Check(waiting.executions==2 && waiting.updateTimingStats.interval==5,"fallback consumes scheduled M1 retry");
  waiting.analysisSchedule.requestM1Retry();
  now=10999;waiting.onCalculate(100,100,60);
  Check(waiting.executions==2,"timer gap remains open but retry still waits five seconds");
  now=11000;waiting.drawSuccess=false;waiting.onCalculate(100,100,60);
  Check(waiting.executions==3 && waiting.chartController.quotes==3 && waiting.eventTiming.successes==2,
    "failed fallback still refreshes quotes without marking drawing success");
  now=25999;waiting.onCalculate(100,100,60);
  Check(waiting.executions==3,"analysis failure consumes the regular interval");
  now=26000;waiting.drawSuccess=true;waiting.onCalculate(100,100,60);
  Check(waiting.executions==4 && waiting.fallbackCalls==3,"unprocessed bar recovers at next deadline");

  var boundary=new Controller();boundary.chartRedrawSchedule.reset(0);
  now=1000;boundary.onTimer();now=17000;boundary.onTimer();
  now=21999;boundary.onCalculate(101,100,600);
  Check(boundary.executions==1,"M5 analysis due but timer gap one millisecond short");
  now=22000;boundary.onCalculate(101,101,600);
  Check(boundary.executions==2 && boundary.fallbackGap==5000,"M5 fallback at gap boundary");
  var request=new Controller.ElliotAnalysisRequest();
  Check(request.prepareFallback(600,true,5,boundary,boundary.analysisSchedule,boundary.updateTimingStats)
    && request.source==Controller.analysisCalculateFallback && request.gap==5000 && request.analysisDataReady
    && !request.advanceM1 && !request.deferredWaves,"fallback keeps warmup and elapsed time");
  request.prepareTimer(now,22,true);
  Check(request.source==Controller.analysisTimer && request.gap==0 && !request.analysisDataReady
    && request.deferredWaves && !request.needsRecovery(boundary.chartRedrawSchedule,boundary.updateTimingStats),
    "timer request discards fallback state and defers wave recovery");
  now=300;boundary.onCalculate(102,101,900);
  Check(boundary.executions==2,"clock reversal does not bypass timer delay");
  var tester=new Controller();tester.timerMode=false;tester.historyReadiness.warming=true;
  Check(tester.onCalculate(100,0,300)==0 && tester.m5ObservationDisplayController.m5Calls==1,"tester updates before warmup return");
  tester.historyReadiness.warming=false;
  Check(tester.onCalculate(101,100,600)==101 && tester.executions==1 && tester.lastSource==Controller.analysisTester,"tester analysis follows prices");
  tester.onTimer();
  Check(tester.m5ObservationDisplayController.m5Calls==2 && tester.cleanupCount()==2,"visual timer never duplicates tester updates");
  var ready=new Controller();ready.timerMode=false;ready.historyReadiness.warming=true;ready.historyAvailable=true;
  Check(ready.onCalculate(100,0,300)==100 && ready.receivedReady && ready.chartController.calculateCalls==1,
   "same-event readiness reaches tester analysis");
  ready.historyReadiness.warming=false;
  Check(ready.onCalculate(101,100,600)==101 && !ready.receivedReady,"readiness is not carried into another event");
  Check(tester.chartController.begins==tester.chartController.ends && tester.chartController.calculateCalls==1,
   "warmup closes batch without updating chart");
  var timed=new Controller();timed.chartRedrawSchedule.reset(0);
  now=10000;trace="";timed.onTimer();
  Check(timed.eventTiming.phases=="normal aux update saved status panel view flush diagnostics ","normal timer phases");
  Check(trace=="aux band attempt execute saved label finish done-analysis" && timed.updateTimingStats.auxiliary==28,
   "analysis timing includes due band, finishes drawing before measurement and skips idle");
  timed.chartController.redrawOnIdle=true;now=11000;trace="";timed.onTimer();
  Check(trace=="saved aux label idle redraw finish done-idle","waiting updates the label before idle redraw");
  timed.analysisController=null;now=12000;trace="";timed.onTimer();
  Check(trace=="saved aux label finish done-idle","waiting without analysis controller still completes timing");

  var medium=new Controller();medium.currentBar=600;medium.executionUs=99999;now=10000;trace="";medium.onTimer();
  Check(trace=="attempt execute saved defer label finish done-analysis" && medium.statusRestorePending==false,
   "at 99.999ms keep analysis and observation status, defer auxiliary only");
  var priority=new Controller();priority.currentBar=600;priority.executionUs=49999;now=10000;trace="";priority.onTimer();
  Check(trace=="attempt execute saved aux band label finish done-analysis" && priority.updateTimingStats.auxiliary==0,
   "new bar executes before saved data and auxiliary work");
  Check(priority.m5ObservationDisplayController.restoreCalls==1 && priority.m5ObservationDisplayController.changedCalls==0
   && !priority.statusRestorePending,"restore once without changing the observation read range");
  now=11000;priority.currentBar=900;priority.onTimer();
  Check(priority.executions==1,"unprocessed bar still respects analysis schedule");
  now=15999;priority.onTimer();
  Check(priority.m5ObservationDisplayController.m5Calls==3 && priority.chartController.deferredCalls==0,"4999ms gap keeps displays");
  now=20999;priority.onTimer();
  Check(priority.savedHolds==1 && priority.auxHolds==1,"count both deferred groups once");
  Check(priority.m5ObservationDisplayController.m5Calls==3 && priority.chartController.deferredCalls==1,"5000ms gap defers displays");
  Check(priority.chartController.deferredLabels==1,"delay holds timing label checks");
  now=21999;priority.onTimer();
  Check(priority.m5ObservationDisplayController.m5Calls==4 && priority.chartController.deferredCalls==2,
   "observation status resume before the time axis");
  now=22999;priority.onTimer();
  Check(priority.chartController.deferredCalls==2 && priority.auxHolds==2,"auxiliary resumes after one extra hold");
  var slow=new Controller();slow.currentBar=600;slow.executionUs=100000;now=10000;slow.onTimer();
  Check(slow.executions==1 && slow.m5ObservationDisplayController.m5Calls==0 && slow.chartController.deferredCalls==1
   && slow.statusRestorePending && slow.rankDeltaBand.rankDeltaRibbon.bandCalls==0,"defer at 100ms without losing status restore");
  now=15000;slow.processed=600;slow.onTimer();
  Check(slow.m5ObservationDisplayController.restoreCalls==1 && !slow.statusRestorePending && slow.chartController.deferredCalls==1
   && slow.rankDeltaBand.rankDeltaRibbon.bandCalls==1,"resume on next regular timer even at 5s gap");
  foreach(bool success in new[]{true,false}){
   var combinedTimer=new Controller();combinedTimer.currentBar=combinedTimer.processed=600;combinedTimer.drawSuccess=success;
   trace="";now=10000;combinedTimer.onTimer();
   Check(combinedTimer.executions==1 && trace.IndexOf("execute ")<trace.IndexOf("saved ")
    && combinedTimer.m5ObservationDisplayController.m5Calls==1 && !combinedTimer.statusRestorePending
    && combinedTimer.m5ObservationDisplayController.restoreCalls==(success?1:0),"regular analysis precedes single saved pass");
  }
  var lateDisplay=new Controller();now=10000;lateDisplay.onTimer();
  int savedBefore=lateDisplay.m5ObservationDisplayController.m5Calls;
  lateDisplay.pendingAlerts=true;lateDisplay.alertUs=100000;now=11000;lateDisplay.onTimer();
  Check(!lateDisplay.pendingAlerts && lateDisplay.statusRestorePending && lateDisplay.savedHolds==1
   && lateDisplay.m5ObservationDisplayController.m5Calls==savedBefore,"heavy alert leaves status restore queued");
  lateDisplay.pendingAlerts=true;now=12000;lateDisplay.onTimer();
  Check(!lateDisplay.statusRestorePending && lateDisplay.savedHolds==1
   && lateDisplay.m5ObservationDisplayController.m5Calls==savedBefore+1,"combined display cannot defer twice");
  var heavy=new Controller();heavy.currentBar=heavy.processed=600;
  heavy.m5ObservationDisplayController.savedUs=200000;now=10000;heavy.onTimer();
  Check(heavy.chartController.deferredLabels==1 && heavy.executions==1,"200ms preserves analysis");
  now=11000;heavy.onTimer();
  Check(heavy.chartController.deferredLabels==1,"heavy idle cannot defer twice");
  var partial=new Controller();partial.currentBar=partial.processed=600;partial.m5ObservationDisplayController.savedUs=100000;
  now=10000;trace="";partial.onTimer();
  Check(trace=="aux band attempt execute saved label finish done-analysis","due analysis precedes slow observation");
  now=11000;trace="";partial.onTimer();
  Check(trace.StartsWith("saved defer ") && partial.executions==1,"slow idle observation still defers auxiliary");
  foreach(bool success in new[]{true,false}){
   var combined=new Controller();combined.currentBar=600;combined.executionUs=100000;combined.drawSuccess=success;
   combined.chartRedrawSchedule.request(9800);now=10000;combined.onTimer();
   Check(combined.executions==1 && combined.chartController.waveDraws==1 && combined.chartController.viewCalls==1
    && combined.m5ObservationDisplayController.changedCalls==1,"chart layout retained once during slow priority analysis");
   Check(combined.analysisController.holds==1 && combined.analysisController.commits==(success?1:0)
    && combined.analysisController.rollbacks==(success?0:1),"priority analysis restores previous wave on failure");
  }

  var retry=new Controller();retry.marketContext.timeFrame=1;
  retry.analysisSchedule.prepare(1);retry.analysisSchedule.recordAttempt(1000);retry.analysisSchedule.requestM1Retry();
  var retryPlan=new Controller.ElliotTimerDisplayPlan();
  Func<bool> retryDue=()=>{
    var attempt=new ElliotTimerMeasurement();attempt.start();
    var timerRequest=new Controller.ElliotAnalysisRequest();
    return retryPlan.prepareRegularAnalysis(attempt,0,timerRequest) && retry.executeScheduledAnalysis(timerRequest)!=0;
  };
  now=5999;Check(!retryDue() && retry.updateTimingStats.interval==0,"early retry skips timing");
  now=6000;Check(retryDue() && retry.updateTimingStats.interval==5
    && retry.analysisSchedule.getIntervalSeconds()==15,"sample retry interval before clearing reservation");

  var detached=new Controller();detached.chartController=null;
  detached.updateM5ObservationDisplay();
  Check(detached.m5ObservationDisplayController.m5Calls==1,"missing timing controller still updates saved data");
  detached.m5ObservationDisplayController=null;
  detached.updateM5ObservationDisplay(true);
  var slices=new Controller();slices.chartRedrawSchedule.reset(0);now=100;
  var observations=slices.m5ObservationDisplayController;
  slices.onTimer();Check(observations.m5Calls==0 && slices.chartController.timerCalls==0
    && !slices.normalTimerEvent && slices.eventTiming.captures==0,"idle tick skips drawing");
  now=180;slices.chartRedrawSchedule.request(now);now=200;slices.onTimer();
  Check(observations.m5Calls==0,"no update on a pending view change");
  now=300;slices.onTimer();Check(observations.m5Calls==1,"chart update has priority");
  Check(slices.alertController.checks==0,"no DB retry on idle or viewport ticks");
  now=1000;slices.onTimer();Check(observations.m5Calls==2,"normal update has priority");
  Check(slices.alertController.checks==1,"regular timer checks the pending snapshot once");
  now=1100;slices.onTimer();Check(observations.m5Calls==2,"idle timer has no saved work");
  var controller=new Controller();controller.chartRedrawSchedule.reset(0);controller.alertController=null;
  now=10;position=1;controller.chartRedrawSchedule.request(now);
  now=50;position=2;controller.chartRedrawSchedule.request(now);
  controller.updateM5ObservationDisplay();controller.rankDeltaBand.draw(controller.chartRedrawSchedule.isPending());
  Check(controller.m5ObservationDisplayController.m5Calls==0 && controller.rankDeltaBand.rankDeltaRibbon.bandCalls==0,"tick-side display work deferred");
  now=100;controller.onTimer();Check(controller.chartController.viewCalls==0 && controller.chartController.timerCalls==0,"not yet due");
  now=200;position=3;controller.onTimer();
  Check(controller.eventTiming.captures==0,"view timer must not split activity");
  Check(!controller.normalTimerEvent,"chart-only timer remains inside the next gap");
  Check(controller.eventTiming.phases=="view saved chart panel view flush ","chart-only timer phases");
  Check(controller.chartController.viewCalls==1 && controller.chartController.lastView==3,"timer draws latest viewport without a tick");
  Check(controller.m5ObservationDisplayController.m5Calls==1 && controller.rankDeltaBand.rankDeltaRibbon.bandCalls==1,"saved view and band each refresh once");
  for(now=300;now<=900;now+=100)controller.onTimer();
  Check(controller.chartController.timerCalls==0 && controller.executions==0,"100ms callbacks do not run regular updates");
  for(now=1000;now<=21000;now+=100)controller.onTimer();
  Check(controller.chartController.diagnosticFlushes==21 && controller.chartController.gaps==20,"one diagnostic flush per normal timer and one gap after the first");
  Check(controller.chartController.timerCalls==21 && controller.completions==21,"regular processing remains once per second");
  Check(controller.normalTimerEvent,"regular timer closes the gap even when analysis is not due");
  Check(controller.eventTiming.captures==21 && controller.eventTiming.successes==2,"only normal timer and drawn analyses");
  Check(controller.executions==2 && controller.analysisSchedule.getLastAttemptTick()==21000,"analysis retains 20-second interval after first attempt");
  var phased=new Controller();phased.chartRedrawSchedule.reset(0);
  phased.analysisSchedule.reset(1);phased.analysisSchedule.setLiveSlot("",3);
  for(now=1000;now<=38000;now+=1000){
   phased.onTimer();
   if(now==1000 || now==18000 || now==38000)
    Check(phased.analysisSchedule.getLastAttemptTick()==now,"immediate, aligned, then periodic");
  }
  Check(phased.chartController.begins==38 && phased.chartController.ends==38,"one flush per timer");
  Check(phased.executions==3 && phased.completions==38,"no extra callbacks or repeated attempts");
  now=22001;controller.chartRedrawSchedule.request(now);now=22100;controller.updateM5ObservationDisplay();
  int before=controller.m5ObservationDisplayController.m5Calls;controller.onTimer();
  Check(controller.m5ObservationDisplayController.m5Calls==before,"regular processing does not bypass pending M5 view");
  now=22200;controller.onTimer();Check(controller.chartController.viewCalls==2 && !controller.chartRedrawSchedule.isPending(),"pending final update completes");
  controller.chartChangeBatchingEnabled=false;int timers=controller.chartController.timerCalls;
  now=23000;controller.onTimer();Check(controller.chartController.timerCalls==timers+1,"fallback regular timer retains legacy path");
  controller.timerMode=false;int idleChecks=controller.idleReturnChecks;timers=controller.chartController.timerCalls;
  Check(controller.optionPolls==0,"no polling on live charts");
  controller.onTimer();Check(controller.optionPolls==1 && controller.idleReturnChecks==idleChecks+1 && controller.chartController.timerCalls==timers,"visual timer checks panel without analysis updates");
  Check(!controller.normalTimerEvent,"early timer return clears the previous classification");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
