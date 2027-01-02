"""Execute production Factory/configuration code with recording constructors.

MQL syntax is adapted to C#. Strategy constructors record the selected type,
context and forwarded arguments; these tests do not execute trading decisions.
The three indicator call-site configuration blocks are also production code.
"""

from pathlib import Path
import re
import sys
import unittest


ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Database/Tests"))
from Common.test_m5_observation_history_reader import block_end, code_only, method, run_csharp


DIRECTORY = ROOT / "Include/Mstng/ExpertAdvisor"
FACTORY = DIRECTORY / "Strategy/ExpertAdvisorMtf3In3Factory.mqh"
CONFIG = DIRECTORY / "Strategy/ExpertAdvisorMtf3In3Config.mqh"
M5_POLICY = DIRECTORY / "Entry/Mtf3In3M5Policy.mqh"
FIELDS = (
    "isDrawArrow", "h1W1ConfirmationMode", "h1DirectionAlignmentMode", "h1Ema200ConfirmationMode",
    "h1DirectionCorrectionEnabled", "m15H4MaxFibonacciExpansionPercent", "m15H1MaxFibonacciExpansionPercent",
    "h1Mn1AndW1Ema200Required", "h1H4WaveRestrictionEnabled", "m5Mn1AndW1Ema200Required",
    "m5D1ToM5EntryPolicyEnabled", "m5CurrencyStrengthMinimumRankDifference",
    "m15CurrencyEma200DistanceEnabled", "m15LongMediumCurrencyStrengthEnabled",
    "m1M5AndM1WavePolicyEnabled", "m1DirectionCorrectionEnabled",
)


def syntax(source):
    source = re.sub(r"\bconst\s+", "", source)
    source = re.sub(r"\bH1(?:W1Confirmation|DirectionAlignment|Ema200Confirmation)Mode\b", "int", source)
    source = re.sub(r"\b(\w+)\s*&\s*(\w+)", r"\1 \2", source)
    source = re.sub(r"\bExpertAdvisorMTF_3in3\s*\*", "ExpertAdvisorMTF_3in3 ", source)
    source = source.replace("::", ".").replace("NULL", "null")
    source = re.sub(r"\bExpertAdvisorMtf3In3Config\s+(\w+)\s*;",
                    r"ExpertAdvisorMtf3In3Config \1 = new ExpertAdvisorMtf3In3Config();", source)
    return source


def class_fixture(source, name):
    opening = re.search(r"\b(?:class|struct) " + name + r"\s*\{", source).end() - 1
    body = source[opening + 1:block_end(code_only(source), opening)]
    body = re.sub(r"\b(?:public|private|protected)\s*:", "", body)
    body = syntax(body)
    body = re.sub(r"^(\s{4})(?=(?:static\s+)?(?:bool|int|double|void|ExpertAdvisorMTF_3in3|" + name + r")\b)",
                  r"\1public ", body, flags=re.M)
    return "public class " + name + " : MqlApi {\n" + body + "\n}\n"


