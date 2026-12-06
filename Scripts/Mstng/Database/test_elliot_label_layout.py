"""Check that adding parent text preserves the original timeframe drawing order."""
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp

DRAW = ROOT / "Include/Mstng/Draw"


class ElliotLabelLayoutTests(unittest.TestCase):
    def test_production_draw_preserves_original_higher_to_current_order(self):
        source = (DRAW / "DrawElliot.mqh").read_text(encoding="utf-8-sig")
        body = method(source, "draw").replace("::", ".").replace("NULL", "null")
        body = body.replace("Elliot *elliot", "Elliot elliot")
        program = r'''
using System;using System.Collections.Generic;
public class Market {public int timeFrame=5;public string symbolName="USDJPY";}
public class Elliot {public int index;public Elliot(int value){index=value;}}
public class ElliotAll {
 public Market marketContext=new Market();public int missing=-1;
 public Elliot getElliot(int frame,int higher){return higher==missing ? null : new Elliot(higher);}
}
public class Logger {public void setMarketContext(Market context){}}
public class LogUtil {
 public static void printMethodStart(Logger logger,string method){}
 public static void printMethodEnd(Logger logger,string method,bool result){}
}
public class DrawWaveObjectCache {}
public class DrawChartTextBounds {public static bool shouldAdjustRightBoundary(string symbol,int frame){return true;}}
public class Fixture {
 public ElliotAll elliotAll;public DrawWaveObjectCache waveObjectCache;
 public bool clampVertical,adjustRightBoundary;public int layoutHigherTimeFrameDisplayCount,reservedRightWidth=100;
 public Logger logger=new Logger();public const string __FUNCTION__="draw";
 public List<string> events=new List<string>();
 public int getLayoutHigherTimeFrameDisplayCount(){return 3;}
 public void setLabel(){}public void setElliotTable(){}
 public static string IntegerToString(int value){return value.ToString();}
 public void setElliot(Elliot elliot,string name,int size,double up,double down,int lane){events.Add("wave"+elliot.index);}
 public bool parentInfoVisible;public int parentDisplayRange;
 public class Constant {public const string PREFIX="Legacy-";}
 public static void ObjectsDeleteAll(int chart,string prefix,int window,int type){}
 public void draw(ElliotAll fromElliotAll,bool fromIsElliotInfoVisible,bool fromClampVertical,
 DrawWaveObjectCache fromWaveObjectCache,bool fromParentInfoVisible,int fromParentDisplayRange){
''' + body + r'''
 }
 public static string Run(){
  var fixture=new Fixture();var all=new ElliotAll();
  fixture.draw(all,true,false,null,true,2);
  if(String.Join(",",fixture.events)!="wave3,wave2,wave1,wave0")throw new Exception("original higher-first order");
  fixture.events.Clear();fixture.draw(all,true,false,null,false,2);
  if(String.Join(",",fixture.events)!="wave3,wave2,wave1,wave0")throw new Exception("parent hidden preserves original order");
  fixture.events.Clear();all.missing=1;fixture.draw(all,true,false,null,true,2);
  if(String.Join(",",fixture.events)!="wave3,wave2,wave0")throw new Exception("missing timeframe keeps original order");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(program, "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
