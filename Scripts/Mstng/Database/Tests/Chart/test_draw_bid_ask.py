"""Exercise the production quote labels against simulated ticks and chart objects."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import layer_order_fixture, method, run_csharp
from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class


class QuoteTests(unittest.TestCase):
    def test_redraw_and_shutdown(self):
        draw = (DIRECTORY.parents[1] / 'Draw/Draw.mqh').read_text(encoding='utf-8-sig')
        chart = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        redraw = method(draw, "drawAll")
        self.assertIn("this.prepareTemporaryObjects(fromOptions.infoVisible);", redraw)
        cleanup = method(draw, "prepareTemporaryObjects")
        self.assertIn("ObjectsDeleteAll(0, Constant::PREFIX, 0, -1)", cleanup)
        self.assertNotIn("clearBidAskLabels", cleanup)
        self.assertNotIn("invalidateBidAskLabels", redraw)
        self.assertNotIn("clearBidAskLabels", redraw)
        self.assertIn("this.draw.clearBidAskLabels();", method(chart, "destroy"))
        self.assertIn("this.bidAskDraw.clear();", method(draw, "clearBidAskLabels"))

    def test_price_cache_and_repair(self):
        path = DIRECTORY.parents[1] / 'Draw/Info/DrawBidAsk.mqh'
        from Chart.test_draw_chart_info import label_states
        from Common.test_m5_observation_history_reader import draw_sync_policy_fixture
        body = csharp_class(path, 'DrawBidAsk').replace('::', '.').replace('&from', 'from')
        body = body.replace('BidAskDrawTiming *', 'BidAskDrawTiming ').replace('NULL', 'null')
        body = body.replace('DrawAuditBudget.find(0, objectName, periodic)', 'ObjectFind(0, objectName)')
        timing = csharp_class(path.with_name('BidAskDrawTiming.mqh'), 'BidAskDrawTiming')
        timing = re.sub(r'^    (ulong|int) (\w+);', r'    public \1 \2;', timing, flags=re.M)
        body = body.replace('ENUM_ANCHOR_POINT', 'int').replace('color ', 'int ')
        body = re.sub(r'(\w+) (\w+)\[(\d+)\];', r'\1[] \2=new \1[\3];', body)
        body = body.replace('MqlTick tick;', 'MqlTick tick=new MqlTick();')
        # Avoid the simulated chart dictionary Api.labels in the C# fixture.
        body = re.sub(r"\blabels\b", "labelStates", body)
        fixture = r"""
