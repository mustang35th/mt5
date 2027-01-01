"""Check exact observation links and the normal chart's frozen comparison UI."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common import test_elliot_panel as panel
from Common import test_correction_history as history
from Common import test_m5_observation_history_reader as observation
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp
from Common.test_m5_observation_history_reader import resolve_refresh_intervals


def identity_fixture():
    source = observation.READER.with_name('M5ObservationIdentity.mqh').read_text(encoding='utf-8-sig')
    methods = observation.extracted_methods(source, ('matches', 'hasCorrectionKey'))
    return 'public static class M5ObservationIdentity {\n' + methods + '}\n'


def summary_sql_fixture(builder):
    selector = observation.READER.with_name("H1ObservationRepresentative.mqh").read_text(encoding="utf-8-sig")
    methods = observation.extracted_methods(selector, ("hourRepresentativeIndex",))
    methods += observation.extracted_methods(builder.replace("H1ObservationRepresentative::", ""), ("openingFilter", "build"))
    return re.sub(r'"\s*\n\s*"', '" + "', methods)


class SavedObservationCorrectionTests(unittest.TestCase):
    def test_double_lookup_is_optional_and_bound_to_the_verified_correction_id(self):
        source = history.DATABASE.read_text(encoding='utf-8-sig')
        load = method(source, 'loadObservation')
        self.assertLess(load.index('this.load(id, fromRecord)'), load.index('this.readDoubleObservation('))
        self.assertIn('ElliotCorrectionState::NOT_APPLICABLE', load)
        read = method(source, 'readDoubleObservation')
        self.assertIn('DatabaseBind(request, 0, fromRecord.id)', read)
        exists = history.sql_prepare(read, 'SELECT 1 FROM sqlite_master')
        select = history.sql_prepare(read, 'SELECT time_frame_1,')
        fixture = history.CorrectionHistoryTests()
        db = fixture.create_db()
        self.addCleanup(db.close)
        first = fixture.add_record(db, fixture.add_run(db, 'first'), state='NOT_APPLICABLE')
        second = fixture.add_record(db, fixture.add_run(db, 'second'), state='NOT_APPLICABLE')
        self.assertIsNone(db.execute(exists).fetchone())
        db.execute(history.sql_variable(method(source, 'openWriter'), 'doubles'))
        self.assertEqual(db.execute(exists).fetchone(), (1,))
        values = (16388, 16385, 0, 0, 1, 'APPLIED', '検証', 'before', 'after')
        db.execute('INSERT INTO elliot_correction_double_observations VALUES (?,?,?,?,?,?,?,?,?,?,?)',
                   (second, *values, 25))
        self.assertIsNone(db.execute(select, (first,)).fetchone())
        self.assertEqual(db.execute(select, (second,)).fetchone(), values)

    def test_restore_double_accepts_only_complete_matching_panels(self):
        db = history.DATABASE.read_text(encoding='utf-8-sig')
        frames = (ROOT / "Include/Mstng/Elliot/ElliotTimeFrameRange.mqh").read_text(encoding="utf-8-sig")
        frame_at = method(frames, "at").replace("static ENUM_TIMEFRAMES supportedTimeFrames[]", "int[] supportedTimeFrames")
        restore = panel.syntax(method(db, 'restoreDoubleObservation')).replace("ElliotTimeFrameRange.at(", "frameAt(")
        restore = restore.replace(', fromRecord.original)', ', ref fromRecord.original)')
        restore = restore.replace(', fromRecord.corrected)', ', ref fromRecord.corrected)')
        code = ('using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n'
                + panel.API + panel.table_fixture() + panel.panel_data_fixture() + history.codec_fixture()
                + history.record_fixture() + r'''
public class Trial {
 public int upperTimeFrame=16388, lowerTimeFrame=16385, upperDirection=0, lowerDirection=0, correctedDirection=1;
 public string originalPanel="",correctedPanel="",state="APPLIED",reason="test";
}
public class SavedPair:MqlApi {
 static int frameAt(int fromIndex){''' + frame_at + r'''}
 static bool restore(Trial fromTrial,ZigZagElliotCorrectionRecord fromRecord){
''' + restore + r'''}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static string Run(){
  var trial=new Trial();var record=new ZigZagElliotCorrectionRecord{symbolName="USDJPY"};
  var data=new ElliotPanelData{symbolName="USDJPY",rowCount=7};
  int[] frames={PERIOD_MN1,PERIOD_W1,PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5};
  for(int i=0;i<7;i++)data.frames[i].timeFrame=frames[i];
  data.frames[3].row.mainWave="1";
  Check(ZigZagElliotCorrectionPanelCodec.encode(data,ref trial.originalPanel),"original");
  data.frames[3].row.mainWave="3";
  Check(ZigZagElliotCorrectionPanelCodec.encode(data,ref trial.correctedPanel),"corrected");
  Check(restore(trial,record) && record.correctionTimeFrame==PERIOD_H4 && record.secondCorrectionTimeFrame==PERIOD_H1
    && record.original.frames[3].row.mainWave=="1" && record.corrected.frames[3].row.mainWave=="3","pair restored");
  trial.lowerTimeFrame=PERIOD_D1;Check(!restore(trial,record),"reverse order");trial.lowerTimeFrame=PERIOD_H1;
  trial.lowerDirection=1;Check(!restore(trial,record),"direction mismatch");trial.lowerDirection=0;
  record.symbolName="EURUSD";Check(!restore(trial,record),"foreign symbol");record.symbolName="USDJPY";
  data.frames[4].timeFrame=PERIOD_M5;
  ZigZagElliotCorrectionPanelCodec.encode(data,ref trial.correctedPanel);
  Check(!restore(trial,record),"wrong row order");
  trial.correctedPanel="broken";Check(!restore(trial,record),"corrupt payload");
  trial.state="ANALYSIS_FAILED";Check(!restore(trial,record),"failure with payload");
  trial.originalPanel="";trial.correctedPanel="";
  Check(restore(trial,record) && record.state=="ANALYSIS_FAILED" && record.reason=="test","failure reason");
  return "PASS";
 }
}
''')
        self.assertIn('PASS', run_csharp(code, '[SavedPair]::Run()'))

    def test_marker_query_limits_mode_range_and_source_without_loading_panels(self):
        builder = observation.READER.with_name('M5ObservationCorrectionSqlBuilder.mqh').read_text(encoding='utf-8-sig')
        sql = history.literal(method(builder, 'build'))
        source = history.DATABASE.read_text(encoding='utf-8-sig')
        fixture = history.CorrectionHistoryTests()
        db = fixture.create_db()
        self.addCleanup(db.close)
        db.execute(history.sql_variable(method(source, 'openWriter'), 'links'))
        for mode in ('LIVE', 'TESTER'):
            run = fixture.add_run(db, mode, mode=mode)
            for bar, state in ((300, 'APPLIED'), (600, 'ANALYSIS_FAILED'), (900, 'NONE'), (3600, 'APPLIED')):
                identifier = fixture.add_record(db, run, bar=bar, state=state)
                db.execute('INSERT INTO elliot_correction_observation_links VALUES (?,?,?,?,?,?,?,?,?)',
                           (identifier, 'obs.sqlite', 1, mode + '-original', 10, bar, 'hash', 25, 5))
        args = ['LIVE', 'USDJPY', 300, 600, 'obs.sqlite', 1]
        self.assertEqual(db.execute(sql, args).fetchall(), [
            (300, 10, 'LIVE-original', 300, 'hash', 'APPLIED', 16385),
            (600, 10, 'LIVE-original', 600, 'hash', 'ANALYSIS_FAILED', 16385)])
        methods = summary_sql_fixture(builder)
        fixture_sql = r"""
