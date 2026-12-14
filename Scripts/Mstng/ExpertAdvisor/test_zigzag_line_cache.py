"""Execute production line-cache methods with counted chart APIs and failures."""
import re
import unittest

from test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax
from test_wave_object_cache import with_check_schedule

PATH = ROOT / 'Include/Mstng/Draw/DrawZigZagLineCache.mqh'


class ZigZagLineCacheTests(unittest.TestCase):
    def test_delta_updates_order_failures_and_cleanup(self):
        source = r'''
using System;
using System.Collections.Generic;
public class Constant {public const string PREFIX_FIXED="FixedMstng";}
public struct DrawZigZagLineValue {
 public string name,sourcePrefix;public int waveIndex,lineIndex;
 public long timeFrom,timeTo,sourceTimeFrom,sourceTimeTo;public double priceFrom,priceTo;
 public int lineColor,width;public bool valid;
}
public class Line {public long first,last;public double start,end;public Dictionary<int,long> props=new Dictionary<int,long>();}
public class Api {
 public const int OBJ_TREND=1,OBJPROP_COLOR=1,OBJPROP_STYLE=2,OBJPROP_WIDTH=3,OBJPROP_BACK=4,OBJPROP_RAY_RIGHT=5,STYLE_SOLID=0;
 public static Dictionary<string,Line> chart=new Dictionary<string,Line>();public static List<string> order=new List<string>();
 public static int creates,deletes,moves,sets,finds,bulk;public static ulong now=1,micros,findCost;
 public static ulong GetMicrosecondCount(){return micros;}
 public static void ArrayInitialize(int[] array,int value){for(int i=0;i<array.Length;i++)array[i]=value;}
 public static int resizes,updates,failAfter=-1;
 public static bool failCreate,failMove,failSet,failDelete,failResize;
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count,int reserve=0){resizes++;if(failResize){failResize=false;return -1;}Array.Resize(ref values,count);return count;}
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
 public DrawZigZagLineValue[] requested=new DrawZigZagLineValue[0],applied=new DrawZigZagLineValue[0];
 public bool requestFailed,initialized;public DrawObjectCheckSchedule checks=new DrawObjectCheckSchedule();public int requestedCount,previousCount;
'''
        text = PATH.read_text(encoding='utf-8-sig')
        for name, signature in (
            ('getPrefix', 'static string getPrefix()'),
            ('begin', 'void begin()'),
            ('reuse', 'bool reuse(string fromPrefix,int fromWaveIndex,int fromLineIndex,long fromTime,double fromPrice,long fromEndTime,double fromEndPrice,int fromColor,int fromWidth)'),
            ('add', 'void add(string fromName,long fromTime,double fromPrice,long fromEndTime,double fromEndPrice,int fromColor,int fromWidth,string fromPrefix="",int fromWaveIndex=0,int fromLineIndex=0,long fromSourceTime=0,long fromSourceEndTime=0)'),
            ('apply', 'bool apply()'),
            ('clear', 'void clear()'),
            ('sameLine', 'bool sameLine(DrawZigZagLineValue fromPrevious,DrawZigZagLineValue fromNext)'),
            ('create', 'bool create(DrawZigZagLineValue fromLine)'),
            ('update', 'bool update(DrawZigZagLineValue fromPrevious,DrawZigZagLineValue fromNext)'),
        ):
            body = syntax(method(text, name))
            body = re.sub(r'Array(Resize|Free)\((this\.\w+)', r'Array\1(ref \2', body)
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
 bool reuseUpper,datetimeMatched,datetimeCacheValid,datetimeCacheIsHigh;
 int barCount,datetimeCacheTimeFrame;double datetimeCacheRate;
 public int count=100,searches,highShift=9;public long latest=9000;public bool missing,gap;
 public Point start=new Point{barTime=3000,rate=1},end=new Point{barTime=6000,rate=2};
 const int TIME_DATE=1,TIME_MINUTES=2,TIME_SECONDS=4;const string __FUNCTION__="method";
 Lines logger;
 public Lines(){logger=this;invalidateHistory();}
 void debug(string method,string text){}
 void error(string method,string text){}
 int GetLastError(){return 0;}
 string StringFormat(string format,params object[] args){return "";}
 string TimeToString(long time,int mode){return "";}
 int PeriodSeconds(int frame){return frame;}
 double MathAbs(double value){return Math.Abs(value);}
 int Bars(string symbol,int frame){return count;}
 int iBarShift(string symbol,int frame,long time,bool exact){searches++;return missing?-1:(int)((9000-time)/300);}
 long iTime(string symbol,int frame,int shift){return shift==0?latest:9000-300*shift;}
 double iHigh(string symbol,int frame,int shift){return shift==highShift?end.rate:gap?0:3;}
 double iLow(string symbol,int frame,int shift){return shift==19?1:0.5;}
 int getLineColor(bool buy,bool upper){return (buy?1:2)+(upper?4:0);}
'''
        draw = PATH.with_name('DrawZigZag.mqh').read_text(encoding='utf-8-sig')
        base = PATH.with_name('DrawBase.mqh').read_text(encoding='utf-8-sig')
        for file, name, signature in (
            (draw, 'invalidateHistory', 'void invalidateHistory()'),
            (draw, 'prepareUpperHistory', 'void prepareUpperHistory()'),
            (draw, 'requestLine', 'void requestLine(string fromPrefix,int fromWaveIndex,int fromLineIndex,Point fromStartPoint,Point fromEndPoint,int fromLineSize,bool fromUpper=false,int fromTimeFrame=0,bool fromDebug=false,string fromMethod="")'),
            (base, 'isBuy', 'bool isBuy(double rateFrom,double rateTo)'),
            (base, 'isTargetHigh', 'bool isTargetHigh(bool isBuy,bool isFrom)'),
            (base, 'isSameRate', 'bool isSameRate(double leftPrice,double rightPrice,Context fromMarketContext)'),
            (base, 'getDatetime', 'long getDatetime(int fromTimeFrame,long fromDatetime,double fromRate,bool isBuy,bool isFrom)'),
        ):
            body = syntax(method(file, name)).replace('datetime ', 'long ').replace('ENUM_TIMEFRAMES ', 'int ').replace('color ', 'int ')
            source += 'public ' + signature + '{' + body + '}\n'
        source += r'''
 public bool Render(int index=0,int width=3){
  ResetCounts();StringUtil.padding=searches=0;datetimeCacheValid=false;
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
 public static string Run(){
  var cache=new Cache();string[] initial={"detail","main","upper"};
  Check(Draw(cache,initial),"initial");Ordered(initial);
  Check(chart[Name("detail")].props[OBJPROP_BACK]==1 && chart[Name("detail")].props[OBJPROP_RAY_RIGHT]==0 && chart[Name("detail")].props[OBJPROP_STYLE]==STYLE_SOLID,"legacy style preserved");
  ResetCounts();Check(Draw(cache,initial),"unchanged");Check(creates+deletes+moves+sets+finds+bulk==0,"unchanged performs no chart API calls");
  Check(resizes==0 && updates==0,"unchanged reuses storage and skips update");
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
  now+=60000;Check(Draw(cache,initial),"periodic recovery");Ordered(initial);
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
  draw.missing=true;draw.invalidateHistory();
  Check(draw.Render() && chart[upper].last==6000,"fallback on missing history");
  draw.missing=false;Check(draw.Render() && draw.searches==2 && chart[upper].last==6600,"missing history retries");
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