API = r'''
using System;
using System.Globalization;
using System.Linq;
public class MqlApi {
    public const int PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,
        PERIOD_H1=16385,PERIOD_H4=16388,PERIOD_D1=16408,PERIOD_W1=32769,PERIOD_MN1=49153;
    public const int H1_W1_CONFIRMATION_OFF=0,H1_W1_CONFIRMATION_OBSERVE_ONLY=1,
        H1_W1_CONFIRMATION_DIRECTION_OR_EMA200=2,H1_W1_CONFIRMATION_DIRECTION_AND_EMA200=3;
    public const int H1_DIRECTION_ALIGNMENT_D1_TO_H1=0,H1_DIRECTION_ALIGNMENT_MN1_TO_H1_OBSERVE=1,
        H1_DIRECTION_ALIGNMENT_MN1_TO_H1_REQUIRED=2,H1_DIRECTION_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED=3;
    public const int H1_EMA200_CONFIRMATION_H1_ONLY=0,H1_EMA200_CONFIRMATION_H1_AND_H4_REQUIRED=1,
        H1_EMA200_CONFIRMATION_H1_AND_H4_AND_D1_REQUIRED=2;
}
public class MarketContext {
    public int timeFrame; public string symbolName;
    public MarketContext(int frame) { timeFrame=frame;symbolName="EURJPY"; }
}
public class ExpertAdvisorMTF_3in3 {
    public MarketContext Context;public object[] Args;
    public int correctionInitializations;
    public int higherAddedPointLimit=-1;
    public void setHigherAddedPointLimit(int limit) { higherAddedPointLimit=limit; }
    public void enableIndicatorDirectionCorrection() { correctionInitializations++; }
    public ExpertAdvisorMTF_3in3(MarketContext context,params object[] args) { Context=context;Args=args; }
    public string Signature() {
        return GetType().Name+"|"+Context.symbolName+"|"+Context.timeFrame+"|"+
            String.Join("|",Args.Select(value=>Convert.ToString(value,CultureInfo.InvariantCulture)));
    }
}
public class ExpertAdvisorMtf3In3H1 : ExpertAdvisorMTF_3in3 {
    public ExpertAdvisorMtf3In3H1(MarketContext context,params object[] args) : base(context,args) {}
}
public class ExpertAdvisorMtf3In3H1Indicator : ExpertAdvisorMtf3In3H1 {
    public ExpertAdvisorMtf3In3H1Indicator(MarketContext context,ExpertAdvisorMtf3In3Config config,bool draw) : base(context,config) {}
}
public class ExpertAdvisorMtf3In3M15 : ExpertAdvisorMTF_3in3 {
    public ExpertAdvisorMtf3In3M15(MarketContext context,params object[] args) : base(context,args) {}
}
public class ExpertAdvisorMtf3In3M15Indicator : ExpertAdvisorMtf3In3M15 {
    public ExpertAdvisorMtf3In3M15Indicator(MarketContext context,ExpertAdvisorMtf3In3Config config,bool draw) : base(context,config) {}
}
public class ExpertAdvisorMtf3In3M5 : ExpertAdvisorMTF_3in3 {
    public ExpertAdvisorMtf3In3M5(MarketContext context,params object[] args) : base(context,args) {}
}
public class ExpertAdvisorMtf3In3M5Indicator : ExpertAdvisorMtf3In3M5 {
    public ExpertAdvisorMtf3In3M5Indicator(MarketContext context,bool draw) : base(context,draw) {}
}
public class ExpertAdvisorMtf3In3M1 : ExpertAdvisorMTF_3in3 {
    public ExpertAdvisorMtf3In3M1(MarketContext context,params object[] args) : base(context,args) {}
}
public class ExpertAdvisorMtf3In3M1Indicator : ExpertAdvisorMtf3In3M1 {
    public ExpertAdvisorMtf3In3M1Indicator(MarketContext context,bool draw,bool correction) : base(context,draw,correction) {}
    public ExpertAdvisorMtf3In3M1Indicator(MarketContext context,bool draw,bool correction,bool requireM5) : base(context,draw,correction,requireM5) {}
}
'''


def production_fixture():
    return (API + class_fixture(CONFIG.read_text(encoding="utf-8-sig"), "ExpertAdvisorMtf3In3Config")
            + class_fixture(M5_POLICY.read_text(encoding="utf-8-sig"), "Mtf3In3M5Policy")
            + class_fixture(FACTORY.read_text(encoding="utf-8-sig"), "ExpertAdvisorMtf3In3Factory"))


def configuration_block(source):
    """Keep the actual List entry path, excluding lifecycle code."""
    start = source.index("this.expertAdvisor = ZigZagElliotStrategyFactory::createList(")
    end = source.index(";", start) + 1
    return syntax(source[start:end])


