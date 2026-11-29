"""Execute production filter and list-selection logic with C# API adapters.

MT5 rendering/events and database reads are not simulated by these tests.
"""
import unittest

from test_elliot_history_readiness import ROOT, class_fixture, method, run_csharp, syntax

DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliotAlertHistory'
API = r'''
using System;
public class MqlApi {
 public const int ALERT_HISTORY_SELECTED=0;
 public static string IntegerToString(int value){return value.ToString();}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count){Array.Resize(ref values,count);return count;}
}
public class Wave {public string wave="";}
public class Marker {
 public long alertId;
 public string side,correctionStatus;
 public int isEntry;
 public Wave[] waves=new Wave[7];
 public Marker(long id,string side,int entry,string wave,string correction){
  alertId=id;this.side=side;isEntry=entry;correctionStatus=correction;
  for(int i=0;i<7;i++)waves[i]=new Wave();
  waves[6].wave=wave;
 }
}
public class Snapshot {public bool cleared;public void clear(){cleared=true;}}
public class AlertList {public void focus(int index){}}
'''


def fixture():
    production = class_fixture(
        (DIRECTORY / 'ZigZagElliotAlertHistoryFilter.mqh').read_text(encoding='utf-8-sig'),
        'ZigZagElliotAlertHistoryFilter')
    apply_filter = syntax(method(
        (DIRECTORY / 'ZigZagElliotAlertHistoryController.mqh').read_text(encoding='utf-8-sig'),
        'applyFilter'))
    return API + production + r'''
public class Controller : MqlApi {
 public AlertList alertList=null;
 public ZigZagElliotAlertHistoryFilter filter=new ZigZagElliotAlertHistoryFilter();
 public Marker[] allMarkers=new Marker[0],markers=new Marker[0];
 public long[] alertIds=new long[0];
 public int selectedIndex=-1,view=2,renderCount;
 public bool panelReopen,snapshotLoaded=true,historyPending=true;
 public string historyMessage="old",loadError="",navigationMessage="";
 public Snapshot snapshot=new Snapshot();
 public void select(int index){selectedIndex=index;snapshotLoaded=true;loadError="";}
 public void render(){renderCount++;}
 public void applyFilter(long fromPreviousId){
''' + apply_filter + '\n}\n}\n'


class AlertHistoryFilterTests(unittest.TestCase):
    def test_direct_selection_and_option_labels_do_not_cycle(self):
        tests = r'''
public class CheckOptions {
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 public static string Run(){
  var filter=new ZigZagElliotAlertHistoryFilter();
  string[] actions={"FilterSide","FilterEntry","FilterWave","FilterCorrection"};
  int[] counts={3,3,5,4};
  for(int i=0;i<actions.Length;i++){
   string action=actions[i];
   Check(filter.getOptionCount(action)==counts[i],"option count");
   Check(filter.selectOption(action,counts[i]-1),"direct jump to last");
   string selected=filter.getLabel(action);
   for(int j=0;j<counts[i];j++)
    Check(filter.getLabel(action,j)!="","all labels available");
   Check(filter.getSelectedIndex(action)==counts[i]-1 && filter.getLabel(action)==selected,
     "drawing options preserves selection");
   Check(filter.selectOption(action,counts[i]-1) && filter.getLabel(action)==selected,
     "same option does not cycle");
   Check(!filter.selectOption(action,-1) && !filter.selectOption(action,counts[i]),"bounds");
   Check(filter.getSelectedIndex(action)==counts[i]-1,"invalid option leaves state");
  }
  Check(!filter.selectOption("Refresh",0),"unknown action");
  Check(filter.getOptionCount("Refresh")==0 && filter.getSelectedIndex("Refresh")==-1,"unknown metadata");
  filter.selectOption("FilterSide",1);filter.selectOption("FilterEntry",1);
  filter.selectOption("FilterWave",3);filter.selectOption("FilterCorrection",1);
  Check(filter.matches("BUY",1,"5","APPLIED"),"four directly selected conditions");
  Check(!filter.matches("BUY",1,"3","APPLIED"),"direct fifth wave excludes third");
  filter.selectOption("FilterWave",0);
  Check(filter.matches("BUY",1,"3","APPLIED"),"clear only wave");
  Check(!filter.matches("SELL",1,"3","APPLIED"),"other conditions preserved");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture() + tests, '[CheckOptions]::Run()'))

    def test_conditions_cycles_unknowns_and_conjunction(self):
        tests = r'''
