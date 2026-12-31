"""Exercise the ZigZagElliot day-range drawing code against a simulated chart."""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import layer_order_fixture, ROOT, run_csharp
from Common.test_zigzag_elliot_diagnostics import csharp_class


DRAW = ROOT / "Include/Mstng/Draw"
FILE = DRAW / "Chart/DrawTodayRangeLines.mqh"


class TodayRangeTests(unittest.TestCase):
    def test_draw_and_cleanup_use_the_same_rate_and_object_namespace(self):
        draw = (DRAW / "Draw.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.todayLines.draw(this.elliotAll.marketContext, this.elliotAll.todayRate,", draw)
        self.assertRegex(draw, r"this\.chartInfo\.clear\(\);\s*this\.todayLines\.reset\(\);")
        labels = (DRAW / "Info/DrawInfoLabels.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('Constant::PREFIX_FIXED + "ZigZagElliotInfo"', labels)
        source = FILE.read_text(encoding="utf-8-sig")
        self.assertIn('Constant::PREFIX_FIXED + "ZigZagElliotInfoDayRange"', source)
        self.assertNotRegex(source, r"\b(iHigh|iLow|CopyRates|ChartRedraw)\(")

    def test_chart_updates(self):
        code = csharp_class(FILE, "DrawTodayRangeLines").replace("::", ".").replace("&from", "from")
        code = re.sub(r"\b(datetime|ENUM_TIMEFRAMES|ENUM_ANCHOR_POINT|color)\b", "int", code)
        code = re.sub(r"TodayRangeLineState (high|low);", r"TodayRangeLineState \1=new TodayRangeLineState();", code)
        source = FILE.read_text(encoding="utf-8-sig")
        state = source.split("struct TodayRangeLineState {", 1)[1].split("};", 1)[0]
        state = state.replace("const ", "").replace(") const {", ") {").replace("datetime ", "int ")
        state = re.sub(r"^    (?=(?:bool|int|double|string|void) )", "    public ", state, flags=re.M)
        fixture = r"""
using System;
using System.Collections.Generic;
using System.Globalization;
public class Api {
 public const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_M30=30,PERIOD_H1=60,PERIOD_H4=240,PERIOD_D1=1440;
 public const int clrLightSkyBlue=11,clrLightPink=12,ANCHOR_RIGHT_LOWER=13,ANCHOR_RIGHT_UPPER=14;
 public const int OBJ_TREND=1,OBJ_TEXT=2,OBJPROP_TOOLTIP=3,OBJPROP_COLOR=4,OBJPROP_RAY_LEFT=5,OBJPROP_RAY_RIGHT=6,
  OBJPROP_STYLE=7,OBJPROP_WIDTH=8,OBJPROP_TEXT=9,OBJPROP_BACK=10,OBJPROP_SELECTABLE=11,OBJPROP_HIDDEN=12,
  OBJPROP_ANCHOR=13,OBJPROP_FONTSIZE=14,STYLE_DASH=15;
 public const double EMPTY_VALUE=double.MaxValue;
 public const int todayStartUs=0,todayStartMaxUs=1,todayCheckUs=2,todayCheckMaxUs=3,todayApplyUs=4,todayApplyMaxUs=5;
 public static ulong micros;
 public static ulong GetMicrosecondCount(){return ++micros;}
 public class DrawWorkload {
  public static ulong[] parts=new ulong[6];
  public static void recordStatus(int total,int peak,ulong elapsed){parts[total]+=elapsed;parts[peak]=Math.Max(parts[peak],elapsed);}
 }
 public class Constant {public const string PREFIX_FIXED="fixed-";}
 public class TodayRangeLineState {""" + state + r"""}
 public class MarketContext {public string symbolName="USDJPY";public int timeFrame=5;public double pip=0.01;}
 public class TodayRate {public double high=157.850,low=156.997,bid=157.525;public string highLabel="157.850",lowLabel="156.997";}
 public class RateUtil {public static double pipsToPrice(double value,MarketContext market){return value*market.pip;}}
 public class Util {public static bool isStrategyTester(){return false;}}
 public class DrawChartActivity {public static bool back;public static bool isBackground(){return back;}}
 public class DrawSyncTiming {
  public static bool slow;
  public static int deferred;
  public static bool waitReached(ulong limit){return slow && limit==20000;}
  public static void recordSyncDeferral(){deferred++;}
  public static int findObject(int id,string name){return objects.ContainsKey(name)?0:-1;}}
 public class Item {
  public int start,end,kind;public double price,other;
  public Dictionary<int,int> props=new Dictionary<int,int>();
  public Dictionary<int,string> text=new Dictionary<int,string>();
 }
 public static Dictionary<string,Item> objects=new Dictionary<string,Item>();
 public static int day=86400,creates,moves,reads,writes;
 public static ulong now=1;
 public static bool fail;
 public ulong GetTickCount64(){return now;}
 public bool MathIsValidNumber(double n){return !double.IsNaN(n) && !double.IsInfinity(n);}
 public double MathAbs(double n){return Math.Abs(n);}
 public string DoubleToString(double n,int digits){return n.ToString("F"+digits,CultureInfo.InvariantCulture);}
 public int PeriodSeconds(int period){return period*60;}
 public int iTime(string symbol,int period,int bar){
  if(period!=PERIOD_D1 || bar!=0)throw new Exception("day source");reads++;return day;
 }
 public int ObjectsDeleteAll(int id,string prefix,int window,int type){
  foreach(var name in new List<string>(objects.Keys))if(name.StartsWith(prefix))objects.Remove(name);
  return 0;
 }
 public bool ObjectCreate(int id,string key,int kind,int window,int time,double price,int end=0,double other=0){
  creates++;objects[key]=new Item{kind=kind,start=time,price=price,end=end,other=other};return true;
 }
 public bool ObjectMove(int id,string key,int n,int time,double price){
  moves++;if(fail)return false;
  if(n==0){objects[key].start=time;objects[key].price=price;}else{objects[key].end=time;objects[key].other=price;}
  return true;
 }
 public bool ObjectSetInteger(int id,string key,int field,int value){writes++;objects[key].props[field]=value;return true;}
 public bool ObjectSetInteger(int id,string key,int field,bool value){return ObjectSetInteger(id,key,field,value?1:0);}
 public bool ObjectSetString(int id,string key,int field,string value){writes++;objects[key].text[field]=value;return true;}
}
public class Test : Api {
 static void Check(bool ok,string name){if(!ok)throw new Exception(name);}
 public static string Run(){
  var view=new DrawTodayRangeLines();var market=new MarketContext();var rate=new TodayRate();
  const string prefix="fixed-ZigZagElliotInfoDayRange",h=prefix+"H",l=prefix+"L",hl=h+"Label",ll=l+"Label";
  objects["fixed-ZigZagElliotInfoHigh"]=new Item();
  int time=day+901;
  Action render=()=>view.draw(market,rate,time);
  Check(DrawLayerOrder.take() && !DrawLayerOrder.take(),"initial restore once");
  render();
  Check(DrawLayerOrder.reason=="frontToday" && DrawLayerOrder.take() && !DrawLayerOrder.take(),"day lines restore once");
  Check(creates==4 && objects.Count==5 && objects[h].kind==OBJ_TREND && objects[l].kind==OBJ_TREND,"objects");
  Check(objects[h].start==day && objects[h].end>day && objects[h].price==objects[h].other,"horizontal");
  Check(objects[h].props[OBJPROP_COLOR]==clrLightSkyBlue && objects[l].props[OBJPROP_COLOR]==clrLightPink,"colors");
  foreach(string line in new[]{h,l}){
   var props=objects[line].props;
   Check(props[OBJPROP_RAY_LEFT]==0 && props[OBJPROP_RAY_RIGHT]==1 && props[OBJPROP_STYLE]==STYLE_DASH
     && props[OBJPROP_WIDTH]==1 && props[OBJPROP_BACK]==1 && props[OBJPROP_SELECTABLE]==0,"line properties");
  }
  Check(objects[hl].text[OBJPROP_TEXT]=="H" && objects[ll].text[OBJPROP_TEXT]=="L" && objects[hl].start==day+900,"labels");
  string tip=objects[h].text[OBJPROP_TOOLTIP];
  Check(tip==objects[hl].text[OBJPROP_TOOLTIP] && tip.Contains("157.850") && tip.Contains("32.5 pips")
    && tip.Contains("85.3 pips") && objects[l].text[OBJPROP_TOOLTIP].Contains("52.8 pips"),"tooltip");
  Check(DrawWorkload.parts[0]==1 && DrawWorkload.parts[2]==1 && DrawWorkload.parts[4]==1,"daily timings");
  writes=0;render();Check(DrawWorkload.parts[4]==1,"no redundant writes");Check(reads==1 && writes==0 && creates==4 && moves==0,"no-op");
  rate.bid+=0.01;render();Check(writes==4 && moves==0 && creates==4,"bid only");
  rate.high=157.900;rate.highLabel="157.900";render();
  Check(reads==1 && moves==3 && objects[h].other==157.900 && objects[hl].price==157.900,"new high");
  time+=300;render();Check(reads==2 && moves==5 && creates==4,"label only");
  day+=86400;time+=86400;render();
  Check(objects[h].start==day && objects[l].start==day && creates==4,"rollover with identical prices");
  Check(!DrawLayerOrder.take(),"no restore on price changes");
  fail=true;rate.low-=0.1;render();fail=false;render();Check(objects[l].price==rate.low,"retry");
  Check(DrawLayerOrder.take(),"retry restores order");
  now+=10000;DrawChartActivity.back=true;render();
  Check(DrawWorkload.parts[2]==1,"background skips backup only");
  DrawChartActivity.back=false;DrawSyncTiming.slow=true;rate.low-=0.1;render();
  Check(objects[l].price==rate.low && DrawSyncTiming.deferred==1,"only inspection deferred");
  objects.Remove(hl);now+=1000;render();Check(objects.ContainsKey(hl),"repair even after another slow read");DrawSyncTiming.slow=false;
  Check(DrawLayerOrder.take(),"repair restores order");
  time=day-1;render();Check(objects.Count==1,"stale snapshot");
  time=day;render();rate.high=0;render();Check(objects.Count==1,"invalid quote");
  rate.high=1.07500;rate.low=1.07000;rate.bid=1.07125;market.pip=0.0001;
  foreach(int frame in new[]{1,5,15,30,60,240}){
   market.timeFrame=frame;render();Check(objects.Count==5 && objects[l].text[OBJPROP_TOOLTIP].Contains("12.5 pips"),"frames");
  }
  reads=0;
  foreach(int frame in new[]{1440,10080,43200}){
   market.timeFrame=frame;render();Check(objects.Count==1 && reads==0,"higher frame");
  }
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(fixture + code + layer_order_fixture(), "[Test]::Run()"))


if __name__ == "__main__":
    unittest.main()