using System;
using System.Collections.Generic;
using System.Globalization;
public class Api {
 public const int auditOtherDeferred=1;
 public static bool blocked,background,notified;
 public class DrawObjectAuditSchedule {public static bool hasDeleteEvents(){return notified;}}
 public struct DrawAuditBudget {public bool allow(ulong now,int part){return !blocked;}}
 public class DrawChartActivity {public static bool isBackground(){return background;} public static bool minimized(){return false;}}
 public class MarketContext { public int digits=2;public string symbolName="A"; }
 public class MqlTick { public double bid,ask; }
 public class Constant { public const string PREFIX="P",PREFIX_FIXED="F"; }
 public const string quotePrefix="FZigZagElliotBidAsk-";
 public class RateUtil {
  public static int calls;
  public static bool noPoint;
  public static double getDiffPips(double bid,double ask,MarketContext market){
   calls++;if(noPoint)return 0;return ask-bid;
  }
 }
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
 public bool available=true,failAsk,failCreate;
 public double ask=105;
 public Dictionary<string,string> labels=new Dictionary<string,string>();
 public Dictionary<string,int> colors=new Dictionary<string,int>(),positions=new Dictionary<string,int>();
 protected ulong GetTickCount64(){return now;}
 protected bool SymbolInfoTick(string symbol,MqlTick tick){tick.ask=ask;tick.bid=100;return available;}
 protected string DoubleToString(double value,int digits){formats++;return value.ToString("F"+digits,CultureInfo.InvariantCulture);}
 public int cleanups;
 public bool failCleanup;
 protected int ObjectsDeleteAll(int id,string prefix,int window,int type){
  cleanups++;
  if(failCleanup)return -1;
  if(id!=0 || window!=0 || (type!=OBJ_LABEL && type!=-1))throw new Exception("scope");
  int count=0;
  foreach(string name in new List<string>(labels.Keys)){
   if(name.StartsWith(prefix)){labels.Remove(name);count++;}
  }
  return count;
 }
 protected int ObjectFind(int id,string name){findCalls++;return labels.ContainsKey(name)?0:-1;}
 protected bool ObjectCreate(int id,string name,params int[] args){if(failCreate)return false;labels.Add(name,"");return true;}
 protected bool ObjectSetInteger(int id,string name,int prop,int value){
  writes++;if(prop==OBJPROP_COLOR)colors[name]=value;if(prop==OBJPROP_XDISTANCE)positions[name]=value;return true;
 }
 protected bool ObjectSetString(int id,string name,int prop,string value){
  writes++;if(prop==OBJPROP_TEXT){if(failAsk && name==quotePrefix+"Ask")return false;labels[name]=value;}return true;
 }
}
""" + draw_sync_policy_fixture() + label_states(path) + timing + body + r"""
public class Fixture : DrawBidAsk {
 void Check(bool value,string name){if(!value)throw new Exception(name);}
 public string Run(){
  var market=new MarketContext();
  var detail=new BidAskDrawTiming();detail.begin();
  draw(market,300,"font",detail);
  Check(DrawLayerOrder.take(),"initial order");
  Check(detail.tickUs==1 && detail.findUs==6 && detail.createUs==6 && detail.textUs==3 &&
        detail.setUs==6 && detail.total()>0,"initial timings");
  detail.keepPeak();detail.begin();
  Check(labels.Count==6 && labels[quotePrefix+"Ask"]=="105.00" && labels[quotePrefix+"Bid"]=="100.00" &&
    labels[quotePrefix+"Spread"]=="5.0" && colors[quotePrefix+"Spread"]==clrSilver,"initial");
  writes=0;now=1999;draw(market,300,"font",detail);
  Check(detail.skipped==6 && detail.textHits==0 && RateUtil.calls==1 && detail.finds==0 && detail.setUs==0,"reuse details");
  Check(detail.takeLog()=="1,3,6,6,6,6,6,0,0" && detail.takeLog()=="","retain peak once");
  ulong before=micros;draw(market,300,"font");Check(micros==before,"disabled timing");
  Check(findCalls==6 && writes==0 && formats==3,"unchanged");
  Check(!DrawLayerOrder.take(),"stable order");
  labels.Remove(quotePrefix+"Bid");now=10999;draw(market,300,"font");
  Check(findCalls==6,"no early periodic check");
  now=11000;draw(market,300,"font");
  Check(DrawLayerOrder.take(),"bid repair restores order");
  Check(labels[quotePrefix+"Bid"]=="100.00" && findCalls==7,"periodic repair");
  for(int i=0;i<5;i++){now+=1000;draw(market,300,"font");}
  Check(findCalls==12,"accelerated sweep after missing label");
  failAsk=true;ask=106;draw(market,300,"font");
  Check(labels[quotePrefix+"Ask"]=="105.00" && colors[quotePrefix+"Spread"]==clrOrange && colors[quotePrefix+"SpreadTitle"]==clrOrange,"failed write");
  failAsk=false;draw(market,300,"font");Check(labels[quotePrefix+"Ask"]=="106.00","retry");
  market.symbolName="B";formats=0;draw(market,300,"font");Check(formats==3,"symbol");
  market.digits=3;draw(market,300,"font");Check(labels[quotePrefix+"Bid"]=="100.000","digits");
  available=false;draw(market,300,"font");
  Check(labels[quotePrefix+"Ask"]=="" && labels[quotePrefix+"Bid"]=="" && labels[quotePrefix+"Spread"]=="","missing tick");
  available=true;invalidate();draw(market,310,"font");
  Check(positions[quotePrefix+"Bid"]==290 && labels[quotePrefix+"Bid"]=="100.000","restore");
  int previous=findCalls;writes=0;RateUtil.calls=0;
  for(int i=0;i<600;i++){now+=100;draw(market,310,"font");}
  Check(findCalls-previous==6 && writes==0 && RateUtil.calls==6,"six checks per minute");
  detail.begin();now+=10000;draw(market,310,"font",detail);
  Check(detail.skipped==6 && detail.textHits==3 && detail.finds==1,"scheduled check");
  labels.Clear();now+=9000;
  for(int i=1;i<=6;i++){
   previous=findCalls;now+=1000;draw(market,310,"font");
   Check(findCalls==previous+1 && labels.Count==i,"round robin repair");
  }
  previous=findCalls;now+=1000;draw(market,310,"font");
  Check(findCalls==previous,"repair ends after one sweep");
  now+=60000;draw(market,310,"font");
  Check(findCalls==previous+1,"no catch-up burst");
  previous=findCalls;writes=0;
  labels.Add("PAsk","legacy");
  ObjectsDeleteAll(0,Constant.PREFIX,0,-1);draw(market,310,"font");
  Check(labels.Count==6 && !labels.ContainsKey("PAsk") && findCalls==previous && writes==0,"full redraw");
  draw(market,320,"font");
  Check(positions[quotePrefix+"Bid"]==300,"move");
  writes=0;draw(market,320,"other");
  Check(writes>0,"font change");
  labels.Add("FZigZagElliotInfoBid","unrelated");
  cleanups=0;failCleanup=true;clear();
  Check(labels.Count==7,"failed cleanup");
  failCleanup=false;clear();clear();
  Check(cleanups==2 && labels.Count==1 && labels.ContainsKey("FZigZagElliotInfoBid"),"owned cleanup");
  draw(market,320,"other");Check(labels.Count==7,"rebuild");
  labels.Remove(quotePrefix+"AskTitle");invalidate();failCreate=true;draw(market,320,"other");
  Check(labels.Count==6,"failed title creation");
  failCreate=false;draw(market,320,"other");
  Check(labels[quotePrefix+"AskTitle"]=="A:","same price title retry");
  RateUtil.noPoint=true;ask=107;draw(market,320,"other");
  Check(labels[quotePrefix+"Spread"]=="0.0","no point");
  RateUtil.noPoint=false;draw(market,320,"other");
  Check(labels[quotePrefix+"Spread"]=="7.0","point retry");
  available=false;draw(market,320,"other");available=true;draw(market,320,"other");
  Check(labels[quotePrefix+"Ask"]=="107.000","same price tick recovery");
  var live=new DrawBidAsk();live.setTimerChecks(true);
  Check(!live.isTimerCheckDue(),"no checks before initial draw");
  live.now=1000;live.draw(market,300,"font");previous=live.findCalls;
  live.labels.Remove(quotePrefix+"Ask");live.now=11000;
  for(int i=0;i<100;i++){live.draw(market,300,"font");}
  Check(live.findCalls==previous && live.isTimerCheckDue(),"ticks never consume the timer check");
  live.draw(market,300,"font",null,true);
  Check(live.findCalls==previous+1 && live.labels.ContainsKey(quotePrefix+"Ask") && !live.isTimerCheckDue(),"timer repairs selected label");
  live.now+=1000;live.ask=109;live.draw(market,300,"font");
  Check(live.isTimerCheckDue() && live.labels[quotePrefix+"Ask"]=="109.000","tick still updates price during fast sweep");
  var bg=new DrawBidAsk();bg.setTimerChecks(true);bg.draw(market,300,"font");
  background=true;bg.now+=10000;Check(!bg.isTimerCheckDue(),"background spacing");
  bg.now+=20000;blocked=true;previous=bg.findCalls;bg.draw(market,300,"font",null,true);
  Check(bg.findCalls==previous && bg.isTimerCheckDue(),"budget preserves outstanding check");
  bg.labels.Remove(quotePrefix+"Bid");bg.noticeDeletion(quotePrefix+"Bid");bg.draw(market,300,"font");
  Check(bg.labels.ContainsKey(quotePrefix+"Bid"),"deletion bypasses budget");
  blocked=background=false;bg.draw(market,300,"font",null,true);
  Check(!bg.isTimerCheckDue(),"deferred check resumes");
  notified=true;var normal=new DrawBidAsk();normal.setTimerChecks(true);normal.draw(market,300,"font");
  normal.now+=29999;Check(!normal.isTimerCheckDue(),"subscribed foreground delay");
  normal.now++;Check(normal.isTimerCheckDue(),"subscribed foreground backup");
  background=true;normal.now+=89999;Check(!normal.isTimerCheckDue(),"subscribed background delay");
  normal.labels.Remove(quotePrefix+"Ask");normal.noticeDeletion(quotePrefix+"Ask");
  Check(normal.isTimerCheckDue(),"deletion before periodic backup");
  normal.draw(market,300,"font");Check(normal.labels.ContainsKey(quotePrefix+"Ask"),"notification restores price");
  normal.now++;Check(normal.isTimerCheckDue(),"two minute backup");
  background=notified=false;
  live.clear();Check(!live.isTimerCheckDue(),"release disables repair");
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(fixture + layer_order_fixture(), "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
