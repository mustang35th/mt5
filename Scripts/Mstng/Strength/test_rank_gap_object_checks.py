"""Run production incremental existence checks with controlled time and chart objects."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class ObjectCheckTests(unittest.TestCase):
    def test_bounded_round_robin_repair_and_timer_routing(self):
        labels = (ROOT / 'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGapLabels.mqh').read_text(encoding='utf-8-sig')
        indicator = (ROOT / 'Include/Mstng/Indicator/CurrencyStrengthRankDeltaHistory/CurrencyStrengthRankDeltaHistoryController.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
using System.Collections.Generic;
public struct Item {public bool created,valuesReady;}
public class Api {
 public static ulong now;public static int windowQueries;public static Dictionary<string,int> windows=new Dictionary<string,int>();public static List<int> visits=new List<int>();
 public static ulong GetTickCount64(){return now;}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int MathMin(int first,int second){return Math.Min(first,second);}
 public static int ObjectFind(long chart,string name){visits.Add(int.Parse(name));return windows.ContainsKey(name)?windows[name]:-1;}
 public static int ChartWindowFind(){windowQueries++;return 1;}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Labels : Api {
 public Item[] items;public long chartId=1;public string lastViewKey="ready";
 public int nextObjectCheckIndex;public ulong lastObjectCheckTicks;public bool hasObjectCheckTime,objectCheckFailed;
 public Labels(int count){items=new Item[count];for(int i=0;i<count;i++){items[i]=new Item{created=true,valuesReady=true};windows[i.ToString()]=1;}}
 string getObjectName(int index){return index.ToString();}
'''
        for name, signature in [('objectCheckDue', 'bool objectCheckDue(ulong fromNow)'),
                                ('needsObjectCheck', 'bool needsObjectCheck()'),
                                ('checkObjects', 'bool checkObjects(int fromSubWindow)'),
                                ('objectsReady', 'bool objectsReady(int fromSubWindow)'),
                                ('resetObjectChecks', 'void resetObjectChecks(bool fromDrawSucceeded)')]:
            source += 'public ' + signature + '{' + method(labels, name) + '}\n'
        source += r'''}
public class Schedule {public bool pending;public bool isPending(){return pending;}}
public class Controller : Api {
 public class Cost {public void record(ulong start){}}
 public class Timing {public Cost checks=new Cost();}
 public Timing timing=new Timing();ulong GetMicrosecondCount(){return 1;}
 public Labels rankLabels;public Schedule drawSchedule=new Schedule();public bool rankLabelsDirty;public int draws;
 void drawDisplay(bool check){Check(!check,"repair uses pending dirty flags");draws++;}
'''
        source += 'public void checkRankLabelObjects(){' + method(indicator, 'checkRankLabelObjects').replace('NULL','null') + '}\n'
        source += r'''}
public class Fixture : Api {
 static void Reset(){now=0;visits.Clear();windows.Clear();windowQueries=0;}
 public static string Run(){
  foreach(int count in new[]{0,1,15,16,17,40,128}){
   Reset();var labels=new Labels(count);var covered=new HashSet<int>();int cycles=Math.Max(1,(count+15)/16);
   for(int cycle=0;cycle<cycles;cycle++){
    now=(ulong)(cycle*2000);int before=visits.Count;Check(labels.checkObjects(1),"all objects present");
    Check(visits.Count-before<=16,"no pass exceeds 16 finds");for(int i=before;i<visits.Count;i++)covered.Add(visits[i]);
    before=visits.Count;Check(labels.checkObjects(1) && visits.Count==before,"multiple events within the interval do not repeat checks");
   }
   Check(covered.Count==count,"every label reached within bounded cycle");
  }
  Reset();var active=new Labels(40);Check(active.checkObjects(1),"first batch");now=950;active.resetObjectChecks(true);
  now=2000;Check(active.needsObjectCheck() && active.checkObjects(1) && visits[16]==16,"relayout preserves check deadline and cursor");
  Reset();var missing=new Labels(40);Check(missing.checkObjects(1),"first 16");windows.Remove("39");
  now=2000;Check(missing.checkObjects(1),"second 16");now=4000;int beforeMissing=visits.Count;
  Check(!missing.checkObjects(1) && visits.Count-beforeMissing==8 && missing.nextObjectCheckIndex==39 && missing.lastViewKey=="","last item detected and layout invalidated");
  int beforeRetry=visits.Count;now=4100;Check(!missing.checkObjects(1) && visits.Count==beforeRetry,"known failure is retained without another API query");
  now=5000;Check(!missing.checkObjects(1) && visits.Count==beforeRetry+1 && missing.nextObjectCheckIndex==39,"failed position retried first");
  windows["39"]=1;now=6000;Check(!missing.checkObjects(1),"failure remains until successful redraw");missing.resetObjectChecks(true);
  now=7999;Check(!missing.needsObjectCheck() && missing.checkObjects(1),"successful redraw starts new interval");now=8000;Check(missing.needsObjectCheck() && missing.checkObjects(1),"successful redraw resumes normal checks");
  windows["16"]=2;now=10000;Check(!missing.checkObjects(1),"wrong subwindow is missing for this renderer");
  missing.resetObjectChecks(true);missing.items[0].valuesReady=false;now=12000;beforeRetry=visits.Count;
  Check(!missing.checkObjects(1) && visits.Count==beforeRetry,"known item update failure needs no ObjectFind");
  missing.items[0].valuesReady=true;missing.resetObjectChecks(true);missing.items=new[]{new Item{created=true,valuesReady=true}};missing.nextObjectCheckIndex=39;
  now=14000;Check(missing.checkObjects(1) && missing.nextObjectCheckIndex==0,"array shrinking clamps cursor");
  missing.items=new Item[0];Check(!missing.needsObjectCheck() && missing.checkObjects(1),"zero labels needs no polling");
  Reset();var controller=new Controller{rankLabels=new Labels(40)};controller.rankLabels.resetObjectChecks(true);
  for(int tick=0;tick<2000;tick+=100){now=(ulong)tick;controller.checkRankLabelObjects();}
  Check(windowQueries==0 && visits.Count==0,"idle 100ms timer does no chart queries before 2s");
  now=2000;controller.checkRankLabelObjects();Check(windowQueries==1 && visits.Count==16 && controller.draws==0,"normal periodic batch needs no redraw");
  now=4000;controller.drawSchedule.pending=true;controller.checkRankLabelObjects();Check(windowQueries==1,"scroll reservation is not bypassed");
  controller.drawSchedule.pending=false;windows.Remove("16");controller.checkRankLabelObjects();Check(controller.draws==1 && controller.rankLabelsDirty && controller.rankLabels.lastViewKey=="","detected deletion triggers normal repair immediately");
  now=4100;controller.checkRankLabelObjects();Check(controller.draws==1,"failed repair retries at interval rather than each timer tick");
  now=5000;controller.checkRankLabelObjects();Check(controller.draws==2,"next interval retries still-missing label");
  controller.rankLabels=null;controller.checkRankLabelObjects();Check(controller.draws==2,"medium-short display without labels is ignored");
  Reset();var idle=new Labels(40);idle.resetObjectChecks(true);
  for(int tick=100;tick<=60000;tick+=100){
   now=(ulong)tick;
   if(idle.needsObjectCheck()){idle.checkObjects(1);}
  }
  Check(visits.Count==480,"60 idle seconds with 40 labels uses 30 batches of 16");
  Reset();var rollback=new Labels(2);now=1000;rollback.resetObjectChecks(true);now=900;Check(rollback.needsObjectCheck() && rollback.checkObjects(1),"clock rollback does not stall checks");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_one_window_lookup_and_bounded_audits(self):
        indicator = (ROOT / 'Include/Mstng/Indicator/CurrencyStrengthRankDeltaHistory/CurrencyStrengthRankDeltaHistoryController.mqh').read_text(encoding='utf-8-sig')
        source = r"""
