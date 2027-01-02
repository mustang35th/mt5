"""Verify production incremental SQL, snapshot boundary, and cache replacement."""
import ast
import re
import sqlite3
import tempfile
import unittest
from pathlib import Path
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Alert import test_m1_alert_display as display_tests
from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import history_read_fixture, method, run_csharp


LOADER = (display_tests.BASE / 'Indicator/ZigZagElliot/AlertHistory/DatabaseAlertMarkerLoader.mqh').read_text(encoding='utf-8-sig')
UPDATER = (display_tests.BASE / 'Indicator/ZigZagElliot/AlertHistory/DatabaseAlertMarkerUpdater.mqh').read_text(encoding='utf-8-sig')


def merge_body(name="mergeMarkerChanges"):
    return syntax(method(UPDATER, name)).replace("ArrayResize(fromCurrent,", "ArrayResize(ref fromCurrent,")


def read_state_fixture():
    """Run production state transitions; expose fields only for test assertions."""
    source = (display_tests.BASE / 'Indicator/ZigZagElliot/AlertHistory/DatabaseAlertReadState.mqh').read_text(encoding='utf-8-sig')
    fields = re.findall(r'^    (bool|int|long|ulong|string|datetime) (\w+);', source, re.M)
    header = 'public ' + source[source.index('enum ENUM_DATABASE_ALERT_READ_ACTION'):source.index('};') + 1]
    result = '\npublic class DatabaseAlertReadState {\n'
    result += ''.join('public ' + syntax(kind) + ' ' + name + ';\n' for kind, name in fields)
    result += 'int PeriodSeconds(int frame){return frame;}\n'
    result += 'int StringLen(string text){return text.Length;}int StringGetCharacter(string text,int i){return text[i];}\n'
    result += 'public DatabaseAlertReadState(){' + syntax(method(source, 'DatabaseAlertReadState')) + '}\n'
    # The shared method extractor recognizes primitive return types.
    mapped = re.sub(r'ENUM_DATABASE_ALERT_READ_ACTION (?=\w+\()', 'int ', source)
    for match in re.finditer(r'^    (bool|void|int|long|datetime|string|ENUM_DATABASE_ALERT_READ_ACTION) (\w+)\(([^)]*)\)\s*\{', source, re.M):
        result += 'public ' + syntax(match[0].strip()) + syntax(method(mapped, match[2])) + '}\n'
    return header + qualify_actions(result) + '}\n'


def qualify_actions(source):
    return re.sub(r'\bDATABASE_ALERT_READ_(\w+)', r'ENUM_DATABASE_ALERT_READ_ACTION.DATABASE_ALERT_READ_\1', source)


def change_sql(name="getMarkerChangeStartSql"):
    body = method(display_tests.SQL_BUILDER, name)
    return "".join(ast.literal_eval(value) for value in re.findall(
        r'\bsql\s*(?:\+=|=)\s*("(?:[^"\\]|\\.)*")\s*;', body))


