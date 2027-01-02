"""Run Monitor's production strength gates with DB/history API substitutes."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax
from Common.test_m5_observation_history_reader import entry_ranks_fixture, m5_bar_time_fixture

MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def wrap(path, name, signature):
    body = syntax(method(path.read_text(encoding='utf-8-sig'), name))
    body = re.sub(r'CurrencyStrengthRankGapDirectionInfo (\w+);',
                  r'CurrencyStrengthRankGapDirectionInfo \1 = new CurrencyStrengthRankGapDirectionInfo();', body)
    return 'public ' + signature + '{' + body + '}\n'


class MonitorPolicyTests(unittest.TestCase):
    def test_decision_log_is_opt_in_and_compares_confirmed_results(self):
        alert = MONITOR.parent / 'ZigZagElliot/Alert'
        for name in ('ZigZagElliot', 'ZigZagElliotMonitor'):
            indicator = (ROOT / 'Indicators' / (name + '.mq5')).read_text(encoding='utf-8-sig')
            self.assertIn('bool decisionLogEnabled = false;', indicator)
            self.assertIn('.decisionLogEnabled = decisionLogEnabled;', indicator)
        normal = method((alert / 'Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig'), 'evaluateSignal')
        monitor = method((MONITOR / 'Evaluation/ZigZagElliotMonitorAnalysisRunner.mqh').read_text(
            encoding='utf-8-sig'), 'evaluateAnalysis')
        for body, source in [(normal, 'Indicator'), (monitor, 'Monitor')]:
            self.assertLess(body.index('.decisionLogEnabled)'), body.index('ZigZagElliotDecisionLog::write("' + source + '"'))
        self.assertLess(monitor.index('::applySignalCount('), monitor.index('ZigZagElliotDecisionLog::write('))
        self.assertIn('fromResult.details.signalCount, fromResult.status == ZIGZAG_MONITOR_ENTRY', monitor)
        self.assertIn('fromJudgment.result.signalCount, fromJudgment.result.isEntry', normal)
        log = method((alert / 'ZigZagElliotDecisionLog.mqh').read_text(encoding='utf-8-sig'), 'write')
        self.assertIn('frame != PERIOD_M1 && frame != PERIOD_M5', log)
        self.assertIn('fromJudgment.pending || Util::isStrategyTester()', log)
        self.assertEqual(re.findall(r'(\w+)=\[?%', log), [
            'source', 'symbol', 'frame', 'barSrv', 'nowSrv', 'signalSrv', 'buy', 'step', 'correction', 'second',
            'rankM5', 'longMedium', 'mediumShort', 'spread', 'h1', 'h1Mode', 'h1Pips', 'reject', 'reason',
            'judge', 'count', 'rawEntry', 'entry', 'result'])

    def test_wave_snapshot_keeps_panel_values_and_resets_missing_monitor_labels(self):
        wave = ROOT / 'Include/Mstng/Draw/Panel/Adapter/ElliotWaveSnapshot.mqh'
        capture = wrap(wave, 'capture', 'void capture(Elliot fromElliot)')
        capture = capture.replace('Wave *wave', 'Wave wave').replace('ZigZagPoint *point', 'ZigZagPoint point')
        source = '''
using System;
public class Wave { public bool isUptrend=true,isConfirmed=true; }
public class ZigZagPoint { public string elliotLabel="3",subElliotLabel="i"; public bool isAddedPoint=true; public long barTime=600; }
public class Elliot {
 public Wave wave=new Wave(); public ZigZagPoint point=new ZigZagPoint();
 public Wave getLatestWave(){return wave;}
 public ZigZagPoint getLatestPoint(){return point;}
}
public class Fixture {
 bool available,isUptrend,confirmed,addedPoint; string mainLabel,subLabel; long pointTime;
''' + capture + wrap(wave, 'reset', 'void reset()') + wrap(
            wave, 'captureValues', 'void captureValues(Wave fromWave,ZigZagPoint fromPoint)') + '''
 public static string Run() {
  var snapshot=new Fixture();var original=new Elliot();
  snapshot.capture(original);
  original.point.elliotLabel="";original.wave.isConfirmed=false;
  if(!snapshot.available || !snapshot.confirmed || snapshot.mainLabel!="3" || snapshot.pointTime!=600)
   throw new Exception("snapshot must own the values");
  snapshot.capture(original);
  if(snapshot.available || snapshot.mainLabel!="" || snapshot.subLabel!="" || snapshot.pointTime!=0)
   throw new Exception("blank Monitor wave must reset previous values");
  snapshot.captureValues(original.wave,original.point);
  if(!snapshot.available || snapshot.mainLabel!="" || snapshot.subLabel!="i" || !snapshot.isUptrend || !snapshot.addedPoint)
   throw new Exception("panel retains available data");
  snapshot.capture(null);
  if(snapshot.available || snapshot.isUptrend || snapshot.addedPoint)throw new Exception("missing analysis");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(source, '[Fixture]::Run()'))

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
        for name in ('hasValidRanks', 'hasValidLongMediumRanks', 'isExactLongMediumM5Bar', 'isAvailable', 'isExactM5Bar', 'hasValidMediumShortRanks', 'isExactMediumShortM5Bar'):
            source += wrap(info, name, 'bool ' + name + '()')
        for name in ('getLongMediumRankDifference', 'getMediumShortRankDifference'):
            source += wrap(info, name, 'int ' + name + '()')
        source += wrap(info, 'hasMediumShortRanksAt', 'bool hasMediumShortRanksAt(long fromTargetM5BarTime)')
        source += wrap(info, 'isDirectionAligned', 'bool isDirectionAligned(bool fromIsBuy)')
        source += wrap(info, 'isMediumShortDirectionAligned', 'bool isMediumShortDirectionAligned(bool fromIsBuy)')
        source += r'''
}
''' + entry_ranks_fixture(target=True) + r'''
public class CurrentProvider : Api {
 public int status=CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND;public Pair pair=new Pair();public long offset;
 public void load(object context,long target,CurrencyStrengthExecutionInfo result,bool mediumShortOnly,bool longOnly,bool retry){if(longOnly || retry!=(_Period==PERIOD_M5) || mediumShortOnly!=(_Period==PERIOD_M1))throw new Exception("wrong rank period");result.status=status;result.pairRankInfo=pair;pair.m5BarTime=target+offset;}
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
        source += '}'
        ranks = MONITOR.parent / 'ZigZagElliot/Strength/ZigZagElliotEntryRanks.mqh'
        source += 'public class LogRanks : Api {'
        source += wrap(ranks, 'tryDifference', 'static bool tryDifference(Pair fromPair,bool fromLongMedium,ref int toDifference)')
        source += wrap(ranks, 'differenceText', 'static string differenceText(CurrencyStrengthExecutionInfo fromInfo,bool fromLongMedium)').replace(
            'fromLongMedium, difference)', 'fromLongMedium, ref difference)').replace('IntegerToString(', 'Convert.ToString(')
        source += '}'
        for frame in ('M1', 'M5'):
            strategy = ROOT / ('Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3' + frame + 'Indicator.mqh')
            source += 'public class ' + frame + ' : Api {public bool isBuy;'
            for name in ('isCurrencyStrengthDataAvailable', 'isCurrencyStrengthDirectionConditionMatched'):
                source += wrap(strategy, name, 'bool ' + name + '(CurrencyStrengthExecutionInfo fromExecutionInfo)')
            source += '}'
        source += r'''
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var provider=new Provider();var info=new CurrencyStrengthExecutionInfo();var details=new Details();
  foreach(int frame in new[]{1,5})foreach(int longRank in new[]{0,1,3,5})foreach(int shortRank in new[]{0,1,3,5}){
   Api._Period=frame;
   var ranks=provider.executionProvider.pair;
   ranks.baseLongMediumTermAverageRank=longRank;ranks.baseMediumShortTermAverageRank=shortRank;
   ranks.quoteLongMediumTermAverageRank=ranks.quoteMediumShortTermAverageRank=3;
   bool ready=provider.load(3600,info);
   var m1=new M1();var m5=new M5();
   Check(ready==(frame==1?m1.isCurrencyStrengthDataAvailable(info):m5.isCurrencyStrengthDataAvailable(info)),"rank readiness");
   Check(LogRanks.differenceText(info,false)==(shortRank==0?"NA":(3-shortRank).ToString()),"medium-short gap");
   Check(LogRanks.differenceText(info,true)==(longRank==0?"NA":(3-longRank).ToString()),"long-medium gap");
   bool accepted=false;
   foreach(bool buy in new[]{true,false}){
    m1.isBuy=m5.isBuy=buy;
    bool normal=ready && (frame==1?m1.isCurrencyStrengthDirectionConditionMatched(info):m5.isCurrencyStrengthDirectionConditionMatched(info));
    bool expected=shortRank>0 && (buy?shortRank<3:shortRank>3) && (frame==1 || (longRank>0 && (buy?longRank<3:longRank>3)));
    Check(normal==expected && normal==(ready && ZigZagElliotEntryRanks.aligned(info,frame,buy)),"direction parity");
    accepted|=normal;
   }
   Check(details.checkStrength(info)==accepted,"monitor prefilter parity");
  }
  Api._Period=1;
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
        self.assertIn('ZigZagElliotTimeFramePolicy::apply(this.entryConfig, _Period, ZZE_DEFAULT_M1_STRENGTH_FILTER, '
                      'ZZE_DEFAULT_M5_STRENGTH_FILTER, true, ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE)', ' '.join(config.split()))
        policy = MONITOR.parent / 'ZigZagElliot/Alert/Policy'
        defaults = (policy / 'ZigZagElliotTimeFramePolicy.mqh').read_text(encoding='utf-8-sig')
        normal = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        for name, value in [('M1_STRENGTH_FILTER', 'true'), ('M5_STRENGTH_FILTER', 'true'),
                            ('M1_CORRECTION', 'true'), ('H1_WAVE_LIMIT', 'false'), ('M5_MIN_RANK_DIFFERENCE', '1')]:
            key = 'ZZE_DEFAULT_' + name
            self.assertIn(key, normal)
            self.assertIn(key, config)
            self.assertRegex(defaults, key + r'\s+(?:= )?' + value + r'\b')
        self.assertIn('!fromConfig.entryConfig.m5D1ToM5EntryPolicyEnabled', method(evaluator, 'initialize'))
        self.assertIn('!fromConfig.entryConfig.useIndicatorDirectionCorrection', method(evaluator, 'initialize'))
        self.assertIn('m1CurrencyStrengthGapDirectionMode = M1_CURRENCY_STRENGTH_GAP_OFF', config)
        self.assertIn('!= M1_CURRENCY_STRENGTH_GAP_OFF', method(evaluator, 'initialize'))
        details = (MONITOR / 'Evaluation/ZigZagElliotMonitorEntryDetails.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('ZigZagElliotEntryText::reason(_Period, this.judgeStep)', method(details, 'getJudgeReason'))
        text = (policy / 'ZigZagElliotEntryText.mqh').read_text(encoding='utf-8-sig')
        self.assertRegex(method(text, 'reason'),
                         r'case MTF3IN3_JUDGE_EMA200:\s*return "H1 EMA200方向未達・取得不可";')

    def test_correction_marker_includes_d1_but_not_m5_or_m1(self):
        snapshot = (MONITOR / 'Snapshot/ZigZagElliotMonitorDirectionSnapshot.mqh').read_text(encoding='utf-8-sig')
        expression = re.search(r'bool corrected = ([^;]+);', method(snapshot, 'capture'))[1]
        expression = syntax(expression)
        waves = (MONITOR / 'Snapshot/ZigZagElliotMonitorWaveSnapshot.mqh').read_text(encoding='utf-8-sig')
        waves = waves.split('struct ZigZagElliotMonitorWaveSnapshot {')[1]
        reset = syntax(method(waves, 'reset'))
        capture = syntax(method(waves, 'capture')).replace('ENUM_TIMEFRAMES', 'int')
        text = MONITOR.parent / 'ZigZagElliot/Alert/Policy/ZigZagElliotEntryText.mqh'
        rules = ROOT / 'Include/Mstng/Common/AlertCorrectionTimeFrame.mqh'
        source = '''
using System;
public class ZigZagElliotEntryText : Fixture {
''' + wrap(text, 'upperFrame', 'static int upperFrame(int fromFrame)') + '''
}
public class AlertCorrectionTimeFrame : Fixture {
''' + wrap(rules, 'isAllowed', 'static bool isAllowed(int fromCurrentTimeFrame,int fromCorrectionTimeFrame)') + '''
''' + wrap(rules, 'isPair', 'static bool isPair(int fromCurrent,int fromFirst,int fromSecond)') + '''
}
public class Analysis {
 public int getElliot(int frame){return frame;}
}
public class Wave {public int value;public void reset(){value=0;} public void capture(int frame){value=frame;}}
public class Snapshot:Fixture {
 public int correctionTimeFrame,secondCorrectionTimeFrame,targetBarTime;
 public bool adopted,analyzed;
 public Wave upper=new Wave(),current=new Wave();
 void reset(){''' + reset + '''}
 public void capture(Analysis fromAnalysis,int fromTargetBarTime,int fromCorrectionTimeFrame,int fromSecondCorrectionTimeFrame=0){''' + capture + '''}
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
   snapshot.capture(new Analysis(),60,frames[i],frames[j]);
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
