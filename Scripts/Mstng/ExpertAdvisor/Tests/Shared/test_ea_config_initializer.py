"""Check EA input ordering and exercise the common MQL initializer with simulated MT5 data."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import INITIALIZER, ROOT, method
from Shared.test_mtf3in3_factory_config import run_csharp, syntax


class EaConfigInitializerTest(unittest.TestCase):
    def test_ea_parameters_and_validation_order(self):
        for period, code in (("M5", 14), ("M15", 13), ("H1", 12)):
            with self.subTest(period=period):
                path = ROOT / f"Include/Mstng{period}Ea/Config/{period}EaConfig.mqh"
                source = path.read_text(encoding="utf-8-sig")
                self.assertIn(f"class {period}EaConfig : public EaConfigInitializer", source)
                body = method(source, "initialize")
                runtime = body.index(f'this.initializeRuntime(PERIOD_{period}, "mstng-{period.lower()}-ea",')
                session = ", this.sessionUid" if period == "H1" else ""
                market = body.index(f"this.initializeMarket(PERIOD_{period}, {code}{session})")
                self.assertLess(runtime, market)
                if period == "H1":
                    self.assertIn("INVALID_SESSION_UID", body[:runtime])
                elif period == "M15":
                    self.assertIn("INVALID_HIGHER_FE_LIMIT", body[runtime:market])
                else:
                    self.assertIn("INVALID_SL_BUFFER_PIPS", body[runtime:market])
                    self.assertIn("INVALID_CURRENCY_STRENGTH_SOURCE", body[runtime:market])

    def test_runtime_price_units_and_restart_keys(self):
        config = INITIALIZER.read_text(encoding="utf-8-sig")
        source = r"""
