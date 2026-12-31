"""Exercise the M5 H1 snapshot writer with a C# adapter and the production SQLite schema."""
from pathlib import Path
import re
import sqlite3
import sys
import unittest

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Database/Tests"))
from Common.test_m5_observation_history_reader import method, run_csharp
from Storage.test_intraday_ea_persistence import schema_sql

EA = ROOT / "Include/MstngM5Ea"
STRATEGY = (EA / "Strategy/M5EaStrategyDecision.mqh").read_text(encoding="utf-8-sig")
BUILDER = (ROOT / "Include/MstngEaCommon/Strategy/EaH1RangeSnapshotBuilder.mqh").read_text(encoding="utf-8-sig")


def snapshots():
    recorder = (ROOT / "Include/MstngEaCommon/Strategy/EaIndicatorResultRecorder.mqh").read_text(encoding="utf-8-sig")
    judgment = method(recorder, "recordJudgment").replace("EaTextUtil::appendField(", "appendField(ref ")
    judgment = judgment.replace("(int)fromSnapshot.alertResult.isAlert", "Convert.ToInt32(fromSnapshot.alertResult.isAlert)")
    body = method(BUILDER, "appendH1Snapshot").replace("ZigZagPoint *", "Point ")
    body = body.replace("ElliotParentWaveData parent;", "Parent parent = new Parent();")
    body = body.replace("ElliotParentWaveCalculator::fill", "fill")
    body = body.replace("EaTextUtil::appendField(fromText,", "appendField(ref fromText,")
    body = body.replace("EaTextUtil::snapshotNumber(", "number(")
    body = body.replace("(int)hasSubwave", "Convert.ToInt32(hasSubwave)")
    text = (ROOT / "Include/MstngEaCommon/Runtime/EaTextUtil.mqh").read_text(encoding="utf-8-sig")
    append = method(text, "appendField")
    append = "int byteCount=Encoding.UTF8.GetByteCount(fromValue);\n" + append[append.index("fromText +="):]
    fixture = r'''
using System;
using System.Globalization;
using System.Text;
public class Writer {
 class Point {
  public int elliotIndex=3,subElliotIndex=5;
  public string elliotLabel="3",subElliotLabel="v";
  public double pipsDiff=12.5;
  public Point getLatestPoint(){return this;}
  public Point getLatestWave(){return this;}
 }
 class Parent { public bool hasParentWave; public int parentIsUptrend; public double parentPipsDiff; }
 class Range {
  public bool enabled=true,hasPips=true;
  public string status="WARN",statisticsPeriod="2021/06～2026/09";
  public double threshold=105,pips=140.5;
  public int sampleCount=102,parentWaveIndex=3,waveDirection=-1;
 }
 void fill(Point wave, Parent parent){
  parent.hasParentWave=true;parent.parentIsUptrend=1;parent.parentPipsDiff=20;
 }
 const double EMPTY_VALUE=double.MaxValue;
 bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 string DoubleToString(double value,int digits){return value.ToString("F"+digits,CultureInfo.InvariantCulture);}
 string IntegerToString(int value){return value.ToString();}
 string number(double fromValue){''' + method(text, "snapshotNumber") + r'''}
 void appendField(ref string fromText,string fromName,string fromValue){''' + append + r'''}
 void write(ref string fromText,Point fromH1,bool fromEvaluated,Range fromRange){''' + body + r'''}
 class Row {
  public string reasonCode,analysisSnapshotText,entryResult;
  public bool isAlert;
  public Row alertResult {get{return this;}}
 }
 string EnumToString(string step){return step;}
 void recordJudgment(Row fromSnapshot,string fromStep){''' + judgment + r'''}
 public string Run(int scenario){
  var point=new Point();var range=new Range();
  if(scenario==1){range.enabled=range.hasPips=false;point.subElliotIndex=0;point.subElliotLabel="";}
  if(scenario==2){range.status="UNKNOWN";range.threshold=0;range.sampleCount=0;point.pipsDiff=EMPTY_VALUE;}
  if(scenario==3){range.status="CLEAR";range.pips=0;}
  string data="M5_EA_ANALYSIS_V1";
  write(ref data, point, scenario!=1, range);
  appendField(ref data,"STRENGTH_ENABLED","1");
  var row=new Row{analysisSnapshotText=data,reasonCode=scenario==1?"JUDGE_REJECTED":"STRATEGY_ENTRY",
                  isAlert=scenario>=2,entryResult=scenario==1?"":"ENTRY"};
  if(scenario!=0){
   recordJudgment(row,scenario==1?"GMMA":"PASSED");
   data=row.analysisSnapshotText;
  }
  string record="M5_EA_DECISION_V1";
  appendField(ref record,"strategy_snapshot",data);
  return record;
 }
}
'''
    return run_csharp(fixture, '0..3 | ForEach-Object { (New-Object Writer).Run($_) }').splitlines()


