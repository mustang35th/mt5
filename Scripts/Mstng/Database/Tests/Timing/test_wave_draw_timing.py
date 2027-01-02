"""Verify that WaveDrawDetail belongs to the same call as the reported maximum."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import method, run_csharp
from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class
from Timing.test_zigzag_elliot_event_timing import API


DRAW = DIRECTORY.parents[1] / 'Draw'
STATS = DIRECTORY.parents[1] / 'Common/SlowOperationTimingStats.mqh'
TIMING = DRAW / 'Wave/WaveDrawTiming.mqh'


def timing_fixture(path, name, enum):
    source = path.read_text(encoding='utf-8-sig')
    values = re.search(r'enum ' + enum + r'\s*\{([^}]+)\}', source)[1].split(',')
    constants = ','.join(f'{key.strip()}={index}' for index, key in enumerate(values))
    body = csharp_class(path, name).replace(enum, 'int')
    if name == 'WaveDrawTiming':
        stats = source[source.index('struct WaveCoordinateTiming'):source.index('};', source.index('struct WaveCoordinateTiming')) + 1]
        stats = re.sub(r'^    (long|ulong|void) ', r'    public \1 ', stats, flags=re.M).replace('const ulong', 'ulong')
        start = source.index('struct WaveLabelCacheStats')
        cache = source[start:source.index('};', start) + 1]
        stats += '\npublic ' + re.sub(r'^    (int|bool) ', r'    public \1 ', cache, flags=re.M)
        body = body.replace('ZeroMemory(this.labelCache);', 'this.labelCache = new WaveLabelCacheStats();')
        body = body.replace('    WaveLabelCacheStats labelCache;', '    public WaveLabelCacheStats labelCache;')
        body = stats + '\n' + re.sub(r'ZeroMemory\((this\.\w+)\);', r'\1 = new WaveCoordinateTiming();', body)
    body = re.sub(r'ulong (\w+)\[(\w+)\];', r'ulong[] \1=new ulong[\2];', body)
    body = re.sub(r'static (void|ulong) (\w+)\(WaveDrawTiming \*', r'public static \1 \2(WaveDrawTiming ', body)
    return ' public const int ' + constants + ';\n', body.replace('NULL', 'null')


def label_fixture(program):
    """Include the production timing class in extracted label drawing methods."""
    phases, draw = timing_fixture(TIMING, 'WaveDrawTiming', 'WaveDrawPhase')
    api = API.replace('public static ulong clock;', phases + 'public static ulong clock;')
    program = re.sub(r'\b(waveLabel\w+)\b', r'Api.\1', program.replace('WaveDrawTiming::', 'WaveDrawTiming.'))
    return api[:api.index('public class Api')] + program + api[api.index('public class Api'):] + draw


class WaveDrawTimingTests(unittest.TestCase):
    def test_peak_threshold_throttle_and_reset(self):
        phases, draw = timing_fixture(TIMING, 'WaveDrawTiming', 'WaveDrawPhase')
        stages, stats = timing_fixture(STATS, 'SlowOperationTimingStats', 'SlowOperationTimingStage')
        api = API.replace('public static ulong clock;', phases + stages + '''
 public static ulong clock,tick,reads;
 public static ulong GetTickCount64(){return tick;}
''').replace('return clock;', 'reads++;return clock;')
        controller = (DIRECTORY / 'Timing/ElliotChartTiming.mqh').read_text(encoding='utf-8-sig')
        begin = method(controller.replace('WaveDrawTiming *beginWaveDrawTiming(', 'void beginWaveDrawTiming('),
                       'beginWaveDrawTiming')
        begin = begin.replace('WaveDrawTiming *timing', 'WaveDrawTiming timing').replace('NULL', 'null')
        begin = begin.replace('GetPointer(this.waveDrawTiming)', 'this.timing')
        complete = method(controller, 'completeWaveDrawTiming').replace('DrawWorkload::', '')
        complete = complete.replace('DrawChartActivity::recordWave(elapsed);', '')
        complete = complete.replace('this.slowOperationTimes', 'this.stats').replace('NULL', 'null')
        source = api + draw + stats + r'''
public class Fixture : Api {
 bool slowTimingEnabled,initialDraw=true;
 const int workloadInitialDraw=0,workloadWaveDraw=1;
 ulong[] totals=new ulong[2];
 void recordOperation(int index,ulong elapsed){totals[index]+=elapsed;}
 WaveDrawTiming beginWaveDrawTiming(bool fromAnalysis){''' + begin + r'''}
 void completeWaveDrawTiming(WaveDrawTiming fromTiming){''' + complete + r'''}
 WaveDrawTiming timing=new WaveDrawTiming();
 SlowOperationTimingStats stats=new SlowOperationTimingStats();
 void Draw(bool analysis,ulong duration){
  Check(beginWaveDrawTiming(analysis)==timing,"timing instance");
  if(analysis){clock+=100000;WaveDrawTiming.mark(timing,waveDrawFit);}
  clock+=duration-(analysis?100000UL:0UL)-10000;
  WaveDrawTiming.mark(timing,waveDrawZigZag);
  clock+=10000;WaveDrawTiming.mark(timing,waveDrawView);
  Check(timing.total()==duration,"wrong total");
  completeWaveDrawTiming(timing);
 }
 public string Run(){
  Check(beginWaveDrawTiming(false)==null,"disabled");
  completeWaveDrawTiming(null);
  slowTimingEnabled=true;
  WaveDrawTiming.mark(null,waveDrawCleanup);
  WaveDrawTiming.markLabel(null,waveLabelPoint);WaveDrawTiming.finishFrame(null,0,true);
  WaveDrawTiming.finishConversion(null,WaveDrawTiming.startConversion(null),false);
  Check(reads==0,"disabled clock");
  Draw(false,49999);Check(!stats.isLogDue(0) && timing.takeLog()=="","fast draw");
  Check(!stats.record(stageTimerGap,4999999) && stats.record(stageTimerGap,5000000),"gap threshold");
  Draw(false,50000);
  Check(totals[0]==49999 && totals[1]==50000,"initial draw counted only once");
  string first=stats.takeLog(0);
  Check(first.Contains("WaveDraw(count=1 maxMs=50.0 ageMs=0)") && first.Contains("TimerGap(count=1 maxMs=5000.0"),"50ms boundary");
  Check(timing.takeLog().Contains("path=redraw"),"50ms detail");
  Draw(true,1000000);
  Check(stats.takeLog(0).Contains("WaveDraw(count=1 maxMs=1000.0 ageMs=0)"),"threshold");
  string text=timing.takeLog();
  Check(text.Contains("path=analysis fitMs=100.0") && text.Contains("zigzagMs=890.0"),"analysis details");
  stats.markLogCompleted(10);
  tick=20;Draw(true,1300000);
  tick=30;Draw(false,1600000);
  tick=40;Draw(true,1600000);Draw(true,1200000);Draw(false,100000);
  Check(!stats.isLogDue(60009),"too early");
  Check(stats.takeLog(60010).Contains("WaveDraw(count=5 maxMs=1600.0 ageMs=59980)"),"peak timestamp");
  text=timing.takeLog();
  Check(text.Contains("path=redraw fitMs=0.0") && text.Contains("zigzagMs=1590.0") &&
        text.Contains("viewMs=10.0) ElliotLabelDetail("),"first maximum retained, no prior FIT");
  Check(timing.takeLog()=="","duplicate details");
  Draw(true,2000000);timing.reset();stats.reset();
  Check(timing.takeLog()=="" && !stats.isLogDue(70000),"pending data after reset");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_label_breakdown_and_frame_subtotals_follow_same_peak(self):
        source = label_fixture(r'''
public class Fixture : Api {
 public string Run(){
  var timing=new WaveDrawTiming();
  timing.begin(false);
  clock=100000;WaveDrawTiming.mark(timing,waveDrawZigZag);
  clock+=10000;WaveDrawTiming.markLabel(timing,waveLabelPrepare);
  for(int i=0;i<3;i++){
   clock+=1000;ulong start=WaveDrawTiming.markLabel(timing,waveLabelLookup);
   ulong projection=WaveDrawTiming.startConversion(timing);
   clock+=(ulong)(i+1)*500;WaveDrawTiming.finishConversion(timing,projection,false);
   clock+=2000-(ulong)(i+1)*500;WaveDrawTiming.markLabel(timing,waveLabelPoint);
   clock+=3000;WaveDrawTiming.markLabel(timing,waveLabelText);
   clock+=4000;WaveDrawTiming.markLabel(timing,waveLabelParent);
   ulong inverse=WaveDrawTiming.startConversion(timing);
   clock+=4000;WaveDrawTiming.finishConversion(timing,inverse,true);
   clock+=1000;WaveDrawTiming.markLabel(timing,waveLabelVertical);
   clock+=6000;WaveDrawTiming.markLabel(timing,waveLabelRight);
   clock+=7000;WaveDrawTiming.markLabel(timing,waveLabelMeasure);
   clock+=8000;WaveDrawTiming.markLabel(timing,waveLabelRight);
   clock+=9000;WaveDrawTiming.markLabel(timing,waveLabelRegister);
   clock+=1000;WaveDrawTiming.finishFrame(timing,start,i<2,60-i);
  }
  clock+=4000;WaveDrawTiming.mark(timing,waveDrawElliot);
  clock+=900000;WaveDrawTiming.mark(timing,waveDrawHorizontal);
  Check(timing.total()==100000+152000+900000,"independent outer boundaries");
  timing.labelCache.active=true;timing.labelCache.pointHits=7;timing.labelCache.outsideX=2;timing.labelCache.outsideY=3;
  timing.keepPeak();timing.begin(true);
  Check(!timing.labelCache.active && timing.labelCache.pointHits==0,"cache reset");
  WaveDrawTiming.mark(timing,waveDrawZigZag);
  clock+=5000;WaveDrawTiming.markLabel(timing,waveLabelPoint);
  WaveDrawTiming.mark(timing,waveDrawElliot);
  string text=timing.takeLog();
  Check(text.Contains(" LabelOutside(outsideX=2 outsideY=3)"),"outside axes belong to peak");
  Check(text.Contains(" LabelPeak(minutes=60 elapsedUs=45000)"),"slowest frame follows peak");
  Check(text.Contains(" LabelCache(") && text.Contains(" pointHits=7 "),"cache belongs to peak");
  Check(text.Contains("elliotMs=152.0 horizontalMs=900.0"),"outer phase");
  Check(text.Contains("ElliotLabelDetail(prepareMs=10.0 lookupMs=3.0 pointMs=6.0 textMs=9.0 parentMs=12.0 verticalMs=15.0 measureMs=21.0 rightMs=42.0 registerMs=27.0 otherMs=7.0 higherMs=90.0 currentMs=45.0)"),"nested phases");
  Check(text.EndsWith("LabelConversion(projectCalls=3 projectMs=3.0 projectMaxMs=1.5 inverseCalls=3 inverseMs=12.0 inverseMaxMs=4.0)"),"same peak, totals and maximum per call");
  timing.keepPeak();text=timing.takeLog();
  Check(!text.Contains(" LabelCache("),"no label preparation");
  Check(text.EndsWith("LabelConversion(projectCalls=0 projectMs=0.0 projectMaxMs=0.0 inverseCalls=0 inverseMs=0.0 inverseMaxMs=0.0)"),"conversion reset");
  Check(text.Contains("pointMs=5.0 textMs=0.0") && text.Contains("higherMs=0.0 currentMs=0.0"),"reset");
  return "PASS";
 }
}
''')
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_round_lines_reuse_context_and_retry_failed_cleanup(self):
        source = (DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig')
        draw = method(source, 'drawRoundLines').replace('ENUM_TIMEFRAMES', 'int').replace('NULL', 'null')
        clear = method(source, 'clearRoundLines').replace('delete this.roundLinesDraw;', '').replace('NULL', 'null')
        fixture = r'''
public class Fixture {
 const int PERIOD_H1=16385,PERIOD_H4=16388,PERIOD_D1=16408,PERIOD_W1=32769,PERIOD_MN1=49153;
 class Market {public int timeFrame;}
 class Analysis {public Market marketContext;}
 class DrawRoundLines {
  public Market market;public int draws;public bool fail;
  public DrawRoundLines(Market value){market=value;}
  public void setMarketContext(Market value){market=value;}
  public void draw(){draws++;}
  public bool clear(){return !fail;}
 }
 Analysis elliotAll=new Analysis();
 DrawRoundLines roundLinesDraw;
 bool clearRoundLines(){''' + clear + r'''}
 void drawRoundLines(){''' + draw + r'''}
 public string Run(){
  DrawRoundLines first=null;
  foreach(int frame in new[]{1,5,15,PERIOD_H1,PERIOD_H4,PERIOD_D1,PERIOD_W1,PERIOD_MN1}){
   elliotAll.marketContext=new Market{timeFrame=frame};drawRoundLines();
   if(first==null)first=roundLinesDraw;
   if(first!=roundLinesDraw || first.market!=elliotAll.marketContext)throw new System.Exception("reuse");
  }
  first.fail=true;elliotAll.marketContext.timeFrame=16386;drawRoundLines();
  if(first!=roundLinesDraw || first.draws!=8)throw new System.Exception("retain failed cleanup");
  first.fail=false;drawRoundLines();
  if(roundLinesDraw!=null)throw new System.Exception("cleanup retry");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_temporary_cleanup_only_when_needed(self):
        source = (DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig')
        draw = method(source, 'drawAll')
        self.assertLess(draw.index('this.prepareTemporaryObjects(fromOptions.infoVisible);'),
                        draw.index('WaveDrawTiming::mark(fromTiming, waveDrawCleanup);'))
        self.assertNotIn('ObjectsDeleteAll(', draw)
        self.assertIn('this.temporaryCleanupPending = true;', method(source, 'clearWaveObjects'))
        self.assertIn('this.temporaryCleanupPending = true;', source.split('    Draw() {')[1].split('    }')[0])
        prepare = method(source, 'prepareTemporaryObjects').replace('Constant::PREFIX', '"Mstng"')
        fixture = r'''
public class Fixture {
 bool temporaryCleanupPending=true,fail;
 int calls,temporary=6;
 int ObjectsDeleteAll(int chart,string prefix,int window,int type){
  if(chart!=0 || prefix!="Mstng" || window!=0 || type!=-1)throw new System.Exception("scope");
  calls++;
  if(fail)return -1;
  int count=temporary;temporary=0;return count;
 }
 void prepareTemporaryObjects(bool fromTableVisible){''' + prepare + r'''}
 void draw(bool visible){
  prepareTemporaryObjects(visible);
  if(visible)temporary+=10;
 }
 public string Run(){
  for(int i=0;i<600;i++)draw(false);
  if(calls!=1 || temporary!=0)throw new System.Exception("legacy cleanup once");
  draw(true);draw(true);
  if(calls!=3 || temporary!=10)throw new System.Exception("replace table");
  draw(false);draw(false);
  if(calls!=4 || temporary!=0)throw new System.Exception("hide table once");
  draw(true);fail=true;draw(false);
  if(calls!=6 || temporary!=10)throw new System.Exception("failed cleanup");
  fail=false;draw(false);draw(false);
  if(calls!=7 || temporary!=0)throw new System.Exception("retry then stop");
  temporaryCleanupPending=true;draw(false);draw(false);
  if(calls!=8)throw new System.Exception("reinitialize after empty cleanup");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_wave_options_from_chart(self):
        chart = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        draw = (DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig')
        redraw = method(chart, 'redraw')
        self.assertLess(redraw.index('this.displaySettings.buildDrawOptions(options, this.panelDisplay,'),
                        redraw.index('this.draw.drawAll(fromElliotAll, options, timing, source, waves, this.waveSelection.status(waves));'))
        init = method(chart, 'initialize')
        self.assertLess(init.index('this.initializeDisplaySettings('), init.index('this.displaySettings.initializeButtons('))
        settings = (DIRECTORY / 'Chart/ElliotChartDisplaySettings.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('this.infoRightDistance < DrawZigZagElliotInfoLayout::getMinimumRightDistance()', method(settings, 'initialize'))
        self.assertEqual(method(settings, 'initializeButtons').count('this.infoRightDistance'), 5)
        self.assertIn("this.displaySettings.buildDrawOptions(options, this.panelDisplay, "
                      "this.verticalFit.isLabelClampEnabled(), this.entryBackground.isEnabled());",
                      " ".join(redraw.split()))
        build = method(settings, 'buildDrawOptions')
        settings = {
            'infoVisible': 'fromPanel.shouldDrawTable()',
            'clampVertical': 'fromClampVertical',
            'simpleInfo': 'fromPanel.isElliotInfoSimple()',
            'higherTimeFrameCount': 'this.elliotHigherTimeFrameDisplayCount',
            'drawBackground': '!fromEntryBackgroundEnabled',
            'parentInfoVisible': 'this.elliotParentInfoVisible',
            'parentDisplayRange': 'this.elliotParentDisplayRange',
        }
        for field, value in settings.items():
            self.assertIn(f'fromOptions.{field} = {value};', build)
            self.assertIn('fromOptions.' + field, method(draw, 'drawAll') + method(draw, 'renderWaves')
                          + method(draw, 'drawWaveObjects'))

    def test_chart_actions_and_analysis_use_distinct_draw_sources(self):
        chart = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        options = (DRAW / 'Wave/ElliotDrawOptions.mqh').read_text(encoding='utf-8-sig')
        sources = re.search(r'enum WaveDrawSource\s*\{([^}]+)\}', options)[1].split(',')
        self.assertEqual([s.strip() for s in sources], ['waveSourceChart', 'waveSourceAnalysis', 'waveSourceReuse', 'waveSourceRepair'])
        self.assertIn('const WaveDrawSource fromSource = waveSourceChart', chart)
        entry = method(chart, 'drawAll').replace('WaveDrawSource source', 'int source')
        redraw = method(chart, 'redraw')
        fit = redraw[redraw.index('WaveDrawSource source'):redraw.index('ElliotDrawOptions options;')]
        prepare = method(chart, 'prepareWaveDraw').replace('DrawChartActivity::needsWaves()', 'pending')
        prepare = prepare.replace('DrawChartActivity::deferWaveDraw()', 'background')
        prepare = prepare.replace('fromLive == NULL', 'fromLive == 0').replace('fromLive.isAnalysisSucceeded', 'success')
        fit = fit.replace('WaveDrawSource source', 'int source').replace('fromElliotAll, source, reused)', 'fromElliotAll, ref source, ref reused)')
        fit = fit.replace('ElliotAll *waves = this.waveSelection.resolve(fromElliotAll);', 'int waves=fromElliotAll;')
        fit = fit.replace('WaveDrawTiming *timing', 'int timing').replace('WaveDrawTiming::mark', 'mark')
        source = r'''
public class Fixture {
 const int waveSourceChart=1,waveSourceAnalysis=2,waveSourceReuse=3,waveDrawFit=4,waveSourceRepair=5;
 int last,updates,marks,buttons=0,logger=0;bool fitReused,pending,background,success=true;
 Fixture chartTiming,verticalFit;
 Fixture waveSelection {get{return this;}}
 int barTime;
 int getBarTime(){return barTime;}
 int beginWaveDrawTiming(bool analysis){return analysis?1:0;}
 void mark(int timing,int phase){if(timing==1 && phase==waveDrawFit)marks++;}
 void updateAfterAnalysis(int data,int control,int log,bool reused=false){updates++;fitReused=reused;}
 void drawAll(int fromElliotAll,bool fromReused){''' + entry + r'''}
 bool prepareWaveDraw(int fromLive,ref int toSource,ref bool toReused){''' + prepare + r'''}
 void redraw(int fromElliotAll,int fromSource,bool fromAnalysisReused=false){
  last=fromSource;
''' + fit + r'''
  if(timing!=(source==waveSourceChart||source==waveSourceRepair?0:1))throw new System.Exception("timing path");
 }
 public string Run(){
  chartTiming=verticalFit=this;
  redraw(1,waveSourceChart);redraw(1,waveSourceRepair);
  if(updates!=0 || marks!=0)throw new System.Exception("chart must not repeat FIT");
  drawAll(1,false);
  if(last!=waveSourceAnalysis || updates!=1 || marks!=1 || fitReused)throw new System.Exception("analysis");
  drawAll(1,true);
  if(last!=waveSourceReuse || updates!=2 || marks!=2 || !fitReused)throw new System.Exception("reuse");
  barTime=1200;drawAll(1,false);
  if(last!=waveSourceReuse || updates!=3 || fitReused)throw new System.Exception("fixed judgment waves alone cannot skip FIT");
  background=true;drawAll(1,false);
  pending=true;background=false;success=false;drawAll(1,true);
  if(updates!=3)throw new System.Exception("background or failed analysis should wait");
  success=true;drawAll(1,true);
  if(updates!=4 || fitReused)throw new System.Exception("restore needs fresh FIT");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_reused_analysis_skips_only_the_wave_pass_and_keeps_repairs(self):
        owner = (DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig').replace('ENUM_DRAW_CHECK_DETAIL', 'int')
        options = (DRAW / 'Wave/ElliotDrawOptions.mqh').read_text(encoding='utf-8-sig')
        projection = (DRAW / 'Wave/Label/ElliotLabelPositionCache.mqh').read_text(encoding='utf-8-sig')
        view = method(projection, 'matchesDrawnView').replace('datetime ', 'long ').replace(
            'readView(latest, count)', 'readView(ref latest, ref count)')
        draw = re.sub(r'^\s*(?:LogUtil|WaveDrawTiming)::.*;', '', method(owner, 'drawAll'), flags=re.M)
        render = re.sub(r'^\s*WaveDrawTiming::.*;', '', method(owner, 'renderWaves'), flags=re.M)
        render = render.replace('DrawElliot drawElliot(', 'var drawElliot=new DrawElliot(').replace('::', '.')
        render = render.replace('WaveObjectCheckMode ', 'int ').replace(
            'labelsOnly, completion.labelsPending, writeFailed);', 'labelsOnly, out completion.labelsPending, out writeFailed);')
        series = method(projection, 'matchesDrawnSeries').replace(
            'DrawChartViewCache::barTime(_Symbol, _Period, 0)', 'latestTime').replace(
            'DrawChartViewCache::barCount(_Symbol, _Period)', 'bars')
        reuse = csharp_class(DRAW / 'Wave/WaveDrawReuseState.mqh', 'WaveDrawReuseState')
        reuse = reuse.replace('public class WaveDrawReuseState : Api', 'class WaveDrawReuseState')
        reuse = reuse.replace('ENUM_DRAW_CHECK_DETAIL evaluate', 'public int evaluate').replace('::', '.')
        reuse = reuse.replace('DrawWaveObjectCache &', 'Cache ').replace('ElliotWaveLabelCaches &', 'Labels ')
        reuse = reuse.replace('ElliotDrawOptions &', 'ElliotDrawOptions ').replace('WaveDrawSource ', 'int ')
        state = (DRAW / 'Wave/WaveDrawReuseState.mqh').read_text(encoding='utf-8-sig')
        completion = re.search(r'struct WaveDrawCompletion \{[^}]+\}', state)[0]
        completion = re.sub(r'^    bool ', '    public bool ', completion, flags=re.M)
        reuse = completion + '\n' + reuse.replace('WaveDrawCompletion &', 'WaveDrawCompletion ').replace(
            'WaveDrawRecoveryState &', 'Recovery ').replace('ENUM_DRAW_CHECK_DETAIL fromReason', 'int fromReason')
        decision = method(owner, 'resolveWaveRender').replace('::', '.')
        audit = method(owner, 'needsWaveRepair').replace('DrawSyncScope syncScope(syncWave);', '').replace('::', '.')
        source = r'''
using System;
public class Fixture {
 const int waveSourceChart=1,waveSourceAnalysis=2,waveSourceReuse=3,waveSourceRepair=4;
 const int waveCheckNormal=1,waveCheckDeferred=2,waveCheckDone=3;
 const int waveRenderChart=1,waveRenderAnalysis=2,waveRenderView=3,waveRenderRetry=4,waveRenderRepair=5,waveRenderSkipped=6;
 const int waveLabelWait=14,waveRenderLabels=13,waveRenderZigZag=7,waveRetryTable=8,waveRetryPending=9,waveRetryIncomplete=10,waveIncompleteZigZag=11,waveEndpointPending=12;
 const string __FUNCTION__="drawAll";
 struct ElliotDrawOptions {
  public bool infoVisible,clampVertical,simpleInfo,drawBackground,parentInfoVisible;
  public int higherTimeFrameCount,parentDisplayRange;
  public bool matchesWaves(ElliotDrawOptions fromOther){''' + method(options, 'matchesWaves') + r'''}
 }
 class DrawElliot { public DrawElliot(bool simple,int count){} }
 class All {public int marketContext=1;}
 const int waveInputSame=15,waveInputChanged=16,waveInputUs=17,waveInputMaxUs=18,backgroundReuseSkip=19;
 ''' + '\n'.join(re.findall(r'^const .*;', (DRAW / 'Wave/WaveDrawResetPolicy.mqh').read_text(encoding='utf-8-sig'), re.M)) + csharp_class(
            DRAW / 'Wave/WaveDrawResetPolicy.mqh', 'WaveDrawResetPolicy').replace(' : Api', '') + r'''
 WaveDrawResetPolicy waveReset=new WaveDrawResetPolicy();
 static ulong tick=1;
 const int waveFailureReset=20,waveManualReset=21;
 static ulong GetTickCount64(){return tick;}
 void resetWaveDrawing(bool fromAutomatic=false){''' + method(owner,'resetWaveDrawing').replace('::','.') + r'''}
 class DrawChartActivity {public static bool back;public static bool behind(){return back;}}
 class Inputs {
  bool valid;
  public bool matchesAndCapture(All all,int higher){bool old=valid;valid=true;return old;}
  public void invalidate(){valid=false;}
  public bool isDebugOutputEnabled(){return false;}
 }
 Inputs logger=new Inputs(),waveInputs=new Inputs();
 ulong GetMicrosecondCount(){return 0;}
 class DrawWorkload {
  public static bool isActive(){return true;}
  public static void recordStatus(int total,int peak,ulong elapsed){}
  public static int reason,records;
  public static int[] details=new int[22];
  public static void recordCheck(int value){
   if(value<=waveRenderZigZag || value==waveRenderLabels || value==waveLabelWait){records++;reason=value;}
   else details[value]++;
  }
 }
 class DrawChartViewCache {public static long revision;public static long getViewRevision(){return revision;}}
 class DrawObjectCheckSchedule {
  public static int depth;
  public static bool safe=true;
  public static bool canSkipBackgroundAudit(){return safe;}
  public static void beginPair(bool idle=false){depth++;}
  public static void beginWaves(){}
  public static void endPair(){depth--;}
 }
 class Recovery {
  public bool pending;public bool hasWaveCheck(){return pending;}
  public bool isPending(){return pending;}public void prepare(bool cleanup){}
 }
 class Cache {
  public bool missing,failed,deferred,stable=true;public int checks,draws;
  public bool needsRepair(){checks++;return missing;}
  public void begin(){draws++;}
  public All last;
 public void draw(All data,bool defer){
  last=data;
   draws++;deferred=defer;
   if(missing && !defer)throw new Exception("second audit");
   missing=false;applied=!failed;complete=applied && !unresolved;
  }
  public int clears;
  public void clear(bool rebuild){if(!rebuild)throw new Exception("incorrect cleanup");clears++;}
  public bool unresolved,applied,complete;
  public bool hasAppliedLines(){return applied;}
  public bool isDrawComplete(){return complete;}
  public bool matchesDpi(){return stable;}
  public void invalidate(string name){}
  public bool matchesView(int chart,int width,int height){return stable;}
 }
 class Labels {
  public void clear(){} public bool waiting;public bool waitForRange(){return waiting;}
  public long latestBar=100,latestTime=100;public int barCount=40,bars=40,chartWidth=600,chartHeight=400;
  public bool pointsReady=true,readable=true;public Cache points=new Cache();
  bool readView(ref long time,ref int count){time=latestTime;count=bars;return readable;}
  public bool matchesDrawnSeries(){''' + series + r'''}
  public bool matchesDrawnView(){''' + view + r'''}
 }
 ''' + reuse + r'''
 WaveDrawReuseState waveReuse=new WaveDrawReuseState();
 All elliotAll;bool temporaryCleanupPending=true;ElliotDrawOptions options;
 Recovery recovery=new Recovery();Cache zigZagDraw=new Cache(),waveObjectCache=new Cache();
 Labels labelCaches=new Labels();
 int rounds,today,clock,quotes,background,renders,lineDraws,delayed;
 void prepareTemporaryObjects(bool visible){temporaryCleanupPending=visible;}
 void drawRoundLines(){rounds++;}void drawTodayRate(){today++;}void drawTime(){clock++;}
 void drawBidAsk(int context){quotes++;}void drawBgColor(){background++;}
 bool pendingLabels;
 bool drawWaveObjects(DrawElliot draw,ElliotDrawOptions data,int timing,string caller,int mode,bool labelsOnly,out bool pending,out bool writeFailed){
  writeFailed=waveObjectCache.failed;
  pending=pendingLabels;
  if(labelsOnly!=(DrawWorkload.reason==waveRenderLabels))throw new Exception("label pass");
  int expected=DrawWorkload.reason==waveRenderRepair||labelsOnly?waveCheckDone:recovery.pending?waveCheckDeferred:waveCheckNormal;
  if(mode!=expected || (!labelsOnly && zigZagDraw.deferred!=(mode!=waveCheckNormal)))throw new Exception("wrong audit mode");
  if(caller!="drawAll" || DrawObjectCheckSchedule.depth!=(mode==waveCheckDone?0:1))throw new Exception("caller or budget");
  waveObjectCache.missing=false;return !waveObjectCache.failed;
 }
 void renderWaves(ElliotDrawOptions fromOptions,int fromSource,bool fromRetryPending,int fromTiming,string fromMethod){
''' + render + r'''}
 void invalidateWaveObject(string fromName){''' + method(owner, 'invalidateWaveObject') + r'''}
 bool needsWaveRepair(bool fromIdle){''' + audit + r'''}
 int resolveWaveRender(ElliotDrawOptions fromOptions,int fromSource,bool fromRetryPending){''' + decision + r'''}
 Fixture chartInfo {get{return this;}}
 void drawCorrection(string status){}
 bool isWaveDrawComplete(){''' + method(owner, 'isWaveDrawComplete') + r'''}
 void drawAll(All fromElliotAll,ElliotDrawOptions fromOptions,int fromTiming,int fromSource,All fromWaves=null,string fromStatus=""){''' + draw.replace("NULL", "null").replace("WaveDrawSource ", "int ").replace("::", ".") + r''' }
 void Check(int reason,int source=waveSourceReuse){
  int previous=clock;bool pendingLine=!zigZagDraw.isDrawComplete();
  drawAll(new All(),options,0,source);
  if(recovery.pending)delayed++;
  if(reason!=waveRenderSkipped && reason!=waveLabelWait && (reason!=waveRenderLabels || pendingLine))lineDraws++;
  if(reason!=waveRenderSkipped && reason!=waveLabelWait && reason!=waveRenderZigZag)renders++;
  if(reason==waveRenderZigZag && !zigZagDraw.deferred)throw new Exception("duplicate line audit");
  if(DrawWorkload.reason!=reason || DrawWorkload.records!=clock || clock!=previous+1 ||
    renders!=waveObjectCache.draws || lineDraws!=zigZagDraw.draws || DrawObjectCheckSchedule.depth!=0 ||
    quotes!=clock || background!=clock || rounds!=today || rounds+delayed!=clock)
   throw new Exception("call "+clock+" reason "+DrawWorkload.reason+" expected "+reason);
 }
 public string Run(){
  options.drawBackground=true;
  Check(waveRenderAnalysis,waveSourceAnalysis);Check(waveRenderSkipped);Check(waveRenderSkipped);
  if(zigZagDraw.checks!=2 || waveObjectCache.checks!=2)throw new Exception("audits lost");
  DrawChartActivity.back=true;
  Check(waveRenderAnalysis,waveSourceAnalysis);Check(waveRenderSkipped,waveSourceAnalysis);
  if(zigZagDraw.checks!=2 || waveObjectCache.checks!=2 || DrawWorkload.details[backgroundReuseSkip]!=1)
   throw new Exception("unchanged background");
  Check(waveRenderSkipped,waveSourceAnalysis);
  if(zigZagDraw.checks!=2 || waveObjectCache.checks!=2 || DrawWorkload.details[backgroundReuseSkip]!=2)throw new Exception("verified background");
  DrawObjectCheckSchedule.safe=false;
  Check(waveRenderSkipped,waveSourceAnalysis);
  if(zigZagDraw.checks!=3 || waveObjectCache.checks!=3)throw new Exception("pending deletion skipped");
  zigZagDraw.missing=true;Check(waveRenderRepair,waveSourceRepair);
  if(zigZagDraw.checks!=3 || waveObjectCache.checks!=3)throw new Exception("repeated idle audit");
  DrawObjectCheckSchedule.safe=true;
  DrawChartActivity.back=false;Check(waveRenderAnalysis,waveSourceAnalysis);
  Check(waveRenderChart,waveSourceChart);DrawChartViewCache.revision++;Check(waveRenderView);Check(waveRenderSkipped);
  labelCaches.points.stable=false;Check(waveRenderView);labelCaches.points.stable=true;
  labelCaches.readable=false;Check(waveRenderView);labelCaches.readable=true;
  labelCaches.bars++;Check(waveRenderView);labelCaches.bars--;
  labelCaches.latestTime++;Check(waveRenderView);labelCaches.latestTime--;
  waveObjectCache.stable=false;Check(waveRenderView);waveObjectCache.stable=true;
  options.clampVertical=true;Check(waveRenderView);options.parentInfoVisible=true;Check(waveRenderView);
  options.higherTimeFrameCount=3;Check(waveRenderView);options.parentDisplayRange=2;Check(waveRenderView);
  options.simpleInfo=true;Check(waveRenderView);
  options.infoVisible=true;Check(waveRenderRetry);options.infoVisible=false;Check(waveRenderRetry);
  invalidateWaveObject("Wave");Check(waveRenderRetry);Check(waveRenderSkipped);
  zigZagDraw.missing=true;Check(waveRenderRepair);waveObjectCache.missing=true;Check(waveRenderRepair);
  waveObjectCache.failed=true;Check(waveRenderAnalysis,waveSourceAnalysis);
  if(isWaveDrawComplete())throw new Exception("failed wave");
  waveObjectCache.failed=false;Check(waveRenderRetry);
  zigZagDraw.failed=true;Check(waveRenderAnalysis,waveSourceAnalysis);zigZagDraw.failed=false;Check(waveRenderRetry);
  Check(waveRenderSkipped);recovery.pending=true;Check(waveRenderRetry);
  if(DrawWorkload.details[waveRetryTable]!=1 || DrawWorkload.details[waveRetryPending]!=2 ||
     DrawWorkload.details[waveRetryIncomplete]!=3 || DrawWorkload.details[waveIncompleteZigZag]!=1)
   throw new Exception("retry reasons or incomplete draws");
  recovery.pending=false;Check(waveRenderSkipped);zigZagDraw.unresolved=true;
  Check(waveRenderAnalysis,waveSourceAnalysis);
  int checks=waveObjectCache.checks;
  Check(waveRenderZigZag);Check(waveRenderZigZag);
  if(isWaveDrawComplete())throw new Exception("unresolved endpoints");
  if(waveObjectCache.checks!=checks+2 || DrawWorkload.details[waveEndpointPending]!=3)
   throw new Exception("endpoint retries must audit both caches");
  waveObjectCache.missing=true;Check(waveRenderRepair);
  DrawChartViewCache.revision++;Check(waveRenderView);
  Check(waveRenderChart,waveSourceChart);
  zigZagDraw.unresolved=false;Check(waveRenderZigZag);Check(waveRenderSkipped);
  zigZagDraw.unresolved=true;Check(waveRenderAnalysis,waveSourceAnalysis);
  zigZagDraw.failed=true;Check(waveRenderZigZag);
  zigZagDraw.failed=false;zigZagDraw.unresolved=false;Check(waveRenderRetry);Check(waveRenderSkipped);
  pendingLabels=true;labelCaches.pointsReady=false;Check(waveRenderAnalysis,waveSourceAnalysis);
  if(isWaveDrawComplete())throw new Exception("pending label");
  int before=zigZagDraw.checks;checks=waveObjectCache.checks;
  Check(waveRenderLabels);Check(waveRenderLabels);
  if(zigZagDraw.checks!=before+2 || waveObjectCache.checks!=checks+2)throw new Exception("label pass lost audits");
  labelCaches.waiting=true;Check(waveLabelWait);
  waveObjectCache.missing=true;Check(waveRenderRepair);
  labelCaches.waiting=false;
  zigZagDraw.missing=true;Check(waveRenderRepair);
  labelCaches.bars++;Check(waveRenderView);labelCaches.bars--;
  labelCaches.latestTime++;Check(waveRenderView);labelCaches.latestTime--;
  DrawChartViewCache.revision++;Check(waveRenderView);
  options.parentInfoVisible=false;Check(waveRenderView);
  waveObjectCache.stable=false;Check(waveRenderView);waveObjectCache.stable=true;
  Check(waveRenderChart,waveSourceChart);Check(waveRenderLabels);
  waveObjectCache.failed=true;Check(waveRenderLabels);waveObjectCache.failed=false;Check(waveRenderRetry);
  zigZagDraw.unresolved=true;Check(waveRenderAnalysis,waveSourceAnalysis);Check(waveRenderLabels);
  labelCaches.waiting=true;Check(waveRenderZigZag);labelCaches.waiting=false;
  zigZagDraw.unresolved=false;Check(waveRenderLabels);Check(waveRenderLabels);
  pendingLabels=false;labelCaches.pointsReady=true;Check(waveRenderLabels);Check(waveRenderSkipped);
  if(!isWaveDrawComplete())throw new Exception("restored");
  var live=new All();var corrected=new All();
  drawAll(live,options,0,waveSourceChart,corrected,"H4+H1");
  int lines=zigZagDraw.draws,objects=waveObjectCache.draws,initial=clock;
  for(int i=0;i<1000;i++)drawAll(live,options,0,waveSourceReuse,corrected,"H4+H1");
  if(zigZagDraw.last!=corrected || elliotAll!=live || lines!=zigZagDraw.draws || objects!=waveObjectCache.draws ||
     clock!=initial+1000)throw new Exception("corrected waves reused without freezing live info");
  waveObjectCache.failed=true;
  for(int i=0;i<3;i++)drawAll(live,options,0,waveSourceAnalysis);
  if(waveObjectCache.clears!=0)throw new Exception("too early");
  for(int i=0;i<6;i++)drawAll(live,options,0,waveSourceAnalysis);
  if(waveObjectCache.clears!=1 || zigZagDraw.clears!=1)throw new Exception("reset guard");
  tick+=60000;waveObjectCache.failed=false;drawAll(live,options,0,waveSourceAnalysis);
  if(waveObjectCache.clears!=2 || DrawWorkload.details[waveFailureReset]!=2)throw new Exception("reset done");
  resetWaveDrawing();
  waveObjectCache.failed=true;
  for(int i=0;i<4;i++)drawAll(live,options,0,waveSourceAnalysis);
  if(waveObjectCache.clears!=3 || DrawWorkload.details[waveManualReset]!=1)throw new Exception("manual reset preserves cooldown");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_label_retry_preserves_lines_and_rebuilds_unavailable_tail(self):
        owner = (DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig')
        body = method(owner, 'drawWaveObjects').replace('DrawSyncScope syncScope(syncWave);', '')
        body = re.sub(r'^\s*WaveDrawTiming::.*;', '', body, flags=re.M).replace('::', '.')
        body = body.replace('GetPointer(this.waveObjectCache)', 'this.waveObjectCache')
        body = body.replace('DrawHorizontalLine drawHorizontalLine;', 'var drawHorizontalLine=new DrawHorizontalLine();')
        body = body.replace('DrawFiboExpansion drawFiboExpansion;', 'var drawFiboExpansion=new DrawFiboExpansion();')
        source = r'''
using System;
public class Fixture {
 const int waveIncompleteObjects=1,waveIncompleteLabels=2,waveIncompleteHorizontal=4;
 const int waveCheckDeferred=2,waveHistoryDeferred=8,waveCheckDone=3;
 int waveLabelCount,elliotAll=1;
 class Recovery {public bool pending;public void deferHistory(){pending=true;}}
 Recovery recovery=new Recovery();
 static int count,reuses,applied,lines,fe,passes;
 static bool resolved=true,complete,missing,failed;
 static class DrawWorkload {public static int flags;public static void recordCheck(int v){flags|=v;}}
 static class DrawObjectCheckSchedule {public static void beginWaves(){}}
 class Options {public bool infoVisible=false,clampVertical=true,parentInfoVisible=true;public int parentDisplayRange=1;}
 class Cache {
  public int requestCount(){return count;}
  public bool reuseLines(int first){
   if(first!=passes-1)throw new Exception("tail starts at previous label count");
   reuses++;return !missing;
  }
  public bool apply(int check){applied++;return !failed;}
  public void invalidateFrames(){}
  public void error(string method,string text){}
 }
 class DrawElliot {
  public void draw(int data,bool info,bool clamp,Cache cache,bool parent,int range,int timing){count=++passes;}
  public bool limited;
  public void limitHistory(){limited=true;}
  public bool hasDeferredHistory(){return limited;}
  public bool areLabelsComplete(){return complete;}
 }
 class DrawHorizontalLine {
  public void draw(int data,Cache cache){lines++;}
  public bool hasResolvedEndpoints(){return resolved;}
 }
 class DrawFiboExpansion {public void draw(int data,Cache cache){fe++;}}
 Cache waveObjectCache=new Cache(),labelCaches=new Cache(),logger=new Cache();
 Options fromOptions=new Options();
 DrawElliot fromDrawElliot=new DrawElliot();
 int fromTiming=0,fromCheck=0;
 string fromMethod="draw";
 void prepareWaveLabels(DrawElliot draw,int timing){}
 bool toWriteFailed;
 bool draw(bool fromLabelsOnly,out bool toLabelsPending){''' + body + r'''}
 public string Run(){
  bool pending;
  if(!draw(false,out pending)||!pending||lines!=1||fe!=1||reuses!=0)throw new Exception("first draw");
  for(int i=0;i<8;i++){
   if(!draw(true,out pending)||!pending)throw new Exception("repeat");
  }
  if(lines!=1||fe!=1||reuses!=8||applied!=9||passes!=9)throw new Exception("only labels repeated");
  complete=true;
  if(!draw(true,out pending)||pending||lines!=1||fe!=1)throw new Exception("recovered");
  missing=true;
  if(!draw(true,out pending)||lines!=2||fe!=2)throw new Exception("tail fallback");
  resolved=false;
  if(draw(true,out pending)||toWriteFailed)throw new Exception("missing horizontal endpoint");
  resolved=true;failed=true;
  if(draw(false,out pending)||!toWriteFailed||DrawWorkload.flags!=7)throw new Exception("write failure");
 failed=false;fromCheck=waveCheckDeferred;
 int before=applied,oldCount=waveLabelCount;
 if(draw(false,out pending)||toWriteFailed||!pending||!recovery.pending||applied!=before||waveLabelCount!=oldCount||DrawWorkload.flags!=15)
  throw new Exception("incomplete requests must not replace the existing wave set");
  return "OK";
 }
}'''
        self.assertIn('OK', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_delayed_draw_recovery_and_supersession(self):
        owner = (DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig')
        state = csharp_class(DRAW / 'Wave/WaveDrawRecoveryState.mqh', 'WaveDrawRecoveryState')
        state = state.replace(' : Api', '').replace('WaveRecoveryPhase phase', 'int phase')
        state = state.replace('public class WaveDrawRecoveryState {', 'public class WaveDrawRecoveryState { const int waveReady=0,waveCheckPending=1,waveRatePending=2,waveHistoryPending=3;')
        resume = method(owner, 'resumeDrawing').replace('DrawWorkload::', 'DrawWorkload.').replace('NULL', 'null').replace('DrawSyncScope syncScope(syncWave);', '')
        resume = re.sub(r'DrawObjectCheckSchedule::\w+\((?:fromIdle)?\);', '', resume)
        source = r'''
using System;
public class Fixture {
 class ElliotAll { public bool isAnalysisSucceeded=true; }
 const int statusWaveUs=1,statusWaveMaxUs=2,statusRoundUs=3,statusRoundMaxUs=4,statusTodayUs=5,statusTodayMaxUs=6;
 ulong GetMicrosecondCount(){return 1;}
 static class DrawWorkload { public static void recordStatus(int part,int peak,ulong elapsed){} }
 const int waveSourceChart=1,waveSourceRepair=4;
 int toSource;
 bool notices;
 bool needsWaveRepair(bool fromIdle=false){''' + re.sub(r'DrawObjectCheckSchedule::\w+\((?:fromIdle)?\);', '', method(owner, 'needsWaveRepair').replace('DrawSyncScope syncScope(syncWave);', '')) + r'''}
 class Reuse { public int invalidations; public void invalidate(){invalidations++;} }
 Reuse waveReuse=new Reuse();
 class Cache { public int checks; public bool missing; public bool needsRepair(){checks++;return missing;} }
 Cache waveObjectCache=new Cache(),zigZagDraw=new Cache();
 bool temporaryCleanupPending;
 ''' + state + r'''
 WaveDrawRecoveryState recovery=new WaveDrawRecoveryState();
 ElliotAll elliotAll;int lines,prices;
 void drawRoundLines(){lines++;}void drawTodayRate(){prices++;}
 void prepareRecovery(){recovery.prepare(temporaryCleanupPending);}
 bool resumeDrawing(ElliotAll fromElliotAll){''' + resume.replace('DrawObjectCheckSchedule::hasPendingDeletion()', 'notices') + r'''}
 public string Run(){
  var data=new ElliotAll();notices=true;waveObjectCache.missing=true;
  if(!resumeDrawing(data)||toSource!=waveSourceRepair)throw new Exception("idle repair");
  notices=false;waveObjectCache.missing=false;waveObjectCache.checks=zigZagDraw.checks=0;
  recovery.setDelayed(true);temporaryCleanupPending=true;prepareRecovery();
  if(recovery.isPending())throw new Exception("first drawing");
  temporaryCleanupPending=false;prepareRecovery();
  if(resumeDrawing(null)||resumeDrawing(data)||lines!=0||waveObjectCache.checks!=1||zigZagDraw.checks!=1)throw new Exception("audit");
  if(resumeDrawing(data)||resumeDrawing(data)||lines!=1||prices!=1||elliotAll!=data)throw new Exception("flush once");
  prepareRecovery();prepareRecovery();resumeDrawing(data);
  if(recovery.isPending()||waveObjectCache.checks!=1)throw new Exception("consecutive delays");
  prepareRecovery();zigZagDraw.missing=true;
  if(!resumeDrawing(data)||toSource!=waveSourceRepair||waveObjectCache.checks!=2||waveReuse.invalidations!=1)throw new Exception("line missing and waves still audited");
  zigZagDraw.missing=false;prepareRecovery();
  prepareRecovery();waveObjectCache.missing=true;
  if(!resumeDrawing(data)||waveReuse.invalidations!=2)throw new Exception("missing object requests full redraw");
  recovery.setDelayed(false);prepareRecovery();resumeDrawing(data);
  if(lines!=1||prices!=1||recovery.hasWaveCheck())throw new Exception("new draw cancels pending");
 recovery.deferHistory();
 if(resumeDrawing(null)||!resumeDrawing(data)||toSource!=waveSourceChart||!recovery.hasDeferredHistory())throw new Exception("retry labels first");
 recovery.setDelayed(true);prepareRecovery();
 if(recovery.isPending()||resumeDrawing(data))throw new Exception("next redraw is unbounded and supersedes history");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_background_input_reuse_requires_matching_draw_data(self):
        label = (DRAW / 'Wave/Label/ElliotWaveLabelTextCache.mqh').read_text(encoding='utf-8-sig')
        cache = (DRAW / 'Wave/WaveDrawInputCache.mqh').read_text(encoding='utf-8-sig')
        body = label[label.index('struct ElliotWaveLabelText {'):].split('};', 1)[0] + '}\n'
        body += cache[cache.index('struct WaveDrawInputPoint'):cache.index('#endif')]
        body = body.replace('string text;', '').replace('public:', '').replace('private:', '').replace('};', '}')
        body = body.replace(') const {', ') {').replace('const ', '').replace('::', '.').replace('NULL', 'null')
        body = body.replace('datetime ', 'long ').replace('ENUM_TIMEFRAMES ', 'int ')
        body = re.sub(r'(Wave|ElliotAll|Elliot|ZigZagPoint) \*', r'\1 ', body)
        body = re.sub(r'^    (?=(?:int|long|double|bool|void|string|ElliotWaveLabelText) )',
                      '    public ', body, flags=re.M)
        body = body.replace('CArrayObj &', 'CArrayObj ').replace('int &toPosition, bool &toSame',
                            'ref int toPosition,ref bool toSame').replace(', previous, position, same)',
                            ', previous, ref position, ref same)')
        body = body.replace('WaveDrawInputPoint points[];', 'WaveDrawInputPoint[] points=new WaveDrawInputPoint[0];')
        body = body.replace('ArraySize(this.points)', 'this.points.Length').replace('ArrayResize(this.points,', 'Resize(ref this.points,')
        body = body.replace('= frame.waveList.At(j);', '= (Wave)frame.waveList.At(j);')
        body = body.replace('= fromPoints.At(i);', '= (ZigZagPoint)fromPoints.At(i);')
        source = r"""
