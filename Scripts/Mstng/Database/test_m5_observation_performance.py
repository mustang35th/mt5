"""M5収集の計測・再利用範囲を検証するソース契約。"""
from pathlib import Path
import unittest

from test_m5_observation_history_reader import run_csharp
from test_zigzag_elliot_diagnostics import csharp_class


ROOT = Path(__file__).resolve().parents[3]
MST = ROOT / "Include/Mstng"
IND = MST / "Indicator/ZigZagElliot"


def read(path):
    return path.read_text(encoding="utf-8-sig")


class ObservationPerformanceTest(unittest.TestCase):
    def test_cycle_includes_display_and_separates_writes(self):
        control = read(IND / "H1ElliotObservationAllController.mqh")
        timing = read(IND / "M5ObservationCycleTiming.mqh")
        indicator = read(ROOT / "Indicators/ZigZagElliotM5ObservationAll.mq5")
        self.assertLess(indicator.index("gObservationStatusView.draw("), indicator.index("finishM5Cycle("))
        for name in ("history", "analysis", "snapshot", "correction", "save", "verify", "correctionSave"):
            self.assertIn(f"this.cycleTiming.{name}Us += GetMicrosecondCount() - {name}Start;", control)
            self.assertIn(f"this.{name}Us = 0;", timing)
            self.assertIn(name + "Ms=", timing)
        self.assertIn("elapsed < 500000", timing)
        self.assertIn("now - this.lastLog < 60000000", timing)
        self.assertIn("if (!this.active)", timing)

    def test_reset_preserves_null_pattern_and_releases_failed_requests(self):
        dao = read(MST / "Database/Dao/ZigZagElliotObservationTimeFrameDao.mqh")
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
 }
}
"""
        run_csharp(source, "(New-Object Fixture).Run()")
        self.assertEqual(dao.count("index++;"), 10)
        self.assertIn("this.insertRequests[slot].finish(isExecuted && this.saveParentWave)", dao)

    def test_row_cache_recovers_on_recreate_and_same_bar_changes(self):
        draw = read(MST / "Draw/DrawH1ElliotObservationAllStatus.mqh")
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
