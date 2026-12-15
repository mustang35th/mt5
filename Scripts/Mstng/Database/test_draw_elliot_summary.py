"""Check the original summary table independently of the shared wave panel."""
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp


DRAW = ROOT / "Include/Mstng/Draw"


class SummaryTests(unittest.TestCase):
    def test_lazy_columns_and_visibility(self):
        source = (DRAW / "DrawElliot.mqh").read_text(encoding="utf-8-sig")
        ctor = method(source, "DrawElliot")
        self.assertNotIn("addDrawPropertiesElliotList(", ctor)
        self.assertNotIn("prepareColumns(", ctor)
        self.assertIn("this.simpleDisplay = fromSimpleDisplay;", ctor)
        self.assertIn("this.prepareColumns();", method(source, "isVisible"))
        self.assertIn("this.prepareColumns();", method(source, "setPipeAll"))
        fixture = r"""
using System;
using System.Collections.Generic;
public class Fixture {
 bool simpleDisplay;
 class Columns : List<int> {public int Total(){return Count;}}
 Columns drawPropertiesElliotList=new Columns();
 void addDrawPropertiesElliotList(bool visible,int width){drawPropertiesElliotList.Add(visible?width:-width);}
 void prepareColumns(){""" + method(source, "prepareColumns") + r"""}
 public string Run(){
  foreach(bool simple in new[]{true,false}){
   simpleDisplay=simple;drawPropertiesElliotList.Clear();
   prepareColumns();prepareColumns();
   int[] expected={90,110,110,160,-70,50,50,50,90,90,-90,-90,120};
   if(drawPropertiesElliotList.Count!=13)throw new Exception("column count");
   for(int i=0;i<13;i++){
    if(simple && i>=5 && i<=9)expected[i]*=-1;
    if(drawPropertiesElliotList[i]!=expected[i])throw new Exception("slot "+i);
   }
  }
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
