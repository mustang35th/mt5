"""Run EA snapshot preparation and decision checks against controlled quotes and pivots."""

from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import ROOT, method
from Shared.test_mtf3in3_factory_config import run_csharp


COMMON = ROOT / "Include/MstngEaCommon"
BUILDER = (COMMON / "Strategy/EaStrategySnapshotBuilder.mqh").read_text(encoding="utf-8-sig")


def body(name, source=BUILDER):
    code = method(source, name).replace("NULL", "null").replace("ZigZagPoint *", "Point ").replace("Elliot *", "Wave ")
    code = code.replace("ElliotTimeFrameRange::at(", "frameAt(")
    code = code.replace("EaStrategySource::", "").replace("EaTextUtil::snapshotNumber(", "number(")
    code = code.replace("EaAnalysisSnapshotBuilder::appendFrame(fromText,", "appendFrame(ref fromText,")
    code = code.replace("EaTextUtil::appendField(fromText,", "appendField(ref fromText,")
    code = code.replace("this.appendAnalysisSnapshot(fromSnapshot.", "this.appendAnalysisSnapshot(ref fromSnapshot.")
    return re.sub(r"\(int\)(available|pivot\.isPeak|latest\.isAddedPoint)", r"Convert.ToInt32(\1)", code)


class StrategySnapshotBuilderTest(unittest.TestCase):
    def fixture(self):
        frames = (ROOT / "Include/Mstng/Elliot/ElliotTimeFrameRange.mqh").read_text(encoding="utf-8-sig")
        order = method(frames, "at").replace("static ENUM_TIMEFRAMES supportedTimeFrames[]", "int[] supportedTimeFrames")
        source = r"""
using System;
using System.Globalization;
using System.Text;
public class Fixture {
    const int PERIOD_MN1=0, PERIOD_W1=1, PERIOD_D1=2, PERIOD_H4=3, PERIOD_H1=4, PERIOD_M15=5, PERIOD_M5=6, PERIOD_M1=7, PERIOD_CURRENT=-1;
    int frameAt(int fromIndex){""" + order + r"""}
    const double EMPTY_VALUE=double.MaxValue;
    int anchorTimeFrame,timeFrameCount;
    int[] timeFrames=new int[7];
    int ArraySize(int[] values){return values.Length;}
    int TimeCurrent(){return 456;}
    bool MathIsValidNumber(double v){return !double.IsNaN(v) && !double.IsInfinity(v);}
    string EnumToString(int value){return "PERIOD_"+new[]{"MN1","W1","D1","H4","H1","M15","M5"}[value];}
    string IntegerToString(int v){return v.ToString();}
    string DoubleToString(double v,int digits){return v.ToString("F"+digits,CultureInfo.InvariantCulture);}
    class Point {
        public int barTime=100,orgElliotIndex=3;
        public double rate=150.25,fibonacciExpansionPercent=123.5;
        public string orgElliotLabel="iii";
        public bool isAddedPoint=false,isPeak=true;
    }
    class Wave {
        public Point latest=new Point(),pivot=new Point();
        public bool isBuy=true;
        public int gmmaTrendCount=2,gmmaCrossCount=3;
        public Wave oscillator {get{return this;}}
        public Wave ema200 {get{return this;}}
        public string getBuySellLabel(){return "BUY";}
        public string getLatestPointElliotLabel(){return "3";}
        public bool isUptrend(){return false;}
        public Point getLatestPoint(){return latest;}
        public Point getLatestPoint2(){return pivot;}
    }
    class Data {
        public int timeFrame;
        public bool isAnalysisSucceeded=true;
        public double bid=150,ask=150.01,spread=1;
        public Wave[] waves;
        public Data marketContext {get{return this;}}
        public Data todayRate {get{return this;}}
        public Wave elliotCurrent {get{return waves[timeFrame];}}
        public Wave getElliot(int frame){return waves[frame];}
        public Data(int frame){
            timeFrame=frame;waves=new Wave[frame+1];
            for(int i=0;i<waves.Length;i++)waves[i]=new Wave();
        }
    }
    class Snapshot {
        public int barTime,evaluatedTime,signalReferenceTime,initialStopLossPivotTime;
        public bool isBuy,signalReferenceIsHigh,initialStopLossPivotIsHigh,isJudgmentAnalysisAvailable;
        public string reasonCode,signalSide,analysisSnapshotText;
        public double signalReferencePrice,initialStopLossPivotPrice,spreadPips,bid,ask;
        public void reset(){analysisSnapshotText="";signalReferenceTime=initialStopLossPivotTime=0;}
    }
    void Check(bool ok,string message){if(!ok)throw new Exception(message);}
"""
        text = (COMMON / "Runtime/EaTextUtil.mqh").read_text(encoding="utf-8-sig")
        append = method(text, "appendField")
        source += "void appendField(ref string fromText,string fromName,string fromValue){" \
                  "int byteCount=Encoding.UTF8.GetByteCount(fromValue);" + append[append.index("fromText +="):] + "}\n"
        capture = (COMMON / "Strategy/EaStrategySource.mqh").read_text(encoding="utf-8-sig")
        source += "string direction(bool fromIsBuy){" + body("direction", capture) + "}\n"
        source += "bool capture(Data fromElliotAll,Wave fromCurrent,Snapshot fromSnapshot){" + body("capture", capture) + "}\n"
        for signature in (
            "void init(int fromTimeFrame)",
            "bool prepareSource(Data fromElliotAll,int fromBarTime,Snapshot fromSnapshot,string fromVersion)",
            "bool isAnalysisAvailable(Data fromElliotAll)",
            "void captureJudgmentPivot(Data fromJudgment,Snapshot fromSnapshot)",
            "void appendAnalysisSnapshot(ref string fromText,string fromPrefix,Data fromElliotAll)",
        ):
            name = signature.split("(")[0].split()[1]
            source += signature + "{" + body("EaStrategySnapshotBuilder" if name == "init" else name) + "}\n"
        frame = (COMMON / "Strategy/EaAnalysisSnapshotBuilder.mqh").read_text(encoding="utf-8-sig")
        source += "void appendFrame(ref string fromText,string fromPrefix,int fromFrame,Wave fromElliot){" \
                  + body("appendFrame", frame) + "}\n"
        source += "string number(double fromValue){" + body("snapshotNumber", text) + "}\n"
        for period in ("M5", "M15"):
            path = ROOT / f"Include/Mstng{period}Ea/Strategy/{period}EaStrategyDecision.mqh"
            strategy = path.read_text(encoding="utf-8-sig")
            self.assertIn(f": EaStrategySnapshotBuilder(PERIOD_{period})", strategy)
            self.assertIn("this.captureJudgment(strategy, fromSnapshot)", method(strategy, "evaluate"))
            capture = method(BUILDER.replace("ElliotAll *captureJudgment(", "void captureJudgment("), "captureJudgment")
            self.assertIn("this.captureJudgmentPivot(judgment, fromSnapshot);", capture)
            self.assertIn("fromSnapshot.correctionTimeFrame = fromStrategy.getCorrectionTimeFrame();", capture)
            source += f"bool {period}(Data fromElliotAll,int fromBarTime,Snapshot fromSnapshot)" \
                      + "{" + body("prepare", strategy) + "}\n"
        return source

    def test_decision_result_precedence_and_consumption(self):
        result = (COMMON / "Strategy/EaStrategyDecisionResult.mqh").read_text(encoding="utf-8-sig")
        source = r"""
using System;
public class Fixture {
    class Snapshot {
        public bool isJudge,isEntryEvaluated,isEntry,isStrategyEntry,isSignalConsumed;
        public int signalCount;
        public string entryResult,reasonCode;
        public Snapshot alertResult;
    }
    void apply(Snapshot fromSnapshot,bool fromAnalysisAvailable,string fromUnavailableReason) {
""" + method(result, "apply") + r"""
    }
    public string Run() {
        var row=new Snapshot();
        foreach(bool available in new[]{true,false})
        foreach(string reason in new[]{"","M5_REJECT","CORRECTION_DISABLED","H4_EMA200_UNMATCHED_OR_UNAVAILABLE"})
        foreach(bool judge in new[]{true,false})
        foreach(int count in new[]{0,1,2})
        foreach(bool entry in new[]{true,false}) {
            row.alertResult=new Snapshot{isJudge=judge,signalCount=count,isEntryEvaluated=available,isEntry=entry,entryResult="SKIP"};
            apply(row,available,reason);
            string expected=entry?"STRATEGY_ENTRY":"SKIP";
            if(count>1)expected="SIGNAL_ALREADY_CONSUMED";
            if(!judge)expected="JUDGE_REJECTED";
            if(!available)expected=reason==""?"JUDGMENT_ANALYSIS_UNAVAILABLE":reason;
            if(row.isJudge!=judge||row.signalCount!=count||row.isSignalConsumed!=(judge&&count==1)||
               row.isStrategyEntry!=entry||row.isEntryEvaluated!=available||row.reasonCode!=expected)
                throw new Exception("decision "+expected);
        }
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))
        for frame in ("M5", "M15", "H1"):
            path = ROOT / f"Include/Mstng{frame}Ea/Strategy/{frame}EaStrategyDecision.mqh"
            code = method(path.read_text(encoding="utf-8-sig"), "evaluate")
            call = "EaStrategyDecisionResult::apply(fromSnapshot, "
            if frame == "H1":
                self.assertLess(code.index(call + "true)"), code.index("this.getJudgeRejectReason(fromSnapshot)"))
            else:
                self.assertIn(call + "fromSnapshot.isJudgmentAnalysisAvailable, judgmentRejectReason);", code)
                if frame == "M15":
                    self.assertIn('string judgmentRejectReason = "";', code)
                    self.assertIn("if (this.useIndicator) { judgmentRejectReason = strategy.getJudgmentAnalysisRejectReason(); }",
                                  " ".join(code.split()))

    def test_ea_decisions_skip_only_unused_csv_text(self):
        base = (ROOT / "Include/Mstng/ExpertAdvisor/AbstractExpertAdvisor.mqh").read_text(encoding="utf-8-sig")
        self.assertRegex(base, r"void analyze\([^)]*const ExpertAdvisorCsvMode fromCsvMode = EA_CSV_ON_MATCH\)")
        self.assertIn('this.csvText = "";', method(base, "resetAnalysisOutcome"))
        analyze = method(base, "analyze")
        self.assertLess(analyze.index("this.resetAnalysisOutcome(entryCount);"), analyze.index("this.setCsvText();"))
        for period in ("M5", "M15", "H1"):
            with self.subTest(period=period):
                path = ROOT / f"Include/Mstng{period}Ea/Strategy/{period}EaStrategyDecision.mqh"
                evaluate = method(path.read_text(encoding="utf-8-sig"), "evaluate")
                self.assertIn("evaluator.evaluate(policy, fromElliotAll, signalCount, fromPreviousCount, fromSnapshot)", evaluate)
                self.assertLess(evaluate.index("evaluator.evaluate("), evaluate.index("evaluator.release();"))
                evaluator = (COMMON / "Strategy/EaStrategyEvaluator.mqh").read_text(encoding="utf-8-sig")
                common = method(evaluator.replace("ExpertAdvisorMTF_3in3 *evaluate(", "void evaluate("), "evaluate")
                self.assertLess(common.index("restoreSignalCount("), common.index("fromPolicy.create("))
                self.assertLess(common.index("fromPolicy.create("), common.index("this.analyze("))
                run = method(evaluator, "analyze")
                self.assertIn("this.strategy.analyze(fromElliotAll, GetPointer(fromSignalCount), 1, EA_CSV_DISABLED);", run)
                self.assertIn("fromSnapshot.alertResult = this.strategy.getAlertResult()", run)
                self.assertIn("delete this.strategy;", method(evaluator, "release"))
                self.assertNotIn("strategy.csvText", evaluate)

    def test_legacy_entry_csv_is_saved_then_reused_for_both_close_paths(self):
        legacy = ROOT / "Include/MstngEa"
        for name in ("Mtf3In3", "Mtf3In3BuySellD1", "MtfBuySellCount3"):
            path = legacy / f"Strategy/ExpertAdvisor{name}Adapter.mqh"
            adapter = path.read_text(encoding="utf-8-sig")
            entry = method(adapter.replace("SignalDecision analyzeEntry(", "void analyzeEntry("), "analyzeEntry")
            self.assertIn(".analyze(elliotAllValue, this.signalCount, 1, EA_CSV_ON_ENTRY)", entry)
            self.assertIn(f"signalDecision.csvText = this.expertAdvisor{name}.csvText;", entry)
        controller = (legacy / "App/EaController.mqh").read_text(encoding="utf-8-sig")
        attempt = method(controller, "tryEntry")
        self.assertLess(attempt.index("writeMtf3In3AlertCsv("), attempt.index("if (!signalDecision.isEntry)"))
        self.assertEqual(attempt.count("signalDecision.csvText"), 2)
        self.assertIn("fromSignalDecision.csvText", method(controller, "writeMtf3In3AlertCsv"))
        executor = (legacy / "Trade/TradeExecutor.mqh").read_text(encoding="utf-8-sig")
        opened = method(executor, "openPosition")
        self.assertLess(opened.index("!this.isSuccessRetcode("), opened.index("savePendingCsvText(csvTextValue)"))
        for name in ("closePosition", "onTradeTransaction"):
            close = method(executor, name)
            self.assertLess(close.index("loadPendingCsvText()"), close.index("tradeCsvLogger.writeTrade("))
            self.assertLess(close.index("closeTradeCsvLogger.writeTrade("), close.index("clearPendingCsvText()"))
            self.assertEqual(len(re.findall(r"entryCsvText\s*\);", close)), 2)
        for name in ("TradeCsvLogger", "CloseTradeCsvLogger"):
            logger = (legacy / f"Logging/{name}.mqh").read_text(encoding="utf-8-sig")
            self.assertIn("entry_csv_text", method(logger, "writeHeaderIfNeeded"))
            self.assertEqual(method(logger, "writeTrade").count("this.appendCsvField("), 15)

    def test_validation_csv_uses_entry_text_or_builds_it_for_alert_only(self):
        path = ROOT / "Include/Mstng/ExpertAdvisor/Alert/Mtf3In3AlertCsvWriter.mqh"
        writer = path.read_text(encoding="utf-8-sig")
        row = method(writer, "setRowValues")
        for name in ("setHeaderValues", "setRowValues"):
            self.assertEqual(method(writer, name).count("fromValues[index++]"), 80)
        field = row[row.index("string analysisCsv ="):row.index("return validateFieldCount")]
        fixture = r"""
