"""Exercise production display refresh flow and SQLite change detection."""
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_chart_view_cache import direct_view_reads
import re
import sqlite3
import tempfile
import unittest

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp, extracted_methods, marker_symbol_fixture, observation_limit_fixture
from Common.test_m5_observation_history_reader import m5_bar_time_fixture, projection_fixture, qualify_projection, resolve_refresh_intervals
from Timing.test_auxiliary_update_schedule import schedule_class
from Timing.test_elliot_analysis_schedule import analysis_schedule_fixture, resolve_update_intervals
from Observation.Display.test_m5_observation_update_timing import with_read_paths


DISPLAY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Observation/Display/M5ObservationDisplayController.mqh'
READER = ROOT / 'Include/Mstng/Database/Query/ZigZagElliotM5ObservationHistoryReader.mqh'


def read_state_class():
    """Translate the production state class, keeping lifecycle and decision branches."""
    source = (DISPLAY.parents[1] / 'Read/M5ObservationReadState.mqh').read_text(encoding='utf-8-sig')
    source = source[source.index('class M5ObservationReadState'):source.rindex('};') + 2]
    policy = (DISPLAY.parents[1] / 'Read/M5ObservationReusePolicy.mqh').read_text(encoding='utf-8-sig')
    policy = policy[policy.index('struct M5ObservationReusePolicy'):policy.rindex('};') + 2]
    policy = policy.replace('struct M5ObservationReusePolicy', 'public class M5ObservationReusePolicy').replace(') const', ')')
    policy = re.sub(r'^    (?=(bool|datetime|long|ulong) \w+;)', '    public ', policy, flags=re.M)
    source = policy + '\n' + source.replace('class M5ObservationReadState', 'public class M5ObservationReadState')
    source = source.replace('M5ObservationReusePolicy reuse;', 'M5ObservationReusePolicy reuse=new M5ObservationReusePolicy();')
    source = re.sub(r'^\s*(public|private):\s*$', '', source, flags=re.M)
    source = re.sub(r'\bconst\s+', '', source).replace('datetime', 'long')
    source = re.sub(r'^    (?=(?:(?:bool|long|ulong|void|string)\s+\w+|M5ObservationReadState)\()', '    public ', source, flags=re.M)
    source = source.replace('MathMin(', 'Math.Min(')
    return m5_bar_time_fixture() + resolve_refresh_intervals(source.replace("::", "."))


def record_updater_class():
    source = (DISPLAY.parents[1] / 'Update/M5ObservationRecordUpdater.mqh').read_text(encoding='utf-8-sig')
    source = source[source.index('class M5ObservationRecordUpdater'):source.rindex('};') + 2]
    source = source.replace('class M5ObservationRecordUpdater', 'public class M5ObservationRecordUpdater')
    source = source.replace('public:', '').replace('private:', '').replace('ENUM_M5_OBSERVATION_UPDATE_RESULT', 'int')
    source = source.replace('    static ', '    public static ')
    source = re.sub(r'(?<!const )M5ObservationHistoryRecord &from(Records|Previous)\[\]',
                    r'ref M5ObservationHistoryRecord[] from\1', source)
    source = re.sub(r'\bconst\s+', '', source).replace('datetime', 'long')
    source = source.replace('prepareRecords(fromRecords, previous,', 'prepareRecords(ref fromRecords, ref previous,')
    source = source.replace('int &fromIndex', 'ref int fromIndex')
    source = re.sub(r'seekRecordAtTime\((\w+), (\w+),', r'seekRecordAtTime(\1, ref \2,', source)
    source = re.sub(r'\b(\w+) &(\w+)\[\]', r'\1[] \2', source)
    source = source.replace('M5ObservationRecordCounts &fromCounts', 'M5ObservationRecordCounts fromCounts')
    counts = (DISPLAY.parents[1] / 'Update/M5ObservationRecordCounts.mqh').read_text(encoding='utf-8-sig')
    counts = counts[counts.index('class M5ObservationRecordCounts'):counts.rindex('};') + 2]
    counts = counts.replace('public:', '').replace('private:', '').replace('const ', '').replace(') const', ')')
    counts = re.sub(r'^    (void|int) (\w+)\(', r'    public \1 \2(', counts, flags=re.M)
    source = 'public ' + counts.replace('&fromRecord', 'fromRecord') + '\n' + source
    source = source.replace('M5ObservationHistoryRecord previous[];', 'M5ObservationHistoryRecord[] previous=new M5ObservationHistoryRecord[0];')
    source = re.sub(r'ArrayResize\((fromPrevious|fromRecords),', r'ArrayResize(ref \1,', source)
    source = source.replace('ArraySwap(fromRecords, fromPrevious)', 'ArraySwap(ref fromRecords, ref fromPrevious)')
    return source.replace('M5ObservationReuseRange &fromRange', 'M5ObservationReuseRange fromRange')


def read_data_fixture():
    source = READER.with_name('M5ObservationReadData.mqh').read_text(encoding='utf-8-sig')
    result = ''
    for name, body in re.findall(r'struct (M5ObservationRead\w+|M5ObservationDetailContext) \{([^}]+)\};', source):
        fields = re.sub(r'^    (?=(?:long|string|bool|M5ObservationReuseRange) )', '    public ',
                        body.replace('datetime', 'long'), flags=re.M)
        result += 'public struct ' + name + '{' + fields + '}\n'
    return result


def read_plan_fixture():
    source = READER.with_name('M5ObservationReadPlan.mqh').read_text(encoding='utf-8-sig')
    source = source[source.index('struct M5ObservationReadInterval'):source.rindex('};') + 2]
    source = source.replace('private:', '').replace('datetime', 'long').replace('const ', '').replace(') const', ')')
    source = source.replace('MathMax(', 'Math.Max(').replace(' &fromRequest', ' fromRequest').replace('struct M5ObservationReadPlan', 'class M5ObservationReadPlan')
    source = source.replace('M5ObservationReadInterval ranges[2];',
                            'public M5ObservationReadInterval[] ranges=new M5ObservationReadInterval[2];')
    return re.sub(r'^    (?=(long|int|bool|void) )', '    public ', source, flags=re.M)


def read_types_fixture():
    return projection_fixture() + 'public ' + reuse_range_fixture() + read_data_fixture() + read_plan_fixture()


def reuse_range_fixture():
    source = READER.with_name('M5ObservationReuseRange.mqh').read_text(encoding='utf-8-sig')
    source = source[source.index('struct M5ObservationReuseRange'):source.index('};')]
    source = source.replace('datetime', 'long').replace('const ', '').replace(') const', ')')
    source = source.replace('MathMax(', 'Math.Max(').replace('MathMin(', 'Math.Min(')
    return re.sub(r'^    (?=(long|bool|void) )', '    public ', source, flags=re.M) + "}\n"


class RefreshTests(unittest.TestCase):
    def test_read_state_lifecycle_and_reconciliation_boundaries(self):
        fixture = 'using System;\n' + read_state_class() + r'''
public class StateFixture {
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 public string Run(){
  var state=new M5ObservationReadState();
  Check(!state.getConnected() && state.getResolvedRunId()==0 && state.getLoadedStart()==0
   && state.getLoadedEnd()==0 && state.getLastKnownTime()==0 && state.getLastChartBarTime()==0
   && state.getLastAttemptTick()==0 && state.getLastCheckTick()==0 && state.getObservationDataVersion()==0
   && state.getObservationMaxId()==0 && state.getLastObservationFullRefreshTick()==0,"initial state");
  state.setConnected(true);state.setRunId(7);state.markChecked(900);
  state.beginAttempt(1000,3900,3950,3000,4500);
  Check(state.getLastAttemptTick()==1000 && state.getLastChartBarTime()==3900 && state.getLastKnownTime()==3950
   && state.getLoadedStart()==3000 && state.getLoadedEnd()==4500,"attempt records times and range together");
  Check(!state.canReuseObservations(1000,2,false,false),"attempt is not accepted data");
  state.accept(0,10,3000,3000,1000);
  Check(state.getReusableEnd(16000)==0 && state.getIncrementalStart(16000,3000,4500,false,false,5)==3600,
   "only range reuse requires data version");
  state.accept(2,10,3000,3000,1000);
  Check(state.getReusableEnd(60999)==3600 && state.getReusableEnd(61000)==0 && state.getReusableEnd(999)==0,
   "range reuse expires and rejects clock rollback");
  state.setRunId(0);
  Check(state.getReusableEnd(16000)==0 && state.getIncrementalStart(16000,3000,4500,false,false,5)==0,
   "both reuse paths require resolved Run");
  state.setRunId(7);
  Check(state.getIncrementalStart(16000,3000,4500,false,false,5)==3600,"previous M5 tail");
  Check(state.canReuseObservations(61000,2,false,false) && state.canReuseObservations(300999,2,false,false)
   && !state.canReuseObservations(301000,2,false,false),"unchanged full snapshot expires after five minutes");
  Check(state.getReusableEnd(300999,true)==3600 && state.getReusableEnd(301000,true)==0,
   "H1 range overlap still expires at five minutes");
  Check(state.getStablePrefixEnd(60999,4200)==0 && state.getStablePrefixEnd(61000,4200)==3600
   && state.getStablePrefixEnd(301000,4200)==0,"stable prefix uses its own one to five minute window");
  Check(state.canReuseObservations(900999,2,false,false,true) && !state.canReuseObservations(901000,2,false,false,true),
   "H1 unchanged data expires 15 minutes from full read");
  Check(!state.canReuseObservations(301000,3,false,false,true) && !state.canReuseObservations(301000,2,true,false,true)
   && !state.canReuseObservations(301000,2,false,true,true) && !state.canReuseObservations(999,2,false,false,true),
   "H1 respects version, invalidation, tester and clock rollback");
  state.setRunId(0);
  Check(!state.canReuseObservations(301000,2,false,false,true),"no H1 extension without run");
  state.setRunId(7);
  Check(!state.beginCorrectionCheck(60999) && state.beginCorrectionCheck(61000)
   && !state.beginCorrectionCheck(61001),"independent correction check interval");
  state.beginAttempt(1000,3900,4200,3000,4500);
  Check(!state.canReuseObservations(61000,2,false,false,true),"new M5 slot disables extension on H1 chart");
  state.beginAttempt(1000,3900,3950,3000,4500);
  Check(state.getIncrementalStart(61000,3000,4500,false,false,5)==0
   && state.getIncrementalStart(999,3000,4500,false,false,5)==0,"expiry and clock rollback require full read");
  Check(state.getIncrementalStart(16000,2700,4500,false,false,5)==0
   && state.getIncrementalStart(16000,4500,4800,false,false,5)==0
   && state.getIncrementalStart(16000,3000,4200,false,false,5)==0,"backward or disjoint ranges require full read");
  Check(state.getIncrementalStart(16000,3000,4500,false,true,5)==0
   && state.getIncrementalStart(16000,3000,4500,true,false,5)==0
   && state.getIncrementalStart(16000,3000,4500,false,false,0)==0,"tester invalidation and empty records");
  Check(!state.canReuseObservations(16000,3,false,false) && !state.canReuseObservations(16000,2,true,false)
   && !state.canReuseObservations(16000,2,false,true),"new version invalidation and tester disable reuse");
  state.accept(3,11,3600,3000,16000);
  Check(state.canReuseObservations(60999,3,false,false) && !state.canReuseObservations(61000,3,false,false),
   "changed DB must reconcile historical edits after 60 seconds");
  Check(state.getObservationDataVersion()==3 && state.getObservationMaxId()==11
   && state.getLastObservationFullRefreshTick()==1000,"incremental acceptance keeps full refresh deadline");
  state.invalidate();
  Check(state.getObservationDataVersion()==0 && state.getObservationMaxId()==0
   && state.getLastAttemptTick()==1000 && state.getLastCheckTick()==900 && state.getResolvedRunId()==7
   && state.getLastObservationFullRefreshTick()==1000,"failure invalidates snapshot without changing schedule or run");
  Check(state.getIncrementalStart(17000,3000,4500,false,false,5)==0,"invalidated snapshot requires full read");
  state.accept(4,12,3000,3000,18000);state.setConnected(false);
  Check(!state.canReuseObservations(19000,4,false,false)
   && state.getIncrementalStart(19000,3000,4500,false,false,5)==0,"disconnected state cannot reuse");
  state.resetRange();Check(state.getLoadedStart()==0 && state.getLoadedEnd()==0 && state.getLastKnownTime()==3950,"range reset preserves known time");
  var other=new M5ObservationReadState();other.setRunId(9);
  Check(state.getResolvedRunId()==7 && other.getObservationMaxId()==0,"state instances independent");
  return "PASS state lifecycle";
 }
}'''
        self.assertIn('PASS state lifecycle', run_csharp(fixture, '(New-Object StateFixture).Run()'))

    def test_strength_application_range_reaches_saved_panel(self):
        completion = DISPLAY.with_name('M5ObservationUpdateCompletion.mqh').read_text(encoding='utf-8-sig')
        body = method(completion, 'updateStrength').replace('NULL', 'null')
        fixture = r'''
using System;
public class Context {public string symbolName="USDJPY";}
public class Loader {
 public long appliedStart=3900;public int calls;
 public void update(object config,string symbol,int[] rows,long start,long end,long known,bool force,long replaced){calls++;}
 public long getLastAppliedStartTime(){return appliedStart;}
}
public class Drawer {public long start,end;public void invalidateSavedPanel(long first,long last){start=first;end=last;}}
public class Timing {public void enter(int phase,ulong time){}}
public class Fixture {
 const int observationStrength=3,observationPrepare=0;
 Timing updateTiming=new Timing();ulong GetMicrosecondCount(){return 0;}
 object config=new object();Context marketContext=new Context();int[] records=new int[0];
 Loader strengthLoader=new Loader();Drawer drawer=new Drawer();
 void updateStrength(long fromStart,long fromEnd,long fromKnownTime,bool fromForce,long fromRecordsChangedStart,Drawer fromDrawer){
''' + body + r'''}
 public string Run(){
  updateStrength(3000,4200,3900,false,4200,drawer);
  if(drawer.start!=3900 || drawer.end!=4200)throw new Exception("strength-only suffix invalidation");
  strengthLoader.appliedStart=3000;updateStrength(3000,4200,3900,false,4200,drawer);
  if(drawer.start!=3000)throw new Exception("failure/full recovery invalidation");
  strengthLoader.appliedStart=4200;updateStrength(3000,4200,3900,false,4200,drawer);
  if(drawer.start!=drawer.end)throw new Exception("unchanged strength has empty invalidation range");
  drawer=null;updateStrength(3000,4200,3900,false,0,drawer);
  if(strengthLoader.calls!=4)throw new Exception("unbound drawer is safe");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_read_snapshot_commits_only_complete_results(self):
        reader = READER.read_text(encoding='utf-8-sig')
        methods = extracted_methods(reader, ('readRecords', 'validateRequest', 'beginSnapshot',
                                             'resolveRun', 'prepareReadPlan', 'finishSnapshot', 'acceptReadResult'))
        methods = methods.replace('M5ObservationReadSnapshot state = {};', 'var state=new M5ObservationReadSnapshot();')
        methods = methods.replace('ZeroMemory(fromResult);', 'fromResult=new M5ObservationReadResult();')
        methods = methods.replace('M5ObservationReadResult fromResult', 'ref M5ObservationReadResult fromResult')
        methods = methods.replace('acceptReadResult(state, fromResult)', 'acceptReadResult(state, ref fromResult)')
        methods = methods.replace('fromRead.context.runId, fromRead.context.analysisVersion, fromRead.context.analysisHash, fromError',
                                  'out fromRead.context.runId, out fromRead.context.analysisVersion, out fromRead.context.analysisHash, fromError')
        methods = methods.replace('fromRead.maxId, insertedStart, fromError', 'out fromRead.maxId, out insertedStart, fromError')
        methods = methods.replace('M5ObservationHistoryRecord[] fromRecords', 'List<int> fromRecords')
        methods = methods.replace('ArrayFree(fromRecords);', 'fromRecords.Clear();')
        methods = methods.replace('public ', '')
        program = 'using System;using System.Collections.Generic;\n' + read_types_fixture() + r'''