class IncrementalSqlTests(unittest.TestCase):
    setUp = display_tests.M1SelectionTests.setUp
    add = display_tests.M1SelectionTests.add
    ids = display_tests.M1SelectionTests.ids

    def changed_start(self, maximum, previous=1000, known=1100, frame=1):
        return self.db.execute(change_sql(), ("USDJPY", frame, maximum, previous, known)).fetchone()[0]

    def test_empty_tail_probe_includes_late_rows_and_time_boundaries(self):
        sql = change_sql("getMarkerTailSql")

        def empty(start, known):
            return self.db.execute(sql, ("USDJPY", 1, start, known)).fetchone() is None

        self.add(1, bar=100, server=900)
        self.add(2, bar=1000, server=1110, frame=5)
        self.add(3, bar=1000, server=1100, symbol="EURUSD")
        self.add(4, bar=1000, server=1150)
        self.assertTrue(empty(900, 1100))
        self.assertFalse(empty(1000, 1150))
        self.assertTrue(empty(1001, 1150))
        self.db.execute("DELETE FROM zigzag_elliot_alerts WHERE id=4")
        self.assertTrue(empty(1000, 1150))
        self.add(5, bar=500, server=1080)
        start = self.changed_start(4)
        self.assertEqual(start, 100)
        self.assertFalse(empty(start, 1100))
        self.assertEqual(self.ids(known=1100, refresh=start), [5])
        self.add(6, bar=1000, server=1050, entry=0)
        self.assertFalse(empty(900, 1100), "ambiguous rows keep the full filter")

    def test_tail_filter_follows_whole_period_dedup_and_run_resolution(self):
        self.add(1, bar=100, server=900)
        self.add(2, bar=800, server=850)
        self.assertEqual(self.ids(refresh=700), [])
        self.add(3, bar=800, server=950, run=2)
        self.assertEqual(self.ids(refresh=700), [3])
        self.assertEqual(self.changed_start(2), 100)
        self.assertEqual(self.ids(run=1, all_runs=0, refresh=700), [])
        self.assertEqual(self.ids(start=700, refresh=700), [3])
        self.add(4, bar=200, server=960, run=2, key="other")
        self.assertEqual(self.ids(all_runs=0, refresh=700), [3])

    def test_late_insert_future_visibility_empty_key_and_frame_scope(self):
        self.add(1, bar=100, server=900, key="")
        self.add(2, bar=200, server=1500, key="")
        self.add(3, bar=1600, server=900, key=None)
        self.assertEqual(self.changed_start(3), -1)
        self.assertEqual(self.changed_start(3, 1000, 1500), 200)
        self.assertEqual(self.ids(known=1500), [1, 2])
        self.assertEqual(self.changed_start(3, 1500, 1600), 1600)
        self.add(4, bar=300, server=900, key="late")
        self.assertEqual(self.changed_start(3), 300)
        self.add(5, bar=10, server=900, key="late", symbol="EURUSD")
        self.add(6, bar=20, server=900, key="late", frame=5)
        self.assertEqual(self.changed_start(4), -1)
        self.assertEqual(self.changed_start(4, frame=5), 20)

    def test_replace_tail_matches_full_selection_and_periodic_reconciliation(self):
        self.add(1, bar=100, server=110, key="a")
        self.add(2, bar=700, server=710, key="b")
        self.add(3, bar=800, server=810, key="c")
        cached = [(100, 1), (700, 2), (800, 3)]
        self.add(4, run=2, bar=900, server=910, key="a")
        start = min(700, self.changed_start(3))
        delta = self.ids(known=1100, refresh=start)
        merged = [identifier for bar, identifier in cached if bar < start] + delta
        self.assertEqual(merged, self.ids(known=1100))
        self.db.execute("DELETE FROM zigzag_elliot_alerts WHERE id=3")
        self.assertNotIn(3, self.ids(refresh=700))
        self.db.execute("UPDATE zigzag_elliot_alerts SET is_entry=0 WHERE id=1")
        self.assertEqual(self.ids(refresh=0), [2, 4])

    def test_snapshot_does_not_consume_a_concurrent_insert(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "alerts.db"
            writer = sqlite3.connect(path)
            try:
                self.db.backup(writer)
                writer.execute("PRAGMA journal_mode=WAL")
                writer.execute("INSERT INTO zigzag_elliot_alerts(id,run_id,current_bar_time,server_time,symbol_name,time_frame) VALUES(1,1,100,110,'USDJPY',1)")
                writer.commit()
                reader = sqlite3.connect(path)
                try:
                    reader.execute("BEGIN")
                    schema = reader.execute("PRAGMA main.schema_version").fetchone()[0]
                    maximum = reader.execute("SELECT COALESCE(MAX(id),0) FROM zigzag_elliot_alerts").fetchone()[0]
                    writer.execute("INSERT INTO zigzag_elliot_alerts(id,run_id,current_bar_time,server_time,symbol_name,time_frame) VALUES(2,1,50,120,'USDJPY',1)")
                    writer.execute("ALTER TABLE zigzag_elliot_alerts ADD COLUMN extra INTEGER")
                    writer.commit()
                    self.assertEqual(reader.execute(change_sql(), ("USDJPY", 1, maximum, 1000, 1100)).fetchone()[0], -1)
                    self.assertEqual(reader.execute("PRAGMA main.schema_version").fetchone()[0], schema)
                    reader.commit()
                    self.assertEqual(reader.execute(change_sql(), ("USDJPY", 1, maximum, 1000, 1100)).fetchone()[0], 50)
                    self.assertNotEqual(reader.execute("PRAGMA main.schema_version").fetchone()[0], schema)
                finally:
                    reader.close()
            finally:
                writer.close()


class IncrementalRuntimeTests(unittest.TestCase):
    def test_controller_updates_metadata_only_after_success_and_keeps_full_deadline(self):
        update = syntax(method(display_tests.DISPLAY, "update"))
        for name, signature in (
            ("updateVisible", "void updateVisible(long fromBar,long fromKnown,string fromServer,AlertDisplayTiming fromTiming,bool fromScroll=false,bool fromSameMarkers=true)"),
            ("scrollMarkers", "bool scrollMarkers(long fromStart,long fromEnd,AlertDisplayTiming fromTiming)"),
            ("prepareMarkerRead", "bool prepareMarkerRead(long fromBarTime,long fromKnownTime,string fromSourceServer,AlertDisplayTiming fromTiming)"),
            ("acceptMarkerRead", "void acceptMarkerRead(AlertMarkerReadResult fromResult,ulong fromNowTick,string fromMethod)"),
        ):
            update += "}\n" + signature + "{" + syntax(method(display_tests.DISPLAY, name))
        for name, signature in (
            ("buildMarkerReadRequest", "void buildMarkerReadRequest(Context fromMarketContext,Filters fromSearch,DatabaseAlertReadState fromState,long fromRefreshTime,long fromPreviousKnownTime,AlertMarkerReadRequest fromRequest)"),
            ("load", "bool load(Session fromSession,Config fromConfig,DatabaseAlertReadState fromState,AlertMarkerReadRequest fromRequest,ref ZigZagElliotAlertHistoryMarker[] fromMarkers,AlertMarkerReadResult fromResult,AlertDisplayTiming fromTiming)"),
            ("closeReader", "void closeReader(Session fromSession,DatabaseAlertReadState fromState)"),
        ):
            update += "}\n" + signature + "{" + syntax(method(LOADER, name))
        update = update.replace("DatabaseAlertMarkerLoader.", "")
        update = update.replace("M5ObservationDisplayRange.visibleBars(this.marketContext, start, end)", "visibleBars(ref start, ref end)")
        update = update.replace("MathMax(", "Math.Max(").replace("MathMin(", "Math.Min(")
        update = update.replace("ZigZagElliotAlertHistoryMarker edge[];", "var edge=new ZigZagElliotAlertHistoryMarker[0];")
        update = update.replace("request, edge, result", "request, ref edge, result")
        update = update.replace("mergeVisible(this.markers,", "mergeVisible(ref this.markers,")
        update = update.replace("this.markers, result,", "ref this.markers, result,")
        update = update.replace("ArrayFree(fromMarkers)", "ArrayFree(ref fromMarkers)")
        update = qualify_actions(update)
        update = update.replace("DatabaseAlertMarkerUpdater.", "")
        update = update.replace("mergeMarkerChanges(fromMarkers,", "mergeMarkerChanges(ref fromMarkers,")
        update = update.replace("ArrayFree(this.markers)", "ArrayFree(ref this.markers)")
        update = update.replace("ZigZagElliotAlertHistoryMarker loadedMarkers[];",
                                "ZigZagElliotAlertHistoryMarker[] loadedMarkers=new ZigZagElliotAlertHistoryMarker[0];")
        update = update.replace("(int)this.search.allRuns", "Convert.ToInt32(this.search.allRuns)")
        update = re.sub(r'(AlertMarkerRead\w+) (\w+);', r'\1 \2 = new \1();', update)
        update = update.replace("ensureReader(fromConfig, fromResult.error)", "ensureReader(fromConfig, ref fromResult.error)")
        update = update.replace("fromRequest, fromResult, loadedMarkers,", "fromRequest, fromResult, ref loadedMarkers,")
        update = update.replace("__FUNCTION__", '"update"')
        types = ""
        for name in ("AlertMarkerReadRequest", "AlertMarkerReadResult"):
            fields = display_tests.READER.split("struct " + name + " {", 1)[1].split("};", 1)[0]
            types += "public class " + name + " {" + re.sub(r"^    (\w+ \w+;)", r" public \1", syntax(fields), flags=re.M) + "}\n"
        adapter = syntax(method(display_tests.READER, "readMarkerChanges"))
        adapter = re.sub(r"\b(fromResult\.\w+|fromMarkers)\b", r"ref \1", adapter)
        session = (display_tests.BASE / "Indicator/ZigZagElliot/AlertHistory/DatabaseAlertReaderSession.mqh").read_text(encoding="utf-8-sig")
        # 抽出ヘルパーが認識できるよう、ポインター戻り値の宣言だけ置き換える。
        session = session.replace("ZigZagElliotAlertHistoryReader *getReader(", "void getReader(")
        ensure = syntax(method(session, "ensureReader")).replace("fromConfig.useCommonFolder, fromError)", "fromConfig.useCommonFolder, ref fromError)")
        report = syntax(method(display_tests.DISPLAY, "reportError")).replace("__FUNCTION__", '"reportError"')
        close = syntax(method(display_tests.DISPLAY, "closeReader")).replace("DatabaseAlertMarkerLoader.", "")
        show = syntax(method(display_tests.DISPLAY, "showMarker"))
        show = show.replace("this.savedPanel.loadAndShow", "this.loadAndShow")
        load = syntax(method(display_tests.PANEL, "loadAndShow"))
        navigation = syntax(method(display_tests.PANEL, "applyNavigation"))
        adjacent = syntax(method(display_tests.PANEL, "findAdjacentMarkerIndex"))
        load = load.replace("loadSnapshot(alertId, snapshot, fromError)", "loadSnapshot(alertId, snapshot, ref fromError)")
        show = show.replace("this.panel, this.marketContext, error, localId)", "this.panel, this.marketContext, ref error, localId)")
        show += "} bool loadAndShow(ZigZagElliotAlertHistoryMarker[] fromMarkers,int fromIndex,Reader fromReader,Panel fromPanel,Context fromMarketContext,ref string fromError,long fromLocalId){" + load
        show = show.replace("ZigZagElliotAlertHistorySnapshot snapshot;", "ZigZagElliotAlertHistorySnapshot snapshot=new ZigZagElliotAlertHistorySnapshot();")
        show = show.replace("ensureReader(this.search.config, error)", "ensureReader(this.search.config, ref error)").replace("snapshot, error)", "snapshot, ref error)")
        show = show.replace("localId, error)", "localId, ref error)")
        update = update.replace("loadedMarkers, fromTiming);", "ref loadedMarkers, fromTiming);").replace("ref ref ", "ref ")
        annual_source = (display_tests.BASE / 'Indicator/ZigZagElliot/AlertHistory/DatabaseAlertYearReader.mqh').read_text(encoding="utf-8-sig")
        annual = ""
        for name, signature in (
            ("read", "bool read(Session fromSession, Config fromConfig, AlertMarkerReadRequest fromRequest, AlertMarkerReadResult fromResult, ref ZigZagElliotAlertHistoryMarker[] fromRows, AlertDisplayTiming fromTiming)"),
            ("prepend", "bool prepend(int fromYear, ZigZagElliotAlertHistoryMarker[] fromRows,ref ZigZagElliotAlertHistoryMarker[] fromOutput)"),
            ("localId", "long localId(long fromKey)"),
            ("openDetail", "bool openDetail(Session fromSession,Config fromConfig,long fromKey,ref string fromError)"),
        ):
            body = syntax(method(annual_source, name))
            body = body.replace("DatabaseYearSearch search;", "var search=new DatabaseYearSearch();")
            body = body.replace("ZigZagElliotAlertHistoryConfig config = fromConfig;", "Config config=new Config();")
            body = body.replace("DatabaseYear.path(config.databaseFileName,", "DatabaseYear.path(fromConfig.databaseFileName,")
            body = body.replace("ZigZagElliotAlertHistoryMarker rows[];", "ZigZagElliotAlertHistoryMarker[] rows=null;")
            body = body.replace("AlertMarkerReadResult result;", "var result=new AlertMarkerReadResult();")
            body = body.replace("AlertMarkerReadRequest part = request;", "var part=request.copy();")
            body = body.replace("fromResult = result;", "fromResult.readStart=result.readStart;fromResult.maxId=result.maxId;fromResult.schemaVersion=result.schemaVersion;fromResult.resolvedRunId=result.resolvedRunId;")
            body = body.replace("ZeroMemory(fromResult);", "").replace("MathMin", "Math.Min").replace("MathMax", "Math.Max")
            body = body.replace("config, fromResult.error)", "config, ref fromResult.error)").replace("config, fromError)", "config, ref fromError)")
            body = body.replace("part, result, rows,", "part, result, ref rows,").replace("year, rows, fromRows)", "year, rows, ref fromRows)")
            body = body.replace("ArrayResize(fromOutput,", "ArrayResize(ref fromOutput,")
            annual += signature + "{" + body + "}\n"
        types = types.replace("class AlertMarkerReadRequest {", "class AlertMarkerReadRequest {public AlertMarkerReadRequest copy(){return (AlertMarkerReadRequest)MemberwiseClone();}")
        refresh = syntax(method(display_tests.DISPLAY, "getMarkerRefreshTime"))
        merge = merge_body()
        count = syntax(method(UPDATER, "countUnavailableMarkers"))
        source = r'''
using System;
public class ZigZagElliotAlertHistoryMarker {public long alertId,barTime;public bool available=true;}
public class Context {public string symbolName="USDJPY";public int timeFrame=60,digits=3;}
public class Config {public int firstYear;public long runId=0;public bool entryOnly=true,useCommonFolder=true;public string databaseFileName="db";}
public class AlertDisplayTiming {
 public static void mark(AlertDisplayTiming timing,int phase){}
}
public class Drawer {public struct AlertMarkerDrawResult {public bool markersCreated,readSkipped;}
 public AlertMarkerDrawResult drawResult;
 public void resetCreatedMarkers(){''' + syntax(method((display_tests.BASE / "Draw/Alert/DrawZigZagElliotAlertMarkers.mqh").read_text(encoding="utf-8-sig"), "resetCreatedMarkers")).replace("ZeroMemory(this.drawResult);", "this.drawResult=new AlertMarkerDrawResult();") + r'''}
 public void clear(){}public void removeLiveEntryDuplicates(int frame,long time){} }
public class Logger {
 public int notices,errors;
 public void info(string name,string text){if(name=="reportError")errors++;else notices++;}
}
public class Reader {
 public bool readMarkerChanges(AlertMarkerReadRequest fromRequest,AlertMarkerReadResult fromResult,
  ref ZigZagElliotAlertHistoryMarker[] fromMarkers,AlertDisplayTiming fromTiming){''' + adapter + r'''}
 public long lastStart,lastEnd;
 public int opens,closes,snapshots;public bool connected,failOpen,failSnapshot;
 public int calls;public bool fail;public long refresh,requestedRun,previousKnown;public long maximum=1;
 public ZigZagElliotAlertHistoryMarker[] rows=new ZigZagElliotAlertHistoryMarker[0];
 public string path;public long localId;
 public bool open(string file,bool common,ref string error){path=file;opens++;connected=!failOpen;return connected;}
 public void close(){if(connected)closes++;connected=false;}
 public bool loadSnapshot(long id,ZigZagElliotAlertHistorySnapshot snapshot,ref string error){if(!connected)throw new Exception("closed snapshot");snapshots++;localId=id;snapshot.id=id;return !failSnapshot;}
 public bool selectMarkerChanges(string symbol,long run,long start,long end,bool entry,string mode,string server,
  long known,int frame,bool all,long tail,long oldKnown,long oldMax,long oldSchema,
  ref long selected,ref ZigZagElliotAlertHistoryMarker[] output,ref long readStart,ref long max,ref long schema,ref string error,AlertDisplayTiming timing){
  if(!connected)throw new Exception("closed marker read");calls++;lastStart=start;lastEnd=end;refresh=tail;requestedRun=run;previousKnown=oldKnown;selected=1;output=rows;
  if(symbol=="YEAR"){
   long bar=path=="db"?900:1100;
   if(bar<start || bar>=end)throw new Exception("wrong year range");
   output=new[]{new ZigZagElliotAlertHistoryMarker{alertId=7,barTime=bar}};
  }
  readStart=tail;max=maximum;schema=3;if(fail)error="failed";return !fail;
 }
}
public class ZigZagElliotAlertHistorySnapshot {
 public long id,serverTime,jstTime;public string side="BUY",entryResult="ENTRY";
 public ZigZagElliotAlertHistorySnapshot alert {get{return this;}}
}
public class TimeUtil {public static string formatRecordedTime(long value){return value.ToString();}}
public class PanelData {public long savedAlertId;public bool allowLive,canPrevious,canNext;public string title,hint,headerTime;}
public class Panel {public long selected;public void showSaved(PanelData data){selected=data.savedAlertId;}}
public class ElliotPanelAlertAdapter {public static void build(ZigZagElliotAlertHistorySnapshot snapshot,bool value,int digits,PanelData data){data.savedAlertId=snapshot.id;}}
public class Fixture {
 class DatabaseYearSearch {
  int value;
  public void initialize(int first,long start,long end,long run,int pinned,long known){value=end>1000?2027:0;}
  public int next(){int current=value;value=current==2027?0:-1;return current;}
 }
 class DatabaseYear {
  public static long endOfRange(int year,int first,long end){return year==2027?end:Math.Min(1000,end);}
  public static string path(string db,int year){return year==0?db:year+"/"+db;}
  public static bool exists(string db,bool common){return true;}
 }
 Fixture DatabaseAlertYearReader {get{return this;}}
 ''' + annual + r'''
 class Session {
  public string openFile;public int rangeYear=-1,pinnedYear=-1;
  public Reader reader=new Reader();public bool readerConnected;public string lastError="";
  public bool ensureReader(Config fromConfig,ref string fromError){''' + ensure + r'''}
  public Reader getReader(){''' + method(session,"getReader").replace("GetPointer(this.reader)","this.reader") + r'''}
  public void closeReader(){''' + method(session,"closeReader") + r'''}
  public bool hasError(){''' + method(session,"hasError") + r'''}
  public void clearError(){''' + method(session,"clearError") + r'''}
  public void reportError(Logger fromLogger,string fromMethod,string fromError){''' + method(session,"reportError") + r'''}
 }
 const int alertDisplayOther=0,alertDisplayConnection=1,alertDisplayQuery=2,alertDisplayMerge=3,alertDisplayEntry=4;
 Session session=new Session();
 Reader reader {get{return session.reader;}}
 bool readerConnected {get{return session.readerConnected;}}
 string lastError {get{return session.lastError;}}
 class Filters {
  public Config config=new Config();public long startTime,endTime;public string sourceMode="LIVE";public bool allRuns;
 }
 Filters search=new Filters();
 Drawer drawer=new Drawer();Context marketContext=new Context();Logger logger=new Logger();
 DatabaseAlertReadState markerReadState=new DatabaseAlertReadState();
 bool entryVerticalLineEnabled=true;
 Panel panel=new Panel();PanelData savedPanelData=new PanelData();
 int findAdjacentMarkerIndex(ZigZagElliotAlertHistoryMarker[] fromMarkers,int fromIndex,int fromDirection){''' + adjacent + r'''}
 void applyNavigation(ZigZagElliotAlertHistoryMarker[] fromMarkers,int fromIndex){''' + navigation + r'''}
 ulong tick=1000;public int redraws;bool failAllocation;
 ZigZagElliotAlertHistoryMarker[] markers=new ZigZagElliotAlertHistoryMarker[0];
 ulong GetTickCount64(){return tick;}int PeriodSeconds(int frame){return frame;}
 int ArraySize<T>(T[] values){return values.Length;}
 void ArrayFree<T>(ref T[] values){values=new T[0];}
 int ArrayResize<T>(ref T[] values,int count){if(failAllocation)return -1;Array.Resize(ref values,count);return count;}
 bool reused;
 void reportError(string fromError){''' + report + r'''}long viewStart=0,viewEnd=0,viewBar,first,last;
 bool visibleBars(ref long start,ref long end){start=first;end=last;return start>0 && end>start;}
 bool mergeVisible(ref ZigZagElliotAlertHistoryMarker[] fromCurrent,ZigZagElliotAlertHistoryMarker[] fromEdge,long fromStart,long fromEnd,bool fromPrepend){
'''+merge_body("mergeVisible")+r'''}
 string StringSubstr(string value,int start){return value.Substring(start);}
 int StringLen(string value){return value.Length;}
 void drawMarkers(long known,AlertDisplayTiming timing,bool sameMarkers){redraws++;reused=sameMarkers;drawer.drawResult.readSkipped=false;drawer.drawResult.markersCreated=true;}
 string StringFormat(string text,params object[] args){return text;}string EnumToString(int value){return "PERIOD_"+value;}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 void closeReader(){
'''+close+r'''}
 bool showMarker(int fromIndex){
'''+show+r'''}
 void update(long fromBarTime,long fromKnownTime,string fromSourceServer,AlertDisplayTiming fromTiming=null){
'''+update+r'''}
 long getMarkerRefreshTime(ulong fromNowTick){
'''+refresh+r'''}
 int countUnavailableMarkers(ZigZagElliotAlertHistoryMarker[] fromMarkers){
'''+count+r'''}
 bool mergeMarkerChanges(ref ZigZagElliotAlertHistoryMarker[] fromCurrent,ZigZagElliotAlertHistoryMarker[] fromMarkers,long fromReadStart){
'''+merge+r'''}
 public string Run(){
  reader.rows=new[]{new ZigZagElliotAlertHistoryMarker{alertId=1,barTime=100}};
  Check(!markerReadState.cacheValid && markerReadState.getMaxId()==0 && markerReadState.getSchemaVersion()==-1,"initial state");
  update(1200,1250,"A");Check(reader.refresh==0 && markerReadState.cacheValid && markerReadState.fullReadTick==1000 && markers.Length==1,"initial full");
  var request=new AlertMarkerReadRequest();
  var config=search.config;
  search.startTime=100;search.endTime=2000;
  buildMarkerReadRequest(marketContext,search,markerReadState,1140,1190,request);
  Check(request.symbol=="USDJPY" && request.timeFrame==60 && request.sourceMode=="LIVE" && request.sourceServer=="A","source");
  Check(request.runId==1 && !request.allRuns && request.entryOnly && request.startTime==100 && request.endTime==2000,"automatic Run and filters");
  Check(request.refreshTime==1140 && request.previousKnownTime==1190 && request.knownTime==1250 &&
   request.previousMaxId==1 && request.previousSchemaVersion==3,"snapshot and clock boundaries");
  config.runId=42;buildMarkerReadRequest(marketContext,search,markerReadState,0,0,request);Check(request.runId==42,"configured Run before cached Run");
  config.runId=0;search.allRuns=true;buildMarkerReadRequest(marketContext,search,markerReadState,0,0,request);Check(request.runId==0 && request.allRuns,"all Runs");
  search.startTime=search.endTime=0;search.allRuns=false;
  Check(drawer.drawResult.markersCreated,"initial markers require front restoration");
  update(1200,1255,"A");Check(reader.calls==1 && redraws==1,"same bar skips DB");
  Check(drawer.drawResult.readSkipped && !drawer.drawResult.markersCreated,"skipping the DB read clears the previous creation signal");
  tick=61000;reader.maximum=2;reader.rows=new[]{new ZigZagElliotAlertHistoryMarker{alertId=2,barTime=1260}};
  update(1260,1310,"A");Check(reader.refresh==1140 && reader.previousKnown==1250 && reader.requestedRun==1,"delta preserves run and old clock");
  Check(markers.Length==2 && markerReadState.getMaxId()==2 && markerReadState.fullReadTick==1000 && markerReadState.getSchemaVersion()==3,"delta retains prefix and deadline");
  Check(logger.notices==1 && markerReadState.lastUnavailableCount==0,"unchanged status only logs initial read");
  tick=121000;reader.fail=true;reader.maximum=3;update(1320,1370,"A");
  Check(!markerReadState.cacheValid && markerReadState.getMaxId()==2 && markers.Length==2,"failed read preserves cache but invalidates reuse");
  Check(lastError=="failed" && markerReadState.getResolvedRunId()==1 && logger.notices==1,"failure does not accept results");
  reportError("failed");Check(logger.errors==1,"duplicate failure suppressed after close");
  update(1320,1375,"A");Check(reader.calls==3 && redraws==3,"failed read still waits for next bar");
  reader.fail=false;tick=181000;update(1380,1430,"A");
  Check(reader.refresh==0 && markerReadState.fullReadTick==181000 && markers.Length==1,"retry full replaces prefix");
  Check(lastError=="" && logger.notices==2,"recovery logged once and error cleared");
  reader.rows[0].available=false;
  tick=781000;update(1440,1490,"A");Check(reader.refresh==0 && markerReadState.fullReadTick==781000,"full deadline");
  Check(markerReadState.lastUnavailableCount==1 && logger.notices==3,"changed unavailable count logged");
  tick=782000;reader.rows=new ZigZagElliotAlertHistoryMarker[0];update(1440,1490,"B");
  Check(reader.refresh==0 && reader.requestedRun==0 && markers.Length==0,"server change clears cache and run");
  tick=783000;update(1200,1250,"B");Check(reader.refresh==0,"time rollback");
  update(0,0,"");Check(!markerReadState.cacheValid && markers.Length==0 && redraws==7,"unavailable context");
  reader.maximum=4;failAllocation=true;tick=784000;update(1260,1310,"B");
  Check(!markerReadState.cacheValid && markerReadState.getMaxId()==3 && markerReadState.fullReadTick==783000 && markers.Length==0 && redraws==8,"failed merge cannot accept read metadata");
  Check(markerReadState.getResolvedRunId()==0 && lastError!="","failed merge does not switch Run");
  failAllocation=false;tick=785000;update(1320,1370,"B");
  Check(reader.refresh==0 && markerReadState.cacheValid && markerReadState.getMaxId()==4 && markerReadState.fullReadTick==785000,"merge failure retries full");
  update(1320,1360,"B");
  Check(reader.refresh==0 && reader.requestedRun==0 && reader.previousKnown==1370,"known time rollback on same bar");
  reader.rows=new[]{new ZigZagElliotAlertHistoryMarker{alertId=5,barTime=1380,available=false}};
  update(1380,1430,"B");Check(!reused && markers.Length==1,"appended row");
  reader.rows=new ZigZagElliotAlertHistoryMarker[0];update(1440,1490,"B");
  Check(!reused && markers.Length==0,"empty read removes old tail");
  reader.rows=new[]{new ZigZagElliotAlertHistoryMarker{alertId=6,barTime=1380,available=false}};
  update(1500,1550,"B");reader.rows=new ZigZagElliotAlertHistoryMarker[0];
  update(1560,1610,"B");update(1620,1670,"B");
  failAllocation=true;reader.maximum=8;update(1680,1730,"B");
  Check(reused && markerReadState.getMaxId()==8 && markerReadState.cacheValid,"empty tail skips allocation and commits metadata");
  Check(markers.Length==1 && markers[0].alertId==6 && markerReadState.lastUnavailableCount==1,"unchanged prefix retained");
  return "PASS";
 }
 public string RunView(){
  search.allRuns=true;search.startTime=100;search.endTime=1000;
  updateVisible(1200,1250,"A",null);
  Check(reader.opens==0,"missing viewport never opens DB");
  first=50;last=500;updateVisible(1200,1250,"A",null);
  Check(reader.calls==1 && reader.lastStart==100 && reader.lastEnd==500,"clip to start date");
  updateVisible(1200,1251,"A",null,true);
  Check(reader.calls==1,"redraw reuses viewport");
  first=300;last=600;updateVisible(1200,1252,"A",null,true);
  Check(reader.calls==2 && reader.lastStart==500 && reader.lastEnd==600,"query right edge only");
  first=200;last=500;updateVisible(1200,1253,"A",null,true);
  Check(reader.calls==3 && reader.lastStart==200 && reader.lastEnd==300,"query left edge only");
  first=300;last=400;updateVisible(1200,1254,"A",null,true);
  Check(reader.calls==3,"zoom in reuses both edges");
  first=900;last=1100;updateVisible(1200,1255,"A",null,true);
  Check(reader.calls==4 && reader.lastStart==900 && reader.lastEnd==1000,"jump clipped to end date");
  updateVisible(1260,1261,"A",null,true);
  Check(reader.calls==4,"wait for new bar analysis");
  updateVisible(1260,1261,"A",null);
  Check(reader.calls==5,"new bar read after analysis");
  first=1100;last=1200;updateVisible(1260,1262,"A",null,true);
  Check(reader.calls==5 && markers.Length==0,"outside date range skips query");
  first=900;last=1100;updateVisible(1260,1263,"A",null,true);
  Check(reader.calls==6,"read again when returning to same range");
  return "PASS view";
 }
 public string RunYear(){
  marketContext.symbolName="YEAR";search.config.firstYear=2027;search.allRuns=true;
  update(960,999,"A");
  Check(markers.Length==1 && markers[0].alertId==7,"legacy marker");
  update(1140,1150,"A");
  Check(markers.Length==2 && markers[0].alertId==7 && markers[1].alertId!=7,"year-specific marker IDs");
  Check(showMarker(1) && reader.path=="2027/db" && reader.localId==7 && panel.selected==markers[1].alertId,"new year detail");
  Check(showMarker(0) && reader.path=="db" && reader.localId==7 && panel.selected==7,"prior year detail");
  update(1200,1250,"A");
  Check(reader.path=="2027/db" && reader.refresh==1080 && markers.Length==2,"incremental after switching detail");
  return "PASS year";
 }
 public string RunConnection(){
  reader.rows=new[]{new ZigZagElliotAlertHistoryMarker{alertId=10,barTime=100},
    new ZigZagElliotAlertHistoryMarker{alertId=11,barTime=160,available=false},
    new ZigZagElliotAlertHistoryMarker{alertId=12,barTime=220}};
  Check(reader.opens==0,"no eager connection");update(1200,1250,"A");
  Check(reader.opens==1 && reader.closes==0 && readerConnected,"first read keeps connection");
  Check(showMarker(2) && savedPanelData.canPrevious && !savedPanelData.canNext,"last selection skips unavailable previous row");
  Check(showMarker(0) && !savedPanelData.canPrevious && savedPanelData.canNext,"first selection skips unavailable next row");
  tick+=60000;update(1260,1310,"A");
  Check(reader.opens==1 && reader.snapshots==2 && reader.closes==0,"list and detail reuse one connection");
  reader.failSnapshot=true;Check(!showMarker(0) && panel.selected==10,"snapshot failure preserves panel");
  Check(reader.closes==1 && !readerConnected && !markerReadState.cacheValid,"snapshot failure closes and invalidates delta state");
  reader.failSnapshot=false;Check(showMarker(0) && reader.opens==2,"detail retries by reopening");
  update(1320,1370,"A");Check(reader.refresh==0 && reader.opens==2,"list reconciles fully after failed detail even if detail reopened");
  reader.fail=true;update(1380,1430,"A");Check(reader.closes==2 && !readerConnected,"list failure closes");
  reader.fail=false;reader.failOpen=true;int calls=reader.calls;
  update(1440,1490,"A");Check(reader.opens==3 && reader.calls==calls && !readerConnected,"open failure never reads");
  reader.failOpen=false;update(1500,1550,"A");Check(reader.opens==4 && reader.refresh==0,"next bar reconnects and reconciles");
  update(1500,1550,"B");Check(reader.opens==5 && reader.closes==3,"server change reconnects on same bar");
  update(1200,1250,"B");Check(reader.opens==6 && reader.closes==4,"rewind reconnects");
  update(0,0,"");Check(!readerConnected && reader.closes==5,"unavailable context releases connection");
  update(1260,1310,"B");Check(reader.opens==7,"context recovery reconnects");
  closeReader();closeReader();Check(!readerConnected && reader.closes==6,"shutdown release idempotent");
  return "PASS connection";
 }
}
'''
        result = run_csharp(source + types + read_state_fixture(), "(New-Object Fixture).Run(); (New-Object Fixture).RunConnection(); (New-Object Fixture).RunYear(); (New-Object Fixture).RunView()")
        self.assertIn("PASS view", result)
        self.assertIn("PASS year", result)
        self.assertIn("PASS connection", result)

    def test_scheduled_reads_coalesce_and_recover_after_busy_timers(self):
        source = 'using System;using System.Collections.Generic;\n' + read_state_fixture() + r'''
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var slots=new HashSet<ulong>();
  foreach(var symbol in new[]{"USDJPY","USDCHF","GBPAUD","GBPUSD","EURJPY","EURUSD","AUDJPY"}){
   var state=new DatabaseAlertReadState();state.configureSlot(symbol,5);
   Check(state.requestUpdate(600,610,"A",1000),"request initial read");
   Check(state.takePendingBar(1000,false)==0,"no immediate read");
   for(ulong tick=2000;tick<=4000;tick+=1000){
    if(state.takePendingBar(tick,false)==600){slots.Add(tick);break;}
    Check(tick<4000,"no later than third idle timer");
   }
   Check(state.takePendingBar(9000,false)==0,"once only");
   state.beginRead(600,610,"A");
   Check(!state.requestUpdate(600,620,"A",10000),"same bar handled inline");
   Check(state.requestUpdate(900,910,"A",10000),"next bar");
   Check(state.requestUpdate(1200,1210,"A",14000),"latest bar replaces previous");
   Check(state.takePendingBar(14999,true)==0 && state.takePendingBar(15000,true)==1200,"bounded busy wait");
   state.accept(7,12,4,0,16000);
   Check(state.requestUpdate(600,620,"B",20000),"new server");
   Check(state.cacheValid && state.getResolvedRunId()==7 && state.getSourceServer()=="A","queue preserves current snapshot");
   Check(!state.requestUpdate(600,620,"",21000) && state.takePendingBar(30000,false)==0,"cancel when disconnected");
   Check(state.requestUpdate(600,609,"A",31000) && state.takePendingBar(10,false)==600,"time and tick rewind");
   Check(state.requestUpdate(900,920,"A",32000),"queue next bar before filter change");
   state.restartFilteredRead();
   Check(!state.hasPendingUpdate() && state.getResolvedRunId()==7,"filter keeps selected Run only");
   Check(state.requestUpdate(600,620,"A",33000) && state.getRefreshTime(33000,"LIVE",false,60)==0,
      "same bar refreshes whole period after filter change");
  }
  Check(slots.Count==3,"all three timer slots used");
  return "OK";
 }
}'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_staggered_first_reconciliation_then_ten_minutes(self):
        source = 'using System;using System.Collections.Generic;\n' + read_state_fixture() + r'''
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var slots=new HashSet<ulong>();
  foreach(var symbol in new[]{"USDJPY","USDCHF","GBPAUD","GBPUSD","EURJPY","EURUSD","AUDJPY"}){
   foreach(int frame in new[]{1,5,15,16385}){
    var state=new DatabaseAlertReadState();state.configureSlot(symbol,frame);
    state.beginRead(200000,200010,"A");
    Check(state.getRefreshTime(1000,"LIVE",false,frame)==0,"initial read immediate");
    state.accept(1,10,3,0,1000);
    ulong interval=state.fullReadInterval;
    slots.Add(interval);
    Check(interval>=60000 && interval<=600000 && interval%60000==0,"first slot bounds");
    state.accept(1,11,3,100,2000);
    Check(state.getRefreshTime(999+interval,"LIVE",false,frame)>0,"delta cannot move deadline");
    Check(state.getRefreshTime(1000+interval,"LIVE",false,frame)==0,"first deadline");
    state.accept(1,11,3,0,1000+interval);
    Check(state.getRefreshTime(600999+interval,"LIVE",false,frame)>0,"repeat interval");
    Check(state.getRefreshTime(601000+interval,"LIVE",false,frame)==0,"ten minutes");
    state.invalidate();state.accept(1,11,3,0,900000);
    Check(state.fullReadInterval==interval,"reconnect uses the same first slot");
   }
  }
  Check(slots.Count>=5,"symbols and timeframes spread first full reads");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "[Fixture]::Run()"))

    def test_refresh_policy_and_ordered_tail_replacement(self):
        refresh = syntax(method(display_tests.DISPLAY, "getMarkerRefreshTime"))
        merge = merge_body()
        source = r'''
using System;
public class Context { public int timeFrame=60; }
public class Marker { public long alertId,barTime; }
public class Fixture {
 DatabaseAlertReadState markerReadState=new DatabaseAlertReadState();
 class Filters {public bool allRuns;public string sourceMode="LIVE";}
 Filters search=new Filters();
 Context marketContext=new Context();Marker[] markers=new Marker[0];bool failAllocation;
 int PeriodSeconds(int frame){return frame;}
 int ArraySize<T>(T[] values){return values.Length;}
 int ArrayResize(ref Marker[] values,int count){if(failAllocation)return -1;Array.Resize(ref values,count);return count;}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 long getMarkerRefreshTime(ulong fromNowTick){
'''+refresh+r'''}
 bool mergeMarkerChanges(ref Marker[] fromCurrent,Marker[] fromMarkers,long fromReadStart){
'''+merge+r'''}
 bool mergeVisible(ref Marker[] fromCurrent,Marker[] fromEdge,long fromStart,long fromEnd,bool fromPrepend){
'''+merge_body("mergeVisible")+r'''}
 public string Run(){
  markerReadState.beginRead(1200,1250,"A");
  markerReadState.accept(1,10,3,0,1000);
  Check(markerReadState.getReadRunId(false,0)==1 && markerReadState.getReadRunId(false,8)==8
        && markerReadState.getReadRunId(true,0)==0,"automatic, fixed and all runs");
  markerReadState.accept(2,11,4,1140,2000,3);
  Check(!markerReadState.shouldLogRead(2,3,false) && markerReadState.shouldLogRead(2,3,true)
        && markerReadState.shouldLogRead(1,3,false) && markerReadState.shouldLogRead(2,0,false),"read log changes");
  Check(markerReadState.getResolvedRunId()==2 && markerReadState.getMaxId()==11 && markerReadState.getSchemaVersion()==4
        && markerReadState.fullReadTick==1000 && markerReadState.cacheValid,"delta commits run and cursor without extending full read deadline");
  Check(getMarkerRefreshTime(600999)==1140,"tail before fixed deadline");
  Check(getMarkerRefreshTime(601000)==0 && getMarkerRefreshTime(999)==0,"deadline and tick rollback");
  markerReadState.invalidate();Check(getMarkerRefreshTime(2000)==0,"invalid cache");markerReadState.accept(1,10,3,0,1000);
  search.sourceMode="TESTER";Check(getMarkerRefreshTime(2000)==0,"tester full");search.sourceMode="LIVE";
  markerReadState.accept(0,10,3,0,1000);Check(getMarkerRefreshTime(2000)==0,"unresolved run");search.allRuns=true;
  Check(getMarkerRefreshTime(2000)==1140,"all runs can use delta");
  markerReadState.lastBarTime=0;Check(getMarkerRefreshTime(2000)==0,"missing previous bar");
  markerReadState.lastBarTime=60;Check(getMarkerRefreshTime(2000)==0,"no preceding positive bar");
  markerReadState.lastBarTime=1200;marketContext.timeFrame=0;Check(getMarkerRefreshTime(2000)==0,"invalid period");marketContext.timeFrame=60;
  var first=new Marker{alertId=1,barTime=100};var old=new Marker{alertId=2,barTime=200};
  markers=new[]{first,old,new Marker{alertId=3,barTime=200}};
  var shifted=new[]{old,new Marker{alertId=5,barTime=300}};
  Check(mergeVisible(ref shifted,new[]{first},100,300,true) && shifted.Length==2 && shifted[0]==first && shifted[1]==old,"scroll left");
  var next=new Marker{alertId=6,barTime=400};
  Check(mergeVisible(ref shifted,new[]{next},200,500,false) && shifted.Length==2 && shifted[0]==old && shifted[1]==next,"scroll right");
  Check(mergeVisible(ref shifted,new Marker[0],250,400,false) && shifted.Length==0,"zoom and trim both edges");
  var replacement=new Marker{alertId=4,barTime=200};
  Check(mergeMarkerChanges(ref markers,new[]{replacement},200) && markers.Length==2 && ReferenceEquals(markers[0],first) && markers[1].alertId==4,"whole boundary time replaced");
  Check(mergeMarkerChanges(ref markers,new Marker[0],200) && markers.Length==1,"empty tail removes old rows");
  failAllocation=true;Check(!mergeMarkerChanges(ref markers,new[]{replacement},0) && markers[0].alertId==1,"allocation failure");failAllocation=false;
  Check(mergeMarkerChanges(ref markers,new[]{replacement},0) && markers.Length==1 && markers[0].alertId==4,"full reconciliation");
  Check(mergeMarkerChanges(ref markers,new Marker[0],0) && markers.Length==0,"full empty");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source + read_state_fixture(), "(New-Object Fixture).Run()"))

    def test_empty_tail_requires_a_successful_end_of_results(self):
        probe = syntax(method(display_tests.READER, "isMarkerTailEmpty"))
        probe = probe.replace("AlertMarkerSqlBuilder.getMarkerTailSql()", '"'+change_sql("getMarkerTailSql")+'"')
        probe = probe.replace("this.prepare(sql, error)", "this.prepare(sql, ref error)")
        probe = probe.replace("this.readNext(request, hasRow, error)", "this.readNext(request, ref hasRow, ref error)")
        source = r'''
