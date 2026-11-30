"""Exercise production display refresh flow and SQLite change detection."""
from pathlib import Path
import re
import sqlite3
import tempfile
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp
from test_auxiliary_update_schedule import schedule_class


DISPLAY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/M5ObservationDisplayController.mqh'
READER = ROOT / 'Include/Mstng/Database/Query/ZigZagElliotM5ObservationHistoryReader.mqh'


class RefreshTests(unittest.TestCase):
    def test_external_commits_include_same_bar_updates_deletes_and_new_runs(self):
        sql = re.search(r'this.prepare\("([^"]+)"', method(
            READER.read_text(encoding='utf-8-sig'), 'getDataVersion'))[1]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'observations.sqlite'
            writer = sqlite3.connect(path)
            writer.executescript('CREATE TABLE observations(id INTEGER PRIMARY KEY, value TEXT);'
                                 'CREATE TABLE runs(id INTEGER PRIMARY KEY);')
            reader = sqlite3.connect(path.as_uri() + '?mode=ro', uri=True)
            try:
                version = reader.execute(sql).fetchone()[0]
                self.assertEqual(version, reader.execute(sql).fetchone()[0])
                for statement in ("INSERT INTO observations VALUES(1,'first')",
                                  "UPDATE observations SET value='same bar corrected' WHERE id=1",
                                  'INSERT INTO runs VALUES(2)',
                                  'DELETE FROM observations WHERE id=1'):
                    writer.execute(statement)
                    writer.commit()
                    latest = reader.execute(sql).fetchone()[0]
                    self.assertNotEqual(version, latest)
                    version = latest
                writer.execute('INSERT INTO runs VALUES(3)')
                writer.rollback()
                self.assertEqual(version, reader.execute(sql).fetchone()[0])
            finally:
                reader.close()
                writer.close()

    def test_production_refresh_skips_unchanged_but_recovers_on_changes_and_failure(self):
        source = DISPLAY.read_text(encoding='utf-8-sig')

        def adapt(name):
            body = method(source, name)
            body = re.sub(r'\bconst\s+', '', body).replace('NULL', 'null').replace('::', '.')
            body = re.sub(r'\bdatetime\b', 'long', body)
            body = body.replace('M5ObservationHistoryRecord saved[];',
                                'M5ObservationHistoryRecord[] saved=new M5ObservationHistoryRecord[0];')
            body = body.replace('long barTimes[];', 'long[] barTimes=new long[0];')
            body = body.replace('getVisibleRange(startTime, endTime, limited)',
                                'getVisibleRange(ref startTime, ref endTime, ref limited)')
            body = body.replace('m5ObservationDisplayUseCommonFolder, error)',
                                'm5ObservationDisplayUseCommonFolder, ref error)')
            body = body.replace('knownTime, selectedRunId, saved, error)',
                                'knownTime, ref selectedRunId, ref saved, ref error)')
            body = body.replace('knownTime, barTimes)', 'knownTime, ref barTimes)')
            body = body.replace('ArrayResize(this.records, count)', 'ArrayResize(ref this.records, count)')
            return body

        fixture = r'''
using System;
public class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
public class Context {public string symbolName="CHFJPY";public int timeFrame=1;}
public class Config {public string m5ObservationDisplayFileName="db";public bool m5ObservationDisplayUseCommonFolder;public long m5ObservationDisplayRunId;}
public class M5ObservationHistoryRecord {public long id,barTime,runId;public bool isPreviousRun;public void clear(){id=barTime=runId=0;isPreviousRun=false;}}
public class Subscription {public void acquire(long id){}}
public class Reader {
 public long version=1,run=1;public int reads,opens;public bool fail;public Action duringRead;
 public void close(){}
 public bool open(string file,bool common,ref string error){opens++;return true;}
 public long getDataVersion(){return version;}
 public bool selectRecords(string symbol,string mode,string server,long requested,long start,long end,long known,
   ref long selected,ref M5ObservationHistoryRecord[] rows,ref string error){
  reads++;if(duringRead!=null){duringRead();duringRead=null;}
  if(fail)return false;selected=requested==0?run:requested;
  rows=new[]{new M5ObservationHistoryRecord{id=1,barTime=start,runId=selected}};return true;
 }
}
public class Fixture {
 const int ACCOUNT_SERVER=1,ACCOUNT_LOGIN=2,PERIOD_H1=16385;
 ulong now=1000,lastCheckTick,lastAttemptTick,lastObservationFullRefreshTick,lastStrengthFullRefreshTick;
 long bar=3600,known=3900,rangeStart=3000,rangeEnd=4200,lastChartBarTime,lastKnownTime,loadedStart,loadedEnd;
 long sourceLogin=1,login=1,resolvedRunId,observationDataVersion;
 string sourceServer="server",server="server",sourceMode="LIVE",status="";
 bool connected;object drawer=new object();Context marketContext=new Context();Config config=new Config();
 Subscription mouseMoveSubscription=new Subscription();Reader reader=new Reader();
 M5ObservationHistoryRecord[] records=new M5ObservationHistoryRecord[0];int strengths,draws;
 ulong GetTickCount64(){return now;}long TimeCurrent(){return known;}long iTime(string symbol,int frame,int shift){return bar;}
 string AccountInfoString(int key){return server;}long AccountInfoInteger(int key){return login;}long ChartID(){return 1;}
 string IntegerToString(long value){return value.ToString();}
 bool getVisibleRange(ref long start,ref long end,ref bool limited){start=rangeStart;end=rangeEnd;return true;}
 int copyDisplayBarTimes(long start,long end,long time,ref long[] times){times=new[]{start};return 1;}
 static int ArraySize<T>(T[] items){return items.Length;}
 static int ArrayResize(ref M5ObservationHistoryRecord[] items,int count){Array.Resize(ref items,count);for(int i=0;i<count;i++)if(items[i]==null)items[i]=new M5ObservationHistoryRecord();return count;}
 void clearStrengthProvider(){lastStrengthFullRefreshTick=0;}
 void clearDisplay(string message){observationDataVersion=0;records=new M5ObservationHistoryRecord[0];status=message;}
 void updateStrength(long start,long end,long knownTime,bool force){strengths++;}
 void redraw(){draws++;}
'''
        fixture += 'void update(bool fromViewChanged=false){' + adapt('update') + '}\n'
        fixture += 'bool canReuseObservations(ulong fromNowTick,long fromDataVersion,bool fromInvalidated){' + adapt('canReuseObservations') + '}\n'
        full_refresh = re.search(r'bool fullRefresh = ([\s\S]*?);', method(source, 'updateStrength'))[1]
        fixture += 'bool forceStrength(ulong nowTick,bool fromForce){return ' + full_refresh.replace('::', '.') + ';}\n'
        fixture += r'''
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 void Poll(){now+=15000;update();}
 public string Run(){
  update();Check(reader.reads==1 && resolvedRunId==1,"initial read");
  Poll();Poll();Poll();Check(reader.reads==1 && strengths==4,"reuse observations, strength remains independent");
  Poll();Check(reader.reads==2,"60-second full reconciliation");
  reader.version++;reader.run=2;Poll();Check(reader.reads==3 && resolvedRunId==2,"new run follows external commit");
  reader.version++;Poll();Check(reader.reads==4,"same-bar correction reloads");
  rangeStart-=300;Poll();Check(reader.reads==5,"scroll range reloads");
  bar+=60;Poll();Check(reader.reads==6,"new bar reloads");
  reader.version=0;Poll();Check(reader.reads==7,"unavailable version cannot suppress read");
  reader.version=10;Poll();Check(reader.reads==8,"version recovery");
  reader.version++;reader.fail=true;Poll();Check(!connected && observationDataVersion==0,"failed read invalidates cache");
  reader.fail=false;reader.version=1;Poll();Check(reader.reads==10 && connected,"reconnect with reused version still reads");
  reader.version++;reader.duringRead=()=>reader.version++;Poll();int reads=reader.reads;
  Poll();Check(reader.reads==reads+1,"commit during load must be seen next poll");
  login++;Poll();Check(reader.reads==reads+2,"source login change invalidates");
  known-=300;Poll();Check(reader.reads==reads+3,"clock rewind invalidates");
  Util.tester=true;Poll();Poll();Check(reader.reads==reads+5,"tester always reloads known-time snapshot");
  Util.tester=false;config.m5ObservationDisplayRunId=7;reader.version++;Poll();
  Check(resolvedRunId==7,"explicit run preserved");
  lastStrengthFullRefreshTick=1000;
  Check(!forceStrength(16000,false) && !forceStrength(60999,false),"strength normally reads tail");
  Check(forceStrength(61000,false) && forceStrength(16000,true),"periodic and invalidated strength full reads");
  lastStrengthFullRefreshTick=0;Check(forceStrength(16000,false),"first/failed strength read requires full retry");
  lastStrengthFullRefreshTick=1000;Util.tester=true;Check(forceStrength(16000,false),"tester full strength read");
  return "PASS refresh lifecycle";
 }
 public string RunScheduling(){
  Util.tester=false;update();Check(reader.reads==1,"initial immediate read");
  now=2000;bar+=60;rangeStart+=300;update();
  Check(reader.reads==1,"automatic bar/range update waits for chart frame");
  now=3000;update(true);Check(reader.reads==2,"explicit chart range change immediate");
  reader.version++;ulong due=now;
  while(!AuxiliaryUpdateSchedule.isDue(due,lastAttemptTick,15000,ChartID(),1,false))due++;
  now=due-1;update();Check(reader.reads==2,"no read before allocated frame");
  now=due+1000;update();Check(reader.reads==3,"next timer checks changed DB");
  update();Check(reader.reads==3,"same-tick OnCalculate does not repeat");
  now+=1000;login++;update();Check(reader.reads==4,"source change bypasses regular frame");
  now+=1000;known-=300;update();Check(reader.reads==5,"clock rewind bypasses regular frame");
  Util.tester=true;now+=1000;bar+=60;update();Check(reader.reads==6,"tester bar change immediate");
  return "PASS display scheduling";
 }
}
'''
        fixture += schedule_class()
        result = run_csharp(fixture, '(New-Object Fixture).Run(); (New-Object Fixture).RunScheduling()')
        self.assertIn('PASS refresh lifecycle', result)
        self.assertIn('PASS display scheduling', result)


if __name__ == '__main__':
    unittest.main()
