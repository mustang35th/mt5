"""Execute boundary matching methods through a C# adapter, without MT5 history.

Pointer validity and price normalization use fixture substitutes. Native MQL
compilation remains necessary; this does not run the full wave builder in MT5.
"""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def matcher_fixture():
    source = (ROOT / 'Include/Mstng/Elliot/Analysis/ElliotHigherBoundaryMatcher.mqh').read_text(encoding='utf-8-sig')
    result = r'''
using System;
public class MarketContext {public string symbolName="USDJPY";public int digits=3;}
public class ZigZagPoint {
 public MarketContext marketContext=new MarketContext();
 public double rate;public bool isPeak;public long barTime,barTimeNext;
}
public class CArrayObj {
 public ZigZagPoint[] points;
 public CArrayObj(params ZigZagPoint[] values){points=values;}
 public int Total(){return points.Length;}
 public ZigZagPoint At(int index){return points[index];}
}
public class Matcher {
 const int POINTER_INVALID=0;
 int CheckPointer(ZigZagPoint point){return point==null?0:1;}
 double NormalizeDouble(double value,int digits){return Math.Round(value,digits,MidpointRounding.AwayFromZero);}
'''
    for name, signature in [
        ('isBoundaryPoint', 'public bool isBoundaryPoint(MarketContext fromMarketContext,ZigZagPoint fromPoint,ZigZagPoint fromHigherPoint,double fromBoundaryRate)'),
        ('getBoundaryRate', 'public bool getBoundaryRate(MarketContext fromMarketContext,CArrayObj fromRawPointList,ZigZagPoint fromHigherPoint,ref double toBoundaryRate)'),
        ('isBoundaryCandidate', 'private bool isBoundaryCandidate(MarketContext fromMarketContext,ZigZagPoint fromPoint,ZigZagPoint fromHigherPoint)'),
    ]:
        result += signature + '{' + method(source, name).replace('ZigZagPoint *', 'ZigZagPoint ') + '}\n'
    return result + r'''}
public class Fixture {
 static void Check(bool condition,string reason){if(!condition)throw new Exception(reason);}
 static ZigZagPoint Point(double rate,bool peak,long time){return new ZigZagPoint{rate=rate,isPeak=peak,barTime=time,barTimeNext=time+60};}
 public static string Run(string scenario){
  var matcher=new Matcher();var context=new MarketContext();
  var higher=Point(150,true,100);higher.barTimeNext=200;
  double boundary=-99;
  if(scenario=="prices"){
   foreach(bool peak in new[]{true,false}){
    higher.isPeak=peak;
    var exact=Point(150.0001,peak,100);var low=Point(149,peak,130);var high=Point(151,peak,170);
    Check(matcher.getBoundaryRate(context,new CArrayObj(low,high,exact),higher,ref boundary) && boundary==150,"exact price preferred over extreme");
    Check(matcher.isBoundaryPoint(context,exact,higher,boundary),"normalized price matches");
    Check(!matcher.isBoundaryPoint(context,low,higher,boundary),"different price rejected");
    Check(matcher.getBoundaryRate(context,new CArrayObj(low,high),higher,ref boundary) && boundary==(peak?151:149),"fallback extreme by peak/valley");
    Check(exact.rate==150.0001 && low.rate==149 && high.rate==151,"input prices unchanged");
   }
  }else if(scenario=="candidates"){
   Check(matcher.isBoundaryPoint(context,Point(150,true,100),higher,150),"start included");
   Check(matcher.isBoundaryPoint(context,Point(150,true,199),higher,150),"inside included");
   Check(!matcher.isBoundaryPoint(context,Point(150,true,200),higher,150),"end excluded");
   Check(!matcher.isBoundaryPoint(context,Point(150,true,99),higher,150),"before start excluded");
   Check(!matcher.isBoundaryPoint(context,Point(150,false,150),higher,150),"wrong peak rejected");
   Check(!matcher.isBoundaryPoint(context,null,higher,150),"invalid pointer rejected");
   var wrong=Point(150,true,150);wrong.marketContext.symbolName="EURUSD";
   Check(!matcher.isBoundaryPoint(context,wrong,higher,150),"wrong lower symbol rejected");
   higher.marketContext.symbolName="EURUSD";
   Check(!matcher.isBoundaryPoint(context,Point(150,true,150),higher,150),"wrong higher symbol rejected");
  }else if(scenario=="empty"){
   Check(!matcher.getBoundaryRate(context,new CArrayObj(),higher,ref boundary) && boundary==-99,"empty leaves output unchanged");
   Check(!matcher.getBoundaryRate(context,new CArrayObj(null,Point(150,false,150),Point(150,true,200)),higher,ref boundary) && boundary==-99,"no valid candidate leaves output unchanged");
  }else if(scenario=="duplicates"){
   var first=Point(150,true,110);var second=Point(150,true,170);
   var points=new CArrayObj(first,second);
   Check(matcher.getBoundaryRate(context,points,higher,ref boundary) && boundary==150,"duplicate boundary rate found");
   Check(matcher.isBoundaryPoint(context,first,higher,boundary) && matcher.isBoundaryPoint(context,second,higher,boundary),"both candidates preserved for caller ambiguity checks");
   Check(points.Total()==2 && Object.ReferenceEquals(points.At(0),first) && Object.ReferenceEquals(points.At(1),second),"input order and identity unchanged");
  }else {throw new Exception("unknown scenario");}
  return "PASS";
 }
}
'''


class HigherBoundaryMatcherTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = matcher_fixture()

    def test_exact_price_and_peak_valley_fallback(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("prices")'))

    def test_half_open_time_symbol_peak_and_pointer(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("candidates")'))

    def test_missing_candidate_preserves_output(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("empty")'))

    def test_duplicate_candidates_remain_available(self):
        self.assertIn('PASS', run_csharp(self.source, '[Fixture]::Run("duplicates")'))


if __name__ == '__main__':
    unittest.main()
