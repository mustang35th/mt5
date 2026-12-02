"""Exercise production H1 warning decisions, frozen storage and panel rendering."""
import ast
import re
import sqlite3
import unittest

from test_jpy_pip_conversion import BASE, conversion_fixture
from test_m5_observation_history_reader import method, extracted_methods, run_csharp
import test_elliot_panel as panel_tests
from test_elliot_panel import syntax, PANEL_SETUP, run_panel_csharp


def warning_fixture():
    source = (BASE / "Common/H1RangeWarning.mqh").read_text(encoding="utf-8-sig")
    fields = re.findall(r"^\s*(string|double|int|bool)\s+(\w+);", source, re.M)
    result = "public class H1RangeWarning {public JpyPipConversion conversion=new JpyPipConversion();\n"
    result += "".join(f"public {kind} {name};\n" for kind, name in fields)
    result += "const double EMPTY_VALUE=double.MaxValue;static bool MathIsValidNumber(double v){return !double.IsNaN(v)&&!double.IsInfinity(v);}\n"
    result += "static string DoubleToString(double v,int n){return v.ToString(\"F\"+n,CultureInfo.InvariantCulture);}\n"
    result += "public H1RangeWarning(){clear();}\n"
    for name, kind in (("clear", "void"), ("evaluate", "void"), ("flag", "int"), ("text", "string")):
        body = syntax(method(source.replace(") const", ")"), name))
        body = body.replace("this.pips, this.jpyPips)", "this.pips, ref this.jpyPips)")
        body = body.replace("this.conversion.clear();", "this.conversion=new JpyPipConversion();")
        result += f"public {kind} {name}() {{"+body+"}\n"
    return result+"}\n"


def warning_adapter_fixture():
    source = (BASE / "Draw/ElliotPanelH1RangeWarningAdapter.mqh").read_text(encoding="utf-8-sig")
    return "public class ElliotPanelH1RangeWarningAdapter : MqlApi {public static void apply(H1RangeWarning fromWarning,bool fromSaved,bool fromOriginalComparison,ElliotPanelData fromData){"+syntax(method(source, "apply"))+"}}\n"


