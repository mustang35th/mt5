"""Compare production bounded hover search with the previous full scan."""
import unittest

from test_elliot_panel import API
from test_m5_observation_history_reader import DRAWER, extracted_methods, run_csharp


class MarkerHoverTests(unittest.TestCase):
    def test_nearest_matches_full_scan_and_hover_rules(self):
        methods = extracted_methods(DRAWER.read_text(encoding="utf-8-sig"), (
            "prepareMarkerSearch", "findNearestMarker", "onMouseMove"))
        # Count work in the actual production loops without changing decisions.
        methods = methods.replace("int distanceX =", "candidateChecks++;int distanceX =")
        methods = methods.replace("int middleIndex =", "searchChecks++;int middleIndex =")
        source = "using System;using System.Linq;using System.Collections.Generic;using System.Globalization;\n"+API+r'''
public class M5ObservationHistoryRecord { public long barTime; }
public class Panel {
 public bool over,visible,saved;
 public bool containsPoint(int x,int y){return over;}
 public bool isVisible(){return visible;}public bool isSavedMode(){return saved;}
}
public class Fixture : MqlApi {
 long chartId=0,hoverTime;string prefix="Saved-";
 int[] markerXs=new int[0],markerYs=new int[0],markerIndexes=new int[0];
 int markerCount,chartWidth=1400,chartHeight=800;
 public int mouseX,mouseY,hoverLeft=1000,hoverTop=600,hoverWidth=100,hoverHeight=100;
 bool markerXsSorted;Panel panel=new Panel();
 int candidateChecks,searchChecks,hoverDraws;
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
  return "PASS";
 }
'''+methods+"}\n"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
