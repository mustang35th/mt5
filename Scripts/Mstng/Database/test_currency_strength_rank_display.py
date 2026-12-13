"""Exercise normal ZigZagElliot rank display transitions with a fallible drawer."""
import re
import unittest

from test_elliot_panel import syntax
from test_m5_observation_history_reader import ROOT, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def fixture():
    state = (DIRECTORY / 'CurrencyStrengthRankDisplayState.mqh').read_text(encoding='utf-8-sig')
    controller = (DIRECTORY / 'CurrencyStrengthPairRankController.mqh').read_text(encoding='utf-8-sig')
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
 public long targetM5BarTime;
 public string sourceMode;
 public bool longMediumGapDirectionFilterEnabled, mediumShortGapDirectionFilterEnabled;
 public CurrencyStrengthRankGapDirectionInfo longMediumGapDirection, mediumShortGapDirection;
}
public class State {
""" + syntax(state) + """
}
public class Fixture {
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
    source = source.replace('ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS', 'int')
    for name, value in [('ERROR', -1), ('NOT_QUERIED', 0), ('FOUND', 3)]:
        source = source.replace('CURRENCY_STRENGTH_EXECUTION_STATUS_' + name, str(value))
    return source + """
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
    def test_draw_retry_and_recovery(self):
        self.assertIn('PASS rank', run_csharp(fixture(), '(New-Object Fixture).Run()'))
