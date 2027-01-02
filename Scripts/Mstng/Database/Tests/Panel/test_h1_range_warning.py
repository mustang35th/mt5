"""Exercise production H1 warning decisions, frozen storage and panel rendering."""
import ast
from contextlib import closing
import re
import sqlite3
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Panel.test_currency_strength_rank_display import panel_text_fixture
from Panel.test_jpy_pip_conversion import BASE, conversion_fixture
from Common.test_m5_observation_history_reader import method, extracted_methods, run_csharp
from Common import test_elliot_panel as panel_tests
from Common.test_elliot_panel import syntax, PANEL_SETUP, run_panel_csharp


def warning_syntax(source):
    for name, value in (("FIXED_JPY", 0), ("P50", 1), ("P75", 2), ("P90", 3)):
        source = source.replace("H1_RANGE_WARNING_" + name, str(value))
    return syntax(source)


def warning_fixture():
    source = (BASE / "Common/H1RangeWarning.mqh").read_text(encoding="utf-8-sig")
    fields = re.findall(r"^\s*(string|double|int|bool)\s+(\w+);", source, re.M)
    result = "public class H1RangeWarning {public JpyPipConversion conversion=new JpyPipConversion();\n"
    result += "".join(f"public {kind} {name};\n" for kind, name in fields)
    result += "const double EMPTY_VALUE=double.MaxValue;static bool MathIsValidNumber(double v){return !double.IsNaN(v)&&!double.IsInfinity(v);}\n"
    result += "static string DoubleToString(double v,int n){return v.ToString(\"F\"+n,CultureInfo.InvariantCulture);}\n"
    result += "static string IntegerToString(int v){return v.ToString(CultureInfo.InvariantCulture);}\n"
    result += "public H1RangeWarning(){clear();}\n"
    result += "public H1RangeWarning copy(){return (H1RangeWarning)MemberwiseClone();}\n"
    for name, kind in (("clear", "void"), ("evaluate", "void"), ("flag", "int"), ("text", "string"),
                       ("modeText", "string"), ("evaluateStatistics", "void")):
        body = warning_syntax(method(source.replace(") const", ")"), name))
        body = body.replace("this.pips, this.jpyPips)", "this.pips, ref this.jpyPips)")
        body = body.replace("this.conversion.clear();", "this.conversion=new JpyPipConversion();")
        result += f"public {kind} {name}() {{"+body+"}\n"
    return result+"}\n"


def notification_fixture(analyzer):
    body = warning_syntax(method(analyzer, "buildForNotification"))
    # MQL copies the result structure by value, while the C# fixture uses a class.
    body = body.replace("fromResult = fromEntry;", "fromResult = fromEntry.copy();")
    return ("public static void buildForNotification(ElliotAll fromAdopted,bool fromIsBuy,"
            "H1RangeWarning fromEntry,H1RangeWarning fromSettings,ref H1RangeWarning fromResult){" + body + "}")


def warning_adapter_fixture():
    source = (BASE / "Draw/Panel/Adapter/ElliotPanelH1RangeWarningAdapter.mqh").read_text(encoding="utf-8-sig")
    result = "public class ElliotPanelH1RangeWarningAdapter : MqlApi {\n"
    result += "const double EMPTY_VALUE=double.MaxValue;static double MathAbs(double value){return Math.Abs(value);}static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}\n"
    for name in ("apply", "applyRemaining"):
        result += "public static void " + name + "(H1RangeWarning fromWarning,bool fromSaved,bool fromOriginalComparison,ElliotPanelData fromData){"+warning_syntax(method(source, name))+"}\n"
    return result + "}\n"


