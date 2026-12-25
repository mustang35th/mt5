"""Compare shared OHLC and standalone price movement using extracted MQL methods."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def wrap(source, signature):
    name = signature.split('(', 1)[0].split()[-1]
    # The shared extractor only recognizes a subset of MQL return types.
    source = re.sub(r'static (?:double|PriceMovementLevel) ' + name + r'\(', 'static int ' + name + '(', source)
    body = method(source, name).replace('::', '.').replace('NULL', 'null').replace('__FUNCTION__', '"test"')
    body = re.sub(r'MqlRates (\w+)\[\];', r'MqlRates[] \1=new MqlRates[0];', body)
    body = body.replace('OscillatorHistory history;', 'var history=new OscillatorHistory();')
    body = body.replace('ZigZagPriceData *prices', 'ZigZagPriceData prices')
    body = body.replace('MqlTick quote;', 'MqlTick quote=new MqlTick();').replace('datetime ', 'long ')
    body = body.replace('PriceMovementAnalyzer priceMovementAnalyzer;', 'var priceMovementAnalyzer=new PriceMovementAnalyzer();')
    body = body.replace('AverageTrueRange averageTrueRange(', 'var averageTrueRange=new AverageTrueRange(')
    body = body.replace('getAverageRange(rates, fromFirst, averageRange)', 'getAverageRange(rates, fromFirst, ref averageRange)')
    body = body.replace('referenceAtr))', 'ref referenceAtr))').replace(', quote)', ', ref quote)')
    body = body.replace('!= null, rates)', '!= null, ref rates)').replace('required - 1, rates)', 'required - 1, ref rates)')
    body = body.replace('getRequiredRateCount(), fromRates)', 'getRequiredRateCount(), ref fromRates)')
    body = body.replace('0, 2, fromRates)', '0, 2, ref fromRates)')
    return 'public ' + signature + '{' + body + '}\n'


class OscillatorPriceSharingTests(unittest.TestCase):
    def test_rates_scope_fallback_and_freshness(self):
        folder = ROOT / 'Include/Mstng'
        elliot = (folder / 'Elliot/Elliot.mqh').read_text(encoding='utf-8-sig')
        osc = (folder / 'Oscillator/Oscillator.mqh').read_text(encoding='utf-8-sig')
        history = (folder / 'Oscillator/OscillatorHistory.mqh').read_text(encoding='utf-8-sig')
        pm = (folder / 'Analysis/PriceMovementAnalyzer.mqh').read_text(encoding='utf-8-sig')
        profile = (folder / 'Elliot/Profile/ZigZagElliotAnalysisProfile.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
public class ZigZagElliotAnalysisProfile {
''' + wrap(profile, 'static int getAtrPeriod()') + r'''}
public struct MqlRates { public double high,low;public long time; }
public struct MqlTick { public double bid,ask; }
public class MarketContext { public string symbolName="USDJPY";public int timeFrame=5; }
public class Logger { public bool isDebugOutputEnabled(){return false;}public void debug(string a,string b){}public void error(string a,string b){} }
public class LogUtil { public static void printMethodStart(Logger log,string s){}public static void printMethodEnd(Logger log,string s,bool ok){} }
public class RateUtil { public static double getPoint(MarketContext c){return 0.01;}public static int getPipInPoints(MarketContext c){return 1;} }
public class Constant { public static string getBuySell(bool buy){return "BUY";} }
public class OscillatorHandlePool { public OscillatorHandlePool getAverageTrueRangeHandlePool(){return this;} }
public class PriceMovementInfo {
 public bool isValid,isSpreadValid;public int level;public long referenceBarTime;
 public double referenceAtrPips,averageRangePips,activityRatio,rangeSpreadRatio;
 public void resetValues(){isValid=isSpreadValid=false;level=0;referenceBarTime=0;}
}
public class Api {
 public const int PRICE_MOVEMENT_CALM=1,PRICE_MOVEMENT_NORMAL=2,PRICE_MOVEMENT_ACTIVE=3;
 public const double EMPTY_VALUE=double.MaxValue;
 public static MqlRates[] live=new MqlRates[5];
 public static string copies;public static int first,closed,changed;public static bool series,atrOk,quoteOk;
 public static int history,barReads,stages,failStage,atrReads,headReads;public static bool grow,resizePartial;
 public static int Bars(string s,int tf){barReads++;return history;}
 public static bool Stage(int number,int available){
  Check(available==history,"same stage count");
  Check(++stages==number,"required indicator order");
  return number!=failStage;
 }
 public static void Reset(){
  history=120;barReads=stages=failStage=atrReads=headReads=0;grow=resizePartial=false;
  for(int i=0;i<5;i++)live[i]=new MqlRates{time=2000-300*i,high=100+(i==0||i==4?90:i),low=100};
  copies="";first=5;closed=4;changed=-1;series=atrOk=quoteOk=true;
 }
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message+" "+copies);}
 public static int CopyRates(string s,int tf,int start,int count,ref MqlRates[] output){
  copies+=start+"/"+count+" ";output=new MqlRates[count];
  int size=count==5?first:(start==1?closed:Math.Min(2,live.Length));
  if(resizePartial && size>0)Array.Resize(ref output,size);
  if(size>0)Array.Copy(live,start,output,0,size);return size;
 }
 public static int ArraySize(MqlRates[] rates){return rates.Length;}
 public static void ArraySetAsSeries(MqlRates[] rates,bool flag){series=flag;}
 public static bool ArrayGetAsSeries(MqlRates[] rates){return series;}
 public static long iTime(string s,int tf,int i){if(i==0)headReads++;return live[i].time+(i==changed?300:0);}
 public static bool MathIsValidNumber(double d){return !double.IsNaN(d) && !double.IsInfinity(d);}
 public static bool SymbolInfoTick(string s,ref MqlTick q){q.bid=100;q.ask=100.5;return quoteOk;}
 public static uint GetTickCount(){return 0;}public static string StringFormat(string s,params object[] args){return s;}
 public MarketContext marketContext=new MarketContext();public Logger logger=new Logger();
}
public class AverageTrueRange : Api {
 public AverageTrueRange(MarketContext c,OscillatorHandlePool pool){}
 public bool getAtrValue(MarketContext c,int shift,ref double value){atrReads++;Check(shift==4,"ATR shift");value=2;return atrOk;}
}
public class PriceMovementAnalyzer : Api {
 static string IntegerToString(int value){return value.ToString(System.Globalization.CultureInfo.InvariantCulture);}
 static string DoubleToString(double value,int digits){return value.ToString("F"+digits,System.Globalization.CultureInfo.InvariantCulture);}
'''
        args = 'MarketContext fromMarketContext,OscillatorHandlePool fromHandlePool,PriceMovementInfo fromResult'
        for signature in ['static int getRecentBars()', 'static int getReferenceShift()',
                          'static double getCalmUpperRatio()', 'static double getActiveLowerRatio()',
                          'static int getRequiredRateCount()', 'static string getCalculationProfileText()',
                          'static bool getAverageRange(MqlRates[] rates,int fromFirst,ref double fromAverageRange)',
                          'static int classify(double fromRatio)',
                          'static void applySpread(MarketContext fromMarketContext,double fromAverageRange,PriceMovementInfo fromResult)']:
            source += wrap(pm, signature)
        source += wrap(pm, 'bool update(' + args + ')')
        source += wrap(pm[pm.index('bool update(MarketContext'):], 'bool update(' + args + ',MqlRates[] fromRates)')
        source += wrap(pm, 'bool calculate(' + args + ',double pipSize,MqlRates[] rates,int fromFirst)')
        source += r'''}
public class OscillatorHistory : Api {
 int availableBars;long barTime;
'''
        source += wrap(history, 'int capture(MarketContext fromMarketContext,MqlRates[] fromRates)')
        source += wrap(history, 'bool isUnchanged(MarketContext fromMarketContext)')
        source += r'''}
public class Oscillator : Api {
 public PriceMovementInfo priceMovement=new PriceMovementInfo();public bool isBuy;
 public void resetValues(){priceMovement.resetValues();}void initializeMarketContext(MarketContext context){marketContext=context;}
 public void setBuySell(){isBuy=true;}
 bool setStochasticShort(OscillatorHandlePool p,int bars){return Stage(1,bars);}
 bool setStochasticMiddle(OscillatorHandlePool p,int bars){return Stage(2,bars);}
 bool setStochasticLong(OscillatorHandlePool p,int bars){return Stage(3,bars);}
 bool setGmma(OscillatorHandlePool p,int bars){return Stage(4,bars);}
 bool setEma200(OscillatorHandlePool p,int bars){return Stage(5,bars);}
 bool setAtr14(OscillatorHandlePool p){if(grow)history++;return Stage(6,history);}
'''
        args = 'MarketContext fromMarketContext,OscillatorHandlePool oscillatorHandlePool'
        source += wrap(osc, 'bool updateRequiredIndicators(OscillatorHandlePool fromOscillatorHandlePool,int fromAvailableBars)')
        osc = osc[osc.index('bool update(MarketContext'):]
        source += wrap(osc, 'bool update(' + args + ')')
        source += wrap(osc[osc.index('bool update(MarketContext', 1):], 'bool update(' + args + ',MqlRates[] fromRates)')
        source += r'''}
public class ZigZagPriceData {public void beginObservation(MqlRates current,MqlRates previous){Api.Check(current.time==2000 && previous.time==1700,"observation OHLC");}}
public class Ohlc { public void setDataByRates(MqlRates rate){} }
public class Elliot : Api {
 Oscillator oscillator=new Oscillator();bool isBuy;public string buySellLabel;
 Ohlc currentOhlcInfo=new Ohlc(),previousOhlcInfo=new Ohlc();long currentOhlcBarTime,previousOhlcBarTime;
 ZigZagPriceData observationPrices=new ZigZagPriceData();
 ZigZagPriceData GetPointer(ZigZagPriceData data){return data;}
 bool analyzeWaves(Elliot higher,ZigZagPriceData prices){return true;}
'''
        source += wrap(elliot, 'int copyAnalysisRates(bool fromUseMovement,ref MqlRates[] fromRates)')
        source += wrap(elliot, 'bool setOscillator(OscillatorHandlePool oscillatorHandlePool,MqlRates[] fromRates)')
        source += wrap(elliot, 'bool analyze(Elliot elliotHigher,OscillatorHandlePool oscillatorHandlePool,bool fromKeepPrices=false)')
        source += r'''
 public static string Run(){
  var pool=new OscillatorHandlePool();var reader=new Elliot();var result=reader.oscillator.priceMovement;
  Check(PriceMovementAnalyzer.getCalculationProfileText()=="priceMovementVersion=PRICE_MOVEMENT_V1"
    +"|priceMovementRecentBars=3|priceMovementAtrPeriod=14|priceMovementReferenceShift=4"
    +"|priceMovementCalmUpperRatio=0.8|priceMovementActiveLowerRatio=1.2","saved profile unchanged");
  Check(PriceMovementAnalyzer.classify(0.799999)==PRICE_MOVEMENT_CALM
    && PriceMovementAnalyzer.classify(0.8)==PRICE_MOVEMENT_NORMAL
    && PriceMovementAnalyzer.classify(1.199999)==PRICE_MOVEMENT_NORMAL
    && PriceMovementAnalyzer.classify(1.2)==PRICE_MOVEMENT_ACTIVE,"threshold inclusivity");
  for(int i=1;i<=6;i++){
   Reset();failStage=i;
   Check(!reader.analyze(null,pool) && stages==i && barReads==1 && atrReads==0 && !result.isValid,
      "required failure stops before optional movement and final history read");
  }
  Reset();Check(reader.oscillator.update(reader.marketContext,pool) && copies=="1/4 "
    && barReads==2 && headReads==2,"standalone snapshots the opening time and checks again");
  Reset();Check(reader.analyze(null,pool,true) && copies=="0/5 ","combined request");
  Check(stages==6 && barReads==2 && headReads==1,"one opening and closing history read");
  Check(reader.currentOhlcBarTime==2000 && reader.previousOhlcBarTime==1700 && result.referenceBarTime==1700,"OHLC shifts");
  Check(result.isValid && result.isSpreadValid && result.rangeSpreadRatio==4 && result.averageRangePips==200
    && result.referenceAtrPips==200 && result.level==PRICE_MOVEMENT_NORMAL && result.activityRatio==1,"closed range");
  var legacy=new PriceMovementAnalyzer();var reference=new PriceMovementInfo();
  Check(legacy.update(reader.marketContext,pool,reference) && copies=="0/5 1/4 " && result.level==reference.level
    && result.referenceBarTime==reference.referenceBarTime && result.activityRatio==reference.activityRatio,"standalone parity");
  foreach(int count in new[]{-1,0,1,2,3,4}){
   Reset();first=count;
   Check(reader.analyze(null,pool) && result.isValid && copies=="0/5 0/2 1/4 ","allocated size differs from result");
   Reset();first=count;resizePartial=true;
   Check(reader.analyze(null,pool) && result.isValid && copies==(count<2?"0/5 0/2 1/4 ":"0/5 1/4 "),"partial OHLC fallback");
  }
  Reset();first=3;resizePartial=true;changed=0;
  Check(!reader.analyze(null,pool) && !result.isValid && copies=="0/5 1/4 ","partial OHLC also checks current bar");
  Reset();first=3;closed=2;Check(reader.analyze(null,pool) && !result.isValid,"missing range stays optional");
  Reset();Check(!reader.analyze(null,null) && copies=="0/2 ","no unused history request");
  foreach(int shift in new[]{1,4}){Reset();changed=shift;Check(reader.analyze(null,pool) && !result.isValid,"rollover");}
  Reset();grow=true;Check(!reader.analyze(null,pool) && !result.isValid && barReads==2,"new history discarded");
  grow=false;stages=0;Check(reader.analyze(null,pool) && result.isValid && copies=="0/5 0/5 ","fresh retry");
  Reset();changed=0;Check(!reader.analyze(null,pool) && !result.isValid,"new bar with unchanged count");
  Reset();atrOk=false;Check(reader.analyze(null,pool) && !result.isValid,"ATR failure");
  Reset();quoteOk=false;Check(reader.analyze(null,pool) && result.isValid && !result.isSpreadValid,"no spread");
  Reset();live[2].high=double.NaN;Check(reader.analyze(null,pool) && !result.isValid,"bad range");
  Reset();live[3].high+=6;Check(reader.analyze(null,pool) && result.activityRatio==2 && result.level==PRICE_MOVEMENT_ACTIVE,"new analysis");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Elliot]::Run()'))


if __name__ == '__main__':
    unittest.main()
