"""Exercise Monitor preparation using production methods and controlled MT5 APIs."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def readiness_fixture():
    source = (MONITOR / 'Evaluation/ZigZagElliotMonitorAnalysisReadiness.mqh').read_text(encoding='utf-8-sig')
    fixture = r'''
using System;using System.Collections.Generic;
public class Api {
 public static int _Period=PERIOD_M1;
 public const int PERIOD_CURRENT=0,PERIOD_MN1=8,PERIOD_W1=7,PERIOD_D1=6,PERIOD_H4=5,PERIOD_H1=4,PERIOD_M15=3,PERIOD_M5=2,PERIOD_M1=1;
 public const int SERIES_SYNCHRONIZED=1,INVALID_HANDLE=-1;
 public const double EMPTY_VALUE=double.MaxValue;
 public static int[] bars=new int[9],copied=new int[9],calculated=new int[90];
 public static bool[] synced=new bool[9],syncAfterCopy=new bool[9];
 public static List<string> rateCalls=new List<string>(),bufferCalls=new List<string>();
 public static int badHandle=-99,badBuffer;public static bool copyFails;public static double probeValue=1;
 public static void Reset(){
  for(int i=1;i<=8;i++){bars[i]=206;copied[i]=206;synced[i]=true;syncAfterCopy[i]=true;}
  bars[8]=copied[8]=61;for(int i=0;i<90;i++)calculated[i]=1000;
  rateCalls.Clear();bufferCalls.Clear();badHandle=-99;badBuffer=0;copyFails=false;probeValue=1;
  ZigZagElliotAnalysisProfile.skip=true;
 }
 public static bool SeriesInfoInteger(string symbol,int frame,int property){return synced[frame];}
 public static int Bars(string symbol,int frame){Check(symbol=="CHFJPY","requested symbol");return bars[frame];}
 public static int CopyRates(string symbol,int frame,int shift,int count,object[] rates){
  Check(symbol=="CHFJPY" && shift==0,"history arguments");rateCalls.Add(frame+":"+count);synced[frame]=syncAfterCopy[frame];return copied[frame];
 }
 public static int BarsCalculated(int handle){return calculated[handle];}
 public static int CopyBuffer(int handle,int buffer,int shift,int count,double[] values){
  Check(shift==0 && count==1,"one latest-value probe");bufferCalls.Add(handle+":"+buffer);
  bool bad=handle==badHandle && buffer==badBuffer;values[0]=bad?probeValue:1;return bad && copyFails?0:1;
 }
 public static int MathMin(int a,int b){return Math.Min(a,b);}public static int MathMax(int a,int b){return Math.Max(a,b);}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static void ResetLastError(){}public static int GetLastError(){return 4806;}
 public static string IntegerToString(int value){return value.ToString();}
 public static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
}
public class TimeUtil {public static string convertTimeFrameToString(int frame){return "TF"+frame;}}
public class ZigZagElliotAnalysisProfile {
 public static bool skip=true;public static int getStochasticLookback(){return 400;}
 public static int getGmmaTrendLookback(){return 500;}public static int getGmmaCrossLookback(){return 700;}
 public static int getEma200CompareBarIndex(){return 2;}public static int getEma200CloseShift(){return 1;}
 public static int getEma200CountBars(){return 3;}public static bool isEma200SkippedForMn1(){return skip;}
}
public class HandlePool {
 int kind;public HandlePool(int value){kind=value;}public int getHandle(int frame){return frame*10+kind;}
 public int getEma30Handle(int frame){return frame*10+3;}public int getEma60Handle(int frame){return frame*10+4;}
 public int getEma200Handle(int frame){return frame*10+6;}
}
public class OscillatorHandlePool {
 public HandlePool getStochasticShortHandlePool(){return new HandlePool(0);}
 public HandlePool getStochasticMiddleHandlePool(){return new HandlePool(1);}
 public HandlePool getStochasticLongHandlePool(){return new HandlePool(2);}
 public HandlePool getGmmaHandlePool(){return new HandlePool(3);}
 public HandlePool getAverageTrueRangeHandlePool(){return new HandlePool(5);}
 public HandlePool getEma200HandlePool(){return new HandlePool(6);}
}
public class Readiness:Api {
'''
    frames = (ROOT / 'Include/Mstng/Elliot/ElliotTimeFrameRange.mqh').read_text(encoding='utf-8-sig')
    fixture += 'class ElliotTimeFrameRange:Api {public static int requiredBars(int fromTimeFrame){' + method(frames, 'requiredBars') + '}'
    fixture += 'public static int size(){' + method(frames, 'size') + '}'
    for name in ('indexOf', 'countThrough'):
        fixture += 'public static int ' + name + '(int fromTimeFrame){' + syntax(method(frames, name)) + '}'
    order = method(frames, 'at').replace('static ENUM_TIMEFRAMES supportedTimeFrames[]', 'int[] supportedTimeFrames')
    fixture += 'public static int at(int fromIndex){' + order + '}}'
    signatures = {
        'prepareHistory': 'public bool prepareHistory(string fromSymbolName)',
        'prepareOscillatorData': 'public bool prepareOscillatorData(string fromSymbolName,OscillatorHandlePool fromPool,ref string fromWaitingMessage)',
        'isIndicatorDataReady': 'public bool isIndicatorDataReady(int fromHandle,int fromBufferCount,int fromRequiredBars,ref string fromDetail)',
    }
    for name, signature in signatures.items():
        body = syntax(method(source, name))
        body = body.replace('ENUM_TIMEFRAMES timeFrame', 'int timeFrame')
        body = body.replace('MqlRates rates[];', 'object[] rates=new object[0];')
        body = body.replace('OscillatorHandlePool *pool', 'OscillatorHandlePool pool')
        body = body.replace('requiredBars, detail)', 'requiredBars, ref detail)')
        fixture += signature + '{' + body + '}\n'
    return fixture + '}\n'


class MonitorAnalysisReadinessTests(unittest.TestCase):
    def test_history_requests_only_missing_series_and_checks_all_frames(self):
        script = r'''
public class Fixture:Api {
 public static string Run(){
  Reset();var ready=new Readiness();Check(ready.prepareHistory("CHFJPY") && rateCalls.Count==0,"ready series skipped");
  synced[8]=false;bars[1]=100;
  Check(ready.prepareHistory("CHFJPY") && string.Join(",",rateCalls.ToArray())=="8:61,1:206","MN1 and ordinary required counts and traversal order");
  Reset();synced[8]=false;copied[8]=60;synced[1]=false;
  Check(!ready.prepareHistory("CHFJPY") && rateCalls.Count==2,"short copy fails but later frames still requested");
  Reset();synced[8]=false;syncAfterCopy[8]=false;
  Check(!ready.prepareHistory("CHFJPY"),"copied bars without synchronization remain waiting");
  Reset();_Period=PERIOD_M5;synced[1]=false;copied[1]=0;synced[2]=false;
  Check(ready.prepareHistory("CHFJPY") && string.Join(",",rateCalls.ToArray())=="2:206","M5 skips missing M1 history");
  return "PASS history readiness";
 }
}
'''
        self.assertIn('PASS history readiness', run_csharp(readiness_fixture() + script, '[Fixture]::Run()'))

    def test_buffer_failures_required_counts_and_first_wait_message(self):
        script = r'''
public class Fixture:Api {
 public static string Run(){
  Reset();var ready=new Readiness();var pool=new OscillatorHandlePool();string text="old";
  Check(!ready.prepareOscillatorData("CHFJPY",null,ref text) && text=="指標ハンドルの準備待ち","null pool");
  Check(ready.prepareOscillatorData("CHFJPY",pool,ref text) && text=="" && bufferCalls.Count==79 && !bufferCalls.Contains("86:0"),"all buffers and MN1 EMA omission");
  Reset();ZigZagElliotAnalysisProfile.skip=false;
  Check(ready.prepareOscillatorData("CHFJPY",pool,ref text) && bufferCalls.Count==80 && bufferCalls.Contains("86:0"),"MN1 EMA enabled by profile");
  Reset();calculated[80]=60;calculated[10]=0;
  Check(!ready.prepareOscillatorData("CHFJPY",pool,ref text) && text=="TF8 Stochastic短期 計算準備待ち 60/61" && bufferCalls.Contains("16:0"),"clamp required bars and keep first reason while probing remaining frames");
  Reset();bars[8]=1000;calculated[80]=400;
  Check(!ready.prepareOscillatorData("CHFJPY",pool,ref text) && text.Contains("400/401"),"stochastic lookback plus one");
  Reset();bars[8]=1000;calculated[83]=700;
  Check(!ready.prepareOscillatorData("CHFJPY",pool,ref text) && text=="TF8 GMMA30 計算準備待ち 700/701","maximum GMMA lookback plus one");
  Reset();calculated[16]=4;
  Check(!ready.prepareOscillatorData("CHFJPY",pool,ref text) && text=="TF1 EMA200 計算準備待ち 4/5","EMA compare and close-range requirements");
  Reset();bars[8]=0;
  Check(!ready.prepareOscillatorData("CHFJPY",pool,ref text) && text=="TF8 価格履歴の準備待ち" && bufferCalls.Count==70,"missing price history does not suppress later frames");
  Reset();Check(!ready.isIndicatorDataReady(-1,1,1,ref text) && bufferCalls.Count==0,"invalid handle does not probe");
  Check(!ready.isIndicatorDataReady(10,1,0,ref text),"invalid required count");
  calculated[10]=0;Check(!ready.isIndicatorDataReady(10,2,10,ref text) && bufferCalls.Count==1,"insufficient calculation prompts one buffer only");
  badHandle=10;copyFails=true;Check(!ready.isIndicatorDataReady(10,2,10,ref text) && text=="計算準備待ち code=4806","short calculation probe failure");
  calculated[10]=1000;badBuffer=1;
  Check(!ready.isIndicatorDataReady(10,2,10,ref text) && text=="データ取得待ち code=4806","second buffer failure");
  copyFails=false;
  foreach(double value in new[]{double.NaN,double.PositiveInfinity,EMPTY_VALUE}){
   probeValue=value;Check(!ready.isIndicatorDataReady(10,2,10,ref text) && text=="有効値の計算待ち","invalid latest value");
  }
  probeValue=0;Check(ready.isIndicatorDataReady(10,2,10,ref text) && text=="","zero is a valid value and clears previous reason");
  return "PASS oscillator readiness";
 }
}
'''
        self.assertIn('PASS oscillator readiness', run_csharp(readiness_fixture() + script, '[Fixture]::Run()'))

    def test_evaluator_keeps_preparation_and_analysis_order(self):
        source = (MONITOR / 'Evaluation/ZigZagElliotMonitorEvaluator.mqh').read_text(encoding='utf-8-sig')
        evaluate = method(source, 'evaluate')
        stages = ['beginEvaluation', 'prepareQuote', 'evaluateStrength', 'prepareAnalysis', 'finish']
        calls = [evaluate.index('this.' + name + '(') for name in stages]
        self.assertEqual(calls, sorted(calls))
        self.assertEqual(evaluate.count('this.finish('), 1)
        body = ''.join(method(source, name) for name in stages[:-1]) + evaluate
        self.assertEqual(body.count('::getFreshQuote('), 3)
        self.assertEqual(body.count('fromResult.reset()'), 1)
        phases = ['fromResult.details.checkStrength(', 'this.analysisReadiness.prepareHistory(',
                  'fromState.prepareAnalysisResources(', 'this.analysisReadiness.prepareOscillatorData(',
                  'fromResult.analysisAttempted = true', 'ZigZagElliotMonitorAnalysisRunner::evaluateAnalysis(']
        offsets = [body.index(phase) for phase in phases]
        self.assertEqual(offsets, sorted(offsets))
        self.assertIn('fromState.oscillatorHandlePool, oscillatorWaitingMessage', body)
        self.assertIn('fromResult.setPending(oscillatorWaitingMessage,', body)
        self.assertNotIn('bool isIndicatorDataReady(', source)


if __name__ == '__main__':
    unittest.main()