class M5EaH1SnapshotTests(unittest.TestCase):
    def test_adopted_analysis_saved_before_strategy_release(self):
        evaluate = method(STRATEGY, "evaluate")
        self.assertIn("strategy.getEntryH1Range()", evaluate)
        record = evaluate.index("EaIndicatorResultRecorder::recordJudgment(")
        self.assertLess(evaluate.index("EaStrategyDecisionResult::apply("), record)
        self.assertLess(record, evaluate.index("evaluator.release();"))
        self.assertIn("if (this.useIndicator)", evaluate[evaluate.index("EaStrategyDecisionResult::apply("):record])
        self.assertIn("judgment.getElliot(PERIOD_H1)", evaluate)
        self.assertLess(evaluate.index("EaH1RangeSnapshotBuilder::appendH1Snapshot("), evaluate.index("evaluator.release();"))
        builder = (EA / "Runtime/M5EaDecisionBuilder.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('EaDecisionAudit::seal(fromDecision, "M5_EA_DECISION_V1", fromDigits, fromDiagnostics)',
                      method(builder, "seal"))
        audit = (ROOT / "Include/MstngEaCommon/Runtime/EaDecisionAudit.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('appendField(text, "strategy_snapshot", fromDiagnostics)', method(audit, "seal"))

    def test_saved_pips_and_missing_values(self):
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.execute(schema_sql("M5", "DecisionDao")[0])
        for index, record in enumerate(snapshots()):
            data = record.split("=", 1)[1]
            self.assertTrue(record.startswith(f"M5_EA_DECISION_V1|strategy_snapshot#{len(data.encode())}="))
            evaluated = int(index != 1)
            entry = int(index in (2, 3))
            reason = ["H1_RANGE_REJECTED", "JUDGE_REJECTED", "ENTRY_ACCEPTED", "ENTRY_ACCEPTED"][index]
            db.execute("""INSERT INTO m5_ea_decisions
                (run_id,context_key,snapshot_hash,bar_time,evaluated_server_time,created_at,
                 signal_reference_time,signal_side,decision,reason_code,is_judge_matched,signal_count,
                 entry_count,is_entry_evaluated,is_strategy_entry,is_signal_consumed,initial_stop_loss,
                 max_initial_risk_pips,analysis_snapshot_text)
                VALUES(1,'fixture','fixture',?,1,1,1,'SELL',?,?,?,?,1,?,?,?,?,100,?)""",
                       ((index + 1) * 300, "SELL" if entry else "SKIP", reason, evaluated, evaluated,
                        evaluated, entry, evaluated, 1.2 if entry else None, record))
        rows = [row[0] for row in db.execute("SELECT analysis_snapshot_text FROM m5_ea_decisions ORDER BY bar_time")]
        self.assertNotIn("|JUDGE_STEP#", rows[0])
        self.assertTrue(rows[1].endswith("|JUDGE_STEP#4=GMMA|IS_ALERT#1=0|ENTRY_RESULT#0=|STRATEGY_REASON#14=JUDGE_REJECTED"))
        for text in rows[2:]:
            self.assertTrue(text.endswith("|JUDGE_STEP#6=PASSED|IS_ALERT#1=1|ENTRY_RESULT#5=ENTRY|STRATEGY_REASON#14=STRATEGY_ENTRY"))
            self.assertEqual(text.count("|JUDGE_STEP#"), 1)
        docs = (ROOT / "Docs/ExpertAdvisor/MstngM5Ea.md").read_text(encoding="utf-8-sig")
        query = next(sql for sql in re.findall(r"```sql\n(.*?)```", docs, re.S) if "AS h1_snapshot" in sql)
        clear, unknown, skipped, warn = [row[-1] for row in db.execute(query)]
        self.assertNotIn("STRENGTH_ENABLED", warn)
        self.assertIn("|H1_RANGE_STATUS#4=WARN", warn)
        self.assertIn("|H1_RANGE_THRESHOLD_PIPS#12=105.00000000", warn)
        self.assertIn("|H1_PARENT_INDEX#1=3", warn)
        self.assertIn("|H1_PARENT_DIRECTION#2=-1", warn)
        self.assertIn("|H1_PARENT_PIPS#12=140.50000000", warn)
        self.assertIn("|H1_SUB_LABEL#1=v", warn)
        self.assertIn("|H1_SUB_PIPS#11=12.50000000", warn)
        self.assertIn("|H1_RANGE_STATUS#13=NOT_EVALUATED", skipped)
        self.assertIn("|H1_PARENT_PIPS#11=20.00000000", skipped)
        self.assertIn("|H1_HAS_SUBWAVE#1=0", skipped)
        self.assertNotIn("|H1_SUB_PIPS#", skipped)
        self.assertNotIn("|H1_RANGE_THRESHOLD_PIPS#", skipped)
        self.assertIn("|H1_RANGE_THRESHOLD_PIPS#11=UNAVAILABLE", unknown)
        self.assertIn("|H1_SUB_PIPS#11=UNAVAILABLE", unknown)
        self.assertIn("|H1_RANGE_STATUS#5=CLEAR", clear)
        self.assertIn("|H1_PARENT_PIPS#10=0.00000000", clear)
