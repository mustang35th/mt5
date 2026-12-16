"""Exercise production Run-list SQL in SQLite and selection logic with UI stubs."""
import ast
from contextlib import closing
import re
import sqlite3
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, method, run_csharp, syntax

READER = ROOT / 'Include/Mstng/Database/Query/ZigZagElliotAlertHistoryReader.mqh'
CONTROLLER = ROOT / 'Include/Mstng/Indicator/ZigZagElliotAlertHistory/ZigZagElliotAlertHistoryController.mqh'


class RunListTests(unittest.TestCase):
    def test_query_only_counts_matching_saved_m5_alerts_and_orders_runs(self):
        body = method(READER.read_text(encoding='utf-8-sig'), 'getRunListSql')
        sql = ''.join(ast.literal_eval(value) for value in re.findall(
            r'\bsql\s*(?:\+=|=)\s*("(?:[^"\\]|\\.)*")\s*;', body))
        with closing(sqlite3.connect(':memory:')) as database, database:
            database.executescript('''
                CREATE TABLE zigzag_elliot_alert_runs
                    (id INTEGER PRIMARY KEY,started_at_text TEXT,source_mode TEXT,strategy_version TEXT);
                CREATE TABLE zigzag_elliot_alerts
                    (id INTEGER PRIMARY KEY,run_id INTEGER,symbol_name TEXT,time_frame INTEGER,
                     current_bar_time INTEGER,is_alert INTEGER,is_entry INTEGER);
            ''')
            database.executemany('INSERT INTO zigzag_elliot_alert_runs VALUES(?,?,?,?)',
                                 [(value, f'run {value}', 'TESTER', f'version {value}') for value in range(1, 7)])
            rows = [(1, 1, 'USDJPY', 5, 100, 1, 1), (2, 1, 'USDJPY', 5, 200, 1, 0),
                    (3, 1, 'GBPJPY', 5, 50, 1, 1), (4, 1, 'USDJPY', 1, 300, 1, 1),
                    (5, 1, 'USDJPY', 5, 400, 0, 1), (6, 2, 'USDJPY', 5, 500, 1, 0),
                    (7, 3, 'GBPJPY', 5, 600, 1, 1), (8, 4, 'USDJPY', 15, 700, 1, 1),
                    (9, 5, 'USDJPY', 5, 800, 0, 0), (10, 999, 'USDJPY', 5, 900, 1, 1)]
            database.executemany('INSERT INTO zigzag_elliot_alerts VALUES(?,?,?,?,?,?,?)', rows)
            self.assertEqual([(2, 'run 2', 'TESTER', 'version 2', 500, 500, 1, 0),
                              (1, 'run 1', 'TESTER', 'version 1', 100, 200, 2, 1)],
                             database.execute(sql, ('USDJPY',)).fetchall())
            self.assertEqual([], database.execute(sql, ('USDJPY.a',)).fetchall())
            self.assertEqual([], database.execute(sql, ("USDJPY' OR 1=1 --",)).fetchall())

    def test_selection_updates_draft_only_and_page_bounds_and_refresh(self):
        body = syntax(method(CONTROLLER.read_text(encoding='utf-8-sig'), 'handleRunList'))
        body = body.replace('this.runChoices, this.runListError)',
                            'ref this.runChoices, ref this.runListError)')
        api = r'''
using System;
public class Run {public long id;public Run(long value){id=value;}}
public class Reader {
 public bool fail;
 public bool selectRuns(string symbol,ref Run[] choices,ref string error){
  if(fail){choices=new Run[0];error="read failed";return false;}
  choices=new Run[12];for(int i=0;i<12;i++)choices[i]=new Run(100-i);error="";return true;
 }
}
public class AlertList {public int closeCount;public void close(){closeCount++;}}
public class PanelStack {public void activate(int group){}}
public class Controller {
 public PanelStack panelStack=new PanelStack();
 public string scopeRunText="0",scopeStartText="2026.01.01",scopeEndText="2026.11.01";
 public string navigationMessage="",runListError="",symbolName="USDJPY";
 public bool scopeExpanded=true,conditionsExpanded=true,runListExpanded;
 public int runListPage=0,captures;
 public long appliedRun=77,selectedAlert=888;
 public Run[] runChoices=new Run[0];public Reader reader=new Reader();
 public AlertList alertList=new AlertList();
 public void captureScopeInputs(){captures++;}
 public static int MathMax(int first,int second){return Math.Max(first,second);}
 public static int MathMin(int first,int second){return Math.Min(first,second);}
 public static int ArraySize<T>(T[] array){return array.Length;}
 public static string IntegerToString(long value){return value.ToString();}
 public static int StringFind(string value,string token){return value.IndexOf(token,StringComparison.Ordinal);}
 public bool handleRunList(string fromAction){
''' + body + r'''
 }
}
public class Check {
 public static string Run(){
  var item=new Controller();
  if(item.handleRunList("unrelated"))throw new Exception("Unrelated action consumed");
  item.handleRunList("RunListOpen");
  if(!item.runListExpanded||item.scopeExpanded||item.conditionsExpanded||item.captures!=1
    ||item.alertList.closeCount!=1)throw new Exception("Open transition");
  item.handleRunList("RunList-Last");if(item.runListPage!=2)throw new Exception("Last");
  item.handleRunList("RunList-Next");if(item.runListPage!=2)throw new Exception("Next bound");
  item.handleRunList("RunList-Row-0-Select");if(!item.runListExpanded)throw new Exception("Offpage selected");
  item.handleRunList("RunList-Row-11-Version");
  if(item.scopeRunText!="89"||item.runListExpanded||!item.scopeExpanded)throw new Exception("Select draft");
  if(item.appliedRun!=77||item.selectedAlert!=888||item.scopeStartText!="2026.01.01"
   ||item.scopeEndText!="2026.11.01")throw new Exception("Changed applied filters");
  item.handleRunList("RunList-Next");if(item.runListExpanded)throw new Exception("Hidden action");
  item.handleRunList("RunListOpen");item.handleRunList("RunList-First");item.handleRunList("RunList-Previous");
  if(item.runListPage!=0)throw new Exception("Previous bound");
  item.handleRunList("RunList-Next");item.handleRunList("RunList-Refresh");
  if(item.runListPage!=0)throw new Exception("Refresh page");
  item.reader.fail=true;item.handleRunList("RunList-Refresh");
  if(item.runChoices.Length!=0||item.runListError!="read failed")throw new Exception("Stale choices");
  item.handleRunList("RunList-Last");if(item.runListPage!=0)throw new Exception("Empty page");
  item.handleRunList("RunList-Close");
  if(item.scopeRunText!="89"||!item.scopeExpanded||item.runListExpanded)throw new Exception("Close retained draft");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(api, '[Check]::Run()'))


if __name__ == '__main__':
    unittest.main()
