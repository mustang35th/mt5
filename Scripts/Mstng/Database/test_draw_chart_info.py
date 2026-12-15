"""Regression checks for the ZigZagElliot chart information labels."""
import re
import unittest

from test_m5_observation_history_reader import ROOT, run_csharp
from test_zigzag_elliot_diagnostics import csharp_class


DRAW = ROOT / "Include/Mstng/Draw"


def production(name):
    body = csharp_class(DRAW / (name + ".mqh"), name)
    body = body.replace("&from", "from").replace("::", ".").replace("ENUM_ANCHOR_POINT", "int")
    body = re.sub(r"\bcolor\b", "int", body)
    return re.sub(r"(\w+) (\w+)\[(\w+)\];", r"\1[] \2=new \1[\3];", body)


def exercise(program, extra="", classes=()):
    source = (DRAW / "DrawInfoLabels.mqh").read_text(encoding="utf-8-sig")
    fields = re.search(r"enum ElliotInfoLabelIndex\s*\{([^}]+)\}", source)[1].split(",")
    slots = ",".join(f"{key.strip()}={i}" for i, key in enumerate(fields))
    fixture = r"""
using System;
using System.Collections.Generic;
public class Api {
 public const int """ + slots + r""";
 public const int ANCHOR_LEFT_UPPER=0,ANCHOR_RIGHT_UPPER=1,OBJ_LABEL=1,OBJPROP_CORNER=2,
  CORNER_RIGHT_UPPER=1,OBJPROP_ANCHOR=3,OBJPROP_FONT=4,OBJPROP_FONTSIZE=5,OBJPROP_XDISTANCE=6,
  OBJPROP_YDISTANCE=7,OBJPROP_COLOR=8,OBJPROP_TEXT=9,OBJPROP_TOOLTIP=10;
 public class Constant {public const string PREFIX_FIXED="fixed-";}
 public class DrawZigZagElliotInfoLayout {
  public static int getXDistance(int right,int offset){return right-offset;}
 }
 public const string prefix="fixed-ZigZagElliotInfo";
 public static ulong now=1000;
 public static int finds,writes;
 public static bool failText;
 public static string failDelete="";
 public static Dictionary<string,string> labels=new Dictionary<string,string>(),tips=new Dictionary<string,string>();
 public static Dictionary<string,int> positions=new Dictionary<string,int>(),colors=new Dictionary<string,int>();
 public ulong GetTickCount64(){return now;}
 public int ObjectFind(int id,string name){finds++;return labels.ContainsKey(name)?0:-1;}
 public bool ObjectDelete(int id,string name){return name!=failDelete && labels.Remove(name);}
 public void ObjectsDeleteAll(int id,string start,int window,int type){
  foreach(var name in new List<string>(labels.Keys))if(name.StartsWith(start))labels.Remove(name);
 }
 public bool ObjectCreate(int id,string name,params int[] args){labels.Add(name,"");return true;}
 public bool ObjectSetInteger(int id,string name,int prop,int value){
  writes++;if(prop==OBJPROP_XDISTANCE)positions[name]=value;if(prop==OBJPROP_COLOR)colors[name]=value;return true;
 }
 public bool ObjectSetString(int id,string name,int prop,string value){
  writes++;if(prop==OBJPROP_TEXT){if(failText)return false;labels[name]=value;}
  if(prop==OBJPROP_TOOLTIP)tips[name]=value;return true;
 }
 public void Check(bool ok,string name){if(!ok)throw new Exception(name);}
""" + extra + "}\n" + production("DrawInfoLabels") + "".join(production(name) for name in classes)
    fixture += r"""
public class Fixture:Api {
 DrawInfoLabels view=new DrawInfoLabels();
 public string Run(){
  view.configure(280,"font");
""" + program + r"""
  return "PASS";
 }
}"""
    return run_csharp(fixture, "(New-Object Fixture).Run()")


class ChartInfoTests(unittest.TestCase):
    def test_diff_updates_and_repair(self):
        self.assertIn("PASS", exercise(r"""
  string key=prefix+"execTime";
  Action<string> draw=text=>view.update(infoExecTime,"execTime",5,14,text,0,224,"tip",0,true);
  draw("a");Check(labels[key]=="a" && tips[key]=="tip" && finds==1,"initial");
  writes=0;now=5999;draw("a");Check(writes==0 && finds==1,"reuse");
  labels.Remove(key);now=6000;draw("a");Check(labels[key]=="a" && finds==2,"repair at 5s");
  failText=true;draw("b");failText=false;draw("b");
  Check(labels[key]=="b" && finds==3,"retry immediately");
  view.configure(310,"font");draw("b");Check(positions[key]==310,"move");
  now=1;labels.Remove(key);draw("b");Check(labels[key]=="b","clock reset");
  labels["fixed-other"]="untouched";view.clear();
  Check(labels.Count==1 && labels.ContainsKey("fixed-other"),"clear scope");
  draw("c");Check(labels[key]=="c","reset");
"""))

    def test_label_slots(self):
        source = (DRAW / "DrawInfoLabels.mqh").read_text(encoding="utf-8-sig")
        names = re.search(r"enum ElliotInfoLabelIndex\s*\{([^}]+)\}", source)[1]
        self.assertEqual([x.strip() for x in names.split(",")], [
            "infoJst", "infoServer", "infoExecTime", "infoSymbolPrefix",
            "infoHigh", "infoLow", "infoDiff", "infoDiffJpy", "infoTimeFrame",
            "infoHighTitle", "infoLowTitle", "infoDiffTitle", "infoDiffJpyTitle",
            "infoJstTitle", "infoServerTitle", "infoServerOffset", "infoSymbolBase",
            "infoSymbolQuote", "infoSymbolSuffix", "infoLabelCount",
        ])
        for field in ("infoLabelReady", "infoLabelTexts", "infoLabelTooltips"):
            self.assertIn(field + "[infoLabelCount]", source)
        source = (DRAW / "Draw.mqh").read_text(encoding="utf-8-sig")
        self.assertNotRegex(source, r"infoLabels\.update\(\d+")
        self.assertIn("{infoSymbolPrefix, infoSymbolBase, infoSymbolQuote, infoSymbolSuffix}", source)


if __name__ == "__main__":
    unittest.main()
