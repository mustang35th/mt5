"""Execute production line-cache methods with counted chart APIs and failures."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax
from Indicator.test_wave_object_cache import with_check_schedule

PATH = ROOT / 'Include/Mstng/Draw/Wave/ZigZag/DrawZigZagLineCache.mqh'


class ZigZagLineCacheTests(unittest.TestCase):
    def test_delta_updates_order_failures_and_cleanup(self):
        source = r'''
using System;
using System.Collections.Generic;
public class Constant {public const string PREFIX_FIXED="FixedMstng";}
public struct DrawZigZagLineValue {
 public string name,sourcePrefix;public int waveIndex,lineIndex;
 public long timeFrom,timeTo,sourceTimeFrom,sourceTimeTo;public double priceFrom,priceTo;
 public int lineColor,width;public bool valid,history;
}
public class Line {public long first,last;public double start,end;public Dictionary<int,long> props=new Dictionary<int,long>();}
public class Api {
 public const int OBJ_TREND=1,OBJPROP_COLOR=1,OBJPROP_STYLE=2,OBJPROP_WIDTH=3,OBJPROP_BACK=4,OBJPROP_RAY_RIGHT=5,STYLE_SOLID=0;
 public static Dictionary<string,Line> chart=new Dictionary<string,Line>();public static List<string> order=new List<string>();
 public static int creates,deletes,moves,sets,finds,bulk;public static ulong now=1,micros,findCost;
 public static ulong GetMicrosecondCount(){return micros;}
 public static void ArrayInitialize(int[] array,int value){for(int i=0;i<array.Length;i++)array[i]=value;}
 public static int resizes,updates,failAfter=-1;
 public static bool failCreate,failMove,failSet,failDelete,failResize,failRemove;
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count,int reserve=0){resizes++;if(failResize){failResize=false;return -1;}Array.Resize(ref values,count);return count;}
 public static bool ArrayRemove<T>(ref T[] values,int start,int count){
  if(failRemove){failRemove=false;return false;}
  if(start<0 || count<0 || start+count>values.Length)return false;
  Array.Copy(values,start+count,values,start,values.Length-start-count);
  Array.Resize(ref values,values.Length-count);return true;
 }
 public static void ArrayFree<T>(ref T[] values){values=new T[0];}
 public static ulong GetTickCount64(){return now;}
 public static int ObjectsDeleteAll(int id,string prefix,int window,int type){
  bulk++;var names=new List<string>(order);foreach(string name in names)if(name.StartsWith(prefix)){chart.Remove(name);order.Remove(name);}return 0;
 }
 public static int ObjectFind(int id,string name){finds++;micros+=findCost;return chart.ContainsKey(name)?0:-1;}
 public static bool ObjectDelete(int id,string name){deletes++;if(failDelete || (failAfter>=0 && failAfter--==0)){failDelete=false;return false;}order.Remove(name);return chart.Remove(name);}
 public static bool ObjectCreate(int id,string name,int type,int window,long first,double start,long last,double end){
  creates++;if(failCreate){failCreate=false;return false;}
  if(!chart.ContainsKey(name))order.Add(name);chart[name]=new Line{first=first,start=start,last=last,end=end};return true;
 }
 public static bool ObjectMove(int id,string name,int index,long time,double price){
  moves++;if(failMove){failMove=false;return false;}if(!chart.ContainsKey(name))return false;
  if(index==0){chart[name].first=time;chart[name].start=price;}else{chart[name].last=time;chart[name].end=price;}return true;
 }
 public static bool ObjectSetInteger(int id,string name,int property,object value){
  sets++;if(failSet){failSet=false;return false;}if(!chart.ContainsKey(name))return false;
  chart[name].props[property]=Convert.ToInt64(value);return true;
 }
 public static void ResetCounts(){creates=deletes=moves=sets=finds=bulk=resizes=updates=0;}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Cache : Api {
 public int zigZagDeletes,zigZagCreates,zigZagRebuilds;
 public DrawZigZagLineValue[] requested=new DrawZigZagLineValue[0],applied=new DrawZigZagLineValue[0];
 public bool requestFailed,initialized;public DrawObjectCheckSchedule checks=new DrawObjectCheckSchedule();public int requestedCount,previousCount;
'''
        text = PATH.read_text(encoding='utf-8-sig')
        for name, signature in (
            ('getPrefix', 'static string getPrefix()'),
            ('begin', 'void begin()'),
            ('reuse', 'bool reuse(string fromPrefix,int fromWaveIndex,int fromLineIndex,long fromTime,double fromPrice,long fromEndTime,double fromEndPrice,int fromColor,int fromWidth)'),
            ('add', 'void add(string fromName,long fromTime,double fromPrice,long fromEndTime,double fromEndPrice,int fromColor,int fromWidth,string fromPrefix="",int fromWaveIndex=0,int fromLineIndex=0,long fromSourceTime=0,long fromSourceEndTime=0)'),
            ('apply', 'bool apply(bool fromDeferCheck=false)'),
            ('needsRepair', 'bool needsRepair()'),
            ('clear', 'void clear()'),
            ('matchesSuffix', 'bool matchesSuffix(int fromStart,int fromCount,int fromRemoved)'),
            ('deleteRange', 'bool deleteRange(int fromStart,int fromEnd)'),
            ('sameLine', 'bool sameLine(DrawZigZagLineValue fromPrevious,DrawZigZagLineValue fromNext)'),
            ('create', 'bool create(DrawZigZagLineValue fromLine)'),
            ('update', 'bool update(DrawZigZagLineValue fromPrevious,DrawZigZagLineValue fromNext)'),
        ):
            body = syntax(method(text, name).replace("DrawSyncTiming::command", "").replace("DrawSyncTiming::findObject", "ObjectFind"))
            body = re.sub(r'Array(Resize|Free|Remove)\((this\.\w+)', r'Array\1(ref \2', body)
            body = re.sub(r'DrawWorkload\.recordCheck\((zigZag\w+)\);', r'\1++;', body)
            if name == 'update':
                body = 'updates++;' + body
            source += 'public ' + signature + '{' + body + '}\n'
        source += r'''
}
public class StringUtil {
 public static int padding;
 public static string zeroPadding(int index,int size){padding++;return index.ToString("D"+size);}
}
public class Point {public long barTime;public double rate;}
public class Context {public string symbolName="USDJPY";public int timeFrame=300;public double getPoint(){return 0.001;}}
public class Lines : Api {
 public Cache lines=new Cache();Context marketContext=new Context();
 long latestBar,datetimeCacheSourceTime,datetimeCacheResult;
 public bool datetimeMatched,endpointsResolved,linesApplied;
 long missingEndpointTime,endpointFirstBar;
 bool endpointHistoryEmpty;
 public int errors,historyChecks,lastError,shiftError=4401;
 public long firstBar;
 const int ERR_HISTORY_NOT_FOUND=4401,SERIES_FIRSTDATE=1,LOG_INFO=1;
 bool reuseUpper,datetimeCacheValid,datetimeCacheIsHigh;
 int barCount,datetimeCacheTimeFrame;double datetimeCacheRate;
 public int count=100,searches,highShift=9;public long latest=9000;public bool missing,gap;
 struct MqlRates {public double high,low;public long time;}
 MqlRates[] endpointRates=new MqlRates[0];
 public int copies,priceReads,timeReads,copyLimit=100,secondHigh=-1,lastStart,lastCount;
 public Point start=new Point{barTime=3000,rate=1},end=new Point{barTime=6000,rate=2};
 const int TIME_DATE=1,TIME_MINUTES=2,TIME_SECONDS=4;const string __FUNCTION__="method";
 Lines logger;
 public Lines(){logger=this;invalidateHistory();}
 void debug(string method,string text){}
 void error(string method,string text){errors++;}
 void setLevel(int level){}
 void setMarketContext(Context value){}
 void ResetLastError(){lastError=0;}
 int GetLastError(){return lastError;}
 long SeriesInfoInteger(string symbol,int frame,int property){historyChecks++;return firstBar;}
 string StringFormat(string format,params object[] args){return "";}
 string TimeToString(long time,int mode){return "";}
 int PeriodSeconds(int frame){return frame;}
 double MathAbs(double value){return Math.Abs(value);}
 int Bars(string symbol,int frame){return count;}
 int iBarShift(string symbol,int frame,long time,bool exact){
  searches++;
  if(missing || time<firstBar){lastError=shiftError;return -1;}
  return (int)((9000-time)/300);
 }
 long TimeAt(int shift){return shift==0?latest:9000-300*shift;}
 double HighAt(int shift){return shift==highShift || shift==secondHigh?end.rate:gap?0:3;}
 double LowAt(int shift){return shift==19?1:0.5;}
 long iTime(string symbol,int frame,int shift){timeReads++;return TimeAt(shift);}
 double iHigh(string symbol,int frame,int shift){priceReads++;return HighAt(shift);}
 double iLow(string symbol,int frame,int shift){priceReads++;return LowAt(shift);}
 int CopyRates(string symbol,int frame,int start,int size,ref MqlRates[] rates){
  copies++;lastStart=start;lastCount=size;
  if(copyLimit<0)return -1;
  int copied=Math.Min(size,copyLimit);
  Array.Resize(ref rates,copied);
  for(int i=0;i<copied;i++){
   int shift=start+copied-1-i;
   rates[i]=new MqlRates{time=TimeAt(shift),high=HighAt(shift),low=LowAt(shift)};
  }
  return copied;
 }
 int getLineColor(bool buy,bool upper){return (buy?1:2)+(upper?4:0);}
'''
        draw = PATH.with_name('DrawZigZag.mqh').read_text(encoding='utf-8-sig')
        base = (PATH.parents[2] / 'DrawBase.mqh').read_text(encoding='utf-8-sig')
        resolver = (PATH.parents[1] / 'ElliotEndpointTimeResolver.mqh').read_text(encoding='utf-8-sig')
        for file, name, signature in (
            (draw, 'invalidateHistory', 'void invalidateHistory()'),
            (draw, 'prepareUpperHistory', 'void prepareUpperHistory()'),
            (draw, 'requestLine', 'void requestLine(string fromPrefix,int fromWaveIndex,int fromLineIndex,Point fromStartPoint,Point fromEndPoint,int fromLineSize,bool fromUpper=false,int fromTimeFrame=0,bool fromDebug=false,string fromMethod="")'),
            (base, 'initializeMarketContext', 'void initializeMarketContext(Context fromMarketContext)'),
            (resolver, 'reset', 'void reset()'),
            (resolver, 'resolve', 'long resolve(Context fromContext,Lines fromLogger,string fromMethod,ref bool fromMatched,int fromTimeFrame,long fromDatetime,double fromRate,bool isBuy,bool isFrom)'),
            (resolver, 'recordMissingEndpoint', 'bool recordMissingEndpoint(Context fromContext,long fromDatetime)'),
            (base, 'isBuy', 'bool isBuy(double rateFrom,double rateTo)'),
            (resolver, 'isTargetHigh', 'bool isTargetHigh(bool isBuy,bool isFrom)'),
            (resolver, 'isSameRate', 'bool isSameRate(double leftPrice,double rightPrice,double fromPoint)'),
            (base, 'getDatetime', 'long getDatetime(int fromTimeFrame,long fromDatetime,double fromRate,bool isBuy,bool isFrom)'),
        ):
            body = re.sub(r'\bdatetime\b', 'long', syntax(method(file, name)))
            body = body.replace('ENUM_TIMEFRAMES ', 'int ').replace('color ', 'int ')
            body = body.replace('this.endpointResolver.', 'this.').replace('this.datetimeMatched, fromTimeFrame', 'ref this.datetimeMatched, fromTimeFrame')
            body = body.replace('required, this.endpointRates)', 'required, ref this.endpointRates)')
            source += 'public ' + signature + '{' + body + '}\n'
        source += r'''
 public bool Render(int index=0,int width=3){
  ResetCounts();StringUtil.padding=searches=0;initializeMarketContext(marketContext);
  lines.begin();prepareUpperHistory();
  requestLine("ZigZagM5",0,0,start,end,1);
  requestLine("ZigZagMainM5",0,0,start,end,2);
  requestLine("ZigZagM15",0,index,start,end,width,true,900);
  return lines.apply();
 }
}
public class Fixture : Api {
 static string Name(string value){return Cache.getPrefix()+value;}
 static bool Draw(Cache cache,string[] names,double end=2,int color=10,int width=1){
  cache.begin();foreach(string name in names)cache.add(name,100,1,200,end,color,width);return cache.apply();
 }
 static void Ordered(string[] names){Check(order.Count==names.Length,"object count");for(int i=0;i<names.Length;i++)Check(order[i]==Name(names[i]),"layer order");}
 static void CheckMiddleDeletion(){
  var cache=new Cache();var all=new string[100];
  for(int i=0;i<all.Length;i++)all[i]=(i<40?"detail":i<70?"main":"upper")+i;
  var remaining=new List<string>(all);remaining.RemoveAt(19);var one=remaining.ToArray();
  remaining.RemoveAt(19);var two=remaining.ToArray();
  Check(Draw(cache,all) && cache.zigZagCreates==100 && cache.zigZagRebuilds==0,"100 original lines");
  DrawLayerOrder.take();ResetCounts();
  Check(Draw(cache,one) && deletes==1 && creates+moves+sets+finds+updates==0,"remove only twentieth line");
  Check(cache.zigZagDeletes==1 && cache.zigZagCreates==100 && cache.zigZagRebuilds==0
        && !DrawLayerOrder.take(),"no suffix rebuild or front restoration");Ordered(one);
  ResetCounts();cache.begin();
  foreach(string name in two)cache.add(name,100,1,200,name=="upper99"?4:2,name=="main42"?11:10,1);
  Check(cache.apply(true) && deletes==1 && creates+finds==0 && moves==1 && sets==1 && updates==2,
        "deferred audit still updates retained lines");
  Check(chart[Name("upper99")].end==4 && chart[Name("main42")].props[OBJPROP_COLOR]==11,"retained values");Ordered(two);

  Check(Draw(cache,all),"restore before failed deletion");failAfter=1;ResetCounts();
  Check(!Draw(cache,two) && deletes==2 && !cache.applied[20].valid && cache.applied[19].valid,
        "partial deletion invalidates only the removed line");
  ResetCounts();Check(Draw(cache,two) && creates==0,"retry consecutive removal");Ordered(two);
  Check(Draw(cache,all),"restore before failed compaction");failRemove=true;
  Check(!Draw(cache,one) && cache.applied.Length==100 && !cache.applied[19].valid,"failed compaction");
  Check(Draw(cache,all),"restore original lines after compaction failure");Ordered(all);

  chart.Remove(Name("upper98"));order.Remove(Name("upper98"));
  DrawObjectCheckSchedule.noticeDeletion(Name("upper98"),false);ResetCounts();
  Check(Draw(cache,one) && creates==2 && chart.ContainsKey(Name("upper98")),
        "deletion notice repairs shifted suffix from the missing line");Ordered(one);
  Check(Draw(cache,all),"restore before invalid suffix");cache.applied[75].valid=false;ResetCounts();
  Check(Draw(cache,one) && deletes==81 && creates==80,"invalid suffix forces ordered reconstruction");Ordered(one);
  Check(Draw(cache,all),"restore before reordered suffix");one[97]=all[99];one[98]=all[98];ResetCounts();
  Check(Draw(cache,one) && deletes==81 && creates==80,"reordered suffix forces reconstruction");Ordered(one);
  cache.clear();DrawLayerOrder.take();ResetCounts();
 }
 public static string Run(){
  CheckMiddleDeletion();
  var cache=new Cache();string[] initial={"detail","main","upper"};
  Check(Draw(cache,initial),"initial");Ordered(initial);
  Check(DrawLayerOrder.take() && DrawLayerOrder.reason=="frontZigZag","line creation restores order");
  Check(chart[Name("detail")].props[OBJPROP_BACK]==1 && chart[Name("detail")].props[OBJPROP_RAY_RIGHT]==0 && chart[Name("detail")].props[OBJPROP_STYLE]==STYLE_SOLID,"legacy style preserved");
  ResetCounts();Check(Draw(cache,initial),"unchanged");Check(creates+deletes+moves+sets+finds+bulk==0,"unchanged performs no chart API calls");
  Check(resizes==0 && updates==0,"unchanged reuses storage and skips update");
  Check(!DrawLayerOrder.take(),"unchanged line leaves order intact");
  ResetCounts();Check(Draw(cache,initial,3),"endpoint");Check(moves==3 && creates+deletes+sets+finds==0,"only changed endpoints moved");
  Check(chart[Name("detail")].first==100 && chart[Name("detail")].start==1 && chart[Name("detail")].last==200 && chart[Name("detail")].end==3,"endpoint values match full drawing");
  ResetCounts();Check(Draw(cache,initial,3,11,2),"style");Check(sets==6 && creates+deletes+moves+finds==0,"only colors and widths updated");
  Check(chart[Name("main")].props[OBJPROP_COLOR]==11 && chart[Name("main")].props[OBJPROP_WIDTH]==2,"updated style values");
  string[] inserted={"detail","detail2","main","upper"};ResetCounts();Check(Draw(cache,inserted,3,11,2),"insert");
  Check(creates==3 && deletes==2,"retain unchanged prefix, rebuild affected layer suffix");Ordered(inserted);
  ResetCounts();Check(Draw(cache,new[]{"detail","detail2","main"},3,11,2),"remove upper");Check(deletes==1 && creates==0,"remove unused tail only");
  Check(Draw(cache,initial),"restore topology");
  ResetCounts();failMove=true;Check(!Draw(cache,initial,4),"move failure");Check(Draw(cache,initial,4),"move failure recovers");Ordered(initial);
  failSet=true;Check(!Draw(cache,initial,4,12),"property failure");Check(Draw(cache,initial,4,12),"property recovery");
  failDelete=true;Check(!Draw(cache,new[]{"different","main","upper"}),"delete failure");Check(Draw(cache,initial,4,12),"partial deletion recovery");Ordered(initial);
  failAfter=1;Check(!Draw(cache,new[]{"different","main","upper"}),"deletion interrupted after removing upper");
  ResetCounts();Check(Draw(cache,initial,4,12) && creates==1,"restore deleted suffix after failure");Ordered(initial);
  failResize=true;Check(!Draw(cache,new[]{"detail"}),"resize failure after removal");
  ResetCounts();Check(Draw(cache,initial,4,12) && creates==2,"restore removed lines after resize failure");Ordered(initial);
  failCreate=true;Check(!Draw(cache,new[]{"other","main","upper"}),"create failure");Check(Draw(cache,new[]{"other","main","upper"}),"create recovery");
  cache.begin();failResize=true;int capacity=cache.requested.Length;
  for(int i=0;i<=capacity;i++)cache.add("ignored"+i,100,1,200,2,10,1);
  ResetCounts();Check(!cache.apply() && deletes+creates==0,"request allocation failure preserves old lines");
  Check(Draw(cache,initial),"prepare missing object");chart.Remove(Name("main"));order.Remove(Name("main"));
  ResetCounts();now+=1000;Check(Draw(cache,initial) && finds==0,"no per-line existence probe during ordinary update");
  now+=60000;cache.begin();foreach(string name in initial)cache.add(name,100,1,200,2,10,1);
  ResetCounts();Check(cache.apply(true) && finds==0,"delayed update skips only scheduled probes");
  Check(cache.needsRepair() && finds>0,"idle check catches missing line");
  Check(Draw(cache,initial),"periodic recovery");Ordered(initial);
  cache.begin();foreach(string name in initial)cache.add(name,100,1,200,3,10,1);
  ResetCounts();Check(cache.apply(true) && moves==3,"delayed update still moves endpoints");
  chart.Remove(Name("detail"));order.Remove(Name("detail"));now=1;Check(Draw(cache,initial),"clock rollback verifies existence");Ordered(initial);
  now+=60000;findCost=6000;ResetCounts();
  Check(Draw(cache,initial,3) && finds==1 && moves==3,"slow probe does not defer line updates");
  chart.Remove(Name("main"));order.Remove(Name("main"));ResetCounts();
  Check(Draw(cache,initial,3) && creates==2,"next draw resumes at missing line");Ordered(initial);
  ResetCounts();Check(Draw(cache,initial,3) && finds==0,"rebuilt lines no longer pending");
  now+=60000;findCost=2500;ResetCounts();Check(Draw(cache,initial) && finds==2,"5ms boundary");
  ResetCounts();Check(Draw(cache,initial) && finds==1,"finish remaining line in same slot");
  findCost=0;
  Check(Draw(cache,new string[0]) && order.Count==0,"no waves removes old lines");
  Check(Draw(cache,initial),"restore");ObjectCreate(0,"OtherIndicator",1,0,1,1,2,2);
  cache.clear();Check(chart.Count==1 && chart.ContainsKey("OtherIndicator"),"cleanup touches only dedicated prefix");
  cache.clear();Check(Draw(cache,initial),"reinitialize");cache.clear();
  chart.Clear();order.Clear();now=1;
  var many=new string[240];for(int i=0;i<many.Length;i++)many[i]="line"+i;
  ResetCounts();Check(Draw(cache,many) && resizes==3,"two request blocks and one applied resize");
  for(int pass=0;pass<3;pass++){
   now+=20000;ResetCounts();Check(Draw(cache,many),"20-second interval");
   Check(finds==80 && updates==0 && resizes==0 && sets+moves+creates+deletes==0,"one third audited without updating");
  }
  ResetCounts();cache.begin();
  for(int i=0;i<many.Length;i++)cache.add(many[i],i==15 ? 110 : 100,1,200,i==239 ? 3 : 2,10,1);
  Check(cache.apply() && updates==2 && moves==2 && creates+sets+deletes+resizes+finds==0,"past and latest edits only");
  Check(chart[Name(many[15])].first==110 && chart[Name(many[239])].end==3,"both changed anchors applied");
  Check(Draw(cache,new[]{many[0]}) && order.Count==1 && cache.requested.Length>=240,"unused request tail is ignored");
  cache.clear();Check(cache.requested.Length==0 && cache.applied.Length==0,"release storage");
  DrawObjectCheckSchedule.setDeleteEvents(true);now=0;cache.begin();
  for(int i=0;i<36;i++)cache.add("test"+i,100,1,200,2,10,1,"P",i<12 || i>=24 ? 1 : 0,i);
  Check(cache.apply(),"grouped lines");
  for(int i=0;i<24;i++){
   if(i>=2){
    now+=19999;ResetCounts();DrawObjectCheckSchedule.beginPair();
    Check(!cache.needsRepair() && finds==0,"quiet lines wait until 20 seconds");
    DrawObjectCheckSchedule.endPair();now++;
   }else now+=10000;
   ResetCounts();DrawObjectCheckSchedule.beginPair();
   Check(!cache.needsRepair() && finds==(i<12 ? 3 : 1),"latest lines in both passes");
   DrawObjectCheckSchedule.endPair();
  }
  cache.begin();failMove=true;
  for(int i=0;i<36;i++)cache.add("test"+i,100,i==0 ? 1.5 : 1,200,2,10,1,"P",i<12 || i>=24 ? 1 : 0,i);
  Check(!cache.apply(true),"line write failure");
  now+=10000;ResetCounts();DrawObjectCheckSchedule.beginPair();
  Check(!cache.needsRepair() && finds==3,"line failure restores normal cadence");
  DrawObjectCheckSchedule.endPair();
  chart.Remove(Name("test0"));order.Remove(Name("test0"));
  DrawObjectCheckSchedule.noticeDeletion(Name("test0"),false);DrawObjectCheckSchedule.beginPair();
  ResetCounts();Check(cache.needsRepair() && finds==1,"past line notice bypasses scheduled checks");
  DrawObjectCheckSchedule.endPair();DrawObjectCheckSchedule.setDeleteEvents(false);cache.clear();
  var rates=new Lines();
  rates.secondHigh=8;
  Check(rates.getDatetime(900,6000,2,true,false)==6300 && rates.datetimeMatched,"oldest equal high wins");
  Check(rates.copies==1 && rates.lastStart==8 && rates.lastCount==3 && rates.priceReads==0 && rates.timeReads==0,
        "one bulk read replaces individual high and time reads");
  Check(rates.getDatetime(900,6000,2,false,true)==6300 && rates.copies==1,"adjacent endpoint shares a successful match");
  Check(rates.getDatetime(900,3000,1,false,false)==3300 && rates.copies==2 && rates.priceReads==0 && rates.timeReads==0,
        "sell endpoint uses the low and copied time");
  rates.copyLimit=1;
  Check(rates.getDatetime(900,6000,2,true,false)==6300 && rates.priceReads==2 && rates.timeReads==1,
        "partial copy cannot substitute a later matching high");
  rates.copyLimit=-1;
  Check(rates.getDatetime(900,3000,1,true,true)==3300 && rates.priceReads==4 && rates.timeReads==2,
        "failed copy falls back without stale prices");
  rates.copyLimit=100;rates.highShift=0;
  Check(rates.getDatetime(900,8700,2.0004,true,false)==9000 && rates.lastStart==0 && rates.lastCount==2,
        "forming interval stops at shift zero with original price tolerance");
  Check(rates.getDatetime(900,8700,2.0006,true,false)==8700 && !rates.datetimeMatched,"unmatched price outside tolerance");
  var history=new Lines{firstBar=6000};
  Check(history.getDatetime(900,3000,1,true,true)==3000 && !history.datetimeMatched,"missing endpoint uses original time");
  for(int i=1;i<=230;i++){
   Check(history.getDatetime(900,3000-i,1,true,true)==3000-i && !history.datetimeMatched,"older endpoints stay unmatched");
  }
  Check(history.searches==1 && history.historyChecks==1 && history.errors==1,"probe and report older history once");
  Check(history.getDatetime(900,6000,2,true,false)==6300 && history.datetimeMatched && !history.endpointsResolved,"earlier failure preserved");
  history.firstBar=0;history.initializeMarketContext(new Context());
  Check(history.getDatetime(900,3000,1,true,true)==3300 && history.datetimeMatched && history.endpointsResolved,"earlier history available next draw");
  var unknown=new Lines{missing=true};
  unknown.getDatetime(900,3000,1,true,true);
  unknown.getDatetime(900,3000,2,true,false);
  Check(unknown.searches==1 && !unknown.datetimeMatched,"same missing time across directions");
  unknown.getDatetime(900,4500,2,true,false);
  Check(unknown.searches==2 && unknown.errors==1 && unknown.historyChecks==1,"no guessed boundary for unknown start");
  unknown.missing=false;
  Check(unknown.getDatetime(900,6000,2,true,false)==6300 && unknown.datetimeMatched,"unrelated endpoint still resolves");
  var other=new Lines{missing=true,shiftError=4403};
  other.getDatetime(900,3000,1,true,true);other.getDatetime(900,3000,1,true,true);
  Check(other.errors==2 && other.searches==2 && other.historyChecks==0,"other failures remain visible and retryable");
  var draw=new Lines();string upper=Name("ZigZagM15_i00_j00");
  Check(draw.Render() && draw.searches==2 && StringUtil.padding==6,"initial source requests");
  Ordered(new[]{"ZigZagM5_i00_j00","ZigZagMainM5_i00_j00","ZigZagM15_i00_j00"});
  Check(chart[upper].first==3300 && chart[upper].last==6300,"upper times use actual extremes");
  Check(draw.Render() && draw.searches==0 && StringUtil.padding==0 && creates+moves+sets+deletes==0,"reuse all requests");
  draw.end.rate=2.5;Check(draw.Render() && draw.searches==2 && moves==3,"price edit");
  draw.highShift=8;draw.invalidateHistory();
  Check(draw.Render() && draw.searches==2 && moves==1 && chart[upper].last==6600,"same count history replacement");
  draw.count++;Check(draw.Render() && draw.searches==2,"history count");
  draw.latest+=300;Check(draw.Render() && draw.searches==2,"new chart bar");
  draw.missing=true;draw.count=0;draw.invalidateHistory();
  Check(draw.Render() && draw.searches==1 && draw.errors==1 && chart[upper].first==3000
        && chart[upper].last==6000,"empty history checks once and uses both source times");
  draw.missing=false;draw.count=101;Check(draw.Render() && draw.searches==2 && chart[upper].last==6600,"missing history retries");
  draw.gap=true;draw.invalidateHistory();Check(draw.Render() && draw.Render() && draw.searches==2,"partial history retries");
  draw.gap=false;draw.highShift=99;Check(draw.Render() && draw.Render() && draw.searches==2,"unmatched price retries");
  draw.end.barTime=8400;draw.highShift=0;
  Check(draw.Render() && draw.Render() && draw.searches==2 && chart[upper].last==draw.latest,"forming bar is not reused");
  draw.end.barTime=6000;draw.highShift=9;failMove=true;
  Check(!draw.Render() && draw.Render() && draw.searches==0 && chart[upper].last==6300,"cached request still repairs failed move");
  chart.Remove(upper);order.Remove(upper);now+=60000;
  Check(draw.Render() && draw.searches==0 && creates==1 && chart.ContainsKey(upper),"cached request still repairs missing line");
  Check(draw.Render(0,4) && sets==1 && chart[upper].props[OBJPROP_WIDTH]==4,"width change");
  Check(draw.Render(1) && creates==1 && deletes==1 && !chart.ContainsKey(upper),"changed source index");
  draw.lines.clear();
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(with_check_schedule(source), '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