public class Fixture {
    int calls;
    string getCsv(bool detail){calls++;return detail?"generated":"wrong";}
    string Build(string fromEntryCsvText){
        var fromElliotAll=this;
        int index=0;
        var fromValues=new string[1];
""" + field + r"""
        return fromValues[0];
    }
    public void Run(){
        if(Build("entry,original")!="entry,original" || calls!=0)throw new System.Exception("duplicate CSV");
        if(Build("")!="generated" || calls!=1)throw new System.Exception("missing validation data");
    }
}
"""
        run_csharp(fixture, "(New-Object Fixture).Run()")

    def test_decision_preconditions_and_count_restoration(self):
        source = self.fixture() + r"""
    const int INT_MAX=int.MaxValue;
    class SignalCount {
        public bool restoreCount(int time,bool buy,int count){return time==100 && buy && count!=42;}
    }
"""
        checks = (COMMON / "Strategy/EaStrategyDecisionValidator.mqh").read_text(encoding="utf-8-sig")
        for signature in (
            "bool validateCount(int fromPreviousCount,Snapshot fromSnapshot)",
            "bool validateSnapshot(Data fromElliotAll,Snapshot fromSnapshot,int fromTimeFrame,bool fromAnalysisAvailable)",
            "bool restoreSignalCount(SignalCount fromSignalCount,int fromPreviousCount,Snapshot fromSnapshot)",
        ):
            name = signature.split("(")[0].split()[1]
            source += signature + "{" + body(name, checks) + "}\n"
        source += "bool validateDecision(Data fromElliotAll,int fromPreviousCount,Snapshot fromSnapshot," \
                  "int fromMinimumRankDifference=1){" + body("validateDecision").replace("EaStrategyDecisionValidator::", "") + "}\n"
        evaluator = (COMMON / "Strategy/EaStrategyEvaluator.mqh").read_text(encoding="utf-8-sig")
        run = body("evaluate", evaluator.replace("ExpertAdvisorMTF_3in3 *evaluate(", "void evaluate("))
        restore = run[:run.index("this.release();")].replace("EaStrategyDecisionValidator::", "")
        restore = restore.replace("fromSignalCount", "signalCount").replace("return null;", "return false;")
        policy = (COMMON / "Strategy/EaStrategyDecisionPolicy.mqh").read_text(encoding="utf-8-sig")
        source += """
    class Policy {
        public int minimumRankDifference,period;
        public bool useIndicator,correction;
        public double h4Limit,h1Limit;
        public Policy(int fromPeriod,bool fromUseIndicator,bool fromCorrection=true){
""" + body("EaStrategyDecisionPolicy", policy) + """
        }
    }
    bool useIndicator=true,directionCorrectionEnabled=true,fromDirectionCorrectionEnabled=true;
    double fromH4MaxFibonacciExpansionPercent=0,fromH1MaxFibonacciExpansionPercent=0;
