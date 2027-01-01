"""Execute production M5 EMA gates with C# data stubs; no MT5/backtest simulation."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import DIRECTORY, code_only, method, run_csharp, syntax


class M5IndicatorEmaTests(unittest.TestCase):
    def test_adopted_d1_wave_direction_preserves_m15_m5_wave_gates(self):
        indicator = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M5Indicator.mqh').read_text(encoding='utf-8-sig')
        parent = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M5.mqh').read_text(encoding='utf-8-sig')

        def wrap(source, name, signature):
            body = syntax(method(source, name))
            body = re.sub(r'\b(Elliot|ZigZagPoint)\s*\*', r'\1 ', body)
            body = body.replace('ExpertAdvisorMtf3In3M5.', 'base.')
            return 'public ' + signature + '{' + body + '}\n'

        fixture = r'''
using System;
public class Api {public const int PERIOD_M5=5,PERIOD_M15=15,PERIOD_D1=16408;}
public class Context {public int timeFrame;public string symbolName="USDJPY";}
public class ZigZagPoint {public string elliotLabel="1";}
public class Wave {public bool isUptrend=true,isConfirmed=false;}
public class Elliot {
 public Context marketContext;public bool isBuy=true;public ZigZagPoint point=new ZigZagPoint();public Wave wave=new Wave();
 public Elliot(int frame){marketContext=new Context{timeFrame=frame};}
 public ZigZagPoint getLatestPoint(){return point;}public Wave getLatestWave(){return wave;}
}
public class Analysis : Api {
 public Elliot d1=new Elliot(PERIOD_D1),m15=new Elliot(PERIOD_M15);
 public Elliot getElliot(int frame){return frame==PERIOD_D1?d1:m15;}
}
public class Legacy : Api {
 public Context marketContext=new Context{timeFrame=PERIOD_M5};public bool isBuy=true,isD1ToM5EntryPolicyEnabled=true;
 public Analysis elliotAll=new Analysis();public Elliot elliotCurrent=new Elliot(PERIOD_M5);
 public bool isFifthWaveEntryAllowed(){return true;}
'''
        fixture += wrap(parent, 'isEntryWave', 'bool isEntryWave(Elliot fromElliot)')
        fixture += wrap(parent, 'isTimeFrameWaveConditionMatched', 'virtual bool isTimeFrameWaveConditionMatched()')
        shared = (DIRECTORY / 'Entry/Mtf3In3IndicatorEntryFilter.mqh').read_text(encoding='utf-8-sig')
        fixture += '}\npublic class Mtf3In3IndicatorEntryFilter : Api {\n'
        fixture += wrap(shared, 'matchesLatestWaveDirection',
                        'static bool matchesLatestWaveDirection(Elliot fromDaily,bool fromIsBuy)')
        fixture += wrap(shared, 'matchesDailyWave',
                        'static bool matchesDailyWave(Analysis fromAdopted,string fromSymbol,bool fromIsBuy)')
        fixture += '}\npublic class Strategy : Legacy {\n'
        fixture += wrap(indicator, 'isTimeFrameWaveConditionMatched', 'override bool isTimeFrameWaveConditionMatched()')
        fixture += r'''
 static void Check(bool value,string message){if(!value)throw new Exception(message);}
 public static string Run(){
  foreach(bool side in new[]{true,false}){
   var original=new Analysis();original.d1.wave.isUptrend=!side;
   var strategy=new Strategy{isBuy=side};strategy.elliotAll.d1.wave.isUptrend=side;
   strategy.elliotAll.d1.isBuy=!side;
   foreach(string d1Label in new[]{"1","2","3","4","5","A","B","C"}){
    strategy.elliotAll.d1.point.elliotLabel=d1Label;
    foreach(bool confirmed in new[]{true,false}){
     strategy.elliotAll.d1.wave.isConfirmed=confirmed;
     Check(strategy.isTimeFrameWaveConditionMatched(),"adopted wave used independently of D1 number, confirmation and BuySell");
    }
   }
   foreach(string m15 in new[]{"1","2","3","4","5","A","C"}){
    foreach(string m5 in new[]{"1","2","3","4","5","A","C"}){
     strategy.elliotAll.m15.point.elliotLabel=m15;strategy.elliotCurrent.point.elliotLabel=m5;
     Check(strategy.isTimeFrameWaveConditionMatched()==((m15=="1"||m15=="3"||m15=="5")&&(m5=="1"||m5=="3"||m5=="5")),"existing two-frame main waves retained");
    }
   }
   strategy.elliotAll.m15.point.elliotLabel=strategy.elliotCurrent.point.elliotLabel="1";
   strategy.elliotAll.d1.isBuy=side;strategy.elliotAll.d1.wave.isUptrend=!side;
   Check(!strategy.isTimeFrameWaveConditionMatched(),"aligned BuySell cannot bypass opposite wave");
   strategy.elliotAll=original;Check(!strategy.isTimeFrameWaveConditionMatched(),"original adopted wave also checked");
  }
  var item=new Strategy();item.elliotAll.d1=null;Check(!item.isTimeFrameWaveConditionMatched(),"missing D1");
  item=new Strategy();item.elliotAll.d1.wave=null;Check(!item.isTimeFrameWaveConditionMatched(),"missing wave");
  item=new Strategy();item.elliotAll.d1.point=null;Check(!item.isTimeFrameWaveConditionMatched(),"missing point");
  item=new Strategy();item.elliotAll.d1.marketContext.symbolName="EURUSD";Check(!item.isTimeFrameWaveConditionMatched(),"wrong symbol");
  item=new Strategy();item.elliotAll.d1.marketContext.timeFrame=PERIOD_M5;Check(!item.isTimeFrameWaveConditionMatched(),"wrong frame");
  item=new Strategy();item.elliotAll=null;Check(!item.isTimeFrameWaveConditionMatched(),"missing analysis");
  var legacy=new Legacy();legacy.elliotAll.d1.wave.isUptrend=false;
  Check(legacy.isTimeFrameWaveConditionMatched(),"shared EA base retains its existing policy");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Strategy]::Run()'))

    def test_indicator_adds_h4_to_inherited_h1_without_distance_or_fe_limits(self):
        indicator = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M5Indicator.mqh').read_text(encoding='utf-8-sig')
        base = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M5.mqh').read_text(encoding='utf-8-sig')
        decision = (DIRECTORY / 'Entry/Mtf3In3HigherTimeFrameDecision.mqh').read_text(encoding='utf-8-sig')
        shared = (DIRECTORY / 'Entry/Mtf3In3IndicatorEntryFilter.mqh').read_text(encoding='utf-8-sig')
        policy = (DIRECTORY.parent / 'Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('const bool ZZE_M5_H4_EMA200_FILTER_ENABLED = true;', policy)
        self.assertNotRegex(code_only(indicator), r'\bbool\s+isTimeFrameEma200ConditionMatched\(')
        self.assertNotIn('Fibonacci', method(indicator, 'isTimeFrameEntryConditionMatched'))
        self.assertIn('ExpertAdvisorMtf3In3M5(fromMarketContext,fromIsDrawArrow,false,true,1)',
                      re.sub(r'\s+', '', code_only(indicator)))

        def adapted(source, name):
            body = syntax(method(source.replace('Mtf3In3JudgeStep', 'int'), name))
            if name == 'evaluateEma200JudgeStep':
                self.assertIn('evaluateFrameEma200(PERIOD_M5,', body)
                gate = method(shared.replace('Mtf3In3JudgeStep', 'int'), 'evaluateFrameEma200')
                self.assertIn('if (!policy.load(fromTimeFrame))', gate)
                call = gate[gate.index('return evaluateEma200('):].strip()
                args = body.split('PERIOD_M5,', 1)[1].split(');', 1)[0].split(',')
                for param, arg in zip(('fromH1Matched', 'fromSource', 'fromSymbol', 'fromIsBuy'), args, strict=True):
                    call = call.replace(param, arg.strip())
                body = call.replace('return evaluateEma200(', 'return Mtf3In3IndicatorEntryFilter.evaluateEma200(')
                for field, value in re.findall(r'this\.(\w+)\s*=\s*(\w+);', method(policy, 'loadM5')):
                    body = body.replace('policy.' + field, value)
            body = body.replace('Elliot *h4', 'Elliot h4')
            body = body.replace('Mtf3In3HigherTimeFrameDecision decision;',
                                'Mtf3In3HigherTimeFrameDecision decision=new Mtf3In3HigherTimeFrameDecision();')
            body = body.replace('ENUM_TIMEFRAMES timeFrames[] =', 'int[] timeFrames =')
            return body

        fixture = r'''
using System;
public class Api {
 public const int PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,PERIOD_H4=16388,PERIOD_D1=16408;
 public const int MTF3IN3_JUDGE_PASSED=0,MTF3IN3_JUDGE_EMA200=1,MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE=2,
  MTF3IN3_JUDGE_H4_EMA200_NONE=3,MTF3IN3_JUDGE_H4_EMA200_MISMATCH=4;
 public const double EMPTY_VALUE=double.MaxValue;
 public static bool MathIsValidNumber(double v){return !double.IsNaN(v) && !double.IsInfinity(v);}
 public static int ArraySize<T>(T[] values){return values.Length;}
}
public class Context { public int timeFrame=Api.PERIOD_H1; public string symbolName="USDJPY"; }
public class Ema {
 public double ema200Shift1=150;
 public Context marketContext=new Context();
 public bool isBuy=true,isSell=false;
 public string label="BUY";
 public string getBuySellLabel(){return label;}
}
public class Oscillator {
 public Context marketContext=new Context(); public Ema ema200=new Ema();
}
public class Elliot {
 public Context marketContext=new Context(); public Oscillator oscillator=new Oscillator();
}
public class Analysis {
 public bool isAnalysisSucceeded=true;
 public Elliot h1=new Elliot(),h4;
 public Elliot getElliot(int frame){return frame==Api.PERIOD_H1 ? h1 : frame==Api.PERIOD_H4 ? h4 : null;}
}
public class Mtf3In3HigherTimeFrameDecision : Api {
 public bool isEma200StateValid(Elliot fromElliot,int fromTimeFrame){
''' + adapted(decision, 'isEma200StateValid') + r'''
 }
 public bool isEma200DirectionMatched(Elliot fromElliot,int fromTimeFrame,bool fromIsBuy){
''' + adapted(decision, 'isEma200DirectionMatched') + r'''
 }
}
public class Mtf3In3IndicatorEntryFilter : Api {
 static bool isValidEma200Price(double fromPrice){''' + adapted(shared, 'isValidEma200Price') + r'''}
 public static int evaluateEma200(bool fromH1Matched,bool fromRequireH4,Analysis fromSource,string fromSymbol,bool fromIsBuy){
''' + adapted(shared, 'evaluateEma200') + r'''
 }
}
public class Strategy : Api {
 public bool ZZE_M5_H4_EMA200_FILTER_ENABLED=true;
 public Analysis original=new Analysis();
 public Analysis getSourceElliotAll(){return original;}
 public Context marketContext=new Context{timeFrame=PERIOD_M5};
 public Analysis elliotAll=new Analysis();
 public bool isD1ToM5EntryPolicyEnabled=true,isBuy=true;
 public bool isH1OnlyEma200Required(){
''' + adapted(base, 'isH1OnlyEma200Required') + r'''
 }
 public bool isTimeFrameEma200ConditionMatched(){
''' + adapted(base, 'isTimeFrameEma200ConditionMatched') + r'''
 }
 public bool isTimeFrameEma200DistanceRequired(){
''' + adapted(base, 'isTimeFrameEma200DistanceRequired') + r'''
 }
 public int evaluateEma200JudgeStep(){
''' + adapted(indicator, 'evaluateEma200JudgeStep') + r'''
 }
 static void Check(bool value,string message){if(!value)throw new Exception(message);}
 public static string Run(){
  var strategy=new Strategy();var ema=strategy.elliotAll.h1.oscillator.ema200;
  Check(strategy.isTimeFrameEma200ConditionMatched(),"BUY H1 alone passes, other EMA data absent");
  strategy.isBuy=false;
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"BUY H1 rejects SELL entry");
  ema.isBuy=false;ema.isSell=true;ema.label="SELL";
  Check(strategy.isTimeFrameEma200ConditionMatched(),"SELL H1 passes SELL entry");
  strategy.isBuy=true;
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"SELL H1 rejects BUY entry");
  ema.isSell=false;ema.label="NONE";
  foreach(bool side in new[]{true,false}){
   strategy.isBuy=side;
   Check(!strategy.isTimeFrameEma200ConditionMatched(),"NONE rejects either entry");
  }
  strategy.isBuy=true;ema.isBuy=true;ema.isSell=true;ema.label="BUY";
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"conflicting flags reject");
  ema.isSell=false;ema.label="SELL";
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"inconsistent label rejects");
  ema.label="BUY";ema.marketContext.timeFrame=PERIOD_M15;
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"wrong EMA timeframe rejects");
  ema.marketContext.timeFrame=PERIOD_H1;
  Check(strategy.isTimeFrameEma200ConditionMatched() && ema.label=="BUY","valid data retained");
  Check(!strategy.isTimeFrameEma200DistanceRequired(),"no distance limit");
  Check(strategy.evaluateEma200JudgeStep()==MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE,"missing original H4");
  strategy.ZZE_M5_H4_EMA200_FILTER_ENABLED=false;
  Check(strategy.evaluateEma200JudgeStep()==MTF3IN3_JUDGE_PASSED,"disabled H4 keeps H1 gate");
  strategy.ZZE_M5_H4_EMA200_FILTER_ENABLED=true;
  var h4=strategy.original.h4=new Elliot();
  var raw=h4.oscillator.ema200;
  h4.marketContext.timeFrame=h4.oscillator.marketContext.timeFrame=raw.marketContext.timeFrame=PERIOD_H4;
  foreach(bool side in new[]{true,false}){
   strategy.isBuy=side;ema.isBuy=side;ema.isSell=!side;ema.label=side?"BUY":"SELL";
   raw.isBuy=raw.isSell=false;raw.label="NONE";
   Check(strategy.evaluateEma200JudgeStep()==MTF3IN3_JUDGE_H4_EMA200_NONE,"H4 NONE");
   raw.isBuy=!side;raw.isSell=side;raw.label=side?"SELL":"BUY";
   Check(strategy.evaluateEma200JudgeStep()==MTF3IN3_JUDGE_H4_EMA200_MISMATCH,"opposite original H4");
   raw.isBuy=side;raw.isSell=!side;raw.label=ema.label;
   Check(strategy.evaluateEma200JudgeStep()==MTF3IN3_JUDGE_PASSED,"H1 and original H4 match");
   ema.isBuy=!side;ema.isSell=side;ema.label=side?"SELL":"BUY";
   Check(strategy.evaluateEma200JudgeStep()==MTF3IN3_JUDGE_EMA200,"H1 still required");
  }
  strategy.elliotAll.h1=null;
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"missing H1 rejects");
  strategy.elliotAll=null;
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"missing analysis rejects");
  strategy.elliotAll=new Analysis();strategy.marketContext.timeFrame=PERIOD_M15;
  Check(!strategy.isTimeFrameEma200ConditionMatched(),"non-M5 context rejects");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Strategy]::Run()'))


if __name__ == '__main__':
    unittest.main()
