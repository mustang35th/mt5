"""Verify frozen JPY pips, quote selection, legacy SQL and saved panel output."""

import ast
from contextlib import closing
import re
import sqlite3
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, extracted_methods, run_csharp

BASE = ROOT / "Include/Mstng"
DAO = (BASE / "Database/Dao/JpyPipConversionDao.mqh").read_text(encoding="utf-8-sig")


def conversion_fixture():
    from Common.test_elliot_panel import syntax
    source = (BASE / "Common/JpyPipConversion.mqh").read_text(encoding="utf-8-sig")
    fields = re.findall(r"^\s*(string|double|datetime)\s+(\w+);", source, re.M)
    result = "public class JpyPipConversion {\n" + "".join(
        "public " + ("long" if kind == "datetime" else kind) + " " + name + ";\n" for kind, name in fields)
    result += "const double EMPTY_VALUE=double.MaxValue;static bool MathIsValidNumber(double value) { return !double.IsNaN(value) && !double.IsInfinity(value); }\n"
    result += "public JpyPipConversion() { clear(); }\n"
    for name, signature in (("clear", "void clear()"), ("isValid", "bool isValid()"),
                            ("convert", "bool convert(double fromPips,ref double fromResult)")):
        result += "public " + signature + " {" + syntax(method(source.replace(") const", ")"), name)) + "}\n"
    return result + "}\n"


def projection_fixture():
    return ("public class JpyPipConversionDao {\n"
            "static int StringFind(string text,string part) { return text.IndexOf(part,StringComparison.Ordinal); }\n"
            "static int ArraySize<T>(T[] values) { return values.Length; }\n"
            + extracted_methods(DAO, ("projection",)) + "}\n")


def capture_methods():
    source = (BASE / "Util/JpyPipConversionCapture.mqh").read_text(encoding="utf-8-sig")
    capture = extracted_methods(source, ("capture", "tryBrokerSymbol", "trySymbol"))
    capture = capture.replace("MqlTick tick;", "MqlTick tick=new MqlTick();")
    capture = re.sub(r"\bbase\b", "baseCurrency", capture)
    fields = []

    def lift_array(match):
        fields.append(f"static {match[1]}[] {match[2]}=new {match[1]}[{match[3]}];")
        return ""

    capture = re.sub(r"static (string|ulong) (\w+)\[(\d+)\];", lift_array, capture)

    def lift_scalar(match):
        fields.append(match[0])
        return ""

    capture = re.sub(r"static (?:string|long|int) \w+ = [^;]+;", lift_scalar, capture)
    # extracted_methods already translates fixed arrays to C# declarations.
    # Keep their static lifetime by lifting the translated form as well.
    capture = re.sub(r"static (?:string|ulong)\[\] \w+ = new (?:string|ulong)\[\d+\];", lift_scalar, capture)
    return "\n".join(fields) + "\n" + capture


def panel_jpy_fixture():
    from Common.test_elliot_panel import syntax
    source = (BASE / "Draw/Panel/Adapter/ElliotPanelJpyAdapter.mqh").read_text(encoding="utf-8-sig")
    body = syntax(method(source, "apply")).replace(", converted)", ", ref converted)")
    return "public class ElliotPanelJpyAdapter : MqlApi { public static void apply(JpyPipConversion fromConversion,ElliotPanelData fromData,bool fromSaved=true) {" + body + "}}\n"


def migration_columns():
    body = method(DAO, "migrate")
    arrays = []
    for name in ("names", "types"):
        block = re.search(r"string " + name + r"\[\]\s*=\s*\{([^}]+)\}", body)[1]
        arrays.append([ast.literal_eval(value) for value in re.findall(r'"[^"]*"', block)])
    return list(zip(*arrays))