class H1RangeWarningTests(unittest.TestCase):
    def test_directions_threshold_missing_data_and_adopted_wave(self):
        analyzer = (BASE / "Elliot/H1RangeWarningAnalyzer.mqh").read_text(encoding="utf-8-sig")
        body = syntax(method(analyzer, "build"))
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
        source = "using System;using System.Globalization;\n"+conversion_fixture()+warning_fixture()+r'''
public class Context {public int timeFrame=16385;public string symbolName="USDJPY";}
public class ZigZagPoint {public double pipsDiff=100;}
public class Points {public int count=2;public int Total(){return count;}}
public class Wave {public bool isUptrend=true;public Points zigZagPointList=new Points();public ZigZagPoint point=new ZigZagPoint();public ZigZagPoint getLatestPoint(){return point;}}
public class Elliot {public bool isBuy=true;public Context marketContext=new Context();public Wave wave=new Wave();public Wave getLatestWave(){return wave;}}
public class ElliotAll {public H1RangeWarning h1RangeWarning=new H1RangeWarning();public bool isAnalysisSucceeded=true;public Context marketContext=new Context();public Elliot elliotCurrent=new Elliot(),h1=new Elliot();public Elliot getElliot(int frame){return h1;}}
public class Analyzer {
 const int PERIOD_H1=16385;const double EMPTY_VALUE=double.MaxValue;
 static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}
 static double MathAbs(double value){return Math.Abs(value);}
 public static void build(ElliotAll fromAnalysis,bool fromEnabled,double fromThreshold,bool fromIsBuy,JpyPipConversion fromConversion,H1RangeWarning fromResult){
'''+body+r'''}
 public static string decorate(ElliotAll fromSource,ElliotAll selectedAnalysis,string body){
'''+mail_block+r'''return body;}
}
public class Strategy {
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
        controller = (BASE / "Indicator/ZigZagElliot/Mtf3In3AlertController.mqh").read_text(encoding="utf-8-sig")
        mail = (BASE / "Mail/Mail.mqh").read_text(encoding="utf-8-sig")
        analyze = method(base, "analyze")
        self.assertLess(analyze.index("this.setEntry();"), analyze.index("this.prepareAlertNotification();"))
        self.assertLess(analyze.index("this.prepareAlertNotification();"), analyze.index("if (this.isDrawArrow)"))
        self.assertRegex(analyze, r"if \(this.isAlert\)\s*\{\s*this.prepareAlertNotification\(\);")
        self.assertEqual(analyze.count("this.prepareAlertNotification();"), 1)
        self.assertIn("this.h1RangeWarningPreparationEnabled = false;", method(strategy, "initialize"))
        self.assertIn("setH1RangeWarningPreparationEnabled(true)", method(controller, "initialize"))
        execute = method(controller.replace("M1EntryBackgroundResult execute(", "bool execute("), "execute")
        self.assertLess(execute.index("h1RangeWarning.clear()"), execute.index(".analyze("))
        self.assertLess(execute.index("JpyPipConversionCapture::capture"), execute.index(".analyze("))
        self.assertIn("fromElliotAll.h1RangeWarning, this.databaseRun, this.databaseContext", execute)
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
        with sqlite3.connect(":memory:") as db:
            db.execute("PRAGMA foreign_keys=ON")
            db.execute("CREATE TABLE zigzag_elliot_alerts(id INTEGER PRIMARY KEY)")
            db.execute("INSERT INTO zigzag_elliot_alerts VALUES(1)")
            db.execute(sql("createTable"));db.execute(sql("createTable"));db.commit()
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_warnings").fetchone()[0], 0)

            values = (1,"WARN",1,1,100,1,1,1,130,1,130)
            db.execute(sql("save"), values);db.rollback()
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_warnings").fetchone()[0], 0)
            db.execute(sql("save"), values);db.commit()
            self.assertEqual(db.execute("SELECT status,is_warning,h1_jpy_pips FROM zigzag_elliot_alert_h1_range_warnings").fetchone(), ("WARN",1,130))
            with self.assertRaises(sqlite3.IntegrityError):
                db.execute(sql("save"), values)
            db.execute("DELETE FROM zigzag_elliot_alerts WHERE id=1")
            self.assertEqual(db.execute("SELECT COUNT(*) FROM zigzag_elliot_alert_h1_range_warnings").fetchone()[0], 0)

    def test_dao_reads_frozen_results_and_rejects_inconsistent_rows(self):
        dao = (BASE / "Database/Dao/H1RangeWarningDao.mqh").read_text(encoding="utf-8-sig")
        body = syntax(method(dao, "load"))
        body = re.sub(r'"\s*\n\s*"', '" + "', body)
        body = re.sub(r"DatabaseColumn(Integer|Text|Double)\(request, (\d+), ([\w.]+)\)",
                      r"DatabaseColumn\1(request, \2, ref \3)", body)
        source = "using System;using System.Globalization;\n"+conversion_fixture()+warning_fixture()+r'''
public class Fixture {
 const int INVALID_HANDLE=-1,ERR_DATABASE_NO_MORE_DATA=501;bool exists=true,bindFails,readFails;
 object[] row;int error;
 int DatabasePrepare(int db,string sql){return sql.Contains("sqlite_master") ? 1 : 2;}
 bool DatabaseBind(int request,int index,long value){return !bindFails;}
 bool DatabaseRead(int request){
  if(readFails){error=999;return false;}if(request==1)return true;
  if(row!=null)return true;error=ERR_DATABASE_NO_MORE_DATA;return false;
 }
 bool DatabaseColumnInteger(int request,int column,ref int value){value=request==1 ? (exists ? 1 : 0) : Convert.ToInt32(row[column]);return true;}
 bool DatabaseColumnText(int request,int column,ref string value){value=(string)row[column];return true;}
 bool DatabaseColumnDouble(int request,int column,ref double value){value=Convert.ToDouble(row[column]);return true;}
 void DatabaseFinalize(int request){}void ResetLastError(){error=0;}int GetLastError(){return error;}
 bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}double MathAbs(double value){return Math.Abs(value);}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 bool load(int fromDatabase,long fromAlertId,JpyPipConversion fromConversion,H1RangeWarning fromValue){
'''+body+r'''}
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
  row[0]=2;Check(!load(1,1,rate,result),"unknown version rejected");row[0]=1;
  rate.status="UNAVAILABLE";row=new object[]{1,"UNKNOWN",-1,1,100.0,1,1,1,130.0,0,0.0};
  Check(load(1,1,rate,result)&&result.status=="UNKNOWN"&&!result.hasJpyPips,"missing quote remains unknown");
  row=new object[]{1,"OFF",0,0,100.0,1,1,1,130.0,0,0.0};
  Check(load(1,1,rate,result)&&result.status=="OFF","disabled retained");
  bindFails=true;Check(!load(1,1,rate,result),"bind failure");bindFails=false;
  readFails=true;Check(!load(1,1,rate,result),"read error not confused with legacy");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
