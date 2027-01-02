"""Exercise idle deadlines and production controller guards with the shared panel."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp
from Common.test_elliot_panel import ElliotPanelViewTests, PANEL_SETUP, syntax, run_panel_csharp, saved_display_fixture

DIRECTORY = ROOT / "Include/Mstng/Indicator/ZigZagElliot"


def idle_fixture():
    source = (DIRECTORY / "Panel/ElliotPanelIdleReturn.mqh").read_text(encoding="utf-8-sig")
    result = "public class ElliotPanelIdleReturn { bool active; ulong lastInteractionTick;"
    for name, signature in (
        ("reset", "void reset()"),
        ("recordInteraction", "void recordInteraction(ulong fromNowTick)"),
        ("isDue", "bool isDue(ulong fromNowTick,int fromSeconds)"),
    ):
        result += "public " + signature + "{" + method(source, name) + "}"
    return result + "}"


def auto_return_fixture():
    source = (DIRECTORY / "Panel/ZigZagElliotPanelAutoReturn.mqh").read_text(encoding="utf-8-sig")
    result = "public class ZigZagElliotPanelAutoReturn { ElliotPanelIdleReturn idle=new ElliotPanelIdleReturn();"
    for name, signature in (
        ("reset", "void reset()"),
        ("prepare", "bool prepare(DrawElliotPanel fromPanel)"),
        ("recordInteraction", "void recordInteraction(DrawElliotPanel fromPanel)"),
        ("restoreIfDue", "void restoreIfDue(DrawElliotPanel fromPanel,int fromSeconds,object fromObservations,object fromChart)"),
    ):
        body = syntax(method(source, name)).replace("GetTickCount64()", "Controller.now")
        body = body.replace("ZigZagElliotDrawBatch drawBatch(fromPanel);", "var drawBatch=new ZigZagElliotDrawBatch(fromPanel);")
        result += "public " + signature + "{" + body + "}"
    return result + "}"


class PanelIdleReturnTests(unittest.TestCase):
    def test_deadline_extension_disable_reset_and_clock_rollback(self):
        source = "using System;" + idle_fixture() + r'''
public class Fixture {
 static void Check(bool value,string message){if(!value)throw new Exception(message);}
 public static string Run(){
  var state=new ElliotPanelIdleReturn();
  Check(!state.isDue(99999,30),"no selection means no deadline");
  state.recordInteraction(2500);
  Check(!state.isDue(62499,60) && state.isDue(62500,60),"default 60-second boundary");
  state.recordInteraction(1000);
  Check(!state.isDue(30999,30) && state.isDue(31000,30),"exact deadline");
  Check(state.isDue(32000,30),"readiness wait does not consume deadline");
  state.recordInteraction(32000);
  Check(!state.isDue(61000,30) && state.isDue(62000,30),"click extends deadline");
  Check(!state.isDue(999999,0),"zero disables");
  state.reset();Check(!state.isDue(999999,30),"reset cancels");
  state.recordInteraction(5000);
  Check(!state.isDue(100,30) && !state.isDue(30099,30) && state.isDue(30100,30),"clock rollback rebases");
  state.recordInteraction(0);
  Check(!state.isDue(2147483646999UL,int.MaxValue) && state.isDue(2147483647000UL,int.MaxValue),"large setting does not overflow");
  return "OK";
 }
}'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_current_readiness_closed_panel_and_manual_return_path(self):
        controller = (DIRECTORY / "ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        source = ElliotPanelViewTests().panel_source() + idle_fixture() + auto_return_fixture() + r'''
public class Config {public int savedPanelAutoReturnSeconds=30;}
public class ZigZagElliotDrawBatch {public ZigZagElliotDrawBatch(DrawElliotPanel panel){}}
public class ZigZagElliotPanelInteraction {
 public static int calls;
 public static void returnToLive(DrawElliotPanel panel,object obs,object chart){calls++;panel.showLive();}
}
public class Controller {
 public static ulong now;
 public Config config=new Config();
 public DrawElliotPanel elliotPanel;
 public Controller databaseAlertDisplayController;
 public object m5ObservationDisplayController,chartController;
 bool hasAlerts(){return databaseAlertDisplayController!=null;}
 public void syncSelection(){}
 void syncComparisonWaves(){} // No chart attached in the panel fixture.
 Controller savedDisplays {get{return this;}}
 ZigZagElliotPanelAutoReturn panelIdleReturn=new ZigZagElliotPanelAutoReturn();
'''
        source += saved_display_fixture("void restoreLiveIfDue(ZigZagElliotPanelAutoReturn fromIdle,DrawElliotPanel fromPanel,int fromSeconds,object fromChart)")
        for name in ("recordSavedPanelInteraction", "restoreLivePanelIfDue"):
            body = syntax(method(controller, name))
            source += "public void " + name + "(){" + body + "}"
        source += "}" + PANEL_SETUP + r'''
 public static string Run(){
  Width=1920;Height=1080;
  DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
  var controller=new Controller {elliotPanel=panel};
  var saved=Data("USDJPY",true);saved.allowLive=true;
  panel.showSaved(saved);Controller.now=1000;controller.recordSavedPanelInteraction();
  Controller.now=31000;controller.restoreLivePanelIfDue();
  Check(panel.isSavedMode() && ZigZagElliotPanelInteraction.calls==0,"unprepared live data retains saved view");
  panel.updateLive(Data("USDJPY"));controller.restoreLivePanelIfDue();
  Check(!panel.isSavedMode() && ZigZagElliotPanelInteraction.calls==1,"ready live data uses current button path immediately");
  panel.showSaved(saved);Controller.now=40000;controller.recordSavedPanelInteraction();
  Controller.now=60000;panel.onObjectClick(panel.getObjectPrefix()+"Expand");controller.recordSavedPanelInteraction();
  Controller.now=70000;controller.restoreLivePanelIfDue();Check(panel.isSavedMode(),"panel interaction extends wait");
  Controller.now=90000;controller.restoreLivePanelIfDue();Check(!panel.isSavedMode(),"extended deadline returns");
  panel.showSaved(saved);controller.recordSavedPanelInteraction();
  panel.onObjectClick(panel.getObjectPrefix()+"Close");controller.recordSavedPanelInteraction();
  Controller.now=130000;controller.restoreLivePanelIfDue();Check(!panel.isVisible(),"closed panel stays closed");
  panel.showSaved(saved);controller.restoreLivePanelIfDue();Check(panel.isSavedMode(),"close clears previous timeout");
  controller.recordSavedPanelInteraction();panel.showLive();controller.restoreLivePanelIfDue();
  Controller.now+=60000;panel.showSaved(saved);controller.restoreLivePanelIfDue();
  Check(panel.isSavedMode(),"manual return clears previous timeout");
  controller.config.savedPanelAutoReturnSeconds=0;controller.recordSavedPanelInteraction();
  Controller.now=999999;controller.restoreLivePanelIfDue();Check(panel.isSavedMode(),"disabled setting retains saved view");
  saved.allowLive=false;panel.showSaved(saved);controller.config.savedPanelAutoReturnSeconds=30;controller.recordSavedPanelInteraction();
  Controller.now+=30000;controller.restoreLivePanelIfDue();Check(panel.isSavedMode(),"panels without live navigation never return");
  controller.elliotPanel=null;controller.restoreLivePanelIfDue();controller.recordSavedPanelInteraction();
  saved.allowLive=true;controller.elliotPanel=panel;panel.showSaved(saved);controller.restoreLivePanelIfDue();
  Check(panel.isSavedMode(),"missing panel cancels previous deadline");

  panel.showLive();controller.config.savedPanelAutoReturnSeconds=60;panel.setSavedAutoReturnSeconds(60);
  var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",timeFrame=5,barTime=60};
  pair.original=Data("USDJPY");pair.original.headerTime="original";
  pair.corrected=Data("USDJPY");pair.corrected.headerTime="corrected";
  var latest=Data("USDJPY");latest.headerTime="latest";
  panel.updateLiveComparison(pair);panel.updateLive(latest);
  panel.onObjectClick("Panel-ComparisonOriginal");controller.recordSavedPanelInteraction();
  Controller.now+=59999;latest.headerTime="new latest";panel.updateLive(latest);controller.restoreLivePanelIfDue();
  Check(panel.isLiveMode() && Text("Panel-Time")=="original","refresh does not replace original before deadline");
  Check(Text("Panel-Hint").Contains("60秒無操作で最新へ戻ります"),"comparison explains automatic return");
  Controller.now++;controller.restoreLivePanelIfDue();
  Check(Text("Panel-Time")=="corrected" && !panel.isAutoReturnTarget(),"original returns to automatic correction at 60 seconds");
  Check(!Text("Panel-Hint").Contains("秒無操作"),"latest has no return hint");

  panel.onObjectClick("Panel-ComparisonOriginal");controller.recordSavedPanelInteraction();
  Controller.now+=30000;panel.onObjectClick("Panel-ComparisonCorrected");controller.recordSavedPanelInteraction();
  Controller.now+=30000;controller.restoreLivePanelIfDue();
  Check(Text("Panel-Time")=="corrected" && panel.isAutoReturnTarget(),"switching to corrected restarts deadline");
  Controller.now+=30000;controller.restoreLivePanelIfDue();
  Check(Text("Panel-Time")=="corrected" && !panel.isAutoReturnTarget(),"corrected returns to automatic mode at extended deadline");
  int returns=ZigZagElliotPanelInteraction.calls;
  panel.onObjectClick("Panel-ComparisonOriginal");controller.recordSavedPanelInteraction();
  panel.onObjectClick("Panel-ComparisonLatest");controller.recordSavedPanelInteraction();
  Controller.now+=60000;controller.restoreLivePanelIfDue();
  Check(ZigZagElliotPanelInteraction.calls==returns,"manual latest cancels automatic return");
  controller.config.savedPanelAutoReturnSeconds=0;panel.setSavedAutoReturnSeconds(0);
  panel.onObjectClick("Panel-ComparisonCorrected");controller.recordSavedPanelInteraction();
  Controller.now+=60000;controller.restoreLivePanelIfDue();
  Check(Text("Panel-Time")=="corrected","zero disables comparison return");
  Check(!Text("Panel-Hint").Contains("秒無操作"),"disabled return has no hint");
  return "PASS";
 }
}'''
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
