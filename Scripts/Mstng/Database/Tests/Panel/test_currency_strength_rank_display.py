"""Exercise normal ZigZagElliot rank display transitions with a fallible drawer."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import entry_ranks_fixture, gap_methods
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def panel_text_fixture():
    source = (DIRECTORY / 'Strength/CurrencyStrengthPanelText.mqh').read_text(encoding='utf-8-sig')
    return ('static class CurrencyStrengthPanelText { const int CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED=1;'
            'public static string getWeightLabel(int fromMode){' + syntax(method(source, 'getWeightLabel')) + '}}')


def read_settings_fixture():
    source = (DIRECTORY / 'Strength/CurrencyStrengthReadSettings.mqh').read_text(encoding='utf-8-sig')
    body = syntax(source.split('struct CurrencyStrengthReadSettings {')[1].split('};')[0])
    body = body.replace('template<typename Settings>', '').replace('Settings fromConfig', 'ZigZagElliotConfig fromConfig')
    body = re.sub(r'CurrencyStrength(RankDatabaseProfile|VoteWeightMode)', 'int', body)
    body = re.sub(r'^    (void|bool|string|int) ', r'    public \1 ', body, flags=re.M)
    return 'public class CurrencyStrengthReadSettings {' + body + '}\n'


def pair_fixture():
    source = (ROOT / 'Include/Mstng/Strength/CurrencyStrengthPairInfo.mqh').read_text(encoding='utf-8-sig')
    body = syntax(source.split('struct CurrencyStrengthPairInfo {')[1].split('};')[0])
    body = re.sub(r'^    (void|bool|string) ', r'    public \1 ', body, flags=re.M)
    return 'class CurrencyStrengthPairInfo {' + body + '}\n'


def fixture():
    state = (DIRECTORY / 'Strength/CurrencyStrengthRankDisplayState.mqh').read_text(encoding='utf-8-sig')
    controller = (DIRECTORY / 'Strength/CurrencyStrengthPairRankController.mqh').read_text(encoding='utf-8-sig')
    presenter = (DIRECTORY / 'Strength/CurrencyStrengthRankPresenter.mqh').read_text(encoding='utf-8-sig')
    requirements = (DIRECTORY / 'Strength/CurrencyStrengthGapRequirements.mqh').read_text(encoding='utf-8-sig')
    requirements = syntax(requirements.split('struct CurrencyStrengthGapRequirements {')[1].split('};')[0])
    requirements = re.sub(r'^    (void|bool) ', r'    public \1 ', requirements, flags=re.M)
    snapshot = state.split('struct CurrencyStrengthRankDisplaySnapshot {')[1].split('};')[0]
    snapshot = re.sub(r'^    (void|bool) ', r'    public \1 ', snapshot.replace('private:', ''), flags=re.M)
    state = state.replace('ZeroMemory(this.snapshot);', 'this.snapshot = new CurrencyStrengthRankDisplaySnapshot();')
    state = state.split('class CurrencyStrengthRankDisplayState {')[1].split('};')[0]
    state = re.sub(r'^    (void|bool) ', r'    public \1 ', state, flags=re.M)
    state = state.replace('public:', '').replace('private:', '')
    source = """
