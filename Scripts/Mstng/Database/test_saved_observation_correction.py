"""Check exact observation links and the normal chart's frozen comparison UI."""
import unittest

import test_elliot_panel as panel
import test_correction_history as history
import test_m5_observation_history_reader as observation
from test_m5_observation_history_reader import ROOT, method, run_csharp


class SavedObservationCorrectionTests(unittest.TestCase):
    def test_link_requires_every_source_identity_and_uses_matching_run(self):
        fixture = history.CorrectionHistoryTests()
        db = fixture.create_db()
        source = history.DATABASE.read_text(encoding='utf-8-sig')
        db.execute(history.sql_variable(method(source, 'openWriter'), 'links'))
        run = fixture.add_run(db, 'correction-one')
        identifier = fixture.add_record(db, run)
        db.execute('INSERT INTO elliot_correction_observation_links VALUES (?,?,?,?,?,?,?,?,?)',
                   (identifier, 'observation.sqlite', 1, 'original-run', 10, 50, 'hash', 1, 2))
        query = history.sql_prepare(method(source, 'loadObservation'), 'SELECT o.id FROM ')
        args = ['observation.sqlite', 1, 'original-run', 10, 50, 'hash', 'USDJPY', 300]
        self.assertEqual(db.execute(query, args).fetchall(), [(identifier,)])
        for index, wrong in enumerate(['other.sqlite', 0, 'other-run', 11, 51, 'changed', 'EURUSD', 600]):
            mismatch = args.copy()
            mismatch[index] = wrong
            self.assertEqual(db.execute(query, mismatch).fetchall(), [], index)
        # A newer unlinked normal-chart run must never replace the linked run.
        newer = fixture.add_run(db, 'newer')
        fixture.add_record(db, newer)
        self.assertEqual(db.execute(query, args).fetchall(), [(identifier,)])
        db.execute('UPDATE elliot_correction_runs SET schema_version=99 WHERE id=?', (run,))
        self.assertEqual(db.execute(query, args).fetchall(), [])
        db.close()

    def test_original_run_identity_rejects_changed_snapshot_and_live_source(self):
        db = observation.create_database()
        observation.add_run(db, source_mode='TESTER')
        identifier = observation.add_observation(db)
        source = observation.READER.read_text(encoding='utf-8-sig')
        query = history.sql_prepare(method(source, 'loadCorrectionRunUid'), 'SELECT r.run_uid FROM ')
        row = db.execute('SELECT * FROM zigzag_elliot_observations WHERE id=?', (identifier,)).fetchone()
        args = [identifier, 1, 'EURUSD', observation.BASE_TIME, row['snapshot_hash']]
        self.assertEqual(tuple(db.execute(query, args).fetchone()), ('history-1',))
        args[-1] = 'different'
        self.assertIsNone(db.execute(query, args).fetchone())
        args[-1] = row['snapshot_hash']
        db.execute("UPDATE zigzag_elliot_alert_runs SET source_mode='LIVE'")
        self.assertIsNone(db.execute(query, args).fetchone())
        db.close()

    def test_saved_comparison_preserves_navigation_live_return_and_frozen_data(self):
        source = panel.ElliotPanelViewTests().panel_source() + panel.PANEL_SETUP + r'''
 public static string Run(){
  Width=1800;Height=1200;
  var view=new DrawElliotPanel(0,"Panel-");ActivePanel=view;
  var latest=Data("USDJPY");latest.frames[4].row.mainWave="latest";view.updateLive(latest);
  var saved=Data("USDJPY",true);saved.savedTime=300;saved.metadata="Run 10 / ID 50";
  var comparison=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",barTime=300,reason="H1 corrected"};
  comparison.original=Data("USDJPY",true);comparison.corrected=Data("USDJPY",true);
  comparison.original.frames[4].row.mainWave="1";comparison.corrected.frames[4].row.mainWave="5";
  comparison.original.strength.enabled=false;comparison.corrected.strength.enabled=false;
  view.showSaved(saved);view.updateSavedComparison(comparison);view.draw();
  Check(Text("Panel-Title").Contains("保存：元"),"starts at original");
  Check(Text("Panel-Row16385-ElliotMainWave")=="1","original wave is rendered");
  Check(Text("Panel-SavedComparison")=="補正後へ" && Text("Panel-Live")=="現在へ","comparison and live buttons coexist");
  view.onObjectClick(view.getObjectPrefix()+"SavedComparison");
  Check(Text("Panel-Title").Contains("保存：補正後"),"toggle uses saved corrected");
  Check(Text("Panel-Row16385-ElliotMainWave")=="5","corrected wave is rendered");
  Check(Text("Panel-Metadata").Contains("Run 10 / ID 50"),"original observation identity retained");
  Check(view.getSavedTime()==300 && view.onObjectClick(view.getObjectPrefix()+"Next")==DrawElliotPanel.ELLIOT_PANEL_ACTION_NEXT,"navigation keeps original time and route");
  Check(comparison.corrected.title=="" && comparison.corrected.savedTime!=300,"frozen pair never mutated");
  view.updateSaved(saved);view.updateSavedComparison(comparison);view.draw();
  Check(Text("Panel-Title").Contains("保存：補正後"),"periodic redraw keeps selection");
  foreach(int width in new[]{1044,760,759,480,479,320}) {
   Width=width+24;view.draw();
   long left=Number("Panel-SavedComparison",OBJPROP_XDISTANCE);
   long end=left+Number("Panel-SavedComparison",OBJPROP_XSIZE);
   long top=Number("Panel-SavedComparison",OBJPROP_YDISTANCE);
   if(top==Number("Panel-Previous",OBJPROP_YDISTANCE)) Check(end<=Number("Panel-Previous",OBJPROP_XDISTANCE),"comparison does not overlap navigation");
   else Check(end<=Number("Panel-Time",OBJPROP_XDISTANCE),"comparison does not overlap timestamp");
  }
  Width=1800;saved.rowCount=5;view.updateSaved(saved);view.draw();
  Check(!Objects.ContainsKey(PanelName("Row5-TimeFrame")) && Objects.ContainsKey(PanelName("Row16385-TimeFrame")),"H1 view excludes lower frames");
  view.onObjectClick(view.getObjectPrefix()+"Live");
  Check(!view.isSavedMode() && !Objects.ContainsKey(PanelName("SavedComparison")),"current return removes saved comparison");
  saved.savedTime=600;view.showSaved(saved);
  Check(!Objects.ContainsKey(PanelName("SavedComparison")),"next selection clears old comparison immediately");
  comparison.clear();comparison.symbolName="USDJPY";comparison.barTime=600;comparison.reason="補正対象外";
  view.updateSavedComparison(comparison);view.draw();
  Check(Objects[PanelName("SavedComparison")].texts[OBJPROP_TOOLTIP].Contains("補正対象外"),"disabled button explains reason");
  view.onObjectClick(view.getObjectPrefix()+"SavedComparison");
  Check(Text("Panel-Title").Contains("保存：元"),"unavailable comparison cannot switch");
  saved.savedAlertId=123;view.showSaved(saved);view.updateSavedComparison(comparison);view.draw();
  Check(!Objects.ContainsKey(PanelName("SavedComparison")),"alert history cannot inherit observation comparison");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', panel.run_panel_csharp(source, '[PanelFixture]::Run()'))

    def test_comparison_reader_caches_selection_and_retries_without_reanalysis(self):
        path = ROOT/'Include/Mstng/Indicator/ZigZagElliot/M5ObservationSavedCorrection.mqh'
        source = path.read_text(encoding='utf-8-sig')
        update = panel.syntax(method(source, 'update')).replace('this.load(', 'this.load(')
        update = update.replace('DrawElliotPanel *', 'DrawElliotPanel ')
        fixture = panel.ElliotPanelViewTests().panel_source() + r'''
