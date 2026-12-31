"""Exercise actual Monitor object registry methods with recorded chart operations."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp

DRAW = ROOT / 'Include/Mstng/Draw/Monitor/DrawMonitorObjectRegistry.mqh'


class MonitorObjectSearchTests(unittest.TestCase):
    def test_sorted_search_preserves_creation_properties_and_retries(self):
        source = DRAW.read_text(encoding='utf-8-sig')
        signatures = {
            'ensureObject': 'int ensureObject(string fromSuffix, int fromType)',
            'findObject': 'int findObject(string fromObjectName)',
            'findObjectPosition': 'int findObjectPosition(string fromObjectName)',
            'removeHiddenButtons': 'bool removeHiddenButtons(string[] fromVisibleNames)',
            'removeObject': 'void removeObject(string fromObjectName)',
        }
        methods = ''
        for name, signature in signatures.items():
            body = method(source, name)
            body = re.sub(r'ArrayResize\((this\.\w+),', r'ArrayResize(ref \1,', body)
            body = re.sub(r"C'\d+,\d+,\d+'", '0', body)
            methods += 'public ' + signature + '{' + body + '}\n'
        constants = sorted(set(re.findall(r'\b(?:OBJ\w*|CORNER_LEFT_UPPER|BORDER_FLAT|ANCHOR_LEFT_UPPER)\b', methods)) | {'OBJ_BUTTON'})
        fixture = r'''
using System;
using System.Collections.Generic;
public struct DrawZigZagElliotMonitorObject {
 public string objectName,text,tooltip;
 public bool created;
 public long positionX,positionY,width,height,fontSize,foreground,background;
 public void reset(){
''' + method(source, 'reset') + r'''
 }
}
public class View {
 public DrawZigZagElliotMonitorObject[] objects=new DrawZigZagElliotMonitorObject[0];
 public string objectPrefix="Monitor:";public long chartId;
 public bool changed,rowDrawFailed,failResize,failCreate,failDelete;
 public int comparisons,createCalls,deleteCalls;
 public List<string> creationOrder=new List<string>();
 public HashSet<string> live=new HashSet<string>();
 public List<string> properties=new List<string>();
 static int ArraySize<T>(T[] array){return array.Length;}
 int ArrayResize<T>(ref T[] array,int size){if(failResize){failResize=false;return -1;}Array.Resize(ref array,size);return size;}
 int prefixChecks;
 int StringFind(string text,string prefix){prefixChecks++;return text.IndexOf(prefix,StringComparison.Ordinal);}
 public int checks {get{return prefixChecks;}}
 int StringCompare(string left,string right){comparisons++;return String.CompareOrdinal(left,right);}
 bool ObjectCreate(long chart,string name,int type,int window,int time,int price){
  createCalls++;if(failCreate){failCreate=false;return false;}live.Add(name);creationOrder.Add(name);return true;
 }
 bool ObjectDelete(long chart,string name){deleteCalls++;if(failDelete){failDelete=false;return false;}live.Remove(name);return true;}
 void ObjectSetInteger(long chart,string name,int property,object value){properties.Add(name+":"+property+":"+value);}
 void ObjectSetString(long chart,string name,int property,string value){properties.Add(name+":"+property+":"+value);}
''' + '\n'.join('public const int ' + name + '=' + str(i) + ';' for i, name in enumerate(constants)) + methods + r'''
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static void Sorted(View view){for(int i=1;i<view.objects.Length;i++)Check(String.CompareOrdinal(view.objects[i-1].objectName,view.objects[i].objectName)<0,"sorted and unique");}
 public static string Run(){
  var view=new View();Check(view.findObject("absent")==-1,"empty lookup");
  var names=new List<string>();var random=new Random(3819);
  for(int i=0;i<1024;i++)names.Add("Row"+i+"Column8");
  for(int i=names.Count-1;i>0;i--){int j=random.Next(i+1);string value=names[i];names[i]=names[j];names[j]=value;}
  for(int i=0;i<names.Count;i++){
   int index=view.ensureObject(names[i],View.OBJ_LABEL);
   Check(index>=0 && view.objects[index].objectName==view.objectPrefix+names[i],"correct insertion position");
   view.objects[index].positionX=i+100;view.objects[index].text="value"+i;
   Sorted(view);Check(view.creationOrder[i]==view.objectPrefix+names[i],"native creation order unchanged");
  }
  int propertyCount=view.properties.Count;
  for(int i=0;i<names.Count;i++){
   view.comparisons=0;int index=view.findObject(view.objectPrefix+names[i]);
   Check(index>=0 && view.comparisons<=11,"logarithmic successful search");
   Check(view.objects[index].positionX==i+100 && view.objects[index].text=="value"+i,"all shifted properties preserved");
   Check(view.ensureObject(names[i],View.OBJ_LABEL)==index,"reuse same object");
  }
  Check(view.createCalls==1024 && view.properties.Count==propertyCount,"unchanged objects skip native writes");
  foreach(string missing in new[]{"", "Monitor:Row500Column9","zzzz"}){
   view.comparisons=0;Check(view.findObject(missing)==-1 && view.comparisons<=11,"bounded unsuccessful search");
  }
  int removed=view.findObject(view.objectPrefix+names[50]);view.removeObject(view.objectPrefix+names[50]);
  Check(!view.objects[removed].created && view.findObject(view.objectPrefix+names[50])==removed,"deleted registration retained");
  view.removeObject(view.objectPrefix+names[50]);Check(view.deleteCalls==1,"repeated deletion skipped");
  Check(view.ensureObject(names[50],View.OBJ_LABEL)==removed && view.objects.Length==1024,"recreate same slot");
  Check(view.objects[removed].positionX==-1 && view.objects[removed].text=="未設定の描画値","recreation resets properties");
  view.failDelete=true;view.rowDrawFailed=false;view.removeObject(view.objectPrefix+names[50]);
  Check(view.rowDrawFailed && view.objects[removed].created,"delete failure remains created");
  view.rowDrawFailed=false;view.removeObject(view.objectPrefix+names[50]);Check(!view.rowDrawFailed && !view.objects[removed].created,"delete retry succeeds");
  view.failResize=true;view.rowDrawFailed=false;int count=view.objects.Length;
  Check(view.ensureObject("AAA",View.OBJ_BUTTON)==-1 && view.rowDrawFailed,"allocation failure reported");
  Check(view.objects.Length==count && view.findObject("Monitor:AAA")==-1,"allocation failure preserves registry");Sorted(view);
  view.rowDrawFailed=false;Check(view.ensureObject("AAA",View.OBJ_BUTTON)==0 && !view.rowDrawFailed,"allocation retry inserts first");
  view.failCreate=true;view.rowDrawFailed=false;
  Check(view.ensureObject("QQQ",View.OBJ_RECTANGLE_LABEL)==-1 && view.rowDrawFailed,"creation failure reported");
  int failed=view.findObject("Monitor:QQQ");Check(failed>=0 && !view.objects[failed].created,"failed creation retains registration");Sorted(view);
  count=view.objects.Length;Check(view.ensureObject("QQQ",View.OBJ_RECTANGLE_LABEL)==failed && view.objects.Length==count,"creation retry no duplicate");
  int calls=view.deleteCalls;view.removeObject("not owned");Check(view.deleteCalls==calls,"unowned deletion skipped");
  view.ensureObject("OpenA",View.OBJ_BUTTON);view.ensureObject("OpenB",View.OBJ_BUTTON);
  view.failDelete=true;
  Check(!view.removeHiddenButtons(new[]{"Monitor:OpenB"}) && view.live.Contains("Monitor:OpenA"),"retry hidden button");
  Check(view.removeHiddenButtons(new[]{"Monitor:OpenB"}) && !view.live.Contains("Monitor:OpenA"),"hidden removed");
  Check(view.live.Contains("Monitor:OpenB") && view.checks<=6,"only prefix range scanned");
  Check(view.removeHiddenButtons(new string[0]) && !view.live.Contains("Monitor:OpenB"),"zero height");
  Check(view.live.Contains("Monitor:QQQ") && view.live.Contains("Monitor:AAA"),"other objects untouched");
  view.objects=new DrawZigZagElliotMonitorObject[0];view.objectPrefix="New:";
  Check(view.findObject("Monitor:AAA")==-1 && view.ensureObject("Panel",View.OBJ_RECTANGLE_LABEL)==0,"fresh registry after destroy");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
