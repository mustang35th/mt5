"""通常版H1の判定を本体のメソッドから実行する。"""
from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import DIRECTORY, method, run_csharp, syntax


class H1IndicatorPolicyTests(unittest.TestCase):
    def test_h1_signal_conditions(self):
        strategy = (DIRECTORY / "Strategy/ExpertAdvisorMtf3In3H1Indicator.mqh").read_text(encoding="utf-8-sig")
        higher = (DIRECTORY / "Entry/Mtf3In3HigherTimeFrameDecision.mqh").read_text(encoding="utf-8-sig")
        ema = (DIRECTORY / "H1/H1Ema200ConfirmationDecision.mqh").read_text(encoding="utf-8-sig")

        def wrap(source, name, arguments=""):
            body = syntax(method(source, name)).replace("Mtf3In3IndicatorEntryFilter.", "")
            body = body.replace("ArraySize(fromFrames)", "fromFrames.Length")
            body = re.sub(r"\b(ElliotAll|Elliot|ZigZagPoint)\s*\*", r"\1 ", body)
            body = body.replace("ENUM_TIMEFRAMES frames[]", "int[] frames").replace("ArraySize(frames)", "frames.Length")
            body = body.replace("ENUM_TIMEFRAMES", "int")
            body = re.sub(r"(Mtf3In3HigherTimeFrameDecision|H1Ema200ConfirmationDecision) decision;",
                          r"var decision=new \1();", body)
            body = body.replace("string rejectReason;", "string rejectReason=\"\";")
            return "public bool " + name + "(" + arguments + "){" + body + "}\n"

        fixture = r"""
using System;
public class Context {public int timeFrame;public string symbolName="USDJPY";}
public class Wave {public bool isUptrend=true;}
public class ZigZagPoint {public string elliotLabel="5",subElliotLabel="";public bool isAddedPoint;}
public class Oscillator {
 public Context marketContext;public bool isBuy=true,isSell;public double ema200Shift1=100;
 public Oscillator ema200 {get{return this;}}
 public string getBuySellLabel(){return isBuy?"BUY":isSell?"SELL":"NONE";}
}
public class Elliot {
 public Context marketContext;public bool isBuy=true;
 public string buySellLabel {get{return isBuy?"BUY":"SELL";}}
 public Wave wave=new Wave();public ZigZagPoint point=new ZigZagPoint();public Oscillator oscillator=new Oscillator();
 public Elliot(int frame){marketContext=new Context{timeFrame=frame};oscillator.marketContext=marketContext;}
 public Wave getLatestWave(){return wave;}public ZigZagPoint getLatestPoint(){return point;}
}
public class ElliotAll {
 public bool isAnalysisSucceeded=true;
 public Elliot[] values={null,new Elliot(1),new Elliot(2),new Elliot(3)};
 public Elliot getElliot(int frame){return values[frame];}
 public Elliot elliotCurrent {get{return values[3];}}
}
public class Mtf3In3HigherTimeFrameDecision {
 public bool evaluateD1Ema200(bool buy,Elliot d1,string reason){throw new Exception("legacy branch");}
"""
        fixture += wrap(higher, "isDirectionStateValid", "Elliot fromElliot,int fromTimeFrame")
        fixture += wrap(higher, "isCorrectedDirectionStateValid",
                        "Elliot fromElliot,Elliot fromOriginal,int fromTimeFrame,bool fromIsBuy")
        fixture += r"""
}
public class H1Ema200ConfirmationDecision {
 const int PERIOD_D1=1,PERIOD_H4=2,PERIOD_H1=3;
 const int H1_EMA200_CONFIRMATION_H1_ONLY=0,H1_EMA200_CONFIRMATION_H1_AND_H4_REQUIRED=1;
 bool isH1Ema200ConfirmationModeValid(int mode){return mode==H1_EMA200_CONFIRMATION_H1_AND_H4_REQUIRED;}
"""
        fixture += wrap(ema, "isDirectionMatched", "Elliot fromElliot,int fromTimeFrame,bool fromIsBuy")
        fixture += wrap(ema, "evaluate", "int fromMode,bool fromIsBuy,Elliot fromElliotH1,Elliot fromElliotH4,Elliot fromElliotD1=null")
        fixture += r"""
}
public class Strategy {
 const int PERIOD_D1=1,PERIOD_H4=2,PERIOD_H1=3;
 const double EMPTY_VALUE=double.MaxValue;
 bool MathIsValidNumber(double n){return !double.IsNaN(n)&&!double.IsInfinity(n);}
 int correction,h1Ema200ConfirmationMode=1;
 bool isBuy=true;
 Context marketContext=new Context{timeFrame=PERIOD_H1};
 ElliotAll elliotAll=new ElliotAll(),original=new ElliotAll();
 int getCorrectionTimeFrame(){return correction;}
 ElliotAll getSourceElliotAll(){return original;}
 Elliot elliotCurrent {get{return elliotAll.elliotCurrent;}}
 Elliot elliotD1 {get{return elliotAll.getElliot(PERIOD_D1);}}
 Elliot elliotH4 {get{return elliotAll.getElliot(PERIOD_H4);}}
 Strategy expertAdvisorElliot {get{return this;}}
 bool isZigZagConfirmed(Elliot e){return !e.point.isAddedPoint;}
"""
        shared = (DIRECTORY / "Entry/Mtf3In3IndicatorEntryFilter.mqh").read_text(encoding="utf-8-sig")
        fixture += wrap(shared, "isEntryWavePoint", "ZigZagPoint fromPoint")
        fixture += wrap(shared, "matchesLatestWaveDirection", "Elliot fromDaily,bool fromIsBuy")
        fixture += wrap(shared, "isValidEma200Price", "double fromPrice")
        fixture += wrap(shared, "matchesAnalysisDirections",
                        "ElliotAll fromAdopted,ElliotAll fromSource,int[] fromFrames,int fromCorrected,"
                        "Context fromContext,bool fromIsBuy")
        for name in ("isTimeFrameWaveConditionMatched", "isTimeFrameAnalysisDirectionConditionMatched",
                     "isTimeFrameEma200ConditionMatched", "isTimeFrameZigZagConfirmedConditionMatched"):
            fixture += wrap(strategy, name)
        for name in ("isEntryWave", "hasEma200Price"):
            fixture += wrap(strategy, name, "Elliot fromElliot")
        fixture += r"""
 static void Check(bool ok,string msg){if(!ok)throw new Exception(msg);}
 public static string Run(){
  var guard=new Strategy();guard.original=null;
  Check(!guard.isTimeFrameAnalysisDirectionConditionMatched(),"H1 requires original");
  guard=new Strategy();guard.original.elliotCurrent.isBuy=false;
  Check(!guard.isTimeFrameAnalysisDirectionConditionMatched(),"H1 original direction");
  guard=new Strategy();guard.elliotAll.getElliot(PERIOD_H4).marketContext.symbolName="EURUSD";
  Check(!guard.isTimeFrameAnalysisDirectionConditionMatched(),"wrong symbol");
  foreach(int frame in new[]{PERIOD_D1,PERIOD_H4}){
   var s=new Strategy();
   Check(s.isTimeFrameAnalysisDirectionConditionMatched(),"three aligned without W1 or MN1");
   var old=s.original.getElliot(frame);var live=s.elliotAll.getElliot(frame);
   old.isBuy=old.oscillator.isBuy=live.isBuy=live.oscillator.isBuy=false;
   Check(!s.isTimeFrameAnalysisDirectionConditionMatched(),"mismatch");
   live.isBuy=true;s.correction=frame;
   Check(s.isTimeFrameAnalysisDirectionConditionMatched(),"one corrected");
   s.elliotCurrent.point.elliotLabel="5";s.elliotCurrent.point.subElliotLabel="vii";
   Check(s.isTimeFrameWaveConditionMatched() && s.isEntryWave(s.elliotCurrent),"corrected H1 fifth wave");
   s.elliotAll.getElliot(frame==1?2:1).isBuy=false;
   Check(!s.isTimeFrameAnalysisDirectionConditionMatched(),"second mismatch");
  }
  foreach(bool buy in new[]{true,false}){
   var s=new Strategy();s.isBuy=s.elliotD1.wave.isUptrend=buy;
   foreach(string h4 in new[]{"1","2","3","4","5","6","A","B","C"})
    foreach(string h1 in new[]{"1","2","3","4","5","6","A","B","C",""})
     foreach(string sub in new[]{"","ii","v","vii"}){
      s.elliotH4.point.elliotLabel=h4;s.elliotCurrent.point.elliotLabel=h1;
      s.elliotCurrent.point.subElliotLabel=sub;
      bool expected=h1=="1"||h1=="3"||h1=="5";
      Check(s.isTimeFrameWaveConditionMatched()==expected,"signal waves "+h4+"/"+h1+"."+sub);
      Check(s.isEntryWave(s.elliotCurrent)==expected,"entry wave "+h1+"."+sub);
     }
   s.elliotH4.point.elliotLabel="B";s.elliotCurrent.point.elliotLabel="3";
   Check(s.isTimeFrameWaveConditionMatched(),"H4 corrective wave permitted");
   s.elliotD1.wave.isUptrend=!buy;
   Check(!s.isTimeFrameWaveConditionMatched(),"D1 wave mismatch");
   s.elliotCurrent.point.isAddedPoint=true;
   Check(!s.isTimeFrameZigZagConfirmedConditionMatched(),"added point");
   var d1=s.original.getElliot(PERIOD_D1).oscillator;
   d1.isBuy=!buy;d1.isSell=buy;
   foreach(int f in new[]{PERIOD_H4,PERIOD_H1}){
    var ema=s.original.getElliot(f).oscillator;ema.isBuy=buy;ema.isSell=!buy;
   }
   Check(s.isTimeFrameEma200ConditionMatched(),"opposite D1 EMA ignored");
   d1.ema200Shift1=0;
   Check(s.isTimeFrameEma200ConditionMatched(),"H4 and H1 only");
   foreach(int f in new[]{PERIOD_H4,PERIOD_H1}){
    var ema=s.original.getElliot(f).oscillator;ema.isBuy=!buy;ema.isSell=buy;
    Check(!s.isTimeFrameEma200ConditionMatched(),"reverse EMA");
    ema.isBuy=ema.isSell=false;
    Check(!s.isTimeFrameEma200ConditionMatched(),"NONE");
    ema.isBuy=buy;ema.isSell=!buy;ema.ema200Shift1=0;
    Check(!s.isTimeFrameEma200ConditionMatched(),"invalid EMA");ema.ema200Shift1=100;
   }
  }
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "[Strategy]::Run()"))
        entry = method(strategy, "isTimeFrameEntryConditionMatched")
        self.assertIn("isFrameRangeAllowed(PERIOD_H1, this.elliotAll,", entry)
        self.assertIn("this.entryH1Range, this.logger, fromRejectReason", entry)
        run = (DIRECTORY.parent / "Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunInputBuilder.mqh").read_text(encoding="utf-8-sig")
        settings = method(run, "appendH1IndicatorSettings")
        self.assertIn('"|h1MainWaveCondition=H1_1_OR_3_OR_5"', settings)
        self.assertIn("h1D1WaveDirectionCondition=ADOPTED_WAVE_MATCH_ENTRY", settings)
        self.assertNotIn("appendWaveSettings(", settings)
        self.assertIn("policy.loadH1();", settings)
        self.assertIn('getRangeFilterText("h1", policy.limitH1Range, policy.rangeMode)', settings)
        self.assertIn("h1H4RangeWarning=EXCLUDE_P50_REFERENCE_ONLY", settings)
        self.assertIn("isLongMediumDirectionAligned(this.isBuy)", method(strategy, "isCurrencyStrengthDirectionConditionMatched"))