def caller_fixture():
    normal = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotStrategyFactory.mqh").read_text(encoding="utf-8-sig")
    all_source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/Mtf3In3AlertSymbolState.mqh").read_text(encoding="utf-8-sig")
    monitor = (ROOT / "Include/Mstng/Indicator/ZigZagElliotMonitor/Scan/ZigZagElliotMonitorSymbolState.mqh").read_text(encoding="utf-8-sig")
    source = class_fixture(normal.replace("ZigZagElliotConfig", "ExpertAdvisorMtf3In3Config"), "ZigZagElliotStrategyFactory")
    source += '''
public class NormalCaller : MqlApi {
    public ExpertAdvisorMTF_3in3 Run(MarketContext context,ExpertAdvisorMtf3In3Config input) {
        return ZigZagElliotStrategyFactory.create(context,input);
    }
}
'''
    source += '''
public class ListCaller : MqlApi {
    ExpertAdvisorMTF_3in3 expertAdvisor;
    public ExpertAdvisorMTF_3in3 Run(MarketContext context,ExpertAdvisorMtf3In3Config fromConfig) {
'''
    source += configuration_block(method(all_source, "initialize")) + "\nreturn this.expertAdvisor; } }\n"
    source += '''
public class MonitorCaller : MqlApi {
    MarketContext marketContext;
    ExpertAdvisorMTF_3in3 strategy;
    public ExpertAdvisorMTF_3in3 Run(MarketContext context,ExpertAdvisorMtf3In3Config fromEntryConfig) {
        this.marketContext=context;
'''
    frame = (ROOT / "Include/Mstng/Indicator/ZigZagElliotMonitor/ZigZagElliotMonitorFrame.mqh").read_text(encoding="utf-8-sig")
    init = method((ROOT / "Indicators/ZigZagElliotMonitor.mq5").read_text(encoding="utf-8-sig"), "OnInit")
    assert init.index("!MonitorFrame::supported(_Period)") < init.index("new ZigZagElliotMonitorController")
    assert "ZigZagElliotEntryPolicy::supportsMonitor(fromFrame)" in method(frame, "supported")
    policy = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh").read_text(encoding="utf-8-sig")
    allowed = syntax(method(policy, "supportsMonitor")).strip().removeprefix("return ").removesuffix(";")
    source += "if (!(" + allowed.replace("fromFrame", "context.timeFrame") + ")) return null;\n"
    prepare = method(monitor, "prepareAnalysisObjects")
    start = prepare.index("this.strategy = ZigZagElliotStrategyFactory::create(")
    source += syntax(prepare[start:prepare.index(";", start) + 1]) + "\nreturn this.strategy; } }\n"
    return source


