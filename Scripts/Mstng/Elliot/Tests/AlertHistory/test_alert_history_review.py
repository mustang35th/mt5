"""Verify isolated review persistence, optimistic updates and draft/navigation behavior."""
import ast
from contextlib import closing
import re
import sqlite3
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, class_fixture, method, run_csharp

DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliotAlertHistory'
STORE = ROOT / 'Include/Mstng/Database/Service/ZigZagElliotAlertReviewStore.mqh'


class ReviewTests(unittest.TestCase):
    def test_actual_sql_preserves_other_runs_and_rejects_stale_revision(self):
        source = STORE.read_text(encoding='utf-8-sig')
        sql = lambda name: ''.join(ast.literal_eval(value) for value in re.findall(
            r'"(?:[^"\\]|\\.)*"', method(source, name)))
        with closing(sqlite3.connect(':memory:')) as database, database:
            database.execute(sql('createSql'))
            note = "押し目を確認 ' ; DROP TABLE alert_reviews; --"
            database.execute(sql('saveSql'), ('run-a', 7, 2, note, 100, 0))
            self.assertEqual((2, note, 1), database.execute(
                'SELECT status,note,revision FROM alert_reviews WHERE run_uid=? AND alert_id=?', ('run-a', 7)).fetchone())
            database.execute(sql('saveSql'), ('run-a', 7, 1, '確認済み', 101, 1))
            database.execute(sql('saveSql'), ('run-a', 7, 0, 'stale draft', 102, 1))
            self.assertEqual(0, database.execute('SELECT changes()').fetchone()[0])
            self.assertEqual((1, '確認済み', 2), database.execute(
                'SELECT status,note,revision FROM alert_reviews WHERE run_uid=?', ('run-a',)).fetchone())
            database.execute(sql('saveSql'), ('run-b', 7, 0, '', 103, 0))
            self.assertEqual(2, database.execute('SELECT COUNT(*) FROM alert_reviews').fetchone()[0])
            database.execute(sql('saveSql'), ('run-b', 7, 1, 'another initial editor', 104, 0))
            self.assertEqual(0, database.execute('SELECT changes()').fetchone()[0])
            with self.assertRaises(sqlite3.IntegrityError):
                database.execute(sql('saveSql'), ('run-c', 8, 3, '', 105, 0))
        self.assertIn('fromAlertFile + ".review.sqlite"', method(source, 'configure'))
        self.assertIn('StringLen(fromNote) > 500', method(source, 'save'))
        self.assertNotIn('zigzag_elliot_alerts', source)

    def test_dirty_draft_survives_failure_and_next_uses_filtered_ids(self):
        source = class_fixture((DIRECTORY / 'ZigZagElliotAlertHistoryReview.mqh').read_text(encoding='utf-8-sig'),
                               'ZigZagElliotAlertHistoryReview')
        source = re.sub(r'^(    )(bool|int|string) (ready|status|note|error);', r'\1public \2 \3;', source, flags=re.M)
        source = source.replace('ZigZagElliotAlertReviewStore store;',
                                'ZigZagElliotAlertReviewStore store = new ZigZagElliotAlertReviewStore();')
        source = source.replace('this.status, this.note, this.revision, this.error)',
                                'ref this.status, ref this.note, ref this.revision, ref this.error)', 1)
        source = source.replace('this.status, this.note, this.revision, this.error)',
                                'this.status, this.note, ref this.revision, ref this.error)')
        source = source.replace('this.runUid, ids, states, this.error)',
                                'this.runUid, ref ids, ref states, ref this.error)')
        api = r'''
using System;
public class MqlApi {
 public static int ArraySize<T>(T[] items){return items.Length;}
 public static int ArrayBsearch(long[] items,long value){int index=Array.BinarySearch(items,value);return index<0?0:index;}
}
public class ZigZagElliotAlertReviewStore {
 public static bool fail;public static int writes;public static string savedNote="";
 public void configure(string file,bool common){}
 public bool load(string uid,long id,ref int status,ref string note,ref long revision,ref string error){
  status=0;note="";revision=0;error="";return true;
 }
 public bool save(string uid,long id,int status,string note,ref long revision,ref string error){
  writes++;if(fail){error="save failed";return false;}savedNote=note;revision++;error="";return true;
 }
 public bool loadStates(string uid,ref long[] ids,ref int[] states,ref string error){
  error="";ids=new long[]{10,20};states=new int[]{1,2};return true;
 }
}
public class Check {
 public static string Run(){
  var item=new ZigZagElliotAlertHistoryReview();item.load("run",10);
  if(!item.ready||item.isDirty()||!item.save()||ZigZagElliotAlertReviewStore.writes!=0)throw new Exception("Untouched");
  item.note="下書き";item.status=2;ZigZagElliotAlertReviewStore.fail=true;
  if(item.save()||!item.isDirty()||item.note!="下書き"||item.status!=2)throw new Exception("Lost failed draft");
  ZigZagElliotAlertReviewStore.fail=false;
  if(!item.save()||item.isDirty()||ZigZagElliotAlertReviewStore.savedNote!="下書き")throw new Exception("Retry");
  int writes=ZigZagElliotAlertReviewStore.writes;item.save();
  if(writes!=ZigZagElliotAlertReviewStore.writes)throw new Exception("Unnecessary write");
  item.note="";item.status=0;if(!item.save())throw new Exception("Reset status and clear memo");
  long[] alerts={10,20,30,40};long[] ids={10,20,40};int[] states={1,2,1};
  if(ZigZagElliotAlertHistoryReview.findNext(alerts,0,0,ids,states)!=2)throw new Exception("Unrecorded unseen");
  if(ZigZagElliotAlertHistoryReview.findNext(alerts,3,2,ids,states)!=1)throw new Exception("Wrap flag");
  if(ZigZagElliotAlertHistoryReview.findNext(alerts,2,0,ids,states)!=-1)throw new Exception("Exclude current");
  if(ZigZagElliotAlertHistoryReview.findNext(new long[]{10,40},0,2,ids,states)!=-1)throw new Exception("Outside filter");
  if(ZigZagElliotAlertHistoryReview.findNext(alerts,0,0,new long[0],new int[0])!=1)throw new Exception("No saved statuses");
  if(item.next(alerts,0,2)!=1)throw new Exception("Bulk status navigation");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(api + source, '[Check]::Run()'))


if __name__ == '__main__':
    unittest.main()
