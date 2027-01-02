"""Execute Run assembly with deterministic terminal APIs and reused output."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp
from Storage.test_text_hash_util import hash_class, UTILITY


class AlertRunBuilderTests(unittest.TestCase):
    def test_indicators_use_their_own_version_and_shared_database_defaults(self):
        base = ROOT / "Include/Mstng"
        source = (base / "Elliot/Profile/ZigZagElliotVersion.mqh").read_text(encoding="utf-8-sig")
        versions = dict(re.findall(r'^#define (\w+_VERSION) "(\d+\.\d+)"', source, re.M))
        defaults = (base / "Database/ZigZagElliotDatabaseDefaults.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("#define ZZE_DATABASE_FIRST_YEAR MSTNG_DATABASE_FIRST_FOLDER_YEAR", defaults)
        self.assertIn("#define ZZE_DATABASE_YEARLY true", defaults)
        for suffix, kind in [("", "PROGRAM"), ("List", "LIST"), ("Monitor", "MONITOR"),
                             ("M5ObservationAll", "M5_OBSERVATION"), ("H1ObservationAll", "H1_OBSERVATION"),
                             ("AlertHistory", "ALERT_HISTORY"), ("CorrectionHistory", "CORRECTION_HISTORY")]:
            with self.subTest(program=suffix):
                text = (ROOT / f"Indicators/ZigZagElliot{suffix}.mq5").read_text(encoding="utf-8-sig")
                macro = f"ZIGZAG_ELLIOT_{kind}_VERSION"
                self.assertIn(macro, versions)
                self.assertEqual(re.findall(r"^#property\s+version\s+(\S+)", text, re.M), [macro])
                self.assertNotRegex(text, r'"mstng-zigzag-elliot-[^"]+\.sqlite"')
                if suffix not in ("List", "Monitor"):
                    self.assertRegex(text, r"(?m)^const int \w+FirstYear = ZZE_DATABASE_FIRST_YEAR;")
                    self.assertRegex(text, r"(?m)^const bool \w+Yearly = ZZE_DATABASE_YEARLY;")
                    self.assertNotRegex(text, r"(?m)^input.*(?:FirstYear|Yearly)\b")

    def test_modes_version_priority_hash_and_reused_entity(self):
        base = ROOT / "Include/Mstng"
        builder = (base / "Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunBuilder.mqh").read_text(encoding="utf-8-sig")
        config = (base / "Elliot/Profile/ZigZagElliotVersion.mqh").read_text(encoding="utf-8-sig")
        indicator = (ROOT / "Indicators/ZigZagElliot.mq5").read_text(encoding="utf-8-sig")
        macro = "ZIGZAG_ELLIOT_PROGRAM_VERSION"
        self.assertEqual(re.findall(r"^#property\s+version\s+(\S+)", indicator, re.M), [macro])
        program_version, = re.findall(r'^#define\s+' + macro + r'\s+"(\d+\.\d+)"', config, re.M)
        self.assertIn("fromRun.programVersion = " + macro + ";", builder)
        builder = builder.replace(macro, '"' + program_version + '"')
        list_version, = re.findall(r'^#define ZIGZAG_ELLIOT_LIST_VERSION "(\d+\.\d+)"', config, re.M)
        builder = builder.replace("ZIGZAG_ELLIOT_LIST_VERSION", '"' + list_version + '"')
        listing = (ROOT / "Indicators/ZigZagElliotList.mq5").read_text(encoding="utf-8-sig")
        self.assertRegex(listing, r"#property\s+version\s+ZIGZAG_ELLIOT_LIST_VERSION\b")
        all_run = (base / "Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertAllRun.mqh").read_text(encoding="utf-8-sig")
        all_body = syntax(method(all_run, "setDatabaseRun")).replace("ZIGZAG_ELLIOT_LIST_VERSION", '"' + list_version + '"')
        shared = (base / "Indicator/ZigZagElliot/Alert/Save/ZigZagElliotRunBuilder.mqh").read_text(encoding="utf-8-sig")
        entity = (base / "Database/Entity/Alert/ZigZagElliotAlertRunEntity.mqh").read_text(encoding="utf-8-sig")
        fields = re.findall(r"^\s*(string|int|long|datetime)\s+(\w+);", entity, re.M)
        declaration = "public class Run {" + "".join(
            "public " + ("long" if kind == "datetime" else kind) + " " + name + ";"
            for kind, name in fields) + "}\n"
        version = (base / "Indicator/ZigZagElliot/Alert/Policy/Mtf3In3StrategyVersion.mqh").read_text(encoding="utf-8-sig")
        def helpers(source, all_methods=False):
            result = ""
            for kind, name, params in re.findall(r"static (string|void) (\w+)\(([^)]*)\)", source if all_methods else source.split("private:")[1]):
                params = params.replace("const ", "").replace("&", "").replace("ENUM_TIMEFRAMES", "int")
                params = params.replace("ZigZagElliotConfig", "Config").replace("ZigZagElliotAlertRunEntity", "Run")
                params = params.replace("datetime", "long")
                result += f"public static {kind} {name}({params}){{" + syntax(method(source, name)) + "}\n"
            return result

        resolve = syntax(method(version, "resolve"))
        body = syntax(method(builder, "build"))
        fixture = r'''
using System;using System.Globalization;using System.Collections.Generic;
public class MqlApi {
 public const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 public const int MQL_PROGRAM_NAME=1,ACCOUNT_SERVER=2,ACCOUNT_LOGIN=3,TERMINAL_BUILD=4;
 public static bool tester;public static string program="ZigZagElliot";public static int ticks=42;
 public static List<string> calls=new List<string>();
 public static long TimeLocal(){calls.Add("local");return 2000;}public static long TimeCurrent(){calls.Add("market");return 1000;}
 public static ulong GetTickCount64(){calls.Add("tick");return (ulong)ticks++;}public static long ChartID(){return 123;}
 public static string MQLInfoString(int key){return program;}
 public static string AccountInfoString(int key){return "SERVER";}public static long AccountInfoInteger(int key){return 321;}
 public static long TerminalInfoInteger(int key){return 6328;}
 public static int StringLen(string text){return text.Length;}public static ushort StringGetCharacter(string text,int index){return text[index];}
 public static string StringFormat(string format,params object[] args){
  if(format=="%I64u")return Convert.ToUInt64(args[0]).ToString(CultureInfo.InvariantCulture);
  if(format=="%s_%I64u_%I64d")return args[0]+"_"+args[1]+"_"+args[2];
  throw new Exception("unexpected format");
 }
 public static void ZeroMemory(Run run){foreach(var field in typeof(Run).GetFields())field.SetValue(run,field.FieldType==typeof(string)?(object)"":Activator.CreateInstance(field.FieldType));}
}
public class Util:MqlApi {public static bool isStrategyTester(){return tester;}}
public class TimeUtil {public static string formatYyyymmddhhmiss(long time){return "T"+time;}}
public class ZigZagElliotAnalysisProfile {
 public static string getAnalysisVersion(){return "ANALYSIS";}public static string createCanonicalText(){return "PROFILE";}public static string createHash(){return "SHA";}
}
public class Config {
 public bool useIndicatorDirectionCorrection,m1DirectionCorrectionEnabled,h1D1ToH1EntryPolicyEnabled,h1DirectionCorrectionEnabled,h1H4WaveRestrictionEnabled=true,
 m5Mn1AndW1Ema200Required,m5D1ToM5EntryPolicyEnabled,m15D1ToM15EntryPolicyEnabled,m15CurrencyEma200DistanceEnabled,m15LongMediumCurrencyStrengthEnabled,lm,ms;
 public bool isLongMediumGapDirectionEnabled(int frame){return lm;}public bool isMediumShortGapDirectionEnabled(int frame){return ms;}
}
public class Mtf3In3AlertRunInputBuilder:MqlApi {
 public static string createInputText(Config config,int frame,long start){calls.Add("input");return "frame="+frame+"|start="+start;}
}
''' + declaration + hash_class(UTILITY.read_text(encoding="utf-8-sig"), "TextHashUtil", "createFnv1a64", static=True) + r'''
public class Mtf3In3StrategyVersion:MqlApi {
''' + helpers(version) + r'''
 public static string resolve(Config fromConfig,int fromTimeFrame){
''' + resolve + r'''}
}
public class ZigZagElliotRunBuilder:MqlApi {
''' + helpers(shared, True) + r''' }
public class Builder:MqlApi {
''' + helpers(builder) + r'''
 public static void build(Config fromConfig,int fromTimeFrame,long fromEffectiveSaveStartTime,Run fromRun){
''' + body + r'''}}
public class ListRun:MqlApi {
 public Run databaseRun=new Run{id=123,savedAlertCount=9};
 public class Window {public long testerStartTime=70,testerExpectedLastH1BarTime=7200;}
 Window settings=new Window();
 int PeriodSeconds(int frame){if(frame!=PERIOD_H1)throw new Exception("frame");return 3600;}
 string createInputText(){return "List|28";}
 public void build(){
''' + all_body + r'''}
}
public class Fixture:MqlApi {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var config=new Config();var run=new Run{id=999,status="OLD",savedAlertCount=88,errorText="OLD",completedAt=999};
  Builder.build(config,PERIOD_M5,0,run);
  Check(run.runUid=="T2000_42_123"&&run.startedAt==2000&&run.marketStartedAt==1000&&run.createdAt==2000,"UID and distinct clocks");
  Check(string.Join(",",calls)=="local,market,input,tick","clock, input, UID order");
  Check(run.startedAtText=="T2000" && run.marketStartedAtText=="T1000" && run.createdAtText=="T2000","clock text");
  Check(run.id==0&&run.status==""&&run.savedAlertCount==0&&run.completedAt==0&&run.errorText=="","reused entity cleared");
  Check(run.sourceMode=="LIVE"&&run.source=="ZIGZAG_ELLIOT"&&run.programVersion=="EXPECTED_VERSION"&&run.schemaVersion==10,"current program version and unchanged schema");
  Check(run.sourceServer=="SERVER"&&run.sourceLogin==321&&run.sourceChartId==123&&run.terminalBuild==6328,"environment captured");
  Check(run.analysisVersion=="ANALYSIS"&&run.analysisInputText=="PROFILE"&&run.analysisInputHash=="SHA","analysis identity");
  Check(run.inputText=="frame=5|start=0"&&run.inputHash==TextHashUtil.createFnv1a64(run.inputText),"exact input hashed");
  Check(run.testerFrom==0&&run.testerTo==0&&run.testerModel=="","unknown tester range unchanged");
  tester=true;program="AnotherProgram";config.m1DirectionCorrectionEnabled=true;config.lm=true;config.ms=true;
  Builder.build(config,PERIOD_M1,500,run);
  Check(run.sourceMode=="TESTER"&&run.programVersion=="1.62"&&run.runUid=="T2000_43_123","second run mode and UID");
  Check(run.strategyVersion=="MTF3IN3_M1_D1_WAVE_H1_EMA_GMMA_M1_ONLY_H4_EMA_SIGNAL_H1_RANGE_V46_CORRECTED_BOTH_GAP_LM_PULLBACK","M1 corrected plus both gaps");
  Check(run.inputText=="frame=1|start=500"&&run.inputHash==TextHashUtil.createFnv1a64(run.inputText),"effective start forwarded");
  config.lm=false;Builder.build(config,PERIOD_M1,0,run);Check(run.strategyVersion.EndsWith("_MS_GAP_CARRY"),"M1 medium short suffix");
  config.ms=false;config.h1DirectionCorrectionEnabled=true;config.h1H4WaveRestrictionEnabled=false;
  Builder.build(config,PERIOD_H1,0,run);Check(run.strategyVersion=="MTF3IN3_H1_H4_WAVE_UNRESTRICTED_V19","H1 priority");
  config.h1D1ToH1EntryPolicyEnabled=true;config.h1H4WaveRestrictionEnabled=false;
  Builder.build(config,PERIOD_H1,0,run);Check(run.strategyVersion=="MTF3IN3_H1_D1_WAVE_EMA_H4_H1_H1_RANGE_WAVES135_V53","H1 normal");
  config.h1D1ToH1EntryPolicyEnabled=false;config.h1H4WaveRestrictionEnabled=false;
  config.m5Mn1AndW1Ema200Required=true;config.m5D1ToM5EntryPolicyEnabled=true;
  Builder.build(config,PERIOD_M5,0,run);Check(run.strategyVersion=="MTF3IN3_M5_D1_WAVE_EMA_H1_H4_H1_RANGE_NO_FE_WAVES135_V47","M5 priority");
  config.useIndicatorDirectionCorrection=true;
  Check(Mtf3In3StrategyVersion.resolve(config,PERIOD_M5).EndsWith("_EMA200_MAX2"),"two-frame policy recorded");
  config.useIndicatorDirectionCorrection=false;
  config.m15CurrencyEma200DistanceEnabled=true;config.m15LongMediumCurrencyStrengthEnabled=true;config.lm=true;
  Builder.build(config,PERIOD_M15,0,run);Check(run.strategyVersion=="MTF3IN3_M15_LONG_MEDIUM_EXTREME_OR_V30_LM_GAP_CARRY_V31","M15 priority and suffix");
  config.m15D1ToM15EntryPolicyEnabled=true;config.m15CurrencyEma200DistanceEnabled=false;
  config.m15LongMediumCurrencyStrengthEnabled=false;config.lm=false;
  Builder.build(config,PERIOD_M15,0,run);Check(run.strategyVersion=="MTF3IN3_M15_D1_WAVE_EMA_H1_H4_H1_RANGE_NO_FE_WAVES135_V48","M15 normal");
  Builder.build(config,16388,0,run);Check(run.strategyVersion=="MTF3IN3_V6","default timeframe version resets");
  config=new Config();
  Check(Mtf3In3StrategyVersion.resolve(config,PERIOD_H1)=="MTF3IN3_V6","H1 default");
  config.h1DirectionCorrectionEnabled=true;
  Check(Mtf3In3StrategyVersion.resolve(config,PERIOD_H1)=="MTF3IN3_H1_CORRECTED_WAVES_V14","H1 correction");
  Check(Mtf3In3StrategyVersion.resolve(config,PERIOD_M5)=="MTF3IN3_M5_SPREAD5_V13","M5 default");
  config.m5Mn1AndW1Ema200Required=true;
  Check(Mtf3In3StrategyVersion.resolve(config,PERIOD_M5)=="MTF3IN3_M5_MN1_W1_AND_V21","M5 legacy");
  config.h1H4WaveRestrictionEnabled=false;config.m15CurrencyEma200DistanceEnabled=true;
  config.m15LongMediumCurrencyStrengthEnabled=true;config.m15D1ToM15EntryPolicyEnabled=true;
  Check(Mtf3In3StrategyVersion.resolve(config,PERIOD_M15)=="MTF3IN3_M15_D1_WAVE_EMA_H1_H4_H1_RANGE_NO_FE_WAVES135_V48","M15 priority");
  program="ZigZagElliotList";Builder.build(config,PERIOD_H1,0,run);
  Check(run.programVersion=="EXPECTED_LIST","List chart Run version");
  var listing=new ListRun();listing.build();run=listing.databaseRun;
  Check(run.programName==program && run.programVersion=="EXPECTED_LIST" && run.sourceMode=="TESTER","List all version");
  Check(run.testerFrom==70 && run.testerTo==10800 && run.testerModel=="1_MINUTE_OHLC","List tester window");
  Check(run.status=="RUNNING" && run.id==0 && run.savedAlertCount==0 && run.strategyVersion=="MTF3IN3_V6","List status");
  Check(run.inputText=="List|28" && run.inputHash==TextHashUtil.createFnv1a64(run.inputText),"List hash");
  return "PASS";
 }
}
'''
        fixture = fixture.replace("EXPECTED_VERSION", program_version).replace("EXPECTED_LIST", list_version)
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
