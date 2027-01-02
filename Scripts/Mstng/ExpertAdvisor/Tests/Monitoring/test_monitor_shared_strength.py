"""Run production rank-cache/load methods with deterministic query and clock APIs."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, block_end, code_only, method, run_csharp, syntax

PROVIDER = ROOT / 'Include/Mstng/Database/Service/CurrencyStrengthExecutionInfoProvider.mqh'
STRENGTH = ROOT / 'Include/Mstng/Strength'
MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def body(path, name):
    source = path.read_text(encoding='utf-8-sig')
    code = code_only(source)
    opening = re.search(r'(?m)^\s*(?:bool|void|string|ENUM_\w+)\s+' + name
                        + r'\s*\([^;{}]*\)\s*(?:const\s*)?\{', code).end() - 1
    value = syntax(source[opening + 1:block_end(code, opening)])
    value = re.sub(r'\bdatetime\b', 'long', value)
    value = value.replace('__FUNCTION__', '"test"')
    value = value.replace('(int)fromRuntimeTester', 'Convert.ToInt32(fromRuntimeTester)')
    for call in ('copyCachedPair', 'loadSingleProfile', 'loadLiveThenTester'):
        value = re.sub(r'(this\.' + call + r'\([^;]*?),\s*fromInfo\s*\)', r'\1, ref fromInfo)', value)
    return value


class SharedStrengthTests(unittest.TestCase):
    def test_load_reuses_complete_snapshot_and_invalidates(self):
        source = r'''
using System;
public class Api {
 public const int CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=1,CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR=2;
 public const int CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER=2,CURRENCY_STRENGTH_RANK_QUERY_MODE_EXACT=1;
 public const int SYMBOL_CURRENCY_BASE=0,SYMBOL_CURRENCY_PROFIT=1,ACCOUNT_SERVER=0,ACCOUNT_LOGIN=1,TIME_DATE=1,TIME_MINUTES=2,TIME_SECONDS=4;
 public static ulong now;public static string server="server";public static long login=1;
 public static ulong GetTickCount64(){return now;}
 public static string AccountInfoString(int kind){return server;}
 public static long AccountInfoInteger(int kind){return login;}
 public static string SymbolInfoString(string symbol,int kind){return symbol.Substring(kind*3,3);}
 public static string TimeToString(long time,int flags){return time.ToString();}
 public static string StringFormat(string format,params object[] values){return String.Join("|",values);}
}
public class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
public class CurrencyStrengthCalculationProfile {public static string version="v1";public static string getCalculationVersion(bool tester,int vote){return version+tester+vote;}}
public class Logger {public void error(string method,string message){}}
public class MarketContext {public string symbolName;public MarketContext(string name){symbolName=name;}}
public struct Pair {
 public string baseCurrency,quoteCurrency,m5BarTimeText;
 public int baseLongMediumTermAverageRank,baseMediumShortTermAverageRank,quoteLongMediumTermAverageRank,quoteMediumShortTermAverageRank;
 public long m5BarTime,runId,updatedAt;
}
public struct Rank {
 public string currencyName;public int longMediumTermAverageRank,mediumShortTermAverageRank;
 public bool isValid(){
''' + body(STRENGTH / 'Rank/CurrencyStrengthRankInfo.mqh', 'isValid') + r'''}
}
public struct CurrencyStrengthExecutionInfo {
 const int CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=1;
 public int status,currencyRankCount;public long targetM5BarTime;
 public string targetM5BarTimeText,calculationVersion,sourceMode,sourceFileName;
 public Pair pairRankInfo;public Rank[] currencyRankInfos;
 public void reset(){this=new CurrencyStrengthExecutionInfo();currencyRankInfos=new Rank[8];}
'''
        for name in ('hasAllCurrencyRanks', 'hasValidRanks', 'hasValidLongMediumRanks', 'isExactLongMediumM5Bar', 'hasValidMediumShortRanks', 'isAvailable', 'isExactM5Bar', 'isExactMediumShortM5Bar'):
            source += 'public bool ' + name + '(){' + body(STRENGTH / 'CurrencyStrengthExecutionInfo.mqh', name) + '}\n'
        source += ('public bool hasMediumShortRanksAt(long fromTargetM5BarTime){'
                   + body(STRENGTH / 'CurrencyStrengthExecutionInfo.mqh', 'hasMediumShortRanksAt') + '}')
        source += r'''
}
public class Provider : Api {
 public object queryService=new object();public Logger logger=new Logger();
 public int databaseProfile,queryMode=1,refreshSeconds=15,voteWeightMode;
 public bool shareCurrencyRanks=true,cacheReady;public string cachedKey="",cachedSymbolName="";
 public CurrencyStrengthExecutionInfo cachedInfo;public ulong lastQueryTickCount;
 public int queries,count=8,resultStatus=1;public long offset,run=12;public string mode="LIVE";
 public static string[] names={"USD","JPY","EUR","GBP","CHF","AUD","NZD","CAD"};
 long floorToM5(long time){return time-time%300;}
 void loadSingleProfile(long time,bool tester,string server,long login,string fromBase,string fromQuote,ref CurrencyStrengthExecutionInfo info){
  queries++;info.status=resultStatus;info.sourceMode=mode;info.sourceFileName="year.sqlite";info.currencyRankCount=count;
  for(int i=0;i<8;i++)info.currencyRankInfos[i]=new Rank{currencyName=names[i],longMediumTermAverageRank=i+1,mediumShortTermAverageRank=8-i};
  int baseIndex=Array.IndexOf(names,fromBase),quoteIndex=Array.IndexOf(names,fromQuote);
  info.pairRankInfo=new Pair{baseCurrency=fromBase,quoteCurrency=fromQuote,baseLongMediumTermAverageRank=baseIndex+1,
   baseMediumShortTermAverageRank=8-baseIndex,quoteLongMediumTermAverageRank=quoteIndex+1,quoteMediumShortTermAverageRank=8-quoteIndex,
   m5BarTime=time+offset,m5BarTimeText=time.ToString(),runId=run,updatedAt=777};
 }
 void loadLiveThenTester(long time,string server,long login,string fromBase,string fromQuote,ref CurrencyStrengthExecutionInfo info){
  loadSingleProfile(time,false,server,login,fromBase,fromQuote,ref info);
 }
'''
        for name, signature in (
            ('load', 'int load(MarketContext fromMarketContext,long fromExecutionTime,ref CurrencyStrengthExecutionInfo fromInfo,bool fromMediumShortOnly=false,bool fromLongMediumOnly=false,bool fromRetryIncomplete=false)'),
            ('copyCachedPair', 'bool copyCachedPair(string fromSymbolName,string fromBaseCurrency,string fromQuoteCurrency,ref CurrencyStrengthExecutionInfo fromInfo)'),
            ('canUseCache', 'bool canUseCache(string fromCacheKey,bool fromRuntimeTester)'),
            ('createCacheKey', 'string createCacheKey(string fromSymbolName,long fromTargetM5BarTime,bool fromRuntimeTester,string fromSourceServer,long fromSourceLogin,string fromCalculationVersion)'),
        ):
            source += 'public ' + signature + '{' + body(PROVIDER, name) + '}\n'
        source += r'''
}
public class Fixture : Api {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static CurrencyStrengthExecutionInfo Read(Provider provider,string pair="USDJPY",long time=3600){
  var info=new CurrencyStrengthExecutionInfo();provider.load(new MarketContext(pair),time,ref info);return info;
 }
 public static string Run(){
  var provider=new Provider();now=0;Read(provider);
  foreach(string fromBase in Provider.names)foreach(string fromQuote in Provider.names){
   if(fromBase==fromQuote)continue;
   var info=Read(provider,fromBase+fromQuote);
   Check(info.hasAllCurrencyRanks() && info.pairRankInfo.baseCurrency==fromBase && info.pairRankInfo.quoteCurrency==fromQuote,"pair ranks/metadata reconstructed");
   Check(info.pairRankInfo.runId==12 && info.pairRankInfo.updatedAt==777 && info.sourceFileName=="year.sqlite","source metadata preserved");
   info.pairRankInfo.runId=999;
  }
  Check(provider.queries==1 && provider.cachedInfo.pairRankInfo.runId==12,"one DB retrieval for all pairs; output value independent");
  now=14999;Read(provider,"GBPCHF");Check(provider.queries==1,"before expiry");
  now=15000;provider.run=13;Check(Read(provider,"GBPCHF").pairRankInfo.runId==13 && provider.queries==2,"refresh includes DB revision; hits do not extend expiry");
  Read(provider,"USDJPY",3900);Check(provider.queries==3,"new M5");
  login++;Read(provider,"EURJPY",3900);Check(provider.queries==4,"account change");
  server="next";Read(provider,"EURJPY",3900);Check(provider.queries==5,"server change");
  CurrencyStrengthCalculationProfile.version="v2";Read(provider,"EURJPY",3900);Check(provider.queries==6,"calculation version");
  provider.voteWeightMode++;Read(provider,"EURJPY",3900);Check(provider.queries==7,"vote mode");
  now=1;Read(provider,"EURJPY",3900);Check(provider.queries==8,"clock rollback");
  provider.refreshSeconds=0;Read(provider,"EURJPY",3900);Read(provider,"EURJPY",3900);Check(provider.queries==10,"zero disables cache");
  foreach(int count in new[]{0,7}){provider=new Provider{count=count};Read(provider);Read(provider,"EURCHF");Check(provider.queries==2,"incomplete not shared");}
  provider=new Provider{resultStatus=2};Read(provider);Read(provider,"EURCHF");Check(provider.queries==2,"error not shared");
  provider=new Provider{offset=-300};Read(provider);Read(provider,"EURCHF");Check(provider.queries==2,"stale not shared");
  provider=new Provider{databaseProfile=2,mode="TESTER"};Read(provider);Read(provider,"EURCHF");Check(provider.queries==2,"mixed profile TESTER fallback retains per-pair LIVE search");
  provider=new Provider{databaseProfile=2};Read(provider);Read(provider,"EURCHF");Check(provider.queries==1,"mixed profile LIVE shared");
  provider=new Provider{mode="TESTER"};Read(provider);Read(provider,"EURCHF");Check(provider.queries==1,"explicit TESTER shared");
  provider=new Provider{shareCurrencyRanks=false};Read(provider);Read(provider,"EURCHF");Check(provider.queries==2,"normal provider stays pair-specific");
  provider=new Provider{queryMode=0};Read(provider);Read(provider,"EURCHF");Check(provider.queries==2,"at-or-before not shared");
  provider=new Provider();Read(provider);Read(provider,"XAUJPY");Check(provider.queries==2,"unsupported currency queried independently");
  provider=new Provider();Read(provider);var mediumShort=new CurrencyStrengthExecutionInfo();
  provider.load(new MarketContext("USDJPY"),3600,ref mediumShort,true);
  Check(provider.queries==2,"medium-short mode has independent cache key");
  provider.load(new MarketContext("EURJPY"),3600,ref mediumShort,true);
  Check(provider.queries==2 && mediumShort.hasValidMediumShortRanks(),"medium-short mode shares complete ranks between pairs");
  foreach(int offset in new[]{-300,0}){
   provider=new Provider{resultStatus=offset==0?2:1,offset=offset};
   provider.load(new MarketContext("USDJPY"),3600,ref mediumShort,true);
   provider.resultStatus=1;provider.offset=0;
   provider.load(new MarketContext("USDJPY"),3600,ref mediumShort,true);
   Check(provider.queries==2 && mediumShort.hasMediumShortRanksAt(3600),"M1 stale or error must requery");
  }
  return "OK";
 }
}
'''
        resolver = ROOT / "Include/Mstng/Strength/Rank/CurrencyStrengthDatabaseProfileResolver.mqh"
        prefers_live = method(resolver.read_text(encoding="utf-8-sig"), "prefersLive")
        source = source.replace("CurrencyStrengthDatabaseProfileResolver.", "").replace(
            " long floorToM5(", " bool prefersLive(int fromProfile){" + prefers_live + "}\n long floorToM5(")
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_borrowed_provider_lifetime(self):
        close = body(MONITOR / 'Evaluation/ZigZagElliotMonitorStrengthProvider.mqh', 'close')
        close = close.replace('delete this.gapProvider;', 'this.gapProvider.Dispose();')
        close = close.replace('delete this.executionProvider;', 'this.executionProvider.Dispose();')
        source = '''
using System;
public class Resource {public int disposed;public void Dispose(){disposed++;}}
public class Reader {
 public Resource executionProvider,gapProvider;public bool ownsExecutionProvider;
 public void close(){''' + close + '''}
}
public class Fixture {
 public static string Run(){
  var shared=new Resource();var gap=new Resource();
  var reader=new Reader{executionProvider=shared,gapProvider=gap};reader.close();reader.close();
  if(shared.disposed!=0 || gap.disposed!=1 || reader.executionProvider!=null)throw new Exception("borrowed lifetime");
  reader=new Reader{executionProvider=shared,ownsExecutionProvider=true};reader.close();reader.close();
  if(shared.disposed!=1)throw new Exception("owned lifetime");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
