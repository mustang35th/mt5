"""Exercise production history-range branches with a simulated MT5 series API.

Only MQL syntax and platform calls are adapted to C#. No broker download or
indicator calculation is performed. Probe CSV/order checks are source contracts.
"""
from pathlib import Path
import re
import sys
import unittest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Database/Tests"))
from Common.test_m5_observation_history_reader import method, run_csharp

DIRECTORY = ROOT / "Include/Mstng/Elliot/Analysis"


def production():
    source = (DIRECTORY / "ElliotHistoryRangePreparation.mqh").read_text(encoding="utf-8-sig")
    result = "public class Preparation : Api {\n"
    signatures = {
        "tryPrepare": "public static bool tryPrepare(MarketContext fromContext, long fromStart, long fromEnd, int fromMaxBars, ref int toRequiredBars, ref string toStatus, ref int toError)",
        "isRetryable": "public static bool isRetryable(string fromStatus)",
        "classifyCopyFailure": "static string classifyCopyFailure(int fromError)",
    }
    for name, signature in signatures.items():
        body = method(source, name).replace("datetime", "long")
        body = re.sub(r"MqlRates (\w+)\[(\d*)\];", lambda match:
                      f"MqlRates[] {match[1]} = new MqlRates[{match[2] or '0'}];", body)
        body = re.sub(r", (startRate|endRate|rates)\);", r", ref \1);", body)
        body = body.replace("!SeriesInfoInteger", "0 == SeriesInfoInteger")
        # C# forbids reusing a child-scope variable name in its parent scope.
        if name == "tryPrepare":
            offset = body.index("MqlRates[] rates")
            body = body[:offset] + re.sub(r"\bcopied\b", "rangeCopied", body[offset:])
        result += signature + " {" + body + "}\n"
    return result + "}\n"


API = r'''
using System;
using System.Collections.Generic;
public class MarketContext { public string symbolName="USDJPY"; public int timeFrame=15; }
public struct MqlRates { public long time; }
public class Api {
    public const int PERIOD_CURRENT=0, PERIOD_MN1=49153, SERIES_FIRSTDATE=1,
        SERIES_SERVER_FIRSTDATE=2, SERIES_LASTBAR_DATE=3, SERIES_SYNCHRONIZED=4,
        TERMINAL_MAXBARS=5, ERR_HISTORY_BARS_LIMIT=4404, ERR_HISTORY_NOT_FOUND=4401,
        ERR_HISTORY_TIMEOUT=4403;
    public static long first, server, latest, sync, limit, oldestRate, newestRate;
    public static int shift, bars, copied, copyError, lastError, startResult;
    public static bool startLoads, shiftChanges;
    public static int shifts;
    public static List<string> calls=new List<string>();
    public static void Reset() {
        first=900;server=0;latest=1900;sync=1;limit=100000;oldestRate=900;newestRate=1900;
        shift=10;bars=11;copied=-2;copyError=0;lastError=0;startResult=1;
        startLoads=true;shiftChanges=false;shifts=0;calls.Clear();
    }
    public static int PeriodSeconds(int frame) { return frame*60; }
    public static long SeriesInfoInteger(string symbol,int frame,int prop) {
        if(prop==SERIES_FIRSTDATE) return first;
        if(prop==SERIES_SERVER_FIRSTDATE) return server;
        if(prop==SERIES_LASTBAR_DATE) return latest;
        return sync;
    }
    public static long TerminalInfoInteger(int prop) { return limit; }
    public static int Bars(string symbol,int frame) { return bars; }
    public static void ResetLastError() { lastError=0; }
    public static int GetLastError() { return lastError; }
    public static void ArraySetAsSeries(MqlRates[] rates,bool value) {}
    public static int iBarShift(string symbol,int frame,long time,bool exact) {
        shifts++;return shiftChanges && shifts>1 ? shift+1 : shift;
    }
    public static int CopyRates(string symbol,int frame,long time,int count,ref MqlRates[] rates) {
        calls.Add("start:"+time);lastError=copyError;
        if(startResult==1 && startLoads) first=900;
        return startResult;
    }
    public static int CopyRates(string symbol,int frame,int pos,int count,ref MqlRates[] rates) {
        calls.Add("bars:"+count);lastError=copyError;
        int total=copied==-2 ? count : copied;
        rates=new MqlRates[Math.Max(total,0)];
        if(total>0) { rates[total-1].time=oldestRate;rates[0].time=newestRate; }
        return total;
    }
}
public class Fixture : Api {
    static int required,error,checks;
    static string status;
    static MarketContext context=new MarketContext();
    static bool Prepare(int max=500000,long start=1000,long end=2000) {
        return Preparation.tryPrepare(context,start,end,max,ref required,ref status,ref error);
    }
    static void Check(bool condition,string message) { checks++;if(!condition) throw new Exception(message+" status="+status); }
'''