using System;
public class Fixture {
 const int INVALID_HANDLE=-1;
 int mode,finalized;
 int prepare(string sql,ref string error){return mode==1?INVALID_HANDLE:7;}
 bool DatabaseBind(int request,int slot,object value){
  if(request!=7 || value.ToString()!=new[]{"USDJPY","1","900","1100"}[slot])throw new Exception("bindings");
  return mode!=2;
 }
 bool readNext(int request,ref bool hasRow,ref string error){hasRow=mode==4;return mode!=3;}
 void DatabaseFinalize(int request){finalized++;}
 bool isMarkerTailEmpty(string fromSymbol,int fromTimeFrame,long fromReadStart,long fromKnownTime){
''' + probe + r'''}
 public string Run(){
  for(mode=0;mode<5;mode++){
   finalized=0;
   if(isMarkerTailEmpty("USDJPY",1,900,1100)!=(mode==0))throw new Exception("probe outcome");
   if(finalized!=(mode==1?0:1))throw new Exception("query not finalized");
  }
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_transaction_schema_id_rollback_and_errors(self):
        body = syntax(method(display_tests.READER, "selectMarkerChanges"))
        body = body.replace("long[] alertIds;", "long[] alertIds=new long[0];")
        body = body.replace("ArrayFree(fromMarkers)", "ArrayFree(ref fromMarkers)")
        body = body.replace("isOpen(fromError)", "isOpen(ref fromError)")
        body = body.replace("prepareAlertColumnCache(fromError)", "prepareAlertColumnCache(ref fromError)")
        body = body.replace("readMarkerMaxId(fromMaxId, fromError)", "readMarkerMaxId(ref fromMaxId, ref fromError)")
        body = body.replace("fromKnownTime, fromReadStart, fromError)", "fromKnownTime, ref fromReadStart, ref fromError)")
        body = body.replace("fromEntryOnly, fromResolvedRunId, alertIds, fromMarkers, fromError,",
                            "fromEntryOnly, ref fromResolvedRunId, ref alertIds, ref fromMarkers, ref fromError,")
        body = body.replace('this.historyQuery.', 'this.')
        body = re.sub(r'(".*?marker changes"), fromError\)', r'\1, ref fromError)', body)
        source = r'''
using System;using System.Collections.Generic;
public class ZigZagElliotAlertHistoryMarker { public long alertId; }
public class Database {public int getHandle(){return 1;}}
public class AlertDisplayTiming {public static void mark(AlertDisplayTiming timing,int phase){}}
public class Fixture {
 const int alertDisplayRange=1;
 Database database=new Database();long alertColumnSchemaVersion=3,maximum=10;
 bool alertColumnCacheActive,failSelect,failCommit,failSchema;public bool cleared;
 long inserted=0,seenStart,seenEnd,seenRefresh;List<string> operations=new List<string>();
 bool isOpen(ref string error){return true;}
 bool prepareAlertColumnCache(ref string error){alertColumnCacheActive=true;return !failSchema;}
 bool readMarkerMaxId(ref long value,ref string error){value=maximum;return true;}
 bool noRows;int probes;
 bool isMarkerTailEmpty(string symbol,int frame,long start,long known){
  Check(operations.Count==1 && operations[0]=="BEGIN" && start>0,"probe inside incremental snapshot");
  probes++;return noRows;
 }
 bool extendMarkerReadStart(string symbol,int frame,long previous,long oldKnown,long known,ref long start,ref string error){
  if(inserted>0 && inserted<start)start=inserted;return true;
 }
 bool selectMarkers(string symbol,long run,long start,long end,bool entry,ref long resolved,ref long[] ids,
  ref ZigZagElliotAlertHistoryMarker[] rows,ref string error,string mode,string server,long known,int frame,bool all,long refresh){
  seenStart=start;seenEnd=end;seenRefresh=refresh;resolved=run;
  rows=new[]{new ZigZagElliotAlertHistoryMarker{alertId=maximum}};return !failSelect;
 }
 bool DatabaseExecute(int handle,string sql){operations.Add(sql);return sql!="COMMIT" || !failCommit;}
 void databaseError(string operation,ref string error){error=operation;}
 void clearAlertColumnCache(){cleared=true;alertColumnCacheActive=false;}
 void ArrayFree<T>(ref T[] values){values=new T[0];}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 void ResetLastError(){}
'''+history_read_fixture()+r'''
 bool selectMarkerChanges(string fromSymbol,long fromRunId,long fromStartTime,long fromEndTime,bool fromEntryOnly,
  string fromSourceMode,string fromSourceServer,long fromKnownTime,int fromTimeFrame,bool fromAllRuns,
  long fromRefreshTime,long fromPreviousKnownTime,long fromPreviousMaxId,long fromPreviousSchemaVersion,
  ref long fromResolvedRunId,ref ZigZagElliotAlertHistoryMarker[] fromMarkers,
  ref long fromReadStart,ref long fromMaxId,ref long fromSchemaVersion,ref string fromError,AlertDisplayTiming fromTiming=null){
'''+body+r'''}
 public string Run(){
  long run=0,start=0,max=0,schema=0;string error="";var rows=new ZigZagElliotAlertHistoryMarker[0];
  for(int test=0;test<9;test++){
   operations.Clear();cleared=false;maximum=10;inserted=0;failSelect=failCommit=failSchema=false;
   long previousSchema=3,previousMax=9,known=1100,refresh=900,requestedRun=1;
   if(test==1)inserted=100;
   if(test==2)previousSchema=2;
   if(test==3)previousMax=11;
   if(test==4)known=999;
   if(test==5)failSelect=true;
   if(test==6)failCommit=true;
   if(test==7)failSchema=true;
   if(test==8)requestedRun=0;
   bool ok=selectMarkerChanges("USDJPY",requestedRun,50,2000,true,"LIVE","A",known,1,false,
    refresh,1000,previousMax,previousSchema,ref run,ref rows,ref start,ref max,ref schema,ref error);
   Check(!alertColumnCacheActive && operations[0]=="BEGIN","snapshot scope");
   if(test>=5 && test<=7){
    Check(!ok && cleared && rows.Length==0 && max==0 && schema==-1 && operations[operations.Count-1]=="ROLLBACK","failure invalidates outputs");
   }else{
    Check(ok && max==10 && schema==3 && operations[operations.Count-1]=="COMMIT","commit outputs");
    Check(seenStart==50 && seenEnd==2000,"original filters retained");
    Check(start==(test==0 ? 900 : test==1 ? 100 : 0) && seenRefresh==start,"delta and invalidation");
   }
  }
  Check(probes==4,"no probe for full, rollback or invalid reads");
  noRows=true;failSelect=true;
  foreach(bool allRuns in new[]{false,true}){
   foreach(bool commitFailure in new[]{false,true}){
    failCommit=commitFailure;operations.Clear();
    bool ok=selectMarkerChanges("USDJPY",7,50,2000,true,"LIVE","A",1100,1,allRuns,
     900,1000,9,3,ref run,ref rows,ref start,ref max,ref schema,ref error);
    Check(rows.Length==0 && ok!=commitFailure,"empty tail bypasses expensive selection");
    if(ok)Check(run==(allRuns?0:7) && start==900 && max==10 && schema==3,"empty delta retains run and cursor");
    else Check(max==0 && start==0 && schema==-1 && operations.Contains("ROLLBACK"),"empty delta rollback");
   }
  }
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
