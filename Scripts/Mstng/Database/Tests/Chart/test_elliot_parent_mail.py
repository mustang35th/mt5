"""Verify parent mail text with production formatting, calculations and body assembly."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import API, live_fixture, panel_data_fixture, table_fixture, statistics_fixture, h4_reference_fixture, subwave_warning_fixture, syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class ElliotParentMailTests(unittest.TestCase):
    def test_parent_rows_preserve_body_and_use_each_correction_analysis(self):
        source = (ROOT / "Include/Mstng/Mail/Mail.mqh").read_text(encoding="utf-8-sig")
        warning = "body += getH1SubwaveWarningBody(selectedAnalysis);"
        self.assertEqual(source.count(warning), 1)
        self.assertLess(source.index("selectedAnalysis = fromJudgment;"), source.index(warning))
        self.assertLess(source.index(warning), source.index("getH1WaveStatisticsBody("))
        methods = ""
        for name, args in (
            ("getParentWaveText", "Wave fromWave"),
            ("getElliotBody", "ElliotAll fromElliotAll"),
            ("getAnalysisBody", "ElliotAll fromElliotAll,bool fromIncludePriceMovement=true"),
            ("getCorrectionBody", "ElliotAll fromSource,ElliotAll fromJudgment,int fromCorrectionTimeFrame"),
            ("getH1SubwaveWarningBody", "ElliotAll fromSelected"),
            ("getH4WaveStatisticsBody", "ElliotAll fromSelected"),
            ("getH1WaveStatisticsBody", "string fromSymbolName"),
            ("getWaveStatisticsRow", "ElliotWaveStatistics fromStatistics,bool fromParent,string fromWave,string fromLabel,bool fromShowP90=false"),
        ):
            body = method(source, name).replace("::", ".").replace("NULL", "null")
            body = re.sub(r"\b(ElliotAll|Elliot|Wave|ZigZagPoint)\s*\*", r"\1 ", body)
            body = body.replace("ElliotTableRowData row;", "ElliotTableRowData row=new ElliotTableRowData();")
            body = syntax(body).replace('string[] labels;', 'string[] labels=null;').replace('string tooltip;', 'string tooltip="";')
            body = body.replace('labels, tooltip)', 'ref labels, ref tooltip)')
            methods += f"public static string {name}({args}) {{\n{body}\n}}\n"
        live = live_fixture().replace("public class Elliot {", """public class Elliot {
 public string buySellLabel="BUY";
 public string getText(bool original){return marketContext.timeFrameLabel+"/"+buySellLabel+"/FULL[original]\\nEMA200/value/\\nO/value/\\nGT/value/ GC/value/\\n";}
""")
        live = live.replace("public class ElliotAll {", """public class ElliotAll {
 public int secondCorrectionTimeFrame;
 public LossCut lossCut=new LossCut();
 public Elliot getElliot(int frame){foreach(var value in elliotList.values)if(value.marketContext.timeFrame==frame)return value;return null;}
""")
        api = API.replace("public class TimeUtil {", "public class TimeUtil {public static string convertTimeFrameToString(int frame){return frame==240?\"H4\":\"H1\";}")
        program = ("using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
                   + api + table_fixture() + panel_data_fixture() + live + subwave_warning_fixture() + statistics_fixture() + h4_reference_fixture() + r'''
public class LossCut {public string getText(){return "LOSS";}}
public class MailFixture : MqlApi {
 public static string StringFormat(string format,params string[] values){
  foreach(string value in values){int index=format.IndexOf("%s",StringComparison.Ordinal);format=format.Substring(0,index)+value+format.Substring(index+2);}return format;
 }
 public static string getCommonBody(ElliotAll all){return "COMMON\n";}
 public static string getPriceMovementBody(ElliotAll all){return "MOVEMENT\n";}
''' + methods + r'''
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 static Wave Make(double end,string sub="iii"){
  var wave=new Wave();int[] indices={0,1,2,3,3,3};double[] prices={100,101,100.5,101,100.8,end};
  wave.zigZagPointList.values=new ZigZagPoint[6];
  for(int i=0;i<6;i++)wave.zigZagPointList.values[i]=new ZigZagPoint{elliotIndex=indices[i],elliotLabel=indices[i].ToString(),subElliotLabel="",barTime=1000+i*3600,rate=prices[i]};
  wave.zigZagPointList.values[3].subElliotLabel="i";
  wave.point=wave.zigZagPointList.values[5];wave.point.subElliotLabel=sub;return wave;
 }
 static Elliot Frame(string label,int frame,Wave wave){return new Elliot{marketContext=new MarketContext{timeFrameLabel=label,timeFrame=frame},wave=wave};}
 static ElliotAll All(params Elliot[] frames){return new ElliotAll{elliotList=new ElliotList{values=frames}};}
 public static string Run(){
  var h1=Frame("H1",PERIOD_H1,Make(102));var selected=All(h1);
  h1.wave.point.subElliotIndex=5;h1.wave.point.subElliotLabel="v";
  Check(getH1SubwaveWarningBody(selected)=="","v not warned");
  h1.wave.point.subElliotIndex=7;h1.wave.point.subElliotLabel="vii";
  foreach(int tf in new[]{PERIOD_M1,PERIOD_M5,PERIOD_M15}){
   selected.marketContext.timeFrame=tf;
   Check(getH1SubwaveWarningBody(selected).Contains("▼3.vii\n  基準：v超"),"mail warning");
  }
  h1.wave.isUptrend=true;Check(getH1SubwaveWarningBody(selected).Contains("▲3.vii"),"uptrend");
  selected.marketContext.timeFrame=PERIOD_H1;
  Check(getH1SubwaveWarningBody(selected)=="" && getH1SubwaveWarningBody(All())=="","non-target and missing");
  var current=Frame("M5",5,Make(102));var higher=Frame("H1",60,Make(103));var all=All(current,higher);
  string original=higher.getText(true)+"\n"+current.getText(true)+"\n";
  string body=getElliotBody(all);
  Check(body.Contains("H1/BUY/FULL[original]\n  親：FE250.0% / 250.0p\nEMA200"),"higher uses its own parent immediately after wave line");
  Check(body.Contains("M5/BUY/FULL[original]\n  親：FE150.0% / 150.0p\nEMA200"),"current uses its own parent");
  Check(body.Replace("  親：FE250.0% / 250.0p\n","").Replace("  親：FE150.0% / 150.0p\n","")==original,"original full text, indicators, order and spacing preserved");
  Check(getAnalysisBody(all)=="LOSS\nMOVEMENT\nエリオット\n"+body+"\n","ordinary analysis body integrates parent rows");
  current.wave.point.subElliotLabel=null;higher.wave.point.subElliotLabel="";
  Check(getElliotBody(all)==original,"NULL and empty latest subwaves add no rows, even when older subwaves exist");
  Check(getParentWaveText(null)=="","missing Wave omitted");
  var missing=Make(102);missing.point=null;Check(getParentWaveText(missing)=="","missing latest point omitted");
  missing=Make(102);missing.zigZagPointList.values[2]=null;
  Check(getParentWaveText(missing)=="","missing parent interval omitted");
  var unknown=Make(102);unknown.zigZagPointList.values[1].rate=100;
  Check(getParentWaveText(unknown)=="FE? / 150.0p","zero comparison width keeps pips and unknown FE");
  var first=Make(102);Array.Resize(ref first.zigZagPointList.values,2);first.point=first.zigZagPointList.values[1];first.point.subElliotLabel="i";
  Check(getParentWaveText(first)=="FE— / 100.0p","parent 1 is FE-exempt");
  var even=Make(102);Array.Resize(ref even.zigZagPointList.values,3);even.point=even.zigZagPointList.values[2];even.point.subElliotLabel="a";
  Check(getParentWaveText(even)=="FE— / 50.0p","retracement F is not labeled FE");
  var fx=Make(1.12);double[] prices={1.1,1.11,1.105,1.11,1.108,1.12};
  for(int i=0;i<6;i++)fx.zigZagPointList.values[i].rate=prices[i];
  fx.marketContext.digits=5;fx.marketContext.pointSize=0.00001;
  Check(getParentWaveText(fx)=="FE150.0% / 150.0p","non-JPY pips conversion matches shared calculation");
  var source=All(Frame("H1",60,Make(102)));var judgment=All(Frame("H1",60,Make(103)));
  source.elliotList.values[0].buySellLabel="SELL";
  string correction=getCorrectionBody(source,judgment,60);
  string expected="COMMON\nMOVEMENT\n補正内容\nH1：SELL → BUY\n\n【補正後全体：判定・損切りに採用】\n"
   +getAnalysisBody(judgment,false)+"\n【補正前全体：比較用】\n"+getAnalysisBody(source,false);
  Check(correction==expected,"correction sections retain original flow");
  int split=correction.IndexOf("【補正前全体：比較用】",StringComparison.Ordinal);
  Check(correction.Substring(0,split).Contains("親：FE250.0%") && !correction.Substring(0,split).Contains("親：FE150.0%"),"corrected section uses corrected parent");
  Check(correction.Substring(split).Contains("親：FE150.0%") && !correction.Substring(split).Contains("親：FE250.0%"),"source section uses original parent");
  var before=All(Frame("H4",240,Make(102)),Frame("H1",60,Make(102)));
  var after=All(Frame("H4",240,Make(103)),Frame("H1",60,Make(103)));
  foreach(var frame in before.elliotList.values)frame.buySellLabel="SELL";
  after.secondCorrectionTimeFrame=60;
  Check(getCorrectionBody(before,after,240).Contains("H4：SELL → BUY\nH1：SELL → BUY\n\n"),"two corrections in order");
  Check(getElliotBody(null)=="" && getElliotBody(All())=="","empty analysis handled");
  var h4Source=All(Frame("H4",PERIOD_H4,Make(102)));
  var h4Corrected=All(Frame("H4",PERIOD_H4,Make(103)));
  string h4=getH4WaveStatisticsBody(h4Source);
  Check(h4.Contains("H4値幅統計") && h4.Contains("EXCLUDE") && h4.Contains("P90"),"H4 scope and P90");
  Check(h4.Contains("値幅 150.0p") && h4.Contains("参考P50 329.9p"),"H4 current parent uses parent3 statistics");
  Check(getH4WaveStatisticsBody(h4Corrected).Contains("値幅 250.0p"),"chosen correction has own range");
  Check(getH4WaveStatisticsBody(All()).Contains("値幅 —"),"no H4 does not use another timeframe");
  Check(h4.Contains("通知日時までの集計ではありません") && h4.Contains("予測・売買閾値ではありません"),"reference scope");
  Check(getH1WaveStatisticsBody("USDJPY").Contains("165.2") && !getH1WaveStatisticsBody("USDJPY").Contains("｜P90"),"legacy H1 mail preserved");
  var unknownSymbol=All();unknownSymbol.marketContext.symbolName="XAUUSD";
  Check(getH4WaveStatisticsBody(unknownSymbol).Contains("集計なし"),"unknown H4 symbol explicit");
  return "OK";
 }
}
''')
        self.assertIn("OK", run_csharp(program, "[MailFixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