class H1RangeWarningTests(unittest.TestCase):
    def test_live_builder_uses_p50_without_threshold_inputs(self):
        indicator = (BASE.parents[1] / "Indicators/ZigZagElliot.mq5").read_text(encoding="utf-8-sig")
        inputs = re.findall(r'input\s*\([^)]*\)\s*\w+\s+(\w+)', indicator)
        self.assertNotIn("h1RangeWarningEnabled", inputs)
        self.assertIn("const bool h1RangeWarningEnabled = true;", indicator)
        self.assertIn("fromConfig.h1RangeWarningEnabled = h1RangeWarningEnabled;",
                      method(indicator, "applyAlertSettings"))
        self.assertNotIn("h1RangeWarningMode", inputs)
        self.assertNotIn("h1RangeWarningJpyPips", inputs)
        self.assertIn("const double h1RangeWarningJpyPips = 100.0;", indicator)
        init = method(indicator, "OnInit")
        self.assertEqual(indicator.count("resolveH1RangeWarningMode(_Period)"), 1)
        order = [init.index(token) for token in (
            "rangeMode = resolveH1RangeWarningMode(_Period);", "validateInputs(_Period, rangeMode,",
            "config.h1RangeWarningMode = rangeMode;", "gController.initialize(")]
        self.assertEqual(order, sorted(order))
        policy = (BASE / "Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh").read_text(encoding="utf-8-sig")
        load = method(policy, "load")
        constants = re.findall(r"^const (?:bool|H1RangeWarningMode) ZZE_.*?;", policy, re.M)
        policy_code = warning_syntax("\n".join(constants).replace("H1RangeWarningMode", "int"))
        for frame in ("M1", "M5", "M15", "H1"):
            policy_code += "\nvoid load" + frame + "(){" + method(policy, "load" + frame) + "}\n"
        self.assertIn("ZigZagElliotEntryPolicy::resolveRangeMode(fromTimeFrame)", method(indicator, "resolveH1RangeWarningMode"))
        resolve = warning_syntax(method(policy, "resolveRangeMode")).replace(
            "ZigZagElliotEntryPolicy policy;", "var policy = new ZigZagElliotEntryPolicy();")
        builder = (BASE / "Indicator/ZigZagElliot/Panel/ZigZagElliotLivePanelBuilder.mqh").read_text(encoding="utf-8-sig")
        body = syntax(method(builder, "build"))
        warning = syntax(method(builder, "applyRangeWarning")).replace("H1RangeWarning warning;", "H1RangeWarning warning=new H1RangeWarning();")
        source = r'''
using System;
public class Elliot {public bool isBuy=true;}
public class ElliotAll {public Elliot elliotCurrent=new Elliot();}
public class CurrencyStrengthExecutionInfo {}
public class ZigZagElliotConfig {public int currencyStrengthVoteWeightMode,h1RangeWarningMode;public bool currencyStrengthEnabled,h1RangeWarningEnabled=true;public double h1RangeWarningJpyPips=100;}
public class JpyPipConversion {}
public class H1RangeWarning {public int mode;}
public class ElliotPanelData {public int receivedMode=-1;}
public class ElliotPanelLiveAdapter {public static bool ready=true;public static bool build(ElliotAll analysis,CurrencyStrengthExecutionInfo strength,bool enabled,string label,ElliotPanelData data){data.receivedMode=-1;return ready;}}
public class ElliotPanelJpyAdapter {public static void apply(JpyPipConversion conversion,ElliotPanelData data,bool saved){}}
public class H1RangeWarningAnalyzer {public static void build(ElliotAll analysis,bool enabled,double threshold,bool buy,JpyPipConversion conversion,H1RangeWarning result,int mode=0){result.mode=mode;}}
public class ElliotPanelH1RangeWarningAdapter {public static void apply(H1RangeWarning warning,bool saved,bool original,ElliotPanelData data){data.receivedMode=warning.mode;}}
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 class ZigZagElliotEntryPolicy {
  public int rangeMode;
  bool requireH4Ema200,limitH1Range;
''' + policy_code + r'''
  public bool load(int fromTimeFrame){
''' + load + r'''}
 }
 static int resolveH1RangeWarningMode(int fromTimeFrame){
''' + resolve + r'''}
''' + panel_text_fixture() + r'''
 static void applyAddedPoints(ElliotAll analysis,ZigZagElliotConfig config,ElliotPanelData data){}
 static void applyRangeWarning(ElliotAll fromAnalysis,ZigZagElliotConfig fromConfig,int fromTimeFrame,JpyPipConversion fromConversion,ElliotPanelData fromData){
''' + warning + r'''}
 static bool build(ElliotAll fromAnalysis,CurrencyStrengthExecutionInfo fromStrength,ZigZagElliotConfig fromConfig,int fromTimeFrame,JpyPipConversion fromConversion,ElliotPanelData fromData){
''' + body + r'''}
 public static string Run(){
  var data=new ElliotPanelData();var config=new ZigZagElliotConfig();
  foreach(int frame in new[]{PERIOD_M1,PERIOD_M5,PERIOD_M15,PERIOD_H1,30,16388,16408}){
   config.h1RangeWarningMode=resolveH1RangeWarningMode(frame);
   if(config.h1RangeWarningMode!=1)throw new Exception("expected P50 for frame "+frame);
   if(frame<=PERIOD_H1 && (!build(new ElliotAll(),new CurrencyStrengthExecutionInfo(),config,frame,new JpyPipConversion(),data)
      || data.receivedMode!=1))throw new Exception("P50 lost in panel for frame "+frame);
  }
  if(!build(new ElliotAll(),new CurrencyStrengthExecutionInfo(),config,16388,new JpyPipConversion(),data) || data.receivedMode!=-1)throw new Exception("H4 scope changed");
  ElliotPanelLiveAdapter.ready=false;
  if(build(new ElliotAll(),new CurrencyStrengthExecutionInfo(),config,1,new JpyPipConversion(),data) || data.receivedMode!=-1)throw new Exception("failed live analysis used");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "[Fixture]::Run()"))

    def test_panel_remaining_threshold_units_boundaries_and_saved_values(self):
        source = (panel_tests.ElliotPanelViewTests().panel_source()+conversion_fixture()+warning_fixture()
                  +warning_adapter_fixture()+PANEL_SETUP+r'''
 public static string Run(){
  Width=1400;Height=1200;var panel=new DrawElliotPanel(0,"Panel-");ActivePanel=panel;
  var data=Data("USDJPY",false);
  var warning=new H1RangeWarning{enabled=true,mode=2,parentWaveIndex=3,sampleCount=50,statisticsPeriod="保存期間",
    p50=100,p75=150,p90=200,threshold=150,entryDirection=1,waveDirection=1,hasPips=true,pips=120};
  warning.evaluate();ElliotPanelH1RangeWarningAdapter.apply(warning,false,false,data);panel.updateLive(data);
  Check(Text("Panel-StatisticsRemaining0")=="現在 H1親3","current full parent identified");
  Check(Text("Panel-StatisticsRemaining1")=="値幅 120.0p" && Text("Panel-StatisticsRemaining2")=="閾値 P75 150.0p","same native unit");
  Check(Text("Panel-StatisticsRemaining3")=="あと30.0p" && Number("Panel-StatisticsRemaining3",OBJPROP_COLOR)!=clrYellow,"remaining distance");
  Check(Number("Panel-StatisticsParentTitle",OBJPROP_YDISTANCE)>=Number("Panel-StatisticsRemaining3",OBJPROP_YDISTANCE)+24,"summary does not overlap table titles");
  Check(Objects["Panel-StatisticsRemaining3"].texts[OBJPROP_TOOLTIP].Contains("今後伸びる値幅の予測ではなく"),"meaning explained");
  warning.pips=150;warning.evaluate();data=Data("USDJPY",true);data.savedAlertId=123;ElliotPanelH1RangeWarningAdapter.apply(warning,true,false,data);panel.showSaved(data);
  Check(Text("Panel-StatisticsRemaining3")=="到達 0.0p" && Number("Panel-StatisticsRemaining3",OBJPROP_COLOR)==clrYellow,"threshold equality");
  Check(Text("Panel-StatisticsRemaining2")=="閾値 P75 150.0p","saved threshold not replaced with embedded current catalog");
  warning.pips=170;warning.entryDirection=-1;warning.evaluate();data=Data("USDJPY",true);data.savedAlertId=123;
  ElliotPanelH1RangeWarningAdapter.apply(warning,true,true,data);panel.showSaved(data);
  Check(warning.status=="CLEAR" && Text("Panel-StatisticsRemaining3")=="超過20.0p","distance independent of same-direction caution");
  Check(Objects["Panel-StatisticsRemaining3"].texts[OBJPROP_TOOLTIP].Contains("補正前") && Text("Panel-StatisticsRemaining0")=="保存 H1親3","adopted values explicitly distinguished from original comparison");
  foreach(int mode in new[]{1,3}){
   warning.mode=mode;warning.threshold=mode==1?100:200;warning.evaluate();data=Data("USDJPY",false);
   ElliotPanelH1RangeWarningAdapter.apply(warning,false,false,data);panel.updateLive(data);panel.showLive();
   Check(data.h1RangeRemainingText==(mode==1?"超過70.0p":"あと30.0p"),"selected percentile controls distance");
  }
  warning.mode=2;warning.threshold=150;warning.pips=149.999;warning.evaluate();
  ElliotPanelH1RangeWarningAdapter.apply(warning,false,false,data);Check(data.h1RangeRemainingText=="あと0.1p未満","small positive not displayed as reached");
  warning.pips=150.001;warning.evaluate();ElliotPanelH1RangeWarningAdapter.apply(warning,false,false,data);
  Check(data.h1RangeRemainingText=="超過0.1p未満","small excess not displayed as zero remaining");
  warning=new H1RangeWarning{enabled=true,threshold=100,entryDirection=1,waveDirection=1,hasPips=true,pips=130};
  warning.conversion=new JpyPipConversion{status="IDENTITY",rate=1,pipSize=0.01,capturedTime=1000,symbolName="JPY"};warning.evaluate();
  data=Data("USDJPY",false);ElliotPanelH1RangeWarningAdapter.apply(warning,false,false,data);panel.updateLive(data);panel.showLive();
  Check(Text("Panel-StatisticsRemaining0")=="現在 H1区間" && Text("Panel-StatisticsRemaining3")=="超過30.0 JPYp","fixed mode compares converted segment, not parent native range");
  warning.jpyPips=75;warning.status="CLEAR";ElliotPanelH1RangeWarningAdapter.apply(warning,true,false,data);
  Check(data.h1RangeValueText=="75.0 JPYp" && data.h1RangeRemainingText=="あと25.0 JPYp","frozen conversion used instead of native 130 pips or recalculation");
  warning.hasJpyPips=false;ElliotPanelH1RangeWarningAdapter.apply(warning,false,false,data);
  Check(data.h1RangeRemainingText=="—","missing conversion cannot fall back to native pips");
  data=Data("USDJPY",true);data.savedAlertId=123;
  foreach(string status in new[]{"OFF","UNKNOWN","UNRECORDED","NOT_APPLICABLE"}){
   warning.status=status;ElliotPanelH1RangeWarningAdapter.apply(warning,true,false,data);panel.showSaved(data);
   Check(Text("Panel-StatisticsRemaining3")=="—" && data.h1RangeValueText=="—" && data.h1RangeThresholdText=="—","invalid status clears old numbers");
  }
  data=Data("EURUSD",true);panel.showSaved(data);
  Check(Text("Panel-StatisticsRemaining1")=="値幅 —" && Text("Panel-StatisticsRemaining2")=="参考P50 —"
    && Text("Panel-StatisticsRemaining3")=="P50差 —","observation without parent never borrows live or alert values");
  panel.showLive();Check(Text("Panel-StatisticsRemaining3")=="超過30.0 JPYp","live cached comparison restored");
  panel.onObjectClick("Panel-StatisticsToggle");Check(!Objects.ContainsKey("Panel-StatisticsRemaining3"),"collapse removes summary");
  panel.onObjectClick("Panel-StatisticsToggle");Check(Objects.ContainsKey("Panel-StatisticsRemaining3"),"expand restores summary");
  panel.clear();Check(!Objects.Keys.Any(x=>x.StartsWith("Panel-StatisticsRemaining")),"cleanup removes summary");
  return "PASS";
 }
}
''')
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def entry_filter_fixture(self):
        policy = (BASE / "Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh").read_text(encoding="utf-8-sig")
        def adapter(frame):
            self.assertRegex(policy, rf"const bool ZZE_{frame}_H1_RANGE_FILTER_ENABLED\s*=\s*true;")
            self.assertRegex(policy, rf"const H1RangeWarningMode ZZE_{frame}_H1_RANGE_FILTER_MODE\s*=\s*H1_RANGE_WARNING_P50;")
            strategy = (BASE / f"ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3{frame}Indicator.mqh").read_text(encoding="utf-8-sig")
            body = warning_syntax(method(strategy, "isTimeFrameEntryConditionMatched"))
            self.assertIn(f"isFrameRangeAllowed(PERIOD_{frame},", body)
            gate = method(shared, "isFrameRangeAllowed")
            self.assertIn("if (!policy.load(fromTimeFrame))", gate)
            args = body.split(f"PERIOD_{frame},", 1)[1].split(");", 1)[0].split(",")
            body = gate[gate.index("return isH1RangeAllowed("):]
            params = ("fromAdopted", "fromIsBuy", "fromContext", "fromRange", "fromLogger", "fromRejectReason")
            for param, arg in zip(params, args, strict=True):
                body = body.replace(param, arg.strip())
            for field, value in re.findall(r"this\.(\w+)\s*=\s*(\w+);", method(policy, "load" + frame)):
                body = body.replace("policy." + field, value)
            return body.replace("Mtf3In3IndicatorEntryFilter.", "").replace("this.logger, fromRejectReason", "this.logger, ref fromRejectReason")

        shared = (BASE / "ExpertAdvisor/Entry/Mtf3In3IndicatorEntryFilter.mqh").read_text(encoding="utf-8-sig")
        decision = warning_syntax(method(shared, "isH1RangeAllowed"))
        decision = decision.replace("H1RangeWarningAnalyzer.", "Analyzer.")
        self.assertNotIn("H4_EMA200", decision)
        decision = decision.replace("JpyPipConversion conversion;", "JpyPipConversion conversion=new JpyPipConversion();")
        return """
 class Filter {
  public H1RangeWarning entryH1Range=new H1RangeWarning();
  public bool ZZE_M1_H1_RANGE_FILTER_ENABLED=true,isBuy=true;
  public bool ZZE_M5_H1_RANGE_FILTER_ENABLED=true,ZZE_M15_H1_RANGE_FILTER_ENABLED=true;
  public bool ZZE_H1_H1_RANGE_FILTER_ENABLED=true;
  public int ZZE_H1_H1_RANGE_FILTER_MODE=1,ZZE_M1_H1_RANGE_FILTER_MODE=1,ZZE_M5_H1_RANGE_FILTER_MODE=1,ZZE_M15_H1_RANGE_FILTER_MODE=1;
  public ElliotAll elliotAll;
  MarketContext marketContext {get{return elliotAll.marketContext;}}
  const string __FUNCTION__="isTimeFrameEntryConditionMatched";
  public int unknown;
  Filter logger {get{return this;}}
  void info(string name,string text){if(text.Contains("status=UNKNOWN"))unknown++;}
  static string StringFormat(string format,params object[] values){return format;}
  static bool isH1RangeAllowed(ElliotAll fromAdopted,bool fromIsBuy,bool fromEnabled,int fromMode,
    MarketContext fromContext,H1RangeWarning fromRange,Filter fromLogger,ref string fromRejectReason){""" + decision + """
  }
  public bool allow(ref string fromRejectReason){""" + adapter("M1") + """
  }
  public bool allowM5(ref string fromRejectReason){""" + adapter("M5") + """}
  public bool allowM15(ref string fromRejectReason){""" + adapter("M15") + """}
  public bool allowH1(ref string fromRejectReason){""" + adapter("H1") + "}}\n"

    def test_statistics_use_whole_parent_native_pips_and_matching_wave(self):
        analyzer = (BASE / "Elliot/Decision/H1RangeWarningAnalyzer.mqh").read_text(encoding="utf-8-sig")
        methods = notification_fixture(analyzer) + "static int reads;"
        for name, signature in (
            ("build", "public static void build(ElliotAll fromAnalysis,bool fromEnabled,double fromThreshold,bool fromIsBuy,JpyPipConversion fromConversion,H1RangeWarning fromResult,int fromMode=0)"),
            ("fillStatistics", "static void fillStatistics(Wave fromWave,string fromSymbol,H1RangeWarning fromResult)"),
        ):
            body = warning_syntax(method(analyzer, name))
            if name == "fillStatistics":
                body = "reads++;" + body
            body = re.sub(r"\b(ElliotAll|Elliot|Wave|ZigZagPoint)\s*\*", r"\1 ", body)
            for kind, variable in (("ElliotParentWaveData", "parent"), ("ElliotWaveStatistics", "statistics")):
                body = body.replace(f"{kind} {variable};", f"{kind} {variable}=new {kind}();")
            methods += signature + "{" + body + "}\n"
        live = panel_tests.live_fixture().replace("public class ElliotAll {", """public class ElliotAll {
 public bool isAnalysisSucceeded=true;public Elliot elliotCurrent=new Elliot(),h1=new Elliot();
 public Elliot getElliot(int frame){return h1;}
""")
        source = ("using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
                  + panel_tests.API + panel_tests.table_fixture() + panel_tests.panel_data_fixture() + live
                  + panel_tests.statistics_fixture() + conversion_fixture() + warning_fixture()
                  + "public class Analyzer:MqlApi {const double EMPTY_VALUE=double.MaxValue;static double MathAbs(double value){return Math.Abs(value);}static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}static double StringToDouble(string text){double value;return double.TryParse(text,NumberStyles.Float,CultureInfo.InvariantCulture,out value)?value:0;}\n"
                  + methods + self.entry_filter_fixture() + r'''
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static Wave Make(int[] indices,double[] prices){
  var wave=new Wave();wave.zigZagPointList.values=new ZigZagPoint[indices.Length];
  for(int i=0;i<indices.Length;i++)wave.zigZagPointList.values[i]=new ZigZagPoint{elliotIndex=indices[i],rate=prices[i],barTime=1000+i*3600,pipsDiff=7.7};
  wave.point=wave.zigZagPointList.values[indices.Length-1];return wave;
 }
 public static string Run(){
  var analysis=new ElliotAll();analysis.marketContext.symbolName="USDJPY";
  analysis.h1.marketContext.symbolName="USDJPY";analysis.h1.marketContext.timeFrame=PERIOD_H1;
  analysis.h1.wave=Make(new int[]{0,1,1,1},new double[]{100,101,100.5,102.5});
  var warning=new H1RangeWarning();var rate=new JpyPipConversion();
  var filter=new Filter{elliotAll=analysis};string reason="old";
  Check(!filter.allow(ref reason) && reason=="H1_RANGE_REJECTED","M1 rejects adopted parent, independent of display settings");
  Check(!filter.allowH1(ref reason) && reason=="H1_RANGE_REJECTED" && filter.entryH1Range.mode==1
      && filter.entryH1Range.pips==250 && filter.entryH1Range.threshold==165.2,"H1 uses full parent, not last leg");
  var settings=new H1RangeWarning{enabled=true,mode=1};settings.conversion.rate=133;
  int previous=reads;
  buildForNotification(analysis,true,filter.entryH1Range,settings,ref warning);
  Check(reads==previous && warning.status=="WARN" && warning.threshold==165.2 && warning.pips==250 && warning.text().Contains("閾値 P50"),"same P50 reuses adopted parent");
  Check(warning.conversion.rate==133 && filter.entryH1Range.conversion.rate!=133,"notification keeps its own quote");
  settings.mode=3;
  buildForNotification(analysis,true,filter.entryH1Range,settings,ref warning);
  Check(reads==previous+1 && warning.status=="CLEAR" && filter.entryH1Range.status=="WARN","P90 stays independent");
  settings.mode=1;
  buildForNotification(analysis,false,filter.entryH1Range,settings,ref warning);
  Check(reads==previous+2 && warning.status=="CLEAR","opposite direction recomputes");
  settings.enabled=false;
  buildForNotification(analysis,true,filter.entryH1Range,settings,ref warning);
  Check(warning.status=="OFF","disabled warning does not inherit entry rejection");
  filter.ZZE_M1_H1_RANGE_FILTER_ENABLED=false;
  Check(filter.allow(ref reason) && reason=="" && !filter.entryH1Range.enabled,"disabled filter clears previous rejection");
  settings.enabled=true;previous=reads;
  buildForNotification(analysis,true,filter.entryH1Range,settings,ref warning);
  Check(reads==previous+1 && warning.status=="WARN","disabled filter does not disable warning");
  Check(!filter.allowH1(ref reason) && reason=="H1_RANGE_REJECTED","H1 independent of M1 switch");
  filter.ZZE_H1_H1_RANGE_FILTER_ENABLED=false;
  Check(filter.allowH1(ref reason) && reason=="" && !filter.entryH1Range.enabled,"H1 off clears previous rejection");
  filter.ZZE_H1_H1_RANGE_FILTER_ENABLED=true;
  Check(!filter.allowM5(ref reason) && reason=="H1_RANGE_REJECTED","M5 independent of M1 switch");
  filter.ZZE_M5_H1_RANGE_FILTER_ENABLED=false;
  Check(filter.allowM5(ref reason) && reason=="","M5 disabled");
  filter.ZZE_M5_H1_RANGE_FILTER_ENABLED=true;
  filter.ZZE_M5_H1_RANGE_FILTER_MODE=3;Check(filter.allowM5(ref reason),"M5 P90");
  filter.ZZE_M5_H1_RANGE_FILTER_MODE=1;
  filter.ZZE_M1_H1_RANGE_FILTER_ENABLED=true;
  filter.ZZE_M1_H1_RANGE_FILTER_MODE=3;Check(filter.allow(ref reason),"P90 allows 250 pips");
  filter.ZZE_M1_H1_RANGE_FILTER_MODE=1;filter.isBuy=false;
  Check(filter.allow(ref reason) && filter.allowM5(ref reason) && filter.allowM15(ref reason) && filter.allowH1(ref reason),"opposite direction remains eligible");
  filter.isBuy=true;
  build(analysis,true,100,true,rate,warning,2);
  Check(warning.status=="WARN" && warning.pips==250 && warning.threshold==238.2 && warning.sampleCount==194,"parent 1 uses entire 250-pip range, not 7.7-pip last point");
  Check(!warning.hasJpyPips && warning.modeText()=="P75" && warning.text().Contains("JPY換算なし"),"native pips work without conversion");
  build(analysis,true,100,true,rate,warning,3);Check(warning.status=="CLEAR" && warning.threshold==368.1,"P90 selected");
  build(analysis,true,100,true,rate,warning,1);Check(warning.status=="WARN" && warning.threshold==165.2,"P50 selected");
  warning.pips=165.2;warning.evaluate();Check(warning.status=="WARN","inclusive percentile boundary");
  warning.pips=165.199;warning.evaluate();Check(warning.status=="CLEAR","comparison does not round live value");
  build(analysis,true,100,false,rate,warning,2);Check(warning.status=="CLEAR","opposite direction");
  foreach(var point in analysis.h1.wave.zigZagPointList.values)point.rate=300-point.rate;
  filter.isBuy=false;Check(!filter.allow(ref reason) && !filter.allowM5(ref reason) && !filter.allowM15(ref reason) && !filter.allowH1(ref reason),"sell parent rejected");filter.isBuy=true;
  build(analysis,true,100,false,rate,warning,2);Check(warning.status=="WARN" && warning.waveDirection==-1,"sell parent direction");
  analysis.h1.wave=Make(new int[]{0,1,2,3,3,3},new double[]{100,101,100.5,102,101.5,103.5});
  build(analysis,true,100,true,rate,warning,2);Check(warning.parentWaveIndex==3 && warning.pips==300 && warning.threshold==284.7 && warning.status=="WARN","parent 3 matching statistics");
  analysis.h1.wave=Make(new int[]{0,1,2,3,4,5},new double[]{100,101,100.5,103,102,105});
  build(analysis,true,100,true,rate,warning,2);Check(warning.parentWaveIndex==5 && warning.threshold==251.0 && warning.status=="WARN","parent 5 matching statistics");
  analysis.h1.wave.point.rate=104.00;
  Check(!filter.allow(ref reason) && !filter.allowM5(ref reason) && !filter.allowM15(ref reason) && !filter.allowH1(ref reason) && reason=="H1_RANGE_REJECTED","200 pips between P50 and P75 rejected");
  analysis.h1.wave.point.rate=103.427;
  Check(!filter.allow(ref reason) && !filter.allowM5(ref reason) && !filter.allowM15(ref reason) && !filter.allowH1(ref reason),"142.7 pips above P50 rejected");
  analysis.h1.wave.point.rate=103.426;
  Check(!filter.allowH1(ref reason) && reason=="H1_RANGE_REJECTED" && filter.entryH1Range.parentWaveIndex==5
      && filter.entryH1Range.threshold==142.6 && filter.entryH1Range.pips==142.6,"H1 fifth wave at P50 rejected");
  analysis.h1.wave.point.rate=103.425;
  Check(filter.allow(ref reason) && reason=="" && filter.allowM5(ref reason) && filter.allowM15(ref reason) && filter.allowH1(ref reason),"142.5 pips below P50 allowed");
  analysis.h1.wave=Make(new int[]{1,2},new double[]{103,100});
  Check(filter.allow(ref reason) && filter.unknown==0 && filter.allowM5(ref reason) && filter.allowM15(ref reason) && filter.allowH1(ref reason),"out of scope does not log a data failure");
  build(analysis,true,100,false,rate,warning,2);Check(warning.status=="NOT_APPLICABLE" && warning.flag()==-1,"corrective parent excluded");
  analysis.h1.wave=Make(new int[]{1,3},new double[]{100,103});
  build(analysis,true,100,true,rate,warning,2);Check(warning.status=="UNKNOWN" && !warning.hasPips,"missing boundary not replaced with last leg");
  analysis.h1.wave=Make(new int[]{0,1},new double[]{1.10,1.12});
  analysis.h1.wave.marketContext.digits=5;analysis.h1.wave.marketContext.pointSize=0.00001;
  analysis.marketContext.symbolName="EURUSD";analysis.h1.marketContext.symbolName="EURUSD";
  build(analysis,true,100,true,rate,warning,2);Check(warning.pips==200 && warning.p50==97.7 && warning.status=="WARN","non-JPY native pips and symbol data");
  analysis.marketContext.symbolName="XAUUSD";analysis.h1.marketContext.symbolName="XAUUSD";
  build(analysis,true,100,true,rate,warning,2);Check(warning.status=="UNKNOWN" && warning.sampleCount==0 && warning.threshold==0,"unsupported symbol never falls back to previous values or fixed threshold");
  Check(filter.allow(ref reason) && filter.unknown==1 && reason=="","unknown statistics allow and log");
  Check(filter.allowM5(ref reason) && filter.unknown==2 && reason=="","M5 unknown statistics allow and log");
  Check(filter.allowM15(ref reason) && filter.unknown==3 && reason=="","M15 unknown statistics allow and log");
  Check(filter.allowH1(ref reason) && filter.unknown==4 && reason=="","H1 unknown statistics allow and log");
  build(analysis,false,100,true,rate,warning,2);Check(warning.status=="OFF","disabled statistics");
  build(null,true,100,true,rate,warning,2);Check(warning.status=="UNKNOWN" && warning.parentWaveIndex==-1,"missing analysis clears old data");
  return "PASS";
 }
}
''')
        self.assertIn("PASS", run_csharp(source, "[Analyzer]::Run()"))

    def test_directions_threshold_missing_data_and_adopted_wave(self):
        analyzer = (BASE / "Elliot/Decision/H1RangeWarningAnalyzer.mqh").read_text(encoding="utf-8-sig")
        body = warning_syntax(method(analyzer, "build"))
        body = re.sub(r"\b(ElliotAll|Elliot|Wave|ZigZagPoint)\s*\*", r"\1 ", body)
        mail = (BASE / "Mail/Mail.mqh").read_text(encoding="utf-8-sig")
        mail_start = mail.index("        if (fromSource.h1RangeWarning.enabled)")
        mail_block = syntax(mail[mail_start:mail.index("        // GMO", mail_start)])
        mail_block = mail_block.replace("H1RangeWarning warning;", "H1RangeWarning warning=new H1RangeWarning();")
        mail_block = mail_block.replace("H1RangeWarningAnalyzer", "Analyzer")
        strategy = (BASE / "ExpertAdvisor/ExpertAdvisorMTF_3in3.mqh").read_text(encoding="utf-8-sig")
        prepare = syntax(method(strategy, "prepareAlertNotification"))
        prepare = re.sub(r"\bElliotAll\s*\*", "ElliotAll ", prepare)
        prepare = prepare.replace("H1RangeWarning warning;", "H1RangeWarning warning=new H1RangeWarning();")
        prepare = prepare.replace("H1RangeWarningAnalyzer", "Analyzer")
        prepare = prepare.replace("sourceAnalysis.h1RangeWarning, warning)", "sourceAnalysis.h1RangeWarning, ref warning)")
        source = "using System;using System.Globalization;\n"+conversion_fixture()+warning_fixture()+r'''
