"""Exercise the normal M15 entry gates against controlled analysis and quote data."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import DIRECTORY, method, run_csharp, syntax


class M15IndicatorPolicyTests(unittest.TestCase):
    def test_adopted_direction_waves_and_measured_ema(self):
        source = (DIRECTORY / "Strategy/ExpertAdvisorMtf3In3M15Indicator.mqh").read_text(encoding="utf-8-sig")
        higher = (DIRECTORY / "Entry/Mtf3In3HigherTimeFrameDecision.mqh").read_text(encoding="utf-8-sig")

        def wrap(text, name, args=""):
            body = syntax(method(text, name)).replace("Mtf3In3IndicatorEntryFilter.", "")
            body = body.replace("ArraySize(fromFrames)", "fromFrames.Length")
            body = re.sub(r"\b(ElliotAll|Elliot|ZigZagPoint)\s*\*", r"\1 ", body)
            body = body.replace("ENUM_TIMEFRAMES frames[]", "int[] frames").replace("ENUM_TIMEFRAMES", "int")
            body = body.replace("ArraySize(frames)", "frames.Length")
            body = body.replace("Mtf3In3HigherTimeFrameDecision decision;", "var decision=new Decision();")
            return "public bool " + name + "(" + args + "){" + body + "}\n"

        fixture = r"""
