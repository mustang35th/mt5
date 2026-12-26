"""Exercise normal ZigZagElliot rank display transitions with a fallible drawer."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def panel_text_fixture():
    source = (DIRECTORY / 'Strength/CurrencyStrengthPanelText.mqh').read_text(encoding='utf-8-sig')
    return ('static class CurrencyStrengthPanelText { const int CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED=1;'
            'public static string getWeightLabel(int fromMode){' + syntax(method(source, 'getWeightLabel')) + '}}')


def read_settings_fixture():
    source = (DIRECTORY / 'Strength/CurrencyStrengthReadSettings.mqh').read_text(encoding='utf-8-sig')
    body = syntax(source.split('struct CurrencyStrengthReadSettings {')[1].split('};')[0])
    body = re.sub(r'CurrencyStrength(RankDatabaseProfile|VoteWeightMode)', 'int', body)
    body = re.sub(r'^    (void|bool|string|int) ', r'    public \1 ', body, flags=re.M)
    return 'public class CurrencyStrengthReadSettings {' + body + '}\n'


def pair_fixture():
    source = (DIRECTORY / 'Strength/CurrencyStrengthPairInfo.mqh').read_text(encoding='utf-8-sig')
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
 public bool enabled, waiting, currentAvailable, hasPrevious, lastChangeAvailable;
 public int direction, currentGap, previousGap, lastChangeBeforeGap, lastChangeAfterGap;
 public long targetM5BarTime, directionChangedAt;
 public void reset(){this = new CurrencyStrengthRankGapDirectionInfo();}
}
public class Rank {
 public long runId, m5BarTime, updatedAt;
 public int baseLongMediumTermAverageRank, baseMediumShortTermAverageRank;
 public int quoteLongMediumTermAverageRank, quoteMediumShortTermAverageRank;
}
public class CurrencyStrengthExecutionInfo {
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
 const int PERIOD_M1=1;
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
 int load(Market context,long time,CurrencyStrengthExecutionInfo info,bool useM1,bool useH1){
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
    update = syntax(method(updater, 'apply')).replace('prepareGapDirection(', 'prepareGapDirection(ref ')
    update = re.sub(r'CurrencyStrengthRankGapDirectionInfo (\w+);', r'var \1 = new CurrencyStrengthRankGapDirectionInfo();', update)
    source += 'public static void apply(CurrencyStrengthExecutionInfo fromInfo,CurrencyStrengthGapRequirements fromRequirements,Fixture fromProvider){' + update + '}}\n'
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


class RankDisplayTests(unittest.TestCase):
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
 Fixture Ranks(string file,bool split,bool common,int profile,int query,int seconds,int weight){
  if(file!="ranks" || !split || common || profile!=3 || query!=42 || seconds!=15 || weight!=7)throw new Exception("rank settings");
  rankCalls++;if(failRanks)return null;return this;
 }
 Fixture Gap(string file,bool split,bool common,int profile,int weight,bool tester,string first,string second,int seconds,bool recentFirst){
  if(file!="ranks" || !split || common || profile!=3 || weight!=7 || !tester || first!="EUR" || second!="JPY" || seconds!=15 || !recentFirst)throw new Exception("gap settings");
  gapCalls++;if(failGap)return null;return this;
 }
'''
        program += read_settings_fixture() + pair_fixture()
        signatures = {
            'createProvider': 'void createProvider(bool fromEnabled, CurrencyStrengthReadSettings fromSettings, '
                              'CurrencyStrengthPairInfo fromPair, Fixture fromRequirements, Fixture fromLogger)',
            'createExecutionInfoProvider': 'bool createExecutionInfoProvider(CurrencyStrengthReadSettings fromSettings)',
            'createGapDirectionProvider': 'bool createGapDirectionProvider(CurrencyStrengthReadSettings fromSettings, '
                                          'CurrencyStrengthPairInfo fromPair)',
            'release': 'void release()',
        }
        for name, signature in signatures.items():
            body = syntax(method(providers, name)).replace('new CurrencyStrengthExecutionInfoProvider(', 'Ranks(')
            body = body.replace('new CurrencyStrengthRankGapDirectionProvider(', 'Gap(')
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
