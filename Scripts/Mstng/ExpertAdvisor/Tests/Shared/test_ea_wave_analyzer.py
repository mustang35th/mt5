"""Run EA analysis control flow with simulated history, quotes and analysis results."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import ANALYZER, PREPARATION, ROOT, method
from Shared.test_mtf3in3_factory_config import run_csharp, syntax


def body(path, name):
    code = syntax(method(path.read_text(encoding="utf-8-sig"), name))
    return (code.replace("datetime ", "long ").replace("delete this.elliotAll;", "this.elliotAll.Dispose();")
            .replace("LoggerRepeatScope logScope;", "LoggerRepeatScope logScope = new LoggerRepeatScope();")
            .replace("this.beginAnalysis(barTime)", "this.beginAnalysis(ref barTime)")
            .replace("CurrencyStrengthExecutionInfo executionInfo;", "var executionInfo = new CurrencyStrengthExecutionInfo();"))


class EaWaveAnalyzerTest(unittest.TestCase):
    def test_analysis_gate_and_trailing(self):
        source = r"""
using System;
public class Fixture {
    class History { public bool ready=true; public bool prepare(long end){return ready;} }
    class Market { public string symbolName="EURJPY"; public int timeFrame; }
    class LoggerRepeatScope {}
    class Logger {
        public static void beginTesterRepeatScope(string symbol,long bar,LoggerRepeatScope scope){}
        public static void endTesterRepeatScope(LoggerRepeatScope scope,bool success){}
    }
    class Util { public static bool isStrategyTester(){return true;} }
    class Mtf3In3H1Policy { public static int getAnalysisStartTimeFrame(){return 42;} }
    class CurrencyStrengthExecutionInfo { public void reset(){} }
    class ElliotAll {
        public bool isTimer,isMailValidationFileEnabled,isH1DisplayWaveEntryLimitEnabled,
                    isCurrencyStrengthEntryFilterEnabled,isSendMail,isAnalysisSucceeded;
        public int timerSeconds,start;
        public ElliotAll(Market market){}
        public void setAnalysisStartTimeFrame(int value){start=value;}
        public void setOscillatorHandlePool(object pool){}
        public void setCurrencyStrengthExecutionInfo(CurrencyStrengthExecutionInfo info){}
        public void analyze(){isAnalysisSucceeded=success;}
        public void Dispose(){disposed++;}
    }
    class Snapshot {
        public long barTime,h1BarTime;
        public string reasonCode;
        public void reset(){barTime=0;reasonCode="";}
    }
    class Decision {
        public int calls;
        public bool evaluate(ElliotAll data,int previous,Snapshot snapshot){
            calls++;
            snapshot.reasonCode="REJECTED";
            return data!=null && previous==3;
        }
        public bool prepare(ElliotAll data,long bar,Snapshot snapshot){
            snapshot.barTime=snapshot.h1BarTime=bar;
            decisions++;
            if(!data.isAnalysisSucceeded){snapshot.reasonCode="FAILED";return false;}
            return true;
        }
    }
    const int PERIOD_MN1=99;
    Market marketContext=new Market();
    History historyPreparation=new History();
    object handlePool=new object();
    ElliotAll elliotAll;
    bool currencyStrengthEnabled=true,waiting,isPrepared,rollover;
    class Settings {public bool enabled,currencyStrengthEnabled=true;}
    Settings indicator=new Settings();
    static bool success=true;
    static int decisions,disposed;
    int quotes,loads;
    string lastError;
    long iTime(string symbol,int frame,int shift){
        Check(symbol=="EURJPY" && frame==marketContext.timeFrame && shift==0,"wrong series");
        quotes++;
        return rollover ? quotes : 100;
    }
    bool loadCurrencyStrength(long time,CurrencyStrengthExecutionInfo info){
        loads++;
        if(waiting){lastError="WAIT";return false;}
        return true;
    }
    static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
"""
        strength = body(ANALYZER.with_name("EaIndicatorWaveAnalyzer.mqh"), "prepareEntryStrength")
        strength = strength.replace("CurrencyStrengthExecutionInfo info;", "var info=new CurrencyStrengthExecutionInfo();")
        strength = strength.replace("this.strengthLoader.isEnabled()", "this.currencyStrengthEnabled")
        strength = strength.replace("this.strengthLoader.load(this.marketContext, this.lastError, fromBarTime, info)",
                                    "this.loadCurrencyStrength(fromBarTime, info)")
        source += "bool prepareEntryStrength(long fromBarTime,ref string fromReason){" + strength + "}\n"
        for path, signature in (
            (PREPARATION, "bool prepareHistory(long fromWarmupEndTime=0)"),
            (ANALYZER, "bool analyzeSnapshot(Snapshot fromSnapshot,Decision fromDecision,int fromStartTimeFrame,bool fromForEntry=true)"),
            (ANALYZER, "void releaseAnalysis()"),
            (ANALYZER, "bool beginAnalysis(ref long fromBarTime)"),
            (ANALYZER, "bool createAnalysis(int fromStartTimeFrame,bool fromForEntry=true)"),
            (ANALYZER, "bool runAnalysis(long fromBarTime)"),
            (ANALYZER, "bool finishPreparation(bool fromSucceeded,string fromReason,bool fromForEntry=true)"),
            (ANALYZER, "bool evaluateSnapshot(int fromPreviousCount,Snapshot fromSnapshot,Decision fromDecision)"),
            (ANALYZER, "bool beginEvaluation()"),
            (ANALYZER, "bool finishEvaluation(bool fromSucceeded,string fromReason)"),
        ):
            name = signature.split("(")[0].split()[1]
            source += signature + "{" + body(path, name) + "}\n"
        for period in ("M5", "M15", "H1"):
            path = ROOT / f"Include/Mstng{period}Ea/Strategy/{period}EaStrategy.mqh"
            evaluation = body(path, "evaluate")
            self.assertIn("return this.evaluateSnapshot(fromPreviousCount, fromSnapshot, decision);", evaluation)
            for name in (("analyze", "analyzeForTrail", "analyzeCore") if period == "M5" else ("analyze", "analyzeForTrail")):
                args = "Snapshot fromSnapshot" + (",bool fromForEntry" if name == "analyzeCore" else "")
                implementation = body(path, name).replace(
                    "this.strengthLoader.load(this.marketContext, this.lastError, barTime, executionInfo)",
                    "this.loadCurrencyStrength(barTime, executionInfo)"
                ).replace("this.strengthLoader.isEnabled()", "this.currencyStrengthEnabled").replace(f"{period}EaStrategyDecision decision;", "var decision=new Decision();").replace(
                    "H1EaStrategyDecision decision(this.indicator.enabled, this.indicator.directionCorrectionEnabled);",
                    "var decision=new Decision();")
                if period != "M5":
                    implementation = implementation.replace(", fromSnapshot.reasonCode);", ", ref fromSnapshot.reasonCode);")
                target = period if name == "analyze" else name
                if name == "analyzeForTrail" and period != "M5":
                    target += period
                source += "bool " + target + "(" + args + "){" + implementation + "}\n"
        source += r"""
    public void Run(){
        var snapshot=new Snapshot();
        marketContext.timeFrame=5;
        Check(M5(snapshot) && isPrepared && elliotAll.start==99 && elliotAll.isCurrencyStrengthEntryFilterEnabled,"M5 entry");
        waiting=true;
        Check(!M5(snapshot) && !isPrepared && disposed==1 && elliotAll==null && snapshot.barTime==100
              && snapshot.reasonCode=="WAIT" && decisions==1,"wait clears previous result");
        Check(analyzeForTrail(snapshot) && !isPrepared && loads==2 && !elliotAll.isCurrencyStrengthEntryFilterEnabled,"M5 trail");
        Check(!beginEvaluation() && lastError=="ANALYSIS_NOT_PREPARED","M5 trail cannot enter");
        marketContext.timeFrame=15;
        Check(M15(snapshot) && isPrepared && elliotAll.start==42 && !elliotAll.isCurrencyStrengthEntryFilterEnabled,"M15");
        var judge=new Decision();
        Check(!evaluateSnapshot(2,snapshot,judge) && !isPrepared && lastError=="REJECTED","consume once on failure");
        Check(!evaluateSnapshot(3,snapshot,judge) && judge.calls==1,"no second evaluation");
        Check(!beginEvaluation() && lastError=="ANALYSIS_NOT_PREPARED","no evaluation retry");
        historyPreparation.ready=false;
        int previous=quotes;
        Check(!M15(snapshot) && !isPrepared && elliotAll==null && quotes==previous
              && lastError=="ANALYSIS_HISTORY_UNAVAILABLE","missing history");
        historyPreparation.ready=true;
        marketContext.timeFrame=60;
        rollover=true;
        Check(!H1(snapshot) && !isPrepared && lastError=="ANALYSIS_BAR_CHANGED" && decisions==3,"bar changed");
        rollover=false;
        success=false;
        Check(!H1(snapshot) && !isPrepared && lastError=="FAILED" && decisions==4,"decision owns analysis failure");
        success=true;
        Check(H1(snapshot) && isPrepared && lastError=="" && elliotAll.start==42 && decisions==5,"H1 retry");
        Check(prepareHistory() && !isPrepared,"warmup invalidates evaluation");
        Check(!beginEvaluation(),"no warmup evaluation");
        Check(finishPreparation(true,"ignored") && evaluateSnapshot(3,snapshot,judge) && judge.calls==2
              && lastError=="" && !isPrepared,"successful evaluation");
        indicator.enabled=true;
        foreach(int frame in new[]{15,60}){
            marketContext.timeFrame=frame;
            waiting=true;
            int before=loads;
            Func<Snapshot,bool> entryMethod=M15,trailMethod=analyzeForTrailM15;
            if(frame==60){entryMethod=H1;trailMethod=analyzeForTrailH1;}
            bool entry=entryMethod(snapshot);
            Check(!entry && !isPrepared && snapshot.reasonCode=="WAIT" && loads==before+1,"wait for ranks");
            bool trail=trailMethod(snapshot);
            Check(trail && !beginEvaluation() && loads==before+1,"trail cannot submit an order");
            waiting=false;
            entry=entryMethod(snapshot);
            Check(entry && isPrepared && elliotAll.isCurrencyStrengthEntryFilterEnabled,"retry same bar");
        }
    }
}
"""
        run_csharp(source, "(New-Object Fixture).Run()")


if __name__ == "__main__":
    unittest.main()