using System;
using System.Collections.Generic;
public class Context {
 public int timeFrame;
 public string symbolName="USDJPY";
}
public class ZigZagPoint {public string elliotLabel="5";}
public class Wave {public bool isUptrend=true;}
public class Oscillator {
 public Context marketContext;
 public bool isBuy=true;
 public Oscillator ema200 {get{return this;}}
 public bool isSell {get{return !isBuy;}}
 public double ema200Shift1=100;
 public string getBuySellLabel(){return isBuy?"BUY":"SELL";}
}
public class Elliot {
 public Context marketContext;
 public bool isBuy=true;
 public string buySellLabel {get{return isBuy?"BUY":"SELL";}}
 public ZigZagPoint point=new ZigZagPoint();
 public Wave wave=new Wave();
 public Oscillator oscillator=new Oscillator();
 public Elliot(int frame){marketContext=new Context{timeFrame=frame};oscillator.marketContext=marketContext;}
 public ZigZagPoint getLatestPoint(){return point;}
 public Wave getLatestWave(){return wave;}
}
public class ElliotAll {
 public bool isAnalysisSucceeded=true;
 public Dictionary<int,Elliot> values=new Dictionary<int,Elliot>();
 public ElliotAll(){foreach(int frame in new[]{1,2,3,4})values[frame]=new Elliot(frame);}
 public Elliot getElliot(int frame){return values[frame];}
}
public class Decision {
"""
        for name in ("isDirectionStateValid", "isEma200StateValid", "isEma200DirectionMatched", "isCorrectedDirectionStateValid"):
            args = "Elliot fromElliot,"
            if name == "isCorrectedDirectionStateValid":
                args += "Elliot fromOriginal,"
            args += "int fromTimeFrame"
            if name.endswith("Matched") or name.startswith("isCorrected"):
                args += ",bool fromIsBuy"
            fixture += wrap(higher, name, args)
        fixture += r"""
}
public class Strategy {
 const int PERIOD_D1=1,PERIOD_H4=2,PERIOD_H1=3,PERIOD_M15=4;
 const double EMPTY_VALUE=double.MaxValue;
 bool MathIsValidNumber(double n){return !double.IsNaN(n)&&!double.IsInfinity(n);}
 Context marketContext=new Context{timeFrame=PERIOD_M15};
 ElliotAll elliotAll=new ElliotAll(),original=new ElliotAll();
 bool isBuy=true;
 int correction;
 int getCorrectionTimeFrame(){return correction;}
 ElliotAll getSourceElliotAll(){return original;}
 Elliot elliotCurrent {get{return elliotAll.getElliot(PERIOD_M15);}}
"""
        fixture += wrap(source, "isEntryWave", "Elliot fromElliot")
        shared = (DIRECTORY / "Entry/Mtf3In3IndicatorEntryFilter.mqh").read_text(encoding="utf-8-sig")
        fixture += wrap(shared, "isEntryWavePoint", "ZigZagPoint fromPoint")
        fixture += wrap(shared, "matchesLatestWaveDirection", "Elliot fromDaily,bool fromIsBuy")
        fixture += wrap(shared, "isValidEma200Price", "double fromPrice")
        fixture += wrap(shared, "matchesAnalysisDirections",
                        "ElliotAll fromAdopted,ElliotAll fromSource,int[] fromFrames,int fromCorrected,"
                        "Context fromContext,bool fromIsBuy")
        for name in ("isTimeFrameWaveConditionMatched", "isTimeFrameAnalysisDirectionConditionMatched",
                     "isTimeFrameEma200ConditionMatched", "isCurrencyStrengthDirectionOnly"):
            fixture += wrap(source, name)
        fixture += r"""
 static void Check(bool ok,string msg){if(!ok)throw new Exception(msg);}
 public static string Run(){
  var s=new Strategy();
  Check(s.isCurrencyStrengthDirectionOnly(),"both ranks direction only");
  Check(s.isTimeFrameAnalysisDirectionConditionMatched(),"aligned without MN1 or W1");
  s.original=null;
  Check(s.isTimeFrameAnalysisDirectionConditionMatched(),"M15 without correction needs no original");
  s.correction=PERIOD_H4;
  Check(!s.isTimeFrameAnalysisDirectionConditionMatched(),"correction requires original");
  s=new Strategy();s.correction=PERIOD_M15;
  s.original.getElliot(PERIOD_M15).isBuy=s.original.getElliot(PERIOD_M15).oscillator.isBuy=s.elliotCurrent.oscillator.isBuy=false;
  Check(!s.isTimeFrameAnalysisDirectionConditionMatched(),"M15 cannot correct itself");
  s=new Strategy();s.elliotAll.getElliot(PERIOD_H1).marketContext.symbolName="EURUSD";
  Check(!s.isTimeFrameAnalysisDirectionConditionMatched(),"wrong symbol");
  foreach(int f in new[]{1,2,3}){
   s=new Strategy();
   var live=s.elliotAll.getElliot(f);
   var old=s.original.getElliot(f);
   old.isBuy=old.oscillator.isBuy=live.isBuy=live.oscillator.isBuy=false;
   Check(!s.isTimeFrameAnalysisDirectionConditionMatched(),"uncorrected mismatch");
   s.correction=f;live.isBuy=true;
   Check(s.isTimeFrameAnalysisDirectionConditionMatched(),"one correction accepted");
   s.elliotAll.getElliot(f==1?2:1).isBuy=false;
   Check(!s.isTimeFrameAnalysisDirectionConditionMatched(),"second mismatch");
  }
  foreach(bool buy in new[]{true,false}){
   s=new Strategy();s.isBuy=buy;
   var d1=s.elliotAll.getElliot(PERIOD_D1);
   d1.wave.isUptrend=buy;
   foreach(string h in new[]{"1","2","3","4","5","A","C"})
    foreach(string m in new[]{"1","2","3","4","5","A","C"}){
     s.elliotAll.getElliot(PERIOD_H1).point.elliotLabel=h;
     s.elliotCurrent.point.elliotLabel=m;
     Check(s.isTimeFrameWaveConditionMatched()==("135".Contains(h)&&"135".Contains(m)),"wave "+h+"/"+m);
    }
   s.elliotAll.getElliot(PERIOD_H1).point.elliotLabel="5";s.elliotCurrent.point.elliotLabel="5";
   d1.wave.isUptrend=!buy;
   Check(!s.isTimeFrameWaveConditionMatched(),"D1 wave mismatch");
   var ema=s.original.getElliot(PERIOD_H1).oscillator;
   ema.isBuy=buy;Check(s.isTimeFrameEma200ConditionMatched(),"H1 original EMA");
   ema.isBuy=!buy;Check(!s.isTimeFrameEma200ConditionMatched(),"H1 opposite EMA");
   ema.isBuy=buy;ema.ema200Shift1=0;
   Check(!s.isTimeFrameEma200ConditionMatched(),"H1 missing EMA");
  }
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "[Strategy]::Run()"))

    def test_stage_and_saved_policy(self):
        source = (DIRECTORY / "Strategy/ExpertAdvisorMtf3In3M15Indicator.mqh").read_text(encoding="utf-8-sig")
        policy = DIRECTORY.parent / "Indicator/ZigZagElliot"
        ema = method(source.replace("Mtf3In3JudgeStep", "int"), "evaluateEma200JudgeStep")
        self.assertIn("Mtf3In3IndicatorEntryFilter::evaluateFrameEma200(PERIOD_M15,", ema)
        self.assertIn("this.isTimeFrameEma200ConditionMatched(), this.getSourceElliotAll()", ema)
        self.assertIn("ZZE_M15_H4_EMA200_FILTER_ENABLED = true;", (policy / "Alert/Policy/ZigZagElliotEntryPolicy.mqh").read_text(encoding="utf-8-sig"))
        run = method((policy / "Alert/Save/Mtf3In3AlertRunInputBuilder.mqh").read_text(encoding="utf-8-sig"), "appendM15Settings")
        for key in ('appendWaveSettings(inputText, "m15", "H1", "M15");',
                    'appendEma200Settings(inputText, "m15", policy);',
                    'appendDirectionalStrengthSettings(inputText, "m15");',
                    'getRangeFilterText("m15", policy.limitH1Range, policy.rangeMode)'):
            self.assertIn(key, run)
