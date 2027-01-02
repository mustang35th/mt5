"""Exercise M1's production strength gates and provider validity/cache separation."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax
from Common.test_m5_observation_history_reader import entry_ranks_fixture


BASE = ROOT / "Include/Mstng"


def methods(path, signatures):
    source = path.read_text(encoding="utf-8-sig")
    return "\n".join(signature + "{" + syntax(method(source, name)) + "}"
                     for name, signature in signatures)


def info_fixture():
    names = ("hasValidRanks", "hasValidLongMediumRanks", "isExactLongMediumM5Bar", "isAvailable", "isExactM5Bar", "hasValidMediumShortRanks", "isExactMediumShortM5Bar")
    result = r'''
public class Pair {
 public string baseCurrency="USD",quoteCurrency="JPY";public long m5BarTime=3600,runId=1;
 public int baseLongMediumTermAverageRank=1,quoteLongMediumTermAverageRank=2,baseMediumShortTermAverageRank=1,quoteMediumShortTermAverageRank=2;
}
public class Gap {public bool enabled,waiting;public long targetM5BarTime;public bool isMatched(bool buy){return true;}}
public class CurrencyStrengthExecutionInfo {
 const int CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=1;
 public int status=1;public long targetM5BarTime=3600;public Pair pairRankInfo=new Pair();
 public string targetM5BarTimeText,calculationVersion;
 public void reset(){status=0;targetM5BarTime=0;pairRankInfo=new Pair();}
 public bool mediumShortGapDirectionFilterEnabled;public Gap mediumShortGapDirection=new Gap();
 public bool isLongMediumGapDirectionMatched(bool buy,bool allow){return true;}
'''
    result += methods(BASE / "Strength/CurrencyStrengthExecutionInfo.mqh",
                      [(name, "public bool " + name + "()") for name in names]
                      + [("hasMediumShortRanksAt", "public bool hasMediumShortRanksAt(long fromTargetM5BarTime)")]
                      + [(name, "public bool " + name + "(bool fromIsBuy)") for name in ("isDirectionAligned", "isMediumShortDirectionAligned", "isLongMediumDirectionAligned")]
                      + [(name, "public int " + name + "()") for name in ("getLongMediumRankDifference", "getMediumShortRankDifference")])
    return result + "}\n"


class M1MediumShortStrengthTests(unittest.TestCase):
    def test_provider_partial_rank_validation_and_cache_modes(self):
        provider = BASE / "Database/Service/CurrencyStrengthExecutionInfoProvider.mqh"
        body = syntax(method(provider.read_text(encoding="utf-8-sig").replace("ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS", "int"), "load"))
        body = body.replace("datetime ", "long ")
        source = "using System;\n" + info_fixture() + r'''
public class MarketContext {public string symbolName="USDJPY";}
public class Logger {public void error(string method,string text){}}
public class Util {public static bool isStrategyTester(){return false;}}
public class CurrencyStrengthCalculationProfile {public static string getCalculationVersion(bool tester,int mode){return "VERSION";}}
public class Provider {
 const int CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=1,CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR=2,CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER=3;
 const int TIME_DATE=1,TIME_MINUTES=2,TIME_SECONDS=4,SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2,ACCOUNT_SERVER=1,ACCOUNT_LOGIN=2;
 const string __FUNCTION__="load";public object queryService=new object();public int voteWeightMode=0,databaseProfile=0;
 Logger logger=new Logger();CurrencyStrengthExecutionInfo cachedInfo;public string cachedSymbolName,cachedKey;public long lastQueryTickCount;bool cacheReady;
 public int queries;public int longRank=0,shortRank=2;
 static string TimeToString(long time,int flags){return time.ToString();}static string StringFormat(string format,params object[] args){return format;}
 static string SymbolInfoString(string symbol,int field){return field==SYMBOL_CURRENCY_BASE?"USD":"JPY";}
 static string AccountInfoString(int field){return "SERVER";}static long AccountInfoInteger(int field){return 1;}static long GetTickCount64(){return 100;}
 long floorToM5(long time){return time-time%300;}
 string createCacheKey(string symbol,long time,bool tester,string server,long login,string version){return symbol+time+version;}
 bool canUseCache(string key,bool tester){return cacheReady&&cachedKey==key;}
 bool copyCachedPair(string symbol,string baseCurrency,string quoteCurrency,CurrencyStrengthExecutionInfo result){result.status=cachedInfo.status;result.pairRankInfo=cachedInfo.pairRankInfo;return true;}
 void loadSingleProfile(long time,bool tester,string server,long login,string baseCurrency,string quoteCurrency,CurrencyStrengthExecutionInfo result){
  queries++;result.status=1;result.pairRankInfo.baseLongMediumTermAverageRank=longRank;result.pairRankInfo.baseMediumShortTermAverageRank=shortRank;result.pairRankInfo.m5BarTime=time;
 }
 void loadLiveThenTester(long time,string server,long login,string baseCurrency,string quoteCurrency,CurrencyStrengthExecutionInfo result){throw new Exception("unexpected profile");}
 public int load(MarketContext fromMarketContext,long fromExecutionTime,CurrencyStrengthExecutionInfo fromInfo,bool fromMediumShortOnly=false,bool fromLongMediumOnly=false,bool fromRetryIncomplete=false){
''' + body + r'''}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var provider=new Provider();var context=new MarketContext();var partial=new CurrencyStrengthExecutionInfo();
  Check(provider.load(context,3600,partial,true)==1&&partial.isExactMediumShortM5Bar()&&!partial.isAvailable(),"partial M1 ranks are usable without claiming both periods valid");
  Check(partial.pairRankInfo.baseLongMediumTermAverageRank==0&&provider.queries==1,"missing long-medium is not invented");
  var next=new CurrencyStrengthExecutionInfo();Check(provider.load(context,3600,next,true)==1&&provider.queries==1,"M1 cache reused");
  var strict=new CurrencyStrengthExecutionInfo();Check(provider.load(context,3600,strict,false)==2&&provider.queries==2,"M5/M15 strict validation cannot reuse relaxed cache");
  next=new CurrencyStrengthExecutionInfo();Check(provider.load(context,3600,next,true)==1&&provider.queries==3,"strict error cache does not poison M1");
  provider.shortRank=0;next=new CurrencyStrengthExecutionInfo();Check(provider.load(context,3900,next,true)==2,"missing medium-short still errors");
  provider.shortRank=3;next=new CurrencyStrengthExecutionInfo();
  Check(provider.load(context,3900,next,true)==1 && next.hasMediumShortRanksAt(3900) && !next.hasMediumShortRanksAt(3600),"same M5 recovers without waiting for cache expiry");
  Check(provider.load(context,3900,new CurrencyStrengthExecutionInfo(),false,false,true)==2,"M5 waits for both periods");
  provider.longRank=1;
  Check(provider.load(context,3900,new CurrencyStrengthExecutionInfo(),false,false,true)==1,"M5 retries incomplete cache");
  int queries=provider.queries;
  Check(provider.load(context,3900,new CurrencyStrengthExecutionInfo(),false,false,true)==1 && provider.queries==queries,"complete M5 reused");
  next=new CurrencyStrengthExecutionInfo();Check(provider.load(context,4200,next,false)==1&&next.isAvailable(),"complete ranks retain old behavior");
  provider.shortRank=0;var h1=new CurrencyStrengthExecutionInfo();
  Check(provider.load(context,4200,h1,false,true)==1&&!h1.isAvailable()&&h1.isExactLongMediumM5Bar(),"H1 cache separate and only long-medium required");
  Check(h1.isLongMediumDirectionAligned(true)&&!h1.isLongMediumDirectionAligned(false),"H1 BUY");
  h1.pairRankInfo.baseLongMediumTermAverageRank=2;
  Check(!h1.isLongMediumDirectionAligned(true)&&!h1.isLongMediumDirectionAligned(false),"ties blocked");
  h1.pairRankInfo.baseLongMediumTermAverageRank=3;
  Check(!h1.isLongMediumDirectionAligned(true)&&h1.isLongMediumDirectionAligned(false),"H1 SELL");
  h1.pairRankInfo.m5BarTime=3900;Check(!h1.isLongMediumDirectionAligned(false),"stale ranks");
  provider.longRank=0;Check(provider.load(context,4500,h1,false,true)==2,"missing H1 rank");
  provider.longRank=1;Check(provider.load(context,4500,h1,false,true)==1&&h1.isExactLongMediumM5Bar(),"same bar recovery");
  Check(provider.load(context,4500,h1,false)==2,"partial H1 never reused as both periods");
  return "PASS";
 }
}
'''
        resolver = ROOT / "Include/Mstng/Strength/Rank/CurrencyStrengthDatabaseProfileResolver.mqh"
        prefers_live = method(resolver.read_text(encoding="utf-8-sig"), "prefersLive")
        source = source.replace("CurrencyStrengthDatabaseProfileResolver.", "").replace(
            " long floorToM5(", " bool prefersLive(int fromProfile){" + prefers_live + "}\n long floorToM5(")
        self.assertIn("PASS", run_csharp(source, "[Provider]::Run()"))

    def test_m1_filter_ignores_long_medium_but_other_strategies_retain_both(self):
        common = BASE / "ExpertAdvisor/AbstractExpertAdvisor.mqh"
        m1 = BASE / "ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3M1Indicator.mqh"
        source = "using System;\n" + info_fixture() + entry_ranks_fixture() + r'''
public class Analysis {public bool isCurrencyStrengthEntryFilterEnabled=true;public CurrencyStrengthExecutionInfo currencyStrengthExecutionInfo=new CurrencyStrengthExecutionInfo();}
public class Context {public int timeFrame=1;}
public class Common {
 protected const int PERIOD_M1=1;public bool isBuy=true;public Analysis elliotAll=new Analysis();public Context marketContext=new Context();
 static int MathAbs(int value){return Math.Abs(value);}
'''
        source += methods(common, [
            ("isCurrencyStrengthEntryAllowed", "public bool isCurrencyStrengthEntryAllowed()"),
            ("isCurrencyStrengthDataAvailable", "public virtual bool isCurrencyStrengthDataAvailable(CurrencyStrengthExecutionInfo fromExecutionInfo)"),
            ("isCurrencyStrengthDirectionConditionMatched", "public virtual bool isCurrencyStrengthDirectionConditionMatched(CurrencyStrengthExecutionInfo fromExecutionInfo)"),
            ("isCurrencyStrengthDirectionOnly", "public virtual bool isCurrencyStrengthDirectionOnly()"),
            ("getCurrencyStrengthMinimumRankDifference", "public virtual int getCurrencyStrengthMinimumRankDifference()"),
            ("isLongMediumCurrencyStrengthConditionMatched", "public virtual bool isLongMediumCurrencyStrengthConditionMatched(CurrencyStrengthExecutionInfo fromExecutionInfo,int fromMinimumDifference)"),
            ("isMediumShortCurrencyStrengthConditionMatched", "public virtual bool isMediumShortCurrencyStrengthConditionMatched(CurrencyStrengthExecutionInfo fromExecutionInfo,int fromMinimumDifference)"),
        ])
        source += "}\npublic class M1:Common {"
        source += methods(m1, [
            ("isCurrencyStrengthDataAvailable", "public override bool isCurrencyStrengthDataAvailable(CurrencyStrengthExecutionInfo fromExecutionInfo)"),
            ("isCurrencyStrengthDirectionConditionMatched", "public override bool isCurrencyStrengthDirectionConditionMatched(CurrencyStrengthExecutionInfo fromExecutionInfo)"),
            ("isCurrencyStrengthDirectionOnly", "public override bool isCurrencyStrengthDirectionOnly()"),
        ])
        source += r'''
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var m1=new M1();var common=new Common();var info=m1.elliotAll.currencyStrengthExecutionInfo;common.elliotAll.currencyStrengthExecutionInfo=info;
  foreach(bool buy in new[]{true,false})foreach(int baseLong in new[]{0,1,4,8,9})foreach(int quoteLong in new[]{0,1,4,8,9}){
   m1.isBuy=common.isBuy=buy;var pair=info.pairRankInfo;
   pair.baseLongMediumTermAverageRank=baseLong;pair.quoteLongMediumTermAverageRank=quoteLong;
   pair.baseMediumShortTermAverageRank=buy?3:4;pair.quoteMediumShortTermAverageRank=buy?4:3;
   Check(m1.isCurrencyStrengthEntryAllowed(),"M1 uses medium-short only, including difference 1");
   bool valid=baseLong>=1&&baseLong<=8&&quoteLong>=1&&quoteLong<=8;
   Check(common.isCurrencyStrengthEntryAllowed()==(valid&&(buy?baseLong<quoteLong:baseLong>quoteLong)),"other strategies retain both-period validation and direction");
  }
  m1.isBuy=true;info.pairRankInfo.baseMediumShortTermAverageRank=3;info.pairRankInfo.quoteMediumShortTermAverageRank=3;
  Check(!m1.isCurrencyStrengthEntryAllowed(),"tie rejected");
  info.pairRankInfo.quoteMediumShortTermAverageRank=2;Check(!m1.isCurrencyStrengthEntryAllowed(),"opposing medium-short rejected");
  info.pairRankInfo.quoteMediumShortTermAverageRank=4;
  foreach(int rank in new[]{-1,0,9}){info.pairRankInfo.baseMediumShortTermAverageRank=rank;Check(!m1.isCurrencyStrengthEntryAllowed(),"invalid medium-short rejected");}
  info.pairRankInfo.baseMediumShortTermAverageRank=3;
  foreach(long time in new long[]{0,3300,3900}){info.pairRankInfo.m5BarTime=time;Check(!m1.isCurrencyStrengthEntryAllowed(),"stale/future/missing M5 rejected");}
  info.pairRankInfo.m5BarTime=info.targetM5BarTime=0;Check(!m1.isCurrencyStrengthEntryAllowed(),"zero target rejected");info.pairRankInfo.m5BarTime=info.targetM5BarTime=3600;
  info.status=2;Check(!m1.isCurrencyStrengthEntryAllowed(),"DB failure rejected");info.status=1;
  info.pairRankInfo.baseCurrency="";Check(!m1.isCurrencyStrengthEntryAllowed(),"missing currency rejected");info.pairRankInfo.baseCurrency="JPY";Check(!m1.isCurrencyStrengthEntryAllowed(),"same currency rejected");
  m1.elliotAll.isCurrencyStrengthEntryFilterEnabled=false;Check(m1.isCurrencyStrengthEntryAllowed(),"existing filter off preserved");
  return "PASS";
 }
}
'''
        self.assertIn("PASS", run_csharp(source, "[M1]::Run()"))


if __name__ == "__main__":
    unittest.main()
