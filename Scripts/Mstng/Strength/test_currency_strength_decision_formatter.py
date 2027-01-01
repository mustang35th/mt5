"""Run the rank decision formatter with the production rank rules and a chart-free fixture."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Database/Tests"))
from Common.test_m5_observation_history_reader import method, run_csharp

BASE = ROOT / "Include/Mstng"
VALIDATOR = (BASE / "Strength/Rank/CurrencyStrengthRankValidator.mqh").read_text(encoding="utf-8-sig")
RANK = (BASE / "Strength/Rank/CurrencyStrengthRankAndSignal.mqh").read_text(encoding="utf-8-sig")
FORMAT = (BASE / "Draw/Strength/CurrencyStrengthDecisionFormatter.mqh").read_text(encoding="utf-8-sig")


def wrap(source, signature):
    source = source.replace("color getSignalColor(", "int getSignalColor(")
    body = method(source, signature.split("(")[0].split()[-1])
    body = body.replace("::", ".").replace("color decisionColor", "int decisionColor")
    body = body.replace("(string)minimumDifference", "minimumDifference.ToString()")
    return "public " + signature + "{" + body + "}\n"


def fixture():
    result = r"""
using System;
public class Api {
 public const int PERIOD_M1=1,PERIOD_M15=15,clrDeepSkyBlue=10,clrHotPink=11;
 public static int MathAbs(int value){return Math.Abs(value);}
 public static string StringFormat(string format,params object[] values){
  foreach(object value in values){
   int index=format.IndexOf('%');
   format=format.Substring(0,index)+value.ToString()+format.Substring(index+2);
  }
  return format;
 }
}
public class Ranks {
 public int baseLongMediumTermAverageRank,quoteLongMediumTermAverageRank;
 public int baseMediumShortTermAverageRank,quoteMediumShortTermAverageRank;
 public string baseCurrency="USD",quoteCurrency="JPY";
}
public class Gap {
 public bool enabled=true;
 public int targetM5BarTime=1;
 public bool isMatched(bool buy){return enabled;}
 public string getM1LongMediumPullbackText(){return "pullback";}
 public string getTooltip(bool longer=true){return longer?"long-filter":"short-filter";}
}
public class Info {
 public Ranks pairRankInfo=new Ranks();
 public Gap longMediumGapDirection=new Gap(),mediumShortGapDirection=new Gap();
 public int targetM5BarTime=1;
 public bool exact=true,longMediumGapDirectionFilterEnabled,mediumShortGapDirectionFilterEnabled;
 public bool isExactM5Bar(){return exact;}
 public bool isM1LongMediumPullbackApplied(bool buy){return longMediumGapDirectionFilterEnabled;}
 public int getLongMediumRankDifference(){return pairRankInfo.quoteLongMediumTermAverageRank-pairRankInfo.baseLongMediumTermAverageRank;}
 public int getMediumShortRankDifference(){return pairRankInfo.quoteMediumShortTermAverageRank-pairRankInfo.baseMediumShortTermAverageRank;}
}
public class Display {public string text,tooltip;public int textColor;}
public static class CurrencyStrengthRankValidator {
""" + wrap(VALIDATOR, "static bool isValidRank(int fromRank)") + """}
public class CurrencyStrengthRankAndSignal : Api {
"""
    for signature in (
        "static int getLongMediumDirection(int fromBaseRank,int fromQuoteRank,int fromMinimumDifference)",
        "static int getMediumShortDirection(int fromBaseRank,int fromQuoteRank,int fromMinimumDifference)",
        "static int getM15LongMediumDirection(int fromBaseRank,int fromQuoteRank)",
    ):
        result += wrap(RANK, signature)
    result += """}
public class Formatter : Api {
 int decisionChartPeriod,buyColor,sellColor,mutedColor,warningColor;
"""
    for signature in (
        "void configure(int fromChartPeriod,int fromMutedColor,int fromWarningColor)",
        "bool isM15()", "void build(Info fromInfo,bool fromError,Display fromDisplay)",
        "void buildM15(Info fromInfo,bool fromError,Display fromDisplay)",
        "string getPeriodDecisionTooltip(Ranks fromInfo,bool fromLongMedium)",
        "string formatSignal(int fromDifference)", "int getSignalColor(int fromDifference)",
    ):
        result += wrap(FORMAT, signature)
    return result + "}\n"


class DecisionTests(unittest.TestCase):
    def test_rank_thresholds_reference_period_and_stale_results(self):
        code = fixture() + r"""
public class Checks {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static void Run(){
  var fmt=new Formatter();var input=new Info();var ranks=input.pairRankInfo;var output=new Display();
  ranks.baseLongMediumTermAverageRank=2;ranks.quoteLongMediumTermAverageRank=4;
  ranks.baseMediumShortTermAverageRank=2;ranks.quoteMediumShortTermAverageRank=6;
  fmt.configure(5,12,13);fmt.build(input,false,output);
  Check(output.text=="BUY一致｜WATCH"&&output.textColor==13,"M5 gap below 4");
  fmt.configure(15,12,13);fmt.build(input,false,output);
  Check(output.text=="長中期 BUY｜READY"&&output.textColor==10&&output.tooltip.Contains("参考：M15"),"M15 gap 2");
  ranks.quoteLongMediumTermAverageRank=2;fmt.build(input,false,output);
  Check(output.text=="長中期 同順位｜WATCH","tie");
  ranks.quoteLongMediumTermAverageRank=1;ranks.baseMediumShortTermAverageRank=8;
  input.longMediumGapDirectionFilterEnabled=input.mediumShortGapDirectionFilterEnabled=true;
  fmt.configure(1,12,13);fmt.build(input,false,output);
  Check(output.text=="SELL一致｜READY"&&output.textColor==11&&output.tooltip.Contains("pullback")
   &&output.tooltip.Contains("short-filter"),"endpoint ranks and M1 filters");
  input.exact=false;fmt.build(input,false,output);
  Check(output.text=="SELL一致"&&output.textColor==12&&output.tooltip.Contains("未取得"),"stale");
  fmt.build(input,true,output);
  Check(output.text=="SELL一致"&&output.textColor==12&&output.tooltip.StartsWith("ERROR"),"error");
  input.exact=true;ranks.baseMediumShortTermAverageRank=2;fmt.build(input,false,output);
  Check(output.text=="MIXED"&&output.textColor==13&&output.tooltip.Contains("方向が逆"),"opposite");
 }
}
"""
        run_csharp(code, "[Checks]::Run()")


if __name__ == "__main__":
    unittest.main()
