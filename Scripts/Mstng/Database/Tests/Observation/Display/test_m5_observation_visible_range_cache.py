"""Exercise production visible-range caching with controlled time and chart history."""
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_chart_view_cache import direct_view_reads
from Common.test_m5_observation_history_reader import method, run_csharp
from Common.test_m5_observation_history_reader import resolve_refresh_intervals
from Common.test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class


class VisibleRangeCacheTests(unittest.TestCase):
    def test_query_reduction_invalidations_and_failed_read_recovery(self):
        cache = csharp_class(DIRECTORY / 'Observation/Display/M5ObservationVisibleRangeCache.mqh',
                             'M5ObservationVisibleRangeCache')
        cache = cache.replace('datetime &', 'ref long ').replace('bool &', 'ref bool ')
        cache = cache.replace('datetime', 'long').replace('DrawChartViewCache::', 'DrawChartViewCache.')
        body = method((DIRECTORY / 'Observation/Display/M5ObservationDisplayRead.mqh').read_text(
            encoding='utf-8-sig'), 'getVisibleRange')
        body = direct_view_reads(body).replace('::', '.').replace('GetPointer(this.updateTiming)', 'this.updateTiming')
        body = body.replace('fromStart, fromEnd, fromLimited)', 'ref fromStart, ref fromEnd, ref fromLimited)')
        body = body.replace('fromStart, fromEnd, fromLimited,', 'ref fromStart, ref fromEnd, ref fromLimited,')
        body = body.replace('barCount, ref fromStart, ref fromEnd, ref fromLimited);',
                            'barCount, fromStart, fromEnd, fromLimited);')
        source = r'''
using System;
public class Api {}
public static class DrawChartViewCache {public static long revision;public static long getRangeRevision(){return revision;}}
public class Context {public string symbolName="CHFJPY";public int timeFrame=16385;}
public class Timing {public void enter(int phase,ulong time){}}
public class M5ObservationDisplayRange {
 public static int reads;public static bool fail;public static long start=3000,end=4200;public static bool limited=true;
 public static bool getVisibleRange(Context context,ref long first,ref long last,ref bool cap,Timing timing,long selected){
  reads++;if(fail)return false;first=start;last=end;cap=limited;return true;
 }
}
''' + cache + r'''
public class Fixture {
 const int observationSeries=5,observationPrepare=0;
 Context marketContext=new Context();Timing updateTiming=new Timing();
 M5ObservationVisibleRangeCache visibleRangeCache=new M5ObservationVisibleRangeCache();
 int bars=1000;ulong now=1000;long bar=3600,start,end;bool limited;
 int Bars(string symbol,int period){return bars;}ulong GetMicrosecondCount(){return now*1000;}
 bool getVisibleRange(ulong fromNowTick,long fromBarTime,bool fromForce,ref long fromStart,ref long fromEnd,ref bool fromLimited,long fromSelectedBar=0){
''' + body + r'''
 }
 bool Read(bool force=false){return getVisibleRange(now,bar,force,ref start,ref end,ref limited);}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  Check(Read() && M5ObservationDisplayRange.reads==1 && limited,"initial successful range");
  M5ObservationDisplayRange.start=3300;M5ObservationDisplayRange.limited=false;
  for(int i=1;i<30;i++){now=1000+(ulong)i*1000;Check(Read() && start==3000 && limited,"cached range stays consistent");}
  Check(M5ObservationDisplayRange.reads==1,"29 periodic calls avoid chart queries");
  now=31000;Check(Read() && start==3300 && !limited && M5ObservationDisplayRange.reads==2,"30-second boundary without sliding expiry");
  M5ObservationDisplayRange.start=3600;
  Check(Read(true) && start==3600 && M5ObservationDisplayRange.reads==3,"scroll and resize force a fresh range");
  Check(Read(true) && M5ObservationDisplayRange.reads==4,"tester can bypass reuse each time");
  bar+=3600;Check(Read() && M5ObservationDisplayRange.reads==5,"new bar invalidates");
  bars++;Check(Read() && M5ObservationDisplayRange.reads==6,"history expansion invalidates");
  bars--;Check(Read() && M5ObservationDisplayRange.reads==7,"history truncation invalidates");
  now=500;Check(Read() && M5ObservationDisplayRange.reads==8,"monotonic clock rollback invalidates");
  M5ObservationDisplayRange.fail=true;
  Check(!Read(true) && M5ObservationDisplayRange.reads==9,"failed forced refresh is not cached");
  Check(!Read() && M5ObservationDisplayRange.reads==10,"old successful range is not reused after failure");
  M5ObservationDisplayRange.fail=false;
  Check(Read() && M5ObservationDisplayRange.reads==11,"retry recovers immediately");
  visibleRangeCache.invalidate();Check(Read() && M5ObservationDisplayRange.reads==12,"reinitialization clears cache");
  bar=0;Read();Read();Check(M5ObservationDisplayRange.reads==14,"missing current bar cannot seed cache");
  bar=7200;bars=0;Read();Read();Check(M5ObservationDisplayRange.reads==16,"missing history cannot seed cache");
  bars=10;now=1000;Check(Read(),"restore");
  DrawChartViewCache.revision++;now++;Check(Read() && M5ObservationDisplayRange.reads==18,"view change invalidates immediately");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(resolve_refresh_intervals(source), '(New-Object Fixture).Run()'))


if __name__ == '__main__':
    unittest.main()
