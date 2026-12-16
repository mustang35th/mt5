"""Check the original summary table independently of the shared wave panel."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


DRAW = ROOT / "Include/Mstng/Draw"


class SummaryTests(unittest.TestCase):
    def test_lazy_columns_and_visibility(self):
        owner = (DRAW / "Wave/DrawElliot.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("summary(fromSimpleDisplay)", owner)
        self.assertIn("this.summary.drawHeader(this.drawProperties)", method(owner, "setLabel"))
        self.assertIn("this.summary.drawRow(elliot, objY, this.drawProperties)", owner)
        source = (DRAW / "Summary/DrawElliotSummary.mqh").read_text(encoding="utf-8-sig")
        ctor = method(source, "DrawElliotSummary")
        self.assertNotIn("addDrawPropertiesElliotList(", ctor)
        self.assertNotIn("prepareColumns(", ctor)
        self.assertIn("this.simpleDisplay = fromSimpleDisplay;", ctor)
        self.assertIn("this.prepareColumns();", method(source, "prepareLayout"))
        self.assertIn("this.prepareColumns();", method(source, "setPipeAll"))
        prepare = method(source, "prepareColumns").replace("i, this.columnWidths[i]", "i, ref this.columnWidths[i]")
        fixture = r"""
using System;
using System.Collections.Generic;
public class Fixture {
 const int COLMUN_ELLIOT=12,clrWhite=1;
 int[] columnXs=new int[13],columnWidths=new int[13];
 class ElliotTableLayout {
  public int[] columnXs=new int[5],columnWidths=new int[5],columnFontSizes=new int[5],columnYOffsets=new int[5];
  public bool[] columnVisible=new bool[5];public int originY;public string fontFace;
 }
 class Properties {public string elliotFontFace="font";public int elliotAlertSize=30;}
 Properties fromProperties=new Properties();
 class DrawUtil {
  public static List<int> pipes=new List<int>();
  public static void setLabel(string key,string face,int color,int size,string text,int left,int top){pipes.Add(left);}
 }
 string IntegerToString(int i){return i.ToString();}
 bool isVisible(int i,ref int width){width=Math.Abs(drawPropertiesElliotList[i]);return drawPropertiesElliotList[i]>0;}
 bool simpleDisplay;
 class Columns : List<int> {public int Total(){return Count;}}
 Columns drawPropertiesElliotList=new Columns();
 void addDrawPropertiesElliotList(bool visible,int width){drawPropertiesElliotList.Add(visible?width:-width);}
 void prepareColumns(){""" + prepare + r"""}
 void prepareLayout(ElliotTableLayout fromLayout,int fromTop,int fromSize,bool fromHeader){
""" + method(source, "prepareLayout") + r"""}
 void setPipeAll(string objectName,int objY){
""" + method(source, "setPipeAll").replace("::", ".") + r"""}
 public string Run(){
  foreach(bool simple in new[]{true,false}){
   simpleDisplay=simple;drawPropertiesElliotList.Clear();
   var header=new ElliotTableLayout();var row=new ElliotTableLayout();
   prepareLayout(header,10,20,true);prepareLayout(row,70,30,false);
   string xs=simple?"0,90,200,310,470":"0,90,200,310,800";
   if(String.Join(",",header.columnXs)!=xs || String.Join(",",row.columnXs)!=xs)throw new Exception("positions");
   if(header.columnFontSizes[0]!=14 || header.columnYOffsets[0]!=15 ||
      row.columnFontSizes[3]!=15 || row.columnYOffsets[3]!=10)throw new Exception("style");
   DrawUtil.pipes.Clear();setPipeAll("row",70);
   if(String.Join(",",DrawUtil.pipes)!=(simple?"75,185,295,455":"75,185,295,455,505,555,605,695,785"))
    throw new Exception("separators");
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
