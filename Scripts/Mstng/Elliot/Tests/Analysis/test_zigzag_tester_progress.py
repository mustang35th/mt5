"""Run production progress logic with deterministic wall-clock/DB-save fixtures.

MQL syntax and the array/formatting APIs are adapted to C#. This does not
execute MT5 events or claim to verify terminal journal buffering.
"""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, class_fixture, method, run_csharp

DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'
API = r'''
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text.RegularExpressions;
public class MqlApi {
 public static string StringFormat(string format,params object[] values) {
  int index=0;
  return Regex.Replace(format,@"%I64u|%02d|%d", match=>{
   object value=values[index++];
   if(match.Value=="%02d") return Convert.ToInt32(value).ToString("D2");
   return Convert.ToString(value,CultureInfo.InvariantCulture);
  });
 }
}
public class TimeUtil {
 public static string formatYyyymmddhhmiss(long value) {
  return new DateTime(1970,1,1).AddSeconds(value).ToString("yyyy/MM/dd HH:mm:ss");
 }
}
public class CArrayLong {
 public static bool failAdd;
 List<long> values=new List<long>();
 public void Clear(){values.Clear();}
 public int SearchLinear(long value){return values.IndexOf(value);}
 public bool Add(long value){if(failAdd)return false;values.Add(value);return true;}
 public int Total(){return values.Count;}
}
'''


def progress_fixture():
    progress = (DIRECTORY / 'Tester/ZigZagElliotTesterProgress.mqh').read_text(encoding='utf-8-sig')
    counter = (DIRECTORY / 'Tester/ZigZagElliotTesterAlertCounter.mqh').read_text(encoding='utf-8-sig')
    production = class_fixture(counter, 'ZigZagElliotTesterAlertCounter')
    production += class_fixture(progress, 'ZigZagElliotTesterProgress').replace(
        'ZigZagElliotTesterAlertCounter alertCounter;', 'ZigZagElliotTesterAlertCounter alertCounter=new ZigZagElliotTesterAlertCounter();')
    return production.replace('CArrayLong savedIds;', 'CArrayLong savedIds = new CArrayLong();')


