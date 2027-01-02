"""Verify production shutdown cleanup order and exact object ownership scope."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Alert.test_alert_marker_drawing import alert_names_fixture
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

DIRECTORY = ROOT / "Include/Mstng/Indicator/ZigZagElliot"


class ObjectCleanupTests(unittest.TestCase):
    def test_version_labels_use_program_versions_and_own_their_objects(self):
        label = (DIRECTORY / "Chart/ZigZagElliotVersionLabel.mqh").read_text(encoding="utf-8-sig")
        for name in ("List", "Monitor", "M5ObservationAll", "H1ObservationAll", "AlertHistory", "CorrectionHistory"):
            self.assertIn(f'"{name}"', method(label, "resolveBottom"))
            path = ROOT / "Indicators" / ("ZigZagElliot" + name + ".mq5")
            indicator = path.read_text(encoding="utf-8-sig")
            version = re.search(r"#property version\s+(\w+)", indicator)[1]
            self.assertIn(f'gVersionLabel.show("{path.stem}", {version});', method(indicator, "OnInit"))
            self.assertIn("gVersionLabel.destroy();", method(indicator, "OnDeinit"))
            self.assertIn("gVersionLabel.onChartEvent(", method(indicator, "OnChartEvent"))
            self.assertNotIn("gVersionLabel", method(indicator, "OnTimer"))
        self.assertIn("ZIGZAG_ELLIOT_PROGRAM_VERSION", method(label, "initialize"))
        self.assertIn("__DATETIME__", method(label, "draw"))
        self.assertIn('"ZigZagElliotInfoVersion"', method(label, "initialize"))
        source = r"""
