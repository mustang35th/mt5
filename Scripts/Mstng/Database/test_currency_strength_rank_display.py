"""Exercise normal ZigZagElliot rank display transitions with a fallible drawer."""
import re
import unittest

from test_elliot_panel import syntax
from test_m5_observation_history_reader import ROOT, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def fixture():
    state = (DIRECTORY / 'CurrencyStrengthRankDisplayState.mqh').read_text(encoding='utf-8-sig')
    controller = (DIRECTORY / 'CurrencyStrengthPairRankController.mqh').read_text(encoding='utf-8-sig')
    requirements = (DIRECTORY / 'CurrencyStrengthGapRequirements.mqh').read_text(encoding='utf-8-sig')
    requirements = syntax(requirements.split('struct CurrencyStrengthGapRequirements {')[1].split('};')[0])
    requirements = re.sub(r'^    (void|bool) ', r'    public \1 ', requirements, flags=re.M)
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
 public bool exactBoth,exactMediumShort;
 public bool isExactM5Bar(){return exactBoth;}
 public bool isExactMediumShortM5Bar(){return exactMediumShort;}
 public void reset(){targetM5BarTime=0;}
 public long targetM5BarTime;
 public string sourceMode;
 public bool gapDirectionMailEnabled;
 public bool longMediumGapDirectionFilterEnabled, mediumShortGapDirectionFilterEnabled;
 public CurrencyStrengthRankGapDirectionInfo longMediumGapDirection, mediumShortGapDirection;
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
 CurrencyStrengthGapRequirements gapRequirements=new CurrencyStrengthGapRequirements();
 Fixture gapDirectionProvider,executionInfoProvider,pairRankDraw;
 const int PERIOD_M1=1;
 class Market {public string symbolName="USDJPY";public int timeFrame=1;}
 Market marketContext=new Market();
 bool enabled=true,rankVisible;
 int calls,answer=3;
 long now=1250;
 bool m1;
 long TimeCurrent(){return now;}
 long iTime(string symbol,int frame,int shift){return 900;}
 int load(Market context,long time,CurrencyStrengthExecutionInfo info,bool useM1){
  calls++;info.targetM5BarTime=time;m1=useM1;return answer;
 }
 int loaded;
 void load(CurrencyStrengthExecutionInfo info, params CurrencyStrengthRankGapDirectionInfo[] results){
  loaded = results.Length;
 }
 State displayState = new State();
 CurrencyStrengthExecutionInfo executionInfo = new CurrencyStrengthExecutionInfo();
 string baseCurrency = "USD", quoteCurrency = "JPY";
 int draws, errors, missing;
 bool ok = true;
 bool draw(CurrencyStrengthExecutionInfo info){draws++;return ok;}
 bool drawError(){errors++;return ok;}
 bool drawUnavailable(string baseName,string quoteName){missing++;return ok;}
 void error(string name,string message){}
"""
    for name, args in [('updateFound', ''), ('updateError', ''), ('updateUnavailable', 'int fromExecutionStatus')]:
        body = method(controller, name).replace('this.pairRankDraw.', '').replace('this.logger.', '')
        source += 'void ' + name + '(' + args + '){' + body.replace('__FUNCTION__', '""') + '}\n'
    updater = (DIRECTORY / 'CurrencyStrengthGapDirectionUpdater.mqh').read_text(encoding='utf-8-sig')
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
                            ('loadExecutionInfo', 'int loadExecutionInfo()'), ('updateRankDisplay', 'void updateRankDisplay(int fromStatus)')]:
        source += signature + '{' + syntax(method(mapped, name)) + '}\n'
    source = source.replace('ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS', 'int')
    for name, value in [('ERROR', -1), ('NOT_QUERIED', 0), ('FOUND', 3)]:
        source = source.replace('CURRENCY_STRENGTH_EXECUTION_STATUS_' + name, str(value))
    return source + """
 public string Updates(){
  executionInfoProvider=gapDirectionProvider=pairRankDraw=this;
  executionInfo.exactMediumShort=true;
  if(!hasExactEntryRanks())throw new Exception("M1 only needs medium-short");
  marketContext.timeFrame=5;
  if(hasExactEntryRanks())throw new Exception("M5 needs both");
  executionInfo.exactBoth=true;
  if(!hasExactEntryRanks())throw new Exception("M5 ready");
  marketContext.timeFrame=1;
  gapRequirements.mediumShortEnabled=true;
  update();
  if(calls!=1 || !m1 || loaded!=2 || executionInfo.targetM5BarTime!=1250 || draws!=0)
   throw new Exception("hidden rank panel still loads M1 and gap data");
  rankVisible=true;now=0;marketContext.timeFrame=5;update();
  if(calls!=2 || m1 || executionInfo.targetM5BarTime!=900 || draws!=1)throw new Exception("fallback time");
  answer=-1;update();answer=1;update();answer=3;update();
  if(errors!=1 || missing!=1 || draws!=2)throw new Exception("display routing");
  executionInfoProvider=null;update();
  if(calls!=5 || executionInfo.targetM5BarTime!=0 || draws!=2)throw new Exception("unavailable provider");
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
 public string Run(){
  displayState.reset();
  executionInfo.mediumShortGapDirectionFilterEnabled = true;
  updateFound(); updateFound();
  executionInfo.longMediumGapDirection.waiting = true; updateFound();
  if(draws != 1)throw new Exception("unchanged or disabled gap");
  executionInfo.mediumShortGapDirection.waiting = true; updateFound();
  if(draws != 2)throw new Exception("gap only");
  executionInfo.pairRankInfo.runId++; ok = false; updateFound(); ok = true; updateFound();
  if(draws != 4)throw new Exception("retry");
  updateError(); updateError(); updateFound();
  if(errors != 1 || draws != 5)throw new Exception("error recovery");
  updateUnavailable(1); updateUnavailable(1); updateUnavailable(2); updateFound();
  if(missing != 2 || draws != 6)throw new Exception("missing recovery");
  return "PASS rank";
 }
}
"""


class RankDisplayTests(unittest.TestCase):
    def test_hidden_panel_acquisition_and_display_routing(self):
        self.assertIn('PASS updates', run_csharp(fixture(), '(New-Object Fixture).Updates()'))

    def test_draw_retry_and_recovery(self):
        self.assertIn('PASS rank', run_csharp(fixture(), '(New-Object Fixture).Run()'))

    def test_gap_filter_and_mail_combinations(self):
        self.assertIn('PASS gaps', run_csharp(fixture(), '(New-Object Fixture).Gaps()'))