class TesterProgressTests(unittest.TestCase):
    def test_clock_boundaries_phases_and_saved_counts(self):
        production = progress_fixture()
        fixture = API + production + r'''
public class Test {
 static int count;
 static void Check(bool value,string message){count++;if(!value)throw new Exception(message);}
 public static string Run(){
  ZigZagElliotTesterProgress progress=new ZigZagElliotTesterProgress();
  Check(progress.update(0,10,0,true,"","準備率=19%")=="","disabled default");
  progress.reset(true,1000,1000,true);
  string text=progress.update(1000,100,0,true,"","準備率=19%");
  Check(text.Contains("[進捗] 履歴準備中")&&text.Contains("準備率=19%"),"initial warmup");
  Check(text.Contains("最終処理済=未取得")&&text.Contains("保存Alert=0"),"no invented completion");
  Check(progress.update(60999,999,0,true,"","準備率=99%")=="","simulated time and percentage do not bypass interval");
  text=progress.update(61000,999,0,true,"","準備率=99%");
  Check(text.Contains("実経過=0:01:00"),"exact sixty-second boundary");
  text=progress.update(61001,999,999,false,"","");
  Check(text.Contains("保存開始前の分析"),"warmup finished before save start");
  text=progress.update(61002,1000,1000,false,"","");
  Check(text.Contains("検証期間")&&!text.Contains("保存開始前"),"save-start equality");
  Check(progress.recordSavedAlert(11,true),"save entry");
  Check(progress.recordSavedAlert(11,true),"duplicate entry");
  Check(progress.recordSavedAlert(13,false),"save nonentry");
  Check(progress.recordSavedAlert(12,true),"out-of-order distinct ID");
  Check(progress.recordSavedAlert(0,true)&&progress.recordSavedAlert(-1,true),"invalid ID ignored");
  Check(progress.update(61003,1300,1300,false,"","")=="","count changes do not flood log");
  text=progress.update(61004,1300,1000,false,"分析再試行","");
  Check(text.Contains("データ待ち: 分析再試行")&&text.Contains("保存Alert=3 | 保存ENTRY=2"),"waiting transition and distinct counts");
  Check(progress.update(121003,1500,1000,false,"分析再試行","")=="","waiting interval");
  Check(progress.update(121004,1500,1000,false,"分析再試行","")!="","waiting heartbeat");
  Check(progress.update(121005,1500,1500,false,"","").Contains("検証期間"),"recovery logged immediately");
  CArrayLong.failAdd=true;
  Check(!progress.recordSavedAlert(14,true),"allocation failure visible");
  CArrayLong.failAdd=false;
  text=progress.update(181005,1600,1600,false,"","");
  Check(text.Contains("保存Alert=3 | 保存ENTRY=2"),"failed allocation not counted");
  Check(progress.recordSavedAlert(14,true) && progress.recordSavedAlert(13,true),"retry failed ID and repeat existing nonentry");
  text=progress.update(241005,1600,1600,false,"","");
  Check(text.Contains("保存Alert=4 | 保存ENTRY=3"),"successful retry counted once and original entry flag retained");
  progress.reset(true,0,0,false);
  progress.recordSavedAlert(1,true);
  text=progress.update(3600000,100,100,false,"","");
  Check(text.Contains("検証期間")&&text.Contains("DB保存=OFF")&&!text.Contains("保存Alert="),"DB off distinct from zero");
  Check(text.Contains("実経過=1:00:00"),"elapsed hours");
  progress.reset(true,0,0,true);
  text=progress.update(0,100,100,false,"","");
  Check(text.Contains("保存開始=制限なし")&&text.Contains("保存Alert=0 | 保存ENTRY=0"),"reset counts and unrestricted save start");
  progress.reset(true,5000,1000,true);
  text=progress.update(10000,100,0,true,"価格履歴待ち","準備率=19%");
  Check(text=="[進捗] 履歴準備中 | 処理日時=1970/01/01 00:01:40 SRV | 最終処理済=未取得 SRV | 実経過=0:00:05 | 準備率=19% | 保存開始=1970/01/01 00:16:40 SRV | 保存Alert=0 | 保存ENTRY=0","full progress line");
  Check(progress.update(10001,200,0,true,"変化","準備率=25%")=="","warmup ignores waiting reason");
  Check(progress.update(2000,200,0,true,"","").Contains("実経過=0:00:00"),"clock rollback reports and clamps elapsed time");
  Check(progress.update(61999,200,0,true,"","")=="","interval restarts after rollback");
  progress.reset(false,0,0,true);
  progress.recordSavedAlert(2,true);
  Check(progress.update(100000,100,100,false,"","")=="","normal chart stays silent");
  return "PASS "+count+" progress assertions";
 }
}
'''
        self.assertRegex(run_csharp(fixture, '[Test]::Run()\n'), r'PASS \d+ progress assertions')

    def test_progress_reason_preserves_existing_status_and_skips_unneeded_rank_checks(self):
        controller = (DIRECTORY / 'ZigZagElliotController.mqh').read_text(encoding='utf-8-sig')
        report = method((DIRECTORY / 'Timing/ElliotUpdateDiagnostics.mqh').read_text(encoding='utf-8-sig'), 'logTesterProgress')
        self.assertIn('fromBars.getLastProcessedTime(), warmingUp, reason,', report)
        reason = report[report.index('bool ranksMissing'):report.index('string message')]
        reason = reason.replace('NULL', 'null').replace('::', '.')
        reason = reason.replace('fromStrength', 'this.currencyStrengthController').replace('fromConfig', 'this.config')
        production = progress_fixture()
        fixture = API + production + r'''
public class Fixture {
 class Settings {public bool currencyStrengthEnabled,currencyStrengthEntryFilterEnabled;}
 Settings config=new Settings();
 Fixture currencyStrengthController;
 int checks;
 bool exact;
 bool hasExactEntryRanks(){checks++;return exact;}
 string resolveProgressReason(string fromReason,bool warmingUp){
''' + reason + r'''
  return reason;
 }
 public string Run(){
  for(int mask=0;mask<64;mask++){
   bool warming=(mask&1)!=0;
   string input=(mask&2)!=0 ? "再試行" : "";
   config.currencyStrengthEnabled=(mask&4)!=0;
   config.currencyStrengthEntryFilterEnabled=(mask&8)!=0;
   currencyStrengthController=(mask&16)!=0 ? this : null;
   exact=(mask&32)!=0;
   checks=0;
   string actual=resolveProgressReason(input,warming);
   bool needed=(mask&31)==28;
   string expected=needed && !exact ? "通貨強弱未取得・対象時刻不一致（当該足は判定済み）" : input;
   if(actual!=expected || checks!=(needed ? 1 : 0))throw new Exception("progress reason "+mask);
  }
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_events_and_successful_save_are_wired_without_changing_decisions(self):
        controller = (DIRECTORY / 'ZigZagElliotController.mqh').read_text(encoding='utf-8-sig')
        alert = (DIRECTORY / 'Alert/Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        executor = (DIRECTORY / 'Analysis/ElliotAnalysisExecutor.mqh').read_text(encoding='utf-8-sig')
        calculate = method(controller, 'onCalculate')
        self.assertIn('this.checkWarmup(isAnalysisDataReady)', calculate)
        self.assertIn('this.logTesterProgress("価格履歴待ち");', method(controller, 'checkWarmup'))
        self.assertIn('this.logTesterProgress(reason);', method(executor, 'recordUpdateProcessingTime'))
        factory = (DIRECTORY / 'ZigZagElliotControllerFactory.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('fromAlert.setTesterProgress(GetPointer(fromTesterProgress));', method(factory, 'createAlertController'))
        report = method((DIRECTORY / 'Timing/ElliotUpdateDiagnostics.mqh').read_text(encoding='utf-8-sig'), 'logTesterProgress')
        self.assertRegex(report, r'if\s*\(fromTimerMode\)\s*\{\s*return;')
        self.assertIn('GetTickCount64()', report)
        self.assertNotIn('Database', report)
        execute = method(alert.replace('ElliotEntryBackgroundResult execute(', 'bool execute('), 'execute')
        self.assertIn('this.executeWithResult(fromElliotAll, fromShowEntryBackground)', execute)
        result = method(alert.replace('ZigZagElliotAlertExecutionResult executeWithResult(', 'bool executeWithResult('),
                        'executeWithResult')
        self.assertIn('Mtf3In3AlertOutput::processAlert(', result)
        self.assertIn('this.databaseSession, this.testerProgress, this.logger', result)
        output = (DIRECTORY / 'Alert/Mtf3In3AlertOutput.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('fromDatabaseSession.save(fromElliotAll, fromJudgment, fromProgress);', method(output, 'processAlert'))
        session = (DIRECTORY / 'Alert/Save/Mtf3In3AlertDatabaseSession.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('this.snapshotWriter.save(', method(session, 'save'))
        self.assertIn('this.databaseContext, fromProgress)', method(session, 'save'))
        writer = (DIRECTORY / 'Alert/Save/Mtf3In3AlertSnapshotWriter.mqh').read_text(encoding='utf-8-sig')
        save = method(writer, 'save')
        self.assertRegex(save, r'if \(!this.persistSnapshot\(fromContext, snapshot\)\)\s*\{[^}]*return;\s*\}\s*this.recordProgress\(')
        self.assertRegex(method(writer, 'recordProgress'), r'if \(fromProgress != NULL\s*&& !fromProgress.recordSavedAlert')
        self.assertIn('this.testerProgress = NULL;', method(alert, 'destroy'))
        self.assertNotRegex((ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig'), r'input[^;]*testerProgress')


if __name__ == '__main__':
    unittest.main()
