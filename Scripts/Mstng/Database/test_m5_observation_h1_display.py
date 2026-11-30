"""Exercise production hourly grouping and H1-only price-series access."""
import re
import unittest

from test_m5_observation_history_reader import ROOT, DRAWER, extracted_methods, run_csharp


class M5ObservationH1Tests(unittest.TestCase):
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
        source += extracted_methods(DRAWER.read_text(encoding="utf-8-sig"), ("hourRepresentativeIndex",)) + "}"
        self.assertIn("PASS", run_csharp(source, "[Fixture]::Run()"))

    def test_h1_slots_use_h1_series_and_exclude_unknown_future(self):
        controller = ROOT / "Include/Mstng/Indicator/ZigZagElliot/M5ObservationDisplayController.mqh"
        methods = extracted_methods(controller.read_text(encoding="utf-8-sig"), ("copyDisplayBarTimes",))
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
        source += methods + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
