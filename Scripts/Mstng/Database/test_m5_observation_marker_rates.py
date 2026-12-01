"""Exercise production bulk marker lookup and coordinate bookkeeping with API stubs."""
import unittest

from test_m5_observation_history_reader import DRAWER, extracted_methods, run_csharp


class MarkerRatesTests(unittest.TestCase):
    def test_bulk_lookup_failure_refresh_and_hourly_coordinates(self):
        methods = extracted_methods(DRAWER.read_text(encoding="utf-8-sig"),
                                    ("prepareMarkerRates", "findMarkerRateIndex", "drawMarker"))
        methods = methods.replace("ENUM_TIMEFRAMES", "int")
        methods = methods.replace("endTime, this.markerRates)", "endTime, ref this.markerRates)")
        methods = methods.replace("positionX, positionY) ||", "ref positionX, ref positionY) ||")
        source = r'''
using System;
using System.Linq;
public class MqlRates { public long time; public double low; }
public class M5ObservationHistoryRecord {
    public long barTime,id=1; public bool isPreviousRun;
    public int[] frames={0,1,2,3,4,5,6};
}
public class Fixture {
    const int PERIOD_H1=16385,clrSilver=10,clrDimGray=11,clrGold=12,ANCHOR_CENTER=0;
    int chartId=0,markerRateCount,markerCount,calls,lastPeriod,lastColor;
    long selectedTime,lastStart,lastEnd,convertedTime;
    double convertedLow;
    bool fail;
    int nextX=30,nextY=40;
    string lastName,lastText;
    MqlRates[] markerRates=new MqlRates[0],input=new MqlRates[0];
    int[] markerXs=new int[20],markerYs=new int[20],markerIndexes=new int[20];
    static int ArraySize<T>(T[] values) {return values.Length;}
    static int MathMax(int left,int right) {return Math.Max(left,right);}
    static int MathMin(int left,int right) {return Math.Min(left,right);}
    static string IntegerToString(long value) {return value.ToString();}
    static int waveColor(int value) {return value;}
    int CopyRates(string symbol,int period,long start,long end,ref MqlRates[] rates) {
        calls++;lastPeriod=period;lastStart=start;lastEnd=end;
        if(fail) return -1;
        rates=input.Where(rate=>rate.time>=start && rate.time<=end).ToArray();return rates.Length;
    }
    bool ChartTimePriceToXY(int chart,int pane,long time,double low,ref int x,ref int y) {
        convertedTime=time;convertedLow=low;x=nextX;y=nextY;return true;
    }
    bool drawLabel(string name,string text,int x,int y,int size,int color,string tip,int z,int anchor) {
        lastName=name;lastText=text;lastColor=color;return true;
    }
    static void Check(bool ok) {if(!ok) throw new Exception("marker rates mismatch");}
    public string Run() {
        var rows=new[]{new M5ObservationHistoryRecord{barTime=3600},
            new M5ObservationHistoryRecord{barTime=3900},new M5ObservationHistoryRecord{barTime=4200}};
        input=new[]{new MqlRates{time=3600,low=1.1},new MqlRates{time=4200,low=1.2}};
        Check(prepareMarkerRates(rows,"EURUSD",5) && calls==1 && lastStart==3600 && lastEnd==4200);
        Check(drawMarker(rows[0],0,100,100,5) && !drawMarker(rows[1],1,100,100,5));
        Check(drawMarker(rows[2],2,100,100,5) && calls==1 && markerCount==2);
        Check(markerIndexes[1]==2 && markerXs[1]==30 && markerYs[1]==52);
        Check(convertedTime==4200 && convertedLow==1.2 && lastColor==6);
        input[1].low=0.9;
        Check(prepareMarkerRates(rows,"EURUSD",1) && lastPeriod==1 && calls==2);
        nextY=200;Check(drawMarker(rows[2],2,100,100,1) && convertedLow==0.9 && markerYs[2]==76);
        nextY=-200;Check(drawMarker(rows[0],0,100,100,1) && markerYs[3]==18);
        nextX=4;Check(!drawMarker(rows[0],0,100,100,1) && markerCount==4);nextX=30;
        fail=true;Check(!prepareMarkerRates(rows,"EURUSD",5) && findMarkerRateIndex(3600)==-1);
        Check(!drawMarker(rows[0],0,100,100,5));fail=false;
        input=new MqlRates[0];Check(!prepareMarkerRates(rows,"EURUSD",5));
        int before=calls;Check(!prepareMarkerRates(new M5ObservationHistoryRecord[0],"EURUSD",5) && calls==before);
        input=new[]{new MqlRates{time=3600,low=1.3}};
        var hourly=new[]{rows[1],rows[2]};
        Check(prepareMarkerRates(hourly,"EURUSD",PERIOD_H1) && lastPeriod==PERIOD_H1);
        Check(lastStart==3600 && lastEnd==3600 && drawMarker(rows[2],2,100,100,PERIOD_H1));
        Check(convertedTime==3600 && lastName=="Marker-4200" && lastColor==4);
        selectedTime=3900;Check(drawMarker(rows[2],2,100,100,PERIOD_H1) && lastColor==clrGold);
        selectedTime=0;rows[2].id=0;
        Check(drawMarker(rows[2],2,100,100,PERIOD_H1) && lastText=="?" && lastColor==clrDimGray);
        input[0].low=0;Check(!drawMarker(rows[2],2,100,100,PERIOD_H1));
        return "PASS";
    }
'''
        self.assertIn("PASS", run_csharp(source + methods + "}", "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