public class M5ObservationHistoryRecord {public long id,runId,barTime;public string snapshotHash="";}
public class ZigZagElliotM5ObservationHistoryReader {}
public class CachedReader:MqlApi {
 public long observationId=-1,runId;public string snapshotHash="";public ulong loadedTick;
 public ElliotPanelComparisonData comparison=new ElliotPanelComparisonData();
 public static ulong now;public int reads;public static ulong GetTickCount64(){return now;}
 void load(M5ObservationHistoryRecord record,string symbol,string file,bool common,string correction,ZigZagElliotM5ObservationHistoryReader reader){reads++;comparison.reason="補正記録なし";}
 public void update(M5ObservationHistoryRecord fromRecord,string fromSymbol,string fromObservationDatabase,bool fromCommon,string fromCorrectionDatabase,bool fromTester,ZigZagElliotM5ObservationHistoryReader fromReader,DrawElliotPanel fromPanel){
''' + update + r'''
 }
 public static string Run(){
  var cache=new CachedReader();var reader=new ZigZagElliotM5ObservationHistoryReader();var view=new DrawElliotPanel(0,"cache-");
  var record=new M5ObservationHistoryRecord{id=1,runId=2,barTime=300,snapshotHash="one"};now=100;
  cache.update(record,"USDJPY","obs",true,"correction",true,reader,view);
  cache.update(record,"USDJPY","obs",true,"correction",true,reader,view);
  if(cache.reads!=1)throw new Exception("same selection re-read");
  now=60099;cache.update(record,"USDJPY","obs",true,"correction",true,reader,view);
  if(cache.reads!=1)throw new Exception("retry too early");
  now=60100;cache.update(record,"USDJPY","obs",true,"correction",true,reader,view);
  if(cache.reads!=2)throw new Exception("missing data not retried");
  record.snapshotHash="changed";cache.update(record,"USDJPY","obs",true,"correction",true,reader,view);
  if(cache.reads!=3)throw new Exception("changed content reused");
  record.runId=3;cache.update(record,"USDJPY","obs",true,"correction",true,reader,view);
  if(cache.reads!=4)throw new Exception("different run reused");
  record.id=0;cache.update(record,"USDJPY","obs",true,"correction",true,reader,view);
  if(cache.reads!=4 || cache.comparison.available)throw new Exception("missing record retained pair");
  record.id=5;cache.update(record,"USDJPY","obs",true,"correction-live",false,reader,view);
  if(cache.reads!=5)throw new Exception("LIVE correction cannot load");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '[CachedReader]::Run()'))
        self.assertNotIn('analyze(', source)


if __name__ == '__main__':
    unittest.main()