SETUP = r'''
public class FactoryFixture : MqlApi {
    static int checks;
    static int[] Frames={PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1,PERIOD_H4,PERIOD_D1,PERIOD_W1,PERIOD_MN1,2};
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    static void CheckArgs(ExpertAdvisorMTF_3in3 actual,string kind,MarketContext context,params object[] args) {
        Check(actual.GetType().Name==kind,"selected "+kind+" for "+context.timeFrame);
        Check(Object.ReferenceEquals(actual.Context,context),"context is forwarded without reconstruction");
        Check(actual.Args.SequenceEqual(args),"constructor argument mapping: "+actual.Signature());
    }
    static ExpertAdvisorMtf3In3Config Config(int mask) {
        ExpertAdvisorMtf3In3Config config=new ExpertAdvisorMtf3In3Config();
        config.isDrawArrow=(mask&1)!=0;config.h1DirectionCorrectionEnabled=(mask&2)!=0;
        config.h1Mn1AndW1Ema200Required=(mask&4)!=0;config.h1H4WaveRestrictionEnabled=(mask&8)!=0;
        config.m5Mn1AndW1Ema200Required=(mask&16)!=0;config.m5D1ToM5EntryPolicyEnabled=(mask&32)!=0;
        config.m15CurrencyEma200DistanceEnabled=(mask&64)!=0;config.m15LongMediumCurrencyStrengthEnabled=(mask&128)!=0;
        config.m1M5AndM1WavePolicyEnabled=(mask&256)!=0;config.m1DirectionCorrectionEnabled=(mask&512)!=0;
        config.h1W1ConfirmationMode=mask%4;config.h1DirectionAlignmentMode=(mask+1)%4;
        config.h1Ema200ConfirmationMode=mask%3;
        config.m15H4MaxFibonacciExpansionPercent=91.25+mask;
        config.m15H1MaxFibonacciExpansionPercent=182.5+mask;
        config.m5CurrencyStrengthMinimumRankDifference=mask%8+1;
        return config;
    }
    static ExpertAdvisorMTF_3in3 Legacy(MarketContext context,ExpertAdvisorMtf3In3Config config) {
        return ExpertAdvisorMtf3In3Factory.create(context,
            config.isDrawArrow,config.h1W1ConfirmationMode,config.h1DirectionAlignmentMode,
            config.h1Ema200ConfirmationMode,config.h1DirectionCorrectionEnabled,
            config.m15H4MaxFibonacciExpansionPercent,config.m15H1MaxFibonacciExpansionPercent,
            config.h1Mn1AndW1Ema200Required,config.h1H4WaveRestrictionEnabled,
            config.m5Mn1AndW1Ema200Required,config.m5D1ToM5EntryPolicyEnabled,
            config.m5CurrencyStrengthMinimumRankDifference,config.m15CurrencyEma200DistanceEnabled,
            config.m15LongMediumCurrencyStrengthEnabled,config.m1M5AndM1WavePolicyEnabled,
            config.m1DirectionCorrectionEnabled);
    }
'''