using System;
public class Fixture {
 const int _Period=1,PERIOD_MN1=8,elliotLabelTextCapacity=512;
 const int waveInputCold=1,waveInputBar=2,waveInputPrice=3,waveInputSize=4,waveInputPoint=5,waveInputInvalid=6;
 const int waveInputContext=7,waveInputFrame=8,waveInputEmpty=9,waveInputCapacity=10,waveInputAllocation=11;
 const int waveInputNullPoint=12,waveInputSparseIndex=13,waveInputNoOriginal=14;
 static class DrawWorkload {
  public static int last,calls;
  public static void recordCheck(int reason){last=reason;calls++;}
 }
 const string _Symbol="USDJPY";
 class Market {public int timeFrame=1,digits=3;public string symbolName=_Symbol,timeFrameLabel="M1";}
 class CArrayObj:System.Collections.Generic.List<object> {
  public int Total(){return Count;} public object At(int i){return this[i];}
 }
 class Wave {
  public Market marketContext=new Market();public int index=0;public bool isConfirmed=false;
  public string trendLabel="B";public CArrayObj zigZagPointList=new CArrayObj(),orgZigZagPointList=new CArrayObj();
 }
 class ZigZagPoint {
  public Market marketContext=new Market();public Wave parentWave=new Wave();
  public long barTime=1;public bool isPeak=true,isCorrect=false,isAddedPoint=false;
  public int elliotIndex=1,subElliotIndex=0,orgElliotIndex=1;
  public string elliotLabel="1",subElliotLabel=null,orgElliotLabel="1";
  public double rate=1,pipsDiff=2,fibonacciPercent=3,fibonacciExpansionPercent=4;
 }
 class Price {public double high=3,low=1;}
 class Elliot {
  public Market marketContext=new Market();public long currentOhlcBarTime=1;
  public Price currentOhlcInfo=new Price();public CArrayObj waveList=new CArrayObj();
 }
 class ElliotAll {
  public Market marketContext=new Market();public Elliot elliotCurrent=new Elliot(),higher=new Elliot();
  public Elliot getElliot(int tf,int i){return i==0?elliotCurrent:higher;}
 }
 class ElliotWaveFrameLayout {public static int resolveHigherCount(ElliotAll all,int count){return count;}}
 static int Resize(ref WaveDrawInputPoint[] arr,int count,int reserve){Array.Resize(ref arr,count);return count;}
""" + body + r"""
 public static string Run(){
  var c=new WaveDrawInputCache();var a=new ElliotAll();var w=new Wave();var h=new Wave();
  a.elliotCurrent.waveList.Add(w);a.higher.waveList.Add(h);a.higher.marketContext.timeFrame=h.marketContext.timeFrame=2;
  var p=new ZigZagPoint();var original=new ZigZagPoint();
  w.zigZagPointList.Add(p);h.zigZagPointList.Add(new ZigZagPoint());h.orgZigZagPointList.Add(original);
  Action changed=delegate{if(c.matchesAndCapture(a,1)||!c.matchesAndCapture(a,1))throw new Exception("stale reuse");};
  changed();if(DrawWorkload.last!=waveInputCold || DrawWorkload.calls!=1)throw new Exception("cold");
  w.isConfirmed=true;changed();p.isCorrect=true;changed();p.parentWave.trendLabel="S";changed();
  if(DrawWorkload.last!=waveInputPoint || DrawWorkload.calls!=4)throw new Exception("point");
  p.subElliotLabel="i";changed();original.rate++;changed();a.elliotCurrent.currentOhlcBarTime++;changed();
  if(DrawWorkload.last!=waveInputBar)throw new Exception("bar");
  a.elliotCurrent.currentOhlcInfo.high++;changed();
  if(DrawWorkload.last!=waveInputPrice)throw new Exception("price");
  c.invalidate();changed();w.zigZagPointList.Add(p);changed();
  if(DrawWorkload.last!=waveInputSize)throw new Exception("size");
  while(w.zigZagPointList.Count<511)w.zigZagPointList.Add(p);
  changed();h.index=3;changed();
  h.orgZigZagPointList.Clear();changed();h.orgZigZagPointList.Add(original);changed();
  while(w.zigZagPointList.Count<1022)w.zigZagPointList.Add(p);
  changed();w.zigZagPointList.Add(p);
  if(c.matchesAndCapture(a,1)||c.matchesAndCapture(a,1))throw new Exception("capacity");
  if(DrawWorkload.last!=waveInputInvalid)throw new Exception("invalid");
  w.zigZagPointList.RemoveAt(1022);changed();
  w.zigZagPointList.Clear();if(c.matchesAndCapture(a,1))throw new Exception("missing regular points");
  w.zigZagPointList.Add(null);if(c.matchesAndCapture(a,1))throw new Exception("missing point");
  w.zigZagPointList.Add(p);w.zigZagPointList.RemoveAt(0);changed();return "PASS";
 }
}"""
        self.assertIn('PASS', run_csharp(source, '[Fixture]::Run()'))

    def test_production_phase_boundaries_and_flush(self):
        controller = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        owner = (DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig')
        draw = method(owner, 'drawAll')
        render = method(owner, 'renderWaves')
        waves = method(owner, 'drawWaveObjects')
        self.assertLess(render.index('this.waveObjectCache.begin()'), render.index('this.drawWaveObjects('))
        self.assertEqual(waves.count('this.waveObjectCache.apply(fromCheck)'), 1)
        self.assertEqual(waves.count('this.labelCaches.invalidateFrames()'), 2)
        deferred = waves[waves.index('if (fromDrawElliot.hasDeferredHistory())'):waves.index('int labelCount =')]
        self.assertIn('this.labelCaches.invalidateFrames()', deferred)
        self.assertIn('this.recovery.deferHistory()', deferred)
        self.assertIn('return false;', deferred)
        order = [waves.rindex(step) for step in (
            'this.prepareWaveLabels(fromDrawElliot, fromTiming);', 'fromDrawElliot.draw(',
            'drawHorizontalLine.draw(', 'drawFiboExpansion.draw(', 'this.waveObjectCache.apply(', 'if (!applied)',
            'this.labelCaches.invalidateFrames()', 'this.logger.error(fromMethod,')]
        self.assertEqual(order, sorted(order))
        self.assertLess(render.index('this.drawWaveObjects('), render.index('DrawObjectCheckSchedule::endPair()'))
        draw = draw.replace('this.renderWaves(', render.replace('this.drawWaveObjects(', waves))
        caches = (DRAW / 'Wave/Label/ElliotWaveLabelCaches.mqh').read_text(encoding='utf-8-sig')
        prepare = method(owner, 'prepareWaveLabels').replace('this.labelCaches.prepare(fromDrawElliot, fromTiming);', method(caches, 'prepare'))
        order = [prepare.index(step) for step in (
            'this.labelPositions.begin(fromTiming)', 'setLabelPositions(', 'this.labelFrames.begin(',
            'setLabelFrames(', 'this.labelTexts.begin()', 'setLabelTexts(', 'setReservedRightWidth(')]
        self.assertEqual(order, sorted(order))
        self.assertIn('DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance) + 12', prepare)
        self.assertIn('this.redraw(fromElliotAll, source, fromReused)', method(controller, 'drawAll'))
        redraw = method(controller, 'redraw')
        self.assertLess(redraw.index('this.chartTiming.beginWaveDrawTiming(afterAnalysis)'), redraw.index('if (afterAnalysis)'))
        self.assertLess(redraw.index('waveDrawView'), redraw.index('this.chartTiming.completeWaveDrawTiming(timing)'))
        self.assertIn('this.chartTiming.flushSlowOperationDiagnostics(this.logger, __FUNCTION__)', method(controller, 'flushSlowOperationDiagnostics'))
        timing = (DIRECTORY / 'Timing/ElliotChartTiming.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('this.waveDrawTiming.takeLog()', method(timing, 'flushSlowOperationDiagnostics'))
        phases = re.findall(r'WaveDrawTiming::mark\(\w+, waveDraw(\w+)\)', redraw.replace('this.draw.drawAll(', draw))
        self.assertEqual(phases, ['Fit', 'Cleanup', 'Round', 'ZigZag', 'Elliot', 'Horizontal', 'Fe',
                                  'Apply', 'Today', 'Clock', 'BidAsk', 'Background', 'View'])


if __name__ == '__main__':
    unittest.main()
