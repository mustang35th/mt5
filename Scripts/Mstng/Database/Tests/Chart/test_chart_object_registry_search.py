"""Verify production registry search, paint order and allocation fallbacks."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import API
from Common.test_m5_observation_history_reader import registry_fixture, run_csharp


class ChartObjectRegistrySearchTests(unittest.TestCase):
    def test_existence_checks_are_staggered_and_failures_retry(self):
        api = API.replace('public class MqlApi {', 'public class MqlApi { public static int FindCalls;')
        api = api.replace('return Objects.ContainsKey(name) ? 0 : -1;', 'FindCalls++;return Objects.ContainsKey(name) ? 0 : -1;')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + api + registry_fixture() + r'''
public class Fixture : MqlApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var registry=new DrawChartObjectRegistry(true);registry.begin(0);
  registry.ensure("A",OBJ_LABEL);registry.setString("A",OBJPROP_TEXT,"a");
  registry.ensure("B",OBJ_LABEL);registry.setString("B",OBJPROP_TEXT,"b");registry.finish();FindCalls=0;
  for(int i=0;i<20;i++){registry.begin(0);registry.ensure("A",OBJ_LABEL);registry.ensure("B",OBJ_LABEL);registry.finish();}
  Check(FindCalls==0,"unchanged updates skip native lookups");
  DrawChartObjectRegistry.registryTick=6000;registry.begin(0);registry.ensure("A",OBJ_LABEL);registry.ensure("B",OBJ_LABEL);registry.finish();
  Check(FindCalls==1,"first slot due alone");
  DrawChartObjectRegistry.registryTick=6125;registry.begin(0);registry.ensure("A",OBJ_LABEL);registry.ensure("B",OBJ_LABEL);registry.finish();
  Check(FindCalls==2,"second slot due later");
  ObjectDelete(0,"A");registry.ensure("A",OBJ_LABEL);Check(!Objects.ContainsKey("A"),"external deletion waits for audit");
  Check(!registry.setString("A",OBJPROP_TEXT,"changed"),"failed write detected");int before=FindCalls;
  Check(registry.ensure("A",OBJ_LABEL) && FindCalls==before+1 && Objects.ContainsKey("A"),"failed write forces immediate check and recreation");
  registry.setString("A",OBJPROP_TEXT,"changed");
  ObjectDelete(0,"B");DrawChartObjectRegistry.registryTick=12000;Check(registry.ensure("B",OBJ_LABEL) && Objects.ContainsKey("B"),"periodic deletion recovery");
  ObjectDelete(0,"A");registry.ensure("A",OBJ_LABEL);registry.setInteger("A",OBJPROP_STATE,1);
  Check(registry.ensure("A",OBJ_LABEL) && Objects.ContainsKey("A"),"uncached property failure forces check");
  DrawChartObjectRegistry.registryTick=1;before=FindCalls;registry.ensure("A",OBJ_LABEL);registry.ensure("B",OBJ_LABEL);Check(FindCalls==before+2,"clock rollback forces checks");
  registry.begin(2);before=FindCalls;registry.ensure("A",OBJ_LABEL);Check(FindCalls==before+1,"chart change invalidates checks");
  registry.clear();before=FindCalls;registry.ensure("A",OBJ_LABEL);Check(FindCalls==before+1,"clear invalidates checks");
  var fixedPanel=new DrawChartObjectRegistry(true);fixedPanel.begin(0);fixedPanel.setStablePanel(true);
  Check(!fixedPanel.retainPanelObject("Fixed",false,0) && !Objects.ContainsKey("Fixed"),"retain never creates");
  Check(fixedPanel.ensure("Fixed",OBJ_LABEL),"ensure creates missing element");
  ObjectDelete(0,"Fixed");DrawChartObjectRegistry.registryTick+=40000;
  Check(!fixedPanel.retainPanelObject("Fixed",false,0) && !Objects.ContainsKey("Fixed"),"expired missing element");
  Check(fixedPanel.ensure("Fixed",OBJ_LABEL) && Objects.ContainsKey("Fixed"),"ensure repairs after retain");
  var legacy=new DrawChartObjectRegistry();legacy.begin(0);before=FindCalls;
  legacy.ensure("Legacy",OBJ_LABEL);legacy.ensure("Legacy",OBJ_LABEL);Check(FindCalls==before+2,"default registry retains immediate checks");
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_panel_budget_resumes_by_identity_and_repairs_out_of_turn(self):
        api = API.replace('public class MqlApi {', 'public class MqlApi { public static string calls="";')
        api = api.replace('return Objects.ContainsKey(name) ? 0 : -1;',
                          'calls+=name;DrawChartObjectRegistry.registryMicros+=5000;return Objects.ContainsKey(name) ? 0 : -1;')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + api + registry_fixture() + r'''
public class Fixture : MqlApi {
 static DrawChartObjectRegistry panel=new DrawChartObjectRegistry(true);
 static void Paint(string names,string expected) {
  calls="";DrawChartObjectRegistry.DrawAuditBudget.setActive(true);
  panel.begin(0);panel.setStablePanel(true);
  foreach(char ch in names){
   string name=ch.ToString();
   if(!panel.retainPanelObject(name,false,0) && !panel.ensure(name,OBJ_LABEL))throw new Exception("create");
  }
  panel.finish();DrawChartObjectRegistry.DrawAuditBudget.setActive(false);
  if(calls!=expected)throw new Exception(names+" expected "+expected+" got "+calls);
 }
 public static string Run(){
  Paint("ABCD","ABCD");DrawChartObjectRegistry.registryTick+=10000;
  Paint("ABCD","A");
  if(DrawChartObjectRegistry.totals.auditDeferred!=1
     || DrawChartObjectRegistry.totals.checkDetails[DrawChartObjectRegistry.auditPanelSkipped]!=2)
     throw new Exception("one budget deferral, two additional expired cells");
  DrawChartObjectRegistry.registryTick+=10000;
  ObjectDelete(0,"D");panel.invalidateObject("D");
  Paint("ACBD","BD");
  if(!Objects.ContainsKey("D"))throw new Exception("repair out of turn");
  DrawChartObjectRegistry.registryTick+=10000;Paint("ABCD","A");
  DrawChartObjectRegistry.registryTick+=10000;Paint("ABCD","B");
  DrawChartObjectRegistry.registryTick+=10000;Paint("ABD","C");
  DrawChartObjectRegistry.registryTick+=10000;Paint("ABD","A");
  if(DrawChartObjectRegistry.totals.checkDetails[DrawChartObjectRegistry.auditPanelDeferred]!=4)
      throw new Exception("panel deferrals");
  return "OK";
 }
}
''')
        self.assertIn("OK",run_csharp(source,"[Fixture]::Run()"))

    def test_periodic_budget_shrinks_then_recovers_without_limiting_repairs(self):
        api = API.replace('public class MqlApi {', 'public class MqlApi { public static ulong cost;')
        api = api.replace('return Objects.ContainsKey(name) ? 0 : -1;',
                          'DrawChartObjectRegistry.registryMicros+=cost;return Objects.ContainsKey(name) ? 0 : -1;')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + 'using Budget=DrawChartObjectRegistry.DrawAuditBudget;\n' + api + registry_fixture() + r'''
public class Fixture : MqlApi {
 public static string Run(){
  var budget=new Budget();
  Budget.setActive(true);
  cost=3000;Budget.find(0,"repair",false);
  if(!budget.allow(1))throw new Exception("repair charged");
  cost=1000;Budget.find(0,"A",true);
  if(!budget.allow(2))throw new Exception("early");
  Budget.find(0,"B",true);
  if(budget.allow(3))throw new Exception("limit");
  Budget.setActive(false);Budget.setActive(true);
  if(!budget.allow(4))throw new Exception("first lookup");
  cost=500;for(int i=0;i<4;i++)Budget.find(0,"B",true);
  if(budget.allow(5))throw new Exception("cooldown");
  DrawChartObjectRegistry.registryMicros+=5000000;
  Budget.setActive(false);Budget.setActive(true);
  for(int i=0;i<4;i++)Budget.find(0,"B",true);
  if(!budget.allow(6))throw new Exception("recovery");
  return "OK";
 }
}''')
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_timer_budget_shared_between_registries_and_bounded_recovery(self):
        api = API.replace('public class MqlApi {', 'public class MqlApi { public static int finds;')
        api = api.replace('return Objects.ContainsKey(name) ? 0 : -1;',
                          'finds++;DrawChartObjectRegistry.registryMicros+=5000;return Objects.ContainsKey(name) ? 0 : -1;')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + api + registry_fixture() + r'''
public class Fixture : MqlApi {
 public static string Run(){
  var first=new DrawChartObjectRegistry(true);var second=new DrawChartObjectRegistry(true);
  first.begin(0);second.begin(0);first.ensure("A",OBJ_LABEL);second.ensure("B",OBJ_LABEL);
  first.finish();second.finish();finds=0;
  DrawChartObjectRegistry.registryTick+=8000;
  DrawChartObjectRegistry.DrawAuditBudget.setActive(true);
  first.refreshExistingObjects(true);ObjectDelete(0,"B");
  if(second.refreshExistingObjects(true)||finds!=1)throw new Exception("shared budget");
  DrawChartObjectRegistry.registryTick+=2999;
  if(second.refreshExistingObjects(true)||finds!=1)throw new Exception("early");
  DrawChartObjectRegistry.registryTick++;
  if(!second.refreshExistingObjects(true)||finds!=2)throw new Exception("bounded starvation");
  var counts=DrawChartObjectRegistry.totals.checkDetails;
  if(DrawChartObjectRegistry.totals.auditDeferred!=2 || counts[DrawChartObjectRegistry.auditOtherDeferred]!=2
     || counts[DrawChartObjectRegistry.auditDeferredTimers]!=1 || counts[DrawChartObjectRegistry.auditWaitMaxMs]!=2999
     || counts[DrawChartObjectRegistry.auditResumed]!=1 || counts[DrawChartObjectRegistry.auditResumeMaxMs]!=3000)
     throw new Exception("deferred requests, affected timers and actual resume delay");
  var extra=new DrawChartObjectRegistry.DrawAuditBudget();
  if(extra.allow(15000) || !extra.allow(14000) || counts[DrawChartObjectRegistry.auditResumed]!=1)
     throw new Exception("clock rollback clears deferral without reporting a wait");
  DrawChartObjectRegistry.DrawAuditBudget.setActive(false);
  DrawChartObjectRegistry.DrawAuditBudget.setActive(true);
  DrawChartObjectRegistry.DrawAuditBudget.find(0,"A",true);
  if(extra.allow(16000) || counts[DrawChartObjectRegistry.auditDeferredTimers]!=2)
     throw new Exception("new timer counts only its first deferral");
  second.begin(0);second.setStablePanel(true);second.ensure("B",OBJ_LABEL);
  if(!Objects.ContainsKey("B"))throw new Exception("missing repair bypass");
  DrawChartObjectRegistry.DrawAuditBudget.setActive(false);
  DrawChartObjectRegistry.registryTick+=8000;
  ObjectDelete(0,"A");
  if(!first.refreshExistingObjects(true))throw new Exception("no carry to next event");
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_notified_history_extends_in_stages_and_resets_on_repair(self):
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + API + registry_fixture() + r'''
public class Fixture : MqlApi {
 static DrawChartObjectRegistry registry=new DrawChartObjectRegistry(true);
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static void Paint(bool priority=false){
  registry.begin(0,false,true);
  Check(registry.ensure("Stable",OBJ_LABEL) && Objects.ContainsKey("Stable"),"immediate repair");
  registry.setAuditPriority(priority);
  registry.finish();
 }
 static void ExpectInterval(ulong interval,bool missing=false){
  int before=DrawChartObjectRegistry.markerHistoryChecks;
  DrawChartObjectRegistry.registryTick+=3000;
  registry.refreshPrioritizedObjects(0);
  DrawChartObjectRegistry.registryTick+=interval-3001;
  registry.refreshPrioritizedObjects(0);
  Check(DrawChartObjectRegistry.markerHistoryChecks==before,"early check before "+interval);
  DrawChartObjectRegistry.registryTick++;
  Check(registry.refreshPrioritizedObjects(0)==missing,"missing result at "+interval);
  Check(DrawChartObjectRegistry.markerHistoryChecks==before+1,"expected one check at "+interval);
 }
 public static string Run(){
  DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(true);
  foreach(int count in new[]{128,129}){
   var schedule=new DrawChartObjectRegistry.DrawObjectAuditSchedule();
   schedule.reset();Check(schedule.begin(count,1000,true,true,0),"start audit");
   Check(schedule.isDue(0,31000,1000,true,1),"priority unaffected by size");
   Check(!schedule.isDue(0,91000,1000,false,0),"first pass defers history");
   for(int i=0;i<=count;i++){Check(schedule.nextIndex()>=0,"second pass");}
   Check(schedule.isDue(0,91000,1000,false,0),"first historical check");
   Check(schedule.isDue(0,181000,1000,false,1)==(count==128),"second check by size");
   Check(schedule.isDue(0,301000,1000,false,1),"large history second deadline");
  }
  Paint();ExpectInterval(90000);ExpectInterval(180000);ExpectInterval(600000);
  ExpectInterval(900000);
  ObjectDelete(0,"Stable");ExpectInterval(900000,true);
  Paint();ExpectInterval(90000);ExpectInterval(180000);ExpectInterval(600000);

  DrawChartObjectRegistry.registryTick+=3000;registry.refreshPrioritizedObjects(0);
  ObjectDelete(0,"Stable");Check(registry.noticeMarkerDeletion("Stable"),"notice invalidates deadline");
  Paint();Check(DrawChartObjectRegistry.markerRestored==1,"restored before the next audit");
  ExpectInterval(90000);ExpectInterval(180000);

  FailSetName="Stable";FailSetProperty=OBJPROP_TEXT;
  Check(!registry.setString("Stable",OBJPROP_TEXT,"changed"),"write failure");
  FailSetName="";Paint();ExpectInterval(90000);ExpectInterval(180000);
  Paint(true);DrawChartObjectRegistry.registryTick+=30000;registry.refreshPrioritizedObjects(0);
  Check(DrawChartObjectRegistry.markerRecentChecks==1,"priority still checks at 30 seconds");
  DrawChartObjectRegistry.registryTick+=30000;registry.refreshPrioritizedObjects(0);
  DrawChartObjectRegistry.registryTick+=30000;registry.refreshPrioritizedObjects(0);
  Check(DrawChartObjectRegistry.markerRecentChecks==2,"stable priority skips third check at 30 seconds");
  DrawChartObjectRegistry.registryTick+=30000;registry.refreshPrioritizedObjects(0);
  Check(DrawChartObjectRegistry.markerRecentChecks==2,"stable recent marker skips 60 seconds");
  DrawChartObjectRegistry.registryTick+=60000;registry.refreshPrioritizedObjects(0);
  Check(DrawChartObjectRegistry.markerRecentChecks==3,"stable recent marker checks by 120 seconds");
  registry.begin(0,false,true);registry.ensure("Stable",OBJ_LABEL);
  registry.setAuditPriority(true,3600,true);registry.finish();
  for(int step=0;step<4;step++){
   DrawChartObjectRegistry.registryTick+=30000;registry.refreshPrioritizedObjects(0);
   Check(DrawChartObjectRegistry.markerRecentChecks==new[]{4,5,5,6}[step],"selected interval "+step);
  }
  Paint();ExpectInterval(90000);ExpectInterval(180000);

  DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(false);
  ObjectDelete(0,"Stable");DrawChartObjectRegistry.registryTick+=60000;
  Check(registry.refreshPrioritizedObjects(0),"unsubscribed history returns to 60 seconds");
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_distributed_audit_resumes_after_time_budget_and_compaction(self):
        api = API.replace('public class MqlApi {',
                          'public class MqlApi { public static ulong Cost; public static List<string> Finds=new List<string>();')
        api = api.replace('return Objects.ContainsKey(name) ? 0 : -1;',
                          'Finds.Add(name);DrawChartObjectRegistry.registryMicros+=Cost;return Objects.ContainsKey(name) ? 0 : -1;')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + api + registry_fixture() + r'''
public class Fixture : MqlApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static void Expect(string names){
  Check(String.Join(",",Finds)==names,"expected "+names+" got "+String.Join(",",Finds));Finds.Clear();
 }
 public static string Run(){
  var registry=new DrawChartObjectRegistry(true);registry.begin(0);
  foreach(string name in new[]{"A","B","C","D"})registry.ensure(name,OBJ_LABEL);
  registry.finish();ObjectDelete(0,"B");Finds.Clear();
  DrawChartObjectRegistry.registryTick+=8000;Cost=2500;
  Check(registry.refreshExistingObjects(true),"missing on the 5ms boundary");Expect("A,B");
  registry.begin(0);Check(!registry.refreshExistingObjects(true),"no second slice on redraw");
  foreach(string name in new[]{"B","C","D","E"})Check(registry.ensure(name,OBJ_LABEL),"ensure "+name);
  Expect("B,E");Check(Objects.ContainsKey("B"),"missing restored during redraw");
  registry.finish();Expect("A");
  DrawChartObjectRegistry.registryTick+=999;registry.refreshExistingObjects(true);Expect("");
  DrawChartObjectRegistry.registryTick++;Cost=7000;
  registry.refreshExistingObjects(true);Expect("C");
  DrawChartObjectRegistry.registryTick+=1000;registry.refreshExistingObjects(true);Expect("D");
  DrawChartObjectRegistry.registryTick+=8000;registry.refreshExistingObjects();Expect("E,B,C,D");

  registry.clear();registry.begin(0);
  for(int i=0;i<48;i++)registry.ensure("M"+i,OBJ_LABEL);
  registry.finish();Finds.Clear();DrawChartObjectRegistry.registryTick+=8000;
  Cost=2499;registry.refreshExistingObjects(true);Expect("M0,M1,M2");
  DrawChartObjectRegistry.registryTick+=1000;Cost=0;
  registry.refreshExistingObjects(true);Expect("M3,M4,M5,M6");

  registry.clear();registry.begin(0);Cost=0;DrawChartObjectRegistry.registryTick=1000;
  registry.ensure("recent",OBJ_LABEL);registry.setAuditPriority(true);
  registry.ensure("old",OBJ_LABEL);registry.setAuditPriority(false);
  registry.finish();Finds.Clear();Cost=100000;
  DrawChartObjectRegistry.registryTick=31000;registry.refreshPrioritizedObjects(0);Expect("recent");
  Cost=0;DrawChartObjectRegistry.registryTick=33000;registry.refreshPrioritizedObjects(0);Expect("");
  DrawChartObjectRegistry.registryTick=34000;registry.refreshPrioritizedObjects(0);Expect("");
  DrawChartObjectRegistry.registryTick=37000;registry.refreshPrioritizedObjects(0);Expect("");
  DrawChartObjectRegistry.registryTick=41000;registry.refreshPrioritizedObjects(0);Expect("recent");
  DrawChartObjectRegistry.registryTick=61000;Cost=20000;registry.refreshPrioritizedObjects(0);Expect("recent");
  DrawChartObjectRegistry.registryTick=65999;Cost=0;registry.refreshPrioritizedObjects(0);Expect("");
  DrawChartObjectRegistry.registryTick=66000;registry.refreshPrioritizedObjects(0);Expect("old");

  // Stable markers keep a bounded fallback sweep when deletion events are available.
  foreach(bool subscribed in new[]{false,true}){
   DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(subscribed);
   registry.clear();registry.begin(0);Cost=0;DrawChartObjectRegistry.registryTick=1000;
   for(int i=0;i<4;i++){registry.ensure("Event"+i,OBJ_LABEL);registry.setAuditPriority(i<2);}
   registry.finish();Finds.Clear();
   DrawChartObjectRegistry.markerRecentChecks=DrawChartObjectRegistry.markerHistoryChecks=0;
   DrawChartObjectRegistry.markerMissing=0;
   for(int step=1;step<=18;step++){
    DrawChartObjectRegistry.registryTick+=10000;
    registry.refreshPrioritizedObjects(0);
   }
   // With notifications each recent marker is checked at 30, 60 and 180 seconds.
   Check(Finds.Count==(subscribed?8:42),"fallback sweep count "+Finds.Count);
   Check(DrawChartObjectRegistry.markerRecentChecks==(subscribed?6:36)
       && DrawChartObjectRegistry.markerHistoryChecks==(subscribed?2:6),"recent/history checks");
   Finds.Clear();ObjectDelete(0,"Event2");DrawChartObjectRegistry.registryTick+=90000;
   Check(registry.refreshPrioritizedObjects(0),"missed deletion event recovered");Finds.Clear();
   Check(DrawChartObjectRegistry.markerMissing==1,"one fallback recovery");
  }
  var sweep=new DrawChartObjectRegistry.DrawObjectAuditSchedule();
  sweep.reset();
  Check(sweep.begin(2,11000,true,true,0),"start full sweep");
  for(int index=sweep.nextIndex();index>=0;index=sweep.nextIndex())
    Check(!sweep.isDue(index,11000,1000,index==0,1),"fresh");
  Check(!sweep.begin(2,30999,true,true,0),"skip the entire scan until earliest deadline");
  Check(sweep.begin(2,31000,true,true,0),"resume at earliest deadline");
  Check(sweep.begin(2,100,true,true,0),"rewind");
  for(int index=sweep.nextIndex();index>=0;index=sweep.nextIndex())sweep.isDue(index,100,100,false,1);
  sweep.invalidateDeadline();
  Check(sweep.begin(2,31000,true,true,0,false),"priority change cancels wait");
  for(int index=sweep.nextIndex();index>=0;index=sweep.nextIndex())sweep.isDue(index,31000,31000,false,1);
  Check(sweep.begin(2,35000,true,true,0),"partial sweep must not cache a deadline");
  DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(false);

  // Each chart skips a different second, without blocking a delayed or rewound timer.
  registry.clear();registry.begin(0);Cost=0;DrawChartObjectRegistry.registryTick=1000;
  for(int i=0;i<4;i++){registry.ensure("T"+i,OBJ_LABEL);registry.setAuditPriority(i==3,100+i);}
  registry.finish();Finds.Clear();
  DrawChartObjectRegistry.registryTick=24000;registry.refreshPrioritizedObjects(1);Expect("T3");
  DrawChartObjectRegistry.registryTick=61000;registry.refreshPrioritizedObjects(1,101,102);Expect("T1,T2");
  foreach(ulong delay in new ulong[]{5000,20000}){
   registry.clear();registry.begin(0);DrawChartObjectRegistry.registryTick=1000;
   for(int i=0;i<40;i++){registry.ensure("Delay"+i,OBJ_LABEL);registry.setAuditPriority(true);}
   registry.finish();Finds.Clear();Cost=delay;DrawChartObjectRegistry.registryTick=31000;
   registry.refreshPrioritizedObjects(0);Check(Finds.Count==1,"time budget stops queries");Finds.Clear();
   Cost=0;DrawChartObjectRegistry.registryTick=36000;
   registry.refreshPrioritizedObjects(0);Check(Finds.Count==(delay==20000?2:4),"bounded restart");Finds.Clear();
   DrawChartObjectRegistry.registryTick=41000;
   registry.refreshPrioritizedObjects(0);Check(Finds.Count==4,"half load");Finds.Clear();
   DrawChartObjectRegistry.registryTick=51000;
   registry.refreshPrioritizedObjects(0);Check(Finds.Count==8,"full recovery");Finds.Clear();
  }
  DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(true);
  foreach(ulong delay in new ulong[]{5000,20000}){
   registry.clear();registry.begin(0);DrawChartObjectRegistry.registryTick=1000;
   for(int i=0;i<40;i++){registry.ensure("Watch"+i,OBJ_LABEL);registry.setAuditPriority(true);}
   registry.finish();Finds.Clear();Cost=delay;DrawChartObjectRegistry.registryTick=31000;
   registry.refreshPrioritizedObjects(0);Check(Finds.Count==1,"notified budget");Finds.Clear();
   Cost=0;DrawChartObjectRegistry.registryTick=36000;
   registry.refreshPrioritizedObjects(0);Check(Finds.Count==(delay==20000?1:2),"notified recovery");Finds.Clear();
   DrawChartObjectRegistry.registryTick=51000;
   registry.refreshPrioritizedObjects(0);Check(Finds.Count==8,"full recovery");Finds.Clear();
  }
  DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(false);
  for(long id=1;id<=3;id++){
   registry.clear();registry.begin(0);DrawChartObjectRegistry.registryTick=1000;
   for(int i=0;i<4;i++){registry.ensure("P"+i,OBJ_LABEL);registry.setAuditPriority(i<2);}
   registry.finish();Finds.Clear();Cost=6000;
   DrawChartObjectRegistry.registryTick=63000;
   registry.refreshPrioritizedObjects(id);Expect("P1");
   DrawChartObjectRegistry.registryTick=64000;
   registry.refreshPrioritizedObjects(id);Expect(id==1?"":"P2");
   DrawChartObjectRegistry.registryTick=67000;
   registry.refreshPrioritizedObjects(id);Expect(id==1?"P2":"P0");
   DrawChartObjectRegistry.registryTick=1;
   registry.refreshPrioritizedObjects(id);Check(Finds.Count==1,"rewind resumes");Finds.Clear();
  }
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_name_index_work_counts_existing_entries_moved(self):
        registry = registry_fixture().replace('class DrawChartObjectNameIndex {', 'public class DrawChartObjectNameIndex {')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + API + registry + r'''
public class Fixture : MqlApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var index=new DrawChartObjectRegistry.DrawChartObjectNameIndex();
  string[] names={"C","B","A","D"};
  var counts=DrawChartObjectRegistry.totals.checkDetails;
  int rebuilds=DrawChartObjectRegistry.nameIndexRebuilds,moves=DrawChartObjectRegistry.nameIndexMoves;
  for(int i=0;i<names.Length;i++)Check(index.insert(names,i),"insert");
  Check(counts[rebuilds]==0 && counts[moves]==3,"only shifted entries count");
  index.clear();
  Check(index.find(names,"A")==2 && index.find(names,"B")==1,"rebuild then reuse");
  Check(counts[rebuilds]==1 && counts[moves]==6,"one rebuild and three further shifts");
  DrawChartObjectRegistry.active=false;
  index.clear();
  Check(index.find(names,"D")==3 && counts[rebuilds]==1 && counts[moves]==6,"diagnostics disabled");
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_draw_order_lookup_and_resync(self):
        api = API.replace('return String.CompareOrdinal(left,right);',
                          'Comparisons++;return String.CompareOrdinal(left,right);')
        api = api.replace('public class MqlApi {', 'public class MqlApi { public static int Comparisons;')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + api + registry_fixture() + r'''
public class Fixture : MqlApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var registry=new DrawChartObjectRegistry(true);registry.begin(0,true);
  var names=Enumerable.Range(0,1024).Select(i=>"Cell"+i).ToArray();
  foreach(string name in names)Check(registry.ensure(name,OBJ_LABEL),"create");
  Check(Comparisons<=names.Length*10,"one binary search per registration");
  Check(registry.finish() && registry.show(),"initial generation");

  Comparisons=0;registry.begin(0);registry.setStablePanel(true);
  for(int i=0;i<names.Length;i++){
   if(i%2==0){Check(registry.ensure(names[i],OBJ_LABEL),"row");}
   else{Check(registry.retainPanelObject(names[i],false,0),"fixed cell");}
  }
  Check(registry.finish() && Comparisons==0,"same order skips all index searches");

  registry.begin(0);registry.setStablePanel(true);
  Check(registry.ensure(names[4],OBJ_LABEL) && Comparisons>0,"reorder falls back to index");
  Check(registry.containsName(names[80]),"independent lookup");
  Comparisons=0;
  Check(registry.retainPanelObject(names[5],false,0) && Comparisons==0,"resume after reorder");
  Check(registry.ensure(names[0],OBJ_LABEL),"backward movement");
  Check(registry.ensure("Inserted",OBJ_LABEL),"new name");
  Check(registry.finish() && Objects.Count==4 && !Objects.ContainsKey(names[3]),"compact skipped names");

  registry.begin(0);registry.setStablePanel(true);Comparisons=0;
  foreach(string name in new[]{names[0],names[4],names[5],"Inserted"}){
   Check(registry.retainPanelObject(name,false,0),"compacted order");
  }
  Check(Comparisons==0,"compacted order needs no index rebuild");
  Check(!registry.retainPanelObject("missing",false,0) && Comparisons>0,"unknown after final index");
  Check(registry.finish() && Objects.Count==4,"retain does not recreate missing names");
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_integer_property_order_and_recreation(self):
        registry = registry_fixture().replace(
            'public class DrawChartObjectProperties {',
            'public class DrawChartObjectProperties { public static int Comparisons; '
            'static bool Different(int left,int right){Comparisons++;return left!=right;}')
        registry = registry.replace('this.integerProperties[slot] != fromProperty',
                                    'Different(this.integerProperties[slot],fromProperty)')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + API + registry + r'''
public class Fixture : MqlApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var registry=new DrawChartObjectRegistry(true);
  int[] props={OBJPROP_CORNER,OBJPROP_ANCHOR,OBJPROP_XDISTANCE,OBJPROP_YDISTANCE,OBJPROP_COLOR,
               OBJPROP_FONTSIZE,OBJPROP_BACK,OBJPROP_SELECTABLE,OBJPROP_HIDDEN,OBJPROP_ZORDER};
  for(int pass=0;pass<2;pass++){
   registry.begin(0);ResetCounts();DrawChartObjectProperties.Comparisons=0;
   for(int i=0;i<1024;i++){
    string name="L"+i;
    Check(registry.ensure(name,OBJ_LABEL),"label");
    foreach(int prop in props)Check(registry.setInteger(name,prop,prop+i),"integer");
   }
   Check(registry.finish(),"finish");
   if(pass==1){
    Check(DrawChartObjectProperties.Comparisons==1024*props.Length,"one comparison per property");
    Check(SetIntegerCalls==0 && !registry.hasChanges(),"same order, no writes");
   }
  }
  registry.begin(0);Check(registry.ensure("L0",OBJ_LABEL),"reorder");
  foreach(int prop in props.Reverse())Check(registry.setInteger("L0",prop,prop),"reversed order");
  Check(SetIntegerCalls==0,"reordered properties unchanged");
  Check(registry.setInteger("L0",OBJPROP_COLOR,42) && registry.setInteger("L0",OBJPROP_COLOR,42)
        && SetIntegerCalls==1 && Objects["L0"].numbers[OBJPROP_COLOR]==42,"change once");
  Check(registry.ensure("L0",OBJ_LABEL),"repeat label");DrawChartObjectProperties.Comparisons=0;
  foreach(int prop in new[]{OBJPROP_STATE,OBJPROP_TIMEFRAMES,OBJPROP_STATE,OBJPROP_TIMEFRAMES}){
   Check(registry.setInteger("L0",prop,0),"uncached integer");
  }
  Check(SetIntegerCalls==5 && registry.setInteger("L0",props[0],props[0])
        && DrawChartObjectProperties.Comparisons==1,"uncached writes leave expected slot intact");
  FailSetName="L0";FailSetProperty=OBJPROP_ANCHOR;
  Check(!registry.setInteger("L0",OBJPROP_ANCHOR,12),"write failure");
  FailSetName="";Check(registry.ensure("L0",OBJ_LABEL) && registry.setInteger("L0",OBJPROP_ANCHOR,12)
        && Objects["L0"].numbers[OBJPROP_ANCHOR]==12,"retry failed write");
  Objects.Remove("L0");registry.invalidateObject("L0");ResetCounts();
  Check(registry.ensure("L0",OBJ_LABEL) && registry.setInteger("L0",OBJPROP_ANCHOR,12)
        && CreatedCount==1 && SetIntegerCalls==1,"recreation clears cached values");
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_search_order_compaction_and_failure_recovery(self):
        api = API.replace('return String.CompareOrdinal(left,right);',
                          'Comparisons++;return String.CompareOrdinal(left,right);')
        api = api.replace('Array.Resize(ref values,length);return length;',
                          'if(typeof(T)==FailArrayType){FailArrayType=null;return -1;}Array.Resize(ref values,length);return length;')
        api = api.replace('DeleteCalls++;bool removed=',
                          'DeleteCalls++;if(name==FailDeleteName)return false;bool removed=')
        api = api.replace('public class MqlApi {',
                          'public class MqlApi { public static int Comparisons;public static Type FailArrayType;public static string FailDeleteName="";')
        registry_source = registry_fixture().replace(
            'int old=values.Length;Array.Resize(ref values,length);',
            'if(FailArrayType==typeof(DrawChartObjectProperties)){FailArrayType=null;return -1;}'
            'int old=values.Length;Array.Resize(ref values,length);')
        registry_source = registry_source.replace('public static ulong registryTick=1000;',
            'public static ulong registryTick=1000; public bool Aligned(int count){'
            'return names.Length==count && used.Length==count && properties.Length==count;}')
        source = ('using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'
                  + api + registry_source + r'''
public class Fixture : MqlApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var registry=new DrawChartObjectRegistry(true);registry.begin(0,true);
  var names=Enumerable.Range(0,1024).Select(i=>"Cell"+i).ToArray();var random=new Random(388);
  for(int i=names.Length-1;i>0;i--){int j=random.Next(i+1);string name=names[i];names[i]=names[j];names[j]=name;}
  for(int i=0;i<names.Length;i++){
   Check(registry.ensure(names[i],OBJ_LABEL),"create");
   Check(registry.setString(names[i],OBJPROP_TEXT,"value"+i),"text");
  }
  Check(Events.Where(value=>value.StartsWith("create:")).SequenceEqual(names.Select(name=>"create:"+name)),"creation order unchanged");
  Check(registry.finish(),"initial finish");ResetCounts();Check(registry.show(),"show");
  Check(Events.SequenceEqual(names.Select(name=>"show:"+name)),"publication order unchanged");
  registry.begin(0);ResetCounts();
  for(int i=0;i<names.Length;i++){
   Comparisons=0;Check(registry.ensure(names[i],OBJ_LABEL) && Comparisons<=11,"bounded lookup");
   Check(registry.findName(names[i])==i,"lookup returns creation position");
   Check(registry.setString(names[i],OBJPROP_TEXT,"value"+i),"unchanged property");
  }
  Check(CreateCalls==0 && SetStringCalls==0,"properties reused");
  Comparisons=0;Check(registry.findName("missing")==-1 && Comparisons<=11,"bounded miss");
  registry.finish();registry.begin(0);
  var retained=new List<string>();
  for(int i=0;i<names.Length;i+=3){registry.ensure(names[i],OBJ_LABEL);retained.Add(names[i]);}
  var counts=DrawChartObjectRegistry.totals.checkDetails;
  int rebuilds=DrawChartObjectRegistry.nameIndexRebuilds,moves=DrawChartObjectRegistry.nameIndexMoves;
  counts[moves]=0;Comparisons=0;
  FailDeleteName=names[5];Check(!registry.finish(),"delete failure reported");
  retained.Insert(2,names[5]);FailDeleteName="";
  Check(Comparisons==0 && counts[moves]==(ulong)retained.Count,"one pass over retained indices without sorting");
  Check(registry.findName(names[5])==2 && Comparisons<=9,"failed deletion still has a bounded lookup");
  Check(registry.findName(names[1])==-1 && counts[rebuilds]==0,"removed name absent without rebuilding");
  registry.begin(0);ResetCounts();
  for(int i=0;i<retained.Count;i++){
   Check(registry.ensure(retained[i],OBJ_LABEL) && registry.findName(retained[i])==i,"remapped creation position");
   Check(registry.setString(retained[i],OBJPROP_TEXT,"value"+Array.IndexOf(names,retained[i])),"compacted property");
  }
  Check(CreateCalls==0 && SetStringCalls==0,"compaction keeps properties with names");
  FailArrayType=typeof(int);
  Check(registry.finish() && FailArrayType==typeof(int),"no map allocation without deletions");
  registry.begin(0);registry.ensure(names[0],OBJ_LABEL);
  Check(registry.finish() && FailArrayType==null && registry.Aligned(1),"map allocation failure keeps primary arrays");
  FailArrayType=typeof(int);
  Check(registry.ensure(names[0],OBJ_LABEL) && FailArrayType==typeof(int),"sequential lookup skips rebuild");
  Check(registry.findName(names[0])==0 && FailArrayType==null,"index rebuild failure uses linear lookup");
  Check(registry.findName(names[0])==0,"index rebuild recovery");
  FailArrayType=typeof(int);Check(registry.ensure("New",OBJ_LABEL),"index insert failure still draws");
  Check(registry.findName("New")==1,"new name included after recovery");
  foreach(Type type in new[]{typeof(string),typeof(bool),typeof(DrawChartObjectProperties)}){
   FailArrayType=type;Check(!registry.ensure("Allocation",OBJ_LABEL) && FailArrayType==null,"primary allocation failure "+type);
   Check(registry.Aligned(2) && registry.findName("Allocation")==-1 && registry.findName("New")==1,
         "allocation rollback preserves all arrays and index");
  }
  Check(registry.ensure("Allocation",OBJ_LABEL),"primary allocation retry");
  FailName="Failed";Check(!registry.ensure("Failed",OBJ_LABEL),"creation fails");FailName="";
  int position=registry.findName("Failed");Check(position==3 && registry.ensure("Failed",OBJ_LABEL) && registry.findName("Failed")==position,"creation retry no duplicate");
  Objects.Remove("New");Check(registry.ensure("New",OBJ_LABEL),"external deletion recreated");
  ResetCounts();registry.setString("New",OBJPROP_TEXT,"restored");Check(SetStringCalls==1,"recreated properties reset");
  registry.clear();Check(registry.isEmpty() && registry.findName("New")==-1,"clear releases index");
  registry.begin(1,true);Check(registry.ensure("Restart",OBJ_LABEL) && registry.findName("Restart")==0,"restart begins fresh");
  registry.finish();registry.begin(1);registry.finish();Check(registry.isEmpty() && registry.findName("Restart")==-1,"remove all");
  return "OK";
 }
}
''')
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