"""
        for period in ("M5", "M15", "H1"):
            path = ROOT / f"Include/Mstng{period}Ea/Strategy/{period}EaStrategyDecision.mqh"
            code = body("evaluate", path.read_text(encoding="utf-8-sig"))
            code = code[:code.index("EaStrategyEvaluator evaluator;")] + restore
            code = code.replace("EaStrategyDecisionPolicy policy(", "var policy=new Policy(")
            code = code.replace("SignalCount signalCount(fromElliotAll.marketContext);", "var signalCount=new SignalCount();")
            signature = "(Data fromElliotAll,int fromPreviousCount,Snapshot fromSnapshot,int fromMinimumRankDifference)"
            if period == "M5":
                prefix, conditional = code.split("#ifdef MSTNG_M5_D1_RELAXED_COMPARISON")
                comparison, suffix = conditional.split("#endif")
                source += "bool checkComparison" + signature + "{" + prefix + comparison + suffix + "return true;}\n"
                code = prefix + suffix
            source += "bool check" + period + signature + "{" + code + "\nreturn true;}\n"
        source += r"""
    public string Run(int frame){
        init(frame);
        Func<Data,int,Snapshot,int,bool> evaluate=checkM5;
        if(frame==PERIOD_M15)evaluate=checkM15;
        if(frame==PERIOD_H1)evaluate=checkH1;
        var data=new Data(frame);
        var snapshot=new Snapshot{signalReferenceTime=100,isBuy=true,signalReferencePrice=150.25,signalReferenceIsHigh=true};
        Action<Data,int,int,string> verify=(input,count,rank,expected)=>{
            snapshot.reasonCode="NOT_EVALUATED";
            bool result=evaluate(input,count,snapshot,rank);
            Check(result==(expected=="NOT_EVALUATED") && snapshot.reasonCode==expected,frame+" "+expected);
        };
        verify(null,-1,0,"SIGNAL_COUNT_INVALID");
        verify(data,INT_MAX,4,"SIGNAL_COUNT_INVALID");
        if(frame==PERIOD_M5){
            verify(data,0,0,"NOT_EVALUATED");
            evaluate=checkComparison;
            verify(null,-1,0,"SIGNAL_COUNT_INVALID");
            verify(null,0,0,"RANK_DIFFERENCE_INVALID");
            verify(data,0,8,"RANK_DIFFERENCE_INVALID");
            verify(data,0,7,"NOT_EVALUATED");
            evaluate=checkM5;
        }
        verify(null,0,4,"ANALYSIS_UNAVAILABLE");
        verify(data,0,4,"NOT_EVALUATED");
        verify(data,INT_MAX-1,4,"NOT_EVALUATED");
        verify(data,42,4,"SIGNAL_COUNT_RESTORE_FAILED");
        Check(!evaluate(data,0,snapshot,4) && snapshot.reasonCode=="ANALYSIS_UNAVAILABLE","already evaluated");
        snapshot.signalReferenceTime=0;
        verify(data,0,4,"ANALYSIS_UNAVAILABLE");
        snapshot.signalReferenceTime=101;
        verify(data,0,4,"ANALYSIS_SNAPSHOT_CHANGED");
        snapshot.signalReferenceTime=100;
        data.elliotCurrent.isBuy=false;
        verify(data,0,4,"ANALYSIS_SNAPSHOT_CHANGED");
        data.elliotCurrent.isBuy=true;
        string mismatch="ANALYSIS_SNAPSHOT_CHANGED";
        if(frame==PERIOD_H1)mismatch="NOT_EVALUATED";
        data.elliotCurrent.pivot.rate=151;
        verify(data,0,4,mismatch);
        data.elliotCurrent.pivot.rate=150.25;
        data.elliotCurrent.pivot.isPeak=false;
        verify(data,0,4,mismatch);
        data.elliotCurrent.pivot=null;
        verify(data,0,4,"ANALYSIS_SNAPSHOT_CHANGED");
        data.isAnalysisSucceeded=false;
        verify(data,0,4,"ANALYSIS_UNAVAILABLE");
        return "OK";
    }
}
"""
        records = run_csharp(source, "6,5,4 | ForEach-Object { (New-Object Fixture).Run($_) }")
        self.assertEqual(records.splitlines(), ["OK"] * 3)

    def test_source_and_selected_pivots_and_record_order(self):
        source = self.fixture() + r"""
    public string Run(int frame){
        init(frame);
        var data=new Data(frame);
        var snapshot=new Snapshot();
        Func<Data,int,Snapshot,bool> prepare=M5;
        if(frame==PERIOD_M15)prepare=M15;
        Check(!prepare(null,123,snapshot) && snapshot.reasonCode=="ANALYSIS_UNAVAILABLE","missing analysis");
        int otherFrame=PERIOD_M5;
        if(frame==PERIOD_M5){otherFrame=PERIOD_M15;}
        Check(!prepare(new Data(otherFrame),123,snapshot),"wrong timeframe");
        data.waves[PERIOD_H4].latest=null;
        Check(!prepare(data,123,snapshot),"missing higher wave");
        data.waves[PERIOD_H4].latest=new Point();
        data.elliotCurrent.pivot=null;
        Check(!prepare(data,123,snapshot),"missing pivot");
        data.elliotCurrent.pivot=new Point();
        data.ask=149;
        Check(!prepare(data,123,snapshot) && snapshot.reasonCode=="PRICE_UNAVAILABLE","crossed quotes");
        data.ask=150.01;
        Check(prepare(data,123,snapshot) && snapshot.reasonCode=="NOT_EVALUATED","prepare");
        Check(snapshot.barTime==123 && snapshot.evaluatedTime==456 && snapshot.signalSide=="BUY"
              && snapshot.bid==150 && snapshot.ask==150.01 && snapshot.spreadPips==1,"quotes");
        var selected=new Data(frame);
        selected.elliotCurrent.pivot=new Point{barTime=200,rate=149,isPeak=false};
        captureJudgmentPivot(selected,snapshot);
        Check(snapshot.signalReferenceTime==100 && snapshot.signalReferencePrice==150.25 && snapshot.signalReferenceIsHigh
              && snapshot.initialStopLossPivotTime==200 && snapshot.initialStopLossPivotPrice==149
              && !snapshot.initialStopLossPivotIsHigh && snapshot.isJudgmentAnalysisAvailable,"separate pivots");
        appendAnalysisSnapshot(ref snapshot.analysisSnapshotText,"SELECTED",selected);
        return snapshot.analysisSnapshotText;
    }
}
"""
        records = run_csharp(source, "6,5 | ForEach-Object { (New-Object Fixture).Run($_) }").splitlines()
        self.assertEqual(len(records), 2)
        for period, record in zip(("M5", "M15"), records):
            with self.subTest(period=period):
                frames = ["MN1", "W1", "D1", "H4", "H1", "M15"] + (["M5"] if period == "M5" else [])
                expected = f"{period}_EA_ANALYSIS_V1"
                for stage in ("SOURCE", "SELECTED"):
                    expected += f"|{stage}_AVAILABLE#1=1"
                    for frame in frames:
                        adjusted = stage == "SELECTED" and frame == period
                        fields = (("DIRECTION", "BUY"), ("WAVE_DIRECTION", "SELL"), ("EMA200", "BUY"),
                                  ("GMMA_TREND", "2"), ("GMMA_CROSS", "3"), ("ELLIOT_LABEL", "3"),
                                  ("ORIGINAL_ELLIOT_INDEX", "3"), ("ORIGINAL_ELLIOT_LABEL", "iii"),
                                  ("FE_PERCENT", "123.50000000"), ("LATEST_TIME", "100"), ("LATEST_ADDED", "0"),
                                  ("PIVOT_TIME", "200" if adjusted else "100"),
                                  ("PIVOT_PRICE", "149.00000000" if adjusted else "150.25000000"),
                                  ("PIVOT_HIGH", "0" if adjusted else "1"))
                        for name, value in fields:
                            expected += f"|{stage}_PERIOD_{frame}_{name}#{len(value)}={value}"
                self.assertEqual(record, expected)


if __name__ == "__main__":
    unittest.main()