using System;
public class Fixture {
    const int PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=60,MQL_OPTIMIZATION=1,ACCOUNT_MARGIN_MODE=1,
        ACCOUNT_MARGIN_MODE_RETAIL_HEDGING=2,ACCOUNT_LOGIN=3,ACCOUNT_SERVER=4,SYMBOL_DIGITS=5,
        SYMBOL_POINT=6,SYMBOL_TRADE_TICK_SIZE=7,STRATEGY_TYPE_MTF_3IN3=8;
    const double EMPTY_VALUE=double.MaxValue;
    string accountServer,symbolName="EURJPY",sourceMode,runUid,lockScope,contextKey,databaseFileName,lastError;
    int digits,_Period;
    long accountLogin,testerTradeStartTime;
    ulong magicNumber;
    double lotSize=0.01,maxInitialStopLossPips=100,pointSize,tickSize,pipSize;
    bool isTester,optimization,protectionOnly=false;
    string parentSessionUid="";
    int margin=2;
    static class Util { public static bool tester; public static bool isStrategyTester(){return tester;} }
    static class TimeUtil { public static string convertTimeFrameToString(int frame){return frame==60?"H1":"M"+frame;} }
    class MarketContext {
        public string timeFrameLabel;
        public MarketContext(string symbol,int frame){timeFrameLabel=TimeUtil.convertTimeFrameToString(frame);}
    }
    static class MagicNumberUtil { public static ulong build(int code,MarketContext context,int type){return (ulong)code;} }
    static class EaTextUtil {
        public static string input;
        public static string ticket(ulong n){return n.ToString();}
        public static string hash(string s){input=s;return new string('a',64);}
    }
    static class ZigZagElliotAnalysisProfile { public static int getPipInPoints(int d){return d==3?10:1;} }
    long AccountInfoInteger(int key){return key==ACCOUNT_MARGIN_MODE?margin:123;}
    string AccountInfoString(int key){return "Server";}
    bool SymbolSelect(string name,bool select){return name=="EURJPY";}
    int SymbolInfoInteger(string name,int key){return 3;}
    double SymbolInfoDouble(string name,int key){return key==SYMBOL_POINT?0.001:0.002;}
    int StringFind(string value,string part){return value.IndexOf(part);}
    int StringLen(string value){return value.Length;}
    string IntegerToString(long value){return value.ToString();}
    bool MQLInfoInteger(int key){return optimization;}
    bool MathIsValidNumber(double n){return !double.IsInfinity(n) && !double.IsNaN(n);}
    double NormalizeDouble(double value,int places){return Math.Round(value,places);}
    double MathAbs(double value){return Math.Abs(value);}
    long ChartID(){return 42;}
    long TimeLocal(){return 100;}
    ulong GetTickCount64(){return 200;}
    void Check(bool ok,string message){if(!ok)throw new Exception(message);}
"""
        for signature in (
            "bool initializeRuntime(int fromTimeFrame,string fromDatabaseStem,long fromTesterTradeStartTime)",
            "bool validateTradeInputs(int fromTimeFrame)",
            "bool initializeMarket(int fromTimeFrame,int fromEaCode,string fromSessionUid)",
            "bool initializeIdentity(string fromTimeFrameLabel,string fromSessionUid)",
            "bool fail(string fromReason)",
        ):
            name = signature.split("(")[0].split()[1]
            code = syntax(method(config, name)).replace("MarketContext context(", "var context=new MarketContext(")
            source += signature + "{" + code + "}\n"
        source += r"""
    public void Run(){
        _Period=PERIOD_M5;
        Check(initializeRuntime(5,"mstng-m5-ea",-1) && !isTester && testerTradeStartTime==0
              && databaseFileName=="mstng-m5-ea.sqlite","LIVE start ignored");
        Check(initializeMarket(5,14,"") && pipSize==0.01 && tickSize==0.002,"market");
        Check(EaTextUtil.input=="LIVE|Server|123|42|100|200" && lockScope=="LIVE|Server|123|EURJPY|M5|14"
              && contextKey=="M5_EA_CONTEXT_V1|LIVE|Server|123|EURJPY|M5|14","LIVE identity");
        Check(!initializeRuntime(15,"db",0),"normal LIVE chart guard");
        protectionOnly=true;
        Check(initializeRuntime(15,"db",0) && initializeMarket(15,13,"")
              && contextKey=="M15_EA_CONTEXT_V1|LIVE|Server|123|EURJPY|M15|13","previous LIVE context");
        Check(EaTextUtil.input.EndsWith("|PROTECTION|EURJPY|M15|13"),"per-symbol protection run");
        Util.tester=true;
        Check(!initializeRuntime(15,"db",0) && lastError=="M15_CHART_REQUIRED","no tester handover");
        protectionOnly=false;
        parentSessionUid="group";
        Check(initializeRuntime(5,"db",0) && initializeMarket(5,14,"")
              && EaTextUtil.input=="group|EURJPY|M5|14","intraday group");
        parentSessionUid="";
        Check(!initializeRuntime(15,"db",-1) && lastError=="INVALID_TESTER_TRADE_START_TIME","start first");
        Check(!initializeRuntime(15,"db",0) && lastError=="M15_CHART_REQUIRED","chart");
        _Period=PERIOD_M15;
        optimization=true;
        Check(!initializeRuntime(15,"db",0) && lastError=="OPTIMIZATION_NOT_SUPPORTED","optimization");
        optimization=false;
        lotSize=EMPTY_VALUE;
        Check(!initializeRuntime(15,"db",0) && lastError=="INVALID_LOT_SIZE","missing lot");
        lotSize=0.01;
        maxInitialStopLossPips=0;
        Check(!initializeRuntime(15,"db",0) && lastError=="MAX_INITIAL_SL_UNSET","missing SL");
        maxInitialStopLossPips=10.05;
        Check(!initializeRuntime(15,"db",0) && lastError=="MAX_INITIAL_SL_REQUIRES_ONE_DECIMAL_PLACE","SL precision");
        _Period=PERIOD_H1;
        maxInitialStopLossPips=0;
        Check(!initializeRuntime(60,"db",0) && lastError.StartsWith("MAX_INITIAL_SL_UNSET: "),"H1 message");
        maxInitialStopLossPips=100;
        Check(initializeRuntime(60,"mstng-h1-ea",99) && isTester && testerTradeStartTime==99
              && databaseFileName=="mstng-h1-ea-tester.sqlite","TESTER start");
        margin=1;
        Check(!initializeMarket(60,12,"") && lastError=="HEDGING_ACCOUNT_REQUIRED","margin");
        margin=2;
        Check(initializeMarket(60,12,"session") && EaTextUtil.input=="session|EURJPY|H1|12","session");
        Check(lockScope=="TESTER|Server|123|EURJPY|H1|12"
              && contextKey=="H1_EA_CONTEXT_V1|TESTER|"+new string('a',64)+"|Server|123|EURJPY|H1|12","TESTER identity");
    }
}
"""
        run_csharp(source, "(New-Object Fixture).Run()")


if __name__ == "__main__":
    unittest.main()
