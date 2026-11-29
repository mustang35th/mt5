"""Execute production M5 EMA gates with C# data stubs; no MT5/backtest simulation."""
import re
import unittest

from test_mtf3in3_factory_config import DIRECTORY, code_only, method, run_csharp, syntax


class M5IndicatorEmaTests(unittest.TestCase):
    def test_h1_direction_is_required_while_other_emas_and_fe_are_unrestricted(self):
        indicator = (DIRECTORY / 'ExpertAdvisorMtf3In3M5Indicator.mqh').read_text(encoding='utf-8-sig')
        base = (DIRECTORY / 'ExpertAdvisorMtf3In3M5.mqh').read_text(encoding='utf-8-sig')
        decision = (DIRECTORY / 'Mtf3In3HigherTimeFrameDecision.mqh').read_text(encoding='utf-8-sig')
        self.assertNotIn('isTimeFrameEma200ConditionMatched', code_only(indicator))
        self.assertIn('ExpertAdvisorMtf3In3M5(fromMarketContext,fromIsDrawArrow,false,true,1)',
                      re.sub(r'\s+', '', code_only(indicator)))

        def adapted(source, name):
            body = syntax(method(source, name))
            body = body.replace('Mtf3In3HigherTimeFrameDecision decision;',
                                'Mtf3In3HigherTimeFrameDecision decision=new Mtf3In3HigherTimeFrameDecision();')
            body = body.replace('ENUM_TIMEFRAMES timeFrames[] =', 'int[] timeFrames =')
            return body

        fixture = r'''
using System;
public class Api {
 public const int PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,PERIOD_H4=16388,PERIOD_D1=16408;
 public static int ArraySize<T>(T[] values){return values.Length;}
}
public class Context { public int timeFrame=Api.PERIOD_H1; }
public class Ema {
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
 public Elliot h1=new Elliot();
 public Elliot getElliot(int frame){return frame==Api.PERIOD_H1 ? h1 : null;}
}
public class Mtf3In3HigherTimeFrameDecision : Api {
 public bool isEma200StateValid(Elliot fromElliot,int fromTimeFrame){
''' + adapted(decision, 'isEma200StateValid') + r'''
 }
 public bool isEma200DirectionMatched(Elliot fromElliot,int fromTimeFrame,bool fromIsBuy){
''' + adapted(decision, 'isEma200DirectionMatched') + r'''
 }
}
public class Strategy : Api {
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
 public bool isTimeFrameEntryConditionMatched(ref string fromRejectReason){
''' + adapted(indicator, 'isTimeFrameEntryConditionMatched') + r'''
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
  string reason="old";
  Check(strategy.isTimeFrameEntryConditionMatched(ref reason) && reason=="","FE remains unrestricted");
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