public class SnapshotReader {
 class M5ObservationReadSnapshot {
  public M5ObservationDetailContext context;public long maxId;public string signature,currentRows="";
  public bool sameSignature;public M5ObservationReadPlan plan=new M5ObservationReadPlan();
 }
 class Database {public bool isOpen(){return true;}public int getHandle(){return 1;}}
 class Snapshot {public int accepted;public void accept(string rows){accepted++;}}
 Database database=new Database();M5ObservationDetailContext detailContext;Snapshot snapshot=new Snapshot();
 class Cache {public string columnSignature="v";}
 Cache queryCache=new Cache();
 M5ObservationReadResult lastResult;string lastReadSignature="",failure,trace;
 public ulong runMicroseconds;void resetQueryTiming(){}void ResetLastError(){}ulong GetMicrosecondCount(){return 0;}
 void databaseError(string phase,string error){}void clearQueryCache(){trace+="clear ";}
 bool step(string name){trace+=name+" ";return failure!=name;}
 bool DatabaseExecute(int handle,string command){return step(command);}
 bool prepareQueries(string error){return step("prepare");}
 bool selectRun(string symbol,string mode,string server,long requested,long known,out long run,
                out string version,out string hash,string error){
  run=requested;version="v";hash="hash";return step("run");
 }
 bool readInsertedRange(string symbol,string mode,string server,long start,long end,long known,long previous,
                        out long maxId,out long inserted,string error){
  maxId=12;inserted=0;return step("plan");
 }
 bool loadPlannedRanges(M5ObservationReadRequest req,M5ObservationReadSnapshot state,
                        M5ObservationReadResult result,List<int> records,string error){
  records.Add(1);return step("load");
 }
''' + methods + r'''
 void check(string fail,long run,string expected,bool ok){
  failure=fail;trace="";int before=snapshot.accepted;
  var req=new M5ObservationReadRequest{symbol="USDJPY",server="s",mode="LIVE",
      startTime=300,endTime=900,knownTime=900,requestedRunId=run};
  var result=new M5ObservationReadResult{resolvedRunId=99};
  var rows=new List<int>{99};
  if(readRecords(req,ref result,rows,"")!=ok || trace.Trim()!=expected
     || snapshot.accepted!=before+(ok?1:0) || rows.Count!=(ok && run>0?1:0)
     || result.resolvedRunId!=(ok?run:0) || (ok && (result.readStartTime!=300 || detailContext.runId!=run
         || detailContext.symbol!=req.symbol || detailContext.knownTime!=req.knownTime)))
   throw new Exception(fail+" "+trace);
 }
 public string Run(){
  check("",-1,"",false);
  check("BEGIN",2,"BEGIN clear",false);
  check("prepare",2,"BEGIN prepare ROLLBACK clear",false);
  check("run",2,"BEGIN prepare run ROLLBACK clear",false);
  check("plan",2,"BEGIN prepare run plan ROLLBACK clear",false);
  check("load",2,"BEGIN prepare run plan load ROLLBACK clear",false);
  check("COMMIT",2,"BEGIN prepare run plan load COMMIT ROLLBACK clear",false);
  check("",2,"BEGIN prepare run plan load COMMIT",true);
  check("",0,"BEGIN prepare run COMMIT",true);
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(program, '(New-Object SnapshotReader).Run()'))

    def test_incremental_insert_query_and_full_refresh_boundaries(self):
        from Observation.Persistence.test_m5_observation_guard_contract import sql_assignments
        from Common.test_m5_observation_history_reader import create_database, add_run, add_observation, BASE_TIME
        source = READER.read_text(encoding='utf-8-sig')
        builder = READER.with_name('M5ObservationSqlBuilder.mqh').read_text(encoding='utf-8-sig')
        query = next(sql_assignments(method(builder, 'buildInsertedRangeSql')))
        db = create_database()
        try:
            add_run(db)
            first = add_observation(db)
            tail = add_observation(db, bar=BASE_TIME + 600)
            args = (tail, 'EURUSD', 'LIVE', 'Fixture-Server', BASE_TIME, BASE_TIME + 1200, BASE_TIME + 900)
            self.assertEqual(tuple(db.execute(query, args).fetchone()), (tail, 0))
            late = add_observation(db, bar=BASE_TIME + 300)
            other = add_observation(db, symbol='USDJPY', bar=BASE_TIME)
            future = add_observation(db, bar=BASE_TIME + 1200)
            self.assertEqual(tuple(db.execute(query, args).fetchone()), (future, BASE_TIME + 300))
            plan = ' '.join(row[3] for row in db.execute('EXPLAIN QUERY PLAN ' + query, args))
            self.assertIn('INTEGER PRIMARY KEY (rowid>?)', plan)
            self.assertEqual(tuple(db.execute(query, (future,) + args[1:]).fetchone()), (future, 0))
        finally:
            db.close()
        fixture = 'using System;\n' + read_types_fixture() + '''
public class Reader {
 long resolveReadStart(long fromStart,long fromEnd,long fromIncrementalStart,long fromCachedRunId,long fromRunId,
 long fromPreviousMaxId,long fromMaxId,string fromSignature,long fromInsertedStart){
  var request=new M5ObservationReadRequest {startTime=fromStart,endTime=fromEnd,incrementalStart=fromIncrementalStart,
    cachedRunId=fromCachedRunId,previousMaxId=fromPreviousMaxId};
  var plan=new M5ObservationReadPlan();
  plan.prepare(request,fromRunId,fromMaxId,fromSignature=="same",fromInsertedStart);
  Check(plan.count==1 && plan.ranges[0].startTime==plan.readStartTime && plan.ranges[0].endTime==fromEnd,"tail range");
  return plan.readStartTime;
 }
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 public string Run(){
 Check(resolveReadStart(300,1800,1200,2,2,10,12,"same",0)==1200,"tail only");
 Check(resolveReadStart(300,1800,1200,2,2,10,12,"same",600)==600,"late historical insert included");
 Check(resolveReadStart(300,1800,1200,2,3,10,12,"same",0)==300,"new run full");
 Check(resolveReadStart(300,1800,1200,2,2,10,9,"same",0)==300,"shrinking ids full");
 Check(resolveReadStart(300,1800,1200,2,2,10,12,"changed",0)==300,"schema or profile full");
 Check(resolveReadStart(300,1800,0,2,2,10,12,"same",0)==300,"forced full");
 Check(resolveReadStart(300,1800,1200,2,2,0,12,"same",0)==300,"reconnect full");
 var plan=new M5ObservationReadPlan();
 var request=new M5ObservationReadRequest {startTime=300,endTime=1800,markersOnly=true,cachedRunId=2,
    previousMaxId=10,reuseVersion=5,reuseRange=new M5ObservationReuseRange {startTime=300,endTime=1800}};
 plan.prepare(request,2,10,true,0);
 Check(plan.canReuseRange(request,2,10,true) && !plan.canReuseRange(request,2,11,true),"stable ids only");
 plan.reuse(request);
 Check(plan.count==0 && plan.reusedRange && plan.readStartTime==300,"fully covered");
 request.reuseRange.startTime=600;request.reuseRange.endTime=1500;
 plan.reuse(request);
 Check(plan.count==2 && plan.ranges[0].startTime==300 && plan.ranges[0].endTime==600
  && plan.ranges[1].startTime==1500 && plan.ranges[1].endTime==1800,"two disjoint ranges");
 request=new M5ObservationReadRequest {startTime=3600,endTime=36000,markersOnly=true,allowLiveH1Read=true,
    cachedRunId=2,previousMaxId=10,incrementalStart=35700};
 plan.prepare(request,2,12,true,0);
 Check(plan.readStartTime==32400,"hourly tail includes the earlier representative");
 plan.prepare(request,2,12,true,12000);
 Check(plan.readStartTime==10800 && !plan.canUseHourlyProjection(request),"backfill reads whole affected hour");
 request.incrementalStart=0;plan.prepare(request,2,12,true,0);
 Check(plan.canUseHourlyProjection(request),"full aligned live H1 markers");
 request.endTime--;Check(!plan.canUseHourlyProjection(request),"unaligned range");
 request.endTime++;request.allowLiveH1Read=false;
 Check(!plan.canUseHourlyProjection(request),"tester uses ordinary projection");
 return "PASS incremental boundaries";
 }}'''
        self.assertIn('PASS incremental boundaries', run_csharp(fixture, '(New-Object Reader).Run()'))

    def test_external_commits_include_same_bar_updates_deletes_and_new_runs(self):
        source = READER.read_text(encoding='utf-8-sig')
        sql = re.search(r'this.readVersion\("([^"]+)"', method(source, 'getDataVersion'))[1]
        schema_sql = re.search(r'this.readVersion\("([^"]+)"', method(source, 'prepareQueries'))[1]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'observations.sqlite'
            writer = sqlite3.connect(path)
            writer.executescript('CREATE TABLE observations(id INTEGER PRIMARY KEY, value TEXT);'
                                 'CREATE TABLE runs(id INTEGER PRIMARY KEY);')
            reader = sqlite3.connect(path.as_uri() + '?mode=ro', uri=True)
            try:
                schema = reader.execute(schema_sql).fetchone()[0]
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
                    self.assertEqual(schema, reader.execute(schema_sql).fetchone()[0])
                    version = latest
                writer.execute('INSERT INTO runs VALUES(3)')
                writer.rollback()
                self.assertEqual(version, reader.execute(sql).fetchone()[0])
                writer.execute('ALTER TABLE observations ADD COLUMN optional_value INTEGER')
                writer.commit()
                self.assertNotEqual(schema, reader.execute(schema_sql).fetchone()[0])
            finally:
                reader.close()
                writer.close()

