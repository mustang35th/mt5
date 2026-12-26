"""Saved observation status must work independently of candle markers."""
import sys
import unittest
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_m5_observation_history_reader import DRAWER, extracted_methods, run_csharp


class ObservationStatusTests(unittest.TestCase):
    def test_status_resize_deletion_and_recovery(self):
        source = DRAWER.with_name("M5ObservationStatusRenderer.mqh").read_text(encoding="utf-8-sig")
        methods = extracted_methods(source.replace("matchesSize() const", "matchesSize()")
                                    .replace("M5ObservationDrawTiming *", "M5ObservationDrawTiming "),
                                    ("matchesSize", "matchesStatus", "prepare", "hasChanges", "hasCreatedObjects", "draw", "noticeDeletion", "isMissing", "clear"))
        code = r"""
using System;
public class Fixture {
 const int CHART_WIDTH_IN_PIXELS=0,CHART_HEIGHT_IN_PIXELS=1,clrSilver=2,ANCHOR_LEFT_UPPER=3;
 const int observationDrawLayout=4,observationDrawHeight=5,observationDrawLabels=6,observationDrawCleanup=7;
 long chartId=0,auditChartId=91;
 string prefix="Test-";
 bool owned=true,ready,skipped;string drawnStatus;
 int width,height;
 Registry objects=new Registry();
 static int MathMax(int a,int b){return Math.Max(a,b);}
 static ulong GetMicrosecondCount(){return 1;}
 public class M5ObservationDrawTiming {
  public static ulong record(M5ObservationDrawTiming t,int phase,ulong start){return start;}
 }
 class DrawChartViewCache {
  public static int[] size={134,500};
  public static int getInteger(long chart,int key,int window){return size[key];}
 }
 class Registry {
  public int finishes;public bool hasChanges(){return true;}public bool hasCreatedObjects(){return true;}
  public bool fail,missing;
  public string name,text,tip;
  public int y;
  public void begin(long chart,bool force,bool owned){}
  public bool finish(){finishes++;return true;}
  public bool noticeObservationDeletion(string key){return missing=true;}
  public bool isStatusMissing(long id){return id==91 && missing;}
  public void clear(){name=null;}
 }
 class ElliotTableFormatter {
  public static string shorten(string s,int max){return s.Substring(0,Math.Min(s.Length,max));}
 }
 class DrawCachedLabel {
  public static bool draw(Registry r,string name,string text,int x,int y,int size,int color,string tip,int order,int anchor){
   r.name=name;r.text=text;r.tip=tip;r.y=y;r.missing=false;return !r.fail;
  }
 }
""" + methods + r"""
 public static void Run(){
  var f=new Fixture();var r=f.objects;string text=new string('a',200);
  if(f.matchesSize() || !f.prepare(null) || !f.matchesSize() || !f.draw(text,null)
    || r.name!="Test-Status" || r.text.Length!=10 || r.tip.Length!=159 || r.y!=358)
   throw new Exception("status dimensions");
  if(!f.draw(text,null) || r.finishes!=1 || f.hasChanges() || f.hasCreatedObjects())
   throw new Exception("unchanged status must not replay change flags");
  r.missing=true;
  if(!f.draw(text,null) || r.finishes!=2 || r.missing || !f.hasCreatedObjects())
   throw new Exception("audit repairs missing status without a deletion event");
  if(f.noticeDeletion("Other-Status") || f.noticeDeletion("Test-12") || f.isMissing()
    || !f.noticeDeletion("Test-Status") || !f.isMissing() || !f.draw(text,null) || f.isMissing())
   throw new Exception("status deletion");
  DrawChartViewCache.size=new int[]{60,120};
  if(f.matchesSize() || !f.prepare(null) || !f.draw(text,null) || r.text.Length!=8 || r.y!=20)
   throw new Exception("small window");
  r.fail=true;
  if(f.draw("changed",null) || r.finishes!=5)throw new Exception("label failure must finish registry");
  r.fail=false;
  if(!f.draw(text,null) || r.finishes!=6)throw new Exception("retry after failure");
  DrawChartViewCache.size[1]=0;
  if(f.prepare(null) || f.matchesSize() || r.name!=null)throw new Exception("hidden chart");
 }
}
"""
        run_csharp(code, "[Fixture]::Run()")


if __name__ == "__main__":
    unittest.main()