public class Context {public int timeFrame=16385;public string symbolName="USDJPY";}
public class ElliotWaveStatisticsData {public static string getPeriodText(){throw new Exception("legacy must not request statistics");}}
public class ZigZagPoint {public double pipsDiff=100;}
public class Points {public int count=2;public int Total(){return count;}}
public class Wave {public bool isUptrend=true;public Points zigZagPointList=new Points();public ZigZagPoint point=new ZigZagPoint();public ZigZagPoint getLatestPoint(){return point;}}
public class Elliot {public bool isBuy=true;public Context marketContext=new Context();public Wave wave=new Wave();public Wave getLatestWave(){return wave;}}
public class ElliotAll {public H1RangeWarning h1RangeWarning=new H1RangeWarning();public bool isAnalysisSucceeded=true;public Context marketContext=new Context();public Elliot elliotCurrent=new Elliot(),h1=new Elliot();public Elliot getElliot(int frame){return h1;}}
public class Analyzer {
 const int PERIOD_H1=16385;const double EMPTY_VALUE=double.MaxValue;
 static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}
 static double MathAbs(double value){return Math.Abs(value);}
 static void fillStatistics(Wave wave,string symbol,H1RangeWarning result){throw new Exception("legacy must not use statistics");}
 public static void build(ElliotAll fromAnalysis,bool fromEnabled,double fromThreshold,bool fromIsBuy,JpyPipConversion fromConversion,H1RangeWarning fromResult,int fromMode=0){
'''+body+'}'+notification_fixture(analyzer)+r'''
 public static string decorate(ElliotAll fromSource,ElliotAll selectedAnalysis,string body){
'''+mail_block+r'''return body;}
}
public class Strategy {
 public H1RangeWarning entryH1Range=new H1RangeWarning();
 public bool h1RangeWarningPreparationEnabled,isBuy;
 public ElliotAll source,elliotAll;
 public ElliotAll getSourceElliotAll(){return source;}
 public void prepareAlertNotification(){
'''+prepare+r'''}
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var rate=new JpyPipConversion{status="IDENTITY",rate=1,pipSize=0.01,capturedTime=1000,symbolName="JPY"};
  var analysis=new ElliotAll();var warning=new H1RangeWarning();
  Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="WARN"&&warning.flag()==1&&warning.jpyPips==100,"threshold included");
  Check(warning.text().Contains("H1値幅大")&&warning.text().Contains("▲"),"warning text");
  analysis.h1.wave.point.pipsDiff=99.99;Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="CLEAR","unrounded boundary");
  analysis.h1.wave.point.pipsDiff=-150;analysis.h1.wave.isUptrend=false;
  Analyzer.build(analysis,true,100,false,rate,warning);Check(warning.status=="WARN"&&warning.pips==150&&warning.text().Contains("▼"),"sell absolute pips");
  Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="CLEAR","opposite wave");
  analysis.h1.wave.isUptrend=true;Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="WARN","adopted direction changes result");
  rate.status="UNAVAILABLE";Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="UNKNOWN"&&warning.flag()==-1&&!warning.hasJpyPips,"missing quote not clear");
  rate.status="DIRECT_BID";rate.symbolName="USDJPY";rate.rate=150;rate.pipSize=0.0001;rate.rateTime=990;
  Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.jpyPips==225,"cross-pair conversion");
  Analyzer.build(analysis,false,100,true,rate,warning);Check(warning.status=="OFF"&&warning.flag()==0&&!warning.hasJpyPips,"disabled clears prior warning");
  analysis.h1.wave.zigZagPointList.count=1;Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="UNKNOWN","missing interval");
  analysis.h1.wave.zigZagPointList.count=2;analysis.h1.marketContext.symbolName="OTHER";
  Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="UNKNOWN","foreign symbol");analysis.h1.marketContext.symbolName="USDJPY";
  analysis.h1.marketContext.timeFrame=5;Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="UNKNOWN","foreign frame");analysis.h1.marketContext.timeFrame=16385;
  analysis.h1.wave.point.pipsDiff=double.MaxValue;Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="UNKNOWN","EMPTY_VALUE");
  analysis.h1.wave.point.pipsDiff=150;Analyzer.build(analysis,true,0,true,rate,warning);Check(warning.status=="UNKNOWN","invalid threshold");
  analysis.elliotCurrent=null;Analyzer.build(analysis,true,100,true,rate,warning);Check(warning.status=="UNKNOWN","missing current direction");
  warning.clear();Check(warning.flag()==-1&&warning.text().Contains("未記録"),"legacy clear");
  rate.status="IDENTITY";rate.rate=1;rate.pipSize=0.01;rate.rateTime=0;rate.symbolName="JPY";
  var original=new ElliotAll();original.h1RangeWarning.enabled=true;original.h1RangeWarning.threshold=100;original.h1RangeWarning.conversion=rate;
  var adopted=new ElliotAll();adopted.elliotCurrent.isBuy=false;adopted.h1.wave.isUptrend=false;adopted.h1.wave.point.pipsDiff=150;
  var strategy=new Strategy{source=original,elliotAll=adopted,isBuy=false};
  strategy.prepareAlertNotification();Check(original.h1RangeWarning.status=="UNRECORDED","other callers do not enable preparation");
  strategy.h1RangeWarningPreparationEnabled=true;strategy.prepareAlertNotification();
  Check(original.h1RangeWarning.status=="WARN"&&original.h1RangeWarning.jpyPips==150,"warning finalized without mail or drawing");
  var frozen=original.h1RangeWarning;adopted.h1.wave.point.pipsDiff=20;adopted.h1.wave.isUptrend=true;
  string mail=Analyzer.decorate(original,adopted,"ENTRY BODY");
  Check(mail.Contains("H1値幅大")&&mail.Contains("▼ 150.0")&&mail.EndsWith("ENTRY BODY"),"mail uses adopted wave and preserves body");
  Check(original.h1RangeWarning.jpyPips==150&&original.h1RangeWarning.conversion.capturedTime==1000,"mail retains frozen values for persistence");
  Check(Object.ReferenceEquals(frozen,original.h1RangeWarning),"mail does not replace or recompute the result");
  original.h1RangeWarning.enabled=false;strategy.prepareAlertNotification();
  Check(original.h1RangeWarning.status=="OFF"&&Analyzer.decorate(original,adopted,"ENTRY BODY")=="ENTRY BODY","disabled result is shared but not included in mail");
  original.h1RangeWarning.enabled=true;original.h1RangeWarning.conversion=new JpyPipConversion();strategy.prepareAlertNotification();
  Check(original.h1RangeWarning.status=="UNKNOWN"&&Analyzer.decorate(original,adopted,"ENTRY BODY").Contains(original.h1RangeWarning.text()),"unavailable conversion produces identical mail result");
  strategy.source=null;strategy.prepareAlertNotification();
  rate.status="DIRECT_BID";rate.symbolName="USDJPY";rate.rateTime=990;rate.rate=1e308;rate.pipSize=1;
  Analyzer.build(adopted,true,100,false,rate,warning);Check(warning.status=="UNKNOWN"&&!warning.hasJpyPips&&warning.jpyPips==0,"conversion overflow never stored as infinity");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_warning_is_finalized_before_notification_and_reused_for_storage(self):
        base = (BASE / "ExpertAdvisor/AbstractExpertAdvisor.mqh").read_text(encoding="utf-8-sig")
        strategy = (BASE / "ExpertAdvisor/ExpertAdvisorMTF_3in3.mqh").read_text(encoding="utf-8-sig")
        controller = (BASE / "Indicator/ZigZagElliot/Alert/Mtf3In3AlertController.mqh").read_text(encoding="utf-8-sig")
        mail = (BASE / "Mail/Mail.mqh").read_text(encoding="utf-8-sig")
        analyze = method(base, "analyze")
        self.assertIn("this.entryH1Range.clear();", method(strategy, "resetStrategySpecificAnalysisOutcome"))
        self.assertLess(analyze.index("this.resetStrategySpecificAnalysisOutcome();"), analyze.index("this.setEntry();"))
        self.assertLess(analyze.index("this.setEntry();"), analyze.index("this.prepareAlertNotification();"))
        self.assertLess(analyze.index("this.prepareAlertNotification();"), analyze.index("if (this.isDrawArrow)"))
        self.assertRegex(analyze, r"if \(this.isAlert\)\s*\{\s*this.prepareAlertNotification\(\);")
        self.assertEqual(analyze.count("this.prepareAlertNotification();"), 1)
        self.assertIn("this.h1RangeWarningPreparationEnabled = false;", method(strategy, "initialize"))
        self.assertIn("setH1RangeWarningPreparationEnabled(true)", method(controller, "initialize"))
        execute = method(controller.replace("ZigZagElliotAlertExecutionResult executeWithResult(", "bool executeWithResult("), "executeWithResult")
        evaluate = method(controller, "evaluateSignal")
        self.assertLess(evaluate.index("this.prepareH1RangeWarning("), evaluate.index(".analyzeAndCapture("))
        self.assertNotIn("H1RangeWarningAnalyzer::build", evaluate)
        preparation = method(controller, "prepareH1RangeWarning")
        self.assertLess(preparation.index("h1RangeWarning.clear()"), preparation.index("JpyPipConversionCapture::capture"))
        self.assertNotIn("H1RangeWarningAnalyzer::build", preparation)
        session = (BASE / "Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertDatabaseSession.mqh").read_text(encoding="utf-8-sig")
        output = (BASE / "Indicator/ZigZagElliot/Alert/Mtf3In3AlertOutput.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("Mtf3In3AlertOutput::processAlert(", execute)
        self.assertIn("fromDatabaseSession.save(fromElliotAll, fromJudgment", method(output, "processAlert"))
        self.assertIn("fromElliotAll.h1RangeWarning, this.databaseRun, this.databaseContext", method(session, "save"))
        self.assertNotIn("H1RangeWarningAnalyzer::build", execute)
        self.assertNotIn("H1RangeWarningAnalyzer", mail)
        self.assertNotRegex(mail, r"fromSource\.h1RangeWarning\s*=")

    def test_panel_highlights_values_and_preserves_entry_display(self):
        source = (panel_tests.ElliotPanelViewTests().panel_source()+conversion_fixture()+warning_fixture()
                  +warning_adapter_fixture()+PANEL_SETUP+r'''
 public static string Run(){
  Width=1400;Height=1000;var panel=new DrawElliotPanel(0,"Panel-");ActivePanel=panel;
  var warning=new H1RangeWarning{enabled=true,threshold=100,entryDirection=1,waveDirection=1,hasPips=true,pips=130};
  warning.conversion=new JpyPipConversion{status="IDENTITY",rate=1,pipSize=0.01,capturedTime=1000,symbolName="JPY"};warning.evaluate();
  var data=Data("USDJPY",true);data.frames[4].jpyPipsText="130.0 pips";data.frames[4].row.pointPipsDiff=130;
  ElliotPanelH1RangeWarningAdapter.apply(warning,true,false,data);panel.showSaved(data);
  Check(Number("Panel-Row16385-ElliotPips",OBJPROP_COLOR)==clrYellow,"H1 pips highlighted");
  Check(Number("Panel-Row16385-ElliotJpyPips",OBJPROP_COLOR)==clrYellow,"H1 JPY pips highlighted");
  Check(Number("Panel-Row5-ElliotPips",OBJPROP_COLOR)!=clrYellow,"other frames unchanged");
  Check(Objects["Panel-Row16385-ElliotPips"].texts[OBJPROP_TOOLTIP].Contains("保存時・採用分析"),"saved provenance");
  panel.onObjectClick("Panel-Row16385-ElliotPips");
  Check(Number("Panel-DetailValue8",OBJPROP_COLOR)==clrYellow && Number("Panel-DetailValue12",OBJPROP_COLOR)==clrYellow,"details highlighted");
  data=Data("USDJPY",true);ElliotPanelH1RangeWarningAdapter.apply(warning,true,true,data);panel.showSaved(data);
  Check(Number("Panel-Row16385-ElliotPips",OBJPROP_COLOR)!=clrYellow && data.status.Contains("H1値幅大"),"original comparison retains adopted caution without coloring original values");
  warning.clear();data=Data("USDJPY",true);ElliotPanelH1RangeWarningAdapter.apply(warning,true,false,data);
  Check(data.frames[4].extraValues[0].Contains("未記録")&&!data.frames[4].row.rangeWarning,"old snapshot not inferred");
  warning.enabled=true;warning.threshold=100;warning.evaluate();data=Data("USDJPY",false);
  ElliotPanelH1RangeWarningAdapter.apply(warning,false,false,data);Check(data.status.Contains("判定不能")&&!data.frames[4].row.rangeWarning,"unknown distinct from no warning");
  warning=new H1RangeWarning{enabled=true,mode=2,parentWaveIndex=1,sampleCount=194,statisticsPeriod="2021/06～2026/09",p50=165.2,p75=238.2,p90=368.1,threshold=238.2,entryDirection=1,waveDirection=1,hasPips=true,pips=250};
  warning.evaluate();data=Data("USDJPY",true);ElliotPanelH1RangeWarningAdapter.apply(warning,true,false,data);panel.showSaved(data);
  Check(data.status.Contains("親第1波")&&!data.status.Contains("\n")&&data.frames[4].extraColors[0]==clrYellow,"native parent warning has single-line panel summary");
  Check(!data.frames[4].row.rangeWarning&&data.frames[4].row.rangeWarningText.Contains("238.2")&&data.frames[4].row.rangeWarningText.Contains("2021/06"),"parent reference retained without highlighting unrelated point width");
  return "PASS";
 }
}
''')
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_sql_table_insert_rollback_and_legacy_rows(self):
        dao = (BASE / "Database/Dao/H1RangeWarningDao.mqh").read_text(encoding="utf-8-sig")
        def sql(name):
            body = method(dao, name)
            expression = body[body.index('string sql = ')+len('string sql = '):]
            expression = expression[:expression.index(';')]
            return "".join(ast.literal_eval(value) for value in re.findall(r'"(?:[^"\\]|\\.)*"', expression))
        with closing(sqlite3.connect(":memory:")) as db, db:
            db.execute("PRAGMA foreign_keys=ON")
            db.execute("CREATE TABLE zigzag_elliot_alerts(id INTEGER PRIMARY KEY)")
            db.execute("INSERT INTO zigzag_elliot_alerts VALUES(1)")
            db.execute(sql("createTable"));db.execute(sql("createTable"));db.commit()
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_warnings").fetchone()[0], 0)

            values = (1,"WARN",1,1,100,1,1,1,130,1,130,1)
            db.execute(sql("save"), values);db.rollback()
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_warnings").fetchone()[0], 0)
            db.execute(sql("save"), values);db.commit()
            self.assertEqual(db.execute("SELECT status,is_warning,h1_jpy_pips FROM zigzag_elliot_alert_h1_range_warnings").fetchone(), ("WARN",1,130))
            with self.assertRaises(sqlite3.IntegrityError):
                db.execute(sql("save"), values)
            db.execute("DELETE FROM zigzag_elliot_alerts WHERE id=1")
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_warnings").fetchone()[0], 0)
            db.execute(sql("createStatisticsTable"));db.execute(sql("createStatisticsTable"))
            db.execute("INSERT INTO zigzag_elliot_alerts VALUES(2)");db.commit()
            native = (2,"WARN",1,1,0,1,1,1,250,0,0,2)
            metadata = (2,2,1,194,"2021/06～2026/09",238.2,165.2,238.2,368.1)
            db.execute(sql("save"), native);db.execute(sql("saveStatistics"), metadata);db.rollback()
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_statistics").fetchone()[0], 0)
            db.execute(sql("save"), native);db.execute(sql("saveStatistics"), metadata);db.commit()
            self.assertEqual(db.execute("SELECT mode,unit,parent_wave,threshold_pips,p90 FROM zigzag_elliot_alert_h1_range_statistics").fetchone(), (2,"PIPS",1,238.2,368.1))
            db.execute("DELETE FROM zigzag_elliot_alerts WHERE id=2")
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_statistics").fetchone()[0], 0)

    def test_dao_reads_frozen_results_and_rejects_inconsistent_rows(self):
        dao = (BASE / "Database/Dao/H1RangeWarningDao.mqh").read_text(encoding="utf-8-sig")
        body = warning_syntax(method(dao, "load")).replace("Logger logger;", "Logger logger=new Logger();")
        body = body.replace("SqliteTableColumns.hasTable(", "hasTable(").replace("exists, logger, __FUNCTION__", 'ref exists, logger, "load"')
        body = re.sub(r'"\s*\n\s*"', '" + "', body)
        body = re.sub(r"DatabaseColumn(Integer|Text|Double)\(request, (\d+), ([\w.]+)\)",
                      r"DatabaseColumn\1(request, \2, ref \3)", body)
        stats_body = warning_syntax(method(dao, "loadStatistics"))
        stats_body = re.sub(r'"\s*\n\s*"', '" + "', stats_body)
        stats_body = re.sub(r"DatabaseColumn(Integer|Text|Double)\(request, (\d+), ([\w.]+)\)",
                            r"DatabaseColumn\1(request, \2, ref \3)", stats_body)
        source = "using System;using System.Globalization;\n"+conversion_fixture()+warning_fixture()+r'''
public class Fixture {
 const int INVALID_HANDLE=-1,ERR_DATABASE_NO_MORE_DATA=501;bool exists=true,bindFails,readFails;
 class Logger {}
 bool hasTable(int db,string table,ref bool found,Logger log,string caller){
  found=exists;
  return table=="zigzag_elliot_alert_h1_range_warnings" && !readFails;
 }
 object[] row,statistics;int error;
 int DatabasePrepare(int db,string sql){return sql.Contains("sqlite_master") ? 1 : sql.Contains("range_statistics") ? 3 : 2;}
 bool DatabaseBind(int request,int index,long value){return !bindFails;}
 bool DatabaseRead(int request){
  if(readFails){error=999;return false;}if(request==1)return true;
  if(request==3)return statistics!=null;
  if(row!=null)return true;error=ERR_DATABASE_NO_MORE_DATA;return false;
 }
 bool DatabaseColumnInteger(int request,int column,ref int value){value=request==1 ? (exists ? 1 : 0) : Convert.ToInt32((request==3?statistics:row)[column]);return true;}
 bool DatabaseColumnText(int request,int column,ref string value){value=(string)(request==3?statistics:row)[column];return true;}
 bool DatabaseColumnDouble(int request,int column,ref double value){value=Convert.ToDouble((request==3?statistics:row)[column]);return true;}
 void DatabaseFinalize(int request){}void ResetLastError(){error=0;}int GetLastError(){return error;}
 bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}double MathAbs(double value){return Math.Abs(value);}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 bool load(int fromDatabase,long fromAlertId,JpyPipConversion fromConversion,H1RangeWarning fromValue){
'''+body+r'''}
 bool loadStatistics(int fromDatabase,long fromAlertId,H1RangeWarning fromValue){
'''+stats_body+r'''}
 public string Run(){
  var rate=new JpyPipConversion{status="IDENTITY",rate=1,pipSize=0.01,capturedTime=1000,symbolName="JPY"};
  var result=new H1RangeWarning();exists=false;
  Check(load(1,1,rate,result)&&result.status=="UNRECORDED","old DB without table");exists=true;
  Check(load(1,1,rate,result)&&result.status=="UNRECORDED","old alert without row");
  row=new object[]{1,"WARN",1,1,100.0,1,1,1,130.0,1,130.0};
  Check(load(1,1,rate,result)&&result.status=="WARN"&&result.jpyPips==130,"saved warning and threshold");
  row[2]=0;Check(!load(1,1,rate,result)&&result.status=="UNRECORDED","inconsistent flag rejected");row[2]=1;
  row[10]=131.0;Check(!load(1,1,rate,result),"inconsistent JPY value rejected");row[10]=130.0;
  row[5]=-1;Check(!load(1,1,rate,result),"inconsistent direction rejected");row[5]=1;
  row[0]=3;Check(!load(1,1,rate,result),"unknown version rejected");row[0]=1;
  rate.status="UNAVAILABLE";row=new object[]{1,"UNKNOWN",-1,1,100.0,1,1,1,130.0,0,0.0};
  Check(load(1,1,rate,result)&&result.status=="UNKNOWN"&&!result.hasJpyPips,"missing quote remains unknown");
  row=new object[]{1,"OFF",0,0,100.0,1,1,1,130.0,0,0.0};
  Check(load(1,1,rate,result)&&result.status=="OFF","disabled retained");
  row=new object[]{2,"WARN",1,1,0.0,1,1,1,250.0,0,0.0};
  Check(!load(1,1,rate,result),"missing statistics rejected");
  statistics=new object[]{2,"PIPS",1,194,"2021/06～2026/09",238.2,165.2,238.2,368.1};
  Check(load(1,1,rate,result)&&result.status=="WARN"&&result.threshold==238.2&&result.p90==368.1&&!result.hasJpyPips,"native statistics frozen without conversion");
  statistics[5]=200.0;Check(!load(1,1,rate,result),"threshold does not match stored percentile");statistics[5]=238.2;
  statistics[1]="JPY";Check(!load(1,1,rate,result),"incorrect unit rejected");statistics[1]="PIPS";
  row[4]=100.0;Check(!load(1,1,rate,result),"native pips cannot occupy JPY threshold column");row[4]=0.0;
  row[1]="CLEAR";row[2]=0;row[5]=-1;Check(load(1,1,rate,result)&&result.status=="CLEAR","saved opposite direction");
  row=new object[]{2,"NOT_APPLICABLE",-1,1,0.0,1,0,0,0.0,0,0.0};
  statistics=new object[]{2,"PIPS",2,0,"2021/06～2026/09",0.0,0.0,0.0,0.0};
  Check(load(1,1,rate,result)&&result.status=="NOT_APPLICABLE","saved corrective parent excluded");
  row[1]="UNKNOWN";statistics[2]=-1;Check(load(1,1,rate,result)&&result.status=="UNKNOWN","saved missing parent remains unknown");
  row[1]="OFF";row[2]=0;row[3]=0;Check(load(1,1,rate,result)&&result.status=="OFF"&&result.mode==2,"saved disabled statistical mode");
  bindFails=true;Check(!load(1,1,rate,result),"bind failure");bindFails=false;
  readFails=true;Check(!load(1,1,rate,result),"read error not confused with legacy");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
