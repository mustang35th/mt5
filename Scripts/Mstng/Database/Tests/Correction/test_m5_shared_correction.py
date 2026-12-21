"""Exercise production shared correction rules independently of trading side effects."""
import re
import sqlite3
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common import test_elliot_panel as panel
from Observation.Persistence.test_observation_writer_contract import body
from Common.test_m5_observation_history_reader import ROOT, method, resolve_result_codes, run_csharp
from Common.test_correction_history import CorrectionHistoryTests, DATABASE, sql_variable, sql_prepare

BASE = ROOT / 'Include/Mstng'
COMMON = BASE / 'ExpertAdvisor/Entry/M5DirectionCorrection.mqh'
COLLECTOR = BASE / 'Indicator/ZigZagElliot/Observation/H1/H1ElliotObservationAllController.mqh'


class SharedCorrectionTests(unittest.TestCase):
    def test_double_observation_migration_atomicity_and_first_write(self):
        source = DATABASE.read_text(encoding='utf-8-sig')
        writer = method(source, 'openWriter')
        save = method(source, 'saveObservation')
        self.assertLess(save.index('this.save(fromRecord, true)'), save.index('this.saveDoubleObservation('))
        self.assertLess(save.index('this.saveDoubleObservation('), save.index('this.linkRequest.prepare('))
        insert = sql_prepare(method(source, 'saveDoubleObservation'), 'INSERT INTO elliot_correction_double_observations ')
        link = sql_prepare(save, 'INSERT INTO elliot_correction_observation_links ')
        allowed = sql_prepare(method(source, 'isDedicatedDatabase'), 'SELECT COUNT(*) FROM sqlite_master')
        for mode in ('LIVE', 'TESTER'):
            fixture = CorrectionHistoryTests()
            db = fixture.create_db()
            self.addCleanup(db.close)
            db.execute(sql_variable(writer, 'links'))
            run = fixture.add_run(db, mode, 'ALL', mode)
            fixture.add_record(db, run, bar=300, state='NOT_APPLICABLE')
            for _ in range(2):
                db.execute(sql_variable(writer, 'doubles'))
            self.assertEqual(db.execute(allowed).fetchone(), (0,))
            db.commit()

            def write(bar, pair, state='APPLIED', panel='panel', bad_link=False):
                with db:
                    fixture.add_record(db, run, bar=bar, state='NOT_APPLICABLE', entry_result='OBSERVATION_ONLY')
                    db.execute(insert, (*pair, 0, 0, 1, state, 'reason', panel, panel, 42))
                    db.execute(link, ('o.sqlite', 1, 'uid', 1, bar, None if bad_link else 'hash', 10, 42,
                                      run, 'USDJPY', bar))

            for pair, bad_link in [((16385, 16388), False), ((16388, 16385), True)]:
                with self.assertRaises(sqlite3.IntegrityError):
                    write(600, pair, bad_link=bad_link)
                self.assertEqual(db.execute('SELECT COUNT(*) FROM elliot_correction_observations').fetchone(), (1,))
                self.assertEqual(db.execute('SELECT COUNT(*) FROM elliot_correction_double_observations').fetchone(), (0,))
            pairs = [(a, b) for a in (16408, 16388, 16385) for b in (16388, 16385, 15) if a > b]
            for index, pair in enumerate(pairs):
                write(600 + index * 300, pair)
            write(2400, pairs[1], 'ANALYSIS_FAILED', '')
            write(2700, pairs[2], 'SNAPSHOT_UNAVAILABLE', '')
            write(600, pairs[-1], panel='duplicate')
            write(300, pairs[-1], panel='backfill')
            rows = db.execute('SELECT o.bar_time,d.time_frame_1,d.time_frame_2,d.state,d.corrected_panel '
                              'FROM elliot_correction_double_observations d '
                              'JOIN elliot_correction_observations o ON o.id=d.correction_id '
                              'JOIN elliot_correction_observation_links l ON l.correction_id=d.correction_id '
                              'WHERE l.observation_id=o.bar_time ORDER BY o.bar_time').fetchall()
            self.assertEqual(rows[:6], [(600 + i*300, *pair, 'APPLIED', 'panel') for i, pair in enumerate(pairs)])
            self.assertEqual([row[3:] for row in rows[6:]], [('ANALYSIS_FAILED', ''), ('SNAPSHOT_UNAVAILABLE', '')])
            self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(), [])
            db.execute('CREATE TABLE unrelated(id INTEGER)')
            self.assertEqual(db.execute(allowed).fetchone(), (1,))

    def test_observation_link_and_pair_rollback_together(self):
        fixture = CorrectionHistoryTests()
        db = fixture.create_db()
        source = DATABASE.read_text(encoding='utf-8-sig')
        db.execute(sql_variable(method(source, 'openWriter'), 'links'))
        run = fixture.add_run(db, 'observation-group', 'ALL')
        db.commit()
        link = sql_prepare(method(source, 'saveObservation'), 'INSERT INTO elliot_correction_observation_links ')
        args = ('observations.sqlite', 1, 'observation-run', 45, 67, 'frozen-hash', 50, 75, run, 'USDJPY', 300)
        db.execute("CREATE TRIGGER fail_link BEFORE INSERT ON elliot_correction_observation_links BEGIN SELECT RAISE(ABORT,'test failure'); END")
        db.execute('BEGIN')
        fixture.add_record(db, run)
        with self.assertRaises(sqlite3.IntegrityError):
            db.execute(link, args)
        db.rollback()
        self.assertEqual(db.execute('SELECT COUNT(*) FROM elliot_correction_observations').fetchone()[0], 0)
        db.execute('DROP TRIGGER fail_link')
        db.execute('BEGIN')
        fixture.add_record(db, run)
        db.execute(link, args)
        db.commit()
        fixture.add_record(db, run)
        db.execute(link, args)
        self.assertEqual(db.execute('SELECT observation_run_id,observation_id,snapshot_hash,analysis_ms,correction_ms FROM elliot_correction_observation_links').fetchall(), [(45, 67, 'frozen-hash', 50, 75)])
        db.close()

    def test_all_direction_combinations_legacy_d1_exclusion_and_failures(self):
        source = COMMON.read_text(encoding='utf-8-sig')
        resolve = panel.syntax(method(source, 'resolve'))
        resolve = re.sub(r'\bElliot\s*\*', 'Elliot ', resolve)
        resolve = resolve.replace('Mtf3In3HigherTimeFrameDecision decision;', 'Mtf3In3HigherTimeFrameDecision decision=new Mtf3In3HigherTimeFrameDecision();')
        resolve = re.sub(r'\(int\)(fromOriginal.getElliot\(target\).isBuy|current.isBuy)', r'Convert.ToInt32(\1)', resolve)
        analyze = panel.syntax(method(source, 'analyze'))
        clear = panel.syntax(method(source, 'clear'))
        code = r'''
using System;using System.Collections.Generic;
public class Api {
 public const int PERIOD_CURRENT=0,PERIOD_D1=16408,PERIOD_H4=16388,PERIOD_H1=16385,PERIOD_M15=15,PERIOD_M5=5;
 public static int ArraySize<T>(T[] values){return values.Length;}
}
public class MarketContext {public int timeFrame=5;public string symbolName="USDJPY";}
public class Elliot {public bool isBuy,valid=true;public int frame;}
public class ElliotAll {
 public MarketContext marketContext=new MarketContext();public bool isAnalysisSucceeded=true,fail;public Elliot elliotCurrent;
 public Dictionary<int,Elliot> frames=new Dictionary<int,Elliot>();public int calls,target;public bool direction;
 public Elliot getElliot(int period){return frames.ContainsKey(period)?frames[period]:null;}
 public int second;
 public bool analyzeWithDirectionCorrection(ElliotAll source,int frame,bool buy,int lower){calls++;target=frame;second=lower;direction=buy;return !fail;}
}
public class Mtf3In3HigherTimeFrameDecision {
 public bool isDirectionStateValid(Elliot value,int frame){return value!=null&&value.valid&&value.frame==frame;}
}
public class Result:Api {public string state,reason;public int timeFrame,secondTimeFrame,originalDirection,correctedDirection;public ElliotAll analysis;
 public void clear(){
''' + clear + '''}}
public class Shared:Api {
 public static void resolve(ElliotAll fromOriginal,MarketContext fromMarket,bool fromD1ToM5Policy,bool fromRequireD1,Result fromResult,bool fromObserveDouble=false){
''' + resolve + '''}
 public static bool analyze(ElliotAll fromOriginal,ElliotAll fromCorrected,Result fromResult){
''' + analyze + r'''}
 static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
 static ElliotAll Data(int mask,bool buy){
  var data=new ElliotAll();int[] frames={PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5};
  for(int i=0;i<5;i++)data.frames[frames[i]]=new Elliot{frame=frames[i],isBuy=(i<4&&(mask&(1<<i))!=0)?!buy:buy};
  data.elliotCurrent=data.getElliot(PERIOD_M5);return data;
 }
 public static string Run(){
  int[] frames={PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15};
  for(int side=0;side<2;side++)for(int policy=0;policy<2;policy++)for(int require=0;require<2;require++)for(int mask=0;mask<16;mask++){
   var original=Data(mask,side==1);var result=new Result();resolve(original,original.marketContext,policy==1,require==1,result);
   int count=0,target=0;for(int i=0;i<4;i++)if((mask&(1<<i))!=0&&((policy==1&&(i!=0||require==1))||(policy==0&&(i==1||i==2)))){count++;target=frames[i];}
   Check(result.state==(count==0?"NONE":count==1?"REQUIRED":"NOT_APPLICABLE"),"state by direction combination");
   Check(result.reason==(count>1?"M5_CORRECTION_NOT_APPLICABLE":""),"legacy rejection code");
   if(count==0)Check(result.analysis==original&&result.timeFrame==0,"original adopted without reanalysis");
   if(count==1){Check(result.timeFrame==target&&result.correctedDirection==side,"single target");var corrected=new ElliotAll();Check(analyze(original,corrected,result)&&result.analysis==corrected&&result.state=="APPLIED"&&corrected.calls==1&&corrected.target==target,"shared analysis success");Check(original.getElliot(target).isBuy!=(side==1),"original direction unchanged");}
   if(count>1)Check(result.analysis==null,"multiple mismatches rejected");
   Check(result.secondTimeFrame==0,"no second frame in normal mode");
   resolve(original,original.marketContext,policy==1,require==1,result,true);
   if(count==2 && policy==1 && require==1){
    int upper=0;while((mask&(1<<upper))==0)upper++;
    Check(result.state=="REQUIRED" && result.timeFrame==frames[upper] && result.secondTimeFrame==target,"ordered double targets");
    var corrected=new ElliotAll();
    Check(analyze(original,corrected,result) && corrected.calls==1 && corrected.target==frames[upper] &&
          corrected.second==target && corrected.direction==(side==1),"single double-frame pass");
   }else{
    Check(result.secondTimeFrame==0 && result.state==(count==0?"NONE":count==1?"REQUIRED":"NOT_APPLICABLE"),"no other double cases");
   }
  }
  var data=Data(1,true);var output=new Result();data.frames[PERIOD_D1].valid=false;
  resolve(data,data.marketContext,true,false,output);Check(output.state=="INPUT_INVALID","D1 exclusion still validates D1 input");
  data=Data(4,true);resolve(data,data.marketContext,true,true,output);var failed=new ElliotAll{fail=true};Check(!analyze(data,failed,output)&&output.state=="ANALYSIS_FAILED"&&output.analysis==null,"failure leaves no adopted pointer");
  resolve(data,new MarketContext{symbolName="EURUSD"},true,true,output);Check(output.state=="INPUT_INVALID","cross symbol rejected");
  data.elliotCurrent=new Elliot();resolve(data,data.marketContext,true,true,output);Check(output.state=="INPUT_INVALID","wrong current object rejected");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(code, '[Shared]::Run()'))

    def test_observation_uses_common_logic_before_freeze_and_boundary_check(self):
        helper = (BASE/'Indicator/ZigZagElliot/Correction/M5ObservationCorrectionCapture.mqh').read_text(encoding='utf-8-sig')
        strategy = (BASE/'ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3M5.mqh').read_text(encoding='utf-8-sig')
        for source in [helper, strategy]:
            self.assertIn('M5DirectionCorrection::resolve(', source)
            self.assertIn('M5DirectionCorrection::analyze(', source)
        self.assertNotIn('selectJudgmentElliotAll(', helper)
        self.assertNotIn('SignalCount ', helper)
        builder = (BASE/'Indicator/ZigZagElliot/Correction/M5CorrectionRecordBuilder.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('M5CorrectionRecordBuilder::applyObservation(item.record, result)', helper)
        self.assertIn('fromRecord.entryResult = "OBSERVATION_ONLY"', resolve_result_codes(method(builder, 'applyObservation')))
        self.assertNotIn('applyJudgment(', helper)
        collector = (COLLECTOR.parent / "ObservationCaptureController.mqh").read_text(encoding="utf-8-sig")
        builder = (COLLECTOR.parent / "ObservationSnapshotBuilder.mqh").read_text(encoding="utf-8-sig")
        collect = method(collector, 'capturePendingObservation')
        build = body(builder, '*build(')
        capture = body(builder, '*freezeSnapshot(')
        self.assertLess(build.index('if (fromDiscard)'), build.index('this.freezeSnapshot('))
        self.assertLess(capture.index('ObservationBarBoundary::hasChanged(symbolName, PERIOD_M5'), capture.index('this.correctionCapture.capture('))
        self.assertLess(capture.index('M5ObservationCaptureMetricsBuilder::complete('), capture.index('this.correctionCapture.capture('))
        self.assertLess(collect.index('this.snapshotBuilder.build('), collect.index('this.writer.enqueue(queueItem)'))
        self.assertIn('iTime(item.record.symbolName, PERIOD_M5, 0) != item.record.barTime', helper)
        self.assertIn('元観測は保存します', helper)
        writer = (COLLECTOR.parent / "ObservationSnapshotWriter.mqh").read_text(encoding="utf-8-sig")
        save = method(writer, 'drainSnapshotQueue')
        self.assertNotIn('M5DirectionCorrection::analyze', save)
        self.assertNotIn('this.correctionCapture.save(', save)
        corrections = (COLLECTOR.parent / "ObservationCorrectionWriter.mqh").read_text(encoding="utf-8-sig")
        correction = method(corrections, 'drainCorrectionQueue')
        verify = method(corrections, 'verifyCorrectionSource')
        self.assertIn('compareStoredSnapshot(', verify)
        saveCorrection = method(corrections, 'saveCorrection')
        self.assertLess(correction.index('this.verifyCorrectionSource('), correction.index('this.saveCorrection('))
        self.assertIn('fromCapture.save(', saveCorrection)
        self.assertNotIn('saveSnapshot(', correction + verify + saveCorrection)


if __name__ == '__main__':
    unittest.main()