public class CheckFilter {
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 public static string Run(){
  var filter=new ZigZagElliotAlertHistoryFilter();
  Check(filter.matches("",-1,"",""),"all preserves incomplete rows");
  Check(!filter.change("Refresh"),"unrelated event");
  filter.reset(true);
  Check(filter.matches("BUY",1,"1","NONE"),"initial entry true");
  Check(!filter.matches("BUY",0,"1","NONE"),"entry rejects false");
  filter.change("FilterEntry");
  Check(filter.matches("SELL",0,"3","APPLIED"),"entry false");
  Check(!filter.matches("SELL",-1,"3","APPLIED"),"invalid entry is not false");
  filter.change("FilterClear");
  filter.change("FilterSide");filter.change("FilterEntry");
  filter.change("FilterWave");filter.change("FilterCorrection");
  Check(filter.matches("BUY",1,"1","APPLIED"),"all four match");
  Check(!filter.matches("SELL",1,"1","APPLIED"),"AND direction");
  Check(!filter.matches("BUY",0,"1","APPLIED"),"AND entry");
  Check(!filter.matches("BUY",1,"3","APPLIED"),"AND wave");
  Check(!filter.matches("BUY",1,"1","NONE"),"AND correction");
  filter.change("FilterClear");filter.change("FilterWave");
  foreach(string wave in new[]{"1","3","5"}){
   Check(filter.matches("BUY",0,wave,"APPLIED"),"selected corrected wave "+wave);
   Check(filter.matches("BUY",0,wave,"NONE"),"selected original wave "+wave);
   Check(!filter.matches("BUY",0,wave,"UNRECORDED"),"unknown adopted analysis");
   Check(!filter.matches("BUY",0,"","NONE"),"missing wave");
   filter.change("FilterWave");
  }
  Check(filter.matches("BUY",1,"3","UNRECORDED"),"old original not adopted");
  Check(filter.matches("BUY",1,"3","INCOMPLETE"),"incomplete not adopted");
  Check(filter.matches("BUY",1,"","APPLIED"),"missing adopted wave unknown");
  foreach(string wave in new[]{"1","2","3","4","5","a"})
   Check(!filter.matches("BUY",1,wave,"NONE"),"known wave not unknown "+wave);
  filter.change("FilterWave");
  Check(filter.matches("BUY",1,"2","NONE"),"wave cycle returns all");
  filter.change("FilterCorrection");filter.change("FilterCorrection");
  Check(filter.matches("SELL",0,"3","NONE"),"correction none");
  Check(!filter.matches("SELL",0,"3","UNRECORDED"),"unknown not none");
  filter.change("FilterCorrection");
  Check(filter.matches("SELL",0,"3","INCOMPLETE"),"correction unknown");
  Check(!filter.matches("SELL",0,"3","APPLIED"),"applied not unknown");
  filter.change("FilterClear");
  foreach(string action in new[]{"FilterSide","FilterEntry","FilterWave","FilterCorrection"}){
   Check(!filter.isActive(action),"reset "+action);
   Check(filter.getLabel(action).Contains("すべて"),"all label "+action);
  }
  filter.change("FilterSide");filter.change("FilterSide");
  Check(filter.matches("SELL",0,"5","NONE"),"side SELL");
  Check(!filter.matches("BUY",0,"5","NONE"),"side rejects BUY");
  filter.change("FilterSide");
  Check(!filter.isActive("FilterSide"),"side wrap");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture() + tests, '[CheckFilter]::Run()'))

    def test_selection_count_zero_results_and_recovery(self):
        tests = r'''
public class CheckSelection {
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 public static string Run(){
  var controller=new Controller();
  controller.allMarkers=new[]{new Marker(10,"BUY",1,"1","NONE"),
   new Marker(11,"SELL",0,"5","APPLIED"),new Marker(12,"BUY",1,"3","APPLIED"),
   new Marker(13,"BUY",0,"","UNRECORDED")};
  controller.applyFilter(12);
  Check(controller.selectedIndex==2 && controller.alertIds.Length==4,"initial selection");
  controller.filter.change("FilterSide");controller.applyFilter(12);
  Check(controller.selectedIndex==1 && controller.alertIds.Length==3,"preserve ID after index changes");
  Check(controller.markers[1].alertId==12 && controller.alertIds[1]==12,"markers and navigation synchronized");
  controller.filter.change("FilterWave");controller.applyFilter(12);
  Check(controller.selectedIndex==0 && controller.alertIds[0]==10,"removed selection chooses first");
  controller.filter.change("FilterCorrection");controller.applyFilter(10);
  Check(controller.alertIds.Length==0 && controller.markers.Length==0,"zero result clears lists");
  Check(controller.selectedIndex==-1 && !controller.snapshotLoaded && !controller.historyPending,
    "zero result disables old selection and pending history");
  Check(controller.snapshot.cleared && controller.renderCount==1,"zero result clears snapshot and renders");
  Check(controller.loadError.Contains("絞り込み"),"zero result explanation");
  controller.filter.change("FilterClear");controller.applyFilter(0);
  Check(controller.selectedIndex==0 && controller.alertIds.Length==4 && controller.loadError=="",
    "clear recovers all including unknown row");
  controller.allMarkers=new Marker[0];controller.loadError="database failed";
  controller.applyFilter(0);
  Check(controller.loadError=="database failed","preserve DB error");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture() + tests, '[CheckSelection]::Run()'))


if __name__ == '__main__':
    unittest.main()
