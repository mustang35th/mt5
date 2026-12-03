"""Verify production shutdown cleanup order and exact object ownership scope."""
import re
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp

DIRECTORY = ROOT / "Include/Mstng/Indicator/ZigZagElliot"


class ObjectCleanupTests(unittest.TestCase):
    def test_owned_objects_removed_without_expanding_prefix_or_subwindow(self):
        cleanup = (DIRECTORY / "ZigZagElliotObjectCleanup.mqh").read_text(encoding="utf-8-sig")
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
public class DatabaseAlertDisplayController {
 public static void cleanupOrphanedObjects(bool keep){if(keep)throw new Exception("shutdown cleanup must remove own orphaned alerts");Api.calls.Add("database:false");}
}
public class DrawZigZagElliotEntryLines {public static void clear(){Api.calls.Add("entry:clear");}}
public class DrawChartRedrawBatch {public static void request(){Api.calls.Add("redraw");}}
public class ZigZagElliotObjectCleanup : Api {
 public static void clear(){
''' + body + r'''
 }
}
public class Fixture : Api {
 void cleanupOrphanedObjects(){
''' + method(controller, "cleanupOrphanedObjects").replace("::", ".") + r'''
 }
 public string Run(){
  string[] expected={"database:false","entry:clear","prefix:owned-","prefix:zigzag-","prefix:wave-",
   "prefix:fixed-ZigZagElliotRound","prefix:fixed-ZigZagElliotInfo","prefix:fixed-ArrowMTF_3in3",
   "prefix:fixed-CurrencyStrengthPairRank","prefix:fixed-Ema200Label","prefix:fixed-JapanTimeAxis",
   "prefix:fixed-ZigZagElliotProcessingTime","prefix:fixed-TextMTF_3in3",
   "name:fixed-ElliotInfoButton","name:fixed-ElliotInfoModeButton","name:fixed-ElliotVerticalFitButton","redraw"};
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
        self.assertIn("OK", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
