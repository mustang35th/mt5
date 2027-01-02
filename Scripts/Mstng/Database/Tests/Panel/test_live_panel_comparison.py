"""Exercise paired live correction snapshots and panel mode isolation."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common import test_elliot_panel as panel
from Panel.test_currency_strength_rank_display import panel_text_fixture
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

BASE = ROOT / 'Include/Mstng'


def correction_validator_fixture():
    source = (BASE / 'Indicator/ZigZagElliot/Correction/ElliotCorrectionValidator.mqh').read_text(encoding='utf-8-sig')
    methods = ''
    for name, args in (
        ('isReady', 'ElliotAll fromAnalysis'),
        ('matchesBar', 'ElliotAll fromAnalysis,ElliotPanelComparisonData fromData'),
        ('matchesEvaluation', 'ElliotAll fromOriginal,ElliotAll fromCorrected,ElliotPanelComparisonData fromData'),
    ):
        methods += 'public static bool ' + name + '(' + args + '){' + panel.syntax(method(source, name)) + '}'
    check = (BASE / 'Indicator/ZigZagElliot/Analysis/ZigZagElliotAnalysisCheck.mqh').read_text(encoding='utf-8-sig')
    return ('public static class ZigZagElliotAnalysisCheck { public static bool hasCurrent(ElliotAll fromAnalysis){'
            + panel.syntax(method(check, 'hasCurrent')) + '}}'
            + 'public static class ElliotCorrectionValidator {' + methods + '}')


class LivePanelComparisonTests(unittest.TestCase):
    def test_live_panel_reuses_ranks_captured_for_analysis(self):
        directory = BASE / 'Indicator/ZigZagElliot'
        source = (directory / 'Analysis/ElliotAnalysisExecutor.mqh').read_text(encoding='utf-8-sig')
        analysis = (directory / 'Analysis/ElliotAnalysisController.mqh').read_text(encoding='utf-8-sig')
        self.assertEqual(source.count('this.currencyStrengthController.getExecutionInfo()'), 1)
        self.assertIn('this.currencyStrengthController.getExecutionInfo()', method(source, 'executeAnalysis'))
        analyze = method(analysis, 'analyze')
        self.assertLess(analyze.index('this.applyExecutionInfo('), analyze.index('analysis.analyze()'))
        inputs = (BASE / 'Indicator/ZigZagElliot/Analysis/ZigZagElliotAnalysisInputs.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('ZigZagElliotAnalysisInputs::applyExecutionInfo(', method(analysis, 'applyExecutionInfo'))
        self.assertIn('fromAnalysis.setCurrencyStrengthExecutionInfo(', method(inputs, 'applyExecutionInfo'))
        draw = (directory / 'Chart/ElliotAnalysisDrawController.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('ElliotAnalysisDrawController::restorePanels(', method(source, 'completeAnalysisDraw'))
        self.assertIn('updateElliotPanelLive(', method(draw, 'restorePanels'))
        redraw = method(draw, 'updateElliotPanelLive')
        self.assertIn('fromAnalysis.getElliotAll()', redraw)
        self.assertIn('ZigZagElliotLivePanelController::update', redraw)
        controller = (directory / 'Panel/ZigZagElliotLivePanelController.mqh').read_text(encoding='utf-8-sig')
        live = method(controller, 'update')
        self.assertLess(live.index('fromAnalysis == NULL'), live.index('fromAnalysis.currencyStrengthExecutionInfo'))
        self.assertIn('build(fromAnalysis, fromAnalysis.currencyStrengthExecutionInfo,', live)
        self.assertIn('copyPanelComparison(fromAnalysis, comparison)', live)

    def test_apply_and_clear_live_comparison_order(self):
        controller = (BASE / 'Indicator/ZigZagElliot/Panel/ZigZagElliotLivePanelController.mqh').read_text(encoding='utf-8-sig')
        program = r'''
using System;
class ElliotPanelData {}
class ElliotPanelComparisonData { public string reason; }
class Analysis { public object currencyStrengthExecutionInfo=new object(); }
class ZigZagElliotLivePanelBuilder {
 public static bool build(Analysis analysis,object ranks,bool ready,int frame,int rate,ElliotPanelData data){
  return ready && ranks==analysis.currencyStrengthExecutionInfo && frame==5 && rate==150;
 }
}
public class Fixture {
 static string events;
 class Alerts {
  public void copyPanelComparison(Analysis analysis,ElliotPanelComparisonData data){events+="copy ";data.reason="pair";}
  public void clearPanelComparison(){events+="clear ";}
 }
 class Panel {
  public void updateLiveComparison(ElliotPanelComparisonData data){events+=(data.reason??"empty")+" ";}
  public void updateLive(ElliotPanelData data){events+="live ";}
  public void draw(){events+="draw ";}
 }
 static void update(Panel fromPanel,Alerts fromAlerts,Analysis fromAnalysis,bool fromConfig,int fromTimeFrame,int fromConversion){
''' + panel.syntax(method(controller, 'update')) + r'''
 }
 static void invalidateComparison(Panel fromPanel,Alerts fromAlerts){
''' + panel.syntax(method(controller, 'invalidateComparison')) + r'''
 }
 public static string Run(){
  var view=new Panel();var alerts=new Alerts();var analysis=new Analysis();
  update(view,alerts,null,true,5,150);update(view,alerts,analysis,false,5,150);
  update(view,alerts,analysis,true,5,150);update(view,null,analysis,true,5,150);
  if(events!="copy pair live empty live ")throw new Exception(events);
  events="";invalidateComparison(null,alerts);invalidateComparison(view,alerts);
  return events;
 }
}
'''
        self.assertEqual('clear clear 通常の波動分析が完了していないため、比較表示を解除しました。 draw',
                         run_csharp(program, '[Fixture]::Run()').strip())

    def test_pair_switch_latest_refresh_saved_mode_and_expiry(self):
        source = panel.ElliotPanelViewTests().panel_source() + panel.PANEL_SETUP + r'''
 public static string Run(){
  Width=1400;Height=1200;var view=new DrawElliotPanel(0,"Panel-");ActivePanel=view;
  view.enableWidthSwitch("correctionTest");
  var latest=Data("USDJPY");latest.headerTime="latest 120";view.updateLive(latest);
  var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",timeFrame=5,barTime=60,reason="H1 SELL → BUY 補正"};
  pair.original=Data("USDJPY");pair.original.headerTime="pair 100 original";
  pair.corrected=Data("USDJPY");pair.corrected.headerTime="pair 100 corrected";
  pair.original.h1RangeRemainingText="あと30.0p";pair.corrected.h1RangeRemainingText="超過10.0p";
  pair.original.frames[4].row.mainWave="1";pair.corrected.frames[4].row.mainWave="5";
  pair.correctionTimeFrame=PERIOD_H1;pair.original.frames[4].row.isBuy=0;
  pair.corrected.frames[4].movementTooltip="movement detail";
  view.updateLiveComparison(pair);view.updateLive(latest);
  Check(Text("Panel-Time")=="pair 100 corrected"&&!view.isOriginalWaveSelected(),"corrected is automatic");
  Check(Text("Panel-ComparisonCorrected")=="[補正後]","automatic correction marked");
  view.onObjectClick("Panel-Row5-TimeFrame");
  long accent=Number("Panel-Row16385-Background",OBJPROP_BGCOLOR);
  Check(accent==77+57*256+22*65536 && Number("Panel-Row16385-TimeFrame",OBJPROP_COLOR)==clrOrange,"automatic corrected row");
  Check(Number("Panel-Row16385-BuySell",OBJPROP_COLOR)==Number("Panel-Row15-BuySell",OBJPROP_COLOR),"buy sell unaffected");
  string tip=Objects["Panel-Row16385-TimeFrame"].texts[OBJPROP_TOOLTIP];
  Check(tip.StartsWith("H1【1足補正】\n補正対象　H1\n補正前　　SELL\n補正後　　BUY\n基準方向　BUY"),"per-frame directions");
  Check(tip.Contains("movement detail") && tip.Contains(pair.reason),"movement and reason kept");
  Check(!Objects["Panel-Row15-TimeFrame"].texts[OBJPROP_TOOLTIP].Contains("補正対象"),"other frame unchanged");
  view.onObjectClick("Panel-Row16385-TimeFrame");
  Check(Number("Panel-Row16385-Background",OBJPROP_BGCOLOR)==99+73*256+29*65536 && Number("Panel-Row16385-TimeFrame",OBJPROP_COLOR)==clrWhite,"selected correction");
  view.onObjectClick("Panel-Width");
  Check(Number("Panel-Row16385-TimeFrame",OBJPROP_COLOR)==clrWhite && Objects["Panel-Row16385-TimeFrame"].texts[OBJPROP_TOOLTIP]==tip,"both widths");
  view.onObjectClick("Panel-Width");
  Check(Objects["Panel-ComparisonOriginal"].texts[OBJPROP_TOOLTIP].Contains("補正前の波動をパネルとチャート"),"original explains its action");
  Check(Objects["Panel-ComparisonLatest"].texts[OBJPROP_TOOLTIP].Contains("すでに最新"),"disabled latest explains current state");
  Check(Objects["Panel-ComparisonCorrected"].texts[OBJPROP_TOOLTIP].Contains("SELL → BUY"),"correction provenance");
  ResetCounts();view.onObjectClick("Panel-ComparisonLatest");
  Check(DrawPasses==0 && !view.isAutoReturnTarget(),"latest already automatic");
  view.onObjectClick("Panel-ComparisonCorrected");
  Check(DrawPasses==1 && view.isAutoReturnTarget() && Text("Panel-Time")=="pair 100 corrected","automatic to manual corrected");
  view.onObjectClick("Panel-ComparisonCorrected");
  Check(DrawPasses==1,"same manual correction skips drawing");
  Check(Text("Panel-StatisticsRemaining3")=="超過10.0p","threshold uses same corrected snapshot");
  Check(Objects["Panel-ComparisonLatest"].texts[OBJPROP_TOOLTIP].Contains("比較表示を終了"),"enabled latest explains its action");
  latest.headerTime="latest 140";view.updateLive(latest);pair.corrected.headerTime="mutated outside";
  Check(Text("Panel-Time")=="pair 100 corrected","live refresh and caller mutation cannot alter comparison");
  view.onObjectClick("Panel-ComparisonOriginal");Check(Text("Panel-Time")=="pair 100 original" && view.isOriginalWaveSelected(),"original is paired time, not latest 140");
  Check(Text("Panel-StatisticsRemaining3")=="あと30.0p","original threshold restored");
  Check(Number("Panel-Row16385-Background",OBJPROP_BGCOLOR)==67+70*256+76*65536 && Number("Panel-Row16385-TimeFrame",OBJPROP_COLOR)==clrOrange,"selected original gray");
  view.onObjectClick("Panel-ComparisonLatest");Check(Text("Panel-Time")=="pair 100 corrected"&&!view.isOriginalWaveSelected(),"latest button restores auto");
  Check(Number("Panel-Row16385-TimeFrame",OBJPROP_COLOR)==clrWhite,"latest restores applied accent");
  view.onObjectClick("Panel-ComparisonCorrected");var saved=Data("USDJPY",true);saved.headerTime="saved";view.showSaved(saved);
  Check(!Objects.ContainsKey("Panel-ComparisonCorrected")&&Objects.ContainsKey("Panel-Live"),"saved navigation does not mix with comparison");
  Check(!Objects["Panel-Row16385-TimeFrame"].texts[OBJPROP_TOOLTIP].Contains("補正対象"),"no live highlight in saved mode");
  latest.headerTime="latest 160";view.updateLive(latest);Check(Text("Panel-Time")=="saved","live refresh preserves saved selection");
  view.onObjectClick("Panel-Live");Check(Text("Panel-Time")=="pair 100 corrected","return current restores auto");
  view.onObjectClick("Panel-ComparisonCorrected");pair.clear();pair.reason="補正対象外";
  view.updateLiveComparison(pair);view.updateLive(latest);view.onObjectClick("Panel-ComparisonCorrected");
  Check(Text("Panel-Time")=="latest 160"&&Objects["Panel-ComparisonCorrected"].texts[OBJPROP_TOOLTIP].Contains("対象外"),"unavailable expires old pair and disables switching");
  Check(Objects["Panel-ComparisonOriginal"].texts[OBJPROP_TOOLTIP].Contains("現在使えません"),"disabled original explains unavailable state");
  Check(Objects["Panel-ComparisonCorrected"].texts[OBJPROP_TOOLTIP].Contains("情報が揃った判定"),"disabled correction explains availability");
  Check(!Objects["Panel-Row16385-TimeFrame"].texts[OBJPROP_TOOLTIP].Contains("補正対象"),"cleared comparison clears tooltip");
  pair.available=true;pair.original=Data("USDJPY");pair.corrected=Data("USDJPY");pair.corrected.headerTime="pair recovered";
  view.updateLiveComparison(pair);view.updateLive(latest);view.onObjectClick("Panel-ComparisonCorrected");
  Check(Text("Panel-Time")=="pair recovered","recovery uses new pair");
  view.onObjectClick("Panel-ComparisonOriginal");pair.barTime=120;pair.corrected.headerTime="next corrected";
  view.updateLiveComparison(pair);view.updateLive(latest);
  Check(!view.isOriginalWaveSelected()&&Text("Panel-Time")=="next corrected","new bar resets manual mode");
  Width=700;view.draw();Check(Objects.ContainsKey("Panel-ComparisonCorrected"),"narrow layout retains comparison controls");
  view.showSaved(saved);Check(!Objects.ContainsKey("Panel-ComparisonCorrected"),"narrow saved layout never shows live comparison");
  view.clear();Check(!Objects.Keys.Any(x=>x.StartsWith("Panel-")),"owned controls removed");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', panel.run_panel_csharp(source, '[PanelFixture]::Run()'))

    def test_builder_copies_only_same_evaluation_and_reader_rejects_other_bar(self):
        builder = (BASE / 'Indicator/ZigZagElliot/Correction/ZigZagElliotLiveComparisonBuilder.mqh').read_text(encoding='utf-8-sig')
        live = (BASE / 'Indicator/ZigZagElliot/Panel/ZigZagElliotLivePanelBuilder.mqh').read_text(encoding='utf-8-sig')
        pair = (BASE / 'Draw/Panel/ElliotPanelPairBuilder.mqh').read_text(encoding='utf-8-sig')
        body = panel.syntax(method(builder, 'build'))
        body = re.sub(r'\b(ElliotAll|Elliot)\s*\*', r'\1 ', body)
        helpers = ''
        for name, signature in (
            ('prepareComparison', 'bool prepareComparison(ElliotAll fromOriginal,Judgment fromJudgment,ElliotPanelComparisonData fromData)'),
            ('completeComparison', 'void completeComparison(ElliotAll fromOriginal,ElliotAll fromCorrected,int fromCorrectionTimeFrame,ElliotPanelComparisonData fromData)'),
            ('canCompare', 'bool canCompare(ElliotAll fromOriginal,ElliotAll fromCorrected,int fromCorrectionTimeFrame,string fromRejectReason,ElliotPanelComparisonData fromData)'),
            ('applyLabels', 'void applyLabels(Elliot fromOriginalFrame,Elliot fromCorrectedFrame,int fromSecond,ElliotPanelComparisonData fromData)'),
        ):
            helper = re.sub(r'\bElliot\s*\*', 'Elliot ', panel.syntax(method(builder, name)))
            helpers += 'static ' + signature + '{' + helper + '}\n'
        controller = (BASE / 'Indicator/ZigZagElliot/Alert/Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        state = (BASE / 'Indicator/ZigZagElliot/Correction/ZigZagElliotLiveComparisonState.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('this.comparisonState.copyPanelComparison(fromCurrent, fromData)', method(controller, 'copyPanelComparison'))
        read = panel.syntax(method(state, 'copyPanelComparison')).replace('fromData = this.panelComparison;', 'fromData = Clone(this.panelComparison);')
        selection = (BASE / 'Indicator/ZigZagElliot/Chart/ElliotChartWaveSelection.mqh').read_text(encoding='utf-8-sig')
        selection = selection[selection.index('class ElliotChartWaveSelection'):selection.index('};')+1]
        selection = selection.replace('public:', '').replace('private:', '').replace('ElliotAll *', 'ElliotAll ')
        selection = re.sub(r'^    (\w+ (?:\w+)\()', r'    public \1', selection, flags=re.M)
        selection = selection.replace('    ElliotChartWaveSelection()', '    public ElliotChartWaveSelection()')
        selection = selection.replace('const ', '').replace(') const', ')').replace('datetime ', 'long ').replace('NULL', 'null')
        access = method(controller.replace('ElliotAll *getChartCorrection', 'int getChartCorrection'), 'getChartCorrection')
        access = panel.syntax(access).replace('ElliotAll *', 'ElliotAll ').replace('Elliot *', 'Elliot ')

        source = ('using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n'
                  + panel.API + panel.table_fixture() + panel.panel_data_fixture() + correction_validator_fixture() + r'''
public class AlertCorrectionTimeFrame { public static string label(int first,int second) {return second==0?"H1":"H1+M15";} }
public class Context {public string symbolName="USDJPY",timeFrameLabel="H1";public int timeFrame=5;}
public class ZigZagPoint {public bool isAddedPoint;}
public class Elliot {public ZigZagPoint point=new ZigZagPoint();public ZigZagPoint getLatestPoint(){return point;}public long currentOhlcBarTime=600;public bool isBuy;public Context marketContext=new Context();}
public class Clock {public long serverTime=610;}
public class Warning {public object conversion=new object();}
public class ElliotAll {public int secondCorrectionTimeFrame;public bool isAnalysisSucceeded=true,buildOk=true;public Context marketContext=new Context();public Elliot elliotCurrent=new Elliot(),h1=new Elliot();public Clock tradeTimeInfo=new Clock();public Warning h1RangeWarning=new Warning();public object currencyStrengthExecutionInfo=new object();public string label="original";public Elliot getElliot(int frame){return h1;}}
public class Judgment {public ElliotAll selected;public bool pending;public int correctionTimeFrame=16385;public string rejectReason="direction mismatch";}
public class Config {public bool useIndicatorDirectionCorrection=true;public int higherAddedPointLimit=1;public bool currencyStrengthEnabled=true;public int currencyStrengthVoteWeightMode=1;}
public class ElliotPanelLiveAdapter {
 public static bool build(ElliotAll analysis,object ranks,bool enabled,string label,ElliotPanelData data){
  if(ranks!=ZigZagElliotLivePanelBuilder.strength||!enabled||label!="加重")throw new Exception("mixed rank inputs");
  data.clear();data.headerTime=analysis.label;data.rowCount=1;return analysis.buildOk;
 }
}
public class ElliotPanelJpyAdapter {
 public static void apply(object rate,ElliotPanelData data,bool saved){
  if(rate!=ZigZagElliotLivePanelBuilder.conversion||saved)throw new Exception("mixed conversion");
  data.h1RangeRemainingText="converted";
 }
}
public class ElliotPanelPairBuilder {
 public static bool build(ElliotAll fromOriginal,ElliotAll fromCorrected,object fromStrength,bool fromStrengthEnabled,
   string fromWeightLabel,object fromConversion,ElliotPanelData fromOriginalData,ElliotPanelData fromCorrectedData){
''' + panel.syntax(method(pair, 'build')) + r'''}
}
public class Mtf3In3AddedPointPolicy {public static int countHigher(ElliotAll analysis){return analysis.label=="original"?2:1;}}
public class ZigZagElliotLivePanelBuilder {
 static string IntegerToString(int value){return value.ToString();}
 static void applyAddedPoints(ElliotAll fromAnalysis,Config fromConfig,ElliotPanelData fromData){
''' + panel.syntax(method(live,'applyAddedPoints')).replace('ZigZagPoint *','ZigZagPoint ') + r'''}
 public static object strength,conversion;
''' + panel_text_fixture() + r'''
 static void applyRangeWarning(ElliotAll analysis,Config config,int frame,object rate,ElliotPanelData data){
  if(rate!=conversion||frame!=5||data.h1RangeRemainingText!="converted"||analysis.label!=data.headerTime)throw new Exception("wrong warning source");
  data.h1RangeRemainingText=analysis.label;
 }
 public static bool buildPair(ElliotAll fromOriginal,ElliotAll fromCorrected,Config fromConfig,object fromConversion,ElliotPanelComparisonData fromData){
''' + panel.syntax(method(live, 'buildPair')) + r'''}
}
''' + selection + r'''
public class Alerts {
 public Alerts expertAdvisorMtf3In3 {get{return this;}}
 public Alerts comparisonState {get{return this;}}
 public ElliotPanelComparisonData panelComparison;
 public ElliotAll selected;
 public ElliotAll getJudgmentElliotAll(){return selected;}
 public void clearPanelComparison(){panelComparison=null;}
 public ElliotAll getChartCorrection(ElliotAll fromOriginal,ref string toLabel){''' + access + r'''}
}
public class Fixture:MqlApi {
 static ElliotPanelComparisonData panelComparison=new ElliotPanelComparisonData();
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 static void build(ElliotAll fromOriginal,Judgment fromJudgment,Config fromConfig,ElliotPanelComparisonData fromData){
  object fromConversion=ZigZagElliotLivePanelBuilder.conversion;
''' + body + '}' + helpers + r'''
 static void copy(ElliotAll fromCurrent,ref ElliotPanelComparisonData fromData){
''' + read.replace('this.panelComparison', 'panelComparison') + r'''}
 public static string Run(){
  var original=new ElliotAll();var corrected=new ElliotAll{label="corrected"};corrected.h1.isBuy=true;
  var strategy=new Judgment{selected=corrected};var data=new ElliotPanelComparisonData();var config=new Config();
  ZigZagElliotLivePanelBuilder.strength=original.currencyStrengthExecutionInfo;ZigZagElliotLivePanelBuilder.conversion=original.h1RangeWarning.conversion;
  build(original,strategy,config,data);Check(data.available&&data.original.headerTime=="original"&&data.corrected.headerTime=="corrected","both snapshots copied even without entry flag");
  Check(data.original.h1RangeRemainingText=="original"&&data.corrected.h1RangeRemainingText=="corrected","separate range warnings");
  Check(data.original.metadata.Contains("上位追加点 2/1 超過") && data.corrected.metadata.Contains("上位追加点 1/1"),"counts follow the selected analysis");
  Check(data.reason.Contains("SELL → BUY")&&data.original.title.Contains("元")&&data.corrected.title.Contains("補正後"),"direction and source labels");
  corrected.secondCorrectionTimeFrame=15;build(original,strategy,config,data);
  Check(data.reason.Contains("H1+M15")&&data.secondCorrectionTimeFrame==15,"both targets on panel");
  var alerts=new Alerts{panelComparison=data,selected=corrected};string label="";
  var view=new ElliotChartWaveSelection();var liveWave=new ElliotAll();
  Check(view.resolve(liveWave)==liveWave && !view.selectOriginal(true),"unavailable");
  Check(alerts.getChartCorrection(original,ref label)==corrected && label=="H1+M15 ▼→▲","same correction as panel");
  view.begin(original,corrected,label);
  Check(view.resolve(liveWave)==corrected && view.status(corrected)=="補正 H1+M15 ▼→▲","default chart");
  Check(view.selectOriginal(true)&&view.resolve(liveWave)==original&&view.status(original).StartsWith("元"),"paired original");
  Check(!view.selectOriginal(true)&&view.selectOriginal(false)&&view.resolve(liveWave)==corrected,"switch only once");
  liveWave.marketContext.symbolName="EURUSD";
  Check(view.resolve(liveWave)==liveWave,"different symbol bypasses correction");
  liveWave.marketContext.symbolName="USDJPY";liveWave.marketContext.timeFrame=15;
  Check(view.resolve(liveWave)==liveWave,"different timeframe bypasses correction");
  liveWave.marketContext.timeFrame=5;liveWave.isAnalysisSucceeded=false;
  Check(view.resolve(liveWave)==liveWave && view.resolve(null)==null,"no correction on invalid live analysis");
  liveWave.isAnalysisSucceeded=true;
  liveWave.elliotCurrent.currentOhlcBarTime=900;
  Check(view.resolve(liveWave)==liveWave && view.status(liveWave)=="","reject obsolete bar");
  view.clear();Check(view.getBarTime()==0&&!view.selectOriginal(true),"release");
  original.h1.isBuy=true;corrected.h1.isBuy=false;corrected.secondCorrectionTimeFrame=0;
  build(original,strategy,config,data);alerts.panelComparison=data;
  Check(alerts.getChartCorrection(original,ref label)==corrected && label=="H1 ▲→▼" && data.reason.Contains("BUY → SELL"),
   "single sell correction agrees with panel");
  original.h1.isBuy=false;corrected.h1.isBuy=true;build(original,strategy,config,data);alerts.panelComparison=data;
  corrected.tradeTimeInfo.serverTime++;Check(alerts.getChartCorrection(original,ref label)==null,"reject different evaluation");
  corrected.tradeTimeInfo.serverTime--;
  corrected.secondCorrectionTimeFrame=0;build(original,strategy,config,data);
  original.label="new latest";corrected.label="released";Check(data.original.headerTime=="original"&&data.corrected.headerTime=="corrected","snapshot owns values");
  panelComparison=Clone(data);var output=new ElliotPanelComparisonData();original.tradeTimeInfo.serverTime=630;copy(original,ref output);
  Check(output.available&&output.original.headerTime=="original","same-bar newer analysis keeps paired snapshots");
  output.original.headerTime="changed output";copy(original,ref output);Check(output.original.headerTime=="original","output copy does not mutate owner");
  original.elliotCurrent.currentOhlcBarTime=660;copy(original,ref output);Check(!output.available&&output.original.rowCount==0,"new bar rejects old pair");
  original.elliotCurrent.currentOhlcBarTime=600;original.marketContext.symbolName="EURUSD";copy(original,ref output);Check(!output.available,"different symbol rejected");
  original.marketContext.symbolName="USDJPY";original.marketContext.timeFrame=1;copy(original,ref output);Check(!output.available,"different timeframe rejected");
  original.marketContext.timeFrame=5;original.tradeTimeInfo.serverTime=610;strategy.pending=true;
  build(original,strategy,config,data);Check(!data.available&&data.reason.Contains("準備待ち")&&data.original.rowCount==0,"pending clears old pair");
  strategy.pending=false;strategy.selected=original;build(original,strategy,config,data);Check(!data.available&&data.reason.Contains("補正なし"),"no correction distinct");
  strategy.selected=null;build(original,strategy,config,data);Check(!data.available&&data.reason.Contains("対象外"),"not adopted distinct");
  strategy.selected=corrected;corrected.tradeTimeInfo.serverTime=611;build(original,strategy,config,data);Check(!data.available&&data.reason.Contains("不一致"),"different analysis instant rejected");
  corrected.tradeTimeInfo.serverTime=610;corrected.elliotCurrent.currentOhlcBarTime=900;
  build(original,strategy,config,data);Check(!data.available&&data.reason.Contains("不一致"),"different corrected bar rejected");
  corrected.elliotCurrent.currentOhlcBarTime=600;corrected.isAnalysisSucceeded=false;
  build(original,strategy,config,data);Check(!data.available&&data.reason.Contains("不一致"),"failed correction rejected");
  corrected.isAnalysisSucceeded=true;corrected.buildOk=false;build(original,strategy,config,data);Check(!data.available&&data.original.rowCount==0&&data.corrected.rowCount==0,"partial build never published");
  corrected.buildOk=true;build(original,strategy,config,data);Check(data.available,"successful retry");
  corrected.h1=null;build(original,strategy,config,data);
  Check(!data.available&&data.original.rowCount==0&&data.corrected.rowCount==0&&data.reason.Contains("補正した時間足"),"missing correction frame clears both");
  original.h1.isBuy=true;corrected.h1=new Elliot();build(original,strategy,config,data);
  Check(data.available&&data.reason=="H1 BUY → SELL 補正"&&data.original.hint==data.corrected.hint,"reverse direction and shared hint");
  alerts.panelComparison=data;
  Check(alerts.getChartCorrection(original,ref label)==corrected && label=="H1 ▲→▼","reverse one frame");
  build(null,strategy,config,data);Check(!data.available&&data.barTime==0,"missing source clears pair");
  return "PASS";
 }
}
''')
        self.assertIn('PASS', run_csharp(source, '[Fixture]::Run()'))
        execute = method(controller.replace('ZigZagElliotAlertExecutionResult executeWithResult(', 'void executeWithResult('), 'executeWithResult')
        self.assertIn('ZigZagElliotLiveComparisonBuilder::build', method(state, 'build'))
        self.assertIn('this.comparisonState.build(', method(controller, 'captureCorrection'))
        self.assertLess(execute.index('this.comparisonState.clear()'), execute.index('this.prepareSignal('))
        self.assertNotIn('panelConversion.clear()', method(state, 'clear'))
        self.assertIn('this.panelConversion.clear()', method(state, 'reset'))
        self.assertIn('this.comparisonState.reset()', method(controller, 'destroy'))
        self.assertLess(execute.index('this.captureCorrection('), execute.index('if (!judgment.result.isAlert)'))
        self.assertLess(execute.index('ZeroMemory(this.lastExecution);'), execute.index('this.prepareSignal('))
        evaluate = method(controller, 'evaluateSignal')
        self.assertEqual(evaluate.count('this.expertAdvisorMtf3In3.analyze('), 1)
        pending = evaluate.index('this.lastExecution.correctionPending = fromJudgment.pending;')
        self.assertLess(evaluate.index('this.expertAdvisorMtf3In3.analyze('), pending)
        self.assertLess(execute.index('this.evaluateSignal('), execute.index('this.captureCorrection('))
        self.assertIn('return this.lastExecution.correctionPending;', method(controller, 'isJudgmentPreparationPending'))
        self.assertNotIn('analyzeWithDirectionCorrection', body)


if __name__ == '__main__':
    unittest.main()
