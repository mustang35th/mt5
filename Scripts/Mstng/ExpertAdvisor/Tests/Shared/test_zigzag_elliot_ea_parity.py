"""Compare the normal and integrated EA entry paths without connecting to MT5."""

from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import (
    DIRECTORY, ROOT, caller_fixture, class_fixture, method, production_fixture, run_csharp, syntax,
)


def read(path):
    return path.read_text(encoding="utf-8-sig")


COMMON = ROOT / "Include/MstngEaCommon/Strategy"
NORMAL = ROOT / "Include/Mstng/Indicator/ZigZagElliot"
INTEGRATED = DIRECTORY / "ZigZagElliotEa"


class ZigZagElliotEaParityTests(unittest.TestCase):
    def test_strategy_and_configuration_match(self):
        # Run both production configuration paths and the production factory.
        source = production_fixture().replace("base(context,config)", "base(context,config,draw)")
        header = "public class ExpertAdvisorMtf3In3Config : MqlApi {"
        source = source.replace(header, header + """
    public bool useIndicatorDirectionCorrection,h1DisplayWaveEntryLimitEnabled,m5LongMediumGapDirectionEnabled,m15LongMediumGapDirectionEnabled;
    public int m1CurrencyStrengthGapDirectionMode;
    public int higherAddedPointLimit=-1;
    public bool m15D1ToM15EntryPolicyEnabled,h1D1ToH1EntryPolicyEnabled;
    public bool currencyStrengthEnabled,currencyStrengthEntryFilterEnabled;
    public void applyH1EntryPolicy() {}
""")
        source += caller_fixture()
        added = read(ROOT / "Include/Mstng/ExpertAdvisor/Entry/Mtf3In3AddedPointPolicy.mqh")
        source += """
public class Added {
    static int countHigher(int count){return count;}
    public static bool allows(int fromSelected,int fromLimit){
""" + method(added, "allows") + """
    }
}
"""
        for path, name in ((NORMAL / "Alert/Policy", "ZigZagElliotTimeFramePolicy"), (COMMON, "EaIndicatorPolicy")):
            body = read(path / (name + ".mqh")).replace("ENUM_TIMEFRAMES", "int")
            source += class_fixture(body.replace("ZigZagElliotConfig", "ExpertAdvisorMtf3In3Config"), name)

        indicator = read(ROOT / "Indicators/ZigZagElliot.mq5")
        self.assertIn("ZigZagElliotTimeFramePolicy::applyIndicator(", method(indicator, "applyEntrySettings"))
        source = source.replace("public class ZigZagElliotTimeFramePolicy : MqlApi {", """
public class ZigZagElliotTimeFramePolicy : MqlApi {
    const bool ZZE_DEFAULT_M1_CORRECTION=true,ZZE_DEFAULT_H1_WAVE_LIMIT=false;
    const bool ZZE_DEFAULT_M1_STRENGTH_FILTER=true,ZZE_DEFAULT_M5_STRENGTH_FILTER=true;
    const int indicatorHigherAddedPointLimit=1,ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE=1,M1_CURRENCY_STRENGTH_GAP_OFF=0;
""")
        source += """
public class Compare : MqlApi {
    static ExpertAdvisorMtf3In3Config settings(int frame,bool correction,bool strength) {
        var config=new ExpertAdvisorMtf3In3Config();
        ZigZagElliotTimeFramePolicy.applyIndicator(config,frame);
        if(!config.m1DirectionCorrectionEnabled || !config.h1DirectionCorrectionEnabled || !config.currencyStrengthEnabled || !config.currencyStrengthEntryFilterEnabled)
            throw new Exception("indicator defaults");
        // Exercise the EA's optional overrides as well as the fixed indicator defaults.
        config.h1DirectionCorrectionEnabled=correction;
        config.currencyStrengthEnabled=config.currencyStrengthEntryFilterEnabled=strength;
        return config;
    }
    public static void Run(){
        foreach(int frame in new[]{PERIOD_M1,PERIOD_M5}){
            var shared=settings(frame,true,true);
            if(!shared.useIndicatorDirectionCorrection || shared.higherAddedPointLimit!=1
               || shared.h1DisplayWaveEntryLimitEnabled || shared.m5LongMediumGapDirectionEnabled
               || shared.m1CurrencyStrengthGapDirectionMode!=0 || shared.m5D1ToM5EntryPolicyEnabled!=(frame==PERIOD_M5)
               || (frame==PERIOD_M5 && shared.m5CurrencyStrengthMinimumRankDifference!=1))
                throw new Exception("M1/M5 shared entry defaults");
        }
        var m5=EaIndicatorPolicy.create(new MarketContext(PERIOD_M5));
        if(m5==null || m5.correctionInitializations!=0 || m5.Args.Length!=1 || (bool)m5.Args[0] || EaIndicatorPolicy.create(new MarketContext(PERIOD_H1))!=null)
            throw new Exception("M5 factory");
        foreach(int frame in new[]{PERIOD_M5,PERIOD_H1,PERIOD_M15})
        foreach(bool correction in new[]{false,true})
        foreach(bool strength in new[]{false,true}){
            var market=new MarketContext(frame);
            var normal=ZigZagElliotStrategyFactory.create(market,settings(frame,correction,strength));
            var ea=EaIndicatorPolicy.create(market,correction,strength);
            if(ea==null || ea.correctionInitializations!=1 || normal.correctionInitializations!=1)
                throw new Exception("shared correction must be enabled exactly once");
            if(normal.higherAddedPointLimit!=1 || ea.higherAddedPointLimit!=-1)
                throw new Exception("only the chart applies the added-point limit");
            foreach(int count in new[]{-1,0,1,2,4}){
                bool allowed=count==0 || count==1;
                if(Added.allows(count,normal.higherAddedPointLimit)!=allowed ||
                   !Added.allows(count,ea.higherAddedPointLimit))throw new Exception("higher points: chart vs EA");
                if(frame==PERIOD_M5){
                    var monitor=new MonitorCaller().Run(market,settings(frame,true,true));
                    if(Added.allows(count,monitor.higherAddedPointLimit)!=allowed)
                        throw new Exception("M5 monitor higher points");
                }
            }
            if(frame==PERIOD_M5){
                if(normal.GetType()!=ea.GetType() || !(bool)normal.Args[0] || (bool)ea.Args[0])
                    throw new Exception("M5 strategy or drawing mismatch");
                continue;
            }
            if(normal.GetType()!=ea.GetType() || !(bool)normal.Args[1] || (bool)ea.Args[1])
                throw new Exception("strategy or drawing mismatch");
            var left=normal.Args[0]; var right=ea.Args[0];
            foreach(var field in left.GetType().GetFields()){
                if(field.IsStatic || field.Name=="m5CurrencyStrengthMinimumRankDifference" || field.Name=="higherAddedPointLimit" || field.Name=="m1DirectionCorrectionEnabled")continue;
                if(!Object.Equals(field.GetValue(left),field.GetValue(right)))throw new Exception(field.Name);
            }
            var config=(ExpertAdvisorMtf3In3Config)right;
            if(config.h1H4WaveRestrictionEnabled || config.h1DirectionCorrectionEnabled!=correction
               || config.currencyStrengthEntryFilterEnabled!=strength || config.h1W1ConfirmationMode!=0
               || config.h1Ema200ConfirmationMode!=1 || config.m15H4MaxFibonacciExpansionPercent!=0
               || config.m15H1MaxFibonacciExpansionPercent!=0)throw new Exception("entry policy");
        }
        if(EaIndicatorPolicy.create(new MarketContext(PERIOD_M1),true,true)!=null)throw new Exception("M1");
    }
}
"""
        run_csharp(source, "[Compare]::Run()")

    def test_strength_reference_bar_and_completeness(self):
        self.assertIn("EaStrengthBarPolicy::matchesBar(", method(read(COMMON / "EaCurrencyStrengthLoader.mqh"), "load"))
        matches = method(read(COMMON / "EaStrengthBarPolicy.mqh"), "matchesBar")
        ranks = read(NORMAL / "Strength/ZigZagElliotEntryRanks.mqh")
        interval = read(ROOT / "Include/Mstng/Common/M5BarInterval.mqh")
        seconds = re.search(r"#define M5_BAR_SECONDS (\d+)", interval)[1]
        start = method(interval, "getBarTime").replace("datetime", "long").replace("M5_BAR_SECONDS", seconds)
        source = """
using System;
public class M5BarInterval { public static long getBarTime(long fromTime) {""" + start + """} }
public class Matches {
    const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=60;
    static int PeriodSeconds(int frame){return frame*60;}
    class Info {
        public long targetM5BarTime=36000,actual=36000;
        public bool medium=true;
        public bool isExactMediumShortM5Bar(){return medium && actual==targetM5BarTime;}
        public bool isExactLongMediumM5Bar(){return actual==targetM5BarTime;}
        public bool isExactM5Bar(){return medium && isExactLongMediumM5Bar();}
    }
    class ZigZagElliotEntryRanks {
        public static bool longMediumOnly(int fromFrame){""" + method(ranks, "longMediumOnly") + """}
        static bool mediumShortOnly(int fromFrame){""" + method(ranks, "mediumShortOnly") + """}
        static bool hasExact(Info fromInfo,int fromFrame,bool fromLongMediumOnly){""" + method(ranks, "hasExact") + """}
        public static bool hasRanksAt(Info fromInfo,int fromFrame,long fromTargetM5BarTime,bool fromLongMediumOnly){
""" + method(ranks, "hasRanksAt") + """
        }
    }
    static bool check(int fromPeriod,long fromBarTime,long fromExecutionTime,Info fromInfo){
""" + matches.replace("datetime ", "long ").replace("::", ".") + """
    }
    public static void Run(){
        var info=new Info();
        foreach(int frame in new[]{5,15,60}){
            if(!check(frame,36000,36001,info))throw new Exception("on time");
            info.actual=35700;
            if(check(frame,36000,36001,info))throw new Exception("stale");
            info.actual=36000;
        }
        if(check(1,36000,36000,info)||check(15,36000,35999,info))throw new Exception("invalid bar");
        info.targetM5BarTime=info.actual=36300;
        if(check(5,36000,36300,info)||!check(15,36000,36300,info))throw new Exception("M5 boundary");
        if(!check(15,36000,36301,info)||check(15,36000,36299,info))throw new Exception("M5 roll");
        info.medium=false;
        if(!check(60,36000,36301,info)||check(15,36000,36301,info))throw new Exception("H1 only");
        info.medium=true;
        info.targetM5BarTime=info.actual=36900;
        if(check(15,36000,36900,info)||!check(60,36000,36900,info))throw new Exception("M15 roll");
        info.targetM5BarTime=info.actual=39600;
        if(check(60,36000,39600,info))throw new Exception("H1 roll");
    }
}
"""
        run_csharp(source, "[Matches]::Run()")

    def test_indicator_to_ea_first_signal_and_range_rejection(self):
        # Execute the production signal-count branch and EA mapping against controlled gate results.
        analyze = method(read(DIRECTORY / "AbstractExpertAdvisor.mqh"), "analyze")
        count = analyze[analyze.index("if (this.isCurrencyStrengthEntryAllowed())"):analyze.index("if (this.isAlert)")]
        count = re.sub(r"this.sourceElliotAll.mailTitile = .*?;", "", count)
        result = method(read(DIRECTORY / "ExpertAdvisorMTF_3in3.mqh").replace("Mtf3In3AlertResult", "int"),
                        "getAlertResult")
        result = result[result.index("result.isJudge ="):result.index("result.isSendMail =")]
        evaluate = method(read(COMMON / "EaStrategyDecisionResult.mqh"), "apply")
        check_range = method(read(DIRECTORY / "Entry/Mtf3In3IndicatorEntryFilter.mqh"), "isH1RangeAllowed")
        check_range = check_range[check_range.index('if (fromRange.status == "WARN")'):
                                  check_range.index('if (fromRange.status == "UNKNOWN")')]
        check_range = check_range.replace("fromRange.status", "status").replace(
            "ElliotEntryReason::H1_RANGE_REJECTED", '"H1_RANGE_REJECTED"')
        source = """
using System;
public class Decision {
    class Row {
        public bool isJudge,isEntryEvaluated,isAlert,isEntry,isEntryCountMatch,isStrategyEntry,isSignalConsumed;
        public int signalCount,entryCount;
        public string reasonCode,entryResult;
        public Row alertResult;
    }
    bool isJudgeMatched,isEntryEvaluated,isAlert,isEntry,judge,strength;
    int signalCountResult,entryCountResult=1,previous;
    string status,reason="NOT_EVALUATED";
    bool isCurrencyStrengthEntryAllowed(){return strength;}
    bool isJudge(){return judge;}
    int addCount(int time,bool buy){return previous+1;}
    bool allowed(ref string fromRejectReason){""" + check_range + """
        return true;
    }
    void setEntry(){isEntry=allowed(ref reason);if(isEntry)reason="ENTRY";}
    void setCsvText(){}
    void setStopLoss(){}
    void apply(Row fromSnapshot,bool fromAnalysisAvailable,string fromUnavailableReason){""" + evaluate + """
    }
    void compare(){
        const int fromCsvMode=0,EA_CSV_ON_MATCH=1,EA_CSV_ON_ENTRY=2,entryCount=1,sourceSignalTime=123;
        const bool sourceIsBuy=true;
        var fromSignalCount=this;
""" + count + """
        var result=new Row();
""" + result + """
        result.entryResult=reason;
        var ea=new Row {alertResult=result};
        var missing=new Row {alertResult=result};
        apply(missing,false,"CORRECTION_ANALYSIS_FAILED");
        if(missing.reasonCode!="CORRECTION_ANALYSIS_FAILED")throw new Exception("rejection lost");
        apply(missing,false,"");
        if(missing.reasonCode!="JUDGMENT_ANALYSIS_UNAVAILABLE")throw new Exception("fallback");
        apply(ea,true,"");
        bool first=judge && strength && previous==0;
        if(ea.isJudge!=(judge && strength) || result.isAlert!=first || ea.isSignalConsumed!=first
           || ea.isEntryEvaluated!=first || ea.isStrategyEntry!=result.isEntry
           || ea.isStrategyEntry!=(first && status!="WARN")) throw new Exception("entry mismatch");
        if(first && status=="WARN" && ea.reasonCode!="H1_RANGE_REJECTED")throw new Exception("P50 rejection");
        if(judge && strength && previous>0 && ea.reasonCode!="SIGNAL_ALREADY_CONSUMED")
            throw new Exception("repeated signal");
    }
    public static void Run(){
        foreach(bool judge in new[]{false,true})
        foreach(bool strength in new[]{false,true})
        foreach(int previous in new[]{0,1,2})
        foreach(string status in new[]{"CLEAR","WARN","UNKNOWN"})
            new Decision {judge=judge,strength=strength,previous=previous,status=status}.compare();
    }
}
"""
        run_csharp(source, "[Decision]::Run()")

    def test_correction_snapshot(self):
        recorder = read(COMMON / "EaIndicatorResultRecorder.mqh")
        body = method(recorder, "recordCorrection").replace("ENUM_TIMEFRAMES", "int").replace("NULL", "null")
        body = body.replace("EaTextUtil::appendField(fromText,", "appendField(ref fromText,")
        append = method(read(COMMON.parent / "Runtime/EaTextUtil.mqh"), "appendField")
        append = "int byteCount=System.Text.Encoding.UTF8.GetByteCount(fromValue); " + append[append.index("fromText +="):]
        source = """
using System;
public class CorrectionRecord {
    const int PERIOD_CURRENT=0;
    class Analysis { public int secondCorrectionTimeFrame; }
    static string EnumToString(int frame){return "PERIOD_"+frame;}
    static string IntegerToString(int value){return value.ToString();}
    static void appendField(ref string fromText,string fromName,string fromValue){""" + append + """}
    static void record(ref string fromText,int fromFirst,Analysis fromSelected,string fromReason){""" + body + """}
    static void verify(int first,Analysis selected,string reason,int second,string status){
        string text="|CORRECTION_TIME_FRAME="+first;
        record(ref text,first,selected,reason);
        string frame=EnumToString(second);
        if(text!="|CORRECTION_TIME_FRAME="+first+"|SECOND_CORRECTION_TIME_FRAME#"+frame.Length+"="+frame+
            "|CORRECTION_STATUS#"+status.Length+"="+status+"|CORRECTION_REASON#"+reason.Length+"="+reason)
            throw new Exception(text);
    }
    public static void Run(){
        verify(0,new Analysis(),"",0,"NONE");
        verify(1440,new Analysis(),"",0,"APPLIED");
        verify(1440,new Analysis{secondCorrectionTimeFrame=240},"",240,"APPLIED");
        verify(0,null,"",0,"UNAVAILABLE");
        foreach(string reason in new[]{"CORRECTION_DISABLED","CORRECTION_LIMIT_EXCEEDED",
                  "H4_EMA200_UNMATCHED_OR_UNAVAILABLE","H1_EMA200_UNMATCHED_OR_UNAVAILABLE","CORRECTION_ANALYSIS_FAILED"})
            verify(0,null,reason,0,"REJECTED");
    }
}
"""
        run_csharp(source, "[CorrectionRecord]::Run()")

    def test_integrated_only_and_recorded_before_release(self):
        entry = read(ROOT / "Experts/ZigZagElliotEa.mq5")
        self.assertIn("config.indicator.enabled = true;", entry)
        self.assertNotRegex(entry, r"inpH[14]Limit")
        frames = read(INTEGRATED / "ZigZagElliotEaFrames.mqh")
        settings = read(INTEGRATED / "ZigZagElliotEaConfigMapper.mqh")
        self.assertIn("ZigZagElliotEaConfigMapper::configureM15(fromConfig, this.config, fromSession, fromProtectionOnly)", frames)
        self.assertIn("ZigZagElliotEaConfigMapper::configureH1(fromConfig, GetPointer(this), fromProtectionOnly)", frames)
        for name, call in (("configureM15", "fromTarget.indicator = fromConfig.indicator;"),
                           ("configureH1", "fromTarget.setIndicatorSettings(fromConfig.indicator);")):
            configure = method(settings, name)
            self.assertLess(configure.index("if (!fromProtectionOnly)"), configure.index(call))
        self.assertIn("this.indicatorSettings = fromConfig.indicator;",
                      read(INTEGRATED / "Controller/ZigZagElliotEaH1All.mqh"))
        self.assertIn("this.enabled = false;", read(COMMON.parent / "Config/EaIndicatorSettings.mqh"))
        self.assertIn("ZigZagElliotEaConfigMapper::configureM5(fromConfig, this.config, settings, fromSession, fromProtectionOnly)", frames)
        self.assertIn("fromTarget.useIndicatorDirectionCorrection = !fromProtectionOnly && fromConfig.indicator.enabled;", settings)
        m5 = ROOT / "Include/MstngM5Ea/Strategy"
        self.assertIn("fromConfig.useIndicatorDirectionCorrection", method(read(m5 / "M5EaStrategy.mqh"), "initialize"))
        decision = method(read(m5 / "M5EaStrategyDecision.mqh"), "evaluate")
        self.assertIn("EaStrategyDecisionPolicy policy(PERIOD_M5, this.useIndicator)", decision)
        policy = read(COMMON / "EaStrategyDecisionPolicy.mqh")
        self.assertIn("const bool fromCorrection = true", policy)
        self.assertIn("EaIndicatorPolicy::create(fromContext, this.correction, fromStrength)", policy)
        self.assertIn("fromPolicy.create(fromSignalCount.marketContext, fromElliotAll.isCurrencyStrengthEntryFilterEnabled)",
                      read(COMMON / "EaStrategyEvaluator.mqh"))
        self.assertLess(decision.index("EaIndicatorResultRecorder::recordCorrection("), decision.index("evaluator.release()"))
        recorder = method(read(COMMON / "EaIndicatorResultRecorder.mqh"), "recordIndicatorResult")
        self.assertLess(recorder.index("recordCorrection("), recorder.index("if (fromSelected == NULL)"))
        for frame in ("M15", "H1"):
            root = ROOT / f"Include/Mstng{frame}Ea"
            config = read(root / f"Config/{frame}EaConfig.mqh")
            self.assertIn(f"this.indicator.entryText(PERIOD_{frame})", config)
            decision = method(read(root / f"Strategy/{frame}EaStrategyDecision.mqh"), "evaluate")
            self.assertIn("if (this.useIndicator)", decision)
            self.assertIn(f"EaStrategyDecisionPolicy policy(PERIOD_{frame}, this.useIndicator,", decision)
            self.assertIn(f"if (this.period == PERIOD_{frame})", policy)
            self.assertIn("evaluator.evaluate(policy,", decision)
            self.assertLess(decision.index("EaIndicatorResultRecorder::recordIndicatorResult("), decision.index("evaluator.release()"))
        runtime = ROOT / "Include/MstngH1Ea/Runtime"
        seal = method(read(runtime / "H1EaDecisionBuilder.mqh"), "seal")
        self.assertLess(seal.index("text += fromDecision.indicatorSnapshotText;"),
                        seal.index("fromDecision.analysisSnapshotText = text;"))
        self.assertNotIn("text += fromDecision.analysisSnapshotText;", seal)
        self.assertIn("CURRENCY_STRENGTH_WAIT_EXPIRED", read(runtime / "H1EaEntryController.mqh"))


if __name__ == "__main__":
    unittest.main()
