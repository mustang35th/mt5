"""Run Monitor's production strength gates with DB/history API substitutes."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax
from Common.test_m5_observation_history_reader import m5_bar_time_fixture

MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def wrap(path, name, signature):
    body = syntax(method(path.read_text(encoding='utf-8-sig'), name))
    body = re.sub(r'CurrencyStrengthRankGapDirectionInfo (\w+);',
                  r'CurrencyStrengthRankGapDirectionInfo \1 = new CurrencyStrengthRankGapDirectionInfo();', body)
    return 'public ' + signature + '{' + body + '}\n'


class MonitorPolicyTests(unittest.TestCase):
    def test_current_rank_direction_only_and_optional_history(self):
        info = ROOT / 'Include/Mstng/Strength/CurrencyStrengthExecutionInfo.mqh'
        source = r'''
using System;
public class Api {
 public const int PERIOD_M1=1,PERIOD_M5=5; public static int _Period=PERIOD_M1;
 public const int CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=1,CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR=2;
}
public class Pair {
 public string baseCurrency="USD",quoteCurrency="CHF";
 public int baseLongMediumTermAverageRank=1,quoteLongMediumTermAverageRank=2;
 public int baseMediumShortTermAverageRank=1,quoteMediumShortTermAverageRank=2;
 public long m5BarTime;
}
public class CurrencyStrengthRankGapDirectionInfo {
 public bool enabled,waiting;public int direction;public long targetM5BarTime;
 public void reset(){enabled=waiting=false;direction=0;targetM5BarTime=0;}
}
public class CurrencyStrengthExecutionInfo : Api {
 public int status;public long targetM5BarTime;public Pair pairRankInfo;
 public bool longMediumGapDirectionFilterEnabled,mediumShortGapDirectionFilterEnabled,gapDirectionMailEnabled;
 public CurrencyStrengthRankGapDirectionInfo longMediumGapDirection,mediumShortGapDirection;
 public void reset(){status=0;pairRankInfo=new Pair();longMediumGapDirection=new CurrencyStrengthRankGapDirectionInfo();mediumShortGapDirection=new CurrencyStrengthRankGapDirectionInfo();}
'''
        for name in ('hasValidRanks', 'isAvailable', 'isExactM5Bar', 'hasValidMediumShortRanks', 'isExactMediumShortM5Bar'):
            source += wrap(info, name, 'bool ' + name + '()')
        for name in ('getLongMediumRankDifference', 'getMediumShortRankDifference'):
            source += wrap(info, name, 'int ' + name + '()')
        source += wrap(info, 'hasMediumShortRanksAt', 'bool hasMediumShortRanksAt(long fromTargetM5BarTime)')
        source += wrap(info, 'isDirectionAligned', 'bool isDirectionAligned(bool fromIsBuy)')
        source += wrap(info, 'isMediumShortDirectionAligned', 'bool isMediumShortDirectionAligned(bool fromIsBuy)')
        source += r'''
}
public class CurrentProvider : Api {
 public int status=CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND;public Pair pair=new Pair();public long offset;
 public void load(object context,long target,CurrencyStrengthExecutionInfo result,bool mediumShortOnly){if(mediumShortOnly!=(_Period==PERIOD_M1))throw new Exception("wrong rank period");result.status=status;result.pairRankInfo=pair;pair.m5BarTime=target+offset;}
}
public class GapProvider {
 public int calls,direction;public bool waiting;
 public void load(CurrencyStrengthExecutionInfo info,CurrencyStrengthRankGapDirectionInfo first){
  throw new Exception("Monitor needs both periods");
 }
 public void load(CurrencyStrengthExecutionInfo info,CurrencyStrengthRankGapDirectionInfo first,CurrencyStrengthRankGapDirectionInfo second){
  calls++;first.enabled=second.enabled=true;first.waiting=second.waiting=waiting;
  first.direction=second.direction=direction;first.targetM5BarTime=second.targetM5BarTime=info.targetM5BarTime;
 }
}
public static class CurrencyStrengthGapDirectionUpdater {
'''
        updater = MONITOR.parent / 'ZigZagElliot/Strength/CurrencyStrengthGapDirectionUpdater.mqh'
        source += wrap(updater, 'prepareGapDirection',
                       'static void prepareGapDirection(CurrencyStrengthRankGapDirectionInfo fromResult,bool fromRequired,long fromTargetM5BarTime)')
        source += wrap(updater, 'loadDirections',
                       'static void loadDirections(CurrencyStrengthExecutionInfo fromInfo,GapProvider fromProvider,bool fromMediumShortRequired)')
        source += r'''
}
public class Provider : Api {
 public CurrentProvider executionProvider=new CurrentProvider();public GapProvider gapProvider=new GapProvider();public object marketContext=new object();
'''
        source += wrap(MONITOR / 'Evaluation/ZigZagElliotMonitorStrengthProvider.mqh', 'load',
                       'bool load(long fromTargetM5BarTime,CurrencyStrengthExecutionInfo fromInfo)')
        source += '''}
public class Details : Api {public string reason;public bool longMediumPullback;
'''
        source += wrap(MONITOR / 'Evaluation/ZigZagElliotMonitorEntryDetails.mqh', 'checkStrength',
                       'bool checkStrength(CurrencyStrengthExecutionInfo fromInfo)')
        source += r'''
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var provider=new Provider();var info=new CurrencyStrengthExecutionInfo();var details=new Details();
  foreach(bool buy in new[]{true,false}) foreach(int direction in new[]{-1,0,1}) foreach(bool waiting in new[]{true,false}){
   var pair=provider.executionProvider.pair;
   pair.baseLongMediumTermAverageRank=pair.baseMediumShortTermAverageRank=buy?1:2;
   pair.quoteLongMediumTermAverageRank=pair.quoteMediumShortTermAverageRank=buy?2:1;
   provider.gapProvider.direction=direction;provider.gapProvider.waiting=waiting;
   Check(provider.load(3600,info),"valid current ranks must not wait for history");
   Check(details.checkStrength(info),"aligned ranks pass regardless of opposite/unknown/waiting history");
   Check(!info.longMediumGapDirectionFilterEnabled && !info.mediumShortGapDirectionFilterEnabled,"final strategy receives disabled gap filters");
   Check(!details.longMediumPullback && info.longMediumGapDirection.direction==direction && info.mediumShortGapDirection.waiting==waiting,"history retained only for reference");
  }
  provider.gapProvider=null;Check(provider.load(3600,info),"missing optional history provider does not block ranks");
  provider.executionProvider.pair.baseLongMediumTermAverageRank=0;
  Check(provider.load(3600,info) && details.checkStrength(info),"missing long-medium rank does not block M1");
  foreach(int rank in new[]{-1,0,1,2,8,9}){
   provider.executionProvider.pair.baseLongMediumTermAverageRank=rank;
   Check(provider.load(3600,info) && details.checkStrength(info),"long-medium tied/opposite/missing is reference only");
  }
  provider.executionProvider.pair.baseMediumShortTermAverageRank=0;
  Check(!provider.load(3600,info) && !details.checkStrength(info),"missing medium-short rank rejected");
  provider.executionProvider.pair.baseMediumShortTermAverageRank=provider.executionProvider.pair.quoteMediumShortTermAverageRank;
  Check(provider.load(3600,info) && !details.checkStrength(info),"medium-short tie is a decision, not waiting for data");
  provider.executionProvider.pair.baseMediumShortTermAverageRank=2;
  provider.executionProvider.pair.baseLongMediumTermAverageRank=2;
  provider.executionProvider.offset=-300;
  Check(!provider.load(3600,info) && !details.checkStrength(info),"stale current ranks rejected");
  provider.executionProvider.offset=300;
  Check(!provider.load(3600,info),"future current ranks rejected");
  provider.executionProvider.offset=0;provider.executionProvider.status=2;
  Check(!provider.load(3600,info),"current DB error still blocks");
  provider.executionProvider.status=1;
  provider.executionProvider.pair.baseMediumShortTermAverageRank=1;
  Check(provider.load(3600,info) && !details.checkStrength(info),"zero rank difference rejected");
  provider.executionProvider.pair.quoteMediumShortTermAverageRank=3;
  Check(provider.load(3600,info) && details.checkStrength(info),"opposite long-medium direction is reference only");
  Check(!provider.load(3601,info) && !provider.load(0,info),"invalid target rejected");
  Api._Period=Api.PERIOD_M5;
  Check(provider.load(3600,info) && !details.checkStrength(info),"M5 rejects opposing rank directions");
  provider.executionProvider.pair.baseLongMediumTermAverageRank=0;
  Check(!provider.load(3600,info),"M5 waits for missing long-medium ranks");
  provider.executionProvider.pair.baseLongMediumTermAverageRank=1;
  Check(provider.load(3600,info) && !details.checkStrength(info),"M5 rejects tied long-medium ranks");
  provider.executionProvider.pair.quoteLongMediumTermAverageRank=2;
  Check(provider.load(3600,info) && details.checkStrength(info),"M5 accepts both aligned ranks");
  provider.executionProvider.offset=-300;Check(!provider.load(3600,info),"M5 rejects stale ranks");
  provider.executionProvider=null;Check(!provider.load(3600,info),"missing current provider rejected");
  return "PASS monitor current-rank policy";
 }
}
'''
        source += m5_bar_time_fixture()
        self.assertIn('PASS monitor current-rank policy', run_csharp(source, '[Fixture]::Run()'))

    def test_monitor_defaults_and_initialization_disable_gap_filter(self):
        config = (MONITOR / 'ZigZagElliotMonitorConfig.mqh').read_text(encoding='utf-8-sig')
        evaluator = (MONITOR / 'Evaluation/ZigZagElliotMonitorEvaluator.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('ZigZagElliotTimeFramePolicy::applyEntryInputs(this.entryConfig, _Period, true, true, true)', config)
        self.assertIn('ZigZagElliotTimeFramePolicy::apply(this.entryConfig, _Period, true, true, true, 1)', config)
        self.assertIn('!fromConfig.entryConfig.m5D1ToM5EntryPolicyEnabled', method(evaluator, 'initialize'))
        self.assertIn('!fromConfig.entryConfig.useIndicatorDirectionCorrection', method(evaluator, 'initialize'))
        self.assertIn('m1CurrencyStrengthGapDirectionMode = M1_CURRENCY_STRENGTH_GAP_OFF', config)
        self.assertIn('!= M1_CURRENCY_STRENGTH_GAP_OFF', method(evaluator, 'initialize'))
        details = (MONITOR / 'Evaluation/ZigZagElliotMonitorEntryDetails.mqh').read_text(encoding='utf-8-sig')
        self.assertRegex(method(details, 'getJudgeReason'),
                         r'case MTF3IN3_JUDGE_EMA200:\s*return "H1 EMA200方向未達・取得不可";')

    def test_correction_marker_includes_d1_but_not_m5_or_m1(self):
        snapshot = (MONITOR / 'Snapshot/ZigZagElliotMonitorDirectionSnapshot.mqh').read_text(encoding='utf-8-sig')
        expression = re.search(r'bool corrected = ([^;]+);', method(snapshot, 'capture'))[1]
        expression = syntax(expression)
        waves = (MONITOR / 'Snapshot/ZigZagElliotMonitorWaveSnapshot.mqh').read_text(encoding='utf-8-sig')
        waves = waves.split('struct ZigZagElliotMonitorWaveSnapshot {')[1]
        reset = syntax(method(waves, 'reset'))
        capture = syntax(method(waves, 'capture')).replace('ENUM_TIMEFRAMES', 'int')
        rules = ROOT / 'Include/Mstng/Common/AlertCorrectionTimeFrame.mqh'
        source = '''
using System;
public class AlertCorrectionTimeFrame : Fixture {
''' + wrap(rules, 'isAllowed', 'static bool isAllowed(int fromCurrentTimeFrame,int fromCorrectionTimeFrame)') + '''
''' + wrap(rules, 'isPair', 'static bool isPair(int fromCurrent,int fromFirst,int fromSecond)') + '''
}
public class Analysis {
 public int secondCorrectionTimeFrame;
 public int getElliot(int frame){return frame;}
}
public class Wave {public int value;public void reset(){value=0;} public void capture(int frame){value=frame;}}
public class Snapshot:Fixture {
 public int correctionTimeFrame,secondCorrectionTimeFrame,targetBarTime;
 public bool adopted,analyzed;
 public Wave upper=new Wave(),current=new Wave();
 void reset(){''' + reset + '''}
 public void capture(Analysis fromAnalysis,int fromTargetBarTime,int fromCorrectionTimeFrame){''' + capture + '''}
}
public class Fixture {
 public const int PERIOD_CURRENT=0,PERIOD_D1=16408,PERIOD_H4=16388,PERIOD_H1=16385,PERIOD_M15=15,PERIOD_M5=5,PERIOD_M1=1;
 public static int _Period=PERIOD_M1;
 static bool Marked(int timeFrame,int fromCorrectionTimeFrame,int fromSecondCorrectionTimeFrame=0) { return ''' + expression + '''; }
 public static string Run() {
  foreach(int period in new[]{PERIOD_M1,PERIOD_M5}) {
  _Period=period;
  foreach(int frame in new[]{PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15}) {
   if(!Marked(frame,frame) || Marked(frame,PERIOD_M1)) throw new Exception("adopted higher correction marker");
  }
  var snapshot=new Snapshot();
  int[] frames={PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1};
  for(int i=0;i<4;i++)for(int j=i+1;j<4;j++){
   snapshot.capture(new Analysis{secondCorrectionTimeFrame=frames[j]},60,frames[i]);
   if(snapshot.upper.value!=(period==PERIOD_M1?5:15) || snapshot.current.value!=period)throw new Exception("wave pair");
   foreach(int frame in frames){
    if(Marked(frame,snapshot.correctionTimeFrame,snapshot.secondCorrectionTimeFrame)!=(frame==frames[i]||frame==frames[j]))
      throw new Exception("adopted pair markers");
   }
   snapshot.capture(new Analysis(),120,frames[i]);
   if(snapshot.secondCorrectionTimeFrame!=0 || snapshot.correctionTimeFrame!=frames[i])throw new Exception("stale second");
   snapshot.capture(null,180,0);
   if(snapshot.adopted || snapshot.secondCorrectionTimeFrame!=0 || snapshot.correctionTimeFrame!=0)throw new Exception("stale rejection");
  }
  if(Marked(PERIOD_M5,PERIOD_M5) || Marked(PERIOD_M1,PERIOD_M1)) throw new Exception("lower frame cannot be corrected");
  }
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
