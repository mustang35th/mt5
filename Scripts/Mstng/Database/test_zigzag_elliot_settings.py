"""Exercise normal-chart settings with production MQL method bodies."""
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


class SettingsTests(unittest.TestCase):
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