using System;
public class Display {
 public class Cost {public void record(ulong start){}}
 public Cost display=new Cost(),flush=new Cost(),windowCost=new Cost();
 public int deferred,queries,audits,frames,window=1;
 public bool panelDirty,fillDirty,rankLabelsDirty,isTester,hidden;
 public ulong now=100,lastObjectAudit;
 Display visibility,timing,coordinates,redrawRequest,rankLabels;
 ulong GetTickCount64(){return now;}
 ulong GetMicrosecondCount(){return now;}
 int ChartWindowFind(){queries++;return window;}
 int ChartID(){return 1;}
 bool prepareDisplay(int index){return index==1;}
 bool canDefer(){return hidden;}
 void beginFrame(){frames++;}
 void drawFill(int index,bool check,bool verify){if(verify)audits++;}
 void drawPanel(int index,bool check,bool verify){}
 void drawRankLabels(int index,bool check){}
 void recordFlush(int chart){}
 void drawDisplay(bool fromCheckViewport){
""" + method(indicator,'drawDisplay').replace('NULL','null').replace('timing.window.', 'timing.windowCost.').replace('redrawRequest.flush(', 'redrawRequest.recordFlush(') + """
 }
 public string Run(){
  visibility=timing=coordinates=redrawRequest=rankLabels=this;
  drawDisplay(false);hidden=true;drawDisplay(true);hidden=false;
  if(queries!=0||deferred!=1)throw new Exception("idle or hidden");
  for(int i=0;i<21;i++){drawDisplay(true);now+=100;}
  if(queries!=21||frames!=21||audits!=2)throw new Exception("scroll audit budget");
  window=-1;drawDisplay(true);
  if(frames!=21)throw new Exception("invalid window");
  window=1;now=10;drawDisplay(true);now=10010;drawDisplay(true);
  if(audits!=4)throw new Exception("clock rollback or periodic check");
  now=20100;panelDirty=true;drawDisplay(true);
  if(lastObjectAudit!=10010)throw new Exception("failed frame retained");
  return "OK";
 }
}
"""
        self.assertIn('OK', run_csharp(source, '(New-Object Display).Run()'))
        for name in ('prepareDisplay', 'drawPanel', 'drawFill', 'drawRankLabels'):
            self.assertNotIn('ChartWindowFind()', method(indicator, name))

    def test_success_resets_checks_and_failed_draw_keeps_retry_path(self):
        labels = (ROOT / 'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGapLabels.mqh').read_text(encoding='utf-8-sig')
        draw = method(labels, 'draw')
        self.assertIn('if (succeeded) {\n            this.lastViewKey = viewKey;\n            this.resetObjectChecks(true);', draw)
        self.assertIn('resetObjectChecks(false)', method(labels, 'clear'))
        self.assertIn('ObjectFind(', method(labels, 'updateItem'))
        indicator = (ROOT / 'Include/Mstng/Indicator/CurrencyStrengthRankDeltaHistory/CurrencyStrengthRankDeltaHistoryController.mqh').read_text(encoding='utf-8-sig')
        timer = method(indicator, 'onTimer')
        self.assertIn('checkRankLabelObjects()', timer)
        self.assertLess(timer.index('if (isTester)'), timer.index('checkRankLabelObjects()'))


if __name__ == '__main__':
    unittest.main()