using System;
public class HourSql {
 public struct M5ObservationSummary {public long barTime,id,captureTime;}
 static int ArraySize<T>(T[] rows){return rows.Length;}
 static string IntegerToString(long time){return time.ToString();}
 public static string Run(){
  var rows=new[]{new M5ObservationSummary{barTime=300,id=1,captureTime=700},
                 new M5ObservationSummary{barTime=600,id=2,captureTime=700},
                 new M5ObservationSummary{barTime=3600,id=3}};
  if(openingFilter(rows,300)!="")throw new Exception("M5 must retain all bars");
  string result=build(rows,3600);
  rows[2].id=0;
  if(openingFilter(rows,3600)!=" AND 0")throw new Exception("no observations");
  foreach(int seconds in new[]{900,3600,14400,86400}){
    rows[0].barTime=86400;rows[1].barTime=86700;rows[2].barTime=86400+seconds;
    if(openingFilter(rows,seconds)!=" AND o.bar_time IN (86400)")throw new Exception("only recorded openings");
  }
  return result;
 }
""" + methods + "}"
        hourly_sql = run_csharp(fixture_sql, "[HourSql]::Run()").strip()
        self.assertEqual(hourly_sql, sql.replace(" ORDER BY", " AND o.bar_time IN (3600) ORDER BY"))
        hourly_args = args.copy()
        hourly_args[3] = 3600
        self.assertEqual(db.execute(hourly_sql, hourly_args).fetchall(), [
            (3600, 10, 'LIVE-original', 3600, 'hash', 'APPLIED', 16385)])
        for index, wrong in ((1, 'EURUSD'), (4, 'other.sqlite'), (5, 0)):
            mismatch = args.copy()
            mismatch[index] = wrong
            self.assertEqual(db.execute(sql, mismatch).fetchall(), [])
        db.execute('UPDATE elliot_correction_runs SET schema_version=1')
        self.assertEqual(db.execute(sql, args).fetchall(), [])
        args[0] = 'TESTER'
        self.assertEqual(len(db.execute(sql, args).fetchall()), 2)
        db.execute('UPDATE elliot_correction_runs SET schema_version=99')
        self.assertEqual(db.execute(sql, args).fetchall(), [])

    def test_refresh_cached_markers_clears_removed_rows_without_touching_observations(self):
        reader = observation.READER.with_name('M5ObservationCorrectionSummaryReader.mqh').read_text(encoding='utf-8-sig')
        reader = reader.replace("ENUM_M5_CORRECTION_SUMMARY_RESULT apply(", "int apply(")
        methods = observation.extracted_methods(reader, ('apply', 'clearStates',
                                                         'rememberTarget', 'ensureConnected', 'close'))
        # Exercise the actual connection and invalidation branches, substituting only the DB calls.
        methods = methods.replace('clearStates(fromRecords);', 'clearCalls++;clearStates(fromRecords);')
        builder = observation.READER.with_name('M5ObservationCorrectionSqlBuilder.mqh').read_text(encoding='utf-8-sig')
        methods = methods.replace('M5ObservationCorrectionSqlBuilder.build(', 'buildSql(')
        methods = methods.replace('M5ObservationCorrectionSqlBuilder.bind(', 'bind(')
        database = (ROOT / 'Include/Mstng/Database/SqliteDatabase.mqh').read_text(encoding='utf-8-sig')
        methods += observation.extracted_methods(database, ('openReadOnlyHandle',)).replace('static int openReadOnlyHandle', 'int openReadOnlyHandle')
        methods = methods.replace('SqliteDatabase.openReadOnlyHandle(', 'openReadOnlyHandle(').replace('ResetLastError();', '')
        methods = methods.replace('DatabaseYear.exists(', 'fileExists(')
        methods = methods.replace('SqliteDatabase.readDataVersion(this.handle)', 'readDataVersion()')
        methods += summary_sql_fixture(builder)
        methods += observation.extracted_methods(builder, ('bind',))
        methods = methods.replace('(int)fromCommon', 'Convert.ToInt32(fromCommon)')
        code = r'''
using System;
public struct M5ObservationSummary {
 public long id,barTime,captureTime;public string correctionState;public int correctionTimeFrame,jstTime;
}
public class Refresh {
 const int M5_CORRECTION_SUMMARY_FAILED=0,M5_CORRECTION_SUMMARY_UNCHANGED=1,M5_CORRECTION_SUMMARY_RELOADED=2;
 const int PERIOD_CURRENT=0,INVALID_HANDLE=-1,FILE_COMMON=1;
 const uint DATABASE_OPEN_COMMON=2,DATABASE_OPEN_READONLY=1;
 int handle=INVALID_HANDLE,opens,closes,queries,clearCalls,existenceChecks;
 int builds;
 static int binds,finalized;
 string openingSql="",prepared="";
 bool prepareError;
 long dataVersion,startTime,endTime,version=1;
 int displaySeconds;bool common,missing,missingFileCleared,removed,fail,commitDuringRead,openError;
 bool duplicate;
 string secondState="";
 int secondFrame;
 string fileName,observationFile,mode,symbol;
 static int ArraySize<T>(T[] rows){return rows.Length;}
 bool fileExists(string file,bool common){existenceChecks++;return !missing;}
 int DatabaseOpen(string file,uint flags){if(openError)return INVALID_HANDLE;opens++;return opens;}
 long readDataVersion(){return version;}
 static string IntegerToString(long time){return time.ToString();}
 string buildSql(M5ObservationSummary[] records,int byHour){builds++;return build(records,byHour);}
 int DatabasePrepare(int connection,string sql){queries++;prepared=sql;return prepareError?INVALID_HANDLE:1;}
 static bool DatabaseBind(int request,int index,object value){binds++;return true;}
 static void DatabaseFinalize(int request){finalized++;}
 void DatabaseClose(int target){closes++;}
 bool readStates(int request,M5ObservationSummary[] rows){
  if(!removed){rows[0].correctionState="APPLIED";rows[0].correctionTimeFrame=60;}
  if(duplicate){rows[1].correctionState="APPLIED";rows[1].correctionTimeFrame=15;}
  if(secondState!=""){rows[1].correctionState=secondState;rows[1].correctionTimeFrame=secondFrame;}
  if(commitDuringRead){version++;commitDuringRead=false;removed=true;}
  return !fail;
 }
''' + methods + r'''
 M5ObservationSummary[] rows={new M5ObservationSummary{id=8,barTime=300,jstTime=9},
                                    new M5ObservationSummary{id=9,barTime=600,jstTime=7}};
 void check(int expectedQueries,int expectedOpens,bool applied,bool retained=true,long start=300,
            string file="correction",string source="obs",string pair="USDJPY",bool shared=true,string kind="LIVE"){
  bool unchanged=queries==expectedQueries;
  int result=apply(rows,file,source,shared,kind,pair,start,900,retained);
  int expected=missing||openError||fail ? M5_CORRECTION_SUMMARY_FAILED : unchanged ? M5_CORRECTION_SUMMARY_UNCHANGED : M5_CORRECTION_SUMMARY_RELOADED;
  if(result!=expected)throw new Exception("incorrect correction refresh status");
  if(queries!=expectedQueries || opens!=expectedOpens || rows[0].correctionState!=(applied?"APPLIED":"")
    || rows[0].correctionTimeFrame!=(applied?60:0) || rows[0].id!=8 || rows[0].jstTime!=9)
    throw new Exception("stale correction or unexpected DB work: "+queries+"/"+opens+" expected "+expectedQueries+"/"+expectedOpens);
 }
 void checkMissing(bool shouldClear,bool retained=true,long start=300,long end=900,
                   string file="correction",string source="obs",string pair="USDJPY",bool shared=true,
                   string kind="LIVE",bool hourlyOnly=false){
  int previousClears=clearCalls,previousChecks=existenceChecks;
  int result=apply(rows,file,source,shared,kind,pair,start,end,retained,hourlyOnly?3600:300);
  if(existenceChecks!=previousChecks+1 || handle!=INVALID_HANDLE)
   throw new Exception("missing correction file must be checked each time without an open connection");
  if(shouldClear){
   if(result!=M5_CORRECTION_SUMMARY_FAILED || clearCalls!=previousClears+1)
    throw new Exception("disappearance or a changed target must clear corrections");
  }else if(result!=M5_CORRECTION_SUMMARY_UNCHANGED || clearCalls!=previousClears)
   throw new Exception("repeated absence must keep the same cleared display");
  if(rows[0].correctionState!="" || rows[0].correctionTimeFrame!=0 || rows[0].jstTime!=9 || rows[0].id!=8)
   throw new Exception("clearing corrections must preserve the observation and time");
 }
 void checkUpdate(string state,int frame,int expected,bool hourlyOnly=false){
  secondState=state;secondFrame=frame;version++;
  int before=queries;
  int result=apply(rows,"correction","obs",true,"LIVE","USDJPY",300,900,true,hourlyOnly?3600:300);
  if(result!=expected || queries!=before+1 || rows[1].correctionState!=state || rows[1].correctionTimeFrame!=frame
    || rows[1].id!=9 || rows[1].jstTime!=7)throw new Exception("unexpected correction update: "+state+"/"+frame);
  if(apply(rows,"correction","obs",true,"LIVE","USDJPY",300,900,true,hourlyOnly?3600:300)!=M5_CORRECTION_SUMMARY_UNCHANGED
    || queries!=before+1)throw new Exception("version was not retained after comparison");
 }
 void checkSql(string filter,bool rebuild,bool retained=true,long end=900,string pair="USDJPY",bool hourlyOnly=true){
  int before=queries,generated=builds,bound=binds,closed=finalized;
  int result=apply(rows,"correction","obs",true,"LIVE",pair,300,end,retained,hourlyOnly?3600:300);
  if(queries!=before+1 || builds!=generated+(rebuild?1:0) || !prepared.Contains("observation_common=?"+filter+" ORDER BY o.id"))
   throw new Exception("incorrect SQL reuse or representative: "+prepared);
  if(binds!=bound+(prepareError?0:6) || finalized!=closed+(prepareError?0:1))
   throw new Exception("SQL text reuse must still bind and finalize each request");
  if((result==M5_CORRECTION_SUMMARY_FAILED)!=(fail||prepareError))throw new Exception("unexpected SQL result");
  if((openingSql!="")!=(hourlyOnly && version>0 && !fail && !prepareError))throw new Exception("stale SQL cache");
 }
 void checkHourlySql(){
  const string first=" AND o.bar_time IN (3600)",second=" AND 0";
  removed=true;
  checkSql(second,true,false);
  version++;checkSql(second,false);
  rows[0].barTime=3600;rows[1].barTime=3900;checkSql(first,true,false);
  version++;checkSql(first,false);
  checkSql(first,true,end:1200);checkSql(first,true);
  checkSql(first,true,pair:"EURUSD");checkSql(first,true);
  rows[0].id=rows[1].id=0;checkSql(" AND 0",true,false);
  version++;checkSql(" AND 0",false);
  rows[0].barTime=300;rows[1].barTime=600;rows[0].id=8;rows[1].id=9;checkSql(second,true,false);
  version++;fail=true;checkSql(second,false);fail=false;checkSql(second,true);
  version++;prepareError=true;checkSql(second,false);prepareError=false;checkSql(second,true);
  version=0;checkSql(second,true);checkSql(second,true);
  version=30;checkSql(second,true);checkSql("",true,hourlyOnly:false);checkSql(second,true);
  close();checkSql(second,true);
  missing=true;checkMissing(true,hourlyOnly:true);missing=false;checkSql(second,true);
  close();
 }
 public string Run(){
  check(1,1,true,false);check(1,1,true);
  version++;removed=true;check(2,1,false);check(2,1,false);
  version++;removed=false;check(3,1,true);
  rows[0].correctionState="";check(4,1,true,false);
  check(5,1,true,false,600);check(6,1,true);
  check(7,1,true,source:"other");check(8,1,true,pair:"EURUSD");
  check(9,1,true,pair:"EURUSD",kind:"TESTER");
  check(10,2,true,file:"second");check(11,3,true,shared:false);
  missing=true;checkMissing(true,shared:false);checkMissing(false,shared:false);
  checkMissing(true);checkMissing(false);
  checkMissing(true,retained:false);checkMissing(false);
  checkMissing(true,start:600);checkMissing(true,start:600,end:1200);
  checkMissing(true);checkMissing(true,file:"second");checkMissing(true);
  checkMissing(true,source:"other");checkMissing(true);checkMissing(true,pair:"EURUSD");checkMissing(true);
  checkMissing(true,kind:"TESTER");checkMissing(true);checkMissing(true,hourlyOnly:true);
  checkMissing(false,hourlyOnly:true);close();checkMissing(true,hourlyOnly:true);
  checkMissing(true);checkMissing(false);missing=false;check(12,4,true);
  version++;fail=true;check(13,4,false);fail=false;check(14,5,true);
  version=0;check(15,5,true);check(16,5,true);
  version=9;commitDuringRead=true;check(17,5,true);check(18,5,false);
  missing=true;checkMissing(true);checkMissing(false);
  missing=false;openError=true;check(18,5,false);check(18,5,false);
  openError=false;removed=false;fail=true;check(19,6,false);check(20,7,false);
  fail=false;check(21,8,true);
  checkUpdate("",0,M5_CORRECTION_SUMMARY_RELOADED);
  checkUpdate("APPLIED",16385,M5_CORRECTION_SUMMARY_RELOADED);
  duplicate=true;checkUpdate("APPLIED",16385,M5_CORRECTION_SUMMARY_RELOADED);
  checkUpdate("APPLIED",16388,M5_CORRECTION_SUMMARY_RELOADED);
  duplicate=false;checkUpdate("ANALYSIS_FAILED",0,M5_CORRECTION_SUMMARY_RELOADED,true);
  checkUpdate("NOT_APPLICABLE",0,M5_CORRECTION_SUMMARY_RELOADED,true);
  checkUpdate("NOT_APPLICABLE",0,M5_CORRECTION_SUMMARY_RELOADED,true);
  checkUpdate("",0,M5_CORRECTION_SUMMARY_RELOADED,true);
  close();close();if(opens!=closes)throw new Exception("connection leak");
  new Refresh().checkHourlySql();
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(code, '(New-Object Refresh).Run()'))

    def test_marker_lookup_requires_exact_previous_run_and_snapshot(self):
        reader = observation.READER.with_name('M5ObservationCorrectionSummaryReader.mqh').read_text(encoding='utf-8-sig')
        code = r'''
using System;
public class M5ObservationSummary {public long barTime,id,runId;public string runUid,snapshotHash;}
public class Lookup {
 static int ArraySize<T>(T[] items){return items.Length;}
''' + identity_fixture() + observation.record_search_fixture() + observation.extracted_methods(reader, ('findObservation',)) + r'''
 public static string Run(){
  var rows=new M5ObservationSummary[2000];
  for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationSummary{
    barTime=300*(i+1),id=i+10,runId=i<1000?1:2,runUid=i<1000?"old":"new",snapshotHash="hash"};
  if(findObservation(rows,300,1,"old",10,"hash")!=0 ||
     findObservation(rows,600000,2,"new",2009,"hash")!=1999 ||
     findObservation(rows,300300,2,"new",1010,"hash")!=1000)throw new Exception("valid match");
  if(findObservation(rows,300,1,"new",10,"hash")!=-1 ||
     findObservation(rows,300,2,"old",10,"hash")!=-1 ||
     findObservation(rows,300,1,"old",11,"hash")!=-1 ||
     findObservation(rows,300,1,"old",10,"changed")!=-1 ||
     findObservation(rows,299,1,"old",10,"hash")!=-1 ||
     findObservation(rows,600300,2,"new",2009,"hash")!=-1)throw new Exception("unrelated record");
  rows[0].runUid="";
  if(findObservation(rows,300,1,"",10,"hash")!=-1)throw new Exception("missing UID");
  rows[0].runUid="old";
  rows[0].snapshotHash="";
  if(findObservation(rows,300,1,"old",10,"")!=-1)throw new Exception("missing hash");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(code, '[Lookup]::Run()'))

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
        args = ['observation.sqlite', 1, 'original-run', 10, 50, 'hash', 'USDJPY', 300, 'TESTER']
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

    def test_detail_uses_indexed_lookups_and_picks_latest_exact_match(self):
        fixture = history.CorrectionHistoryTests()
        db = fixture.create_db()
        self.addCleanup(db.close)
        source = history.DATABASE.read_text(encoding='utf-8-sig')
        db.execute(history.sql_variable(method(source, 'openWriter'), 'links'))
        query = history.sql_prepare(method(source, 'loadObservation'), 'SELECT o.id FROM ')
        args = ['obs.sqlite', 1, 'original-run', 10, 50, 'hash', 'USDJPY', 300, 'LIVE']
        matches = []
        for uid, digest in [('first', 'hash'), ('second', 'hash'), ('other', 'changed')]:
            run = fixture.add_run(db, uid, mode='LIVE')
            identifier = fixture.add_record(db, run, state='ANALYSIS_FAILED' if uid == 'first' else 'APPLIED')
            db.execute('INSERT INTO elliot_correction_observation_links VALUES (?,?,?,?,?,?,?,?,?)',
                       (identifier, *args[:5], digest, 1, 2))
            if digest == args[5]:
                matches.append(identifier)
        self.assertEqual(db.execute(query, args).fetchall(), [(max(matches),)])
        builder = observation.READER.with_name('M5ObservationCorrectionSqlBuilder.mqh').read_text(encoding='utf-8-sig')
        markers = db.execute(history.literal(method(builder, 'build')), ['LIVE', 'USDJPY', 300, 300, 'obs.sqlite', 1])
        self.assertEqual([row[5] for row in markers if row[4] == args[5]], ['ANALYSIS_FAILED', 'APPLIED'])
        args[5] = 'missing'
        self.assertIsNone(db.execute(query, args).fetchone())
        plan = '\n'.join(row[-1] for row in db.execute('EXPLAIN QUERY PLAN ' + query, args))
        self.assertIn('SEARCH o USING', plan)
        self.assertIn('SEARCH l USING', plan)

    def test_original_run_identity_accepts_matching_live_and_tester_only(self):
        db = observation.create_database()
        observation.add_run(db, source_mode='TESTER')
        identifier = observation.add_observation(db)
        source = observation.READER.read_text(encoding='utf-8-sig')
        query = history.sql_prepare(method(source, 'loadCorrectionRunUid'), 'SELECT r.run_uid FROM ')
        row = db.execute('SELECT * FROM zigzag_elliot_observations WHERE id=?', (identifier,)).fetchone()
        args = [identifier, 1, 'EURUSD', observation.BASE_TIME, row['snapshot_hash'], 'TESTER']
        self.assertEqual(tuple(db.execute(query, args).fetchone()), ('history-1',))
        args[-2] = 'different'
        self.assertIsNone(db.execute(query, args).fetchone())
        args[-2] = row['snapshot_hash']
        db.execute("UPDATE zigzag_elliot_alert_runs SET source_mode='LIVE'")
        self.assertIsNone(db.execute(query, args).fetchone())
        db.execute("UPDATE zigzag_elliot_observations SET source_mode='LIVE'")
        self.assertIsNone(db.execute(query, args).fetchone())
        args[-1] = 'LIVE'
        self.assertEqual(tuple(db.execute(query, args).fetchone()), ('history-1',))
        db.close()

    def test_double_panel_highlights_both_rows_and_keeps_h1_scope(self):
        source = panel.ElliotPanelViewTests().panel_source() + panel.PANEL_SETUP + r'''
 public static string Run(){
  Width=1800;Height=1200;
  var view=new DrawElliotPanel(0,"Panel-");ActivePanel=view;
  var saved=Data("USDJPY",true);saved.metadata="Run 10 / ID 50";
  var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",barTime=saved.savedTime,
  timeFrame=PERIOD_M5,
    correctionTimeFrame=PERIOD_H4,secondCorrectionTimeFrame=PERIOD_H1,reason="2足検証 H4・H1 SELL → BUY"};
  pair.original=Data("USDJPY",true);pair.corrected=Data("USDJPY",true);
  pair.corrected.frames[3].row.mainWave="1";pair.corrected.frames[4].row.mainWave="5";
  pair.original.frames[3].row.isBuy=0;pair.original.frames[4].row.isBuy=-1;
  view.showSaved(saved);view.updateSavedComparison(pair);view.draw();
  Check(Text("Panel-SavedComparison")=="2足補正" && Text("Panel-Title").Contains("検証：2足補正後"),"trial starts corrected");
  Check(Text("Panel-Row16388-ElliotMainWave")=="1" && Text("Panel-Row16385-ElliotMainWave")=="5","both corrections applied initially");
  Check(Text("Panel-Metadata").Contains("2足検証 H4・H1") && Text("Panel-Metadata").Contains("Run 10 / ID 50"),"pair and identity");
  view.onObjectClick("Panel-SavedOriginal");
  Check(Text("Panel-Title").Contains("検証：元波動"),"trial original label");
  view.onObjectClick("Panel-Row5-TimeFrame");
  long originalColor=Number("Panel-Row16388-Background",OBJPROP_BGCOLOR);
  Check(originalColor==48+50*256+55*65536 && Number("Panel-Row16385-TimeFrame",OBJPROP_COLOR)==clrOrange,"saved original accents");
  view.onObjectClick("Panel-SavedComparison");
  Check(Text("Panel-Title").Contains("検証：2足補正後"),"trial title");
  Check(Text("Panel-Row16388-ElliotMainWave")=="1" && Text("Panel-Row16385-ElliotMainWave")=="5","both corrected");
  foreach(string target in new[]{"16388","16385"}){
   string tip=Objects[PanelName("Row"+target+"-TimeFrame")].texts[OBJPROP_TOOLTIP];
   Check(tip.Contains("【2足補正】\n補正対象　H4・H1") && tip.Contains("基準方向　BUY"),"target tooltip");
   Check(tip.Contains("補正前　　"+(target=="16388"?"SELL":"未記録")) && tip.Contains("補正後　　BUY"),"per-frame direction");
   Check(Number("Panel-Row"+target+"-TimeFrame",OBJPROP_COLOR)==clrOrange,"saved target label");
   Check(Number("Panel-Row"+target+"-Background",OBJPROP_BGCOLOR)!=originalColor,"target color");
  }
  view.onObjectClick("Panel-SavedOriginal");
  Check(Text("Panel-Row16388-ElliotMainWave")=="3" && Text("Panel-Row16385-ElliotMainWave")=="3","restore both");
  saved.limitToH1();pair.secondCorrectionTimeFrame=PERIOD_M15;pair.reason="2足検証 H4・M15";
  view.updateSaved(saved);view.updateSavedComparison(pair,true);view.draw();
  Check(Text("Panel-Title").Contains("検証：2足補正後"),"new selection restores double correction");
  Check(!Objects.ContainsKey(PanelName("Row15-TimeFrame")) && Text("Panel-Metadata").Contains("H4・M15"),"H1 retains both names");
  pair.available=false;pair.reason="2足検証 H4・M15 失敗 / M5境界";
  view.updateSavedComparison(pair,true);view.draw();view.onObjectClick("Panel-SavedComparison");
  Check(Text("Panel-Row16388-ElliotMainWave")=="3" && Objects[PanelName("SavedComparison")].texts[OBJPROP_TOOLTIP].Contains("M5境界"),"failure uses saved original");
  Check(Number("Panel-Row16388-TimeFrame",OBJPROP_COLOR)!=clrOrange && !Objects[PanelName("Row16388-TimeFrame")].texts[OBJPROP_TOOLTIP].Contains("補正対象"),"failed pair clears accents");
  pair.clear();pair.barTime=saved.savedTime;pair.symbolName=saved.symbolName;
  view.updateSavedComparison(pair,true);view.draw();
  Check(Text("Panel-SavedComparison")=="補正後" && Text("Panel-Title").Contains("保存：元"),"no trial carried over");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', panel.run_panel_csharp(source, '[PanelFixture]::Run()'))

    def test_saved_comparison_preserves_navigation_live_return_and_frozen_data(self):
        source = panel.ElliotPanelViewTests().panel_source() + panel.PANEL_SETUP + r'''
 public static string Run(){
  Width=1800;Height=1200;
  var view=new DrawElliotPanel(0,"Panel-");ActivePanel=view;
  var latest=Data("USDJPY");latest.frames[4].row.mainWave="latest";view.updateLive(latest);
  var saved=Data("USDJPY",true);saved.savedTime=300;saved.metadata="Run 10 / ID 50";
  var comparison=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",barTime=300,correctionTimeFrame=16385,reason="補正あり H1 SELL → BUY"};
  comparison.original=Data("USDJPY",true);comparison.corrected=Data("USDJPY",true);
  comparison.original.frames[4].row.mainWave="1";comparison.corrected.frames[4].row.mainWave="5";
  comparison.original.strength.enabled=false;comparison.corrected.strength.enabled=false;
  view.showSaved(saved);view.beginDrawBatch();view.updateSavedComparison(comparison);view.endDrawBatch();
  Check(Text("Panel-Title").Contains("保存：補正後") && Text("Panel-Row16385-ElliotMainWave")=="5","starts corrected");
  ResetCounts();view.onObjectClick("Panel-SavedComparison");
  Check(DrawPasses==0 && Number("Panel-SavedComparison",OBJPROP_STATE)==0,"same corrected choice just releases button");
  view.onObjectClick("Panel-SavedFilter");ResetCounts();view.onObjectClick("Panel-SavedComparison");
  Check(DrawPasses==1 && Objects.ContainsKey(PanelName("Metadata")),"same choice closes the open filter");
  view.onObjectClick(view.getObjectPrefix()+"SavedOriginal");
  ResetCounts();view.onObjectClick("Panel-SavedOriginal");
  Check(DrawPasses==0,"same original choice skips drawing");
  view.updateSaved(saved);view.updateSavedComparison(comparison);view.draw();
  Check(Text("Panel-Title").Contains("保存：元"),"same observation keeps manual original");
  Check(Text("Panel-Row16385-ElliotMainWave")=="1","original wave is rendered");
  Check(Text("Panel-Metadata").Contains("補正あり H1 SELL → BUY"),"direction visible on original");
  Check(Objects[PanelName("Row16385-TimeFrame")].texts[OBJPROP_TOOLTIP].Contains("SELL → BUY"),"target row explained");
  Check(!Objects[PanelName("Row5-TimeFrame")].texts[OBJPROP_TOOLTIP].Contains("SELL → BUY"),"other row unchanged");
  Check(Text("Panel-SavedOriginal")=="元波動" && Text("Panel-SavedComparison")=="補正後" && Text("Panel-Live")=="現在へ","comparison and live buttons coexist");
  long accent=Number("Panel-Row16385-Background",OBJPROP_BGCOLOR);
  Check(accent!=Number("Panel-Row16408-Background",OBJPROP_BGCOLOR),"highlight distinct from another even row");
  view.onObjectClick(view.getObjectPrefix()+"SavedComparison");
  Check(Text("Panel-Title").Contains("保存：補正後"),"toggle uses saved corrected");
  Check(Text("Panel-Row16385-ElliotMainWave")=="5","corrected wave is rendered");
  Check(Number("Panel-Row16385-Background",OBJPROP_BGCOLOR)!=accent,"original and corrected row are distinct");
  view.onObjectClick(view.getObjectPrefix()+"SavedComparison");
  Check(Text("Panel-Row16385-ElliotMainWave")=="5","same button does not toggle");
  view.onObjectClick(view.getObjectPrefix()+"SavedOriginal");
  Check(Text("Panel-Row16385-ElliotMainWave")=="1","original button restores original");
  Check(Number("Panel-Row16385-Background",OBJPROP_BGCOLOR)==accent,"original accent restored");
  view.onObjectClick(view.getObjectPrefix()+"SavedComparison");
  Check(Text("Panel-Metadata").Contains("Run 10 / ID 50"),"original observation identity retained");
  Check(view.getSavedTime()==300 && view.onObjectClick(view.getObjectPrefix()+"Next")==DrawElliotPanel.ELLIOT_PANEL_ACTION_NEXT,"navigation keeps original time and route");
  Check(comparison.corrected.title=="" && comparison.corrected.savedTime!=300,"frozen pair never mutated");
  view.updateSaved(saved);view.updateSavedComparison(comparison);view.draw();
  Check(Text("Panel-Title").Contains("保存：補正後"),"periodic redraw keeps selection");
  view.onObjectClick(view.getObjectPrefix()+"SavedOriginal");
  comparison.reason="通常版：不一致";
  view.updateSavedComparison(comparison,true);view.draw();
  Check(Text("Panel-Title").Contains("保存：補正後") && Text("Panel-Metadata").Contains("不一致"),"new run defaults to corrected even on mismatch");
  comparison.available=false;view.updateSavedComparison(comparison);view.draw();
  Check(Text("Panel-Title").Contains("保存：元") && Text("Panel-Row16385-ElliotMainWave")=="3","missing correction falls back to snapshot");
  comparison.available=true;view.updateSavedComparison(comparison);view.draw();
  Check(Text("Panel-Title").Contains("保存：補正後") && Text("Panel-Row16385-ElliotMainWave")=="5","successful retry selects correction");
  Check(view.getSavedCorrectionFilter()==0 && Text("Panel-SavedFilter").Contains("全件"),"initial filter");
  int[] filters={0,-1,16408,16388,16385,15};
  for(int i=0;i<filters.Length;i++){
   view.onObjectClick(view.getObjectPrefix()+"SavedFilter");
   Check(!Objects.ContainsKey(PanelName("Metadata")) && Objects.ContainsKey(PanelName("SavedFilterOption5")),"chooser replaces metadata");
   view.onObjectClick(view.getObjectPrefix()+"SavedFilterOption"+i);
   Check(view.getSavedCorrectionFilter()==filters[i] && Objects.ContainsKey(PanelName("Metadata")),"choice restores metadata");
   Check(view.getSavedTime()==300 && Text("Panel-Title").Contains("保存：補正後"),"filter alone does not move or change comparison");
  }
  foreach(int width in new[]{1044,760,759,480,479,320}) {
   Width=width+24;view.draw();
   long left=Number("Panel-SavedComparison",OBJPROP_XDISTANCE);
   Check(Number("Panel-SavedOriginal",OBJPROP_XDISTANCE)+Number("Panel-SavedOriginal",OBJPROP_XSIZE)<=left,"comparison buttons do not overlap");
   long end=left+Number("Panel-SavedComparison",OBJPROP_XSIZE);
   long top=Number("Panel-SavedComparison",OBJPROP_YDISTANCE);
   if(top==Number("Panel-Previous",OBJPROP_YDISTANCE)) Check(end<=Number("Panel-Previous",OBJPROP_XDISTANCE),"comparison does not overlap navigation");
   else Check(end<=Number("Panel-Time",OBJPROP_XDISTANCE),"comparison does not overlap timestamp");
   if(width<480)Check(Number("Panel-Live",OBJPROP_XDISTANCE)+Number("Panel-Live",OBJPROP_XSIZE)<=Number("Panel-SavedFilter",OBJPROP_XDISTANCE),"narrow filter clears navigation");
   view.onObjectClick(view.getObjectPrefix()+"SavedFilter");
   Check(Number("Panel-SavedFilterOption5",OBJPROP_XDISTANCE)+Number("Panel-SavedFilterOption5",OBJPROP_XSIZE)<=width+12,"last option inside panel");
   view.onObjectClick(view.getObjectPrefix()+"SavedFilter");
  }
  Width=319+24;view.draw();view.onObjectClick(view.getObjectPrefix()+"SavedFilter");
  Check(view.getSavedCorrectionFilter()==0 && !Objects.ContainsKey(PanelName("SavedFilterOption0")),"compact filter cycles and wraps");
  view.onObjectClick(view.getObjectPrefix()+"SavedFilter");
  Check(view.getSavedCorrectionFilter()==-1,"compact applied filter");
  Width=1800;saved.rowCount=5;view.updateSaved(saved);view.draw();
  Check(!Objects.ContainsKey(PanelName("Row5-TimeFrame")) && Objects.ContainsKey(PanelName("Row16385-TimeFrame")),"H1 view excludes lower frames");
  view.onObjectClick(view.getObjectPrefix()+"Live");
  Check(view.getSavedCorrectionFilter()==0 && !Objects.ContainsKey(PanelName("SavedFilter")),"live return resets filter");
  Check(!view.isSavedMode() && !Objects.ContainsKey(PanelName("SavedComparison")) && !Objects.ContainsKey(PanelName("SavedOriginal")),"current return removes saved comparison");
  Check(Number("Panel-Row16385-Background",OBJPROP_BGCOLOR)!=accent,"live row does not inherit saved highlight");
  saved.savedTime=600;view.showSaved(saved);
  Check(!Objects.ContainsKey(PanelName("SavedComparison")),"next selection clears old comparison immediately");
  comparison.clear();comparison.symbolName="USDJPY";comparison.barTime=600;comparison.reason="補正対象外";
  view.updateSavedComparison(comparison);view.draw();
  Check(Objects[PanelName("SavedComparison")].texts[OBJPROP_TOOLTIP].Contains("補正対象外"),"disabled button explains reason");
  view.onObjectClick(view.getObjectPrefix()+"SavedComparison");
  Check(Text("Panel-Title").Contains("保存：元"),"unavailable comparison cannot switch");
  saved.savedAlertId=123;view.showSaved(saved);view.updateSavedComparison(comparison);view.draw();
  Check(!Objects.ContainsKey(PanelName("SavedComparison")),"alert history cannot inherit observation comparison");
  Check(!Objects.ContainsKey(PanelName("SavedFilter")),"alert history cannot inherit observation filter");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', panel.run_panel_csharp(source, '[PanelFixture]::Run()'))

    def test_comparison_reader_caches_selection_and_retries_without_reanalysis(self):
        path = ROOT/'Include/Mstng/Indicator/ZigZagElliot/Correction/M5ObservationSavedCorrection.mqh'
        source = path.read_text(encoding='utf-8-sig')
        reads = observation.extracted_methods(source, ('update', 'invalidate', 'close', 'disconnect', 'clearRecent',
                                                       'reloadComparison', 'load', 'restoreRecent'))
        reads = reads.replace('DrawElliotPanel *', 'DrawElliotPanel ')
        reads = reads.replace('DatabaseYear.exists(', 'fileExists(')
        reads = re.sub(r'DrawWorkload\.recordCheck\((correctionDetail\w+)\);', r'\1++;', reads)
        reads = reads.replace('ZigZagElliotCorrectionRecord record;', 'var record = new ZigZagElliotCorrectionRecord();')
        reads = reads.replace('fromSource.symbol, verifiedUid,', 'fromSource.symbol, ref verifiedUid,')
        # Preserve MQL value semantics for source settings and the two full panel snapshots.
        reads = reads.replace('this.source = fromSource;', 'this.source = Clone(fromSource);')
        reads = reads.replace('.data = this.comparison;', '.data = Clone(this.comparison);')
        reads = reads.replace('this.comparison = this.recent[i].data;', 'this.comparison = Clone(this.recent[i].data);')
        capacity = re.search(r'M5ObservationSavedPair recent\[(\d+)\]', source)[1]
        builder = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Observation/M5ObservationComparisonBuilder.mqh').read_text(encoding='utf-8-sig')
        comparison = observation.extracted_methods(builder, (
            'prepare', 'databaseError', 'waitingVerification', 'applyReadResult',
            'normalM5Condition', 'hasConsistentDirections', 'matchEma200'))
        comparison = comparison.replace('(ENUM_TIMEFRAMES)', '(int)')
        # Clearing the comparison on navigation must not clear the original DB record.
        for field in ('original', 'corrected'):
            comparison = comparison.replace(f'= fromRecord.{field};', f'= Clone(fromRecord.{field});')
        state = path.with_name('M5ObservationCorrectionCacheState.mqh').read_text(encoding='utf-8-sig')
        methods = observation.extracted_methods(state, ('invalidate', 'matches', 'isExpired', 'beginAttempt'))
        fixture = panel.ElliotPanelViewTests().panel_source().replace(
            'this.savedComparison = Clone(fromData);', 'CachedReader.copies++; this.savedComparison = Clone(fromData);') + r'''
public class M5ObservationSummary {public long id,runId,barTime;public int correctionTimeFrame;public string snapshotHash="",runUid="uid",correctionState="";}
public class ZigZagElliotM5ObservationHistoryReader {
 public bool verified=true;public int checks;
 public bool loadCorrectionRunUid(M5ObservationSummary row,string symbol,ref string uid,string mode){
  checks++;uid=row.runUid;return verified;
 }
}
public class M5ObservationReadSource {
 public string symbol="USDJPY",fileName="obs",mode="TESTER",correctionFile="correction",server="server";public long runId;
 public bool useCommonFolder=true;
}
public class ZigZagElliotCorrectionRecord {
 public string reason,state;
 public int originalDirection,correctedDirection,correctionTimeFrame,secondCorrectionTimeFrame;
 public ElliotPanelData original=new ElliotPanelData(),corrected=new ElliotPanelData();
}
public class M5ObservationComparisonBuilder:MqlApi {
 class TimeUtil {public static string convertTimeFrameToString(int frame){return frame==15?"M15":frame==16385?"H1":"?";}}
''' + comparison + r'''
}
public class CachedReader:MqlApi {
 const int FILE_COMMON=1;
 int correctionDetailOpens,correctionDetailReuses,correctionDetailHits,correctionDetailReads,correctionDetailErrors,correctionDetailUnversioned;
 void CheckWorkload(int opens,int reuses,int hits,int reads,int errors,int unversioned){
  if(correctionDetailOpens!=opens || correctionDetailReuses!=reuses || correctionDetailHits!=hits
    || correctionDetailReads!=reads || correctionDetailErrors!=errors || correctionDetailUnversioned!=unversioned)
   throw new Exception("wrong correction detail workload: "+string.Join(",",correctionDetailOpens,correctionDetailReuses,
      correctionDetailHits,correctionDetailReads,correctionDetailErrors,correctionDetailUnversioned));
 }
 bool exists=true;int checks,lastFolder;
 bool fileExists(string file,bool common){checks++;lastFolder=common?FILE_COMMON:0;return exists;}
 public static int copies;
 struct M5ObservationCorrectionCacheState {
  long observationId,runId,barTime;int correctionTimeFrame;string snapshotHash,runUid,correctionState,symbolName;ulong loadedTick;
''' + methods + r'''
 }
 class M5ObservationSavedPair {public M5ObservationCorrectionCacheState state;public ElliotPanelComparisonData data;}
 class Database {
  public int opens,closes,reads,result;public long version=1;public string mode="";
  public bool failOpen,opened,commit;
  public bool openReader(string file,bool common){opens++;opened=!failOpen;return opened;}
  public void close(){if(opened)closes++;opened=false;}
  public long getDataVersion(){if(!opened)throw new Exception("closed reader");return version;}
  public int loadObservation(string file,bool common,string uid,long run,long id,string hash,string symbol,long time,
                             ZigZagElliotCorrectionRecord row,string sourceMode){
   if(!opened || uid=="")throw new Exception("unverified correction");
   reads++;mode=sourceMode;row.state="APPLIED";row.correctionTimeFrame=15;row.corrected.title=id+"/"+reads;
   if(commit){version++;commit=false;}
   return result;
  }
 }
 Database database=new Database();bool connected;long dataVersion;int nextSlot;
 M5ObservationReadSource source=new M5ObservationReadSource();
 M5ObservationSavedPair[] recent=Enumerable.Range(0,''' + capacity + r''').Select(i=>new M5ObservationSavedPair()).ToArray();
 M5ObservationCorrectionCacheState cacheState=new M5ObservationCorrectionCacheState();
 string modeRead{get{return database.mode;}}
 public CachedReader(){invalidate();}
 public ElliotPanelComparisonData comparison=new ElliotPanelComparisonData();
 public static ulong now;public int reads{get{return database.reads;}} public static ulong GetTickCount64(){return now;}
''' + reads + r'''
 static void CheckNavigation(){
  var cache=new CachedReader();var db=cache.database;db.result=1;
  var source=new M5ObservationReadSource();var reader=new ZigZagElliotM5ObservationHistoryReader();
  var view=new DrawElliotPanel(0,"nav-");var saved=new ElliotPanelData{symbolName=source.symbol,allowLive=true};
  var row=new M5ObservationSummary{runId=2,snapshotHash="hash",correctionState="APPLIED",correctionTimeFrame=15};
  Action<long,int,bool> select=(id,reads,available)=>{
   row.id=id;row.barTime=saved.savedTime=id*300;view.showSaved(saved);cache.update(row,source,reader,view);
   if(db.reads!=reads || cache.comparison.available!=available || cache.comparison.barTime!=row.barTime
     || (available && !cache.comparison.corrected.title.StartsWith(id+"/")))
    throw new Exception("stale comparison or wrong query count: id="+id+" actual="+db.reads+" expected="+reads);
  };
  now=100;select(1,1,true);now=20100;select(2,2,true);now=60099;select(1,2,true);
  cache.CheckWorkload(1,2,1,2,0,0);
  if(cache.comparison.corrected.title!="1/1" || reader.checks!=3)throw new Exception("cached pair needs UID verification");
  now=60100;select(1,3,true);
  cache.invalidate();select(1,4,true);
  if(db.opens!=1 || db.closes!=0)throw new Exception("navigation and reselection must retain the reader");
  select(2,5,true);db.version++;select(1,6,true);select(2,7,true);
  db.version=0;select(1,8,true);select(2,9,true);select(1,10,true);
  cache.CheckWorkload(1,10,1,10,0,3);
  db.version=2;db.commit=true;select(2,11,true);select(1,12,true);select(2,13,true);
  db.result=0;select(3,14,false);select(2,14,true);select(3,15,false);
  reader.verified=false;select(2,15,false);
  cache.CheckWorkload(1,16,2,15,0,3);
  if(db.opened || !cache.comparison.reason.Contains("照合待ち"))throw new Exception("failed UID verification");
  reader.verified=true;db.result=1;cache.invalidate();select(2,16,true);
  db.result=-1;select(3,17,false);
  cache.CheckWorkload(2,17,2,17,1,3);
  if(db.opened)throw new Exception("failed read kept connection");
  db.result=1;select(2,18,true);
  row.runUid="new";select(2,19,true);row.snapshotHash="updated";select(2,20,true);
  row.correctionTimeFrame=16385;select(2,21,true);row.correctionState="";select(2,22,true);
  source.mode="LIVE";select(2,23,true);source.fileName="other";select(2,24,true);
  source.correctionFile="new";select(2,25,true);source.useCommonFolder=false;select(2,26,true);
  if(db.opens!=7 || db.closes!=6 || db.mode!="LIVE")throw new Exception("source switch reused previous reader");
  cache.exists=false;select(1,26,false);
  cache.CheckWorkload(7,21,2,26,1,3);
  if(db.opened)throw new Exception("missing file retained connection");
  cache.exists=true;db.failOpen=true;select(2,26,false);
  cache.CheckWorkload(7,21,2,26,2,3);
  db.failOpen=false;cache.invalidate();select(2,27,true);
  cache.close();select(2,28,true);
  for(int i=1;i<=5;i++)select(10+i,28+i,true);
  select(12,33,true);select(11,34,true);
  cache.CheckWorkload(9,28,3,34,2,3);
  cache.close();
  if(db.opened)throw new Exception("reader leaked");
 }
 public static string Run(){
  var source=new M5ObservationReadSource();
  var cache=new CachedReader();var reader=new ZigZagElliotM5ObservationHistoryReader();var view=new DrawElliotPanel(0,"cache-");
  var record=new M5ObservationSummary{id=1,runId=2,barTime=300,snapshotHash="one"};now=100;
  var result=new ElliotPanelComparisonData();
  var correction=new ZigZagElliotCorrectionRecord{state="APPLIED",correctionTimeFrame=15,originalDirection=1,correctedDirection=0};
  if(!M5ObservationComparisonBuilder.prepare(record,source.symbol,result))throw new Exception("valid key");
  M5ObservationComparisonBuilder.applyReadResult(1,correction,result);
  if(!result.available || result.correctionTimeFrame!=15 || !result.reason.StartsWith("通常版M5補正：判定不能")
     || !result.reason.EndsWith("補正あり M15 BUY → SELL / 観測専用：ENTRY未判定"))
   throw new Exception("missing original cannot confirm conditions");
  int[] frames={PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5};
  var original=correction.original;
  original.rowCount=frames.Length;
  for(int i=0;i<frames.Length;i++){
   original.frames[i].timeFrame=frames[i];original.frames[i].row.hasData=true;
   original.frames[i].row.isBuy=i==3?0:1;
  }
  Action<int,int,int,int,string> checkCondition=(h4Buy,h4Sell,h1Buy,h1Sell,expected)=>{
   original.frames[1].row.isEma200Buy=h4Buy;original.frames[1].row.isEma200Sell=h4Sell;
   original.frames[2].row.isEma200Buy=h1Buy;original.frames[2].row.isEma200Sell=h1Sell;
   M5ObservationComparisonBuilder.applyReadResult(1,correction,result);
   if(!result.available || !result.reason.StartsWith("通常版M5補正："+expected)
      || !result.reason.Contains("ENTRY未判定"))throw new Exception("M5 "+expected+" => "+result.reason);
  };
  correction.originalDirection=0;correction.correctedDirection=1;
  checkCondition(1,0,1,0,"一致（EMA200 H4 BUY・H1 BUY）");
  if(!result.reason.EndsWith("補正あり M15 SELL → BUY / 観測専用：ENTRY未判定"))
   throw new Exception("saved reverse direction");
  M5ObservationComparisonBuilder.prepare(record,source.symbol,result);
  correction.correctionTimeFrame=16385;correction.secondCorrectionTimeFrame=15;
  checkCondition(1,0,1,0,"判定不能");
  original.frames[2].row.isBuy=0;
  checkCondition(0,1,1,0,"不一致（EMA200 H4 SELL・H1 BUY）");
  checkCondition(1,0,0,0,"不一致（EMA200 H4 BUY・H1 NONE）");
  checkCondition(-1,-1,1,0,"判定不能");
  checkCondition(1,0,1,1,"判定不能");
  checkCondition(1,0,1,0,"一致");
  if(!result.available || result.secondCorrectionTimeFrame!=15 || !result.reason.Contains("2足検証 H1・M15 SELL → BUY"))
   throw new Exception("double result");
  correction.originalDirection=1;correction.correctedDirection=0;
  for(int i=0;i<frames.Length;i++)original.frames[i].row.isBuy=1-original.frames[i].row.isBuy;
  checkCondition(0,1,0,1,"一致（EMA200 H4 SELL・H1 SELL）");
  checkCondition(0,1,1,0,"不一致");
  original.frames[4].row.hasData=false;
  checkCondition(0,1,0,1,"判定不能");
  M5ObservationComparisonBuilder.prepare(record,source.symbol,result);
  correction.state="ANALYSIS_FAILED";correction.reason="M5境界";
  M5ObservationComparisonBuilder.applyReadResult(1,correction,result);
  if(result.available || !result.reason.Contains("H1・M15 失敗 / M5境界"))throw new Exception("double failure");
  correction.secondCorrectionTimeFrame=0;
  M5ObservationComparisonBuilder.prepare(record,source.symbol,result);
  if(result.secondCorrectionTimeFrame!=0)throw new Exception("stale second frame");
  correction.state="INPUT_INVALID";
  M5ObservationComparisonBuilder.applyReadResult(1,correction,result);
  if(result.available || result.correctionTimeFrame!=0 || !result.reason.StartsWith("補正判定不能"))throw new Exception("stale comparison");
  M5ObservationComparisonBuilder.applyReadResult(0,correction,result);
  if(!result.reason.StartsWith("補正記録なし"))throw new Exception("missing record");
  M5ObservationComparisonBuilder.applyReadResult(-1,correction,result);
  if(!result.reason.StartsWith("補正DBの読込失敗"))throw new Exception("read error");
  var saved=new ElliotPanelData{symbolName="USDJPY",savedTime=300,allowLive=true};
  view.showSaved(saved);
  cache.update(record,source,reader,view);
  cache.update(record,source,reader,view);
  if(cache.reads!=1 || cache.modeRead!="TESTER")throw new Exception("same selection re-read or wrong mode");
  if(copies!=1)throw new Exception("redundant panel copy");
  view.showSaved(saved);
  cache.update(record,source,reader,view);
  if(cache.reads!=1 || copies!=2 || !view.hasSavedComparison())throw new Exception("reopened panel not restored from cache");
  now=60099;cache.update(record,source,reader,view);
  cache.CheckWorkload(1,0,0,1,0,0);
  if(cache.reads!=1)throw new Exception("retry too early");
  now=60100;cache.update(record,source,reader,view);
  if(cache.reads!=2 || copies!=3)throw new Exception("missing data not retried");
  record.snapshotHash="changed";cache.update(record,source,reader,view);
  if(cache.reads!=3)throw new Exception("changed content reused");
  record.runId=3;cache.update(record,source,reader,view);
  if(cache.reads!=4)throw new Exception("different run reused");
  record.id=0;cache.update(record,source,reader,view);
  if(cache.reads!=4 || cache.comparison.available)throw new Exception("missing record retained pair");
  source.mode="LIVE";source.correctionFile="correction-live";
  record.id=5;cache.update(record,source,reader,view);
  if(cache.reads!=5 || cache.modeRead!="LIVE")throw new Exception("LIVE correction cannot load");
  record.correctionState="APPLIED";
  cache.update(record,source,reader,view);
  if(cache.reads!=6)throw new Exception("delayed correction did not invalidate comparison");
  record.runUid="other";
  cache.update(record,source,reader,view);
  if(cache.reads!=7)throw new Exception("changed UID reused");
  record.runUid="";
  cache.update(record,source,reader,view);
  int previousCopies=copies;
  cache.update(record,source,reader,view);
  if(cache.reads!=7 || copies!=previousCopies)throw new Exception("missing UID should cache unavailable comparison");
  record.runUid="other";
  cache.update(record,source,reader,view);
  cache.invalidate();
  cache.update(record,source,reader,view);
  if(cache.reads!=9)throw new Exception("explicit reselection must force a read");
  record.barTime+=300;
  cache.update(record,source,reader,view);
  if(cache.reads!=10)throw new Exception("bar change reused previous selection");
  if(cache.lastFolder!=FILE_COMMON)throw new Exception("common folder not checked");
  cache.exists=false;cache.invalidate();int beforeChecks=cache.checks;
  source.useCommonFolder=false;cache.update(record,source,reader,view);
  if(cache.reads!=10 || cache.lastFolder!=0 || !cache.comparison.reason.Contains("見つかりません"))
   throw new Exception("missing local DB should skip lookup and connection");
  cache.exists=true;now+=59999;
  cache.update(record,source,reader,view);
  if(cache.checks!=beforeChecks+1 || cache.reads!=10)throw new Exception("missing file retry too early");
  now++;
  cache.update(record,source,reader,view);
  if(cache.reads!=11)throw new Exception("created DB not detected");
  source.symbol="EURUSD";source.useCommonFolder=true;cache.update(record,source,reader,view);
  if(cache.reads!=12)throw new Exception("symbol change reused previous selection");
  CheckNavigation();
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(resolve_refresh_intervals(fixture) + identity_fixture(), '[CachedReader]::Run()'))
        self.assertNotIn('analyze(', source)


if __name__ == '__main__':
    unittest.main()
