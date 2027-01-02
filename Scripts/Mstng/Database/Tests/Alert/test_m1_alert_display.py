"""Exercise production M1 selection SQL, snapshot validation and click navigation."""

import ast
import re
import sqlite3
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Alert.test_alert_marker_drawing import alert_names_fixture
from Common.test_elliot_panel import syntax
from Common.timeframe_mapping import frame_entity
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


BASE = ROOT / "Include/Mstng"
READER = (BASE / "Database/Query/ZigZagElliotAlertHistoryReader.mqh").read_text(encoding="utf-8-sig")
ANALYSIS = (BASE / "Database/Query/AlertAnalysisValidator.mqh").read_text(encoding="utf-8-sig")
SQL_BUILDER = (BASE / "Database/Query/AlertMarkerSqlBuilder.mqh").read_text(encoding="utf-8-sig")
DISPLAY = (BASE / "Indicator/ZigZagElliot/AlertHistory/DatabaseAlertDisplayController.mqh").read_text(encoding="utf-8-sig")

PANEL = (BASE / "Indicator/ZigZagElliot/AlertHistory/DatabaseAlertPanel.mqh").read_text(encoding="utf-8-sig")


def selection_sql():
    body = method(SQL_BUILDER, "build")
    body = body[body.index('string sql = "WITH candidates'):body.index('sql += "SELECT a.id')]
    literals = re.findall(r'\bsql\s*(?:\+=|=)\s*("(?:[^"\\]|\\.)*")\s*;', body)
    return "".join(ast.literal_eval(value) for value in literals) + "SELECT id FROM selected ORDER BY current_bar_time,id"


