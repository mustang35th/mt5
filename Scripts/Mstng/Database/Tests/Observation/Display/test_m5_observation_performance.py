"""M5収集の計測・再利用範囲を検証するソース契約。"""
from pathlib import Path
import re
import sqlite3
import unittest
import sys

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_correction_history import sql_prepare
from Common.test_m5_observation_history_reader import method, run_csharp
from Common.test_zigzag_elliot_diagnostics import csharp_class
from Common.timeframe_mapping import frame_bindings


ROOT = Path(__file__).resolve().parents[6]
MST = ROOT / "Include/Mstng"
IND = MST / "Indicator/ZigZagElliot"


def read(path):
    return path.read_text(encoding="utf-8-sig")


class ObservationPerformanceTest(unittest.TestCase):
    def test_cycle_includes_display_and_separates_writes(self):
        control = read(IND / "Observation/ElliotObservationAllControllerBase.mqh")
        control += read(IND / "Observation/H1/ObservationHistoryPreparation.mqh")
        control += read(IND / "Observation/H1/ObservationSnapshotWriter.mqh")
        control += read(IND / "Observation/H1/ObservationCorrectionWriter.mqh")
        control += read(IND / "Observation/H1/ObservationSnapshotBuilder.mqh")
        timing = read(IND / "Observation/Update/M5ObservationCycleTiming.mqh")
        indicator = read(IND / "Observation/ElliotObservationEvents.mqh")
        self.assertLess(indicator.index("this.statusView.draw("), indicator.index("finishM5Cycle("))
        for name in ("history", "analysis", "snapshot", "correction", "save", "verify", "correctionSave"):
            timer = "fromTiming" if name in ("history", "save", "verify", "correctionSave") else "this.cycleTiming"
            if name in ("analysis", "correction"):
                self.assertIn(f"{timer}.record{name.title()}(symbolName, GetMicrosecondCount() - {name}Start);", control)
                self.assertIn(f"this.{name}Us += fromElapsed;", timing)
                self.assertIn(f"fromElapsed > this.max{name.title()}Us", timing)
                self.assertIn(f"this.max{name.title()}Us = 0;", timing)
                self.assertIn(f"max{name.title()}Ms=", timing)
            else:
                self.assertIn(f"{timer}.{name}Us += GetMicrosecondCount() - {name}Start;", control)
            self.assertIn(f"this.{name}Us = 0;", timing)
            self.assertIn(name + "Ms=", timing)
        self.assertIn("elapsed < 500000", timing)
        self.assertIn("now - this.lastLog < 60000000", timing)
        self.assertIn("if (!this.active)", timing)

    def test_reset_preserves_null_pattern_and_releases_failed_requests(self):
        dao = read(MST / "Database/Dao/Observation/ZigZagElliotObservationTimeFrameDao.mqh")
        slot = dao[dao.index("    int getInsertSlot("):].split("\n    }", 1)[0] + "\n    }"
        slot = slot.replace("const ZigZagElliotObservationTimeFrameEntity &", "Row ")
        request = csharp_class(MST / "Database/SqliteReusableRequest.mqh", "SqliteReusableRequest")
        request = request.replace("int getHandle()", "public int getHandle()")
        request = request.replace("int prepare(", "public int prepare(")
        source = """
using System;
public class Api {
 protected const int INVALID_HANDLE=-1;
 protected static int prepares,closes,resets;
 protected static bool fail;
 protected int DatabasePrepare(int db,string sql){return ++prepares;}
 protected bool DatabaseReset(int handle){resets++;return !fail;}
 protected void DatabaseFinalize(int handle){closes++;}
}
public class Row {public string parentInfoStatus,parentRatioType,parentRatioStatus;}
""" + request + """
public class Fixture : Api {
 bool saveParentWave=true;
""" + slot + """
 public void Run(){
  var cache=new SqliteReusableRequest[5];
  for(int i=0;i<5;i++)cache[i]=new SqliteReusableRequest();
  for(int i=0;i<196;i++){
   var row=new Row{parentInfoStatus=(i&1)>0?"AVAILABLE":"NONE",
     parentRatioType=(i&2)>0?"FE":"",parentRatioStatus=(i&4)>0?"AVAILABLE":"NONE"};
   int expected=(i%2==0)?0:1+(i%8)/2;
   int index=getInsertSlot(row);
   if(index!=expected)throw new Exception("mixed nullable fields");
   var item=cache[index];
   int id=item.prepare(1,"INSERT");
   if(id!=item.getHandle())throw new Exception("prepare");
   item.finish(true);
  }
  if(prepares!=5||resets!=196||closes!=0)throw new Exception("unexpected lifecycle");
  cache[0].finish(false);fail=true;cache[1].finish(true);
  if(cache[0].getHandle()!=-1||cache[1].getHandle()!=-1)throw new Exception("stale handle");
  cache[0].prepare(1,"INSERT");
  foreach(var item in cache){item.close();item.close();}
  if(prepares!=6||closes!=6)throw new Exception("release");
  int previous=cache[0].prepare(1,"INSERT");
  cache[0].finish(true);
  if(previous==cache[0].prepare(2,"INSERT")||closes!=7)throw new Exception("DB switch");
  cache[0].close();
  if(cache[0].prepare(2,"INSERT")!=9||closes!=8)throw new Exception("reopened DB");
  cache[0].close();
 }
}
"""
        run_csharp(source, "(New-Object Fixture).Run()")
        self.assertRegex(dao, r'SqliteExecutor::executeBoundInsertWithId\(this\.insertRequests\[slot\], bound,'
                              r' this\.databaseHandle,\s+this\.idRequest, fromEntity\.id, this\.logger,'
                              r' __FUNCTION__, "insert observation timeframe", this\.saveParentWave\)')

    def test_parent_binding_depends_on_observation_mode_and_parent_status(self):
        dao = read(MST / "Database/Dao/Observation/ZigZagElliotObservationTimeFrameDao.mqh")
        bind = frame_bindings(method(dao, "bindEntity"))
        fields = re.findall(r"index\+\+,\s*fromEntity\.(\w+)\s*\)", bind)
        self.assertEqual(len(set(fields)), 108)
        counts = method(dao, "getInsertParameterCount")
        mapper = read(MST / "Database/Mapper/ZigZagElliotTimeFrameMapper.mqh")
        for group in ("Base", "PriceMovement", "ParentWave"):
            name = f"get{group}ParameterCount"
            value = re.fullmatch(r"\s*return (\d+);\s*", method(mapper, name))[1]
            counts = counts.replace(f"ZigZagElliotTimeFrameMapper::{name}()", value)
        values = "".join(f'public string {name} = "{name}";' for name in fields)
        source = """
using System;
public class Row {""" + values + """}
public class Fixture {
 bool savePreviousMotiveSubElliot, savePriceMovement, saveParentWave;
 bool[] written;
 bool DatabaseBind(int handle,int index,string value){written[index]=true;return true;}
 int getInsertParameterCount(){""" + counts + """}
 bool bindEntity(int fromRequestHandle, Row fromEntity){""" + bind + """}
 public void Run(){
  foreach(bool m5 in new[]{false,true}){
   savePreviousMotiveSubElliot=savePriceMovement=saveParentWave=m5;
   for(int mask=0;mask<8;mask++){
    written=new bool[m5?108:87];
    bool parent=(mask&1)!=0, type=(mask&2)!=0, ratio=(mask&4)!=0;
    var row=new Row{parentInfoStatus=parent?"AVAILABLE":"UNAVAILABLE",
      parentRatioType=type?"FE":"",parentRatioStatus=ratio?"AVAILABLE":"UNAVAILABLE"};
    if(!bindEntity(1,row))throw new Exception("bind count");
    for(int i=0;i<written.Length;i++){
     int col=i-96;
     bool expected=col<0 || col==0 || col==5 || (parent && (col!=6 || type) && (col!=7 || ratio));
     if(written[i]!=expected)throw new Exception("mask="+mask+" index="+i);
    }
   }
  }
 }
}
"""
        run_csharp(source, "(New-Object Fixture).Run()")

    def test_row_cache_recovers_on_recreate_and_same_bar_changes(self):
        draw = read(MST / "Draw/Observation/DrawH1ElliotObservationAllStatus.mqh")
        self.assertNotIn("fromStatus.getStatusCount(", draw)
        self.assertIn("this.rowInputs[i].detailReady = false;", draw)
        self.assertIn("this.rowInputs[i].qualityReady = false;", draw)
        row = draw[draw.index("struct M5ObservationStatusRow"):].split("};", 1)[0]
        row = row.replace("struct M5ObservationStatusRow", "public class Row")
        row = row.replace("const ", "").replace("&from", "from").replace("datetime", "long")
        row = row.replace("H1ElliotObservationAllSymbolStatus", "int")
        row = row.replace("H1ElliotObservationAllStatus", "Status")
        row = row.replace("ZigZagElliotObservationCaptureMetricsEntity", "Metrics")
        row = row.replace("    bool change", "    public bool change")
        run_csharp("""
using System;
public class Status {
 public string[] symbolNames={"EURJPY"},symbolMessages={"Ready"};
 public int[] symbolStatuses={5},symbolPendingCounts={0},symbolRetryCounts={0};
 public bool[] symbolHistoryReady={true};
}
public struct Metrics {
 public bool hasQuoteTickTimeMsc,hasCaptureMarketTime,hasAnalysisElapsedMs,hasCaptureElapsedMs,hasAnalysisAttemptCount;
 public long quoteTickTimeMsc,captureMarketTime,analysisElapsedMs,captureElapsedMs,analysisAttemptCount;
}
""" + row + """
 public static void Check(){
  var row=new Row();var status=new Status();var metrics=new Metrics();
  if(!row.changeDetail(status,0)||!row.changeQuality(1,metrics))throw new Exception("initial");
  if(row.changeDetail(status,0)||row.changeQuality(1,metrics))throw new Exception("unchanged");
  metrics.hasCaptureElapsedMs=true;
  if(!row.changeQuality(1,metrics)||row.changeDetail(status,0))throw new Exception("missing vs zero");
  metrics.captureElapsedMs=8;
  if(!row.changeQuality(1,metrics)||!row.changeQuality(2,metrics))throw new Exception("quality");
  status.symbolHistoryReady[0]=false;
  if(!row.changeDetail(status,0)||row.changeQuality(2,metrics))throw new Exception("history");
  status.symbolMessages[0]="changed";
  if(!row.changeDetail(status,0))throw new Exception("tooltip");
  row.detailReady=false;row.qualityReady=false;
  if(!row.changeDetail(status,0)||!row.changeQuality(2,metrics))throw new Exception("recreate");
 }
}
""", "[Row]::Check()")

    def test_analysis_lifetime_is_per_symbol_and_empty_while_in_use(self):
        controller = read(IND / "Observation/ElliotObservationAllControllerBase.mqh")
        src = read(IND / "Observation/H1/ObservationSnapshotBuilder.mqh")
        methods = src[src.index("    ElliotAll *acquireAnalysis("):]
        methods = methods[:methods.index("\n    }", methods.index("    void recycleAnalysis(")) + 6]
        methods = methods.replace("const int", "int").replace("ElliotAll *", "ElliotAll ").replace("&fromContext", "fromContext")
        methods = methods.replace("NULL", "null").replace("delete analysis;", "analysis.Dispose();")
        methods = methods.replace("delete fromAnalysis;", "fromAnalysis.Dispose();")
        run_csharp("""
using System;
public class MarketContext {
 public string symbolName,timeFrameLabel="M5"; public int digits=3,timeFrame=5;
}
public class ElliotAll {
 public MarketContext marketContext;public bool disposed=false;public int resets=0;
 public ElliotAll(MarketContext market){marketContext=market;}
 public void resetForAnalysis(){resets++;}
 public void Dispose(){disposed=true;}
}
public class Fixture {
 ElliotAll[] availableAnalyses=new ElliotAll[28];bool m5=true;
 public bool isM5(){return m5;}
""" + methods.replace("this.observationProfile.", "this.") + """
 public void Run(){
  var market=new MarketContext{symbolName="USDJPY"};
  var first=acquireAnalysis(0,market);
  recycleAnalysis(0,first);
  if(first.resets!=1||acquireAnalysis(1,market)==first)throw new Exception("cross-symbol");
  if(acquireAnalysis(0,market)!=first||availableAnalyses[0]!=null)throw new Exception("ownership");
  first.Dispose();
  var next=acquireAnalysis(0,market);
  if(next==first)throw new Exception("failed object reused");
  recycleAnalysis(0,next);
  var other=acquireAnalysis(0,new MarketContext{symbolName="EURUSD",digits=5});
  if(other==next||!next.disposed)throw new Exception("context change");
  m5=false;recycleAnalysis(0,other);
  if(!other.disposed||availableAnalyses[0]!=null)throw new Exception("H1 retained");
 }
}
""", "(New-Object Fixture).Run()")
        capture = src.split("*freezeSnapshot(", 1)[1].split("\n    }", 1)[0]
        self.assertLess(src.index("this.acquireAnalysis("), src.index("setOscillatorHandlePool("))
        self.assertLess(capture.index("this.correctionCapture.capture("), capture.index("this.recycleAnalysis("))
        self.assertIn("delete this.availableAnalyses[i]", method(src, "clear"))
        lifecycle = read(IND / "Observation/H1/ObservationControllerLifecycle.mqh")
        self.assertLess(controller.index("this.snapshotBuilder.clear()"), controller.index("this.lifecycle.releaseResources()"))
        self.assertIn("this.releaseAnalysisResources()", method(lifecycle, "releaseResources"))
        resources = read(IND / "Analysis/ElliotAnalysisResources.mqh")
        self.assertIn("delete this.oscillatorHandleManager", method(resources, "releaseAnalysisResources"))

    def test_saved_log_groups_only_committed_new_observations(self):
        src = read(MST / "Database/Service/ZigZagElliotObservationPersistenceService.mqh")
        write = src.split("bool saveSnapshotInternal(", 1)[1].split("\n    }", 1)[0]
        self.assertLess(write.rindex("this.commitTransaction("), write.index("this.recordSavedObservation("))
        self.assertIn("this.flushSavedGroup();", src.split("~ZigZagElliotObservationPersistenceService()", 1)[1].split("}", 1)[0])
        methods = src[src.index("    void recordSavedObservation("):]
        methods = methods[:methods.index("\n    }", methods.index("    void flushSavedGroup(")) + 6]
        methods = methods.replace("const ZigZagElliotObservationEntity &", "Row ")
        run_csharp("""
using System;
public class Row {public long id,runId,anchorBarTime;}
public class Fixture {
 int savedGroupCount;long savedGroupRun,savedGroupBar,firstSavedId,lastSavedId;
 const int TIME_DATE=1,TIME_SECONDS=2;const string __FUNCTION__="log";
 Fixture logger;string logs="";
 string TimeToString(long time,int flags){return time.ToString();}
 string StringFormat(string format,params object[] args){return string.Join(",",args);}
 void info(string method,string message){logs+=message+";";}
""" + methods + """
 public void Run(){
  logger=this;
  var row=new Row{runId=4,anchorBarTime=100};
  for(int i=1;i<=28;i++){row.id=i;recordSavedObservation(row);}
  if(logs!="4,100,28,1,28;")throw new Exception("28");
  row.id=29;recordSavedObservation(row);
  row.id=30;row.anchorBarTime=400;recordSavedObservation(row);
  row.id=31;row.runId=5;recordSavedObservation(row);
  flushSavedGroup();flushSavedGroup();
  if(logs!="4,100,28,1,28;4,100,1,29,29;4,400,1,30,30;5,400,1,31,31;")throw new Exception(logs);
 }
}
""", "(New-Object Fixture).Run()")

    def test_reused_statements_rebind_every_parameter_and_verify_current_hash(self):
        service = read(MST / "Database/Service/ZigZagElliotObservationPersistenceService.mqh")
        dao = read(MST / "Database/Dao/Observation/ZigZagElliotObservationDao.mqh")
        correction = read(MST / "Database/ZigZagElliotCorrectionDatabase.mqh")
        verify = method(service, "compareStoredSnapshot")
        self.assertEqual(method(dao, "bindEntity").count("index++"), 19)
        for body, count in [(verify, 4), (method(correction, "save"), 16),
                            (method(correction, "saveObservation"), 11)]:
            indexes = re.findall(r"DatabaseBind\(request,\s*(\d+),", body)
            self.assertEqual(list(map(int, indexes)), list(range(count)))
        self.assertLess(verify.index("DatabaseColumnText("), verify.index("this.verifyRequest.finish(success)"))
        close = method(correction, "close")
        for release in ["observationLookup.close()", "closeWriteRequests()"]:
            self.assertLess(close.index(release), close.index("delete this.database"))
        cleanup = method(correction, "closeWriteRequests")
        for field in ["correctionRequest", "linkRequest", "doubleRequest"]:
            self.assertEqual(cleanup.count(field + ".close()"), 1)
        save = method(correction, "saveObservation")
        self.assertLess(save.index("closeWriteRequests()"), save.index("SqliteTransaction::rollback("))
        query = sql_prepare(verify, "SELECT snapshot_hash FROM zigzag_elliot_observations")
        db = sqlite3.connect(":memory:")
        try:
            db.execute("CREATE TABLE zigzag_elliot_observations(id,run_id,symbol_name,anchor_bar_time,snapshot_hash)")
            key = (1, 41, "USDJPY", 300)
            db.execute("INSERT INTO zigzag_elliot_observations VALUES(?,?,?,?,?)", key + ("old",))
            self.assertEqual(db.execute(query, key).fetchone(), ("old",))
            for i, other in enumerate([2, 42, "EURJPY", 600]):
                self.assertIsNone(db.execute(query, key[:i] + (other,) + key[i + 1:]).fetchone())
            db.execute("UPDATE zigzag_elliot_observations SET snapshot_hash='new'")
            self.assertEqual(db.execute(query, key).fetchone(), ("new",))
        finally:
            db.close()
