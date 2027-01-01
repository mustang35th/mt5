"""H1研究の集計とCSV末尾33列を既存のC#変換で検証する。"""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods, run_csharp, struct_fixture


class H1StudyStatisticsTests(unittest.TestCase):
    def test_query_rows_discard_partial_results_and_finalize(self):
        folder = ROOT / "Include/Mstng/Analysis"
        rows = (folder.parent / "Database/Core/SqliteQueryRows.mqh").read_text(encoding="utf-8-sig")
        runs = (folder / "ZigZagElliotSourceRunQuery.mqh").read_text(encoding="utf-8-sig")
        methods = extracted_methods(rows, ("readNext", "resize", "append", "finish"))
        methods += extracted_methods(runs, ("collectRuns", "appendRun"))
        methods = methods.replace("ZigZagElliotQueryRows.", "").replace("RunInfo", "Row")
        methods = methods.replace("Row[] from", "ref Row[] from").replace("bool fromHasRow", "ref bool fromHasRow")
        methods = methods.replace("resize(fromRows,", "resize(ref fromRows,")
        methods = methods.replace("ArrayResize(fromRows,", "ArrayResize(ref fromRows,")
        methods = methods.replace("fromRequest, fromInfos,", "fromRequest, ref fromInfos,")
        methods = methods.replace("(fromInfos,", "(ref fromInfos,").replace("info, hasRow,", "info, ref hasRow,")
        methods = methods.replace("Row info;", "Row info = new Row();")
        methods = methods.replace("int fromRequest, Row fromRow", "int fromRequest, ref Row fromRow")
        methods = methods.replace("readNext(fromRequest, info,", "readNext(fromRequest, ref info,")
        methods = methods.replace("DatabaseReadBind(fromRequest, fromRow)", "DatabaseReadBind(fromRequest, ref fromRow)")
        code = """
using System;
public struct Row { public int id; public void reset(){id=0;} }
public class Logger { public int errors; public void error(string name,string text){errors++;} }
public static class SqliteError {public static string lockDetail(int code){return "";}}
public class Query {
 const int ERR_DATABASE_NO_MORE_DATA=99;
 static int mode,reads,closed,last;
 static void ResetLastError(){last=0;}
 static int GetLastError(){return last;}
 static bool DatabaseReadBind(int request,ref Row row){
  if(row.id!=0 || last!=0)throw new Exception("reset");
  if(++reads==1){row.id=1;return true;}
  last=mode==1?5:ERR_DATABASE_NO_MORE_DATA;
  return false;
 }
 static void DatabaseFinalize(int request){if(request==17)closed++;}
 static string StringFormat(string format,int size){return format;}
 static bool isEligible(Row info){return mode!=2;}
 static int ArraySize(Row[] rows){return rows.Length;}
 static int ArrayResize(ref Row[] rows,int size,int reserve=0){
  if(mode==3 && size>0)return -1;
  Array.Resize(ref rows,size);return size;
 }
""" + methods + """
 public static string Run(){
  for(mode=0;mode<4;mode++){
   reads=closed=0;var log=new Logger();var rows=new Row[0];
   bool ok=collectRuns(17,ref rows,16,log,"test","invalid");
   if(ok!=(mode==0) || closed!=1 || rows.Length!=(ok?1:0) || log.errors!=(ok?0:1))
    throw new Exception("mode "+mode);
   if(ok && rows[0].id!=1)throw new Exception("row");
  }
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(code, "[Query]::Run()"))

    def test_profit_states_and_csv_availability(self):
        folder = ROOT / "Include/Mstng/Analysis"
        name = "ZigZagElliotH1StudyStatistics"
        stats = (folder / (name + ".mqh")).read_text(encoding="utf-8-sig")
        csv = (folder / (name + "Csv.mqh")).read_text(encoding="utf-8-sig")
        source = "using System;\n" + struct_fixture(stats, name, "reset", ("calculateCoverage",))
        source += "public class Report {\n"
        source += extracted_methods(stats, ("calculateProfit",)).replace("Summary fromSummary", name + " fromSummary")
        writer = extracted_methods(csv, ("appendHeader", "appendRow", "formatOptionalDouble"))
        writer = writer.replace("int fromIndex", "ref int fromIndex")
        source += writer.replace("(int)fromRow.isStatisticsAvailable", "Convert.ToInt32(fromRow.isStatisticsAvailable)")
        source += """
    static string IntegerToString(int value) { return value.ToString(); }
    static string StringFormat(string fmt,long value) { return value.ToString(); }
    static string DoubleToString(double value,int digits) {
        return value.ToString("F"+digits,System.Globalization.CultureInfo.InvariantCulture);
    }
    static void Check(bool ok,string label) { if(!ok)throw new Exception(label); }
    public static string Run() {
        string[] columns=new string[33], values=new string[33];
        int index=0;
        appendHeader(columns,ref index);
        Check(index==33 && columns[0]=="side_scope" && columns[32]=="average_entry_spread_pips","header");
        var row=new ZigZagElliotH1StudyStatistics();
        calculateProfit(row,0);
        index=0;
        appendRow(row,values,ref index);
        Check(index==33 && values[12]=="" && values[17]=="" && values[25]=="" &&
              values[26]=="NO_SAMPLE" && values[32]=="","empty sample");
        row.eligibleEntryCount=8;row.calculatedOutcomeCount=4;row.futureH1GapCount=1;
        row.calculateCoverage();
        calculateProfit(row,4);
        Check(row.profitFactorStatus=="NO_VARIATION" && row.isStatisticsAvailable,"all flat");
        row.winningCount=3;row.winningNetProfitSumPips=9;
        calculateProfit(row,4);
        Check(row.profitFactorStatus=="INFINITE_NO_LOSS","no losses");
        index=0;
        appendRow(row,values,ref index);
        Check(values[12]=="50.000000" && values[13]=="12.500000" && values[17]=="75.000000"
              && values[25]=="" && values[32]=="0.00000000","empty and measured zero");
        row.losingNetProfitAbsSumPips=2;
        calculateProfit(row,4);
        index=0;
        appendRow(row,values,ref index);
        Check(values[25]=="4.50000000" && values[26]=="AVAILABLE","ordinary");
        row.reset();
        Check(row.profitFactor==0 && row.winningCount==0 && !row.isStatisticsAvailable,"reset");
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(source, "[Report]::Run()"))

    def test_source_selection_and_h1_only_streams(self):
        folder = ROOT / "Include/Mstng/Analysis"
        src = (folder / "ZigZagElliotH1StudySource.mqh").read_text(encoding="utf-8-sig")
        inputs = (folder / "ZigZagElliotOutcomeInputs.mqh").read_text(encoding="utf-8-sig")
        methods = extracted_methods(src, ("selectRun", "loadStreams")) + extracted_methods(inputs, ("validate",))
        methods = methods.replace("ZigZagElliotH1Study", "").replace("SourceRunInfo", "RunInfo")
        methods = methods.replace("RunInfo runInfos[];", "RunInfo[] runInfos=null;")
        methods = methods.replace("RunInfo fromRunInfo", "ref RunInfo fromRunInfo")
        methods = methods.replace("findRuns(runInfos)", "findRuns(out runInfos)")
        methods = re.sub(r"fromRunInfo,\s+isFound", "ref fromRunInfo, out isFound", methods)
        methods = methods.replace("StreamKey[] fromStreams", "out StreamKey[] fromStreams")
        methods = methods.replace("findStreams(fromRunId, fromStreams)", "findStreams(fromRunId, out fromStreams)")
        source = """
using System;
public class RunInfo {
    public long runId; public string runUid="uid",status="COMPLETED";
    public void reset(){runId=0;}
}
public class StreamKey { public string symbolName="USDJPY";public int anchorTimeFrame=60; }
public class QueryService {
    public RunInfo[] runs=new RunInfo[0];public StreamKey[] keys=new StreamKey[0];
    public bool findRuns(out RunInfo[] output){output=runs;return true;}
    public bool findRun(long id,ref RunInfo result,out bool found){found=id==2;result.runId=id;return true;}
    public bool findStreams(long id,out StreamKey[] output){output=keys;return true;}
}
public class Logger { public void error(string name,string text){} public void info(string name,string text){} }
public class Study {
    const int PERIOD_H1=60;
    static int ArraySize(Array list){return list.Length;}
    static int StringCompare(string a,string b,bool sensitive){return String.Compare(a,b,!sensitive);}
    static string StringFormat(string fmt,params object[] args){return fmt;}
    static void Check(bool ok,string label){if(!ok)throw new Exception(label);}
""" + methods + """
    public static string Run(){
        var service=new QueryService();var info=new RunInfo();var log=new Logger();StreamKey[] streams;
        Check(!validate("SRC","src",0,log,"test") && !validate("a","b",-1,log,"test"),"input guard");
        Check(validate("a","b",0,log,"test"),"independent files");
        Check(!selectRun(service,0,ref info,false,log,"test"),"empty");
        service.runs=new RunInfo[]{new RunInfo{runId=5}};
        Check(selectRun(service,0,ref info,true,log,"test") && info.runId==5,"unique");
        service.runs=new RunInfo[]{new RunInfo(),new RunInfo()};
        Check(!selectRun(service,0,ref info,true,log,"test"),"ambiguous");
        Check(!selectRun(service,8,ref info,false,log,"test"),"missing ID");
        Check(selectRun(service,2,ref info,false,log,"test") && info.runId==2,"explicit");
        Check(!loadStreams(service,2,out streams,log,"test"),"no streams");
        service.keys=new StreamKey[]{new StreamKey(),new StreamKey{anchorTimeFrame=5}};
        Check(!loadStreams(service,2,out streams,log,"test"),"mixed");
        service.keys[1].anchorTimeFrame=PERIOD_H1;
        Check(loadStreams(service,2,out streams,log,"test") && streams.Length==2,"all H1");
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(source, "[Study]::Run()"))

    def test_episode_boundaries_and_alignment(self):
        folder = ROOT / "Include/Mstng/Analysis"
        rules = (folder / "ZigZagElliotH1StudyConditionRules.mqh").read_text(encoding="utf-8-sig")
        calc = (folder / "ZigZagElliotH1StudyOutcomeCalculator.mqh").read_text(encoding="utf-8-sig")
        direction = extracted_methods(calc, ("classifyFullAlignmentSide", "isConsecutiveMarketH1"))
        direction = re.sub(r"TimeToStruct\((\w+), (\w+)\)", r"TimeToStruct(\1, out \2)", direction)
        episode = extracted_methods(rules, ("isConditionRequiredTimeFramesComplete", "isConditionEmaAligned",
                                            "classifyConditionSide", "findStudyEpisodeEnd"))
        episode = episode.replace("int fromRuleIndex, string fromSide)", "int fromRuleIndex, ref string fromSide)")
        constants = "\n".join(re.findall(r"const int (?:studyFullAlignmentRule|conditionRuleCount) = \d+;", rules))
        code = """
