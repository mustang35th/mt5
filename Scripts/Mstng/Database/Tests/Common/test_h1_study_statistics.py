"""H1研究の集計とCSV末尾33列を既存のC#変換で検証する。"""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods, run_csharp, struct_fixture


class H1StudyStatisticsTests(unittest.TestCase):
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
