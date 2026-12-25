"""Compare production bounded hover search with the previous full scan."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_elliot_panel import API, syntax
from Common.test_m5_observation_history_reader import DRAWER, observation_drawer_source, extracted_methods, run_csharp, registry_fixture, strength_fixture, marker_hit_fixture, cached_label_fixture


class MarkerHoverTests(unittest.TestCase):
    def test_hover_reuses_objects_and_sweeps_obsolete_content(self):
        methods = syntax(extracted_methods(DRAWER.with_name("DrawM5ObservationHover.mqh").read_text(encoding="utf-8-sig"), (
            "draw", "drawHeader", "drawWaveRows", "drawFooter", "clear", "containsPoint", "isDrawingSucceeded", "drawBackground", "drawLabel", "drawCachedLabel",
            "drawStrengthTable", "drawStrengthRow",
            "strengthRankText", "strengthGapText", "strengthDeltaText", "strengthValueColor")))
        layout = DRAWER.with_name("M5ObservationHoverLayout.mqh").read_text(encoding="utf-8-sig")
        layout = "public class M5ObservationHoverLayout : MqlApi {" + syntax(layout.split("public:")[1].split("};")[0]) + "}\n"
        layout = re.sub(r"^    (?=(?:int|bool) )", "    public ", layout, flags=re.M)
        methods = methods.replace("M5ObservationHoverLayout layout;", "var layout=new M5ObservationHoverLayout();")
        methods = methods.replace("M5ObservationWaveFormatter.", "")
        methods = methods.replace("ElliotTableFormatter.shorten(", "shorten(")
        methods += extracted_methods((DRAWER.parents[1] / "Panel/Table/ElliotTableValueFormatter.mqh").read_text(encoding="utf-8-sig"), ("shorten",))
        methods = re.sub(r"ENUM_(?:OBJECT|ANCHOR_POINT)\b", "int", methods)
        source = "using System;using System.Linq;using System.Collections.Generic;using System.Globalization;\n"+API+layout+registry_fixture()+cached_label_fixture()+strength_fixture()+r'''
public class M5ObservationHistoryRecord {
 public long barTime=3600,id=1,jstTime,captureTime=3700;
 public int[] frames={0,1,2,3,4,5,6};
 public M5ObservationHistoryStrength strength=new M5ObservationHistoryStrength();
}
public class ElliotPanelSavedAdapter {
 public static string sourceText(M5ObservationHistoryRecord row){return row.id.ToString();}
 public static string timeText(long time){return time.ToString();}
 public static string frameName(int frame){return frame.ToString();}
 public static string strengthTitle(M5ObservationHistoryStrength value){return "Strength";}
 public static string strengthStatusText(M5ObservationHistoryStrength value){return value.status;}
}
public class Fixture : MqlApi {
 long chartId=0;
 string prefix="Saved-";
 DrawChartObjectRegistry hoverObjects=new DrawChartObjectRegistry(true);
 int chartWidth=1400,chartHeight=800,hoverLeft,hoverTop,hoverWidth,hoverHeight,period=PERIOD_M5;
 bool drawingSucceeded=true;
 int ChartPeriod(long chart){return period;}
 static int waveColor(int frame){return frame;}
 static string waveText(int frame,int limit){return frame.ToString();}
 static string fitText(string value,int width,int size){return value;}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 bool Render(M5ObservationHistoryRecord row,int x=20,int y=20){return draw(row,x,y,chartWidth,chartHeight);}
 public string Run(){
  Objects.Clear();var row=new M5ObservationHistoryRecord();row.strength.status="";
  row.strength.longMedium.valid=true;row.strength.longMedium.baseRank=2;
  Check(Render(row),"initial hover");
  Check(containsPoint(hoverLeft,hoverTop) && !containsPoint(hoverLeft+hoverWidth,hoverTop),"hover rectangle bounds");
  var background=Objects["Saved-HoverBackground"];var frame=Objects["Saved-HoverFrame0"];
  Check(Objects.ContainsKey("Saved-HoverStrengthHeader0"),"full strength table");
  ResetCounts();Check(Render(row),"unchanged hover");
  Check(CreateCalls==0 && DeleteCalls==0 && BulkDeleteCalls==0 && SetIntegerCalls==0 && SetStringCalls==0,"unchanged hover sends no writes");
  row.frames[0]=33;ResetCounts();Check(Render(row),"wave changes");
  Check(CreateCalls==0 && DeleteCalls==0 && SetIntegerCalls==1 && SetStringCalls==1,"only wave text and color change");
  Check(ReferenceEquals(frame,Objects["Saved-HoverFrame0"]),"wave object reused");
  row.strength.longMedium.baseRank=4;ResetCounts();Check(Render(row),"strength changes");
  Check(SetStringCalls==1 && SetIntegerCalls==0 && CreateCalls==0,"only changed strength cell written");
  int count=Objects.Count;ResetCounts();Check(Render(row,30,20),"move hover");
  Check(SetIntegerCalls==count && SetStringCalls==0 && CreateCalls==0 && DeleteCalls==0,"only x coordinates updated");
  row.barTime=3900;row.captureTime=4000;ResetCounts();Check(Render(row,30,20),"switch record");
  Check(SetStringCalls==2 && CreateCalls==0 && DeleteCalls==0,"new record reuses layout");
  period=PERIOD_H1;Check(Render(row),"H1 view");
  Check(!Objects.ContainsKey("Saved-HoverFrame5") && !Objects.ContainsKey("Saved-HoverFrame6"),"extra M5 rows removed");
  period=PERIOD_M5;Check(Render(row) && Objects.ContainsKey("Saved-HoverFrame6"),"M5 rows restored");
  row.strength.status="failed";Check(Render(row),"strength failure status");
  Check(Objects.ContainsKey("Saved-HoverStrengthStatus") && !Objects.ContainsKey("Saved-HoverStrengthHeader0") && !Objects.ContainsKey("Saved-HoverStrengthLongMediumCell0"),"old strength cells removed");
  row.strength.status="";Check(Render(row) && !Objects.ContainsKey("Saved-HoverStrengthStatus"),"strength recovers");
  chartWidth=320;Check(Render(row),"narrow hover");
  Check(Objects.ContainsKey("Saved-HoverStrengthSmall") && !Objects.ContainsKey("Saved-HoverStrengthHeader0"),"narrow message replaces table");
  chartWidth=1400;chartHeight=250;Check(Render(row),"short hover");
  Check(!Objects.Keys.Any(name=>name.StartsWith("Saved-HoverStrength")),"short hover removes strength section");
  chartHeight=800;row.id=0;Check(Render(row),"missing record");
  Check(Objects.ContainsKey("Saved-HoverMessage") && !Objects.ContainsKey("Saved-HoverCapture") && !Objects.ContainsKey("Saved-HoverFrame0"),"missing record removes prior detail");
  row.id=1;Check(Render(row) && !Objects.ContainsKey("Saved-HoverMessage"),"record arrives");
  Check(ReferenceEquals(background,Objects["Saved-HoverBackground"]),"background retained across layouts");
  ObjectDelete(0,"Saved-HoverFrame0");DrawChartObjectRegistry.registryTick+=8000;
  Check(Render(row) && Objects.ContainsKey("Saved-HoverFrame0"),"deleted label restored on audit");
  ObjectDelete(0,"Saved-HoverBackground");Check(Render(row),"deleted background restored");
  Check(CoveredTextNames("Saved-Hover").Length==0,"restored background stays behind text");
  FailSetName="Saved-HoverFrame0";FailSetProperty=OBJPROP_COLOR;row.frames[0]=44;
  Check(!Render(row) && Objects.Count==0,"failed write clears partial hover");
  FailSetName="";Check(Render(row),"retry after failure");
  ObjectCreate(0,"Other",OBJ_LABEL,0,0,0);clear();
  Check(!containsPoint(40,20) && Objects.Count==1 && Objects.ContainsKey("Other"),"hide clears only hover objects and bounds");
  Check(Render(row),"show after hide");
  chartWidth=100;Check(!Render(row) && isDrawingSucceeded() && Objects.Count==1,"insufficient width hides hover without chart error");
  chartWidth=1400;Check(Render(row),"restore after resize");chartHeight=100;
  Check(!Render(row) && isDrawingSucceeded() && Objects.Count==1,"insufficient height hides hover");
  return "PASS hover diff";
 }
'''+methods+"}\n"
        self.assertIn("PASS hover diff", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_nearest_matches_full_scan_and_hover_rules(self):
        methods = extracted_methods(observation_drawer_source(), (
            "prepareMarkerSearch", "findNearestMarker", "onMouseMove", "blocksHover", "clearHover"))
        # Count work in the actual production loops without changing decisions.
        methods = methods.replace("int distanceX =", "candidateChecks++;int distanceX =")
        methods = methods.replace("int middleIndex =", "searchChecks++;int middleIndex =")
        source = "using System;using System.Linq;using System.Collections.Generic;using System.Globalization;\n"+API+r'''
public class M5ObservationHistoryRecord { public long barTime; }
public class HoverStub {
 public void clear(){}
 public bool containsPoint(int x,int y){return x>=1000 && x<1100 && y>=600 && y<700;}
}
public class Panel {
 public bool over,visible,saved;
 public bool containsPoint(int x,int y){return over;}
 public bool isVisible(){return visible;}public bool isSavedMode(){return saved;}
}
public class Fixture : MqlApi {
 long hoverTime;
 HoverStub hover=new HoverStub();
 int chartWidth=1400,chartHeight=800;
 public int mouseX,mouseY,hoverLeft=1000,hoverTop=600,hoverWidth=100,hoverHeight=100;
 Panel panel=new Panel();
 int hoverDraws;
 long drawnTime;bool failHover;
 static int MathAbs(int value){return Math.Abs(value);}
 bool drawHover(M5ObservationHistoryRecord row,int x,int y){hoverDraws++;drawnTime=row.barTime;return !failHover;}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 int FullScan(int x,int y){
  int best=-1,distance=129;
  for(int i=0;i<markerCount;i++){
   int dx=x-markerXs[i],dy=y-markerYs[i];
   if(Math.Abs(dx)>8 || Math.Abs(dy)>8)continue;
   int squared=dx*dx+dy*dy;if(squared<distance){best=i;distance=squared;}
  }
  return best;
 }
 void Set(int[] xs,int[] ys){markerXs=xs;markerYs=ys;markerCount=xs.Length;prepareMarkerSearch();}
 public string Run(){
  Set(new int[0],new int[0]);Check(findNearestMarker(20,20)==-1,"empty");
  Set(new[]{20,20,20,28,36},new[]{20,28,20,20,20});
  Check(markerXsSorted && findNearestMarker(20,20)==0,"duplicate x and same distance prefer first");
  Check(findNearestMarker(12,12)==0,"inclusive square corner at distance 128");
  Check(findNearestMarker(11,20)==-1 && findNearestMarker(20,11)==-1,"outside boundary");
  Check(findNearestMarker(24,20)==0,"equidistant x chooses original first");
  Set(new[]{28,20},new[]{20,20});Check(!markerXsSorted && findNearestMarker(24,20)==0,"unsorted fallback preserves tie order");
  Set(new[]{100,20,10},new[]{20,20,20});markerCount=1;prepareMarkerSearch();
  Check(markerXsSorted && findNearestMarker(20,20)==-1,"unused capacity ignored");
  var random=new Random(7321);
  for(int trial=0;trial<80;trial++){
   int count=random.Next(1,250);int[] xs=new int[count],ys=new int[count];
   for(int i=0;i<count;i++){xs[i]=random.Next(5,280);ys[i]=random.Next(10,100);}
   if(trial%2==0)Array.Sort(xs);Set(xs,ys);
   for(int x=-2;x<=290;x+=2)for(int y=0;y<=110;y+=5)
    Check(findNearestMarker(x,y)==FullScan(x,y),"full-scan parity");
  }
  Set(Enumerable.Range(0,100000).ToArray(),Enumerable.Repeat(20,100000).ToArray());
  candidateChecks=searchChecks=0;Check(findNearestMarker(50000,20)==50000,"large search");
  Check(candidateChecks==17 && searchChecks<=17,"bounded to 17 of 100000 candidates plus binary search");
  Set(new[]{20,30},new[]{20,20});markerIndexes=new[]{1,0};
  var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},new M5ObservationHistoryRecord{barTime=3900}};
  Check(onMouseMove(20,20,rows) && drawnTime==3900 && hoverTime==3900,"record mapping");
  int draws=hoverDraws;Check(!onMouseMove(20,20,rows) && hoverDraws==draws,"same marker does not redraw");
  Check(onMouseMove(20,20,rows,true) && hoverDraws==draws+1,"chart refresh updates same marker data");
  Check(onMouseMove(30,20,rows) && drawnTime==3600,"nearest changes");
  panel.saved=panel.visible=true;candidateChecks=0;
  Check(onMouseMove(20,20,rows) && hoverTime==0 && candidateChecks==0,"saved panel suppresses search");
  panel.visible=false;Check(onMouseMove(20,20,rows),"hidden saved panel permits hover");
  panel.over=true;candidateChecks=0;Check(onMouseMove(20,20,rows) && hoverTime==0 && candidateChecks==0,"over panel suppresses");
  panel.over=false;Check(onMouseMove(20,20,rows),"hover restored");
  candidateChecks=0;Check(onMouseMove(1010,610,rows) && hoverTime==0 && candidateChecks==0,"hover panel behavior preserved");
  Check(!onMouseMove(-1,20,rows) && !onMouseMove(chartWidth,20,rows) && !onMouseMove(20,chartHeight,rows),"chart bounds");
  markerIndexes[0]=9;Check(!onMouseMove(20,20,rows),"invalid record index ignored");markerIndexes[0]=1;
  failHover=true;Check(!onMouseMove(20,20,rows) && hoverTime==0,"failed hover not retained");
  failHover=false;Check(onMouseMove(20,20,rows),"hover retry");
  markerCount=0;Check(onMouseMove(20,20,rows) && hoverTime==0,"empty redraw clears hover");
  Check(markerHits.reserve(2) && markerHits.add(7,30,40) && markerHits.add(8,50,60),"record drawn coordinates");
  Check(!markerHits.add(9,70,80) && markerHits.getCount()==2,"capacity guard");
  markerHits.prepareMarkerSearch();
  Check(markerHits.findNearestMarker(30,40)==0 && markerHits.getRecordIndex(0)==7
   && markerHits.getX(0)==30 && markerHits.getY(0)==40,"search resolves coordinates and record together");
  Check(markerHits.getRecordIndex(-1)==-1 && markerHits.getX(2)==-1 && markerHits.getY(2)==-1,"invalid access");
  var retained=markerXs;markerHits.reset();
  Check(markerHits.getCount()==0 && markerHits.findNearestMarker(30,40)==-1 && ReferenceEquals(retained,markerXs),"reset removes hits but keeps capacity");
  markerHits.add(1,30,40);markerHits.failAllocation=true;
  Check(!markerHits.reserve(4) && markerHits.getCount()==0 && markerHits.findNearestMarker(30,40)==-1,"allocation failure removes stale hits");
  markerHits.failAllocation=false;Check(markerHits.reserve(4) && markerHits.add(2,20,20),"allocation retry");
  markerHits.clear();Check(markerXs.Length==0 && markerYs.Length==0 && markerIndexes.Length==0 && markerHits.getCount()==0,"clear frees all arrays");
  return "PASS";
 }
'''+methods+marker_hit_fixture()+"}\n"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