using System;
public class ZigZagElliotH1StudyObservationRow {
 public long anchorBarTime;
 public int isRequiredTimeFramesComplete=1,isW1Available=1,isD1Available=1,isH4Available=1,isH1Available=1;
 public int w1IsBuy=1,d1IsBuy=1,h4IsBuy=1,h1IsBuy=1,h4IsEma200Buy=1,h4IsEma200Sell,h1IsEma200Buy=1,h1IsEma200Sell;
}
public class ZigZagElliotH1StudyOutcomeCalculator {
 struct MqlDateTime {public int day_of_week,hour,min,year,mon,day;}
 static bool TimeToStruct(long t,out MqlDateTime dt){
  var d=new DateTime(1970,1,1).AddSeconds(t);
  dt=new MqlDateTime{day_of_week=(int)d.DayOfWeek,hour=d.Hour,min=d.Minute,year=d.Year,mon=d.Month,day=d.Day};
  return true;
 }
""" + direction + """
}
public class Episodes {
""" + constants + """
 int ArraySize<T>(T[] a){return a.Length;}
""" + episode + """
 ZigZagElliotH1StudyObservationRow Row(int y,int m,int d,int h){
  return new ZigZagElliotH1StudyObservationRow{anchorBarTime=(long)(new DateTime(y,m,d,h,0,0)-new DateTime(1970,1,1)).TotalSeconds};
 }
 public string Run(){
  string side="";
  var rows=new[]{Row(2024,1,5,23),Row(2024,1,8,0),Row(2024,1,8,1),Row(2024,1,8,3)};
  for(int i=0;i<conditionRuleCount;i++){
   if(findStudyEpisodeEnd(rows,0,i,ref side)!=2||side!="BUY")throw new Exception("weekend or gap");
  }
  rows[2].h4IsEma200Buy=0;
  if(findStudyEpisodeEnd(rows,0,studyFullAlignmentRule,ref side)!=1||side!="BUY")throw new Exception("EMA");
  if(findStudyEpisodeEnd(rows,0,4,ref side)!=2)throw new Exception("H1 EMA only");
  rows[1].h1IsBuy=0;
  if(findStudyEpisodeEnd(rows,0,0,ref side)!=0||findStudyEpisodeEnd(rows,1,0,ref side)!=1||side!="SELL")
   throw new Exception("direction");
  rows[1].isW1Available=0;
  if(findStudyEpisodeEnd(rows,1,0,ref side)!=1||side!="")throw new Exception("missing");
  rows=new[]{Row(2024,12,24,23),Row(2024,12,26,0),Row(2024,12,31,23),Row(2025,1,2,0)};
  if(findStudyEpisodeEnd(rows,0,5,ref side)!=1||findStudyEpisodeEnd(rows,2,5,ref side)!=3)
   throw new Exception("holiday");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(code, "(New-Object Episodes).Run()"))

