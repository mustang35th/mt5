"""Execute the production Run-condition formatter through MQL API adapters."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, class_fixture, method, run_csharp

DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliotAlertHistory'


class SavedConditionTests(unittest.TestCase):
    def test_saved_values_missing_duplicate_and_unknown_settings(self):
        source = class_fixture(
            (DIRECTORY / 'ZigZagElliotAlertHistoryConditions.mqh').read_text(encoding='utf-8-sig'),
            'ZigZagElliotAlertHistoryConditions')
        source = source.replace('string parts[];', 'string[] parts;')
        source = source.replace("StringSplit(fromInputText, '|', parts)",
                                "StringSplit(fromInputText, '|', out parts)")
        api = r'''
using System;
public class MqlApi {
 public static int StringSplit(string text,char separator,out string[] parts){
  parts=text.Split(separator);return parts.Length;
 }
 public static int StringFind(string text,string target){return text.IndexOf(target,StringComparison.Ordinal);}
 public static int StringLen(string text){return text.Length;}
 public static string StringSubstr(string text,int start){return text.Substring(start);}
}
public class Check : ZigZagElliotAlertHistoryConditions {
 static void Equal(string expected,string actual){
  if(expected!=actual)throw new Exception("Expected "+expected+" actual "+actual);
 }
 static void Contains(string text,string expected){
  if(!text.Contains(expected))throw new Exception("Missing "+expected+" in "+text);
 }
 public static string Run(){
  Equal("未記録",getValue("", "m5Ema200ConfirmationMode"));
  Equal("未記録",getValue("xm5Ema200ConfirmationMode=H1_ONLY|m5Ema200ConfirmationModeExtra=NONE", "m5Ema200ConfirmationMode"));
  Equal("未記録",getValue("m5Ema200ConfirmationMode=", "m5Ema200ConfirmationMode"));
  Equal("保存値不正（重複）",getValue("key=1|key=1", "key"));
  Equal("保存値不正（重複）",getValue("key=|key=0", "key"));
  Equal("a=b",getValue("key=a=b", "key"));
  foreach(string value in new[]{"true","1"})Equal("ON",flag("key="+value,"key"));
  foreach(string value in new[]{"false","0"})Equal("OFF",flag("key="+value,"key"));
  Equal("未対応（invalid）",flag("key=invalid","key"));
  string current="m5MainWaveCondition=M15_1_OR_3_OR_5_AND_M5_1_OR_3_OR_5"
   +"|m5DirectionCorrectionCondition=D1_OR_H4_OR_H1_OR_M15_ONE"
   +"|m5Ema200ConfirmationMode=H1_ONLY|currencyStrengthEnabled=true"
   +"|currencyStrengthEntryFilterEnabled=false|m5LongMediumStrengthCondition=DIRECTION_ONLY"
   +"|m5MediumShortStrengthCondition=DIRECTION_ONLY|m5StrengthGapDirectionRequired=false"
   +"|m5Wave3FibonacciExpansionLimitEnabled=false|h1DisplayWaveEntryLimitEnabled=true";
  string result=formatM5(current);
  if(result.Contains("H1親波の値幅制限"))throw new Exception("legacy Run");
  string latest=formatM5(current.Replace("H1_ONLY","H1_H4")+"|m5H1RangeFilterEnabled=true|m5H1RangeFilterMode=H1_RANGE_WARNING_P75");
  Contains(latest,"EMA200方向：H1・H4とも一致必須");
  Contains(latest,"H1親波の値幅制限：ON / P75");
  Contains(result,"波動：M15・M5が各第1・3・5波");
  Contains(result,"D1波動方向：未記録");
  Contains(formatM5(current+"|m5D1WaveDirectionCondition=ADOPTED_WAVE_MATCH_ENTRY"),"D1波動方向：採用波動が買い▲・売り▼");
  Contains(formatM5("m5D1WaveDirectionCondition=FUTURE"),"D1波動方向：未対応（FUTURE）");
  Contains(result,"上位足補正：D1・H4・H1・M15の逆方向1足まで");
  Contains(result,"EMA200方向：H1のみ一致必須");
  Contains(result,"通貨強弱利用：ON / ENTRY条件：OFF");
  Contains(result,"長中期：売買方向の一致のみ");
  Contains(result,"中短期：売買方向の一致のみ");
  Contains(result,"順位差の増減条件：OFF");
  Contains(result,"M5第3波FE上限制限：OFF");
  Contains(result,"H1表示波の回数制限：ON");
  Contains(result,"GMMA条件：未記録");
  Contains(formatM5("m5Ema200ConfirmationMode=NONE"),"EMA200方向：条件に使用しない");
  Contains(formatM5("m5Ema200ConfirmationMode=FUTURE"),"EMA200方向：未対応（FUTURE）");
  Contains(formatM5("m5Ema200ConfirmationMode=NONE|m5Ema200ConfirmationMode=H1_ONLY"),"EMA200方向：保存値不正（重複）");
  Contains(formatM5("m1GmmaCondition=M5_CONFIRMED_AND_M1_TREND_CROSS_2"),"GMMA条件：未記録");
  foreach(string row in formatM5("").Split('\n'))Contains(row,"未記録");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(api + source, '[Check]::Run()'))

    def test_panel_uses_selected_snapshot_and_clears_unavailable_selection(self):
        controller = (DIRECTORY / 'ZigZagElliotAlertHistoryController.mqh').read_text(encoding='utf-8-sig')
        draw = method(controller, 'drawConditions')
        self.assertIn('formatM5(this.snapshot.run.inputText)', draw)
        self.assertIn('this.snapshot.run.strategyVersion', draw)
        self.assertIn('!this.snapshotLoaded', draw)
        self.assertIn('ObjectsDeleteAll(this.chartId, this.prefix + "Ui-Conditions-")', draw)
        self.assertNotIn('this.config.', draw)
        self.assertIn('this.drawConditions()', method(controller, 'render'))


if __name__ == '__main__':
    unittest.main()