    def test_production_refresh_skips_unchanged_but_recovers_on_changes_and_failure(self):
        source = DISPLAY.read_text(encoding='utf-8-sig')
        self.assertIn('class M5ObservationDisplayController : public M5ObservationUpdateCompletion', source)
        completion = DISPLAY.with_name('M5ObservationUpdateCompletion.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('class M5ObservationUpdateCompletion : public M5ObservationDisplayRead', completion)
        source += completion
        display_read = DISPLAY.with_name('M5ObservationDisplayRead.mqh').read_text(encoding='utf-8-sig')
        source += display_read.replace('ENUM_M5_OBSERVATION_PLAN_STATUS', 'int')

        loader = (DISPLAY.parents[1] / 'Read/M5ObservationDataLoader.mqh').read_text(encoding='utf-8-sig')

        display_update = DISPLAY.with_name('M5ObservationDisplayUpdate.mqh').read_text(encoding='utf-8-sig')
        source += display_update.replace('ENUM_M5_OBSERVATION_RECOVERY recoveryReason(', 'int recoveryReason(').replace(
            'ENUM_M5_OBSERVATION_UPDATE_RESULT applyRecords(', 'int applyRecords(')

        def adapt(name):
            loader_methods = ('read', 'ensureConnection', 'checkCacheReuse', 'prepareReadRequest',
                              'readRecords', 'handleReadFailure', 'applyReadResult')
            body = direct_view_reads(method(loader if name in loader_methods else source, name))
            body = body.replace('DrawChartViewCache::getRangeRevision()', 'rangeRevision')
            body = re.sub(r'\bconst\s+', '', body).replace('NULL', 'null').replace('::', '.')
            body = re.sub(r'\bdatetime\b', 'long', body)
            body = re.sub(r'M5ObservationHistoryRecord (saved|previous)\[\];', r'M5ObservationHistoryRecord[] \1=new M5ObservationHistoryRecord[0];', body)
            body = body.replace('long barTimes[];', 'long[] barTimes=new long[0];')
            body = body.replace('startTime, endTime, limited, fromRefresh.selectedBar)',
                                'ref startTime, ref endTime, ref limited, fromRefresh.selectedBar)')
            body = body.replace('M5ObservationRefresh refresh;', 'var refresh = new M5ObservationRefresh();')
            body = body.replace('fromRefresh, fromPlan, chartBarTime)', 'fromRefresh, fromPlan, ref chartBarTime)')
            body = body.replace('ENUM_M5_OBSERVATION_PLAN_STATUS', 'int')
            body = body.replace('M5ObservationRefreshPlan plan;', 'var plan = new M5ObservationRefreshPlan();')
            body = body.replace('readObservations(source, refresh, saved, error)',
                                'readObservations(source, refresh, ref saved, ref error)')
            body = body.replace('useCommonFolder, fromError)',
                                'useCommonFolder, ref fromError)')
            body = body.replace('prepareReadRequest(fromSource, fromState, fromRefresh, request)',
                                'prepareReadRequest(fromSource, fromState, fromRefresh, ref request)')
            body = body.replace('M5ObservationReadRequest request;', 'var request=new M5ObservationReadRequest();')
            body = body.replace('M5ObservationReadResult result = {};', 'var result=new M5ObservationReadResult();')
            body = body.replace('fromReader, fromState, fromError)', 'fromReader, fromState, ref fromError)')
            body = body.replace('fromRequest, fromResult, fromSaved, fromError)',
                                'fromRequest, ref fromResult, ref fromSaved, ref fromError)')
            body = body.replace('request, result, fromSaved, fromError)', 'request, ref result, ref fromSaved, ref fromError)')
            body = body.replace('fromRefresh, fromSaved, fromError)', 'fromRefresh, ref fromSaved, ref fromError)')
            body = body.replace('M5ObservationReadSource source;', 'var source=new M5ObservationReadSource();')
            body = body.replace('M5ObservationDisplayRange.copyDisplayBarTimes(', 'this.copyDisplayBarTimes(')
            body = body.replace('fromRefresh.knownTime, fromBarTimes,', 'fromRefresh.knownTime, ref fromBarTimes,')
            body = body.replace('M5ObservationDisplayUpdate.', '')
            body = body.replace('this.records, refresh, barTimes)', 'this.records, refresh, ref barTimes)')
            body = re.sub(r'prepareDisplayBarTimes\(([^,]+), fromRefresh, fromBarTimes\)',
                          r'prepareDisplayBarTimes(\1, fromRefresh, ref fromBarTimes)', body)
            body = body.replace('ArrayFree(this.records)', 'ArrayFree(ref this.records)')
            body = body.replace('ENUM_M5_OBSERVATION_READ_ACTION', 'int')
            body = body.replace('ENUM_M5_OBSERVATION_UPDATE_RESULT', 'int')
            body = body.replace('this.records, this.recordCounts, updateInPlace)',
                                'ref this.records, this.recordCounts, ref updateInPlace)')
            body = body.replace('update(fromRecords, fromBarTimes, fromSaved,', 'update(ref fromRecords, fromBarTimes, fromSaved,')
            return body

        fixture = r'''
using System;
public class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
public class Context {public string symbolName="CHFJPY";public int timeFrame=1,digits=5;}
public class Config {public string m5ObservationDisplayFileName="db",correctionHistoryDatabaseFileName="test-db",m5ObservationCorrectionLiveFileName="live-db";public bool m5ObservationDisplayUseCommonFolder;public long m5ObservationDisplayRunId;}
public class M5ObservationCorrectionMarkerReader {
 public static int checks;
 public int rowCount,closes;public long appliedStart,appliedEnd;public bool kept,hourlyRead;
 public void close(){closes++;}
 public int result=1;
 public int apply(M5ObservationHistoryRecord[] rows,string file,string source,bool common,string mode,string symbol,
                   long start,long end,bool retained,bool hourly){
  hourlyRead=hourly;
  checks++;rowCount=rows.Length;appliedStart=start;appliedEnd=end;kept=retained;
  if(file!=(mode=="TESTER"?"test-db":"live-db"))throw new Exception("incorrect correction database");
  return result;
 }
}
public struct M5ObservationHistoryRecord {
 public static int clears,idReads;long storedId;
 public long id {get{idReads++;return storedId;}set{storedId=value;}}
 public long barTime,runId;public int strength;public bool isPreviousRun;
 public void clear(){clears++;id=barTime=runId=0;strength=0;isPreviousRun=false;}
}
public class StrengthLoader {public int resets;public void reset(){resets++;}}
public class Subscription {public int calls;public void acquire(long id){calls++;}}
public class Drawer {
 public int invalidations,panelChanges;public long panelInvalidStart,panelInvalidEnd;
 public bool missing;public int checks;
 public bool checkMarkerObjects(){checks++;return missing;}
 public bool pendingProjection;public bool hasPendingProjection(){return pendingProjection;}
 public bool allowReuse=false;public int reuseChecks;
 public bool canKeepMarkers(bool analysis=false,bool selected=false,string status=""){reuseChecks++;return allowReuse && !missing;}
 public bool syncSelectedPanel(M5ObservationHistoryRecord[] rows,int digits){return digits==5 && rows.Length>0;}
 public void invalidateHourRepresentatives(){invalidations++;}
 public void invalidateSavedPanel(long start=0,long end=0){panelChanges++;panelInvalidStart=start;panelInvalidEnd=end;}
}
public class Reader {
 public int navigationSeconds;
 public long readStart,maxId=10,version=1,run=1;public int reads,opens;public bool fail;public Action duringRead;
 public M5ObservationHistoryRecord[] data;public long insertedStart;
 public bool reuse;public long fetched;public int queries;public bool profileChanged;
 string symbolRows="";
 bool matches(M5ObservationReadRequest fromRequest,long fromRunId,long fromMaxId,bool fromSameSignature,string fromRows){
  SNAPSHOT_MATCH
 }
 public string currentStamp="";
 const int INVALID_HANDLE=-1;
 public int finalized;
 class M5ObservationQuery {
  public Reader owner;
  int request=INVALID_HANDLE;
  QUERY_METHODS
  void DatabaseFinalize(int handle){owner.finalized++;}
 }
 void openSymbolRows(M5ObservationQuery query,M5ObservationReadRequest request,long id,out string rows){
  rows=currentStamp;query.attach(1);
 }
 string lastReadSignature="same";ulong restoreMicroseconds=0;
 public bool hasReusedRange(){return reuse;}
 public long getLastReadStartTime(){return readStart;}
 bool loadRecords(M5ObservationQuery query,M5ObservationDetailContext context,M5ObservationReadInterval interval,
    M5ObservationReadMode projection,ref M5ObservationHistoryRecord[] rows,string error,ulong restore){
  if(projection==M5ObservationReadMode.observationDetailRows)throw new Exception("unexpected detail query");
  query.close();queries++;
  var part=Array.FindAll(data,row=>row.barTime>=interval.startTime && row.barTime<interval.endTime && row.barTime<=context.knownTime);
  int at=rows.Length;Array.Resize(ref rows,at+part.Length);part.CopyTo(rows,at);fetched+=part.Length;
  return true;
 }
 public long getLastReadMaxId(){return maxId;}
 public int closes;public void close(){closes++;}
 public bool open(string file,bool common,ref string error){opens++;return true;}
 public int versions;public long getDataVersion(){versions++;return version;}
 public int getSqlRows(){return 7;}
 public ulong getRunMicroseconds(){return 10;}
 public ulong getSqlMicroseconds(){return 20;}
 public ulong getRestoreMicroseconds(){return 30;}
 public bool readRecords(M5ObservationReadRequest fromRequest,ref M5ObservationReadResult result,
    ref M5ObservationHistoryRecord[] rows,ref string error){
  result=new M5ObservationReadResult();
  if(!fromRequest.markersOnly)throw new Exception("display loader must request markers only");
  reuse=false;queries=0;fetched=0;
  reads++;if(duringRead!=null){duringRead();duringRead=null;}
  if(fail)return false;
  long selected=fromRequest.requestedRunId==0?run:fromRequest.requestedRunId;
  readStart=fromRequest.startTime;
  bool success=true;
  if(data!=null){
   long runId=selected;
   var plan=new M5ObservationReadPlan();
   var context=new M5ObservationDetailContext{runId=runId,knownTime=fromRequest.knownTime};
   string fromError=error;
   string signature=profileChanged?"changed":"same";
   rows=new M5ObservationHistoryRecord[0];
   bool sameSignature=signature==this.lastReadSignature;
   plan.prepare(fromRequest, runId, maxId, sameSignature, insertedStart);
   string currentRows="";
   READER_RANGE_LOAD
   symbolRows=currentRows;
   readStart=plan.readStartTime;reuse=plan.reusedRange;
  }else{
   rows=new[]{new M5ObservationHistoryRecord{id=1,barTime=readStart,runId=selected}};
  }
  result.resolvedRunId=selected;result.readStartTime=readStart;result.maxId=maxId;result.reusedRange=reuse;
  return success;
 }
}
public class Fixture {
 const int M5_OBSERVATION_UPDATE_OK=0,M5_OBSERVATION_UPDATE_PREVIOUS_FAILED=1,M5_OBSERVATION_UPDATE_RECORDS_FAILED=2;
 static bool showM5ObservationMarkers=true;
 bool statusDrawn;
 const int observationPrepare=0,observationDatabase=1,observationRecords=2,observationSeries=5,observationMouseSubscription=7,observationDbOpen=8,observationDbCorrection=9,observationSourceCheck=10,observationMarkerCheck=11,observationDraw=12;
 class Panel {public void setVisible(bool value){visible=value;}public void showLive(){selected=false;visible=true;}public bool selected,visible=true;public bool isSavedObservationMode(){return selected;}public bool isVisible(){return visible;}}
 Panel panel=new Panel();int syncs;
 void updateSavedCorrection(){syncs++;}
 static class DrawChartRedrawBatch {public static int requests; public static void request(int chart){requests++;}}
 const int markerPanelOnly=1,markerRetryPanel=2;
 static class DrawWorkload {public static void recordCheck(int reason){} public static void recordQuery(int rows,ulong us,bool changed,bool hit){Check(rows==7 && us==20,"query metrics");}}
 class Timing {public string reason;public void setFullReason(string reason){this.reason=reason;}public void begin(ulong time,bool view){}public void enter(int phase,ulong time){}public ENUM_M5_OBSERVATION_READ_PATH path;public void setPath(ENUM_M5_OBSERVATION_READ_PATH path){this.path=path;}
 public void setQueryTimes(ulong run,ulong sql,ulong restore){Check(run==10 && sql==20 && restore==30,"query timing order");}}
 Timing updateTiming=new Timing();ulong GetMicrosecondCount(){return now*1000;}
 const int ACCOUNT_SERVER=1,ACCOUNT_LOGIN=2,PERIOD_H1=16385;
 ulong now=1000,lastStrengthFullRefreshTick;
 ulong pollPhase=M5ObservationRefreshPolicy.resolvePollPhase("",ChartID());
 long bar=3600,known=3900,rangeStart=3000,rangeEnd=4200;
 long sourceLogin=1,login=1;
 M5ObservationReadState readState=new M5ObservationReadState();
 ulong lastAttemptTick {get{return readState.getLastAttemptTick();}}
 ulong lastObservationFullRefreshTick {get{return readState.getLastObservationFullRefreshTick();}}
 long resolvedRunId {get{return readState.getResolvedRunId();}}
 long observationDataVersion {get{return readState.getObservationDataVersion();}}
 bool connected {get{return readState.getConnected();}}
 string sourceServer="server",server="server",sourceMode="LIVE",status="";
 bool viewKept;
 Drawer drawer=new Drawer();Context marketContext=new Context();Config config=new Config();
 M5ObservationCorrectionMarkerReader savedCorrection=new M5ObservationCorrectionMarkerReader();
 M5ObservationCorrectionMarkerReader correctionMarkers=new M5ObservationCorrectionMarkerReader();
 Subscription mouseMoveSubscription=new Subscription();Reader reader=new Reader();
 M5ObservationHistoryRecord[] records=new M5ObservationHistoryRecord[0];int strengths,draws;static int resizes,failResizeAt,swaps,failSwapAt;
 M5ObservationRecordCounts recordCounts=new M5ObservationRecordCounts();
 int idReadsAtDraw;
 long[] displayTimes;
 long rangeRevision=1,checkedRangeRevision=-1;int barReads;
 int PeriodSeconds(int frame){if(frame==PERIOD_H1){return 3600;}return frame*60;}
 ulong GetTickCount64(){return now;}long TimeCurrent(){return known;}long iTime(string symbol,int frame,int shift){barReads++;return bar;}
 string AccountInfoString(int key){return server;}long AccountInfoInteger(int key){return login;}static long ChartID(){return 1;}
 static string IntegerToString(long value){return value.ToString();}
 bool getVisibleRange(ulong tick,long barTime,bool force,ref long start,ref long end,ref bool limited,long selected){start=rangeStart;end=rangeEnd;return true;}
 int copyDisplayBarTimes(Context context,long start,long end,long time,ref long[] times,bool openingsOnly){
  if(context!=marketContext)throw new Exception("display context");
  if(displayTimes!=null){times=displayTimes;return times.Length;}
  if(reader.data!=null){int count=(int)((Math.Min(end,time+1)-start+299)/300);times=new long[count];for(int i=0;i<count;i++)times[i]=start+300*i;return count;}
  times=new[]{start};return 1;
 }
 static int ArraySize<T>(T[] items){return items.Length;}
 static void ArrayFree<T>(ref T[] items){items=new T[0];}
 static int ArrayResize(ref M5ObservationHistoryRecord[] items,int count){resizes++;if(resizes==failResizeAt)return -1;Array.Resize(ref items,count);return count;}
 static bool ArraySwap(ref M5ObservationHistoryRecord[] current,ref M5ObservationHistoryRecord[] previous){
  swaps++;if(swaps==failSwapAt)return false;
  var old=current;current=previous;previous=old;return true;
 }
 StrengthLoader strengthLoader=new StrengthLoader();
 long strengthApplyStart;
 void updateStrength(long start,long end,long knownTime,bool force,long changedStart,Drawer fromDrawer){strengths++;strengthApplyStart=changedStart;}
 void redraw(){
  statusDrawn=true;draws++;idReadsAtDraw=M5ObservationHistoryRecord.idReads;
  int matched=0,supplemented=0;
  foreach(var record in records){if(record.id>0){matched++;if(record.isPreviousRun)supplemented++;}}
  Check(recordCounts.getMatched()==matched && recordCounts.getSupplemented()==supplemented,"cached counts must match full recount on every draw");
 }
'''
        policy = (DISPLAY.parents[1] / 'Update/M5ObservationRefreshPolicy.mqh').read_text(encoding='utf-8-sig')
        refresh = policy[policy.index('struct M5ObservationRefresh'):policy.index('};', policy.index('struct M5ObservationRefresh'))]
        refresh = refresh.replace('struct M5ObservationRefresh', 'class M5ObservationRefresh').replace('datetime', 'long')
        fixture += re.sub(r'^    (?=(bool|long|ulong|M5ObservationReuseRange) )', '    public ', refresh, flags=re.M) + '}\n'
        fixture = fixture.replace('public class Reader {', read_types_fixture() + 'public class Reader {')
        fixture += record_updater_class()
        rules = policy[policy.index('class M5ObservationRefreshPolicy'):policy.rindex('};') + 2]
        rules = rules.replace('public:', '').replace('    static ', '    public static ')
        rules = rules.replace('const ', '').replace(' &from', ' from').replace('::', '.').replace('datetime', 'long')
        rules = rules.replace('MathMin(', 'Math.Min(').replace('MathMax(', 'Math.Max(')
        actions = re.search(r'enum ENUM_M5_OBSERVATION_READ_ACTION\s*\{([^}]+)\}', policy)[1]
        names = [name.strip() for name in actions.split(',')]
        fixture += 'const int ' + ','.join(f'{name}={i}' for i, name in enumerate(names)) + ';\n'
        fixture += rules.replace('ENUM_M5_OBSERVATION_READ_ACTION', 'int')
        plan = (DISPLAY.parents[1] / 'Read/M5ObservationRefreshPlan.mqh').read_text(encoding='utf-8-sig')
        plan = plan[plan.index('class M5ObservationRefreshPlan'):plan.rindex('};') + 2]
        plan = plan.replace('public:', '').replace('private:', '').replace('ENUM_M5_OBSERVATION_READ_ACTION', 'int')
        plan = plan.replace('const ', '').replace(' &from', ' from').replace('::', '.').replace('datetime', 'long')
        fixture += re.sub(r'^    (?=(bool|int|void) )', '    public ', plan, flags=re.M)
        fixture += observation_limit_fixture() + marker_symbol_fixture()
        display_source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotDisplaySource.mqh').read_text(encoding='utf-8-sig')
        alerts = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/AlertHistory/DatabaseAlertMarkerLoader.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('ZigZagElliotDisplaySource::resolveMode(false)', method(alerts, 'configureSearch'))
        initialize = method(source, 'initialize')
        steps = ['validateSettings', 'initializeReadSource', 'initializeRefreshState', 'initializeDrawer']
        positions = [initialize.index('this.' + step + '(') for step in steps]
        self.assertEqual(positions, sorted(positions))
        read_source = method(source, 'initializeReadSource')
        self.assertIn('ZigZagElliotDisplaySource::resolveMode(this.config.m5ObservationDisplayTesterData)', read_source)
        self.assertIn('this.captureObservationAccount();', read_source)
        self.assertIn('this.readState.setRunId(this.config.m5ObservationDisplayRunId);', method(source, 'initializeRefreshState'))
        drawer = method(source, 'initializeDrawer')
        self.assertLess(drawer.index('if (this.drawer != NULL)'), drawer.index('this.drawer.setDetailSource('))
        self.assertLess(drawer.index('this.drawer.setDetailSource('), drawer.index('this.mouseMoveSubscription.acquire('))
        fixture += 'class ZigZagElliotDisplaySource {' + extracted_methods(display_source, ('resolveMode', 'isTesterMode')) + '}'
        display_status = DISPLAY.with_name('M5ObservationDisplayStatus.mqh').read_text(encoding='utf-8-sig')
        names = ('build', 'waiting', 'loadingRange', 'waitingChart', 'waitingIncremental', 'waitingDisplay', 'readFailed', 'recoveryMessage')
        formatter = extracted_methods(display_status, names).replace('ENUM_TIMEFRAMES', 'int').replace('ENUM_M5_OBSERVATION_RECOVERY', 'int').replace('::', '.')
        from Common.test_m5_observation_history_reader import OBSERVATION_PERIOD_API
        fixture += 'class M5ObservationDisplayStatus {' + OBSERVATION_PERIOD_API + formatter + '}'
        fixture += extracted_methods(source, ('captureObservationAccount', 'resetSource', 'releaseSource'))
        fixture += 'long MathMin(long first,long second){return Math.Min(first,second);}'
        redraw = DISPLAY.with_name('M5ObservationRedrawPolicy.mqh').read_text(encoding='utf-8-sig')
        marker_actions = re.search(r'enum ENUM_M5_MARKER_ACTION\s*\{([^}]+)\}', redraw)[1].split(',')
        fixture += 'const int ' + ','.join(f'{name.strip()}={i}' for i, name in enumerate(marker_actions)) + ';\n'
        fixture += 'bool trySyncSelectedPanel(bool fromAnalysis){' + adapt('trySyncSelectedPanel') + '}'
        fixture += 'void redrawAfterPanelAction(){' + adapt('redrawAfterPanelAction') + '}'
        fixture += 'bool canKeepAfterAnalysis(){' + adapt('canKeepAfterAnalysis') + '}'
        fixture += 'void applyMarkerAction(int fromAction){' + adapt('applyMarkerAction') + '}\n'
        redraw = redraw.replace('static ENUM_M5_MARKER_ACTION ', 'static int ')
        fixture += 'class M5ObservationRedrawPolicy {'
        fixture += 'public static int resolveWithoutRead(int fromAction,Drawer fromDrawer,bool fromRestoreMarkers,bool fromRangeChanged,Timing fromTiming){' + method(redraw, 'resolveWithoutRead') + '}'
        fixture += 'public static int resolveReuse(Drawer fromDrawer,bool fromRestoreMarkers,bool fromInvalidated,bool fromViewChanged){' + method(redraw, 'resolveReuse') + '}'
        fixture += 'public static bool canKeepMarkers(Drawer fromDrawer,bool fromRestoreMarkers,bool fromInvalidated){' + method(redraw, 'canKeepMarkers') + '}'
        fixture += 'public static bool needsRepair(Drawer fromDrawer,bool fromRestoreMarkers,bool fromRangeChanged,Timing fromTiming){' + method(redraw, 'needsRepair').replace('GetMicrosecondCount()', '0UL') + '}}'
        fixture += 'bool applyObservationReadAction(int fromAction,bool fromRangeChanged,bool fromRestoreMarkers){' + adapt('applyObservationReadAction') + '}\n'
        fixture += 'void prepareReadSource(M5ObservationReadSource fromSource){' + adapt('prepareReadSource') + '}\n'
        statuses = re.search(r'enum ENUM_M5_OBSERVATION_PLAN_STATUS\s*\{([^}]+)\}', display_read)[1].split(',')
        fixture += 'const int ' + ','.join(f'{name.strip()}={i}' for i, name in enumerate(statuses)) + ';\n'
        fixture += 'int prepareObservationPlan(bool fromViewChanged,M5ObservationRefresh fromRefresh,M5ObservationRefreshPlan fromPlan){' + adapt('prepareObservationPlan') + '}\n'
        fixture += 'bool canReuseCheckedBar(long fromBarTime,long fromKnownTime){' + adapt('canReuseCheckedBar') + '}\n'
        fixture += 'bool canSkipObservationCheck(M5ObservationRefresh fromRefresh,M5ObservationRefreshPlan fromPlan,long fromCheckedBar){' + adapt('canSkipObservationCheck') + '}\n'
        fixture += 'long readObservationBar(M5ObservationRefresh fromRefresh){' + adapt('readObservationBar') + '}\n'
        fixture += 'bool prepareObservationCheck(bool fromViewChanged,bool fromSourceChanged,M5ObservationRefresh fromRefresh,M5ObservationRefreshPlan fromPlan,ref long fromChartBarTime){' + adapt('prepareObservationCheck') + '}\n'
        fixture += 'bool prepareObservationRead(bool fromViewChanged,M5ObservationRefresh fromRefresh,bool fromRestoreMarkers,bool fromClick){' + adapt('prepareObservationRead') + '}\n'
        fixture += extracted_methods(source, ('hasObservationSourceChanged',)).replace('public bool ', 'bool ')
        fixture += 'bool prepareObservationRange(M5ObservationRefresh fromRefresh,long fromChartBarTime,bool fromForce){' + adapt('prepareObservationRange') + '}\n'
        read_source = (DISPLAY.parents[1] / 'Read/M5ObservationReadSource.mqh').read_text(encoding='utf-8-sig')
        fields = re.findall(r'^\s*(string|long|bool) (\w+);', read_source, re.M)
        fixture += 'class M5ObservationReadSource {' + ''.join(f'public {kind} {name};' for kind,name in fields)
        fixture += 'public void prepare(Config fromConfig,string fromSymbol,string fromMode,string fromServer){' + method(read_source, 'prepare') + '}'
        fixture += 'public bool isTesterMode(){' + method(read_source, 'isTesterMode').replace('::', '.') + '}}\n'
        updater = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Correction/M5ObservationCorrectionUpdater.mqh').read_text(encoding='utf-8-sig')
        plan = updater.split('struct M5ObservationCorrectionPlan {', 1)[1].split('};', 1)[0]
        fixture += 'class M5ObservationCorrectionPlan {' + re.sub(
            r'^    (bool|datetime) ', r'    public \1 ', plan, flags=re.M).replace('datetime ', 'long ') + '}'

        def correction_body(name):
            return method(updater, name).replace('M5ObservationCorrectionPlan plan;', 'var plan=new M5ObservationCorrectionPlan();')

        fixture += ('class M5ObservationCorrectionUpdater {const int M5_MARKER_READ_UNCHANGED=1;static ulong GetMicrosecondCount(){return 0;}'
                    'static void resolveCorrectionPlan(M5ObservationRefresh fromRefresh,M5ObservationCorrectionPlan fromPlan){'
                    + correction_body('resolveCorrectionPlan') + '}'
                    'static bool applyPlan(M5ObservationReadSource fromSource,M5ObservationCorrectionPlan fromPlan,'
                    'M5ObservationCorrectionMarkerReader fromMarkers,M5ObservationHistoryRecord[] fromRecords,Timing fromTiming){'
                    + correction_body('applyPlan') + '}'
                    'public static bool applyToDisplayIfDue(M5ObservationReadSource fromSource,M5ObservationRefresh fromRefresh,'
                    'M5ObservationReadState fromState,M5ObservationCorrectionMarkerReader fromMarkers,'
                    'M5ObservationHistoryRecord[] fromRecords,Timing fromTiming){' + correction_body('applyToDisplayIfDue') + '}'
                    'public static void apply(M5ObservationReadSource fromSource,M5ObservationRefresh fromRefresh,'
                    'M5ObservationCorrectionMarkerReader fromMarkers,M5ObservationHistoryRecord[] fromRecords,Timing fromTiming){'
                    + correction_body('apply') + '}}\n')
        fixture += ('class M5ObservationDataLoader {static ulong GetMicrosecondCount(){return 0;}'
                    'public static void closeConnections(Reader fromReader,M5ObservationCorrectionMarkerReader fromMarkers,'
                    'M5ObservationReadState fromState){' + method(loader, 'closeConnections') + '}'
                    'static void ensureConnection(M5ObservationReadSource fromSource,Reader fromReader,'
                    'M5ObservationReadState fromState,ref string fromError){' + adapt('ensureConnection') + '}'
                    'static bool checkCacheReuse(M5ObservationReadState fromState,M5ObservationRefresh fromRefresh){'
                    + adapt('checkCacheReuse') + '}'
                    'static bool readRecords(Reader fromReader,Timing fromTiming,M5ObservationReadRequest fromRequest,'
                    'ref M5ObservationReadResult fromResult,ref M5ObservationHistoryRecord[] fromSaved,ref string fromError){'
                    + adapt('readRecords') + '}'
                    'static void handleReadFailure(Reader fromReader,M5ObservationCorrectionMarkerReader fromMarkers,'
                    'M5ObservationReadState fromState,Timing fromTiming){' + adapt('handleReadFailure') + '}'
                    'static void prepareReadRequest(M5ObservationReadSource fromSource,M5ObservationReadState fromState,'
                    'M5ObservationRefresh fromRefresh,ref M5ObservationReadRequest fromRequest){' + adapt('prepareReadRequest') + '}'
                    'static void applyReadResult(M5ObservationReadResult fromResult,M5ObservationReadSource fromSource,'
                    'M5ObservationCorrectionMarkerReader fromMarkers,Timing fromTiming,M5ObservationRefresh fromRefresh,'
                    'M5ObservationHistoryRecord[] fromSaved){' + adapt('applyReadResult') + '}'
                    'public static bool read(M5ObservationReadSource fromSource,Reader fromReader,M5ObservationCorrectionMarkerReader fromMarkers,M5ObservationReadState fromState,'
                    'Timing fromTiming,M5ObservationRefresh fromRefresh,ref M5ObservationHistoryRecord[] fromSaved,ref string fromError){'
                    + adapt('read') + '}}\n')
        fixture += 'bool readObservations(M5ObservationReadSource fromSource,M5ObservationRefresh fromRefresh,ref M5ObservationHistoryRecord[] fromSaved,ref string fromError){' + adapt('readObservations') + '}\n'
        fixture += 'bool prepareReuseRange(Context fromMarketContext,M5ObservationHistoryRecord[] fromRecords,M5ObservationRefresh fromRefresh,ref long[] fromBarTimes){' + adapt('prepareReuseRange') + '}\n'
        fixture += 'bool prepareDisplayBarTimes(Context fromMarketContext,M5ObservationRefresh fromRefresh,ref long[] fromBarTimes){' + adapt('prepareDisplayBarTimes') + '}\n'
        fixture += ('int applyRecords(long fromResolvedRunId,M5ObservationRefresh fromRefresh,long[] fromBarTimes,'
                    'M5ObservationHistoryRecord[] fromSaved,ref M5ObservationHistoryRecord[] fromRecords,'
                    'M5ObservationRecordCounts fromCounts,ref bool fromUpdateInPlace){' + adapt('applyRecords') + '}\n')
        fixture += 'bool canUpdateRecordsInPlace(long fromResolvedRunId,M5ObservationHistoryRecord[] fromRecords,M5ObservationRefresh fromRefresh,long[] fromBarTimes){' + adapt('canUpdateRecordsInPlace') + '}\n'
        reasons = re.search(r'enum ENUM_M5_OBSERVATION_RECOVERY\s*\{([^}]+)\}', display_status)[1].split(',')
        fixture += 'const int ' + ','.join(f'{name.strip()}={i}' for i, name in enumerate(reasons)) + ';\n'
        fixture += 'int recoveryReason(int fromResult){' + adapt('recoveryReason') + '}\n'
        fixture += 'bool shouldResetRange(int fromReason){' + adapt('shouldResetRange') + '}\n'
        fixture += 'void recoverDisplay(int fromReason,string fromError=""){' + adapt('recoverDisplay') + '}\n'
        fixture += 'void applyObservationRange(M5ObservationRefresh fromRefresh,bool fromUpdateInPlace,Drawer fromDrawer){' + adapt('applyObservationRange') + '}\n'
        fixture += 'bool completeObservationUpdate(M5ObservationReadSource fromSource,M5ObservationRefresh fromRefresh,bool fromUpdateInPlace,Drawer fromDrawer){' + adapt('completeObservationUpdate') + '}\n'
        fixture += 'bool applyObservations(M5ObservationReadSource fromSource,M5ObservationRefresh fromRefresh,M5ObservationHistoryRecord[] fromSaved,long[] fromBarTimes){' + adapt('applyObservations') + '}\n'
        fixture += 'bool loadObservations(bool fromViewChanged,bool fromRestoreMarkers,long fromSelectedBar){' + adapt('loadObservations') + '}\n'
        fixture += 'bool discardInvalidSelection(){' + adapt('discardInvalidSelection') + '}\n'
        fixture += 'void maintainSelection(bool fromViewChanged,bool fromRestore){' + adapt('maintainSelection') + '}\n'
        fixture += 'void update(bool fromViewChanged=false,bool fromRestoreMarkers=false){' + adapt('update') + '}\n'
        fixture += 'bool clearReadResult(string fromStatus){' + adapt('clearReadResult') + '}\n'
        fixture += 'void finishRecovery(int fromReason){' + adapt('finishRecovery') + '}\n'
        fixture += 'void clearDisplay(string fromStatus){' + adapt('clearDisplay') + '}\n'
        loader = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Observation/Read/M5ObservationStrengthLoader.mqh').read_text(encoding='utf-8-sig')
        fixture += 'bool forceStrength(ulong fromNowTick,bool fromForce){' + method(loader, 'needsFullRefresh').replace('::', '.') + '}\n'
        fixture += r'''
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 void Poll(){now+=15000;update();}
 public string RunOnDemand(){
  showM5ObservationMarkers=false;
  Util.tester=false;
  status=M5ObservationDisplayStatus.waiting();
  int corrections=M5ObservationCorrectionMarkerReader.checks;
  update();Poll();update(true);update(false,true);
  Check(draws>0 && status.Contains("クリックで読込") && reader.opens==0 && reader.versions==0 && reader.reads==0
      && strengths==0 && barReads==0 && M5ObservationCorrectionMarkerReader.checks==corrections,"idle and scroll skip all DB access");
  Check(loadObservations(true,false,bar) && reader.reads==1 && records.Length>0 && status.Contains("クリック時点"),"first valid click reads range");
  Check(mouseMoveSubscription.calls==0,"hidden markers do not subscribe to mouse moves");
  panel.selected=true;drawer.allowReuse=true;
  int versions=reader.versions,applied=strengths;
  corrections=M5ObservationCorrectionMarkerReader.checks;
  rangeStart-=300;bar+=300;known+=300;reader.version++;
  for(int i=0;i<10;i++){Poll();update(true);canKeepAfterAnalysis();}
  Check(reader.versions==versions && reader.reads==1 && strengths==applied && syncs==0
      && M5ObservationCorrectionMarkerReader.checks==corrections,"saved panel stays on click snapshot");
  Check(loadObservations(true,false,bar) && reader.reads==2 && readState.getLoadedStart()==rangeStart,"next click reads current range");
  reader.fail=true;reader.version++;
  Check(!loadObservations(true,false,bar) && records.Length==0 && !connected,"failure clears stale observations");
  reader.fail=false;int failedReads=reader.reads;update();update(true);
  Check(reader.reads==failedReads && loadObservations(true,false,bar) && reader.reads==failedReads+1,"retry only on explicit click without throttle");
  int before=reader.reads;login++;update();
  Check(records.Length==0 && !connected && !panel.selected && reader.reads==before,"account change clears without a query");
  Check(loadObservations(true,false,bar),"new account click");
  panel.selected=true;panel.visible=false;before=reader.reads;known-=300;update();
  Check(records.Length==0 && !panel.selected && !panel.visible && reader.reads==before,"time rewind clears without reopening a closed panel");
  Util.tester=true;update();update(true);Check(reader.reads==before,"tester also waits for click");
  showM5ObservationMarkers=true;Util.tester=false;
  return "PASS on demand";
 }
 public void CheckRecovery(){
  Util.tester=false;update();int before=draws;
  drawer.pendingProjection=true;int readsBefore=reader.reads;update();
  Check(draws==before+1 && reader.reads==readsBefore,"resume pending projection without forcing database access");
  drawer.pendingProjection=false;before=draws;
  int checks=drawer.checks,reuseChecks=drawer.reuseChecks;
  applyObservationReadAction(M5_OBSERVATION_READ_SKIP,true,false);
  Check(draws==before && drawer.checks==checks,"changed range skips checks");
  drawer.allowReuse=true;
  Check(M5ObservationRedrawPolicy.resolveReuse(drawer,false,false,false)==M5_MARKER_ACTION_NONE,"routine reuse does not report a chart change");
  Check(M5ObservationRedrawPolicy.resolveReuse(drawer,false,false,true)==M5_MARKER_ACTION_KEEP_VIEW,"confirmed view can be retained");
  reuseChecks=drawer.reuseChecks;
  applyObservationReadAction(M5_OBSERVATION_READ_REDRAW,true,false);
  applyObservationReadAction(M5_OBSERVATION_READ_REDRAW,false,true);
  Check(draws==before+2 && drawer.reuseChecks==reuseChecks,"range and recovery force redraw without probing");
  Check(!M5ObservationRedrawPolicy.canKeepMarkers(drawer,false,true) && drawer.reuseChecks==reuseChecks,"correction bypasses reuse");
  drawer.allowReuse=false;before=draws;
  applyObservationReadAction(M5_OBSERVATION_READ_DEFER,false,false);
  Check(records.Length>0 && draws==before,"same range deferral retains markers");
  applyObservationReadAction(M5_OBSERVATION_READ_DEFER,false,true);
  Check(draws==before+1,"deferred read still restores markers in the same range");
  applyObservationReadAction(M5_OBSERVATION_READ_DEFER,true,true);
  Check(status==M5ObservationDisplayStatus.loadingRange() && records.Length==0 && readState.getLoadedStart()==rangeStart,"changed range deferral clears display only");
  recoverDisplay(M5_OBSERVATION_WAIT_PREVIOUS);
  Check(status==M5ObservationDisplayStatus.waitingIncremental() && readState.getLoadedEnd()==rangeEnd,"previous copy failure retains range");
  recoverDisplay(M5_OBSERVATION_WAIT_DATABASE,"busy");
  Check(status==M5ObservationDisplayStatus.readFailed("busy") && readState.getLoadedStart()==rangeStart
   && readState.getLoadedEnd()==rangeEnd,"DB failure retains range and message");
  recoverDisplay(M5_OBSERVATION_WAIT_CHART);
  Check(status==M5ObservationDisplayStatus.waitingChart() && readState.getLoadedStart()==0 && readState.getLoadedEnd()==0,"chart history wait clears range");
  Poll();
  Check(readState.getLoadedStart()==rangeStart,"reloaded range");
  recoverDisplay(M5_OBSERVATION_WAIT_DISPLAY);
  Check(status==M5ObservationDisplayStatus.waitingDisplay() && readState.getLoadedStart()==0
   && readState.getLoadedEnd()==0,"display wait clears range");
 }
 public string RunApplyRetry(){
  Util.tester=false;update();int priorStrengths=strengths;
  displayTimes=new long[0];reader.version++;reader.run=3;Poll();
  Check(connected && records.Length==0 && observationDataVersion==0 && readState.getObservationMaxId()==0
   && resolvedRunId==1 && readState.getLoadedStart()==0 && strengths==priorStrengths,"missing chart bars must not accept DB snapshot");
  displayTimes=null;update(true);
  Check(reader.reads==2,"failed chart read still respects scroll throttle");
  now+=250;update(true);
  Check(reader.reads==3 && records.Length==1 && observationDataVersion==reader.version
   && resolvedRunId==3 && strengths==priorStrengths+1,"same DB version retried after chart history recovery");
  reader.version++;reader.run=2;failResizeAt=resizes+1;Poll();failResizeAt=0;
  Check(connected && records.Length==0 && observationDataVersion==0 && readState.getObservationMaxId()==0
   && resolvedRunId==3 && strengths==priorStrengths+1,"failed replacement must not accept new run snapshot");
  Poll();
  Check(reader.reads==5 && records[0].runId==2 && observationDataVersion==reader.version
   && resolvedRunId==2 && strengths==priorStrengths+2,"new run recovered after replacement failure");
  return "PASS apply retry";
 }
 public string RunAllocationFailures(){
  Util.tester=false;reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=3000,runId=1,isPreviousRun=true,strength=8}};
  update();var original=records;int swapsBefore=swaps;
  Check(recordCounts.getMatched()==1 && recordCounts.getSupplemented()==1,"initial supplemental record");
  var times=new long[]{3000,3300};var saved=new M5ObservationHistoryRecord[0];
  failResizeAt=resizes+1;
  int result=M5ObservationRecordUpdater.update(ref records,times,saved,3300,3000,1,false,recordCounts,new M5ObservationReuseRange());
  Check(result==M5_OBSERVATION_UPDATE_RECORDS_FAILED && Object.ReferenceEquals(original,records) && swaps==swapsBefore,"failed allocation never swaps");
  Check(recordCounts.getMatched()==1 && recordCounts.getSupplemented()==1,"failed resize keeps counts");
  failResizeAt=0;failSwapAt=swaps+1;
  result=M5ObservationRecordUpdater.update(ref records,times,saved,3300,3000,1,false,recordCounts,new M5ObservationReuseRange());
  Check(result==M5_OBSERVATION_UPDATE_PREVIOUS_FAILED && Object.ReferenceEquals(original,records),"failed swap preserves input");
  Check(recordCounts.getMatched()==1 && recordCounts.getSupplemented()==1,"failed swap keeps counts");
  failSwapAt=0;
  Check(M5ObservationRecordUpdater.update(ref records,times,saved,3300,3000,1,false,recordCounts,new M5ObservationReuseRange())==M5_OBSERVATION_UPDATE_OK
   && records.Length==2 && records[0].id==1 && records[0].strength==8 && records[1].id==0,"retry preserves old prefix and missing tail");
  return "PASS allocation";
 }
 public string RunIncremental(){
  Util.tester=false;
  reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=3000,runId=1,isPreviousRun=true},
   new M5ObservationHistoryRecord{id=2,barTime=3600,runId=1}};
  update();ulong full=lastObservationFullRefreshTick;
  Check(records.Length==4 && records[0].id==1 && records[1].id==0 && records[2].id==2,"initial holes");
  records[0].strength=8;records[1].strength=7;
  int oldClears=M5ObservationHistoryRecord.clears,oldResizes=resizes;var original=records;
  reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=3000,runId=1},
   new M5ObservationHistoryRecord{id=3,barTime=3900,runId=1}};
  reader.version++;Poll();
  Check(updateTiming.path==M5_OBSERVATION_PATH_INCREMENTAL && reader.readStart==3600 && records[0].id==1 && records[2].id==0 && records[3].id==3,"merge prefix, delete tail and insert new");
  Check(strengthApplyStart==3600,"only replaced observation suffix needs strength reapplication");
  Check(drawer.panelInvalidStart==3600 && drawer.panelInvalidEnd==rangeEnd,"only replaced observations invalidate saved panel");
  Check(Object.ReferenceEquals(original,records) && resizes==oldResizes && M5ObservationHistoryRecord.clears-oldClears==1,"same grid clears only the missing tail slot without allocation");
  Check(records[0].strength==8 && records[1].strength==7 && records[0].isPreviousRun,"unchanged prefix keeps supplemental and strength data including missing records");
  Check(lastObservationFullRefreshTick==full,"incremental must not defer full reconciliation");
  reader.data=new[]{reader.data[0],new M5ObservationHistoryRecord{id=4,barTime=3300,runId=1},reader.data[1]};
  int checksBeforeInsert=M5ObservationCorrectionMarkerReader.checks;
  reader.insertedStart=3300;reader.version++;Poll();
  Check(reader.readStart==3300 && records[1].id==4,"late historical insert merges");
  Check(!correctionMarkers.kept && correctionMarkers.appliedStart==3300 && correctionMarkers.appliedEnd==rangeEnd,"incremental corrections");
  Check(M5ObservationCorrectionMarkerReader.checks==checksBeforeInsert+1,"incremental corrections applied once");
  Check(strengthApplyStart==3300,"late observation insertion invalidates strength from its time");
  reader.insertedStart=0;rangeStart=3300;rangeEnd=4500;known=4200;bar+=300;Poll();
  Check(reader.readStart==3600 && records[0].id==4 && records.Length==4,"forward range reuses overlapping prefix");
  Check(strengthApplyStart==rangeStart,"range rebuild reapplies all strength");
  reader.data=new[]{new M5ObservationHistoryRecord{id=5,barTime=4200,runId=1}};reader.version++;Poll();
  Check(reader.readStart==3300 && records[0].id==0 && records[3].id==5,"periodic full removes historical deletions");
  reader.run=2;reader.data=new[]{new M5ObservationHistoryRecord{id=6,barTime=3900,runId=2}};reader.version++;Poll();
  Check(reader.readStart==3300 && resolvedRunId==2 && records[2].id==6 && records[3].id==0,"run switch discards stale cache");
  return "PASS incremental merge";
 }
 public string RunGridChanges(){
  Util.tester=false;
  reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=3000,runId=1},
   new M5ObservationHistoryRecord{id=2,barTime=3300,runId=1},new M5ObservationHistoryRecord{id=3,barTime=3900,runId=1}};
  update();records[0].strength=9;
  displayTimes=new long[]{3000,3600,3750,3900};reader.version++;int before=M5ObservationHistoryRecord.clears,resizeBefore=resizes;
  Poll();Check(resizes-resizeBefore==1 && M5ObservationHistoryRecord.clears-before==2,"changed interior rebuilds and clears only the two missing slots");
  Check(records[0].id==1 && records[0].strength==9 && records[1].id==0 && records[2].barTime==3750,"rebuild joins preserved prefix by time");
  displayTimes=new long[]{3000,3600,3900};reader.version++;Poll();
  Check(records.Length==3 && records[2].id==3,"removed chart bar rebuilds");
  displayTimes=new long[]{3000,3300,3600,3900};reader.version++;Poll();
  Check(records.Length==4 && records[1].id==0,"new old chart bar without delta data stays unrecorded until full reconciliation");
  reader.version++;Poll();Check(records[1].id==2,"periodic full read fills restored history");
  return "PASS grid changes";
 }
 void Scroll(long start,long end,long fetched,int queries,string reason){
  int checks=M5ObservationCorrectionMarkerReader.checks,resizeBefore=resizes,swapsBefore=swaps;
  rangeStart=start;rangeEnd=end;now+=1000;update(true);
  Check(resizes-resizeBefore==1 && swaps-swapsBefore==Convert.ToInt32(reader.reuse),reason+" one resize, swap only on overlap reuse");
  Check(M5ObservationCorrectionMarkerReader.checks==checks+1,reason+" one correction lookup");
  Check(reader.fetched==fetched && reader.queries==queries,reason+" fetched="+reader.fetched+" queries="+reader.queries);
  Check(records.Length==(end-start)/300 && strengthApplyStart==start && drawer.panelInvalidStart==start && drawer.panelInvalidEnd==end,reason+" display range");
  Check(!reader.reuse || (!correctionMarkers.kept && correctionMarkers.appliedStart==rangeStart && correctionMarkers.appliedEnd==rangeEnd),reason+" full merged range");
  Check(correctionMarkers.rowCount==records.Length || !reader.reuse,reason+" corrections on merged records");
  int next=0;
  for(int i=0;i<records.Length;i++){
   long time=start+i*300;
   while(next<reader.data.Length && reader.data[next].barTime<time)next++;
   long expected=next<reader.data.Length && reader.data[next].barTime==time?reader.data[next].id:0;
   Check(records[i].barTime==time && records[i].id==expected,reason+" differs from full read at "+time);
  }
 }
 public void RunSymbolCheck(){
  Util.tester=false;marketContext.timeFrame=PERIOD_H1;known=18000;bar=known;rangeStart=3600;rangeEnd=14400;
  reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=3600,runId=1}};
  reader.currentStamp="first";update();ulong full=lastObservationFullRefreshTick;
  Check(reader.fetched==1 && records[0].id==1,"first full snapshot");
  Check(correctionMarkers.hourlyRead && correctionMarkers.rowCount==records.Length,"H1 correction uses merged display");
  reader.maxId++;reader.version++;now=full+61000;update();
  Check(reader.queries==0 && reader.finalized==2 && observationDataVersion==reader.version && lastObservationFullRefreshTick==full
      && updateTiming.path==M5_OBSERVATION_PATH_CACHE && records[0].id==1,"other symbol updates retain snapshot");
  now=full+300000;update();
  Check(lastObservationFullRefreshTick==full && updateTiming.path==M5_OBSERVATION_PATH_CACHE,"unchanged H1 skips 5 minute read");
  reader.version++;now=full+320000;update();
  Check(reader.queries==1 && lastObservationFullRefreshTick==now,"unchanged symbol expires without sliding");
  reader.version++;reader.currentStamp="replaced";reader.data[0].id=3;now+=61000;update();
  Check(reader.queries==1 && records[0].id==3,"same max id edit forces read");
  reader.version++;reader.currentStamp="";now+=61000;update();
  Check(reader.queries==1,"no stamp forces read");
 }
 public string RunH1ViewRanges(){
  Util.tester=false;marketContext.timeFrame=PERIOD_H1;known=900000;bar=known;rangeStart=3000;rangeEnd=603000;
  reader.data=new M5ObservationHistoryRecord[2020];
  for(int i=0;i<reader.data.Length;i++)reader.data[i]=new M5ObservationHistoryRecord{id=i+1,barTime=300+i*300,runId=1};
  reader.maxId=2020;update();ulong full=lastObservationFullRefreshTick;
  now=full+60000;Scroll(2700,602700,1,1,"H1 stable overlap past 60 seconds");
  Check(correctionMarkers.hourlyRead && correctionMarkers.rowCount==records.Length,"H1 scroll uses merged display");
  now=full+298000;Scroll(3000,603000,1,1,"H1 previous range near deadline");
  Check(lastObservationFullRefreshTick==full,"scroll does not slide H1 expiry");
  now=full+299000;Scroll(2700,602700,2000,1,"H1 five minute reconciliation");
  now+=60000;reader.version++;reader.data[20].id=6000;
  Scroll(3000,603000,2000,1,"H1 external edit invalidates extended reuse");
  now+=60000;reader.version++;reader.data[20].id=0;
  Scroll(2700,602700,2000,1,"H1 removal invalidates extended reuse");
  return "PASS H1 overlap";
 }
 public string RunViewRanges(){
  Util.tester=false;known=900000;bar=known;rangeStart=3000;rangeEnd=603000;
  reader.data=new M5ObservationHistoryRecord[2020];
  for(int i=0;i<reader.data.Length;i++)reader.data[i]=new M5ObservationHistoryRecord{id=i+1,barTime=300+i*300,runId=1};
  reader.maxId=2020;update();Check(updateTiming.path==M5_OBSERVATION_PATH_FULL && reader.fetched==2000,"initial full view");
  Scroll(2700,602700,1,1,"backward one bar");
  Check(updateTiming.path==M5_OBSERVATION_PATH_RANGE_DELTA,"overlap recorded as range delta");
  Scroll(3000,603000,1,1,"forward one bar");
  Scroll(3300,602700,0,0,"zoom in");
  Scroll(3000,603000,2,2,"zoom out on both sides");
  Check(lastObservationFullRefreshTick==1000,"scrolling cannot extend full reconciliation");
  now=60000;Scroll(2700,602700,2000,1,"60 second expiry");
  reader.version++;reader.data[20].id=6000;Scroll(3000,603000,2000,1,"external change");
  reader.duringRead=()=>{reader.version++;reader.data[20].id=6001;};
  Scroll(2700,602700,2000,1,"change after preflight");
  Scroll(3000,603000,2000,1,"repeat after concurrent commit");
  reader.profileChanged=true;Scroll(2700,602700,2000,1,"schema or profile changed");
  reader.profileChanged=false;reader.run=2;Scroll(3000,603000,2000,1,"different run");
  reader.maxId++;Scroll(2700,602700,2000,1,"ID limit changed");
  Util.tester=true;Scroll(3000,603000,2000,1,"tester");
  Util.tester=false;login++;Scroll(2700,602700,2000,1,"account change");
  known-=300;Scroll(3000,603000,2000,1,"clock rewind");
  Scroll(300,3000,9,1,"disjoint");
  reader.version=0;Scroll(600,3300,9,1,"version unavailable");
  return "PASS view ranges";
 }
 public string RunViewGaps(){
  var range=new M5ObservationReuseRange();
  range.prepare(3000,4500,3300,4200);
  Check(range.contains(3300) && range.contains(4199) && !range.contains(4200) && !range.contains(3299),"half-open overlap");
  range.prepare(1200,3000,3000,4200);
  Check(!range.isAvailable() && range.startTime==0 && range.endTime==0,"adjacent ranges reset both ends");
  Util.tester=false;reader.run=2;known=4200;rangeEnd=4500;
  reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=2700,runId=2},
    new M5ObservationHistoryRecord{id=2,barTime=3000,runId=1,isPreviousRun=true},
    new M5ObservationHistoryRecord{id=3,barTime=3600,runId=2},
    new M5ObservationHistoryRecord{id=4,barTime=3900,runId=2},new M5ObservationHistoryRecord{id=5,barTime=4200,runId=2}};
  update();Scroll(2700,4500,3,2,"retain hole and previous run but refresh two newest bars");
  Check(records[1].isPreviousRun && records[2].id==0 && recordCounts.getSupplemented()==1,"supplement and missing marker");
  displayTimes=new long[]{3000,3300,3900,4200};rangeStart=3000;now+=1000;update(true);
  displayTimes=null;Scroll(2700,4500,5,1,"restored history forces full read");
  now+=100;rangeStart=3000;update(true);Check(records.Length==0,"scroll retry drops outdated display");
  Scroll(3000,4500,4,1,"empty cache needs full read");
  return "PASS view gaps";
 }
 void CheckSavedPriority(){
  const int count=2000;
  long[] times=new long[count];
  var saved=new M5ObservationHistoryRecord[count];
  var displayed=new M5ObservationHistoryRecord[0];
  var counts=new M5ObservationRecordCounts();
  for(int i=0;i<count;i++){
   times[i]=300L*(i+1);
   saved[i]=new M5ObservationHistoryRecord{id=i+1,barTime=times[i],runId=1,isPreviousRun=true,strength=8};
  }
  int before=M5ObservationHistoryRecord.clears;
  Check(M5ObservationRecordUpdater.update(ref displayed,times,saved,300,300,2,false,counts,new M5ObservationReuseRange())
    ==M5_OBSERVATION_UPDATE_OK && counts.getMatched()==count && M5ObservationHistoryRecord.clears==before,
    "complete 2000-row read never clears records before replacing them");
  var overlap=new M5ObservationReuseRange{startTime=300,endTime=times[count-1]};
  var incoming=new[]{new M5ObservationHistoryRecord{id=3001,barTime=300,runId=2}};
  Check(M5ObservationRecordUpdater.update(ref displayed,times,incoming,300,300,2,false,counts,overlap)
    ==M5_OBSERVATION_UPDATE_OK && counts.getMatched()==count-1 && counts.getSupplemented()==count-2,
    "saved row replaces previous row and remaining overlap is preserved");
  Check(displayed[0].id==3001 && displayed[0].strength==0 && !displayed[0].isPreviousRun
    && displayed[1].id==2 && displayed[1].strength==8,"saved row takes precedence without losing next previous row");
  var missing=displayed[count-1];
  Check(M5ObservationHistoryRecord.clears-before==1 && missing.id==0 && missing.runId==2
    && missing.barTime==times[count-1] && missing.strength==0 && !missing.isPreviousRun,
    "outside reuse range missing slot clears all stale data");
 }
 public string RunLargeRange(){
  Util.tester=false;rangeStart=300;rangeEnd=600300;known=600000;bar=600000;
  reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=300,runId=1},
   new M5ObservationHistoryRecord{id=2,barTime=600000,runId=1}};
  update();Check(records.Length==2000,"maximum visible record count");
  var original=records;int oldClears=M5ObservationHistoryRecord.clears,oldResizes=resizes;
  int oldIdReads=M5ObservationHistoryRecord.idReads;
  reader.version++;Poll();
  Check(reader.readStart==599700 && Object.ReferenceEquals(original,records) && resizes==oldResizes
   && M5ObservationHistoryRecord.clears-oldClears==1,"2000-row range clears only the missing tail slot without allocation");
  Check(idReadsAtDraw-oldIdReads==4,"counting reads old/new IDs of only the two replaced records, not the unchanged prefix");
  reader.version++;now+=60000;update();
  ulong verified=lastObservationFullRefreshTick;
  now+=60000;known+=300;rangeEnd+=300;rangeStart+=300;update();
  Check(reader.reuse && reader.fetched==1 && records.Length==2000 && records[1998].id==2,"stable version reads tail across M5 on H1");
  Check(lastObservationFullRefreshTick==verified && correctionMarkers.rowCount==2000,"keep deadline and refresh all corrections");
  now=verified+300000;known+=300;update();
  Check(!reader.reuse && updateTiming.path==M5_OBSERVATION_PATH_FULL,"stable snapshot expires at original deadline");
  now+=60000;known+=300;reader.version++;update();
  Check(!reader.reuse && updateTiming.reason=="version-changed","external change forces reconciliation");
  CheckSavedPriority();
  return "PASS large range";
 }
 public string RunCountChanges(){
  Util.tester=false;
  reader.data=new[]{new M5ObservationHistoryRecord{id=1,barTime=3000,runId=1},
   new M5ObservationHistoryRecord{id=2,barTime=3600,runId=1,isPreviousRun=true}};
  update();Check(recordCounts.getMatched()==2 && recordCounts.getSupplemented()==1,"initial counts");
  reader.data[1].isPreviousRun=false;reader.version++;Poll();
  Check(recordCounts.getMatched()==2 && recordCounts.getSupplemented()==0,"supplemented record becomes current run");
  reader.data[1].isPreviousRun=true;reader.version++;Poll();
  Check(recordCounts.getMatched()==2 && recordCounts.getSupplemented()==1,"current record becomes supplemented");
  reader.data=new[]{reader.data[0]};reader.version++;Poll();
  Check(recordCounts.getMatched()==1 && recordCounts.getSupplemented()==0,"deleted supplemented record decrements both");
  reader.data=new M5ObservationHistoryRecord[0];reader.version++;Poll();
  Check(recordCounts.getMatched()==0 && recordCounts.getSupplemented()==0,"full read removes prefix records");
  reader.fail=true;reader.version++;Poll();
  Check(records.Length==0 && recordCounts.getMatched()==0 && recordCounts.getSupplemented()==0,"failed read clears cached counts");
  reader.fail=false;reader.data=new[]{new M5ObservationHistoryRecord{id=3,barTime=3300,runId=1,isPreviousRun=true}};reader.version++;Poll();
  Check(recordCounts.getMatched()==1 && recordCounts.getSupplemented()==1,"recovery starts fresh");
  long[] times={300,600,1200};
  Check(M5ObservationRecordUpdater.findRecordStartIndex(times,0)==0 && M5ObservationRecordUpdater.findRecordStartIndex(times,600)==1
   && M5ObservationRecordUpdater.findRecordStartIndex(times,900)==2 && M5ObservationRecordUpdater.findRecordStartIndex(times,1500)==3
   && M5ObservationRecordUpdater.findRecordStartIndex(new long[0],300)==0,"changed suffix boundaries including missing times and empty array");
  return "PASS count changes";
 }
 public string Run(){
  update();Check(reader.reads==1 && resolvedRunId==1,"initial read");
  Check(M5ObservationDisplayStatus.waiting()=="M5観測：読込待ち" && M5ObservationDisplayStatus.loadingRange()=="M5観測：表示範囲を読込中","waiting states");
  Check(M5ObservationDisplayStatus.waitingChart()=="M5観測：チャート履歴の準備待ち" && M5ObservationDisplayStatus.waitingDisplay()=="M5観測：表示用チャート履歴の準備待ち","history states");
  Check(M5ObservationDisplayStatus.waitingIncremental()=="M5観測：差分表示の準備待ち" && M5ObservationDisplayStatus.readFailed("db")=="M5観測：読取失敗 db","incremental and error states");
  Check(status=="M5保存 LIVE Run 1 / 1件（補完0件） ◆補正・×分析失敗・●対象Run・○過去Run・?記録なし","marker mode keeps legend");
  foreach(bool tester in new[]{true,false}){
   Util.tester=tester;
   Check(ZigZagElliotDisplaySource.resolveMode(false)==(tester?"TESTER":"LIVE"),"alert source follows runtime");
   foreach(bool requested in new[]{true,false}){
    sourceMode=ZigZagElliotDisplaySource.resolveMode(requested);
    Check(sourceMode==((tester||requested)?"TESTER":"LIVE"),"observation source follows runtime or explicit request");
    var selected=new M5ObservationReadSource();
    selected.prepare(config,"EURUSD",sourceMode,"server2");
    Check(selected.symbol=="EURUSD" && selected.server=="server2" && selected.mode==sourceMode
      && selected.runId==config.m5ObservationDisplayRunId && selected.fileName==config.m5ObservationDisplayFileName
      && selected.useCommonFolder==config.m5ObservationDisplayUseCommonFolder,"read source matches settings");
    Check(selected.isTesterMode()==(tester||requested) && selected.correctionFile==((tester||requested)?"test-db":"live-db"),"correction source matches observation");
   }
  }
  marketContext.timeFrame=PERIOD_H1;
  Check(M5ObservationDisplayStatus.build(sourceMode,resolvedRunId,recordCounts.getMatched(),recordCounts.getSupplemented(),marketContext.timeFrame,true)==status+" / H1足の開始時刻で照合（選択付近の最大2000枠まで）","H1 and limit guidance");
  readState.setRunId(0);
  Check(M5ObservationDisplayStatus.build(sourceMode,resolvedRunId,recordCounts.getMatched(),recordCounts.getSupplemented(),marketContext.timeFrame,false)=="M5観測：銘柄・サーバー・モードが一致する記録なし / H1足の開始時刻で照合","missing run guidance");
  readState.setRunId(1);marketContext.timeFrame=1;
  drawer.allowReuse=true;int priorDraws=draws;
  update(true,false);
  Check(viewKept && draws==priorDraws,"redundant chart notification keeps verified layout");
  drawer.missing=true;update(true,false);drawer.missing=false;
  Check(!viewKept && draws==priorDraws+1,"missing marker overrides geometry reuse");
  priorDraws=draws;
  update(false,true);
  Check(draws==priorDraws+1 && reader.reads==1,"restore markers once without polling the DB");
  priorDraws=draws;
  Poll();Poll();Poll();Check(updateTiming.path==M5_OBSERVATION_PATH_CACHE && reader.reads==1 && strengths==4,"reuse observations, strength remains independent");
  Check(draws==priorDraws,"unchanged polls skip marker preparation");
  Check(drawer.invalidations==1,"unchanged observations do not invalidate H1 representatives");
  Check(strengthApplyStart==rangeEnd && drawer.panelChanges==1,"cached observations do not invalidate panel again");
  panel.selected=true;
  Check(canKeepAfterAnalysis() && syncs==1,"stable selection synchronizes correction after analysis");
  drawer.missing=true;Check(!canKeepAfterAnalysis() && syncs==1,"missing marker needs normal pass");drawer.missing=false;
  int corrections=M5ObservationCorrectionMarkerReader.checks;
  for(int i=0;i<8;i++)Poll();
  Check(syncs==9 && DrawChartRedrawBatch.requests==9,"polls synchronize panel without marker pass");
  viewKept=true;redrawAfterPanelAction();
  Check(!viewKept && draws==priorDraws && syncs==10 && DrawChartRedrawBatch.requests==10,
    "panel operation synchronizes correction and navigation without a new marker pass");
  drawer.missing=true;redrawAfterPanelAction();drawer.missing=false;
  drawer.allowReuse=false;redrawAfterPanelAction();drawer.allowReuse=true;
  panel.visible=false;redrawAfterPanelAction();panel.visible=true;
  Util.tester=true;redrawAfterPanelAction();Util.tester=false;
  panel.selected=false;
  redrawAfterPanelAction();
  Check(draws==priorDraws+5 && syncs==10,"missing, invalid layout, closed panel, tester and live mode keep full redraw");
  priorDraws=draws;
  correctionMarkers.result=2;
  for(int i=0;i<4;i++)Poll();
  Check(draws==priorDraws+1,"correction reload redraws");
  correctionMarkers.result=0;
  for(int i=0;i<4;i++)Poll();
  Check(draws==priorDraws+2,"correction failure clears stale labels");drawer.allowReuse=false;
  Check(correctionMarkers.kept && correctionMarkers.appliedStart==rangeStart && correctionMarkers.appliedEnd==rangeEnd,"retained corrections");
  Check(reader.reads==1 && drawer.invalidations==1 && M5ObservationCorrectionMarkerReader.checks==corrections+4,
   "only correction markers reload every minute while observations are unchanged");
  Poll();Check(reader.reads==2,"five-minute full reconciliation");
  reader.version++;reader.run=2;Poll();Check(reader.reads==3 && resolvedRunId==2,"new run follows external commit");
  reader.version++;Poll();Check(reader.reads==4,"same-bar correction reloads");
  Check(drawer.invalidations==4,"each successful observation read invalidates H1 representatives");
  rangeStart-=300;Poll();Check(reader.reads==5,"scroll range reloads");
  bar+=60;Poll();Check(reader.reads==6,"new bar reloads");
  reader.version=0;Poll();Check(reader.reads==7,"unavailable version cannot suppress read");
  reader.version=10;Poll();Check(reader.reads==8,"version recovery");
  reader.version++;reader.fail=true;Poll();Check(updateTiming.path==M5_OBSERVATION_PATH_READ_FAILED && !connected && observationDataVersion==0,"failed read invalidates cache");
  Check(readState.getLoadedStart()==rangeStart && readState.getLoadedEnd()==rangeEnd,"read failure retains range");
  Check(reader.closes==1 && correctionMarkers.closes==1 && strengthLoader.resets==0 && savedCorrection.closes==1,
   "failed read closes observation and both correction readers without resetting strength");
  reader.fail=false;reader.version=1;Poll();Check(reader.reads==10 && connected,"reconnect with reused version still reads");
  reader.version++;reader.duringRead=()=>reader.version++;Poll();int reads=reader.reads;
  Poll();Check(reader.reads==reads+1,"commit during load must be seen next poll");
  login++;Poll();Check(reader.reads==reads+2,"source login change invalidates");Check(strengthLoader.resets==1,"login resets strength cache");
  Check(reader.closes==2 && correctionMarkers.closes==2 && savedCorrection.closes==2,"login releases previous source");
  known-=300;Poll();Check(reader.reads==reads+3,"clock rewind invalidates");Check(strengthLoader.resets==2,"rewind resets strength cache");
  Util.tester=true;Poll();Poll();Check(reader.reads==reads+5,"tester always reloads known-time snapshot");
  Util.tester=false;config.m5ObservationDisplayRunId=7;reader.version++;Poll();
  Check(resolvedRunId==7,"explicit run preserved");
  server="new server";Poll();
  Check(sourceServer==server && sourceLogin==login && resolvedRunId==7 && strengthLoader.resets==3,
   "server switch resets source but preserves configured run");
  lastStrengthFullRefreshTick=1000;
  Check(!forceStrength(16000,false) && !forceStrength(60999,false),"strength normally reads tail");
  Check(forceStrength(61000,false) && forceStrength(16000,true),"periodic and invalidated strength full reads");
  lastStrengthFullRefreshTick=0;Check(forceStrength(16000,false),"first/failed strength read requires full retry");
  lastStrengthFullRefreshTick=1000;Util.tester=true;Check(forceStrength(16000,false),"tester full strength read");
  return "PASS refresh lifecycle";
 }
 public string RunPhases(){
  Util.tester=false;
  foreach(string terminal in new[]{"","terminal-0","terminal-1"}){
   bool[] seconds=new bool[15];int used=0;
   for(long chart=100000;chart<100028;chart++){
    ulong phase=M5ObservationRefreshPolicy.resolvePollPhase(terminal,chart);
    Check(phase<15000 && phase%1000==0,"phase inside poll cycle");
    if(!seconds[phase/1000]){seconds[phase/1000]=true;used++;}
    var analysis=new ElliotAnalysisSchedule();analysis.setLiveSlot(terminal,chart);analysis.prepare(1);
    analysis.recordAttempt(15000);
    ulong deadline=15000;
    while(!analysis.isDue(deadline))deadline+=1000;
    Check((phase+5000-deadline%5000)%5000==2000,"analysis and DB slots separated");
    var state=new M5ObservationReadState();
    var refresh=new M5ObservationRefresh{nowTick=15000+phase,pollPhase=phase};
    state.beginAttempt(refresh.nowTick,1,1,1,2);
    refresh.nowTick+=14999;
    Check(M5ObservationRefreshPolicy.resolveAction(state,refresh,false,false,false,false)==M5_OBSERVATION_READ_SKIP,"not early");
    refresh.nowTick++;
    Check(M5ObservationRefreshPolicy.resolveAction(state,refresh,false,false,false,false)==M5_OBSERVATION_READ_FETCH,"regular deadline");
    refresh.nowTick+=47000;
    Check(M5ObservationRefreshPolicy.resolveAction(state,refresh,false,false,false,false)==M5_OBSERVATION_READ_FETCH,"delayed timer");
    state.beginAttempt(refresh.nowTick,1,1,1,2);refresh.nowTick+=1000;
    Check(M5ObservationRefreshPolicy.resolveAction(state,refresh,false,false,false,false)==M5_OBSERVATION_READ_SKIP,"no catch-up burst");
   }
   Check(used>=10,"28 charts distributed across poll cycle");
  }
  return "PASS chart phases";
 }
 public string RunScheduling(){
  // A static chart checks its range less often, but still sees every scheduled DB change.
  Util.tester=false;
  var stationary=new Fixture();
  stationary.marketContext.timeFrame=5;stationary.known=3690;
  var pollTicks=new System.Collections.Generic.List<ulong>();
  for(int i=1;i<=60;i++){
   stationary.now=(ulong)i*1000;
   stationary.reader.version++;
   int reads=stationary.reader.reads;
   stationary.update();
   if(stationary.reader.reads!=reads)pollTicks.Add(stationary.now);
  }
  Check(String.Join(",",pollTicks)=="1000,8000,23000,38000,53000" && stationary.drawer.checks==16,
   "60 ticks retain the database phase and reduce marker checks");
  Check(stationary.barReads==21,"idle time checks reuse the last verified M5 bar");
  var lag=new Fixture();lag.marketContext.timeFrame=5;lag.bar=3600;lag.known=3900;
  lag.update();lag.now+=100;lag.update();
  Check(lag.barReads==2 && lag.readState.getLastCheckedBar()==3600,"other symbol crosses M5 boundary before this chart");
  lag.bar=3900;lag.rangeRevision++;lag.now+=100;lag.update();
  Check(lag.barReads==3 && lag.readState.getLastCheckedBar()==3900,"chart bar advances while server clock is unchanged");
  lag.known=3950;lag.bar=4200;lag.rangeRevision++;lag.now+=100;lag.update();
  Check(lag.barReads==4 && lag.readState.getLastCheckedBar()==4200,"calculation revision forces series read before server clock catches up");
  lag.now+=100;lag.update();Check(lag.barReads==5,"clock behind chart cannot reuse time");
  var active=new Fixture();active.marketContext.timeFrame=PERIOD_H1;active.known=7199;
  active.update();active.now+=100;active.update();
  Check(active.barReads==1,"same H1 bar avoids a series call");
  int drawsBefore=active.draws;active.update(false,true);
  Check(active.draws==drawsBefore+1 && active.barReads==1,"queued deletion still repairs during idle interval");
  active.rangeRevision++;active.now+=100;active.update();
  Check(active.barReads==2,"history invalidation forces a fresh series check");
  active.known=7200;active.bar=7200;active.now+=100;active.update();
  Check(active.barReads==3 && active.readState.getLastCheckedBar()==7200,"first second of H1 checks new bar");
  active.now+=100;active.update(true);
  Check(active.barReads==4,"chart change checks current bar");
  active.now+=100;active.login++;active.update();
  Check(active.barReads==5,"source change checks current bar");
  active.now+=100;active.known=7199;active.bar=3600;active.update();
  Check(active.barReads==6 && active.readState.getLastCheckedBar()==3600,"rewound server clock checks actual bar");
  active.now+=100;Util.tester=true;active.update();Util.tester=false;
  Check(active.barReads==7,"tester continues reading every event");
  Util.tester=false;update();Check(reader.reads==1,"initial immediate read");
  now=2000;bar+=60;rangeStart+=300;update();
  Check(reader.reads==1,"automatic bar/range update waits for chart frame");
  now=3000;update(true);Check(reader.reads==2,"explicit chart range change immediate");
  reader.version++;ulong due=now;
  while(!AuxiliaryUpdateSchedule.isPhaseDue(due,lastAttemptTick,15000,pollPhase,false))due++;
  Check(due==8000,"chart 1 reads two seconds after analysis slot 1 in the second window");
  int before=draws;
  now=due-2001;update();Check(draws==before && drawer.checks==0,"static view skips early audit");
  drawer.missing=true;
  now=due-1;update();Check(reader.reads==2 && draws==before+1 && drawer.checks==1,"restore missing labels without reading DB");
  drawer.missing=false;
  now=due+1000;update();Check(reader.reads==3,"next timer checks changed DB");
  update();Check(reader.reads==3,"same-tick OnCalculate does not repeat");
  now+=1000;login++;update();Check(reader.reads==4,"source change bypasses regular frame");
  now+=1000;known-=300;update();Check(reader.reads==5,"clock rewind bypasses regular frame");
  Util.tester=true;now+=1000;bar+=60;update();Check(reader.reads==6,"tester bar change immediate");
  Util.tester=false;readState.markChecked(1000);readState.beginAttempt(1000,3600,3900,3000,4200);
  var check=new M5ObservationRefresh{nowTick=1100};
  var rewind=new M5ObservationRefresh{nowTick=1001,knownTime=3899,startTime=3000,endTime=4200};
  Check(M5ObservationRefreshPolicy.prepareCheck(readState,rewind,3600,false)
    && rewind.clockRewound && !rewind.barChanged,"rewind bypasses time gate without bar change");
  M5ObservationRefreshPolicy.prepareReadRange(readState,rewind,M5_OBSERVATION_READ_RESET,false,true,4);
  Check(rewind.rangeInvalidated && rewind.incrementalStart==0 && !rewind.reuseRange.isAvailable()
    && readState.getLastKnownTime()==3900,"reset disables reuse without advancing state");
  Check(M5ObservationRefreshPolicy.resolveAction(readState,check,false,false,false,false)==M5_OBSERVATION_READ_SKIP,"unchanged");
  Check(M5ObservationRefreshPolicy.resolveAction(readState,check,true,false,false,false)==M5_OBSERVATION_READ_REDRAW,"redraw only");
  Check(M5ObservationRefreshPolicy.resolveAction(readState,check,true,true,false,false)==M5_OBSERVATION_READ_DEFER,"defer scroll");
  Check(M5ObservationRefreshPolicy.resolveAction(readState,check,true,true,true,false)==M5_OBSERVATION_READ_RESET,"source overrides scroll");
  Check(M5ObservationRefreshPolicy.resolveAction(readState,check,true,true,false,true)==M5_OBSERVATION_READ_RESET,"rewind overrides scroll");
  check.nowTick=1250;
  Check(M5ObservationRefreshPolicy.resolveAction(readState,check,true,true,false,false)==M5_OBSERVATION_READ_FETCH,"read after scroll delay");
  Check(!M5ObservationRefreshPolicy.shouldCheckVisibleRange(readState,3999,false,false,false) && M5ObservationRefreshPolicy.shouldCheckVisibleRange(readState,4000,false,false,false),"visible check 2999/3000ms boundary");
  Check(M5ObservationRefreshPolicy.shouldCheckVisibleRange(readState,1001,false,true,false),"live bar bypasses throttle");
  Util.tester=true;
  Check(!M5ObservationRefreshPolicy.shouldCheckVisibleRange(readState,1999,false,false,false)
    && M5ObservationRefreshPolicy.shouldCheckVisibleRange(readState,2000,false,false,false),"tester retains 1s");
  Util.tester=false;
  Check(M5ObservationRefreshPolicy.shouldCheckVisibleRange(readState,1001,true,false,false) && M5ObservationRefreshPolicy.shouldCheckVisibleRange(readState,1001,false,false,true),"view and clock bypass check throttle");
  Check(M5ObservationRefreshPolicy.shouldDeferObservationRead(readState,1249,false,false,false) && !M5ObservationRefreshPolicy.shouldDeferObservationRead(readState,1250,false,false,false),"read 249/250ms boundary");
  Check(!M5ObservationRefreshPolicy.shouldDeferObservationRead(readState,1001,true,false,false) && !M5ObservationRefreshPolicy.shouldDeferObservationRead(readState,1001,false,true,false)
   && !M5ObservationRefreshPolicy.shouldDeferObservationRead(readState,1001,false,false,true),"bar source and clock bypass read throttle");
  return "PASS display scheduling";
 }
}
'''
        self.assertIn('M5ObservationRefreshPolicy::resolvePollPhase(TerminalInfoString(TERMINAL_DATA_PATH), ChartID())',
                      method(source, 'initializeRefreshState'))
        # Use the production transaction's split logic, substituting only the row source.
        select = method(READER.read_text(encoding='utf-8-sig'), 'loadPlannedRanges').replace('fromRead.', '')
        split = select[select.index('if (plan.canReuseRange('):select.index('this.sqlMicroseconds =')]
        split = qualify_projection(split.replace("context.runId", "runId"))
        split = split.replace("bool success = true;", "").replace("fromResult.symbolUnchanged", "result.symbolUnchanged")
        snapshot = READER.with_name("M5ObservationSymbolSnapshot.mqh").read_text(encoding="utf-8-sig")
        fixture = fixture.replace("SNAPSHOT_MATCH", method(snapshot, "matches"))
        split = split.replace("this.snapshot.matches", "this.matches")
        query = READER.with_name("M5ObservationQuery.mqh").read_text(encoding="utf-8-sig")
        fixture = fixture.replace("QUERY_METHODS", "public void attach(int fromRequest){" + method(query, "attach")
                                  + "} public void close(){" + method(query, "close") + "}")
        split = split.replace("M5ObservationQuery query;", "var query=new M5ObservationQuery{owner=this};")
        split = split.replace("this.snapshot.openSymbolRows(query, this.database.getHandle(), this.queryCache.symbolSql,", "this.openSymbolRows(query,")
        split = split.replace("fromRequest, runId, currentRows)", "fromRequest, runId, out currentRows)")
        split = split.replace('datetime ', 'long ').replace('fromRecords, fromError,', 'ref rows, fromError,')
        fixture = fixture.replace('READER_RANGE_LOAD', split)
        fixture += schedule_class() + read_state_class() + analysis_schedule_fixture()
        fixture = with_read_paths(resolve_update_intervals(fixture))
        result = run_csharp(resolve_refresh_intervals(fixture), '(New-Object Fixture).Run(); (New-Object Fixture).RunScheduling(); (New-Object Fixture).RunPhases(); (New-Object Fixture).RunIncremental(); (New-Object Fixture).RunGridChanges(); (New-Object Fixture).RunLargeRange(); (New-Object Fixture).RunH1ViewRanges(); (New-Object Fixture).RunSymbolCheck(); (New-Object Fixture).RunViewRanges(); (New-Object Fixture).RunViewGaps(); (New-Object Fixture).RunCountChanges(); (New-Object Fixture).CheckRecovery(); (New-Object Fixture).RunApplyRetry(); (New-Object Fixture).RunAllocationFailures(); (New-Object Fixture).RunOnDemand()')
        self.assertIn('PASS on demand', result)
        self.assertIn('PASS apply retry', result)
        self.assertIn('PASS allocation', result)
        self.assertIn('PASS refresh lifecycle', result)
        self.assertIn('PASS display scheduling', result)
        self.assertIn('PASS chart phases', result)
        self.assertIn('PASS incremental merge', result)
        self.assertIn('PASS grid changes', result)
        self.assertIn('PASS large range', result)
        self.assertIn('PASS view ranges', result)
        self.assertIn('PASS view gaps', result)
        self.assertIn('PASS count changes', result)


if __name__ == '__main__':
    unittest.main()
