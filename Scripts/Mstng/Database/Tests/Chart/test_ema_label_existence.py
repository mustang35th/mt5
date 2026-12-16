"""Run actual EMA label updates with a controlled clock and failed writes."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class EmaLabelExistenceTests(unittest.TestCase):
    def test_refresh_and_label_retry_join_the_chart_batch(self):
        source = (ROOT / 'Include/Mstng/Indicator/Ema200Indicator.mqh').read_text(encoding='utf-8-sig')
        update = method(source, 'update')
        self.assertNotIn('ChartRedraw(', update)
        self.assertEqual(update.count('DrawChartRedrawBatch::request(0);'), 2)

    def test_staggered_checks_and_retry(self):
        source = (ROOT / 'Include/Mstng/Indicator/Ema200Indicator.mqh').read_text(encoding='utf-8-sig')
        body = method(source, 'updateLabel').replace('::', '.')
        fixture = r'''
using System;
using System.Collections.Generic;
public class DrawChartTextContext {}
public class DrawChartTextBounds {public static bool fitTime(long time,double price,string text,string face,int size,int width,bool clamp,DrawChartTextContext context){return true;}}
public class Fixture {
 const int OBJ_TEXT=1,OBJPROP_FONT=2,OBJPROP_FONTSIZE=3,OBJPROP_BACK=4,OBJPROP_SELECTABLE=5,OBJPROP_ANCHOR=6,ANCHOR_LEFT=7,OBJPROP_TEXT=8,OBJPROP_TOOLTIP=9,OBJPROP_COLOR=10;
 bool[] labelReady=new bool[5];ulong[] lastLabelCheckTicks=new ulong[5];long[] labelTimes=new long[5];double[] labelPrices=new double[5];string[] labelTexts=new string[5];int[] labelColors=new int[5];
 int[] timeFrames={0,1,2,3,4};string labelFontFace="Arial";int labelFontSize=10,reservedRightWidth;
 static ulong now=1000;static int finds,creates;static bool failSet,failCreate,failMove;
 static HashSet<string> objects=new HashSet<string>();static Dictionary<string,string> tooltips=new Dictionary<string,string>();
 static ulong GetTickCount64(){return now;}
 static int ObjectFind(long chart,string name){finds++;return objects.Contains(name)?0:-1;}
 static bool ObjectCreate(long chart,string name,int type,int window,long time,double price){creates++;if(failCreate)return false;objects.Add(name);return true;}
 static bool ObjectSetString(long chart,string name,int property,string value){if(failSet||!objects.Contains(name))return false;if(property==OBJPROP_TOOLTIP)tooltips[name]=value;return true;}
 static bool ObjectSetInteger(long chart,string name,int property,object value){return !failSet && objects.Contains(name);}
 static bool ObjectMove(long chart,string name,int point,long time,double price){return !failMove && objects.Contains(name);}
 string getLabelObjectName(int frame){return "EMA"+frame;}
 string getLabelTooltip(int frame,double price){return "EMA200 "+frame+" "+price;}
 bool deleteLabel(int index){labelReady[index]=false;objects.Remove(getLabelObjectName(index));return true;}
 bool updateLabel(int fromLineIndex,long fromTime,double fromPrice,string fromText,int fromColor,DrawChartTextContext fromContext){
''' + body + r'''
 }
 bool Draw(int index,string text="H1 150.123",double price=150.123){return updateLabel(index,100,price,text,20,new DrawChartTextContext());}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var test=new Fixture();test.reservedRightWidth=0;
  Check(test.Draw(0)&&test.Draw(1)&&finds==2,"initial checks");
  for(int i=0;i<20;i++){test.Draw(0);test.Draw(1);}Check(finds==2,"unchanged updates skip checks");
  now=6000;test.Draw(0);test.Draw(1);Check(finds==3,"first label due");
  now=6250;test.Draw(0);test.Draw(1);Check(finds==4,"second label due");
  objects.Remove("EMA0");test.Draw(0);Check(!objects.Contains("EMA0"),"external deletion deferred");
  now=11000;Check(test.Draw(0)&&objects.Contains("EMA0"),"periodic restore");
  failSet=true;Check(!test.Draw(0,"H1 150.124",150.124),"failed text write");failSet=false;int before=finds;
  Check(test.Draw(0,"H1 150.124",150.124)&&finds==before+1&&tooltips["EMA0"].Contains("150.124"),"retry checks and updates tooltip");
  failMove=true;Check(!test.Draw(0,"H1 150.125",150.125),"failed move");failMove=false;before=finds;
  Check(test.Draw(0,"H1 150.125",150.125)&&finds==before+1,"move failure checks next update");
  test.deleteLabel(0);failCreate=true;Check(!test.Draw(0),"create failure");failCreate=false;Check(test.Draw(0),"create retry");
  now=1;before=finds;test.Draw(0);test.Draw(1);Check(finds==before+2,"rollback checks");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