using System;
public struct CurrencyStrengthRankGapDirectionInfo {
""" + gap_methods("isSameState") + """
 public bool enabled, waiting, currentAvailable, hasPrevious, lastChangeAvailable;
 public int direction, currentGap, previousGap, lastChangeBeforeGap, lastChangeAfterGap;
 public long targetM5BarTime, directionChangedAt;
 public void reset(){this = new CurrencyStrengthRankGapDirectionInfo();}
}
public class Rank {
 public string baseCurrency{get;set;}
 public string quoteCurrency{get;set;}
 public Rank(){baseCurrency="USD";quoteCurrency="JPY";}
 public void reset(){}
 public long runId, m5BarTime, updatedAt;
 public int baseLongMediumTermAverageRank, baseMediumShortTermAverageRank;
 public int quoteLongMediumTermAverageRank, quoteMediumShortTermAverageRank;
}
public class CurrencyStrengthExecutionInfo {
 public bool isAvailable(){return true;}
 public int getLongMediumRankDifference(){return 1;}
 public int getMediumShortRankDifference(){return 2;}
 public Rank pairRankInfo = new Rank();
 public bool exactBoth,exactMediumShort,exactLongMedium;
 public bool isExactLongMediumM5Bar(){return exactLongMedium;}
 public bool isExactM5Bar(){return exactBoth;}
 public bool isExactMediumShortM5Bar(){return exactMediumShort;}
 public void reset(){targetM5BarTime=0;}
 public long targetM5BarTime;
 public string sourceMode;
 public bool gapDirectionMailEnabled;
 public bool longMediumGapDirectionFilterEnabled, mediumShortGapDirectionFilterEnabled;
 public CurrencyStrengthRankGapDirectionInfo longMediumGapDirection, mediumShortGapDirection;
}
""" + entry_ranks_fixture(direction=False) + """
public struct CurrencyStrengthRankDisplaySnapshot {
""" + syntax(snapshot) + """
}
public class State {
""" + syntax(state) + """
}
public class ZigZagElliotConfig {
 public bool lm,ms,currencyStrengthEnabled=true,currencyStrengthGapMailEnabled;
 public bool isLongMediumGapDirectionEnabled(int frame){return currencyStrengthEnabled && lm;}
 public bool isMediumShortGapDirectionEnabled(int frame){return currencyStrengthEnabled && ms;}
}
public class CurrencyStrengthGapRequirements {
""" + requirements + """
}
public class Fixture {
 const int workloadStrengthPanel=1;
 static class DrawWorkload {
  public static int panels;
  public static ulong startStrengthPart(){return 42;}
  public static void recordStrengthPart(int group,ulong start){
   if(group!=workloadStrengthPanel || start!=42)throw new Exception("panel timing");
   panels++;
  }
 }
 CurrencyStrengthGapRequirements gapRequirements=new CurrencyStrengthGapRequirements();
 Fixture gapDirectionProvider,executionInfoProvider,pairRankDraw;
 Fixture providers {get{return this;}}
 Fixture getGapDirectionProvider(){return gapDirectionProvider;}
 Fixture getExecutionInfoProvider(){return executionInfoProvider;}
 const int PERIOD_M1=1,PERIOD_M5=5;
 const int SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2;
 static string SymbolInfoString(string symbol,int field){return field==1?"USD":"JPY";}
 class Market {public string symbolName="USDJPY";public int timeFrame=1;}
 Market marketContext=new Market();
 Fixture presenter {get{return this;}}
 int calls,answer=3;
 long now=1250;
 bool m1,longMediumOnly,h1;
 long TimeCurrent(){return now;}
 long iTime(string symbol,int frame,int shift){return 900;}
 int load(Market context,long time,CurrencyStrengthExecutionInfo info,bool useM1,bool useH1,bool retry){
  calls++;info.targetM5BarTime=time;m1=useM1;h1=useH1;return answer;
 }
 int loaded;
 void load(CurrencyStrengthExecutionInfo info, params CurrencyStrengthRankGapDirectionInfo[] results){
  loaded = results.Length;
 }
 State displayState = new State();
 CurrencyStrengthExecutionInfo executionInfo = new CurrencyStrengthExecutionInfo();
 CurrencyStrengthPairInfo pair = new CurrencyStrengthPairInfo {baseCurrency="USD",quoteCurrency="JPY"};
 int draws, errors, missing;
 bool ok = true;
 bool draw(CurrencyStrengthExecutionInfo info){draws++;return ok;}
 bool drawError(){errors++;return ok;}
 bool drawUnavailable(string baseName,string quoteName){missing++;return ok;}
 void error(string name,string message){}
"""
    source += pair_fixture()
    for name, args in [('updateFound', 'CurrencyStrengthExecutionInfo fromInfo'), ('updateError', ''), ('updateUnavailable', 'int fromExecutionStatus')]:
        body = method(presenter, name).replace('this.logger.', '')
        source += 'void ' + name + '(' + args + '){' + body.replace('__FUNCTION__', '""') + '}\n'
    updater = (DIRECTORY / 'Strength/CurrencyStrengthGapDirectionUpdater.mqh').read_text(encoding='utf-8-sig')
    source += 'static class CurrencyStrengthGapDirectionUpdater {'
    source += 'static void prepareGapDirection(ref CurrencyStrengthRankGapDirectionInfo fromResult, bool fromRequired, long fromTargetM5BarTime){'
    source += method(updater, 'prepareGapDirection') + '}\n'
    update = syntax(method(updater, 'loadDirections')).replace('prepareGapDirection(', 'prepareGapDirection(ref ')
    update = re.sub(r'CurrencyStrengthRankGapDirectionInfo (\w+);', r'var \1 = new CurrencyStrengthRankGapDirectionInfo();', update)
    source += 'static void loadDirections(CurrencyStrengthExecutionInfo fromInfo,Fixture fromProvider,bool fromMediumShortRequired){' + update + '}\n'
    source += 'public static void apply(CurrencyStrengthExecutionInfo fromInfo,CurrencyStrengthGapRequirements fromRequirements,Fixture fromProvider){' + syntax(method(updater, 'apply')) + '}}\n'
    source += 'void updateGapDirection(){' + syntax(method(controller, 'updateGapDirection')) + '}\n'
    mapped = controller.replace('ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS', 'int')
    for name, signature in [('update', 'void update()'), ('hasExactEntryRanks', 'bool hasExactEntryRanks()'),
                            ('resolveExecutionTime', 'long resolveExecutionTime()'),
                            ('loadExecutionInfo', 'int loadExecutionInfo()')]:
        source += signature + '{' + syntax(method(mapped, name)) + '}\n'
    source += 'void updateRankDisplay(int fromStatus, CurrencyStrengthExecutionInfo fromInfo){'
    source += syntax(method(presenter, 'updateRankDisplay')) + '}\n'
    source = source.replace('ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS', 'int')
    for name, value in [('ERROR', -1), ('NOT_QUERIED', 0), ('FOUND', 3)]:
        source = source.replace('CURRENCY_STRENGTH_EXECUTION_STATUS_' + name, str(value))
    return source + """
 public string Updates(){
  executionInfoProvider=gapDirectionProvider=this;
  executionInfo.exactMediumShort=true;
  if(!hasExactEntryRanks())throw new Exception("M1 only needs medium-short");
  marketContext.timeFrame=16385;longMediumOnly=true;
  if(hasExactEntryRanks())throw new Exception("H1 needs long-medium");
  executionInfo.exactLongMedium=true;
  if(!hasExactEntryRanks())throw new Exception("H1 ready without both");
  loadExecutionInfo();
  if(!h1 || m1)throw new Exception("H1 request mode");
  calls=0;longMediumOnly=false;
  marketContext.timeFrame=5;
  if(hasExactEntryRanks())throw new Exception("M5 needs both");
  executionInfo.exactBoth=true;
  if(!hasExactEntryRanks())throw new Exception("M5 ready");
  marketContext.timeFrame=1;
  gapRequirements.mediumShortEnabled=true;
  update();
  if(calls!=1 || !m1 || loaded!=2 || executionInfo.targetM5BarTime!=1250 || draws!=0 || DrawWorkload.panels!=0)
   throw new Exception("hidden rank panel still loads M1 and gap data");
  pairRankDraw=this;now=0;marketContext.timeFrame=5;update();
  if(calls!=2 || m1 || executionInfo.targetM5BarTime!=900 || draws!=1)throw new Exception("fallback time");
  answer=-1;update();answer=1;update();answer=3;update();
  if(errors!=1 || missing!=1 || draws!=2)throw new Exception("display routing");
  executionInfoProvider=null;update();
  if(calls!=5 || executionInfo.targetM5BarTime!=0 || draws!=2 || DrawWorkload.panels!=4)
   throw new Exception("unavailable provider or wrong visible panel timing count");
  return "PASS updates";
 }
 public string Gaps(){
  for(int i=0;i<8;i++){
   bool gapDirectionEnabled=(i&1)!=0, mediumShortGapDirectionEnabled=(i&2)!=0, gapMailEnabled=(i&4)!=0;
   var config=new ZigZagElliotConfig{lm=gapDirectionEnabled,ms=mediumShortGapDirectionEnabled,currencyStrengthGapMailEnabled=gapMailEnabled};
   config.currencyStrengthEnabled=false;
   gapRequirements.initialize(config,1);
   if(gapRequirements.needsHistory() || gapRequirements.needsWait())throw new Exception("disabled " + i);
   config.currencyStrengthEnabled=true;
   gapRequirements.initialize(config,1);
   if(gapRequirements.needsWait()!=((i&3)!=0) || gapRequirements.needsHistory()!=(i>0))throw new Exception("history vs wait " + i);
   gapDirectionProvider = null;
   executionInfo = new CurrencyStrengthExecutionInfo();
   executionInfo.targetM5BarTime = 300;
   updateGapDirection();
   var lm = executionInfo.longMediumGapDirection;
   var ms = executionInfo.mediumShortGapDirection;
   if(lm.waiting != (i>0) || ms.waiting != (i>=2) || lm.enabled != lm.waiting || ms.enabled != ms.waiting
      || (lm.waiting && lm.targetM5BarTime!=300) || (ms.waiting && ms.targetM5BarTime!=300))
    throw new Exception("waiting " + i);
   gapDirectionProvider = this;
   loaded = 0;
   updateGapDirection();
   if(loaded != Math.Min(i,2) || executionInfo.longMediumGapDirectionFilterEnabled != gapDirectionEnabled
      || executionInfo.mediumShortGapDirectionFilterEnabled != mediumShortGapDirectionEnabled
      || executionInfo.gapDirectionMailEnabled != gapMailEnabled)throw new Exception("load " + i);
  }
  return "PASS gaps";
 }
 void CheckChange(string field){
  if(!displayState.hasChanged(executionInfo))throw new Exception("missed " + field);
  displayState.accept(executionInfo);
  if(displayState.hasChanged(executionInfo))throw new Exception("not saved " + field);
 }
 public string Snapshot(){
  displayState.reset();
  executionInfo.longMediumGapDirectionFilterEnabled=true;
  executionInfo.mediumShortGapDirectionFilterEnabled=true;
  CheckChange("initial");
  executionInfo.targetM5BarTime++;CheckChange("target");
  executionInfo.sourceMode="LIVE";CheckChange("source");
  foreach(var field in typeof(Rank).GetFields()){
   field.SetValue(executionInfo.pairRankInfo,Convert.ChangeType(1,field.FieldType));
   CheckChange(field.Name);
  }
  foreach(var field in typeof(CurrencyStrengthRankGapDirectionInfo).GetFields()){
   object gap=executionInfo.longMediumGapDirection;
   field.SetValue(gap,Convert.ChangeType(1,field.FieldType));
   executionInfo.longMediumGapDirection=(CurrencyStrengthRankGapDirectionInfo)gap;
   CheckChange("long-medium "+field.Name);
   executionInfo.mediumShortGapDirection=executionInfo.longMediumGapDirection;
   CheckChange("medium-short "+field.Name);
  }
  displayState.reset();CheckChange("reset");
  return "PASS snapshot";
 }
 public string Run(){
  pairRankDraw=this;
  displayState.reset();
  executionInfo.mediumShortGapDirectionFilterEnabled = true;
  updateFound(executionInfo); updateFound(executionInfo);
  executionInfo.longMediumGapDirection.waiting = true; updateFound(executionInfo);
  if(draws != 1)throw new Exception("unchanged or disabled gap");
  executionInfo.mediumShortGapDirection.waiting = true; updateFound(executionInfo);
  if(draws != 2)throw new Exception("gap only");
  executionInfo.pairRankInfo.runId++; ok = false; updateFound(executionInfo); ok = true; updateFound(executionInfo);
  if(draws != 4)throw new Exception("retry");
  updateError(); updateError(); updateFound(executionInfo);
  if(errors != 1 || draws != 5)throw new Exception("error recovery");
  updateUnavailable(1); updateUnavailable(1); updateUnavailable(2); updateFound(executionInfo);
  if(missing != 2 || draws != 6)throw new Exception("missing recovery");
  return "PASS rank";
 }
}
"""


def rank_drawing_fixture():
    """Run the label setters, drawer and presenter together against a fallible chart."""
    draw = ROOT / 'Include/Mstng/Draw/Strength'
    labels = (draw / 'PairRank/CurrencyStrengthRankLabels.mqh').read_text(encoding='utf-8-sig')
    drawer = (draw / 'DrawCurrencyStrengthPairRank.mqh').read_text(encoding='utf-8-sig')
    redraw = (draw / 'PairRank/CurrencyStrengthRankRedrawState.mqh').read_text(encoding='utf-8-sig')
    presenter = (DIRECTORY / 'Strength/CurrencyStrengthRankPresenter.mqh').read_text(encoding='utf-8-sig')
    label_methods = extracted_methods(labels, (
        'invalidate', 'create', 'createBadges', 'createRankLabels', 'createColumnPair', 'createTimeAndMode',
        'createLabel', 'drawRanks', 'drawTime', 'drawUnavailable', 'drawError', 'setDecision', 'updateSourceBadge',
        'updateRankColumns', 'updateEmptyColumns', 'updateRankColumn', 'positionRankColumn', 'formatRankEntry',
        'formatM5BarTime', 'setLabelPosition', 'setLabelText'))
    label_methods = label_methods.replace('CurrencyStrengthPairRankInfo empty;', 'var empty = new Rank();')
    label_methods = label_methods.replace('CurrencyStrengthPairRankInfo', 'Rank')
    label_methods = label_methods.replace('StringToUpper(sourceMode);', 'sourceMode=sourceMode.ToUpperInvariant();')
    draw_methods = extracted_methods(drawer, (
        'draw', 'drawError', 'drawUnavailable', 'redrawOnTop', 'restoreContent', 'noticeRankDeletion',
        'ensureCreated', 'create', 'destroyObjects'))
    updates = extracted_methods(presenter, ('updateFound', 'updateError', 'updateUnavailable', 'noticeRankDeletion'))
    updates = updates.replace('ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS', 'int')
    updates = updates.replace('this.logger.error(', 'error(').replace('__FUNCTION__', '""')
    return fixture().split('public class Fixture {')[0] + r'''
public class Fixture {
 const int OBJPROP_TEXT=1,OBJPROP_COLOR=2,OBJPROP_XDISTANCE=3,OBJPROP_YDISTANCE=4,OBJPROP_TOOLTIP=5;
 const int OBJ_LABEL=6,OBJPROP_CORNER=7,OBJPROP_ANCHOR=8,OBJPROP_FONT=9,OBJPROP_FONTSIZE=10,
  OBJPROP_SELECTABLE=11,OBJPROP_SELECTED=12,OBJPROP_HIDDEN=13,OBJPROP_ZORDER=14;
 const int ANCHOR_LEFT_UPPER=1,ANCHOR_RIGHT_UPPER=2,ANCHOR_UPPER=3,clrLime=20;
 static string fault,missing;
 static int failures,creates,writes,finds;
 static System.Collections.Generic.Dictionary<string,string> chart=new System.Collections.Generic.Dictionary<string,string>();
 static bool write(string name,int prop,object value){
  writes++;
  if(name+prop==fault){fault=null;return false;}
  chart[name+prop]=value.ToString();return true;
 }
 static bool ObjectSetInteger(int chartId,string name,int prop,object value){return write(name,prop,value);}
 static bool ObjectSetString(int chartId,string name,int prop,string value){return write(name,prop,value);}
 static int StringFind(string name,string prefix){return name.IndexOf(prefix);}
 static int ObjectFind(int id,string name){finds++;return name==missing?-1:0;}
 static bool ObjectCreate(int id,string name,params int[] args){creates++;if(name==missing)missing=null;return true;}
 static void ObjectsDeleteAll(int id,string prefix,int window,int type){chart.Clear();}
 static string IntegerToString(int value){return value.ToString();}
 static class DrawLayerOrder {public static void invalidate(string reason){}}
 static class DrawZigZagElliotInfoLayout {
  public static bool compact;
  public static bool isCompact(){return compact;}
  public static int getWidth(){if(compact){return 240;} return 280;}
  public static int getXDistance(int x,int offset){return x-offset;}
  public static int getTimeFontSize(){return 10;}
 }
 static class TimeUtil {public static string formatYyyymmddhhmiss(long value){return value.ToString();}}
 static class ConstantCurrency {public static int getColor(string name){return 1;}}
 class Labels {
  public Drawer layout,state;
  Labels decisionFormatter {get{return this;}}
  bool decisionReady,updateSucceeded;
  string onlyName,lastDecisionText,lastDecisionTooltip,calculationModeText="mode",fontName="font";
  int lastDecisionColor,mutedColor=1,errorColor=2,warningColor=3,headerColor=4,bodyFontSize=10,titleFontSize=12;
  bool isM15(){return false;}
  string formatSignal(int diff){return diff.ToString();}
  int getSignalColor(int diff){return 3;}
  bool updateDecision(CurrencyStrengthExecutionInfo info,bool error=false){
   return setDecision(error?"ERR":"READY",error?2:1,"tip");
  }
''' + label_methods + r'''
 }
 class Drawer {
  Drawer layout {get{return this;}}
  Drawer state {get{return this;}}
  Drawer connections {get{return this;}}
  Drawer grid {get{return this;}}
  Labels labels;
  public Drawer(){labels=new Labels{layout=this,state=this};}
  public bool positionsReady=true,hasRankData,lastDisplayError,lastDisplayAvailable;
  bool created,contentReady;
  public string objectPrefix="P_",lastBaseCurrency,lastQuoteCurrency;
  string pendingLabel="";
  public CurrencyStrengthExecutionInfo lastExecutionInfo=new CurrencyStrengthExecutionInfo();
  public int chartId=0,panelWidth=120,rankTopOffset=61,rankRowHeight=15,xDistance=200,yDistance=50,corner=2;
  public int getColumnCenter(bool left){return left?30:90;}
  public bool isValidRank(int rank){return rank>0;}
  public int getRankTopOffset(int rank){return rankTopOffset+rank*rankRowHeight;}
  public int getModeBadgeTopOffset(){return 150;}
  public int getModeBadgeLeftOffset(){return 10;}
  public int getM5BarTimeLeftOffset(){return 5;}
  public int getM5BarTimeTopOffset(){return 140;}
  void calculateYDistance(){} void clear(){} void requestRedraw(){}
  bool createRankGrid(){return true;} bool createRankConnections(){missing=null;return true;}
  bool isAvailable(){return true;} bool updateRankConnections(){return true;}
''' + extracted_methods(redraw, ('accept', 'unavailable')) + draw_methods + r'''
 }
 Drawer pairRankDraw=new Drawer();
 State displayState=new State();
 Rank pair=new Rank();
 void error(string name,string message){failures++;}
''' + updates + r'''
 void Retry(Action draw,string key){
  int before=failures;
  fault="P_"+key;draw();
  if(fault!=null || failures!=before+1)throw new Exception("failure not reported "+key);
  int after=writes;draw();
  if(writes==after || failures!=before+1)throw new Exception("no retry "+key);
  after=writes;draw();
  if(writes!=after)throw new Exception("successful retry repeated "+key);
 }
 public string Run(){
  var info=new CurrencyStrengthExecutionInfo{targetM5BarTime=900,sourceMode="LIVE"};
  var rank=info.pairRankInfo;rank.m5BarTime=600;rank.baseLongMediumTermAverageRank=3;
  Action found=()=>updateFound(info);
  found();
  DrawZigZagElliotInfoLayout.compact=true;
  if(!pairRankDraw.redrawOnTop() || pairRankDraw.panelWidth!=240 || chart["P_M5BarTime1"]!="600")
   throw new Exception("compact width keeps cached M5 time");
  DrawZigZagElliotInfoLayout.compact=false;
  if(!pairRankDraw.redrawOnTop() || pairRankDraw.panelWidth!=280 || chart["P_BaseLongMediumRank1"]!="USD 3位")
   throw new Exception("standard width keeps cached rank");
  foreach(string key in new[]{"SourceBadge1","ModeBadge2","LongMediumSignal1","BaseLongMediumRank3",
     "QuoteLongMediumRank4","BaseMediumShortRank2","QuoteMediumShortRank1","M5BarTime1","StateBadge2"}){
   rank.runId++;Retry(found,key);
  }
  rank.baseLongMediumTermAverageRank=6;fault="P_M5BarTime2";found();
  rank.baseLongMediumTermAverageRank=3;found();
  if(chart["P_BaseLongMediumRank1"]!="USD 3位")throw new Exception("return to old rank after time failure");
  Retry(updateError,"StateBadge1");
  fault="P_StateBadge2";found();updateError();
  if(chart["P_StateBadge1"]!="ERR 前回値" || chart["P_M5BarTime1"]!="600")throw new Exception("return to error");
  Retry(()=>updateUnavailable(1),"QuoteMediumShortRank4");
  fault="P_M5BarTime1";found();updateUnavailable(1);
  if(chart["P_BaseLongMediumRank1"]!="USD -")throw new Exception("return to missing");
  Retry(updateError,"StateBadge2");
  if(chart["P_StateBadge1"]!="ERROR")throw new Exception("missing error badge");
  found();updateError();
  int checks=finds,previous=creates;
  noticeRankDeletion("Other_Decision");
  if(finds!=checks)throw new Exception("unrelated lookup");
  noticeRankDeletion("P_Decision");updateError();
  if(creates!=previous || finds!=checks+1)throw new Exception("delayed deletion after recreation");
  missing="P_Decision";noticeRankDeletion(missing);chart.Remove("P_Decision1");updateError();
  if(creates!=previous+1 || chart["P_Decision1"]!="ERR" || chart["P_StateBadge1"]!="ERR 前回値")
   throw new Exception("restore single decision while error displayed");
  found();missing="P_LongMediumHeader";noticeRankDeletion(missing);
  Retry(found,"LongMediumHeader2");
  if(chart["P_LongMediumHeader1"]!="長中期")throw new Exception("restore static label after failed creation");
  fault="P_StateBadge2";updateError();found();
  if(chart["P_Decision1"]!="READY" || chart["P_StateBadge1"]=="ERR 前回値")
   throw new Exception("restore previous found display after error label failure");
  previous=creates;
  missing="P_RankConnections";noticeRankDeletion(missing);found();
  if(missing!=null || creates!=previous)throw new Exception("connection recovery should keep labels");
  updateUnavailable(0);
  missing="P_M5BarTime";noticeRankDeletion(missing);chart.Remove("P_M5BarTime1");updateUnavailable(0);
  if(creates!=previous+1 || chart["P_M5BarTime1"]!="-")throw new Exception("missing time recovery");
  missing="P_BaseLongMediumRank";noticeRankDeletion(missing);
  missing="P_QuoteLongMediumRank";noticeRankDeletion(missing);
  previous=creates;updateUnavailable(0);
  if(creates!=previous+15 || chart["P_BaseLongMediumRank1"]!="USD -" || chart["P_QuoteLongMediumRank1"]!="JPY -")
   throw new Exception("multiple deletions should rebuild panel once");
  updateError();previous=creates;
  missing="P_RankGridCenter";noticeRankDeletion(missing);updateError();updateError();
  if(creates!=previous+15 || chart["P_StateBadge1"]!="ERROR")throw new Exception("grid recovery below error badge");
  return "PASS partial updates";
 }
}'''


class RankDisplayTests(unittest.TestCase):
    def test_partial_label_failures_and_deleted_label_recovery(self):
        self.assertIn('PASS partial updates', run_csharp(rank_drawing_fixture(), '(New-Object Fixture).Run()'))

    def test_label_columns_and_creation_order(self):
        labels = (ROOT / 'Include/Mstng/Draw/Strength/PairRank/CurrencyStrengthRankLabels.mqh').read_text(encoding='utf-8-sig')
        rank = (ROOT / 'Include/Mstng/Strength/Rank/CurrencyStrengthPairRankInfo.mqh').read_text(encoding='utf-8-sig')
        fields = syntax(rank.split('struct CurrencyStrengthPairRankInfo {')[1].split('};')[0])
        fields = re.sub(r'^    (int|long|string|void) ', r'    public \1 ', fields, flags=re.M)
        source = r'''
using System;
using System.Collections.Generic;
public class Fixture {
 class CurrencyStrengthPairRankInfo {''' + fields + r'''}
 const int ANCHOR_UPPER=4;
 int bodyFontSize=10,mutedColor=2,headerColor=3,rankTopOffset=65,rankRowHeight=12;
 Fixture layout,decisionFormatter;
 bool m15;
 int failAt;
 List<string> calls=new List<string>();
 int getColumnCenter(bool left){return left?10:50;}
 bool isM15(){return m15;}
 bool createLabel(string key,int x,int y,int size,int color,string text,int anchor){
  calls.Add(key+" "+x+" "+y+" "+text);return calls.Count!=failAt;
 }
 void updateRankColumn(string left,string right,int x,string symbol,int rank,string quote,int other){
  calls.Add(left+"/"+right+" "+symbol+rank+quote+other+" "+x);
 }
 bool createRankLabels(){''' + method(labels, 'createRankLabels') + r'''}
 bool createColumnPair(string fromLeftName,string fromRightName,int fromTop,int fromColor,
   string fromLeftText="-",string fromRightText="-"){''' + method(labels, 'createColumnPair') + r'''}
 void updateRankColumns(CurrencyStrengthPairRankInfo fromInfo){''' + method(labels, 'updateRankColumns') + r'''}
 void updateEmptyColumns(string fromBaseCurrency,string fromQuoteCurrency){''' + method(labels, 'updateEmptyColumns').replace('CurrencyStrengthPairRankInfo empty;', 'var empty=new CurrencyStrengthPairRankInfo();') + r'''}
 public string Run(){
  layout=decisionFormatter=this;
  if(!createRankLabels() || calls.Count!=8 || calls[0]!="LongMediumHeader 10 28 長中期"
     || calls[7]!="QuoteMediumShortRank 50 77 -")throw new Exception("normal");
  calls.Clear();m15=true;failAt=3;
  if(createRankLabels() || calls.Count!=3 || calls[0]!="LongMediumHeader 10 28 長中期差2/端"
     || calls[1]!="MediumShortHeader 50 28 中短期(参考)")throw new Exception("M15");
  calls.Clear();updateEmptyColumns("EUR","JPY");
  const string left="BaseLongMediumRank/QuoteLongMediumRank ",right="BaseMediumShortRank/QuoteMediumShortRank ";
  if(String.Join(",",calls)!=left+"EUR0JPY0 10,"+right+"EUR0JPY0 50")throw new Exception("missing");
  calls.Clear();
  var pair=new CurrencyStrengthPairRankInfo {baseCurrency="EUR",quoteCurrency="JPY",
   baseLongMediumTermAverageRank=3,quoteLongMediumTermAverageRank=3,
   baseMediumShortTermAverageRank=1,quoteMediumShortTermAverageRank=7};
  updateRankColumns(pair);
  if(String.Join(",",calls)!=left+"EUR3JPY3 10,"+right+"EUR1JPY7 50")throw new Exception("rank mapping");
  return "OK";
 }
}'''
        self.assertIn('OK', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_monitor_and_ea_keep_their_provider_policies(self):
        monitor = DIRECTORY.parent / 'ZigZagElliotMonitor/Evaluation'
        ea = ROOT / 'Include/MstngEaCommon/Strategy/EaCurrencyStrengthLoader.mqh'

        def initialize(path):
            source = path.read_text(encoding='utf-8-sig')
            return re.sub(r'\s+', '', method(source, 'initialize'))

        shared = initialize(monitor / 'ZigZagElliotMonitorEvaluator.mqh')
        symbol = initialize(monitor / 'ZigZagElliotMonitorStrengthProvider.mqh')
        trading = initialize(ea)
        exact = 'CurrencyStrengthProviderFactory::createExecution(settings,CURRENCY_STRENGTH_RANK_QUERY_MODE_EXACT,'
        self.assertIn(exact + 'true);', shared)
        self.assertIn('this.ownsExecutionProvider=fromSharedProvider==NULL;', symbol)
        self.assertIn('if(this.ownsExecutionProvider){this.executionProvider=' + exact + 'false);', symbol)
        self.assertIn('!pair.isDistinctPair()', symbol)
        defaults = (DIRECTORY / 'Strength/ElliotStrengthDatabaseSettings.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('const int ZZE_STRENGTH_REFRESH_SECONDS = 15;', defaults)
        self.assertIn('settings.initializeWithInterval(fromConfig,ZZE_STRENGTH_REFRESH_SECONDS);', trading)
        self.assertIn('!pair.hasBoth()', trading)
        self.assertIn('CurrencyStrengthProviderFactory::createExecution(settings,'
                      'CURRENCY_STRENGTH_RANK_QUERY_MODE_LATEST_AT_OR_BEFORE,false);', trading)
        for source in (symbol, trading):
            self.assertIn('CurrencyStrengthProviderFactory::createGap(settings,pair,false);', source)

    def test_provider_settings_and_independent_allocation_errors(self):
        providers = (DIRECTORY / 'Strength/CurrencyStrengthRankProviders.mqh').read_text(encoding='utf-8-sig')
        program = r'''
using System;
public class Fixture {
 const string __FUNCTION__="createProvider";
 const int CURRENCY_STRENGTH_RANK_QUERY_MODE_LATEST_AT_OR_BEFORE=42;
 bool enabled=true,history,failRanks,failGap;
 CurrencyStrengthReadSettings settings = new CurrencyStrengthReadSettings();
 public class ZigZagElliotConfig {
  public string currencyStrengthDatabaseFileName="ranks";
  public bool currencyStrengthDatabaseSplitByYear=true,currencyStrengthDatabaseUseCommonFolder=false;
  public int currencyStrengthDatabaseProfile=3,currencyStrengthRefreshSeconds=15,currencyStrengthVoteWeightMode=7;
 }
 string databaseFileName="ranks",baseCurrency="EUR",quoteCurrency="JPY";
 CurrencyStrengthPairInfo pair = new CurrencyStrengthPairInfo();
 const int SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2;
 static string SymbolInfoString(string symbol,int field){return field==1?"EUR":"JPY";}
 int rankCalls,gapCalls,errors;
 Fixture executionInfoProvider,gapDirectionProvider;
 int closes;
 void close(){if(gapDirectionProvider!=null)throw new Exception("release order");closes++;}
 bool needsHistory(){return history;}
 void error(string name,string message){if(name!="createProvider")throw new Exception(name);errors++;}
 static string StringFormat(string format,params object[] args){return format;}
 static class Util {public static bool isStrategyTester(){return true;}}
 Fixture Ranks(string file,bool split,bool common,int profile,int query,int seconds,int weight,bool share){
  if(share)throw new Exception("normal ranks must be independent");
  if(file!="ranks" || !split || common || profile!=3 || query!=42 || seconds!=15 || weight!=7)throw new Exception("rank settings");
  rankCalls++;if(failRanks)return null;return this;
 }
 Fixture Gap(string file,bool split,bool common,int profile,int weight,bool tester,string first,string second,int seconds,bool recentFirst){
  if(file!="ranks" || !split || common || profile!=3 || weight!=7 || !tester || first!="EUR" || second!="JPY" || seconds!=15 || !recentFirst)throw new Exception("gap settings");
  gapCalls++;if(failGap)return null;return this;
 }
'''
        program += read_settings_fixture() + pair_fixture()
        factory = (DIRECTORY / 'Strength/CurrencyStrengthProviderFactory.mqh').read_text(encoding='utf-8-sig')
        factory = re.sub(r'CurrencyStrength(?:ExecutionInfo|RankGapDirection)Provider \*create', 'void create', factory)
        for name, params in [('createExecution', 'int fromMode,bool fromShareRanks'),
                             ('createGap', 'CurrencyStrengthPairInfo fromPair,bool fromRecentFirst')]:
            body = syntax(method(factory, name)).replace('new CurrencyStrengthExecutionInfoProvider(', 'Ranks(')
            body = body.replace('new CurrencyStrengthRankGapDirectionProvider(', 'Gap(')
            program += 'Fixture ' + name + '(CurrencyStrengthReadSettings fromSettings,' + params + '){' + body + '}'
        signatures = {
            'createProvider': 'void createProvider(bool fromEnabled, CurrencyStrengthReadSettings fromSettings, '
                              'CurrencyStrengthPairInfo fromPair, Fixture fromRequirements, Fixture fromLogger)',
            'createExecutionInfoProvider': 'bool createExecutionInfoProvider(CurrencyStrengthReadSettings fromSettings)',
            'createGapDirectionProvider': 'bool createGapDirectionProvider(CurrencyStrengthReadSettings fromSettings, '
                                          'CurrencyStrengthPairInfo fromPair)',
            'release': 'void release()',
        }
        for name, signature in signatures.items():
            body = syntax(method(providers, name)).replace('CurrencyStrengthProviderFactory.', '')
            program += signature + '{' + body + '}'
        program += r'''
 void Verify(int ranks,int gaps,int failures){
  settings.initialize(new ZigZagElliotConfig{currencyStrengthDatabaseFileName=databaseFileName});
  pair.baseCurrency=baseCurrency;pair.quoteCurrency=quoteCurrency;
  createProvider(enabled,settings,pair,this,this);
  if(rankCalls!=ranks || gapCalls!=gaps || errors!=failures)throw new Exception("unexpected provider calls");
  if((executionInfoProvider!=null)!=(ranks>0 && !failRanks) || (gapDirectionProvider!=null)!=(gaps>0 && !failGap))
   throw new Exception("provider availability");
  release();release();
  if(executionInfoProvider!=null || gapDirectionProvider!=null || closes!=(failRanks?0:ranks))
   throw new Exception("release must be idempotent");
 }
 public static string Run(){
  new Fixture{enabled=false}.Verify(0,0,0);
  new Fixture{databaseFileName=""}.Verify(0,0,1);
  new Fixture{baseCurrency=""}.Verify(0,0,1);
  new Fixture{quoteCurrency=""}.Verify(0,0,1);
  new Fixture().Verify(1,0,0);
  new Fixture{quoteCurrency="EUR"}.Verify(1,0,0);
  new Fixture{history=true}.Verify(1,1,0);
  new Fixture{history=true,failRanks=true}.Verify(1,1,1);
  new Fixture{history=true,failGap=true}.Verify(1,1,1);
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(program, '[Fixture]::Run()'))

    def test_hidden_panel_acquisition_and_display_routing(self):
        self.assertIn('PASS updates', run_csharp(fixture(), '(New-Object Fixture).Updates()'))

    def test_snapshot_detects_each_rank_and_gap_field(self):
        self.assertIn('PASS snapshot', run_csharp(fixture(), '(New-Object Fixture).Snapshot()'))

    def test_draw_retry_and_recovery(self):
        self.assertIn('PASS rank', run_csharp(fixture(), '(New-Object Fixture).Run()'))

    def test_gap_filter_and_mail_combinations(self):
        self.assertIn('PASS gaps', run_csharp(fixture(), '(New-Object Fixture).Gaps()'))