class HistoryRangeTests(unittest.TestCase):
    def execute(self, body):
        source = API + "public static string Run() { Reset();\n" + body
        source += '\nreturn "PASS "+checks; } }\n' + production()
        self.assertRegex(run_csharp(source, "[Fixture]::Run()\n"), r"PASS \d+")

    def test_loaded_range_and_async_start_request(self):
        self.execute('''
        Check(Prepare() && status=="READY" && required==11,"include origin bar");
        Check(calls.Count==1 && calls[0]=="bars:11","no redundant start request");
        Reset();first=1500;startResult=-1;copyError=4403;
        Check(!Prepare() && status=="HISTORY_PENDING" && error==4403,"timeout remains retryable");
        Check(Preparation.isRetryable(status),"retry pending");
        startResult=1;copyError=0;
        Check(Prepare() && calls.Contains("start:1000"),"request missing origin then recover");
        ''')

    def test_limits_and_server_range_are_not_analysis_failures(self):
        self.execute('''
        first=1500;server=1200;
        Check(!Prepare() && status=="SERVER_RANGE" && calls.Count==0,"server excludes required origin");
        Reset();first=1500;bars=100000;
        Check(!Prepare() && status=="TERMINAL_BAR_LIMIT" && calls.Count==0,"loaded limit excludes origin");
        Reset();limit=10;
        Check(!Prepare() && status=="TERMINAL_BAR_LIMIT","count exceeds terminal cap");
        Reset();Check(!Prepare(10) && status=="BAR_BUDGET" && calls.Count==0,"tool allocation cap");
        Check(!Preparation.isRetryable(status),"do not retry cap");
        Reset();first=1500;startResult=-1;copyError=4404;
        Check(!Prepare() && status=="TERMINAL_BAR_LIMIT" && error==4404,"platform limit error");
        ''')

    def test_partial_copy_sync_and_shift_failures(self):
        self.execute('''
        copied=5;
        Check(!Prepare() && status=="HISTORY_PARTIAL" && Preparation.isRetryable(status),"partial is not ready");
        Reset();sync=0;
        Check(!Prepare() && status=="HISTORY_PENDING" && calls[0]=="bars:1","request latest when not synchronized");
        Reset();shift=-1;
        Check(!Prepare() && status=="HISTORY_PENDING" && required==0 && calls.Count==0,"negative lookup cannot allocate");
        Reset();shiftChanges=true;
        Check(!Prepare() && status=="HISTORY_PENDING","bar rollover invalidates count");
        Reset();first=1500;startLoads=false;
        Check(!Prepare() && status=="HISTORY_PENDING","successful one-bar request alone is insufficient");
        ''')

    def test_bounds_errors_and_retry_policy(self):
        self.execute('''
        oldestRate=1100;
        Check(!Prepare() && status=="HISTORY_PENDING","copied range must reach origin");
        Reset();newestRate=1000;
        Check(!Prepare() && status=="HISTORY_PENDING","copied range must reach final quote");
        Reset();copied=-1;copyError=4405;
        Check(!Prepare() && status=="HISTORY_ERROR" && !Preparation.isRetryable(status),"load error differs from pending");
        Reset();Check(!Prepare(500000,0) && status=="INVALID_RANGE" && calls.Count==0,"invalid input");
        Reset();context.timeFrame=PERIOD_MN1;
        Check(!Prepare() && status=="INVALID_RANGE","monthly initial analysis is not lower-range preparation");
        ''')

    def test_probe_csv_and_preparation_order_contract(self):
        source = (ROOT / "Scripts/Mstng/Analysis/ElliotWaveCoverageProbe.mq5").read_text(encoding="utf-8-sig")
        # Arguments include function calls, so split only top-level commas.
        def arguments(text):
            depth = 0
            count = 1
            for char in text:
                if char == "(": depth += 1
                if char == ")": depth -= 1
                if char == "," and depth == 0: count += 1
            return count
        header = re.search(r"FileWrite\(file, (.*?)\);", source, re.S)[1]
        values = re.search(r"FileWrite\(fromFile, (.*?)\);", source, re.S)[1]
        self.assertEqual(arguments(header), 30)
        self.assertEqual(arguments(values), 30)
        self.assertLess(source.index("ElliotHistoryRangePreparation::tryPrepare"), source.index("ElliotWithHigherUtil::getBars"))
        self.assertIn('historyStatus != "READY"', source)
        self.assertIn('probeHistoryPasses > 30', source)
        analysis = (DIRECTORY / "ElliotWithHigherAll.mqh").read_text(encoding="utf-8-sig")
        guard = analysis.index("if (bars <= 0)")
        self.assertLess(guard, analysis.index("setZigZagPointList", guard))
        self.assertIn("return false;", analysis[guard:analysis.index("setZigZagPointList", guard)])

    def test_common_bar_count_rejects_missing_history_and_preserves_multiplier(self):
        source = (DIRECTORY / "ElliotWithHigherUtil.mqh").read_text(encoding="utf-8-sig")
        offset = source.index("static int getBars(Logger &logger, Elliot &elliotHigher, MarketContext")
        body = method(source[offset:], "getBars")
        body = re.sub(r"\b(Wave|ZigZagPoint)\s*\*", r"\1 ", body)
        body = body.replace("datetime", "long").replace("!SeriesInfoInteger", "0 == SeriesInfoInteger")
        body = re.sub(r"\s*::", ".", body)
        profile = (DIRECTORY.parent / "Profile/ZigZagElliotAnalysisProfile.mqh").read_text(encoding="utf-8-sig")
        getters = "public class ZigZagElliotAnalysisProfile {"
        for name, kind in [("getHigherBarsNormalMultiplier", "double"),
                           ("getHigherBarsSmallHistoryThreshold", "int"),
                           ("getHigherBarsSmallHistoryMultiplier", "double")]:
            getters += f"public static {kind} {name}() {{" + method(profile.replace("static double", "static int"), name) + "}"
        getters += "}"
        fixture = API.split("public class Fixture")[0] + r'''
public class Logger {
    public void error(string name,string message) {}
    public void info(string name,string message) {}
    public void debug(string name,string message) {}
    public bool isDebugOutputEnabled() { return false; }
}
public class LogUtil {
    public static void printMethodStart(Logger logger,string name) {}
    public static void printMethodEnd(Logger logger,string name,bool result) {}
}
public class ZigZagPoint { public long barTime=1000;public int barIndex=10; }
public class Points { public ZigZagPoint point=new ZigZagPoint();public ZigZagPoint At(int index) { return point; } }
public class Wave { public Points zigZagPointList=new Points(); }
public class Waves { public int Total() { return 1; } }
public class Elliot {
    public Wave wave=new Wave();public Waves waveList=new Waves();
    public Wave getOldestWave() { return wave; }
    public string toString() { return "fixture"; }
}
public class Util : Api {
    const string __FUNCTION__="getBars";
    const int POINTER_INVALID=0,TIME_DATE=1,TIME_MINUTES=2,TIME_SECONDS=4;
    static int CheckPointer(object value) { return value==null ? 0 : 1; }
    static string StringFormat(string format,params object[] values) { return format; }
    static string TimeToString(long time,int flags) { return time.ToString(); }
    static long iTime(string symbol,int frame,int count) { return 0; }
    public static int getBars(Logger logger,Elliot elliotHigher,MarketContext marketContext) {
''' + body + "}}" + getters + r'''
public class GuardFixture : Api {
    static void Check(bool ok) { if(!ok) throw new Exception("getBars regression"); }
    public static string Run() {
        Reset();Logger logger=new Logger();Elliot parent=new Elliot();MarketContext context=new MarketContext();
        Check(Util.getBars(logger,parent,context)==30);
        shift=200;Check(Util.getBars(logger,parent,context)==220);
        shift=-1;Check(Util.getBars(logger,parent,context)==0);
        shift=10;first=1100;Check(Util.getBars(logger,parent,context)==0);
        first=900;sync=0;Check(Util.getBars(logger,parent,context)==0);
        sync=1;parent.wave.zigZagPointList.point=null;Check(Util.getBars(logger,parent,context)==0);
        parent.wave=null;Check(Util.getBars(logger,parent,context)==0);
        return "PASS guards and multipliers";
    }
}
'''
        self.assertIn("PASS guards and multipliers", run_csharp(fixture, "[GuardFixture]::Run()\n"))


if __name__ == "__main__":
    unittest.main()
