"""Run production stochastic counting against an independent full-range baseline."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax


class StochasticStagedCopyTests(unittest.TestCase):
    def test_counts_boundaries_failures_and_copy_volume(self):
        stochastic = (ROOT / 'Include/Mstng/Oscillator/Stochastic.mqh').read_text(encoding='utf-8-sig')
        selected = stochastic[stochastic.index('bool getCrossCount(MarketContext'):]
        body = syntax(method(selected, 'getCrossCount'))
        body = re.sub(r'double (\w+)\[\];', r'double[] \1=new double[0];', body)
        body = body.replace('copyBars, mainBuffer)', 'copyBars, ref mainBuffer)')
        body = body.replace('copyBars, signalBuffer)', 'copyBars, ref signalBuffer)')
        body = body.replace('__FUNCTION__', '"test"')
        direction = syntax(method(stochastic, 'isPlus')).replace('__FUNCTION__', '"test"')
        history = (ROOT / 'Include/Mstng/Oscillator/OscillatorHistory.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
public class MarketContext {public string symbolName="USDJPY",timeFrameLabel="M1";public int timeFrame=1;}
public class Logger {public bool isDebugOutputEnabled(){return false;}public void error(string name,string message){}public void debug(string name,string message){}}
public class StringUtil {public static string addSign(int count){return count.ToString();}}
public class ZigZagElliotAnalysisProfile {
 public static int getStochasticLookback(){return 100;}
 public static bool isStochasticBuyDirection(double main,double signal){return main>=signal;}
}
public class OscillatorHistory : Api {
 public static int resolveBars(MarketContext fromMarketContext,int fromAvailableBars){
''' + method(history, 'resolveBars') + r'''}
}
public class Api {
 public static double[] main,signal;public static int calls,volume,failCall,partialCall,mutateCall;
 public static bool initialized=true;
 public static int barReads;public static int Bars(string symbol,int frame){barReads++;return main.Length;}
 public static void ArraySetAsSeries(double[] values,bool series){}
 public static void ResetLastError(){}public static int GetLastError(){return 0;}public static uint GetTickCount(){return 0;}
 public static double MathMin(double first,double second){return Math.Min(first,second);}
 public static string StringFormat(string format,params object[] values){return format;}
 public static int CopyBuffer(int handle,int index,int start,int count,ref double[] output){
  calls++;volume+=count;
  if(calls==mutateCall){for(int i=0;i<main.Length;i++){main[i]=i<2?0:2;signal[i]=1;}}
  if(calls==failCall)return -1;
  int copied=Math.Min(count,main.Length-start);if(calls==partialCall)copied=Math.Max(0,copied-1);
  output=new double[copied];Array.Copy(index==0?main:signal,start,output,0,copied);return copied;
 }
 public static void Reset(int size,int run,bool buy=true,int start=0){
  main=new double[size];signal=new double[size];calls=volume=failCall=partialCall=mutateCall=0;initialized=true;
  for(int i=0;i<size;i++){signal[i]=1;main[i]=((i-start<run)==buy)?2:0;}
 }
 public static int Full(int start){
  int maximum=Math.Min(100,main.Length-start);bool buy=main[start]>=signal[start];int result=0;
  for(int i=0;i<maximum;i++){if((main[start+i]>=signal[start+i])!=buy)break;result++;}
  return buy?result:-result;
 }
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Stochastic : Api {
 public MarketContext marketContext=new MarketContext();public Logger logger=new Logger();public int handle=1;
 public double main0=99,signal0=98;
 void initializeMarketContext(MarketContext context){marketContext=context;}
 bool ensureInitialized(MarketContext context){return initialized;}
 public bool isPlus(double main,double signal){
''' + direction + r'''}
 public bool getCrossCount(MarketContext fromMarketContext,int start,ref int count,int fromAvailableBars=-1){
''' + body + r'''}
}
public class Fixture : Api {
 static int Read(Stochastic stochastic,int start=0){int count=123;Check(stochastic.getCrossCount(new MarketContext(),start,ref count),"copy success");return count;}
 public static string Run(){
  foreach(int size in new[]{1,2,15,16,17,31,32,33,99,100,101,130})
  foreach(int run in new[]{1,2,14,15,16,17,30,31,32,33,98,99,100,101,130})
  foreach(int start in new[]{0,1,7}) foreach(bool buy in new[]{true,false}){
   if(size<=start)continue;Reset(size,run,buy,start);var stochastic=new Stochastic();
   int expected=Full(start);Check(Read(stochastic,start)==expected,"full-read parity at stage/history/shift boundary");
   Check(stochastic.main0==main[start] && stochastic.signal0==signal[start],"current values preserved");
  }
  Reset(130,130);barReads=0;int sharedCount=0;
  Check(!new Stochastic().getCrossCount(new MarketContext(),0,ref sharedCount,0)
    && barReads==0 && calls==0,"shared zero bars must not query or copy");
  Check(new Stochastic().getCrossCount(new MarketContext(),0,ref sharedCount,20) && sharedCount==20 && barReads==0,"shared count bounds the search");
  Check(Read(new Stochastic())==100 && barReads==1,"standalone reads its own history");
  var random=new Random(1234);
  for(int j=0;j<500;j++){
   Reset(130,130);for(int i=0;i<130;i++){main[i]=random.Next(0,3);signal[i]=random.Next(0,3);}
   int start=random.Next(0,15);Check(Read(new Stochastic(),start)==Full(start),"random full-read parity including ties");
  }
  Reset(130,2);Check(Read(new Stochastic())==2 && volume==32 && calls==2,"short runs use 16 per buffer");
  Reset(130,16);Check(Read(new Stochastic())==16 && volume==96 && calls==4,"16 requires next stage to find boundary");
  Reset(130,32);Check(Read(new Stochastic())==32 && volume==298 && calls==6,"32 requires final stage");
  Reset(130,130);Check(Read(new Stochastic())==100 && volume==298,"long run capped at 100");
  Reset(130,130);for(int i=0;i<130;i++)main[i]=signal[i];Check(Read(new Stochastic())==100,"ties remain BUY");
  for(int failure=1;failure<=6;failure++)foreach(bool partial in new[]{false,true}){
   Reset(130,130);if(partial)partialCall=failure;else failCall=failure;
   var stochastic=new Stochastic();int count=9;
   Check(!stochastic.getCrossCount(new MarketContext(),0,ref count),"failure in either buffer at any stage");
   Check(count==0 && stochastic.main0==99 && stochastic.signal0==98,"no partial output published");
  }
  Reset(130,130);mutateCall=3;var changed=new Stochastic();Check(Read(changed)==-2 && changed.main0==0,"expanded range rereads latest prefix");
  foreach(int start in new[]{-1,130,131}){Reset(130,2);int count=5;Check(!new Stochastic().getCrossCount(new MarketContext(),start,ref count) && count==0 && calls==0,"invalid shift");}
  Reset(0,0);int emptyCount=5;Check(!new Stochastic().getCrossCount(new MarketContext(),0,ref emptyCount) && emptyCount==0,"empty history");
  Reset(130,2);initialized=false;int invalidCount=5;Check(!new Stochastic().getCrossCount(new MarketContext(),0,ref invalidCount) && invalidCount==0,"unavailable handle");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
