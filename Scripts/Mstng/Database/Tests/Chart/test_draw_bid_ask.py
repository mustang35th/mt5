"""Exercise the production quote labels against simulated ticks and chart objects."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import run_csharp
from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class


class QuoteTests(unittest.TestCase):
    def test_price_cache_and_repair(self):
        path = DIRECTORY.parents[1] / 'Draw/Info/DrawBidAsk.mqh'
        body = csharp_class(path, 'DrawBidAsk').replace('::', '.').replace('&from', 'from')
        body = body.replace('BidAskDrawTiming *', 'BidAskDrawTiming ').replace('NULL', 'null')
        timing = csharp_class(path.with_name('BidAskDrawTiming.mqh'), 'BidAskDrawTiming')
        timing = re.sub(r'^    (ulong|int) (\w+);', r'    public \1 \2;', timing, flags=re.M)
        body = body.replace('ENUM_ANCHOR_POINT', 'int').replace('color ', 'int ')
        body = re.sub(r'(\w+) (\w+)\[(\d+)\];', r'\1[] \2=new \1[\3];', body)
        body = body.replace('MqlTick tick;', 'MqlTick tick=new MqlTick();')
        fixture = r"""
using System;
using System.Collections.Generic;
using System.Globalization;
public class Api {
 public class MarketContext { public int digits=2;public string symbolName="A"; }
 public class MqlTick { public double bid,ask; }
 public class Constant { public const string PREFIX="P"; }
 public class RateUtil { public static double getDiffPips(double bid,double ask,MarketContext market){return ask-bid;} }
 public class DrawZigZagElliotInfoLayout {
  public static int getXDistance(int right,int offset){return right-offset;}
  public static int getPriceValueRightOffset(){return 20;}
  public static int getSecondaryTitleLeftOffset(){return 40;}
  public static int getSecondaryValueLeftOffset(){return 60;}
 }
 public const int clrNONE=-1,clrSilver=0,clrOrange=1,clrAqua=2,clrHotPink=3,ANCHOR_RIGHT_UPPER=1,
  ANCHOR_LEFT_UPPER=0,OBJ_LABEL=1,OBJPROP_CORNER=2,CORNER_RIGHT_UPPER=1,OBJPROP_ANCHOR=3,
  OBJPROP_FONT=4,OBJPROP_FONTSIZE=5,OBJPROP_XDISTANCE=6,OBJPROP_YDISTANCE=7,OBJPROP_COLOR=8,OBJPROP_TEXT=9;
 protected static ulong micros;
 protected static ulong GetMicrosecondCount(){return ++micros;}
 protected static string StringFormat(string template,params object[] args){return String.Join(",",args);}
 public ulong now=1000;
 public int findCalls,formats,writes;
 public bool available=true,failAsk;
 public double ask=105;
 public Dictionary<string,string> labels=new Dictionary<string,string>();
 public Dictionary<string,int> colors=new Dictionary<string,int>(),positions=new Dictionary<string,int>();
 protected ulong GetTickCount64(){return now;}
 protected bool SymbolInfoTick(string symbol,MqlTick tick){tick.ask=ask;tick.bid=100;return available;}
 protected string DoubleToString(double value,int digits){formats++;return value.ToString("F"+digits,CultureInfo.InvariantCulture);}
 protected int ObjectFind(int id,string name){findCalls++;return labels.ContainsKey(name)?0:-1;}
 protected bool ObjectCreate(int id,string name,params int[] args){labels.Add(name,"");return true;}
 protected bool ObjectSetInteger(int id,string name,int prop,int value){
  writes++;if(prop==OBJPROP_COLOR)colors[name]=value;if(prop==OBJPROP_XDISTANCE)positions[name]=value;return true;
 }
 protected bool ObjectSetString(int id,string name,int prop,string value){
  writes++;if(prop==OBJPROP_TEXT){if(failAsk && name=="PAsk")return false;labels[name]=value;}return true;
 }
}
""" + timing + body + r"""
public class Fixture : DrawBidAsk {
 void Check(bool value,string name){if(!value)throw new Exception(name);}
 public string Run(){
  var market=new MarketContext();
  var detail=new BidAskDrawTiming();detail.begin();
  draw(market,300,"font",detail);
  Check(detail.tickUs==1 && detail.findUs==6 && detail.createUs==6 && detail.textUs==3 &&
        detail.setUs==6 && detail.total()>0,"initial timings");
  detail.keepPeak();detail.begin();
  Check(labels.Count==6 && labels["PAsk"]=="105.00" && labels["PBid"]=="100.00" &&
    labels["PSpread"]=="5.0" && colors["PSpread"]==clrSilver,"initial");
  writes=0;now=1999;draw(market,300,"font",detail);
  Check(detail.skipped==6 && detail.textHits==3 && detail.finds==0 && detail.setUs==0,"reuse details");
  Check(detail.takeLog()=="1,3,6,6,6,6,6,0,0" && detail.takeLog()=="","retain peak once");
  ulong before=micros;draw(market,300,"font");Check(micros==before,"disabled timing");
  Check(findCalls==6 && writes==0 && formats==3,"unchanged");
  labels.Remove("PBid");now=2000;draw(market,300,"font");
  Check(labels["PBid"]=="100.00" && findCalls==7,"periodic repair");
  failAsk=true;ask=106;draw(market,300,"font");
  Check(labels["PAsk"]=="105.00" && colors["PSpread"]==clrOrange && colors["PSpreadTitle"]==clrOrange,"failed write");
  failAsk=false;draw(market,300,"font");Check(labels["PAsk"]=="106.00","retry");
  market.symbolName="B";formats=0;draw(market,300,"font");Check(formats==3,"symbol");
  market.digits=3;draw(market,300,"font");Check(labels["PBid"]=="100.000","digits");
  available=false;draw(market,300,"font");
  Check(labels["PAsk"]=="" && labels["PBid"]=="" && labels["PSpread"]=="","missing tick");
  available=true;invalidate();draw(market,310,"font");
  Check(positions["PBid"]==290 && labels["PBid"]=="100.000","restore");
  int previous=findCalls;writes=0;
  for(int i=0;i<600;i++){now+=100;draw(market,310,"font");}
  Check(findCalls-previous==60 && writes==0,"one check per second");
  labels.Clear();
  for(int i=1;i<=6;i++){
   previous=findCalls;now+=1000;draw(market,310,"font");
   Check(findCalls==previous+1 && labels.Count==i,"round robin repair");
  }
  previous=findCalls;now+=60000;draw(market,310,"font");
  Check(findCalls==previous+1,"no catch-up burst");
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