class M1SelectionTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.db.executescript("""
            CREATE TABLE zigzag_elliot_alert_runs(id INTEGER,source_mode TEXT,source_server TEXT);
            INSERT INTO zigzag_elliot_alert_runs VALUES(1,'LIVE','A'),(2,'LIVE','A'),(3,'TESTER','A'),(4,'LIVE','B');
            CREATE TABLE zigzag_elliot_alerts(id INTEGER PRIMARY KEY,run_id INTEGER,current_bar_time INTEGER,
                server_time INTEGER,jst_time INTEGER,side TEXT,is_entry INTEGER,entry_result TEXT,alert_text TEXT,
                market_signal_key TEXT,symbol_name TEXT,time_frame INTEGER,is_alert INTEGER);
        """)

    def add(self, alert, run=1, bar=100, server=110, key="same", entry=1, frame=1, side="BUY", symbol="USDJPY"):
        self.db.execute("INSERT INTO zigzag_elliot_alerts VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",
                        (alert, run, bar, server, server, side, entry, "ENTRY", "wave", key, symbol, frame, 1))

    def ids(self, run=0, start=0, end=0, known=0, frame=1, all_runs=1, refresh=0):
        return [row[0] for row in self.db.execute(selection_sql(),
                ("USDJPY", run, start, end, 1, "LIVE", "A", known, frame, all_runs, refresh))]

    def test_latest_signal_is_selected_after_filters_and_ties_use_id(self):
        self.add(1)
        self.add(2, run=2, server=120)
        self.add(3, run=2, server=120)
        self.add(4, run=3, server=130)
        self.add(5, run=4, server=140)
        self.add(6, run=2, server=150, entry=0)
        self.add(7, run=2, server=160, symbol="EURUSD")
        self.assertEqual(self.ids(), [3])
        self.assertEqual(self.ids(known=115), [1])
        self.assertEqual(self.ids(run=1, all_runs=0), [1])
        self.assertEqual(self.ids(all_runs=0), [3])

    def test_distinct_signals_and_missing_keys_are_retained(self):
        self.add(1)
        self.add(2, key="other", side="SELL")
        self.add(3, key="")
        self.add(4, key=None)
        self.add(5, bar=200, server=210, key="later")
        self.assertEqual(self.ids(), [1, 2, 3, 4, 5])
        self.assertEqual(self.ids(start=100, end=200), [1, 2, 3, 4])
        self.assertEqual(self.ids(start=200), [5])

    def test_marker_sql_keeps_column_order_and_selects_only_the_adopted_frames(self):
        """Run the production projection against SQLite, including a partial legacy schema."""
        source = r"""
using System;
public class MarkerSql {
    static int ArraySize(string[] items) { return items.Length; }
    static string IntegerToString(int value) { return value.ToString(); }
    static int StringFind(string value,string key) { return value.IndexOf(key,StringComparison.Ordinal); }
    static string frameSource(string fromTable,bool fromCorrected,string fromColumns,
            string fromPointTable,string fromPointColumns) {
""" + method(SQL_BUILDER, "frameSource").replace("string fields[]", "string[] fields").replace(
            "(int)fromCorrected", "Convert.ToInt32(fromCorrected)") + """
    }
    static string combineFrames(string fromOriginalFrames,string fromCorrectedFrames) {
""" + method(SQL_BUILDER, "combineFrames") + """
    }
    static string build(bool fromHasCorrections,string fromCorrectionProjection,
            string fromOriginalFrames,string fromCorrectedFrames) {
""" + method(SQL_BUILDER, "build") + r"""
    }
    public static string[] Queries() {
        string columns=",alert_id,time_frame,is_buy,latest_elliot_label,";
        string original=frameSource("zigzag_elliot_alert_timeframes",false,columns,"",",");
        string corrected=frameSource("zigzag_elliot_alert_corrected_timeframes",true,columns,"",",");
        string projection="c.correction_status,c.selected_alert_text,c.correction_time_frame,c.original_direction,c.corrected_direction,c.selected_analysis";
        return new[]{build(false,"",original,""),build(true,"",original,corrected),
                     build(true,projection,original,corrected),build(false,"","","")};
    }
}
"""
        queries = run_csharp(source, "[MarkerSql]::Queries()").splitlines()
        self.assertEqual(len(queries), 4)
        self.add(1)
        self.db.executescript("""
            CREATE TABLE zigzag_elliot_alert_timeframes(alert_id,time_frame,is_buy,latest_elliot_label,current_open);
            INSERT INTO zigzag_elliot_alert_timeframes VALUES (1,1,1,'3',150);
            CREATE TABLE zigzag_elliot_alert_corrected_timeframes(alert_id,time_frame,is_buy,latest_elliot_label);
            INSERT INTO zigzag_elliot_alert_corrected_timeframes VALUES (1,1,0,'5');
            CREATE TABLE zigzag_elliot_alert_corrections(alert_id,correction_status,selected_alert_text,
                correction_time_frame,original_direction,corrected_direction,selected_analysis);
            INSERT INTO zigzag_elliot_alert_corrections VALUES (1,'APPLIED','selected',15,'SELL','BUY','CORRECTED');
        """)
        args = ("USDJPY", 0, 0, 0, 1, "LIVE", "A", 120, 1, 1, 0)
        for sql, expected in zip(queries, [(None, 1, '3'), ('INCOMPLETE', 1, '3'),
                                          ('APPLIED', 0, '5'), (None, None, None)]):
            row, = self.db.execute(sql, args)
            self.assertEqual(len(row), 25)
            self.assertEqual((row[0], row[9]), (1, 150))
            self.assertEqual((row[10], row[17], row[20]), expected)
            self.assertEqual((row[18], row[19], row[23], row[24]), (None,) * 4)

    def test_other_timeframes_deduplicate_only_matching_all_run_signals(self):
        for frame in (5, 15, 16385):
            self.add(frame, frame=frame)
            self.add(frame + 100000, run=2, frame=frame)
            self.add(frame + 200000, run=2, frame=frame, key="other")
            self.assertEqual(self.ids(frame=frame), [frame + 100000, frame + 200000])
            self.assertEqual(self.ids(frame=frame, run=1, all_runs=0), [frame])