class JpyPipConversionTests(unittest.TestCase):
    def test_live_capture_is_bound_to_analysis_not_panel_redraw(self):
        source = (BASE / "Indicator/ZigZagElliot/ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        controller = source
        source = (BASE / "Indicator/ZigZagElliot/Analysis/ElliotAnalysisExecutor.mqh").read_text(encoding="utf-8-sig")
        execute = method(source, "analyzeAndDrawUpdate")
        capture = "JpyPipConversionCapture::capture"
        draw = (BASE / "Indicator/ZigZagElliot/Chart/ElliotAnalysisDrawController.mqh").read_text(encoding="utf-8-sig")
        self.assertEqual((controller + source + draw).count(capture), 1)
        analysis = method(source, "runWaveAnalysis")
        self.assertIn("ElliotAnalysisDrawController::drawAnalyzedWaves(", method(source, "drawAnalyzedWaves"))
        drawing = method(draw, "drawAnalyzedWaves")
        self.assertLess(analysis.index("this.liveJpyConversion.clear()"), analysis.index("this.analysisController.analyze("))
        self.assertLess(execute.index("this.runWaveAnalysis("), execute.index("if (!analysisSucceeded)"))
        self.assertLess(execute.index("if (!analysisSucceeded)"), execute.index("this.drawAnalyzedWaves("))
        self.assertLess(execute.index("if (analysisEndBarTime == 0)"), execute.index("this.drawAnalyzedWaves("))
        self.assertLess(drawing.index(capture), drawing.index("fromChart.drawAll("))
        self.assertIn("this.liveJpyConversion.clear()", method(controller, "destroy"))
        redraw = method(draw, "updateElliotPanelLive")
        self.assertIn("ZigZagElliotLivePanelController::update", redraw)
        self.assertIn("this.marketContext.timeFrame, this.liveJpyConversion)", method(source, "completeAnalysisDraw"))
        self.assertIn("fromTimeFrame, fromConversion)", redraw)
        panel = (BASE / "Indicator/ZigZagElliot/Panel/ZigZagElliotLivePanelController.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("fromConfig, fromTimeFrame, fromConversion, data", method(panel, "update"))
        self.assertNotIn(capture, panel)
        self.assertNotIn(capture, redraw)
        builder = (BASE / "Indicator/ZigZagElliot/Panel/ZigZagElliotLivePanelBuilder.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("ElliotPanelJpyAdapter::apply(fromConversion, fromData, false)", method(builder, "build"))
        self.assertNotIn(capture, builder)

    def test_quote_capture_and_frozen_conversion(self):
        capture = capture_methods()
        adapted = "using System;using System.Collections.Generic;\n" + conversion_fixture() + r'''
public class RateUtil { public static double pipsToPrice(double amount,string symbol) { return symbol=="USDJPY" ? 0.01 : 0.0001; } }
public class MqlTick { public long time;public double bid,ask; }
public class JpyPipConversionCapture {
    const int SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2,ACCOUNT_SERVER=3,ACCOUNT_LOGIN=4;
    const double EMPTY_VALUE=double.MaxValue;
    public static long now=100;
    public class Quote { public string symbol,baseCurrency,quoteCurrency;public long time=99;public double bid=150,ask=151; }
    public static List<Quote> quotes=new List<Quote>();
    static long TimeCurrent() { return now; }
    static string AccountInfoString(int property) { return "Fixture"; }
    static long AccountInfoInteger(int property) { return 1; }
    static ulong GetTickCount64() { return 1000; }
    static int ArraySize<T>(T[] values) { return values.Length; }
    static bool MathIsValidNumber(double value) { return !double.IsNaN(value) && !double.IsInfinity(value); }
    static string SymbolInfoString(string symbol,int property) {
        if(symbol=="EURUSD") return property==1 ? "EUR" : "USD";
        if(symbol=="USDJPY") return property==1 ? "USD" : "JPY";
        foreach(var quote in quotes) if(quote.symbol==symbol) return property==1 ? quote.baseCurrency : quote.quoteCurrency;
        return "";
    }
    static bool SymbolSelect(string symbol,bool selected) { return true; }
    static int SymbolsTotal(bool selected) { return quotes.Count; }
    static string SymbolName(int index,bool selected) { return quotes[index].symbol; }
    static bool SymbolInfoTick(string symbol,MqlTick tick) {
        foreach(var quote in quotes) if(quote.symbol==symbol) { tick.time=quote.time;tick.bid=quote.bid;tick.ask=quote.ask;return true; }
        return false;
    }
''' + capture + r'''
    static void Check(bool value,string message) { if(!value) throw new Exception(message); }
    public static string Run() {
        var value=new JpyPipConversion();double result=0;
        Check(!value.convert(20,ref result),"legacy missing rate is not zero");
        capture("USDJPY",value);Check(value.convert(20,ref result) && result==20 && value.status=="IDENTITY","JPY identity");
        quotes.Add(new Quote{symbol="USDJPY",baseCurrency="USD",quoteCurrency="JPY"});
        capture("EURUSD",value);Check(value.convert(20,ref result) && Math.Abs(result-30)<1e-9 && value.rateTime==99,"direct Bid");
        quotes[0].bid=155;now=200;Check(value.convert(20,ref result) && Math.Abs(result-30)<1e-9,"saved conversion does not consult current quote");
        Check(value.convert(-20,ref result) && result<0 && value.convert(0,ref result) && result==0,"sign and zero retained");
        Check(!value.convert(double.NaN,ref result) && !value.convert(double.MaxValue,ref result),"invalid pips rejected");
        quotes.Clear();quotes.Add(new Quote{symbol="JPYUSD.x",baseCurrency="JPY",quoteCurrency="USD",bid=0.006,ask=0.005});
        capture("EURUSD",value);Check(value.rate==200 && value.status=="INVERSE_ASK" && value.symbolName=="JPYUSD.x","inverse Ask with suffix");
        quotes[0].time=201;capture("EURUSD",value);Check(value.status=="UNAVAILABLE" && !value.isValid(),"future quote rejected");
        quotes[0].time=199;quotes[0].ask=0;capture("EURUSD",value);Check(!value.isValid(),"zero quote rejected");
        quotes.Clear();capture("EURUSD",value);Check(value.status=="UNAVAILABLE" && value.capturedTime==200,"missing quote stays explicit");
        return "PASS capture and conversion";
    }
}
'''
        self.assertIn("PASS capture and conversion", run_csharp(adapted, "[JpyPipConversionCapture]::Run()\n"))

    def test_symbol_cache_reuses_search_but_not_quotes(self):
        adapted = "using System;using System.Collections.Generic;\n" + conversion_fixture() + r'''
public class RateUtil {public static double pipsToPrice(double value,string symbol){return 0.0001;}}
public class MqlTick {public long time;public double bid,ask;}
public class Fixture {
 const int SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2,ACCOUNT_SERVER=3,ACCOUNT_LOGIN=4;
 const double EMPTY_VALUE=double.MaxValue;
 static string server="BrokerA";static long login=1,now=1000;static ulong ticks=100;
 static int searches,tickReads;
 public class Quote {public string symbol,baseCurrency,quoteCurrency;public double bid=150,ask=151;public long time=999;public bool selectable=true;}
 static List<Quote> quotes=new List<Quote>();
 static long TimeCurrent(){return now;}static ulong GetTickCount64(){return ticks;}
 static string AccountInfoString(int property){return server;}static long AccountInfoInteger(int property){return login;}
 static int ArraySize<T>(T[] values){return values.Length;}
 static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 static string SymbolInfoString(string symbol,int property){
  if(symbol.StartsWith("SRC:"))return property==1?"EUR":symbol.Substring(4);
  foreach(var item in quotes)if(item.symbol==symbol)return property==1?item.baseCurrency:item.quoteCurrency;
  return "";
 }
 static bool SymbolSelect(string symbol,bool selected){foreach(var item in quotes)if(item.symbol==symbol)return item.selectable;return false;}
 static int SymbolsTotal(bool selected){return quotes.Count;}
 static string SymbolName(int index,bool selected){searches++;return quotes[index].symbol;}
 static bool SymbolInfoTick(string symbol,MqlTick tick){
  tickReads++;foreach(var item in quotes)if(item.symbol==symbol){tick.time=item.time;tick.bid=item.bid;tick.ask=item.ask;return true;}return false;
 }
 static void Check(bool value,string message){if(!value)throw new Exception(message);}
 public static string Run(){
  var result=new JpyPipConversion();
  quotes.Add(new Quote{symbol="EURGBP.x",baseCurrency="EUR",quoteCurrency="GBP"});
  var direct=new Quote{symbol="USDJPY.x",baseCurrency="USD",quoteCurrency="JPY"};quotes.Add(direct);
  capture("SRC:USD",result);Check(result.symbolName==direct.symbol && searches==2,"first suffix search");
  int previous=searches,reads=tickReads;direct.bid=155;direct.time=1000;now=1001;
  capture("SRC:USD",result);Check(searches==previous && tickReads==reads+1 && result.rate==155 && result.rateTime==1000 && result.capturedTime==1001,"cached symbol with fresh quote");
  ticks+=60000;capture("SRC:USD",result);Check(searches==previous+2,"periodic refresh");
  previous=searches;login++;capture("SRC:USD",result);Check(searches==previous+2,"account change");
  previous=searches;server="BrokerB";capture("SRC:USD",result);Check(searches==previous+2,"server change");
  quotes.Add(new Quote{symbol="JPYUSD.x",baseCurrency="JPY",quoteCurrency="USD",ask=0.005});
  previous=searches;capture("SRC:USD",result);Check(searches==previous+2,"symbol count change");
  direct.selectable=false;previous=searches;capture("SRC:USD",result);
  Check(searches==previous+3 && result.status=="INVERSE_ASK" && result.rate==200,"failed cached symbol triggers fallback");
  previous=searches;quotes[2].ask=0.004;capture("SRC:USD",result);Check(searches==previous && result.rate==250,"inverse cache uses current Ask");
  quotes[2].time=now+1;capture("SRC:USD",result);Check(result.status=="UNAVAILABLE" && !result.isValid(),"future quote never reused");
  quotes[2].time=now;quotes[2].ask=0;capture("SRC:USD",result);Check(!result.isValid(),"zero quote rejected after failure");
  quotes[2].ask=0.005;capture("SRC:USD",result);Check(result.isValid(),"missing result not cached");
  var standard=new Quote{symbol="USDJPY",baseCurrency="USD",quoteCurrency="JPY",bid=160};quotes.Add(standard);
  previous=searches;capture("SRC:USD",result);Check(result.symbolName=="USDJPY" && result.rate==160 && searches==previous,"standard name remains first choice");
  quotes.Clear();quotes.Add(new Quote{symbol="CADJPY.x",baseCurrency="CAD",quoteCurrency="JPY"});
  capture("SRC:CAD",result);previous=searches;capture("SRC:USD",result);Check(!result.isValid() && searches>previous,"currencies not mixed");
  quotes[0]=new Quote{symbol="USDMXN.x",baseCurrency="USD",quoteCurrency="MXN"};
  capture("SRC:CAD",result);Check(!result.isValid(),"same-count replacement with mismatched attributes rejected");
  quotes.Clear();for(int i=0;i<17;i++)quotes.Add(new Quote{symbol="Q"+i+"JPY.x",baseCurrency="Q"+i,quoteCurrency="JPY"});
  for(int i=0;i<17;i++)capture("SRC:Q"+i,result);
  previous=searches;capture("SRC:Q0",result);Check(searches>previous && result.isValid(),"bounded cache evicts oldest slot");
  return "PASS symbol cache";
 }
'''
        self.assertIn("PASS symbol cache", run_csharp(adapted + capture_methods() + "}", "[Fixture]::Run()"))

    def test_migration_preserves_old_rows_and_saved_rate_is_write_once(self):
        for table in ("zigzag_elliot_alerts", "zigzag_elliot_observations"):
            with self.subTest(table=table), closing(sqlite3.connect(":memory:")) as db, db:
                db.execute(f"CREATE TABLE {table}(id INTEGER PRIMARY KEY,payload TEXT)")
                db.execute(f"INSERT INTO {table} VALUES(1,'old')")
                db.execute("SAVEPOINT jpy_conversion_schema")
                for name, kind in migration_columns():
                    db.execute(f"ALTER TABLE {table} ADD COLUMN {name} {kind}")
                db.execute("RELEASE jpy_conversion_schema")
                self.assertEqual(db.execute(f"SELECT payload,jpy_conversion_status FROM {table}").fetchone(), ("old", None))
                db.execute(f"INSERT INTO {table}(id,payload) VALUES(2,'new')")
                body = method(DAO, "save")
                expression = body[body.index("string sql ="):body.index("int request =")]
                parts = re.findall(r'"(?:[^"\\]|\\.)*"|\bfromTable\b', expression)
                sql = "".join(table if part == "fromTable" else ast.literal_eval(part) for part in parts)
                values = ("DIRECT_BID", 150, 0.0001, 99, 100, "USDJPY", 2)
                db.execute(sql, values)
                db.execute(sql, ("DIRECT_BID", 155, 0.0001, 199, 200, "USDJPY", 2))
                self.assertEqual(db.execute(f"SELECT jpy_conversion_rate FROM {table} WHERE id=2").fetchone()[0], 150)

    def test_saved_panel_uses_same_rate_for_all_frames_and_marks_missing(self):
        from Common.test_elliot_panel import API, panel_data_fixture, table_fixture
        adapted = ("using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
                   + API + table_fixture() + panel_data_fixture() + conversion_fixture() + panel_jpy_fixture() + r'''
public class JpyPanelTest : MqlApi {
    static void Check(bool value,string message) { if(!value) throw new Exception(message); }
    public static string Run() {
        var data=new ElliotPanelData();data.rowCount=2;
        data.frames[0].row.hasPointPipsDiff=true;data.frames[0].row.pointPipsDiff=20;
        data.frames[1].row.hasPointPipsDiff=true;data.frames[1].row.pointPipsDiff=-10;
        var rate=new JpyPipConversion{status="DIRECT_BID",rate=150,pipSize=0.0001,rateTime=99,capturedTime=100,symbolName="USDJPY"};
        ElliotPanelJpyAdapter.apply(rate,data);
        Check(data.frames[0].jpyPipsText=="30.0 pips" && data.frames[1].jpyPipsText=="-15.0 pips","same frozen rate for both frames");
        Check(data.frames[0].jpyPipsTooltip.Contains("USDJPY Bid") && data.frames[0].jpyPipsTooltip.Contains("150.00000000"),"source and rate explained");
        Check(data.frames[0].jpyPipsTooltip.Contains("保存時換算"),"saved mode labeled");
        ElliotPanelJpyAdapter.apply(rate,data,false);
        Check(data.frames[0].jpyPipsText=="30.0 pips" && data.frames[1].jpyPipsText=="-15.0 pips","live mode shares the same rate across frames");
        Check(data.frames[0].jpyPipsTooltip.Contains("現在換算（分析更新時）") && data.frames[0].jpyPipsTooltip.Contains("現在取得 SRV") && !data.frames[0].jpyPipsTooltip.Contains("保存取得"),"live tooltip identifies capture mode");
        rate.rate=160;ElliotPanelJpyAdapter.apply(rate,data,false);
        Check(data.frames[0].jpyPipsText=="32.0 pips","new capture updates conversion");
        rate.clear();ElliotPanelJpyAdapter.apply(rate,data,false);
        Check(data.frames[0].jpyPipsText=="—" && data.frames[0].jpyPipsTooltip.Contains("現在レート未取得"),"live missing value clears prior conversion");
        rate.status="UNAVAILABLE";ElliotPanelJpyAdapter.apply(rate,data,false);
        Check(data.frames[0].jpyPipsTooltip.Contains("現在レート取得不可"),"live failure explained");
        rate.clear();ElliotPanelJpyAdapter.apply(rate,data);
        Check(data.frames[0].jpyPipsText=="—" && data.frames[0].jpyPipsTooltip.Contains("未記録"),"old records remain missing");
        rate.status="UNAVAILABLE";ElliotPanelJpyAdapter.apply(rate,data);
        Check(data.frames[0].jpyPipsTooltip.Contains("取得不可"),"failure differs from old data");
        return "PASS saved JPY panel";
    }
}
''')
        self.assertIn("PASS saved JPY panel", run_csharp(adapted, "[JpyPanelTest]::Run()\n"))


if __name__ == "__main__":
    unittest.main()