    def test_report_inputs_counts_and_run_identity(self):
        def source(name):
            path = ROOT / "Include/Mstng/Analysis" / ("ZigZagElliot" + name + ".mqh")
            return path.read_text(encoding="utf-8-sig")

        checks = extracted_methods(source("H1StudyConditionAggregation"), (
            "validateConditionCandidateCount", "validateConditionProcessedCount", "matchesConditionReferenceTotals"))
        checks += extracted_methods(source("ReportFileName"), ("isCsvFileName",))
        checks += extracted_methods(source("SourceRunQuery"), ("acceptRun",)).replace(
            "bool fromIsFound", "ref bool fromIsFound")
        constants = source("H1StudyConditionSource") + source("H1StudyReportAxis")
        code = """
using System;
public class RunInfo { public long runId; public void reset(){runId=0;} }
public class Logger { public int errors; public void error(string caller,string msg){errors++;} }
public class Validation {
 static int StringLen(string s){return s.Length;}
 static string StringSubstr(string s,int offset){return s.Substring(offset);}
 static int StringCompare(string a,string b,bool exact){return String.Compare(a,b,!exact);}
 static string StringFormat(string format,params object[] args){return format;}
 string getConditionRuleName(int index){return "test";}
 long getConditionReferenceCandidateCount(int rule,int confirmation){return 10*rule+confirmation;}
""" + "\n".join(re.findall(r"const (?:long conditionReference\w+|int studyHorizonCount) = \d+;", constants)) + checks + """
 public string Run(){
  var log=new Logger();var run=new RunInfo{runId=8};bool found=true;
  if(!isCsvFileName("x.CsV")||isCsvFileName(".csv")||isCsvFileName("x.csv.tmp"))throw new Exception("suffix");
  if(!validateConditionCandidateCount(true,2,1,21,log,"test")
    ||validateConditionCandidateCount(true,2,1,22,log,"test")
    ||!validateConditionCandidateCount(false,2,1,22,log,"test"))throw new Exception("reference");
  if(!matchesConditionReferenceTotals(604365)||matchesConditionReferenceTotals(604364)
    ||validateConditionProcessedCount(10,11,log,"test")||!validateConditionProcessedCount(10,10,log,"test"))
   throw new Exception("totals");
  if(acceptRun(9,run,true,ref found,log,"test","id")||found||run.runId!=0)throw new Exception("id");
  run.runId=9;
  if(acceptRun(9,run,false,ref found,log,"test","meta")||found||run.runId!=0)throw new Exception("metadata");
  run.runId=9;
  if(!acceptRun(9,run,true,ref found,log,"test","ok")||!found||run.runId!=9||log.errors!=4)
   throw new Exception("found");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(code, "(New-Object Validation).Run()"))