class M1DisplayBehaviorTests(unittest.TestCase):
    def test_clicks_and_navigation_use_saved_ids_and_skip_unavailable_rows(self):
        methods = ""
        for name, signature in (
            ("onObjectClick", "bool onObjectClick(string fromName)"),
            ("navigatePanel", "bool navigatePanel(int fromDirection)"),
            ("showBar", "bool showBar(long fromBar=0)"),
            ("syncSelection", "void syncSelection(long fromClickedBar=0)"),
            ("countAt", "int countAt(Marker[] fromMarkers,long fromBar,ref int fromLatest)"),
            ("matchesMarker", "bool matchesMarker(Marker fromMarker,int fromTimeFrame,string fromKind,string fromKey)"),
            ("findClickedMarkerIndex", "int findClickedMarkerIndex(Marker[] fromMarkers,int fromTimeFrame,string fromName,string fromPrefix)"),
            ("findNavigationTarget", "int findNavigationTarget(Marker[] fromMarkers,long fromAlertId,int fromDirection)"),
            ("findMarkerIndex", "int findMarkerIndex(Marker[] fromMarkers,long fromAlertId)"),
            ("findAdjacentMarkerIndex", "int findAdjacentMarkerIndex(Marker[] fromMarkers,int fromIndex,int fromDirection)"),
        ):
            owner = DISPLAY if name in ("onObjectClick", "navigatePanel", "showBar", "syncSelection") else PANEL
            body = syntax(method(owner, name)).replace("this.savedPanel.", "this.")
            body = body.replace(", latest)", ", ref latest)")
            body = body.replace("Constant.PREFIX_FIXED, key)", "Constant.PREFIX_FIXED, ref key)")
            methods += signature + " {" + body + "}\n"
        source = r'''
using System;
public class Constant { public const string PREFIX_FIXED="Live-"; }
public class Context { public int timeFrame=1; }
public class Panel {
    public long id,time;public int count;public bool visible=true;
    public long getSavedAlertId(){return id;} public long getSavedTime(){return time;}
    public bool isVisible(){return visible;} public bool isSavedAlertMode(){return id>0;}
    public bool isSavedObservationMode(){return id==0 && time>0;}
    public void setAlertSource(int value){count=value;}
}
public class DrawChartRedrawBatch {public static void request(int id){}}
public class Selection {
    long bar;
    public bool sync(string prefix,int frame,long value){return sync(prefix,value);}
    public bool sync(string prefix,long value){bool changed=value!=bar;bar=value;return changed;}
    public long getDrawnBar(){return bar;}
}
public class Marker { public bool available=true;public int isEntry=1;public long alertId,barTime;public string side="BUY"; }
public class Fixture {
    const int PERIOD_M1=1,PERIOD_M5=5;
    long sourceBar;bool observationsEnabled=true;
    Selection selectionLine=new Selection(),selectionTime=new Selection();
    int PeriodSeconds(int frame){return frame*60;}
    Context marketContext=new Context();Panel panel=new Panel();string objectPrefix="Db-";
    Marker[] markers={new Marker{alertId=10,barTime=100},new Marker{alertId=11,barTime=200,available=false},
        new Marker{alertId=12,barTime=300},new Marker{alertId=13,barTime=300,side="SELL"}};
    int shows;bool fail;
    static int ArraySize<T>(T[] items) { return items.Length; }
    static string IntegerToString(long value) { return value.ToString(); }
    bool showMarker(int index) { if(fail) return false;shows++;panel.id=markers[index].alertId;return true; }
    static void Check(bool value,string message) { if(!value) throw new Exception(message); }
    public string Run() {
        var original=markers;markers=null;
        Check(!onObjectClick("Button") && !onObjectClick("Other-Marker-10") && !onObjectClick("Db-Marker-"),"skip unrelated names before array scan");
        markers=original;
        Check(!onObjectClick("Db-Marker-010") && !onObjectClick("Db-Marker-10x"),"exact key only");
        Check(onObjectClick("Live-TextMTF_3in3300") && panel.id==13,"latest matching label wins");
        Check(onObjectClick("Db-MarkerLink-10") && panel.id==10,"link uses alert ID");
        Check(onObjectClick("Db-Marker-10") && panel.id==10,"marker uses alert ID");
        Check(!navigatePanel(-1) && navigatePanel(1) && panel.id==12,"skip unavailable and stop at edge");
        Check(navigatePanel(1) && panel.id==13,"different signals at same time stay navigable");
        Check(!navigatePanel(1) && !navigatePanel(0),"newest edge and invalid direction");
        Check(onObjectClick("Db-EntryLine-1BUY300") && panel.id==12,"saved entry line resolves side and bar");
        Check(onObjectClick("Live-EntryLineMTF3in31SELL300") && panel.id==13,"merged live line remains clickable");
        Check(onObjectClick("Live-TextMTF_3in3100") && panel.id==10,"merged live label remains clickable");
        Check(!onObjectClick("Other-Marker-10") && !onObjectClick("Db-Marker-11"),"foreign and unavailable labels ignored");
        fail=true;Check(onObjectClick("Db-Marker-12") && panel.id==10,"failed click consumed without changing selection");
        Check(!navigatePanel(1) && panel.id==10,"load failure keeps previous selection");fail=false;
        panel.id=0;Check(!navigatePanel(1),"observation and current selections cannot navigate alerts");
        int latest=0;
        Check(countAt(markers,300,ref latest)==2 && latest==3,"two alerts on one bar");
        Check(countAt(markers,200,ref latest)==0 && latest==-1,"unavailable");
        foreach(int frame in new[]{5,15,16385}){
            marketContext.timeFrame=frame;
            Check(onObjectClick("Db-Marker-10") && panel.id==10 && navigatePanel(1) && panel.id==12,"multi timeframe");
            markers[2].isEntry=0;
            Check(!onObjectClick("Db-EntryLine-"+frame+"BUY300") && onObjectClick("Db-Marker-12"),"non-entry label only");
            markers[2].isEntry=1;
        }
        marketContext.timeFrame=1;
        markers=new[]{new Marker{alertId=21,barTime=600},new Marker{alertId=22,barTime=780}};
        panel.id=0;panel.time=600;syncSelection(780);syncSelection();
        Check(panel.count==1 && showBar() && panel.id==22,"M1 lookup keeps clicked minute within M5");
        panel.time=780;syncSelection();
        Check(panel.count==-1 && selectionLine.getDrawnBar()==780 && selectionTime.getDrawnBar()==780,"alert time and switch");
        panel.id=0;panel.time=600;syncSelection();
        Check(selectionLine.getDrawnBar()==0 && showBar() && panel.id==22,"round trip keeps M1");
        panel.id=0;panel.time=900;syncSelection();
        Check(panel.count==0 && !showBar(),"next M5 cannot reuse previous minute");
        panel.id=21;panel.time=600;syncSelection();panel.visible=false;syncSelection();
        Check(panel.count==0 && selectionLine.getDrawnBar()==0 && selectionTime.getDrawnBar()==0,"close clears selection");
        return "PASS M1 click navigation";
    }
''' + methods + "}"
        self.assertIn("PASS M1 click navigation", run_csharp(source + alert_names_fixture(), "(New-Object Fixture).Run()\n"))

    def test_navigation_refresh_preserves_snapshot_and_other_panel_selection(self):
        methods = ""
        for name, signature in (
            ("findMarkerIndex", "int findMarkerIndex(Marker[] fromMarkers,long fromAlertId)"),
            ("findAdjacentMarkerIndex", "int findAdjacentMarkerIndex(Marker[] fromMarkers,int fromIndex,int fromDirection)"),
            ("applyNavigation", "void applyNavigation(Marker[] fromMarkers,int fromIndex)"),
            ("updatePanelNavigation", "void updatePanelNavigation(Marker[] fromMarkers,Panel fromPanel)"),
        ):
            methods += signature + " {" + syntax(method(PANEL, name)) + "}\n"
        source = r'''
using System;
public class Marker {public long alertId;public bool available=true;}
public class Data {public long savedAlertId=20;public bool canPrevious,canNext;public string title="saved snapshot";}
public class Panel {
 public long id=20;public int updates;
 public long getSavedAlertId(){return id;}
 public void updateSaved(Data data){updates++;if(data.title!="saved snapshot")throw new Exception("snapshot replaced");}
}
public class Fixture {
 Data savedPanelData=new Data();
 int ArraySize<T>(T[] values){return values.Length;}
 void Check(bool ok,string message){if(!ok)throw new Exception(message);}
''' + methods + r'''
 public string Run(){
  var panel=new Panel();var rows=new[]{new Marker{alertId=10},new Marker{alertId=20},new Marker{alertId=30,available=false}};
  updatePanelNavigation(rows,panel);Check(savedPanelData.canPrevious && !savedPanelData.canNext,"skip unavailable next");
  rows[2].available=true;updatePanelNavigation(rows,panel);Check(savedPanelData.canNext,"newly available row");
  panel.id=99;updatePanelNavigation(rows,panel);panel.id=0;updatePanelNavigation(rows,panel);
  updatePanelNavigation(rows,null);Check(panel.updates==2,"other source and closed panel untouched");
  panel.id=20;updatePanelNavigation(new Marker[0],panel);
  Check(!savedPanelData.canPrevious && !savedPanelData.canNext && savedPanelData.savedAlertId==20,"removed selection retained with navigation disabled");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_snapshot_validation_accepts_eight_frames_and_rejects_missing_m1(self):
        source = "using System;\n"
        for entity in ("ZigZagElliotAlertEntity", "ZigZagElliotAlertTimeFrameEntity", "ZigZagElliotAlertPointEntity"):
            text = (BASE / f"Database/Entity/Alert/{entity}.mqh").read_text(encoding="utf-8-sig")
            if entity == "ZigZagElliotAlertTimeFrameEntity":
                text = frame_entity(text)
            fields = re.findall(r"^\s*(long|int|double|bool|string|datetime)\s+(\w+);", text, re.M)
            source += "public class " + entity + " {" + "".join(
                "public " + ("long" if kind == "datetime" else kind) + " " + name + ";" for kind, name in fields) + "}\n"
        body = syntax(method(ANALYSIS, "validateAnalysis")).replace("(int)(i == frameCount - 1)", "Convert.ToInt32(i == frameCount - 1)")
        source += r'''
