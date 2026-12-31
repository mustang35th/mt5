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
        for name, signature in [('needsObjectCheck', 'bool needsObjectCheck()'),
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
    now=(ulong)(cycle*1000);int before=visits.Count;Check(labels.checkObjects(1),"all objects present");
    Check(visits.Count-before<=16,"no pass exceeds 16 finds");for(int i=before;i<visits.Count;i++)covered.Add(visits[i]);
    before=visits.Count;Check(labels.checkObjects(1) && visits.Count==before,"multiple events within the interval do not repeat checks");
   }
   Check(covered.Count==count,"every label reached within bounded cycle");
  }
  Reset();var active=new Labels(40);Check(active.checkObjects(1),"first batch");now=950;active.resetObjectChecks(true);
  now=1000;Check(active.needsObjectCheck() && active.checkObjects(1) && visits[16]==16,"relayout preserves check deadline and cursor");
  Reset();var missing=new Labels(40);Check(missing.checkObjects(1),"first 16");windows.Remove("39");
  now=1000;Check(missing.checkObjects(1),"second 16");now=2000;int beforeMissing=visits.Count;
  Check(!missing.checkObjects(1) && visits.Count-beforeMissing==8 && missing.nextObjectCheckIndex==39 && missing.lastViewKey=="","last item detected and layout invalidated");
  int beforeRetry=visits.Count;now=2100;Check(!missing.checkObjects(1) && visits.Count==beforeRetry,"known failure is retained without another API query");
  now=3000;Check(!missing.checkObjects(1) && visits.Count==beforeRetry+1 && missing.nextObjectCheckIndex==39,"failed position retried first");
  windows["39"]=1;now=4000;Check(!missing.checkObjects(1),"failure remains until successful redraw");missing.resetObjectChecks(true);
  now=4999;Check(!missing.needsObjectCheck() && missing.checkObjects(1),"successful redraw starts new interval");now=5000;Check(missing.needsObjectCheck() && missing.checkObjects(1),"successful redraw resumes normal checks");
  windows["16"]=2;now=6000;Check(!missing.checkObjects(1),"wrong subwindow is missing for this renderer");
  missing.resetObjectChecks(true);missing.items[0].valuesReady=false;now=7000;beforeRetry=visits.Count;
  Check(!missing.checkObjects(1) && visits.Count==beforeRetry,"known item update failure needs no ObjectFind");
  missing.items[0].valuesReady=true;missing.resetObjectChecks(true);missing.items=new[]{new Item{created=true,valuesReady=true}};missing.nextObjectCheckIndex=39;
  now=8000;Check(missing.checkObjects(1) && missing.nextObjectCheckIndex==0,"array shrinking clamps cursor");
  missing.items=new Item[0];Check(!missing.needsObjectCheck() && missing.checkObjects(1),"zero labels needs no polling");
  Reset();var controller=new Controller{rankLabels=new Labels(40)};controller.rankLabels.resetObjectChecks(true);
  for(int tick=0;tick<1000;tick+=100){now=(ulong)tick;controller.checkRankLabelObjects();}
  Check(windowQueries==0 && visits.Count==0,"idle 100ms timer does no chart queries before 1s");
  now=1000;controller.checkRankLabelObjects();Check(windowQueries==1 && visits.Count==16 && controller.draws==0,"normal periodic batch needs no redraw");
  now=2000;controller.drawSchedule.pending=true;controller.checkRankLabelObjects();Check(windowQueries==1,"scroll reservation is not bypassed");
  controller.drawSchedule.pending=false;windows.Remove("16");controller.checkRankLabelObjects();Check(controller.draws==1 && controller.rankLabelsDirty && controller.rankLabels.lastViewKey=="","detected deletion triggers normal repair immediately");
  now=2100;controller.checkRankLabelObjects();Check(controller.draws==1,"failed repair retries at interval rather than each timer tick");
  now=3000;controller.checkRankLabelObjects();Check(controller.draws==2,"next interval retries still-missing label");
  controller.rankLabels=null;controller.checkRankLabelObjects();Check(controller.draws==2,"medium-short display without labels is ignored");
  Reset();var rollback=new Labels(2);now=1000;rollback.resetObjectChecks(true);now=900;Check(rollback.needsObjectCheck() && rollback.checkObjects(1),"clock rollback does not stall checks");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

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