class Mtf3In3FactoryConfigTests(unittest.TestCase):
    def execute(self, body, callers=False):
        source = production_fixture()
        if callers:
            # The fixture shares the config stub between indicator and EA factories.
            header = "public class ExpertAdvisorMtf3In3Config : MqlApi {"
            source = source.replace(header, header + "\n    public bool m15D1ToM15EntryPolicyEnabled,h1D1ToH1EntryPolicyEnabled,useIndicatorDirectionCorrection;public int higherAddedPointLimit=-1;")
            source += caller_fixture()
        source += SETUP + "public static string Run() {\n" + body
        source += '\nreturn "PASS "+checks+" factory assertions"; } }\n'
        self.assertRegex(run_csharp(source, "[FactoryFixture]::Run()\n"), r"PASS \d+ factory assertions")

    def test_defaults_and_partial_legacy_calls_remain_compatible(self):
        values = ",".join("config." + name for name in FIELDS)
        self.execute('''
        ExpertAdvisorMtf3In3Config config=new ExpertAdvisorMtf3In3Config();
        Check(new object[]{''' + values + '''}.SequenceEqual(new object[]{true,1,0,0,false,0.0,0.0,false,true,false,false,4,false,false,false,false}),"all sixteen defaults retain old API values");
        foreach(int frame in Frames) {
            MarketContext context=new MarketContext(frame);
            config=new ExpertAdvisorMtf3In3Config();
            Check(ExpertAdvisorMtf3In3Factory.create(context).Signature()==ExpertAdvisorMtf3In3Factory.create(context,config).Signature(),"one-argument default call");
            config.isDrawArrow=false;
            Check(ExpertAdvisorMtf3In3Factory.create(context,false).Signature()==ExpertAdvisorMtf3In3Factory.create(context,config).Signature(),"two-argument legacy call");
            config.h1W1ConfirmationMode=3;config.h1DirectionAlignmentMode=2;config.h1Ema200ConfirmationMode=2;
            Check(ExpertAdvisorMtf3In3Factory.create(context,false,3,2,2).Signature()==ExpertAdvisorMtf3In3Factory.create(context,config).Signature(),"five-argument EA call");
            config.h1DirectionCorrectionEnabled=true;config.m15H4MaxFibonacciExpansionPercent=161.8;config.m15H1MaxFibonacciExpansionPercent=261.8;
            Check(ExpertAdvisorMtf3In3Factory.create(context,false,3,2,2,true,161.8,261.8).Signature()==ExpertAdvisorMtf3In3Factory.create(context,config).Signature(),"eight-argument M15 EA call");
        }
        ''')

    def test_dispatch_and_constructor_arguments_match_each_timeframe_policy(self):
        self.execute(r'''
        foreach(int mask in new int[]{0,1,2,4,8,16,32,64,128,256,512,1023}) {
            ExpertAdvisorMtf3In3Config config=Config(mask);
            foreach(int frame in Frames) {
                MarketContext context=new MarketContext(frame);
                ExpertAdvisorMTF_3in3 actual=ExpertAdvisorMtf3In3Factory.create(context,config);
                if(frame==PERIOD_H1) CheckArgs(actual,"ExpertAdvisorMtf3In3H1",context,config.isDrawArrow,config.h1DirectionCorrectionEnabled,config.h1Mn1AndW1Ema200Required,config.h1H4WaveRestrictionEnabled);
                else if(frame==PERIOD_M15) CheckArgs(actual,"ExpertAdvisorMtf3In3M15",context,config.isDrawArrow,config.h1DirectionCorrectionEnabled,config.m15H4MaxFibonacciExpansionPercent,config.m15H1MaxFibonacciExpansionPercent,config.h1Mn1AndW1Ema200Required,config.h1H4WaveRestrictionEnabled,config.m15CurrencyEma200DistanceEnabled,config.m15LongMediumCurrencyStrengthEnabled);
                else if(frame==PERIOD_M5) CheckArgs(actual,"ExpertAdvisorMtf3In3M5",context,config.isDrawArrow,config.m5Mn1AndW1Ema200Required,config.m5D1ToM5EntryPolicyEnabled,config.m5CurrencyStrengthMinimumRankDifference);
                else if(frame==PERIOD_M1 && config.m1M5AndM1WavePolicyEnabled) CheckArgs(actual,"ExpertAdvisorMtf3In3M1",context,config.isDrawArrow,config.h1W1ConfirmationMode,config.h1DirectionAlignmentMode,config.h1Ema200ConfirmationMode,config.m1DirectionCorrectionEnabled);
                else CheckArgs(actual,"ExpertAdvisorMTF_3in3",context,config.isDrawArrow,config.h1W1ConfirmationMode,config.h1DirectionAlignmentMode,config.h1Ema200ConfirmationMode);
            }
        }
        ''')

    def test_legacy_wrapper_forwards_every_flag_combination(self):
        self.execute(r'''
        for(int mask=0;mask<1024;mask++) {
            ExpertAdvisorMtf3In3Config config=Config(mask);
            foreach(int frame in Frames) {
                MarketContext context=new MarketContext(frame);
                Check(Legacy(context,config).Signature()==ExpertAdvisorMtf3In3Factory.create(context,config).Signature(),"all settings survive legacy wrapper: "+mask+"/"+frame);
            }
        }
        ''')

    def test_m5_ea_uses_normal_strategy_without_arrows(self):
        source = (ROOT / "Include/MstngM5Ea/Strategy/M5EaStrategyDecision.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("EaStrategyDecisionPolicy policy(PERIOD_M5, this.useIndicator)", method(source, "evaluate"))
        routes = (ROOT / "Include/MstngEaCommon/Strategy/EaStrategyDecisionPolicy.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("EaIndicatorPolicy::create(fromContext)", routes)
        policy = (ROOT / "Include/MstngEaCommon/Strategy/EaIndicatorPolicy.mqh").read_text(encoding="utf-8-sig")
        call = re.search(r"ZigZagElliotStrategyFactory::createM5\(fromContext, false\)", policy)
        self.assertIsNotNone(call)
        self.execute(r'''
        foreach(int frame in Frames) {
            MarketContext context=new MarketContext(frame);
            var ea = ''' + syntax(call.group().replace("fromContext", "context")) + r''';
            if(frame==PERIOD_M5) {
                CheckArgs(ea,"ExpertAdvisorMtf3In3M5Indicator",context,false);
                var input=Config(32);
                var normal=ZigZagElliotStrategyFactory.create(context,input);
                CheckArgs(normal,"ExpertAdvisorMtf3In3M5Indicator",context,true);
                Check(ea.GetType()==normal.GetType(),"M5 EA and normal indicator share the same entry class");
            } else {
                Check(ea==null,"M5 EA rejects other frames");
            }
        }
        ''', callers=True)

    def test_indicators_share_fixed_entry_settings_without_changing_ea_defaults(self):
        directory = ROOT / "Include/Mstng/Indicator/ZigZagElliot"
        policy = (directory / "Alert/Policy/ZigZagElliotTimeFramePolicy.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("const ZigZagElliotAddedPointLimit indicatorHigherAddedPointLimit = ZZE_ADDED_POINT_ONE;", policy)
        self.assertIn("#define ZZE_DEFAULT_M1_CORRECTION true", policy.splitlines())
        self.assertIn("#define ZZE_DEFAULT_H1_WAVE_LIMIT false", policy.splitlines())
        entry = method(policy, "applyIndicator")
        self.assertIn("fromConfig.higherAddedPointLimit = indicatorHigherAddedPointLimit;", entry)
        self.assertIn("fromConfig.m1DirectionCorrectionEnabled = ZZE_DEFAULT_M1_CORRECTION;", entry)
        self.assertIn("fromConfig.h1DisplayWaveEntryLimitEnabled = ZZE_DEFAULT_H1_WAVE_LIMIT;", entry)
        for name in ("ZigZagElliot", "ZigZagElliotMonitor"):
            source = (ROOT / "Indicators" / (name + ".mq5")).read_text(encoding="utf-8-sig")
            inputs = re.findall(r'input\(name="[^"]+"\)\s*\w+\s+(\w+)', source)
            for key in ("higherAddedPointLimit", "h1DirectionCorrectionEnabled", "m1DirectionCorrectionEnabled",
                        "h1DisplayWaveEntryLimitEnabled"):
                self.assertNotIn(key, inputs)
        config = directory / "ZigZagElliotConfig.mqh"
        self.assertIn("this.higherAddedPointLimit = ZZE_ADDED_POINT_UNLIMITED;", config.read_text(encoding="utf-8-sig"))

    def test_indicator_correction_initialization_is_shared_and_does_not_leak_to_eas(self):
        self.execute(r'''
        var input=Config(512);
        input.higherAddedPointLimit=2;
        foreach(bool enabled in new[]{true,false}) {
            input.useIndicatorDirectionCorrection=enabled;
            int expected=enabled?1:0;
            foreach(int frame in new[]{PERIOD_M1,PERIOD_M5,PERIOD_M15,PERIOD_H1}) {
                var context=new MarketContext(frame);
                var normal=new NormalCaller().Run(context,input);
                Check(normal.higherAddedPointLimit==(enabled?2:-1),"normal added-point policy");
                Check(normal.correctionInitializations==expected,"normal correction policy");
                if(frame==PERIOD_M1 || frame==PERIOD_M5) {
                    var monitor=new MonitorCaller().Run(context,input);
                    Check(monitor.higherAddedPointLimit==normal.higherAddedPointLimit,"monitor added-point policy");
                    Check(monitor.correctionInitializations==expected,"monitor correction policy");
                }
                if(frame!=PERIOD_M1) {
                    var ea=frame==PERIOD_M5?ZigZagElliotStrategyFactory.createM5(context,false):
                        frame==PERIOD_M15?ZigZagElliotStrategyFactory.createM15(context,input,false):
                        ZigZagElliotStrategyFactory.createH1(context,input,false);
                    Check(ea.correctionInitializations==0 && ea.higherAddedPointLimit==-1,"EA stays independent");
                }
            }
        }
        ''', callers=True)

    def test_normal_monitor_and_list_configuration_preserve_caller_differences(self):
        self.execute(r'''
        NormalCaller normal=new NormalCaller();MonitorCaller monitor=new MonitorCaller();ListCaller list=new ListCaller();
        foreach(int mask in new int[]{0,1,2,4,8,16,32,64,128,256,512,1023}) {
            foreach(int frame in Frames) {
                MarketContext context=new MarketContext(frame);
                ExpertAdvisorMtf3In3Config input=Config(mask),expected=Config(mask);
                expected.isDrawArrow=true;expected.m1M5AndM1WavePolicyEnabled=frame==PERIOD_M1;
                input.m15D1ToM15EntryPolicyEnabled=frame==PERIOD_M15;
                input.h1D1ToH1EntryPolicyEnabled=frame==PERIOD_H1;
                if(frame==PERIOD_H1) {
                    CheckArgs(normal.Run(context,input),"ExpertAdvisorMtf3In3H1Indicator",context,input);
                    Check(ExpertAdvisorMtf3In3Factory.create(context,input).GetType()==typeof(ExpertAdvisorMtf3In3H1),"EA H1 remains legacy");
                    Check(list.Run(context,input).GetType()==typeof(ExpertAdvisorMtf3In3H1),"List H1 remains legacy");
                } else if(frame==PERIOD_M15) {
                    CheckArgs(normal.Run(context,input),"ExpertAdvisorMtf3In3M15Indicator",context,input);
                    Check(ExpertAdvisorMtf3In3Factory.create(context,input).GetType()==typeof(ExpertAdvisorMtf3In3M15),"EA M15 remains legacy");
                    Check(list.Run(context,input).GetType()==typeof(ExpertAdvisorMtf3In3M15),"List M15 remains legacy");
                } else if(frame==PERIOD_M5 && input.m5D1ToM5EntryPolicyEnabled) {
                    CheckArgs(normal.Run(context,input),"ExpertAdvisorMtf3In3M5Indicator",context,true);
                } else if(frame==PERIOD_M1) {
                    CheckArgs(normal.Run(context,input),"ExpertAdvisorMtf3In3M1Indicator",context,true,input.m1DirectionCorrectionEnabled,false);
                } else {
                    Check(normal.Run(context,input).Signature()==ExpertAdvisorMtf3In3Factory.create(context,expected).Signature(),"normal caller keeps factory outside dedicated M5 policy");
                }
                if(frame==PERIOD_M1) {
                    CheckArgs(monitor.Run(context,input),"ExpertAdvisorMtf3In3M1Indicator",context,false,input.m1DirectionCorrectionEnabled,false);
                    input.isDrawArrow=false;
                    var monitored=monitor.Run(context,input);
                    var displayed=normal.Run(context,input);
                    Check(monitored.GetType()==displayed.GetType(),"monitor and normal M1 share the current strategy class");
                } else if(frame==PERIOD_M5) {
                    input.m5D1ToM5EntryPolicyEnabled=true;
                    CheckArgs(monitor.Run(context,input),"ExpertAdvisorMtf3In3M5Indicator",context,false);
                    Check(monitor.Run(context,input).GetType()==normal.Run(context,input).GetType(),"shared M5 strategy");
                } else {
                    Check(monitor.Run(context,input)==null,"monitor rejects unsupported context: "+frame);
                }
            }
            MarketContext h1=new MarketContext(PERIOD_H1);
            CheckArgs(list.Run(h1,Config(mask)),"ExpertAdvisorMtf3In3H1",h1,false,false,false,true);
        }
        ''', callers=True)


if __name__ == "__main__":
    unittest.main(verbosity=2)