public class ValidationFixture {
    const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
    static int ArraySize<T>(T[] values) { return values.Length; }
    static double MathAbs(double value) { return Math.Abs(value); }
    static double MathMax(double first,double second) { return Math.Max(first,second); }
    static bool samePrice(double fromLeft,double fromRight) {''' + method(ANALYSIS, "samePrice") + r'''}
    bool validateAnalysis(ZigZagElliotAlertEntity fromAlert,ZigZagElliotAlertTimeFrameEntity[] fromTimeFrames,
        ZigZagElliotAlertPointEntity[] fromPoints,long fromReferenceTime,double fromReferenceRate,
        bool fromCheckReferenceRate,ref string fromReason) {
''' + body + r'''
    }
    public string Run() {
        int[] frames={49153,32769,16408,16388,16385,15,5,1};
        string[] labels={"MN1","W1","D1","H4","H1","M15","M5","M1"};
        foreach(int count in new int[]{8,7,6,5}) {
            var alert=new ZigZagElliotAlertEntity{id=1,timeFrame=frames[count-1],side="BUY"};
            var rows=new ZigZagElliotAlertTimeFrameEntity[count];var points=new ZigZagElliotAlertPointEntity[count];
            for(int i=0;i<count;i++) {
                rows[i]=new ZigZagElliotAlertTimeFrameEntity{id=i+1,alertId=1,timeFrame=frames[i],timeFrameText=labels[i],
                    timeFrameOrder=i,isCurrentTimeFrame=Convert.ToInt32(i==count-1),isBuy=1,buySellLabel="BUY",pointCount=1};
                points[i]=new ZigZagElliotAlertPointEntity{id=i+1,alertTimeFrameId=i+1,timeFrame=frames[i],
                    barTime=100,rate=150,isLatest=1,isSignalReference=Convert.ToInt32(i==count-1)};
            }
            string reason="";
            if(!validateAnalysis(alert,rows,points,100,150,true,ref reason)) throw new Exception(reason);
            if(!validateAnalysis(alert,rows,points,100,150+1e-11,true,ref reason)) throw new Exception("rounding tolerance");
            if(validateAnalysis(alert,rows,points,100,150.01,true,ref reason)) throw new Exception("reference price mismatch");
            rows[count-1].timeFrame=0;
            if(validateAnalysis(alert,rows,points,100,150,true,ref reason)) throw new Exception("missing current frame accepted");
        }
        return "PASS snapshot frame validation";
    }
}
'''
        self.assertIn("PASS snapshot frame validation", run_csharp(source, "(New-Object ValidationFixture).Run()\n"))


if __name__ == "__main__":
    unittest.main()