using System;
public class Label {
 string text,labelName="",backgroundName="";
 int bottom,draws,checks;
 bool exists,visual,tester;
 const int MQL_VISUAL_MODE=1;
 const string prefix="FixedMstng";
 class Logger {}
 bool isStrategyTester(){return tester;}
 bool MQLInfoInteger(int mode){return visual;}
 int[] rows=new int[0];
 int ChartIndicatorsTotal(int chart,int window){return rows.Length+1;}
 const int OBJPROP_YDISTANCE=0;
 int probe;
 bool ObjectGetInteger(int chart,string name,int prop,int unused,ref long value){
  if(probe>=rows.Length)return false;
  value=rows[probe++];return true;
 }
 int resolveBottom(bool fromMain=false){""" + method(label,"resolveBottom").replace(
            "const int", "int").replace("string names[]", "string[] names").replace(
            "bool occupied[];", "bool[] occupied=new bool[names.Length];").replace(
            "ArrayResize(occupied, ArraySize(names))", "occupied.Length").replace(
            "ArraySize(names)", "names.Length").replace("ArraySize(occupied)", "occupied.Length").replace(
            "ArrayInitialize(occupied, false);", "").replace("Constant::PREFIX_FIXED", "prefix").replace(
            "0, other)", "0, ref other)") + r"""}
 int findObject(int chart,string name){checks++;return exists?0:-1;}
 string deleted="";
 void ObjectDelete(int chart,string name){deleted+=name+";";}
 void draw(Logger logger){draws++;exists=true;}
 void show(string fromProgram,string fromVersion){""" + method(label,"show").replace(
            "Util::", "").replace("Constant::PREFIX_FIXED", "prefix").replace(
            "Logger logger;", "Logger logger=new Logger();") + r"""}
 const int CHARTEVENT_OBJECT_DELETE=1;
 void onChartEvent(int fromId,string fromName){""" + method(label,"onChartEvent").replace(
            "Logger logger;", "Logger logger=new Logger();") + r"""}
 void restore(string fromName, Logger fromLogger){""" + method(label,"restoreIfDeleted") + r"""}
 bool prepareRestore(string fromName){""" + method(label,"prepareRestore").replace(
            "DrawSyncTiming::", "") + r"""}
 void destroy(){""" + method(label,"destroy") + r"""}
 public string Run(){
  tester=true;show("ZigZagElliotList","1");if(draws!=0)return "tester";
  visual=true;show("ZigZagElliotList","1");
  if(draws!=1||bottom!=28||text!="ZigZagElliotList v1"||labelName.StartsWith(prefix+"ZigZagElliotInfo"))return "visual";
  var second=new Label();second.show("ZigZagElliotMonitor","2");
  if(resolveBottom(true)!=8)return "main";
  rows=new[]{28,68};probe=0;if(resolveBottom()!=48)return "gap";
  rows=new[]{28,48,68,88,108};probe=0;if(resolveBottom()!=128)return "last free";
  onChartEvent(0,labelName);onChartEvent(1,second.labelName);
  restore(second.labelName,null);if(checks!=0)return "foreign";
  restore(labelName,null);if(draws!=1)return "delayed";
  exists=false;onChartEvent(1,backgroundName);restore(labelName,null);
  if(draws!=2||deleted!=labelName+";")return "background";
  exists=false;restore(labelName,null);if(draws!=3)return "label";
  string original=labelName;
  deleted="";destroy();destroy();onChartEvent(1,original);restore(original,null);
  return draws==3&&deleted==original+";"+original+"Background;"?"PASS":"cleanup";
 }
}
"""
        self.assertEqual("PASS", run_csharp(source, "(New-Object Label).Run()").strip())

    def test_retry_until_all_owners_are_checked(self):
        cleanup = (DIRECTORY / "Chart/ZigZagElliotObjectCleanup.mqh").read_text(encoding="utf-8-sig")
        source = r'''
public class Cleanup {
 bool pending,alerts,panels,observations;
 const int cleanupAllDisplays=3;
 string calls="";
 bool clearOrphans(bool active,int target,string alert,string panel,string observation){
  calls+=active && target==cleanupAllDisplays?alert+panel+observation:"?";
  return alerts && panels && observations;
 }
 void reset(){''' + method(cleanup,"reset") + r'''}
 bool isPending(){''' + method(cleanup,"isPending") + r'''}
 void collect(string fromAlertPrefix,string fromPanelPrefix,string fromObservationPrefix){''' + method(cleanup,"collect") + r'''}
 public string Run(){
  reset();observations=panels=true;collect("A","P","O");if(!isPending())return "alerts";
  alerts=true;panels=false;collect("A","P","O");if(!isPending())return "panels";
  panels=true;observations=false;collect("A","P","O");if(!isPending())return "observations";
  observations=true;collect("A","P","O");if(isPending())return "complete";
  collect("X","X","X");reset();collect("B","Q","R");
  return calls;
 }
}
'''
        self.assertEqual("APOAPOAPOAPOBQR", run_csharp(source, "(New-Object Cleanup).Run()").strip())

    def test_saved_displays_rollback_and_panel_ownership(self):
        saved = (DIRECTORY / "Chart/ZigZagElliotSavedDisplays.mqh").read_text(encoding="utf-8-sig")
        controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        lifecycle = (DIRECTORY / "Chart/ZigZagElliotChartLifecycle.mqh").read_text(encoding="utf-8-sig")
        connect = method(lifecycle, "connectElliotPanel")
        self.assertIn("this.savedDisplays.connectPanel(this.elliotPanel);", connect)
        self.assertIn("this.subscribeDeleteEvents();", connect)
        apply = method(lifecycle, "applyDeleteEvents")
        for schedule in ("DrawLabelCheckSchedule", "DrawObjectAuditSchedule", "DrawObjectCheckSchedule", "JapanTimeAxisView"):
            self.assertIn(schedule + "::setDeleteEvents(fromEnabled);", apply)
        events = (DIRECTORY / "Chart/ZigZagElliotChartEventController.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("processObjectDelete(fromObjectName, this.savedDisplays,", method(controller, "onChartEvent"))
        deletion = method(events, "processObjectDelete")
        self.assertEqual(re.findall(r"\.(notice\w+Deletion)\(fromObjectName\)", deletion), [
            "noticeObservationDeletion", "noticePanelDeletion", "noticeAxisDeletion", "noticeTimingDeletion",
            "noticeWaveDeletion", "noticeRankDeletion"
        ])
        source = r'''
using System;
public class Fixture {
 class Market {public int timeFrame;}
 class ZigZagElliotConfig {
  public bool databaseAlertDisplayEnabled=true,m5ObservationDisplayEnabled=true;
  public static bool supportsDatabaseAlertDisplay(int frame){return frame==5 || frame==15;}
  public static bool supportsM5ObservationDisplay(int frame){return frame==5;}
 }
 class Logger {public int errors;public void error(string name,string text){errors++;}}
 class Display {
  public static int live;public static Type fail;
  public object panel;
  public Display(){live++;}
  public bool initialize(Market context,ZigZagElliotConfig config){return GetType()!=fail;}
  public void setPanel(object value,bool observations=false){panel=value;}
  public void dispose(){live--;}
 }
 class DatabaseAlertDisplayController:Display{public string getObjectPrefix(){return "alert";}}
 class Panel {public string getOwnerPrefix(){return "panel";}}
 class Cleanup {
  public string kept="";public bool pending=true;
  public bool isPending(){return pending;}
  public void collect(string alerts,string panel,string observation){kept+=alerts+"/"+panel+"/"+observation;pending=false;}
 }
 class M5ObservationDisplayController:Display{public string getObjectPrefix(){return "obs";}}
 DatabaseAlertDisplayController databaseAlertDisplayController;
 M5ObservationDisplayController m5ObservationDisplayController;
 bool batchStatus,statusRestorePending;
'''
        args = "Market fromMarketContext,ZigZagElliotConfig fromConfig"
        for name, signature in (("initialize", args + ",Logger fromLogger"),
                                ("initializeDatabaseAlertDisplay", args),
                                ("initializeObservationDisplay", args + ",Logger fromLogger"),
                                ("connectPanel", "object fromPanel"), ("cleanupIfPending", "Cleanup fromCleanup,Panel fromPanel"), ("hasObservations", ""), ("releaseAlerts", ""), ("release", "")):
            body = method(saved, name).replace("NULL", "null").replace("ZigZagElliotConfig::", "ZigZagElliotConfig.")
            body = re.sub(r"delete this\.(\w+);", r"this.\1.dispose();", body)
            result = "void" if name in ("release", "releaseAlerts", "connectPanel", "cleanupIfPending") else "bool"
            source += result + " " + name + "(" + signature + "){" + body + "}\n"
        source += r'''
 public string Run(){
  var market=new Market{timeFrame=5};var config=new ZigZagElliotConfig();var log=new Logger();var panel=new object();
  foreach(var failed in new[]{typeof(DatabaseAlertDisplayController),typeof(M5ObservationDisplayController)}){
   Display.fail=failed;
   if(initialize(market,config,log) || Display.live!=0 || databaseAlertDisplayController!=null
       || m5ObservationDisplayController!=null)throw new Exception("rollback");
   connectPanel(panel);release();
  }
  Display.fail=null;
  if(log.errors!=1 || !initialize(market,config,log) || Display.live!=2)throw new Exception("recovery");
  connectPanel(panel);
  if(databaseAlertDisplayController.panel!=panel || m5ObservationDisplayController.panel!=panel)throw new Exception("shared panel");
  var cleanup=new Cleanup();cleanupIfPending(cleanup,new Panel());cleanupIfPending(cleanup,null);
  if(cleanup.kept!="alert/panel/obs")throw new Exception("active prefixes or repeated cleanup");
  batchStatus=statusRestorePending=true;
  market.timeFrame=15;
  if(!initialize(market,config,log) || Display.live!=1 || m5ObservationDisplayController!=null)throw new Exception("M15");
  if(batchStatus || statusRestorePending)throw new Exception("pending markers after reinitialization");
  config.databaseAlertDisplayEnabled=false;
  if(!initialize(market,config,log) || Display.live!=0)throw new Exception("disabled");
  cleanup.pending=true;cleanupIfPending(cleanup,null);
  if(cleanup.kept!="alert/panel/obs//")throw new Exception("disabled cleanup");
  release();release();
  if(Display.live!=0)throw new Exception("double release");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_partial_initialization_and_repeated_shutdown(self):
        controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        owners = ["m5ObservationDisplayController", "databaseAlertDisplayController", "alertController",
                  "chartController", "elliotPanel", "currencyStrengthController", "analysisController"]
        timer = (DIRECTORY / "Schedule/ZigZagElliotTimerManager.mqh").read_text(encoding="utf-8-sig")
        stop = method(timer, "stop").replace("fromRedraw", "this.chartRedrawSchedule")
        stop = stop.replace("this.batchingEnabled", "this.chartChangeBatchingEnabled")
        saved = (DIRECTORY / "Chart/ZigZagElliotSavedDisplays.mqh").read_text(encoding="utf-8-sig")
        factory = (DIRECTORY / "ZigZagElliotControllerFactory.mqh").read_text(encoding="utf-8-sig")
        body = method(controller, "destroy").replace("this.timerManager.stop(this.chartRedrawSchedule);", stop)
        lifecycle = (DIRECTORY / "Chart/ZigZagElliotChartLifecycle.mqh").read_text(encoding="utf-8-sig")
        shutdown = method(lifecycle, "releaseControllers")
        self.assertLess(shutdown.index("this.releaseChartCorrection(false);"),
                        shutdown.index("ZigZagElliotControllerFactory::releaseAlertAndChart("))
        body = body.replace("this.releaseControllers();", shutdown)
        apply = method(lifecycle, "applyDeleteEvents")
        for schedule, flag in (("DrawLabelCheckSchedule", "deleteEvents"), ("DrawObjectAuditSchedule", "markerEvents"),
                               ("DrawObjectCheckSchedule", "waveEvents"), ("JapanTimeAxisView", "axisEvents")):
            apply = apply.replace(schedule + "::setDeleteEvents(fromEnabled);", flag + "=fromEnabled;")
        subscribe = method(lifecycle, "subscribeDeleteEvents").replace("0, subscribed)", "0, ref subscribed)")
        body = body.replace("this.savedDisplays.release();", method(saved, "release").replace("this.releaseAlerts();", method(saved, "releaseAlerts")))
        for name in ("releaseAlertAndChart", "releaseStrengthAndAnalysis"):
            call = re.search(r"ZigZagElliotControllerFactory::" + name + r"\(([^)]+)\);", body)
            params = re.search(r"static void " + name + r"\(([^)]+)\)", factory)[1]
            release = method(factory, name)
            for param, arg in zip(re.findall(r"&(\w+)", params), call[1].split(","), strict=True):
                release = release.replace(param, arg.strip())
            body = body.replace(call[0], release)
        body = re.sub(r"delete this\.(\w+);", r"release(this.\1);", body.replace("NULL", "null"))
        body = body.replace("DrawChartActivity::", "DrawChartActivity.")
        methods = "void destroy() {" + body + "}\n"
        methods += "void applyDeleteEvents(bool fromEnabled) {" + apply + "}\n"
        methods += "void subscribeDeleteEvents() {" + subscribe + "}\n"
        methods += "void unsubscribeDeleteEvents() {" + method(lifecycle, "unsubscribeDeleteEvents") + "}\n"
        fields = "".join("string " + field + ";\n" for field in owners)
        setup = "".join(f'if((mask & {1 << i}) != 0){{this.{key}="{key}";expected.Add("{key}");}}\n'
                        for i, key in enumerate(owners))
        source = r'''
using System;
using System.Collections.Generic;
public class Fixture {
 class State {
  public void reset(int n=0){} public void clear(){} public void destroy(){} public int getIntervalSeconds(){return 30;}
 }
 ulong closeClickDeadline;
 bool deferFallback;
 long pendingDrawBar;
 static class DrawChartActivity {
  public static bool reserved;
  public static void cancelRegular(){reserved=false;}
 }
 State panelIdleReturn=new State(),liveJpyConversion=new State(),chartRedrawSchedule=new State();
 State rankDeltaBand=new State(),analysisSchedule=new State(),historyReadiness=new State();
 bool chartChangeBatchingEnabled;
 bool batchStatus,statusRestorePending;
 class Cleanup {public bool pending;public void reset(){pending=true;}}
 Cleanup savedObjectCleanup=new Cleanup();
 bool restoreDeleteEvents,deleteEvents,markerEvents,waveEvents,axisEvents;
 const int CHART_EVENT_OBJECT_DELETE=1;
 int restores,requests;
 bool timerMode,readOk,writeOk,alreadyEnabled;
 bool ChartGetInteger(long chart,int key,int window,ref long value){
  if(!timerMode || chart!=0 || key!=CHART_EVENT_OBJECT_DELETE || window!=0)throw new Exception("read subscription");
  value=alreadyEnabled?1:0;return readOk;
 }
 bool ChartSetInteger(long chart,int key,bool enabled){
  if(chart!=0 || key!=CHART_EVENT_OBJECT_DELETE)throw new Exception("delete event flag");
  if(enabled){requests++;return writeOk;}
  restores++;return true;
 }
 List<string> actual=new List<string>();
 void releaseChartCorrection(bool restore){if(restore)throw new Exception("repaint during shutdown");}
 void EventKillTimer(){actual.Add("timer");}
 void release(string name){actual.Add(name);}
 void cleanupOrphanedObjects(){actual.Add("cleanup");}
 void resetRuntimeState(int interval){analysisSchedule.reset(interval);}
''' + fields + methods + r'''
 public string Run(){
  for(int mode=0;mode<5;mode++){
   timerMode=mode!=0;readOk=mode!=1;writeOk=mode!=2;alreadyEnabled=mode==3;
   requests=restores=0;subscribeDeleteEvents();
   bool active=mode>=3;
   if(deleteEvents!=active || markerEvents!=active || waveEvents!=active || axisEvents!=active || requests!=(mode==2||mode==4?1:0))
    throw new Exception("subscription "+mode);
   unsubscribeDeleteEvents();unsubscribeDeleteEvents();
   if(deleteEvents || markerEvents || waveEvents || axisEvents || restores!=(mode==4?1:0))throw new Exception("restore "+mode);
  }
  for(int mask=0;mask<128;mask++){
   actual.Clear();
   var expected=new List<string>{"timer"};
''' + setup + r'''
   expected.AddRange(new[]{"cleanup","timer","cleanup"});
   chartChangeBatchingEnabled=true;savedObjectCleanup.pending=false;
   int owned=mask%2;deleteEvents=markerEvents=waveEvents=true;restoreDeleteEvents=owned==1;restores=0;
   batchStatus=statusRestorePending=true;closeClickDeadline=300;
   deferFallback=true;pendingDrawBar=1200;DrawChartActivity.reserved=true;
   destroy();
   if(DrawChartActivity.reserved)throw new Exception("pending regular after shutdown: "+mask);
   if(deferFallback || pendingDrawBar!=0)throw new Exception("pending fallback after shutdown: "+mask);
   if(closeClickDeadline!=0)throw new Exception("close guard survives shutdown: "+mask);
   if(batchStatus || statusRestorePending)throw new Exception("pending markers after shutdown: "+mask);
   if(chartChangeBatchingEnabled || !savedObjectCleanup.pending)throw new Exception("shutdown reset: "+mask);
   destroy();
   if(deleteEvents || markerEvents || waveEvents || restoreDeleteEvents || restores!=owned)throw new Exception("restore owned subscription only once");
   if(String.Join(",",actual)!=String.Join(",",expected))
    throw new Exception("shutdown order or duplicate release: "+mask);
  }
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_live_alert_cleanup_keeps_saved_markers_and_runs_around_strategy_release(self):
        display = (DIRECTORY / "Alert/Mtf3In3AlertDisplay.mqh").read_text(encoding="utf-8-sig")
        controller = (DIRECTORY / "Alert/Mtf3In3AlertController.mqh").read_text(encoding="utf-8-sig")
        destroy = method(controller, "destroy")
        release = destroy.index("delete this.expertAdvisorMtf3In3")
        self.assertLess(destroy.index("Mtf3In3AlertDisplay::clearEntryLines()"), release)
        self.assertLess(release, destroy.index("Mtf3In3AlertDisplay::clearSignals()"))
        self.assertNotIn("ObjectsDeleteAll(", destroy)
        self.assertIn("DrawZigZagElliotEntryLines::clear()", method(display, "clearEntryLines"))
        signals = re.sub(r"\s+", "", method(display, "clearSignals"))
        self.assertEqual(signals, "".join(
            f"ObjectsDeleteAll(0,Constant::PREFIX_FIXED+ElliotAlertObjectName::{suffix},0,-1);"
            for suffix in ("LIVE_ARROW", "LIVE_TEXT")
        ))

    def test_owned_objects_removed_without_expanding_prefix_or_subwindow(self):
        cleanup = (DIRECTORY / "Chart/ZigZagElliotObjectCleanup.mqh").read_text(encoding="utf-8-sig")
        body = method(cleanup, "clear").replace("::", ".")
        body = re.sub(r"string (\w+)\[\]", r"string[] \1", body)
        controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        source = r'''
using System;
using System.Collections.Generic;
public class Api {
 public static List<string> calls=new List<string>();
 public static Dictionary<string,int> objects=new Dictionary<string,int>();
 protected static int ArraySize(string[] values){return values.Length;}
 protected static void ObjectsDeleteAll(long chart,string prefix,int subwindow,int type){
  if(chart!=0 || subwindow!=0 || type!=-1)throw new Exception("deletion scope changed");
  calls.Add("prefix:"+prefix);
  foreach(string name in new List<string>(objects.Keys)){
   if(objects[name]==subwindow && name.StartsWith(prefix,StringComparison.Ordinal))objects.Remove(name);
  }
 }
 protected static void ObjectDelete(long chart,string name){
  if(chart!=0)throw new Exception("wrong chart");calls.Add("name:"+name);objects.Remove(name);
 }
}
public class Constant {public const string PREFIX="owned-",PREFIX_FIXED="fixed-";}
public class DrawZigZagLineCache {public static string getPrefix(){return "zigzag-";}}
public class DrawWaveObjectCache {public static string getPrefix(){return "wave-";}}
public class DrawZigZagElliotEntryLines {public static void clear(){Api.calls.Add("entry:clear");}}
public class DrawChartRedrawBatch {public static void request(){Api.calls.Add("redraw");}}
public class ZigZagElliotObjectCleanup : Api {
 const int cleanupAllDisplays=3;
 static bool clearOrphans(bool active,int target,string alert,string panel,string observation){
  if(active || target!=cleanupAllDisplays || alert!="" || panel!="" || observation!="")throw new Exception("shutdown scope");
  calls.Add("all:false");return true;
 }
 public static void clear(){
''' + body + r'''
 }
}
public class Fixture : Api {
 void cleanupOrphanedObjects(){
''' + method(controller, "cleanupOrphanedObjects").replace("::", ".") + r'''
 }
 public string Run(){
  string[] expected={"all:false","entry:clear","prefix:owned-","prefix:zigzag-","prefix:wave-",
   "prefix:fixed-ZigZagElliotRound","prefix:fixed-ZigZagElliotInfo","prefix:fixed-ArrowMTF_3in3",
   "prefix:fixed-CurrencyStrengthPairRank","prefix:fixed-Ema200Label","prefix:fixed-JapanTimeAxis",
   "prefix:fixed-ZigZagElliotProcessingTime","prefix:fixed-TextMTF_3in3",
   "name:fixed-ElliotInfoButton","name:fixed-ElliotInfoModeButton","name:fixed-ElliotVerticalFitButton","name:fixed-ElliotWaveRedrawButton",
   "name:fixed-ElliotInfoWidthButton","redraw"};
  foreach(string entry in expected){
   if(entry.StartsWith("prefix:"))objects[entry.Substring(7)+"sample"]=0;
   if(entry.StartsWith("name:"))objects[entry.Substring(5)]=0;
  }
  objects["user-line"]=0;objects["fixed-OtherIndicator"]=0;
  objects["fixed-ElliotInfoButton-extra"]=0;objects["owned-subwindow"]=1;
  cleanupOrphanedObjects();
  if(string.Join("|",calls)!=string.Join("|",expected))throw new Exception("cleanup sequence or names changed");
  if(objects.Count!=4 || !objects.ContainsKey("user-line") || !objects.ContainsKey("fixed-OtherIndicator")
   || !objects.ContainsKey("fixed-ElliotInfoButton-extra") || !objects.ContainsKey("owned-subwindow"))throw new Exception("unrelated object deleted");
  calls.Clear();cleanupOrphanedObjects();
  if(objects.Count!=4 || string.Join("|",calls)!=string.Join("|",expected))throw new Exception("repeated shutdown");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source + alert_names_fixture(), "(New-Object Fixture).Run()"))

    def test_orphan_panels_keep_live_instances_and_retry_api_failures(self):
        cleanup = (DIRECTORY / "Chart/ZigZagElliotObjectCleanup.mqh").read_text(encoding="utf-8-sig")
        names = (ROOT / "Include/Mstng/Draw/Panel/ElliotPanelObjectName.mqh").read_text(encoding="utf-8-sig")
        observations = (ROOT / "Include/Mstng/Draw/Observation/M5ObservationObjectName.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('M5ObservationObjectName::PREFIX = "ZzeM5Obs-";', observations)
        legacy = (ROOT / "Include/Mstng/Draw/Observation/M5ObservationLegacyObjectName.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('M5ObservationLegacyObjectName::MARKER_PREFIX = "Marker-";', legacy)
        def adapted(name, cleanup=cleanup):
            cleanup = cleanup.replace("ZigZagElliotCleanupTarget resolveTarget(", "int resolveTarget(")
            body = method(cleanup, name).replace("::", ".")
            return body.replace("ENUM_OBJECT", "int").replace("ushort character", "char character")
        source = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int OBJ_LABEL=1,OBJ_RECTANGLE_LABEL=2,OBJ_BUTTON=3,OBJPROP_TYPE=4,OBJ_VLINE=6,OBJ_EDIT=7;
 public static Dictionary<string,int> objects=new Dictionary<string,int>();
 public static List<string> indicators=new List<string>();
 public static int error,window,redraw,instanceReads,listReads,nameReads;
 public static string failure="";
 public static void ResetLastError(){error=0;}
 public static int GetLastError(){return error;}
 public static int ChartWindowFind(){return window;}
 public static int ChartIndicatorsTotal(long chart,int sub){instanceReads++;if(failure=="indicators")error=1;return indicators.Count;}
 public static string ChartIndicatorName(long chart,int sub,int index){if(failure=="indicatorName")error=1;return indicators[index];}
 public static int ObjectsTotal(long chart,int sub,int type){listReads++;if(sub!=0)throw new Exception("scope");if(failure=="objects")error=1;return objects.Count;}
 public static string ObjectName(long chart,int index,int sub,int type){nameReads++;if(failure=="objectName")error=1;return new List<string>(objects.Keys)[index];}
 public static int ObjectGetInteger(long chart,string name,int property){if(failure=="type")error=1;return objects[name];}
 public static bool ObjectDelete(long chart,string name){if(failure=="delete" || failure==name)return false;if(failure!="queued")objects.Remove(name);return true;}
 public static int ObjectFind(long chart,string name){return objects.ContainsKey(name)?0:-1;}
 public static int StringFind(string text,string needle,int start=0){return text.IndexOf(needle,start,StringComparison.Ordinal);}
 public static int StringLen(string text){return text.Length;}
 public static char StringGetCharacter(string text,int index){return text[index];}
 public static void Check(bool value,string message){if(!value)throw new Exception(message);}
}
public class DrawChartRedrawBatch:Api {public static void request(){redraw++;}}
public class ElliotPanelObjectName:Api {
 static string ownerPrefix(){''' + adapted("ownerPrefix", names) + r'''}
 static string IntegerToString(long value){return value.ToString();}
 public static string createPrefix(long fromInstanceId){''' + adapted("createPrefix", names) + r'''}
 public static bool isPanelObjectName(string fromName){''' + adapted("isPanelObjectName", names) + r'''}
}
public class M5ObservationLegacyObjectName:Api {
 const string MARKER_PREFIX="Marker-";
 static bool indexed(string fromKey,string fromPrefix){''' + adapted("indexed", legacy) + r'''}
 public static bool matches(string fromKey,int fromType){''' + adapted("matches", legacy) + r'''}
}
public class M5ObservationObjectName:Api {
 public const string PREFIX="ZzeM5Obs-";
 static string StringSubstr(string value,int start){return value.Substring(start);}
 static bool digits(string fromText,int fromStart,int fromEnd){''' + adapted("digits", observations) + r'''}
 public static bool isGenerationPrefix(string fromPrefix){''' + adapted("isGenerationPrefix", observations) + r'''}
 public static bool matches(string fromName,int fromType){''' + adapted("matches", observations) + r'''}
}
public class ZigZagElliotObjectCleanup:Api {
 const int cleanupDatabaseAlert=0,cleanupElliotPanel=1,cleanupM5Observation=2,cleanupAllDisplays=3,cleanupNotOwned=4;
 class ZigZagElliotCleanupScope {
  public int target;public string alertPrefix,panelPrefix,observationPrefix;public bool waitForPanel;
 }
 static bool pending;
 static void collect(string fromAlertPrefix,string fromPanelPrefix,string fromObservationPrefix){
 ''' + adapted("collect").replace("this.pending", "pending") + r'''
 }
 static int resolveTarget(string fromName,ZigZagElliotCleanupScope fromScope){''' + adapted("resolveTarget") + r'''}
 const int OBJ_TREND=5;
 static string StringSubstr(string value,int start){return value.Substring(start);}
 static int countInstances(){''' + adapted("countInstances") + r'''}
 static bool matchesOrphanName(string fromName,string fromKeepPrefix,int fromTarget){''' + adapted("matchesOrphanName") + r'''}
 static bool matchesOrphanType(string fromName,int fromType,int fromTarget){''' + adapted("matchesOrphanType") + r'''}
 static bool removeOrphanAt(int fromIndex,ZigZagElliotCleanupScope fromScope,ref bool fromChanged){
 ''' + adapted("removeOrphanAt").replace("ZigZagElliotCleanupTarget target", "int target") + r'''
 }
 static bool removeOrphans(ZigZagElliotCleanupScope fromScope){
 ''' + adapted("removeOrphans").replace("fromScope, changed)", "fromScope, ref changed)") + r'''
 }
 static bool clearOrphans(bool fromActiveInstance,int fromTarget,string fromAlertPrefix,string fromPanelPrefix,string fromObservationPrefix){
 ''' + adapted("clearOrphans").replace("ZigZagElliotCleanupScope scope;", "var scope=new ZigZagElliotCleanupScope();") + r'''
 }
 static bool isDatabaseAlertObject(string fromName,int fromType){
''' + adapted("isDatabaseAlertObject") + r'''
 }
 static bool clearOrphanedAlerts(bool fromActiveInstance,string fromKeepPrefix=""){
''' + adapted("clearOrphanedAlerts") + r'''
 }
 public static bool clearOrphanedPanels(bool fromActiveInstance,string fromKeepPrefix="") {
''' + adapted("clearOrphanedPanels") + r'''
 }
 public static string Run(){
  Check(ElliotPanelObjectName.createPrefix(11)=="ZzePanel-11-","panel prefix");
  objects[ElliotPanelObjectName.createPrefix(11)+"Background"]=OBJ_RECTANGLE_LABEL;
  objects["ZzePanel-11-L0-HeaderWave"]=OBJ_LABEL;
  objects["ZzePanel-11-L1-Previous"]=OBJ_BUTTON;
  objects["ZzePanel-22-L0-Background"]=OBJ_RECTANGLE_LABEL;
  objects["ZzePanel-22-L1-Next"]=OBJ_BUTTON;
  objects["ZzePanel-manual-Title"]=OBJ_LABEL;
  objects["ZzePanel-33-"]=OBJ_LABEL;
  objects["ZzePanel-44-Line"]=99;
  objects["OtherPanel-Background"]=OBJ_RECTANGLE_LABEL;
  Check(!clearOrphanedPanels(true,"ZzePanel-22-") && objects.Count==9,"unregistered active instance");
  indicators.Add("ZigZagElliot");indicators.Add("ZigZagElliot(2)");
  Check(clearOrphanedPanels(true,"ZzePanel-22-") && objects.Count==9,"other live instance protected");
  indicators.RemoveAt(1);
  Check(clearOrphanedPanels(false) && objects.Count==9,"deinit list may still contain self or another instance");
  Check(!clearOrphanedPanels(true) && objects.Count==9,"empty owner must not remove active panel");
  window=1;Check(!clearOrphanedPanels(true,"ZzePanel-22-") && objects.Count==9,"subwindow guard");window=0;
  foreach(string fault in new[]{"indicators","indicatorName","objects","objectName","type","delete","queued"}){
   failure=fault;Check(!clearOrphanedPanels(true,"ZzePanel-22-") && objects.Count==9,"retry "+fault);
  }
  failure="";
  Check(clearOrphanedPanels(true,"ZzePanel-22-") && objects.Count==6,"all orphan generations removed");
  Check(objects.ContainsKey("ZzePanel-22-L0-Background") && objects.ContainsKey("ZzePanel-22-L1-Next"),"both live generations kept");
  indicators.Clear();
  Check(clearOrphanedPanels(false) && objects.Count==4,"last instance cleanup");
  Check(objects.ContainsKey("ZzePanel-manual-Title") && objects.ContainsKey("ZzePanel-33-") && objects.ContainsKey("ZzePanel-44-Line") && objects.ContainsKey("OtherPanel-Background"),"unrelated names and types kept");
  Check(clearOrphanedPanels(false) && objects.Count==4 && redraw==2,"idempotent cleanup");
  objects["ZzeDbAlert-11-Marker-1"]=OBJ_LABEL;
  objects["ZzeDbAlert-11-MarkerLink-2"]=OBJ_TREND;
  objects["ZzeDbAlert-11-EntryLine-3"]=OBJ_VLINE;
  objects["ZzeDbAlert-11-Selection"]=OBJ_VLINE;
  objects["ZzeDbAlert-11-SelectionTime"]=OBJ_EDIT;
  objects["ZzeDbAlert-11-SelectionTimeSvr"]=OBJ_EDIT;
  objects["ZzeDbAlert-22-Marker-1"]=OBJ_LABEL;
  objects["ZzeDbAlert-11-EntryLine-4"]=OBJ_LABEL;
  objects["ZzeDbAlert-user-Marker-1"]=OBJ_LABEL;
  objects["ZzePanel-11-Header"]=OBJ_LABEL;
  indicators.Add("ZigZagElliot");indicators.Add("ZigZagElliot(2)");
  Check(clearOrphanedAlerts(true) && objects.Count==14,"other alert instance protected");
  indicators.RemoveAt(1);
  Check(clearOrphanedAlerts(true,"ZzeDbAlert-22-") && objects.Count==8 && redraw==3,"old alert and selection objects removed");
  Check(objects.ContainsKey("ZzeDbAlert-22-Marker-1") && objects.ContainsKey("ZzeDbAlert-11-EntryLine-4")
   && objects.ContainsKey("ZzeDbAlert-user-Marker-1") && objects.ContainsKey("ZzePanel-11-Header"),"owner, wrong type, manual name and panel protected");
  Check(clearOrphanedAlerts(true) && objects.Count==7 && redraw==4,"disabled DB display allows empty prefix");
  objects["ZzeDbAlert-11-Marker-5"]=OBJ_LABEL;
  objects["ZzeDbAlert-11-Marker-6"]=OBJ_LABEL;
  failure="ZzeDbAlert-11-Marker-6";
  Check(!clearOrphanedAlerts(true) && objects.Count==8 && objects.ContainsKey(failure) && redraw==5,"partial cleanup still redraws once");
  failure="";
  Check(clearOrphanedAlerts(true) && objects.Count==7 && redraw==6,"retry removes only the remaining marker");

  objects.Clear();
  string old="ZzeM5Obs-1815-",active="ZzeM5Obs-18150-";
  Check(M5ObservationObjectName.isGenerationPrefix(active),"dedicated generation prefix");
  foreach(string other in new[]{"","Other-1815-","ZzeM5Obs-","ZzeM5Obs--","ZzeM5Obs-1815","ZzeM5Obs-18B5-",old+"Marker-"})
   Check(!M5ObservationObjectName.isGenerationPrefix(other),"reject foreign or incomplete prefix: "+other);
  Check(M5ObservationObjectName.matches(old+"Marker-0001",OBJ_LABEL),"legacy marker cleanup accepts digit suffix");
  objects[old+"Status"]=OBJ_LABEL;
  for(int i=0;i<294;i++)objects[old+"Marker-"+(1796945400+300*i)]=OBJ_LABEL;
  indicators.Add("ZigZagElliot(2)");
  Check(clearOrphans(true,cleanupAllDisplays,"","ZzePanel-22-",active) && objects.Count==295,"other observer protected");
  indicators.RemoveAt(1);
  objects[active+"Marker-1796945400"]=OBJ_LABEL;
  objects[active+"Status"]=OBJ_LABEL;
  Check(M5ObservationObjectName.matches(old+"Selection",OBJ_VLINE)
   && !M5ObservationObjectName.matches(old+"Selection",OBJ_LABEL)
   && !M5ObservationObjectName.matches(old+"SelectionNote",OBJ_VLINE),"only owned selection line");
  Check(M5ObservationObjectName.matches(old+"SelectionTime",OBJ_EDIT)
   && M5ObservationObjectName.matches(old+"SelectionTimeSvr",OBJ_EDIT)
   && !M5ObservationObjectName.matches(old+"SelectionTimeSvr",OBJ_LABEL)
   && !M5ObservationObjectName.matches(old+"SelectionTime",OBJ_LABEL)
   && !M5ObservationObjectName.matches(old+"SelectionTimeNote",OBJ_EDIT),"only owned selection time");
  objects[old+"SelectionTime"]=OBJ_EDIT;
  objects[old+"SelectionTimeSvr"]=OBJ_EDIT;
  objects[old+"Selection"]=OBJ_VLINE;
  objects[old+"HoverBackground"]=OBJ_RECTANGLE_LABEL;
  objects[old+"HoverStrengthLongMediumCell3"]=OBJ_LABEL;
  objects[old+"HoverFrame0"]=OBJ_LABEL;
  objects[old+"Marker-777"]=OBJ_TREND;
  objects[old+"Marker-1-extra"]=OBJ_LABEL;
  objects["ZzeM5Obs-bad-Status"]=OBJ_LABEL;
  objects[old+"HoverMyNote"]=OBJ_LABEL;
  objects[old+"Marker-"]=OBJ_LABEL;
  failure=old+"Status";
  Check(!clearOrphans(true,cleanupAllDisplays,"","ZzePanel-22-",active) && objects.Count==8 && redraw==7,"partial observation cleanup");
  failure="";
  Check(clearOrphans(true,cleanupAllDisplays,"","ZzePanel-22-",active) && objects.Count==7 && redraw==8,"observation retry");
  Check(objects.ContainsKey(active+"Status") && objects.ContainsKey(active+"Marker-1796945400")
   && objects.ContainsKey(old+"Marker-777") && objects.ContainsKey(old+"Marker-1-extra")
   && objects.ContainsKey("ZzeM5Obs-bad-Status") && objects.ContainsKey(old+"HoverMyNote")
   && objects.ContainsKey(old+"Marker-"),"current owner, wrong type and manual names");
  Check(clearOrphans(false,cleanupAllDisplays,"","","") && objects.Count==7,"live instance during deinit");
  Check(clearOrphans(true,cleanupAllDisplays,"","ZzePanel-22-","") && objects.Count==5,"display disabled");
  indicators.Clear();
  objects[old+"Status"]=OBJ_LABEL;
  Check(clearOrphans(false,cleanupAllDisplays,"","","") && objects.Count==5 && redraw==10,"last instance");
  Check(clearOrphans(false,cleanupAllDisplays,"","","") && redraw==10,"repeated cleanup");

  objects.Clear();
  string panel="ZzePanel-22-",alert="ZzeDbAlert-22-";
  string oldPanel="ZzePanel-11-Background",oldAlert="ZzeDbAlert-11-Marker-1";
  objects[oldPanel]=OBJ_RECTANGLE_LABEL;objects[oldAlert]=OBJ_LABEL;objects[old+"Status"]=OBJ_LABEL;
  objects[panel+"Title"]=OBJ_LABEL;objects[alert+"Marker-1"]=OBJ_LABEL;objects[active+"Status"]=OBJ_LABEL;
  objects["ZzeDbAlert-11-Marker-2"]=OBJ_TREND;objects["ZzeM5Obs-bad-Status"]=OBJ_LABEL;
  objects["user-line"]=OBJ_TREND;
  indicators.Add("ZigZagElliot");indicators.Add("ZigZagElliot(2)");
  instanceReads=listReads=nameReads=redraw=0;pending=true;
  collect(alert,panel,active);
  Check(!pending && instanceReads==1 && listReads==0 && objects.Count==9,"two instances skip combined scan");
  indicators.RemoveAt(1);instanceReads=0;pending=true;
  collect(alert,panel,active);
  Check(!pending && instanceReads==1 && listReads==1 && nameReads==9 && redraw==1,"one combined scan and redraw");
  Check(objects.Count==6 && !objects.ContainsKey(oldAlert) && !objects.ContainsKey(oldPanel)
   && !objects.ContainsKey(old+"Status"),"only matching old generations removed");
  collect(alert,panel,active);Check(listReads==1,"no repeated work");
  objects[oldPanel]=OBJ_LABEL;objects[oldAlert]=OBJ_LABEL;objects[old+"Status"]=OBJ_LABEL;
  pending=true;collect(alert,"",active);
  Check(pending && objects.Count==7 && objects.ContainsKey(oldPanel) && objects.ContainsKey(panel+"Title"),
   "missing panel owner does not block other targets");
  failure=oldPanel;collect(alert,panel,active);
  Check(pending && objects.Count==7,"failed deletion requires retry");
  failure="";collect(alert,panel,active);
  Check(!pending && objects.Count==6 && !objects.ContainsKey(oldPanel),"retry protects current owners");
  Check(clearOrphans(false,cleanupAllDisplays,"","","") && objects.Count==6,"shutdown with other owner");
  indicators.Clear();listReads=nameReads=0;
  Check(clearOrphans(false,cleanupAllDisplays,"","","") && objects.Count==3 && listReads==1 && nameReads==6,
   "last shutdown leaves manual names and wrong types");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source + alert_names_fixture(), "[ZigZagElliotObjectCleanup]::Run()"))


if __name__ == "__main__":
    unittest.main()
