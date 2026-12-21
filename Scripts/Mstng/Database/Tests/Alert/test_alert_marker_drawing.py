"""Execute saved-marker drawing against a counted chart API substitute."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_chart_view_cache import direct_view_reads
from Common.test_elliot_panel import API, syntax
from Common.test_m5_observation_history_reader import ROOT, method, registry_fixture, run_csharp


DRAW = ROOT / 'Include/Mstng/Draw'


def adapt(body):
    body = syntax(direct_view_reads(body))
    body = re.sub(r'\b(ENUM_OBJECT_PROPERTY_INTEGER|ENUM_TIMEFRAMES)\b', 'int', body)
    body = body.replace('GetPointer(this.entryObjects)', 'this.entryObjects')
    body = re.sub(r'Array(Resize|Free)\(([\w.]+)', r'Array\1(ref \2', body)
    body = body.replace('long[] entryKeys;', 'long[] entryKeys=new long[0];')
    body = body.replace('bool[] drawn;', 'bool[] drawn=new bool[0];')
    body = body.replace('MarketContext marketContext(', 'MarketContext marketContext=new MarketContext(')
    body = body.replace('ChartPeriod(this.chartId)', 'ChartPeriod(this.chartId)')
    body = re.sub(r'(ObjectGetInteger\([^;\n]+, )(currentValue|currentTime)(\))', r'\1out \2\3', body)
    body = re.sub(r'(ObjectGetDouble\([^;\n]+, )(currentPrice)(\))', r'\1out \2\3', body)
    body = body.replace('fromMarkers[i].price, pointX, pointY)', 'fromMarkers[i].price, out pointX, out pointY)')
    body = body.replace('fromY, subWindow, displayTime, displayPrice)', 'fromY, out subWindow, out displayTime, out displayPrice)')
    body = body.replace('periodSeconds, leftTime, rightTime)', 'periodSeconds, ref leftTime, ref rightTime)')
    body = re.sub(r'subWindow, (leftTime|rightTime), price\)', r'out subWindow, out \1, out price)', body)
    body = re.sub(r'(setSavedInteger\([^;\n]+, )(true|false)(\))',
                  lambda found: found[1]+('1' if found[2]=='true' else '0')+found[3], body)
    return body


def alert_names_fixture():
    source = (DRAW / 'Alert/ElliotAlertObjectName.mqh').read_text(encoding='utf-8-sig')
    names = re.findall(r'const string ElliotAlertObjectName::(\w+) = ("[^"]+");', source)
    return ('public class ElliotAlertObjectName {'
            + ''.join(f'public const string {key}={value};' for key, value in names)
            + 'static string IntegerToString(long value){return value.ToString();}'
            + 'public static string lineKey(int fromTimeFrame,string fromSide,long fromBarTime){'
            + method(source, 'lineKey') + '}'
            + 'static int StringFind(string name,string prefix){return name.IndexOf(prefix,System.StringComparison.Ordinal);}'
            + 'static int StringLen(string name){return name.Length;}'
            + 'static string StringSubstr(string name,int index){return name.Substring(index);}'
            + 'static bool extractKey(string fromName,string fromPrefix,ref string fromKey){'
            + method(source, 'extractKey') + '}'
            + 'public static string resolveClick(string fromName,string fromSavedPrefix,string fromLivePrefix,ref string fromKey){'
            + method(source, 'resolveClick').replace(', fromKey)', ', ref fromKey)') + '}}\n')


def fixture():
    markers = (DRAW / 'Alert/DrawZigZagElliotAlertMarkers.mqh').read_text(encoding='utf-8-sig').replace('color textColor(', 'int textColor(')
    lines = (DRAW / 'Alert/DrawZigZagElliotEntryLines.mqh').read_text(encoding='utf-8-sig')
    api = API.replace('public class MqlApi {', r'''
public class MqlApi {
 public const int OBJ_VLINE=40,OBJ_TREND=41,OBJPROP_TIME=42,OBJPROP_PRICE=43,OBJPROP_STYLE=44,OBJPROP_WIDTH=45,
  OBJPROP_RAY=46,OBJPROP_RAY_LEFT=47,OBJPROP_RAY_RIGHT=48,STYLE_DOT=1,TIME_DATE=1,TIME_SECONDS=2,
  clrBlue=50,clrRed=51,clrDimGray=52;
 public static int MoveCalls,ViewOffset;
 public static int liveReads,liveFinds,projects;
 public static ulong now;
 public static bool failBounds;
 public static int PeriodSeconds(int period){return period*60;}
 public static void ArrayInitialize(long[] values,long value){Array.Clear(values,0,values.Length);}
 public static string ChartSymbol(long chart){return "USDJPY";}public static int ChartPeriod(long chart){return PERIOD_M5;}
 public static string TimeToString(long time,int format){return time.ToString();}
 public static long ObjectGetInteger(long chart,string name,int property){long value;ObjectGetInteger(chart,name,property,0,out value);return value;}
 public static bool ObjectGetInteger(long chart,string name,int property,int modifier,out long value){
  value=0;if(!Objects.ContainsKey(name))return false;
  Objects[name].numbers.TryGetValue(property+modifier*100,out value);return true;
 }
 public static string ObjectGetString(long chart,string name,int property){
  if(property==OBJPROP_TEXT && name.StartsWith("Live"))liveReads++;
  string value;if(!Objects.ContainsKey(name)||!Objects[name].texts.TryGetValue(property,out value))return "";return value;
 }
 public static bool ObjectGetDouble(long chart,string name,int property,int modifier,out double value){
  long number;bool ok=ObjectGetInteger(chart,name,property,modifier,out number);value=number;return ok;
 }
 public static bool ObjectMove(long chart,string name,int point,long time,double price){
  MoveCalls++;if(!Objects.ContainsKey(name))return false;
  Objects[name].numbers[OBJPROP_TIME+point*100]=time;Objects[name].numbers[OBJPROP_PRICE+point*100]=(long)price;return true;
 }
 public static bool ChartTimePriceToXY(long chart,int window,long time,double price,out int x,out int y){projects++;x=(int)time+ViewOffset;y=(int)price;return true;}
 public static bool ChartXYToTimePrice(long chart,int x,int y,out int window,out long time,out double price){window=0;time=x-ViewOffset;price=y;return !failBounds;}
 public static int ArrayRange(int[][] values,int dimension){return values.Length;}
 public static int ArrayResize(ref int[][] values,int count,int reserve=0){int old=values.Length;Array.Resize(ref values,count);for(int i=old;i<count;i++)values[i]=new int[4];return count;}
 public static void ArraySort(long[] values){Array.Sort(values);}
 public static int ArrayBsearch(long[] values,long key){return Array.BinarySearch(values,key);}
 public static void ArrayInitialize(bool[] values,bool value){for(int i=0;i<values.Length;i++)values[i]=value;}
''')
    api = api.replace('return Objects.ContainsKey(name) ? 0 : -1;', 'if(name.StartsWith("Live"))liveFinds++;return Objects.ContainsKey(name) ? 0 : -1;')
    result = 'using System;using System.Linq;using System.Globalization;using System.Collections.Generic;\n'+api+registry_fixture()+alert_names_fixture()+r'''
public class Constant {public const string PREFIX_FIXED="Fixed-";}
public class MarketContext {
 public string symbolName,timeFrameLabel;public int timeFrame;
 public MarketContext(string symbol,int frame){symbolName=symbol;setTimeFrame(frame);}
 public void setTimeFrame(int frame){timeFrame=frame;timeFrameLabel=frame.ToString();}
}
public class ZigZagElliotAlertHistoryMarker {
 public long alertId,barTime,serverTime,jstTime;public double price=100;public int timeFrame=5,isEntry=1;
 public bool available=true;public string side="BUY",text="B",tip="saved";
}
public struct ZigZagElliotAlertTooltipOverride {public string objectName,originalTooltip,appliedTooltip,requestedTooltip;public bool used;}
public class DrawZigZagElliotEntryLines:MqlApi {
'''
    for name, signature in {
        'draw': 'bool draw(MarketContext fromMarketContext,long fromBarTime,long fromServerTime,long fromJstTime,bool fromIsBuy,long fromChartId=0,string fromPrefix="",DrawChartObjectRegistry fromObjects=null)',
        'clear': 'void clear(long fromChartId=0,string fromPrefix="")',
        'removeLiveDuplicates': 'void removeLiveDuplicates(long fromChartId,string fromPrefix,int fromTimeFrame,long fromBarTime)',
        'getPrefix': 'string getPrefix()',
        'setSavedInteger': 'bool setSavedInteger(long fromChartId,string fromName,int fromProperty,long fromValue)',
    }.items():
        result += 'public static '+signature+'{'+adapt(method(lines, name))+'}\n'
    result += r'''}
public class Markers:MqlApi {
 static ulong GetTickCount64(){return now;}
 long[] missingBars=new long[61];string missingPrefix="";ulong missingSince=0;
 long chartId=0;string prefix="Saved-";
 DrawChartObjectRegistry objects=new DrawChartObjectRegistry(true),entryObjects=new DrawChartObjectRegistry();
 int[][] occupied=new int[0][];ZigZagElliotAlertTooltipOverride[] tooltipOverrides=new ZigZagElliotAlertTooltipOverride[0];
 string tooltip(ZigZagElliotAlertHistoryMarker marker){return marker.tip;}
'''
    for name, signature in {
        'draw': 'void draw(ZigZagElliotAlertHistoryMarker[] fromMarkers,string fromExistingTextPrefix="",long fromKnownTime=0,bool fromEntryLinesEnabled=false,bool fromReuseObjects=false)',
        'clear': 'void clear()',
        'drawEntryLines': 'void drawEntryLines(ZigZagElliotAlertHistoryMarker[] fromMarkers,long fromKnownTime,bool fromEnabled)',
        'removeLiveEntryDuplicates': 'void removeLiveEntryDuplicates(int fromTimeFrame,long fromBarTime)',
        'overrideTooltip': 'void overrideTooltip(string fromName,string fromTooltip)',
        'visibleLabelTimes': 'bool visibleLabelTimes(int fromWidth,int fromSeconds,ref long leftTime,ref long rightTime)',
        'prepareMissingCache': 'void prepareMissingCache(string fromPrefix,ulong fromNow)',
        'hasLiveLabel': 'bool hasLiveLabel(string fromName,long fromBar,long fromKnownTime,int fromSeconds)',
        'finishTooltipOverrides': 'void finishTooltipOverrides()',
        'reserve': 'void reserve(int fromX,int fromY,int fromWidth,int fromHeight)',
        'reservePanel': 'void reservePanel(string fromName)',
        'overlaps': 'bool overlaps(int fromX,int fromY,int fromWidth,int fromHeight)',
        'textColor': 'int textColor(ZigZagElliotAlertHistoryMarker fromMarker)',
        'drawLink': 'void drawLink(ZigZagElliotAlertHistoryMarker fromMarker,int fromX,int fromY)',
        'moveLinkPoint': 'bool moveLinkPoint(string fromName,int fromPoint,long fromTime,double fromPrice)',
        'entryKey': 'long entryKey(ZigZagElliotAlertHistoryMarker fromMarker)',
    }.items():
        result += 'public '+signature+'{'+adapt(method(markers, name))+'}\n'
    return result+r'''}
public class Fixture:MqlApi {
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 static ZigZagElliotAlertHistoryMarker Mark(long id,long bar){return new ZigZagElliotAlertHistoryMarker{alertId=id,barTime=bar,serverTime=bar+1,jstTime=bar+10};}
 static void Reset(){ResetCounts();MoveCalls=0;}
 public static string Run(){BODY return "PASS saved markers";}
}
'''


class AlertMarkerDrawingTests(unittest.TestCase):
    def run_case(self, body):
        self.assertIn('PASS saved markers', run_csharp(fixture().replace('BODY', body), '[Fixture]::Run()'))

    def test_visible_window_and_duplicate_cache(self):
        self.run_case(r'''
 var drawer=new Markers();ViewOffset=-2000;
 var data=new[]{Mark(1,100),Mark(2,2100),Mark(3,5100),Mark(4,2400)};
 drawer.draw(data,"Live",6000,true,true);
 Check(liveFinds==2 && projects==2 && Objects.ContainsKey("Saved-EntryLine-5BUY100"),"only visible labels, all entry lines");
 now=999;drawer.draw(data,"Live",6000,true,true);
 Check(liveFinds==2,"rapid redraw reuses historical misses");
 now=1000;drawer.draw(data,"Live",6000,true,true);
 Check(liveFinds==4,"one-second expiry");
 now=1;failBounds=true;projects=0;drawer.draw(data,"Live",6000,true,true);
 Check(liveFinds==8 && projects==4,"invalid view uses exact projection and rollback resets cache");
 failBounds=false;liveFinds=0;
 drawer.draw(new[]{data[1]},"Live",2150,false,true);
 drawer.draw(new[]{data[1]},"Live",2150,false,true);
 Check(liveFinds==2,"no negative reuse on live bar");
''')

    def test_incremental_labels_links_lines_filtering_and_recovery(self):
        self.run_case(r'''
 var drawer=new Markers();var first=Mark(1,100);var second=Mark(2,100);second.tip="second";
 var data=new[]{first,second};drawer.draw(data,"",1000,true,true);
 Check(Objects.ContainsKey("Saved-Marker-1") && Objects.ContainsKey("Saved-MarkerLink-2") && Objects.ContainsKey("Saved-EntryLine-5BUY100"),"initial labels, displaced link and entry line");
 string entryTip=ObjectGetString(0,"Saved-EntryLine-5BUY100",OBJPROP_TOOLTIP);
 Reset();drawer.draw(data,"",1000,true,true);
 Check(CreateCalls==0 && DeleteCalls==0 && BulkDeleteCalls==0 && SetIntegerCalls==0 && SetStringCalls==0 && MoveCalls==0,"unchanged draw issues no mutations");
 first.tip="updated";Reset();drawer.draw(data,"",1000,true,true);
 Check(SetStringCalls==1 && CreateCalls==0 && DeleteCalls==0,"only changed tooltip sent");
 first.serverTime=150;Reset();drawer.draw(data,"",1000,true,true);
 Check(SetStringCalls==1 && ObjectGetString(0,"Saved-EntryLine-5BUY100",OBJPROP_TOOLTIP)!=entryTip,"saved line timestamp refreshed without recreation");
 Reset();ViewOffset=20;drawer.draw(data,"",1000,true,true);
 Check(CreateCalls==0 && DeleteCalls==0 && SetIntegerCalls>0,"resize/scroll updates existing labels");ViewOffset=0;
 Reset();drawer.draw(new[]{second},"",1000,true,true);
 Check(!Objects.ContainsKey("Saved-Marker-1") && !Objects.ContainsKey("Saved-MarkerLink-2") && Objects.ContainsKey("Saved-Marker-2"),"removed label and obsolete link swept");
 second.available=false;Reset();drawer.draw(new[]{second},"",1000,true,true);
 Check(!Objects.ContainsKey("Saved-Marker-2") && Objects.ContainsKey("Saved-EntryLine-5BUY100"),"entry remains when label coordinates unavailable");
 drawer.draw(new[]{second},"",99,true,true);Check(Objects.Count==0,"known-time rewind hides future objects");
 second.available=true;drawer.draw(new[]{second},"",1000,true,true);
 ObjectDelete(0,"Saved-Marker-2");ObjectDelete(0,"Saved-EntryLine-5BUY100");DrawChartObjectRegistry.registryTick=20000;
 drawer.draw(new[]{second},"",1000,true,true);
 Check(Objects.ContainsKey("Saved-Marker-2") && Objects.ContainsKey("Saved-EntryLine-5BUY100"),"external deletion recovered");
 FailSetName="Saved-Marker-2";FailSetProperty=OBJPROP_TEXT;second.text="changed";
 drawer.draw(new[]{second},"",1000,true,true);FailSetName="";drawer.draw(new[]{second},"",1000,true,true);
 Check(ObjectGetString(0,"Saved-Marker-2",OBJPROP_TEXT)=="changed","failed write retried");
 Width=10;drawer.draw(new[]{second},"",1000,true,true);
 Check(!Objects.ContainsKey("Saved-Marker-2") && Objects.ContainsKey("Saved-EntryLine-5BUY100"),"tiny chart hides labels but preserves entry lines");
 Width=1400;drawer.draw(new[]{second},"",1000,false,true);
 Check(Objects.ContainsKey("Saved-Marker-2") && !Objects.ContainsKey("Saved-EntryLine-5BUY100"),"disabling entry lines only removes owned lines");
 drawer.clear();Check(Objects.Count==0,"teardown removes all owned objects");
''')

    def test_live_alert_line_and_tooltip_are_independent_on_failure(self):
        display = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/Mtf3In3AlertDisplay.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
public class Fixture {
 const int PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=60;
 class Constant {public const string PREFIX_FIXED="fixed";}
 class ElliotAlertObjectName {public const string LIVE_TEXT="live";}
 class DrawZigZagElliotEntryLines {
  public static bool draw(Fixture context,long bar,long server,long jst,bool buy){
   if(bar!=123 || server!=456 || jst!=789 || !buy)throw new Exception("line arguments");
   context.trace+="L";return false;
  }
 }
 class DrawZigZagElliotLiveAlertTooltip {
  public static bool apply(string name,Fixture data,Fixture judgment,Fixture result,int frame){
   if(name!="fixedlive123" || judgment!=data || frame!=15)throw new Exception("tooltip arguments");
   data.trace+="T";return false;
  }
 }
 int timeFrame;bool isEntry,isBuy=true;
 long currentOhlcBarTime=123,serverTime=456,jstTime=789;
 string trace;
 Fixture elliotCurrent {get{return this;}}
 Fixture tradeTimeInfo {get{return this;}}
 Fixture selected {get{return this;}}
 Fixture result {get{return this;}}
 int correctionTimeFrame=15;
 string IntegerToString(int value){return value.ToString();}
 void error(string method,string message){if(method!="execute")throw new Exception("log scope");trace+="!";}
 void draw(Fixture fromMarketContext,bool fromEntryVerticalLineEnabled,Fixture fromElliotAll,
           Fixture fromJudgment,Fixture fromLogger,string fromMethod){
''' + syntax(method(display, 'draw')) + r'''
 }
 public string Run(){
  foreach(int frame in new[]{1,5,15,60,240})for(int mask=0;mask<4;mask++){
   timeFrame=frame;isEntry=(mask&1)!=0;trace="";
   draw(this,(mask&2)!=0,this,this,this,"execute");
   string expected=(mask==3?"L!":"")+((frame==5 || frame==15 || frame==60)?"T!":"");
   if(trace!=expected)throw new Exception("frame "+frame+" "+trace);
  }
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_live_duplicates_tooltip_ownership_and_first_entry(self):
        self.run_case(r'''
 var drawer=new Markers();var first=Mark(1,100);var second=Mark(2,100);second.serverTime=199;second.tip="second";
 ObjectCreate(0,"Live100",OBJ_LABEL,0,0,0);ObjectSetString(0,"Live100",OBJPROP_TEXT,"B");
 ObjectSetInteger(0,"Live100",OBJPROP_COLOR,clrDodgerBlue);ObjectSetString(0,"Live100",OBJPROP_TOOLTIP,"original");
 drawer.draw(new[]{first},"Live",1000,true,true);
 Check(!Objects.ContainsKey("Saved-Marker-1") && ObjectGetString(0,"Live100",OBJPROP_TOOLTIP)=="saved","matching live label borrows saved tooltip");
 Reset();drawer.draw(new[]{first},"Live",1000,true,true);
 Check(SetStringCalls==0 && CreateCalls==0 && DeleteCalls==0,"borrowed tooltip unchanged avoids writes");
 drawer.draw(new[]{first,second},"Live",1000,true,true);Reset();liveReads=0;drawer.draw(new[]{first,second},"Live",1000,true,true);
 Check(liveReads==1,"same live label read once per draw");
 Check(SetStringCalls==0 && ObjectGetString(0,"Live100",OBJPROP_TOOLTIP)=="second","duplicate records apply last tooltip once per pass");
 ObjectSetString(0,"Live100",OBJPROP_TOOLTIP,"new live");drawer.draw(new[]{first},"Live",1000,true,true);
 ObjectSetString(0,"Live100",OBJPROP_TEXT,"different");drawer.draw(new[]{first},"Live",1000,true,true);
 Check(Objects.ContainsKey("Saved-Marker-1") && ObjectGetString(0,"Live100",OBJPROP_TOOLTIP)=="new live","duplicate ends and latest live tooltip restored");
 ObjectSetString(0,"Live100",OBJPROP_TEXT,"B");drawer.draw(new[]{first},"Live",1000,true,true);
 Check(!Objects.ContainsKey("Saved-Marker-1"),"late live label removes redundant saved marker");
 ObjectSetString(0,"Live100",OBJPROP_TOOLTIP,"external");drawer.draw(new ZigZagElliotAlertHistoryMarker[0],"Live",1000,true,true);
 Check(ObjectGetString(0,"Live100",OBJPROP_TOOLTIP)=="external","external tooltip edits not overwritten");
 var context=new MarketContext("USDJPY",5);
 drawer.draw(new[]{first,second},"",1000,true,true);
 Check(ObjectGetString(0,"Saved-EntryLine-5BUY100",OBJPROP_TOOLTIP).Contains("101 SRV"),"first duplicate entry timestamp wins");
 DrawZigZagElliotEntryLines.draw(context,100,101,110,true);
 drawer.removeLiveEntryDuplicates(5,100);
 Check(!Objects.ContainsKey("Saved-EntryLine-5BUY100") && Objects.ContainsKey("Fixed-EntryLineMTF3in35BUY100"),"late live entry wins");
 drawer.draw(new[]{first},"",1000,true,true);
 Check(!Objects.ContainsKey("Saved-EntryLine-5BUY100"),"live entry continues to suppress saved line");
 ObjectDelete(0,"Fixed-EntryLineMTF3in35BUY100");drawer.draw(new[]{first},"",1000,true,true);
 Check(Objects.ContainsKey("Saved-EntryLine-5BUY100"),"saved entry returns immediately after live removal");
 DrawZigZagElliotEntryLines.draw(context,100,101,110,true);Reset();
 DrawZigZagElliotEntryLines.draw(context,100,999,999,true);
 Check(CreateCalls==0 && SetStringCalls==0 && SetIntegerCalls==0,"live entry remains immutable");
 drawer.clear();Check(Objects.ContainsKey("Live100") && Objects.ContainsKey("Fixed-EntryLineMTF3in35BUY100"),"cleanup leaves live objects alone");
''')


if __name__ == '__main__':
    unittest.main()
