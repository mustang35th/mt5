"""Exercise normal-chart settings with production MQL method bodies."""
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


class SettingsTests(unittest.TestCase):
    def test_csv_output_is_fixed_off_and_disabled_tester_never_opens_file(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        config = (DIRECTORY / 'ZigZagElliotConfig.mqh').read_text(encoding='utf-8-sig')
        analysis = (DIRECTORY / 'ElliotAnalysisController.mqh').read_text(encoding='utf-8-sig')
        for key in ('mtf3In3AlertCsvEnabled', 'testerAnalysisCsvEnabled'):
            self.assertIn(f'const bool {key} = false;', indicator.splitlines())
            self.assertIn(f'this.{key} = false;', config)
            self.assertIn(f'fromConfig.{key} = {key};', method(indicator, 'applyAlertSettings'))
        self.assertIn('this.testerAnalysisCsvEnabled = fromConfig.testerAnalysisCsvEnabled;',
                      method(analysis, 'initialize'))
        fixture = r'''
public class Fixture {
 bool timerMode, testerAnalysisCsvEnabled, fileInitialized;
 int opens;
 bool openFile(){opens++;fileInitialized=true;return true;}
 bool initializeOutput(){
''' + method(analysis, 'initializeOutput') + r'''
 }
 public static string Run(){
  foreach(bool live in new[]{false,true}){
   foreach(bool enabled in new[]{false,true}){
    var test=new Fixture{timerMode=live,testerAnalysisCsvEnabled=enabled};
    if(!test.initializeOutput() || !test.initializeOutput() || test.opens!=(!live && enabled ? 1 : 0))
     throw new System.Exception("Unexpected CSV open count");
   }
  }
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

    def test_saved_display_time_frames(self):
        config = (DIRECTORY / 'ZigZagElliotConfig.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 static bool alerts(int fromTimeFrame){
''' + method(config, 'supportsDatabaseAlertDisplay') + r'''
 }
 static bool observations(int fromTimeFrame){
''' + method(config, 'supportsM5ObservationDisplay') + r'''
 }
 public static string Run(){
  foreach(int frame in new[]{0,1,2,5,15,30,16385,16388,16408,32769,49153}){
   bool common = frame==1 || frame==5 || frame==16385;
   if(alerts(frame)!=(common || frame==15) || observations(frame)!=common)
    throw new System.Exception("frame " + frame);
  }
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

    def test_input_modes_and_database_gates(self):
        source = (DIRECTORY / 'ZigZagElliotConfigValidator.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Config {
 public int savedPanelAutoReturnSeconds,h1W1ConfirmationMode,h1DirectionAlignmentMode,h1Ema200ConfirmationMode;
 public int elliotParentDisplayRange,elliotHigherTimeFrameDisplayCount,currencyStrengthVoteWeightMode;
 public bool currencyStrengthEnabled,mtf3In3AlertDatabaseEnabled,mtf3In3AlertDatabaseUseCommonFolder;
 public string mtf3In3AlertDatabaseFileName="db";public long mtf3In3AlertTesterSaveStartTime;
}
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M15=15,H1_RANGE_WARNING_FIXED_JPY=0,H1_RANGE_WARNING_P90=3;
 const int M1_CURRENCY_STRENGTH_GAP_OFF=0,M1_CURRENCY_STRENGTH_GAP_BOTH=2;
 const double EMPTY_VALUE=double.MaxValue;
 static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 static double NormalizeDouble(double value,int digits){return Math.Round(value,digits);}
 static bool isH1W1ConfirmationModeValid(int mode){return mode==0;}
 static bool isH1DirectionAlignmentModeValid(int mode){return mode==0;}
 static bool isH1Ema200ConfirmationModeValid(int mode){return mode==0;}
 static bool isElliotParentDisplayRangeValid(int mode){return mode==0;}
 static bool isElliotHigherTimeFrameDisplayCountValid(int mode){return mode==0;}
 static class CurrencyStrengthCalculationProfile {public static bool isVoteWeightModeValid(int mode){return mode==0;}}
 static string Input(int fromTimeFrame,int fromWarningMode,double fromJpyPips,int fromGapMode,double fromH1MaxFe){
''' + method(source, 'validateInputs') + r'''
 }
 static string Settings(Config fromConfig,bool fromTester,bool fromOptimization){
''' + method(source, 'validateSettings').replace('::', '.') + r'''
 }
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static string Run(){
  foreach(double bad in new[]{-1.0,double.NaN,double.PositiveInfinity,EMPTY_VALUE}){
   Check(Input(1,0,bad,0,0)!="" && Input(1,1,bad,0,bad)=="","fixed mode only");
   Check(Input(15,0,1,0,bad)!="","invalid FE");
  }
  Check(Input(1,0,0,0,0)!="" && Input(1,4,1,0,0)!="","warning limits");
  Check(Input(1,0,1,3,0)!="" && Input(5,0,1,3,0)=="","M1 gap mode");
  Check(Input(15,0,1,0,0)=="" && Input(15,0,1,0,0.01)!="" && Input(15,0,1,0,0.1)=="","FE precision");
  var c=new Config();c.mtf3In3AlertTesterSaveStartTime=-1;
  Check(Settings(c,true,false)=="","disabled database");
  c.mtf3In3AlertDatabaseEnabled=true;
  Check(Settings(c,false,false)=="" && Settings(c,true,true)!="","tester start");
  c.mtf3In3AlertTesterSaveStartTime=0;
  Check(Settings(c,true,false)!="" && Settings(c,true,true)=="","optimization exception");
  c.mtf3In3AlertDatabaseUseCommonFolder=true;Check(Settings(c,true,false)=="","common folder");
  c.savedPanelAutoReturnSeconds=-1;Check(Settings(c,false,false)!="","auto return");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

    def test_time_frame_overrides_preserve_common_settings(self):
        source = (DIRECTORY / 'ZigZagElliotTimeFramePolicy.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Config {
 public bool h1Mn1AndW1Ema200Required,h1H4WaveRestrictionEnabled,m5Mn1AndW1Ema200Required=true;
 public bool m5D1ToM5EntryPolicyEnabled,m15CurrencyEma200DistanceEnabled,m15LongMediumCurrencyStrengthEnabled;
 public bool currencyStrengthEntryFilterEnabled,policyApplied;
 public int m5CurrencyStrengthMinimumRankDifference=4;
 public void applyH1EntryPolicy(){policyApplied=h1Mn1AndW1Ema200Required;}
}
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 static void Apply(Config fromConfig,int fromTimeFrame,bool fromM1Filter,bool fromM5Filter,
                   bool fromM15Filter,int fromM5MinimumRankDifference){
''' + method(source, 'apply') + r'''
 }
 public static string Run(){
  foreach(int frame in new[]{1,5,15,16385,16388,16408}){
   for(int mask=0;mask<16;mask++){
    var c=new Config();c.currencyStrengthEntryFilterEnabled=(mask&1)!=0;
    Apply(c,frame,(mask&2)!=0,(mask&4)!=0,(mask&8)!=0,1);
    int bit=1;
    if(frame==1){bit=2;}else if(frame==5){bit=4;}else if(frame==15){bit=8;}
    bool high=frame==16385 || frame==15;
    int minimum=4;if(frame==5){minimum=1;}
    if(c.currencyStrengthEntryFilterEnabled!=((mask&bit)!=0) || c.m5CurrencyStrengthMinimumRankDifference!=minimum
       || c.h1Mn1AndW1Ema200Required!=high || c.h1H4WaveRestrictionEnabled==high || c.policyApplied!=high
       || c.m5Mn1AndW1Ema200Required || c.m5D1ToM5EntryPolicyEnabled!=(frame==5)
       || c.m15CurrencyEma200DistanceEnabled!=(frame==15) || c.m15LongMediumCurrencyStrengthEnabled!=(frame==15))
     throw new Exception("frame="+frame+" mask="+mask);
   }
  }
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))
