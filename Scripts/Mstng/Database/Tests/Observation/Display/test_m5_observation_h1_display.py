"""Exercise production hourly grouping and H1-only price-series access."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_chart_view_cache import direct_view_reads
from Common.test_m5_observation_history_reader import ROOT, DRAWER, observation_drawer_source, extracted_methods, run_csharp, hour_cache_fixture, observation_limit_fixture


class M5ObservationH1Tests(unittest.TestCase):
    def test_visible_range_limits_and_invalid_chart_history(self):
        from Common.test_m5_observation_history_reader import method
        path = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Display/M5ObservationDisplayRange.mqh"
        source = path.read_text(encoding="utf-8-sig")

        def adapt(name):
            return direct_view_reads(method(source, name)).replace("datetime", "long").replace("NULL", "null")

        body = adapt("getVisibleRange").replace("first, last,", "ref first, ref last,", 1)
        body = body.replace("oldest, newest, fromTiming", "ref oldest, ref newest, fromTiming")
        body = body.replace("fromStart, fromEnd, fromLimited", "ref fromStart, ref fromEnd, ref fromLimited")
        fixture = r'''
using System;
public class Context {public string symbolName="USDJPY";public int timeFrame=5;}
public class RangeFixture {
 const int PERIOD_H1=16385,CHART_FIRST_VISIBLE_BAR=1,CHART_VISIBLE_BARS=2;
 const int observationPrepare=0,observationSeries=5,observationChartRange=6,observationVisibleBars=12;
 class Timing {public int phase;public void enter(int next,ulong time){phase=next;}}
 Timing fromTiming=new Timing();ulong GetMicrosecondCount(){return 0;}
 int total=3000,first=2500,visible=2501;long newest=900000,oldest=150000;
 int Bars(string symbol,int period){return total;}
 long ChartGetInteger(int chart,int key){return key==1 ? first : visible;}
 long iTime(string symbol,int period,int index){return index==0 ? newest : oldest;}
 static int MathMin(int left,int right){return Math.Min(left,right);}
 static int MathMax(int left,int right){return Math.Max(left,right);}
 bool getVisibleRange(Context fromMarketContext,ref long fromStart,ref long fromEnd,ref bool fromLimited){
''' + body + r'''}
 bool readVisibleBars(Context fromMarketContext,ref int fromFirst,ref int fromLast,Timing fromTiming){
''' + adapt("readVisibleBars") + r'''}
 bool readVisibleBarTimes(Context fromMarketContext,int fromFirst,int fromLast,ref long fromOldest,ref long fromNewest,Timing fromTiming){
''' + adapt("readVisibleBarTimes") + r'''}
 bool resolveM5Range(long fromOldest,long fromNewest,ref long fromStart,ref long fromEnd,ref bool fromLimited){
''' + adapt("resolveM5Range") + r'''}
 bool resolveH1Range(long fromOldest,long fromNewest,ref long fromStart,ref long fromEnd,ref bool fromLimited){
''' + adapt("resolveH1Range") + r'''}
''' + observation_limit_fixture() + r'''
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var context=new Context();long start=0,end=0;bool limited=false;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && limited && end-start==600000 && end==900300,"M5 capped at 2000 slots");
  oldest=newest-1999*300;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && !limited && start==oldest,"exact M5 limit");
  first=1;visible=2;oldest=newest-300;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && !limited && start==oldest,"short range");
  context.timeFrame=PERIOD_H1;oldest=300000;newest=900000;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && limited && end-start==166*3600 && end==903600,"H1 capped at whole hours");
  oldest=newest-165*3600;
  Check(getVisibleRange(context,ref start,ref end,ref limited) && !limited && start==oldest,"exact H1 limit");
  Check(resolveM5Range(301,899,ref start,ref end,ref limited) && start==300 && end==900 && !limited,"M1 timestamps align to M5 slots");
  Check(resolveH1Range(3600,3600,ref start,ref end,ref limited) && start==3600 && end==7200 && !limited,"one full H1");
  total=0;Check(!getVisibleRange(context,ref start,ref end,ref limited),"no history");total=3000;
  first=-1;Check(!getVisibleRange(context,ref start,ref end,ref limited),"invalid first bar");first=1;
  visible=0;Check(!getVisibleRange(context,ref start,ref end,ref limited),"no visible bars");visible=2;
  oldest=0;Check(!getVisibleRange(context,ref start,ref end,ref limited),"missing oldest");
  oldest=newest+3600;Check(!getVisibleRange(context,ref start,ref end,ref limited),"reversed timestamps");
  Check(fromTiming.phase==observationPrepare,"early return restores preparation phase");
  fromTiming=null;oldest=newest-3600;
  Check(getVisibleRange(context,ref start,ref end,ref limited),"optional timing preserves range result");
  return "PASS range";
 }
}'''
        self.assertIn("PASS range", run_csharp(fixture, "(New-Object RangeFixture).Run()"))

    def test_navigation_uses_hour_representatives_and_skips_missing_hours(self):
        source = r'''
using System;
public class M5ObservationHistoryRecord { public long id,barTime,captureTime;public string correctionState="";public int correctionTimeFrame; }
public class Panel {
 public int filter;public int getSavedCorrectionFilter(){return filter;}
 public long savedTime;public bool isSavedMode(){return true;}
 public long getSavedTime(){return savedTime;}public bool isSavedObservationMode(){return true;}
}
public class Fixture {
 const int PERIOD_H1=16385;long chartId=0;
 Panel panel=new Panel();int shows;
 static int ChartPeriod(long chart){return PERIOD_H1;}
 static int ArraySize<T>(T[] values){return values.Length;}
 static int MathMin(int first,int second){return Math.Min(first,second);}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 void showRecord(M5ObservationHistoryRecord[] rows,int index,int digits){panel.savedTime=rows[index].barTime;shows++;}
 public string Run(){
  var rows=new M5ObservationHistoryRecord[61];
  for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationHistoryRecord{barTime=3600+i*300};
  rows[2].id=2;rows[2].captureTime=7002;
  rows[11].id=11;rows[11].captureTime=7001;
  rows[13].id=13;rows[13].captureTime=8000;
  rows[23].id=23;rows[23].captureTime=8000;
  rows[36].id=36;rows[47].id=47;
  rows[60].id=60;
  panel.savedTime=rows[13].barTime;
  int previousIndex=99,nextIndex=99;
  findAdjacentRecordIndexes(rows,panel.savedTime,ref previousIndex,ref nextIndex);
  Check(previousIndex==2 && nextIndex==47,"one H1 search returns representatives on both sides and skips current and empty hours");
  rows[11].correctionState="APPLIED";rows[11].correctionTimeFrame=16388;
  rows[47].correctionState="APPLIED";rows[47].correctionTimeFrame=15;
  rows[60].correctionState="APPLIED";rows[60].correctionTimeFrame=16388;
  panel.filter=16388;
  findAdjacentRecordIndexes(rows,panel.savedTime,ref previousIndex,ref nextIndex);
  Check(previousIndex==-1 && nextIndex==60,"H4 filter ignores non-representative match and skips M15");
  panel.filter=-1;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,1)==47,"all corrections include M15 on H1 chart");
  panel.filter=0;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,-1)==2,"previous uses last capture, not last M5 timestamp");
  Check(findAdjacentRecordIndex(rows,panel.savedTime,1)==47,"next skips same hour and missing hour, using timestamp fallback");
  Check(navigatePanel(rows,-1,3) && panel.savedTime==rows[2].barTime,"previous selects marker representative");
  Check(!navigatePanel(rows,-1,3) && shows==1,"first hour has no previous");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[23].barTime,"next uses highest ID for equal capture time");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[47].barTime,"next skips empty hour");
  Check(navigatePanel(rows,1,3) && panel.savedTime==rows[60].barTime,"partial newest hour is navigable");
  Check(!navigatePanel(rows,1,3) && shows==4,"last hour has no next");
  panel.savedTime=rows[24].barTime;
  Check(findAdjacentRecordIndex(rows,panel.savedTime,-1)==23 && findAdjacentRecordIndex(rows,panel.savedTime,1)==47,"missing hour can navigate both directions");
  Check(findAdjacentRecordIndex(rows,0,1)==-1 && findAdjacentRecordIndex(rows,3600,0)==-1,"invalid inputs rejected");
  Check(findAdjacentRecordIndex(new M5ObservationHistoryRecord[0],3600,1)==-1,"empty range disables navigation");
  Check(hourBuilds==2,"navigation and button lookups reuse one list until record count changes");
  Check(hourRepresentatives.prepare(rows) && hourRepresentatives.getCount()==6,"missing hours remain in marker list");
  int before=hourBuilds;
  rows[13].captureTime=9000;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[47].barTime,-1)==13 && hourBuilds==before+1,"same-size correction changes representative");
  rows[13].id=0;rows[23].id=0;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[47].barTime,-1)==2,"deleted hour is skipped by navigation");
  rows[24].id=99;rows[24].captureTime=11000;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[47].barTime,-1)==24,"late insert becomes navigable");
  hourAllocationFails=true;invalidateHourRepresentatives();
  Check(findAdjacentRecordIndex(rows,rows[47].barTime,-1)==-1 && !hourRepresentatives.hourRepresentativesReady,"allocation failure never reuses stale list");
  Check(hourRepresentatives.getCount()==0 && hourRepresentatives.getRecordIndex(0)==-1,"failed cache exposes no stale indexes");
  hourAllocationFails=false;
  Check(findAdjacentRecordIndex(rows,rows[47].barTime,-1)==24 && hourRepresentatives.hourRepresentativesReady,"allocation retry rebuilds");
  Check(hourRepresentatives.getRecordIndex(-1)==-1 && hourRepresentatives.getRecordIndex(6)==-1,"invalid list position rejected");
  Check(hourRepresentatives.getRecordIndex(0)==2 && hourRepresentatives.getRecordIndex(2)==24,"cache returns observation indexes");
  var separate=new H1ObservationRepresentativeCache();
  Check(separate.getCount()==0 && separate.getRecordIndex(0)==-1,"new cache empty");
  Check(separate.prepare(rows),"second cache prepared");
  invalidateHourRepresentatives();
  Check(hourRepresentatives.getCount()==0 && hourRepresentatives.getRecordIndex(0)==-1 && separate.getCount()==6,"invalidation isolated");
  before=hourBuilds;Check(hourRepresentatives.prepare(rows) && hourBuilds==before+1,"invalidation rebuilds");
  hourRepresentatives.clear();
  Check(hourRepresentatives.getCount()==0 && hourRepresentatives.getRecordIndex(0)==-1 && hourRepresentatives.hourRepresentativeIndexes.Length==0,"clear frees cache");
  Check(hourRepresentatives.prepare(rows) && hourBuilds==before+2,"clear rebuilds");
  return "PASS";
 }
'''
        source += extracted_methods(observation_drawer_source(), (
            "findAdjacentRecordIndex", "findAdjacentRecordIndexes", "navigationTarget", "navigatePanel",
        )).replace("NULL", "null") + hour_cache_fixture() + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_representatives_keep_missing_hours_and_capture_order(self):
        source = r'''
using System;
public class M5ObservationHistoryRecord { public long id,barTime,captureTime; }
public class Fixture {
    static int ArraySize<T>(T[] values) { return values.Length; }
    static void Check(bool ok) { if(!ok) throw new Exception("hour representative mismatch"); }
    public static string Run() {
        var rows=new M5ObservationHistoryRecord[25];
        for(int i=0;i<rows.Length;i++) rows[i]=new M5ObservationHistoryRecord {barTime=3600+i*300};
        rows[2].id=20;rows[2].captureTime=7001;
        rows[10].id=10;rows[10].captureTime=7000;
        Check(hourRepresentativeIndex(rows,0)==2);
        rows[10].captureTime=7001;rows[10].id=21;
        Check(hourRepresentativeIndex(rows,0)==10);
        Check(hourRepresentativeIndex(rows,10)==-1);
        Check(hourRepresentativeIndex(rows,12)==12);
        rows[24].id=25;
        Check(hourRepresentativeIndex(rows,24)==24);
        rows[2].captureTime=0;rows[10].captureTime=0;
        Check(hourRepresentativeIndex(rows,0)==10);
        Check(hourRepresentativeIndex(rows,-1)==-1 && hourRepresentativeIndex(rows,25)==-1);
        return "PASS";
    }
'''
        source += extracted_methods((ROOT / "Include/Mstng/Database/Query/H1ObservationRepresentative.mqh").read_text(encoding="utf-8-sig"), ("hourRepresentativeIndex",)) + "}"
        self.assertIn("PASS", run_csharp(source, "[Fixture]::Run()"))

    def test_h1_slots_use_h1_series_and_exclude_unknown_future(self):
        controller = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Display/M5ObservationDisplayRange.mqh"
        methods = extracted_methods(controller.read_text(encoding="utf-8-sig"), ("copyDisplayBarTimes",))
        methods = methods.replace("public static int", "public int").replace("MarketContext fromMarketContext, ", "").replace("fromMarketContext", "this.marketContext")
        methods = methods.replace("long[] fromTimes", "ref long[] fromTimes")
        methods = methods.replace("long hours[];", "long[] hours=new long[0];")
        methods = re.sub(r"ArrayResize\((fromTimes),", r"ArrayResize(ref \1,", methods)
        methods = methods.replace("fromEnd - 1, fromTimes)", "fromEnd - 1, ref fromTimes)")
        methods = methods.replace("fromEnd - 1, hours)", "fromEnd - 1, ref hours)")
        source = r'''
using System;
public class Context {public string symbolName="USDJPY"; public int timeFrame=16385;}
public class Fixture {
    const int PERIOD_H1=16385,PERIOD_M5=5;
    Context marketContext=new Context();
    static long[] input={3600,7200};
    static int lastPeriod;
    static int CopyTime(string symbol,int period,long start,long end,ref long[] times) {
        lastPeriod=period;times=(long[])input.Clone();return times.Length;
    }
    static int ArrayResize(ref long[] values,int count) {Array.Resize(ref values,count);return count;}
    static void Check(bool ok) {if(!ok) throw new Exception("H1 slots mismatch");}
    public string Run() {
        long[] times=new long[0];
        Check(copyDisplayBarTimes(3600,10800,7500,ref times)==14 && lastPeriod==PERIOD_H1);
        Check(times[0]==3600 && times[11]==6900 && times[12]==7200 && times[13]==7500);
        Check(copyDisplayBarTimes(3600,10800,7499,ref times)==13 && times[12]==7200);
        input=new long[166];for(int i=0;i<input.Length;i++) input[i]=3600+i*3600;
        Check(copyDisplayBarTimes(3600,601200,601200,ref times)==1992);
        input=new long[167];Check(copyDisplayBarTimes(3600,604800,604800,ref times)==-1);
        input=new long[0];Check(copyDisplayBarTimes(3600,7200,7200,ref times)==-1);
        input=new long[]{3600,3900};marketContext.timeFrame=PERIOD_M5;
        Check(copyDisplayBarTimes(3600,7200,7200,ref times)==2 && lastPeriod==PERIOD_M5);
        return "PASS";
    }
'''
        source += observation_limit_fixture() + methods + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
