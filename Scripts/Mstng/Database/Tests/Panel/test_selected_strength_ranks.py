"""Exercise production LIVE/TESTER selection with year-specific rank sources."""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp


class SelectedStrengthTests(unittest.TestCase):
    def test_latest_rank_timings_exclude_reused_connections_and_history(self):
        path = ROOT / "Include/Mstng/Database/Service/CurrencyStrengthYearlyRankQueryService.mqh"
        yearly = path.read_text(encoding="utf-8-sig").replace("ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS", "int")
        yearly = yearly.replace("SqliteDatabase *acquireDatabase(", "int acquireDatabase(")
        code = extracted_methods(yearly, ("findLatestPairRanksAtOrBefore", "findLatestPairRanksInActiveDatabase",
                                         "openFor", "openForYear", "acquireDatabase", "retainRankSource",
                                         "releaseRankSource", "selectRankSource", "close"))
        code = code.replace("int acquireDatabase(", "SqliteDatabase acquireDatabase(")
        code = code.replace("fromYear, exists", "fromYear, ref exists")
        code = code.replace("bool fromDatabaseExists", "ref bool fromDatabaseExists")
        code = re.sub(r", (databaseExists|previousDatabaseExists|fromDatabaseExists), ", r", ref \1, ", code)
        code = re.sub(r"(fromYear|fromInfo),\s*(resolvedFileName|isFound)\s*\)", r"\1, ref \2)", code)
        code = code.replace("SqliteDatabase *", "SqliteDatabase ").replace("__FUNCTION__", '"test"')
        code = re.sub(r"delete ([\w.]+);", r"\1.dispose();", code)
        code = code.replace("CurrencyStrengthResultDao resultDao(this.database.getHandle());", "var resultDao=this.database;")
        program = r"""
using System;
public class Timings {
 const int CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND=0,CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR=-1,
  CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND=1,CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND=2;
 const int FILE_COMMON=1,TIME_DATE=1,TIME_MINUTES=2;
 const string workloadStrengthOpen="O",workloadStrengthLive="L",workloadStrengthTester="T";
 static string trace="";
 static ulong clock;
 static class DrawWorkload {
  public static ulong startStrengthPart(){return clock;}
  public static void recordStrengthPart(string group,ulong start){
   if(clock-start!=1)throw new Exception("overlapping or missing interval");
   trace+=group;
  }
 }
 public class CurrencyStrengthPairRankInfo {public void reset(){}}
 static class CurrencyStrengthDatabaseFileResolver {
  public static int getYear(long bar){return 2026;}
  public static bool resolveFileNameForYear(string file,int year,ref string result){result=year.ToString();return true;}
 }
 static bool openFail,queryFail,missing;
 public class SqliteDatabase {
  string file;
  bool disposed;
  public static int handles;
  public SqliteDatabase(string name,bool common){file=name;handles++;}
  public bool isOpen(){return !disposed;}
  public void dispose(){if(disposed)throw new Exception("double close");disposed=true;handles--;}
  public bool openReadOnly(){clock++;return !openFail;}
  public bool findLatestPairRanksAtOrBefore(long bar,string version,string mode,string server,long login,
      string first,string second,CurrencyStrengthPairRankInfo result,ref bool found){
   clock++;found=mode=="LIVE" || file=="2025";return !queryFail;
  }
 }
 bool splitByYear=true,useCommonFolder=false;
 int activeYear;
 string activeFileName,baseFileName="strength";
 SqliteDatabase database,retainedDatabase;string retainedFileName="";
 Timings logger;
 void error(string method,string text){}
 void info(string method,string text){}
 string StringFormat(string pattern,params object[] args){return pattern;}
 string TimeToString(long time,int mode){return "";}
 bool FileIsExist(string name,int flags){return !missing;}
""" + code + r"""
 void check(string mode,int expected,string calls){
  trace="";
  int status=findLatestPairRanksAtOrBefore(600,"v",mode,"server",1,"USD","JPY",new CurrencyStrengthPairRankInfo());
  if(status!=expected || trace!=calls)throw new Exception(mode+" "+status+" "+trace+" expected "+calls);
 }
 public string Run(){
  logger=this;
  missing=true;check("LIVE",0,"");missing=false;
  openFail=true;check("LIVE",-1,"O");openFail=false;
  check("LIVE",2,"OL");check("LIVE",2,"L");
  queryFail=true;check("TESTER",-1,"T");queryFail=false;
  // Without retention, returning from the previous year opens the LIVE file again.
  check("TESTER",2,"TOT");
  if(!selectRankSource(2026,"2026") || trace!="TOTO" || SqliteDatabase.handles!=1)throw new Exception("unretained comparison");
  retainRankSource();
  var original=database;
  check("TESTER",2,"TOT");
  if(!selectRankSource(2026,"2026") || database!=original || trace!="TOT")throw new Exception("unexpected LIVE reopen");
  releaseRankSource();
  if(SqliteDatabase.handles!=1 || retainedDatabase!=null)throw new Exception("restored connection");
  retainRankSource();openFail=true;check("TESTER",-1,"TO");openFail=false;releaseRankSource();
  if(SqliteDatabase.handles!=1 || database!=original)throw new Exception("failed fallback");
  retainRankSource();check("TESTER",2,"TOT");
  missing=true;if(selectRankSource(2026,"2026"))throw new Exception("missing source");missing=false;
  releaseRankSource();
  if(SqliteDatabase.handles!=1 || original.isOpen())throw new Exception("unused LIVE connection");
  bool exists=false;trace="";
  if(!openForYear(2026,ref exists) || !exists || trace!="")throw new Exception("history connection counted twice");
  retainRankSource();check("TESTER",2,"TOT");close();
  if(SqliteDatabase.handles!=0)throw new Exception("shutdown during comparison");
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(program, "(New-Object Timings).Run()"))

    def test_gap_history_timing_only_on_refresh_attempts(self):
        path = ROOT / "Include/Mstng/Strength/Rank/CurrencyStrengthRankGapDirectionProvider.mqh"
        load = method(path.read_text(encoding="utf-8-sig"), "load")
        load = load.replace("datetime", "long").replace("::", ".").replace("MathMax", "Math.Max")
        load = load.replace("changedStart, historyChanged", "ref changedStart, ref historyChanged")
        program = r"""
using System;
public class Gap {
 const int workloadStrengthGap=1;
 static class DrawWorkload {
  public static int calls;
  public static ulong startStrengthPart(){return 23;}
  public static void recordStrengthPart(int group,ulong started){
   if(group!=workloadStrengthGap || started!=23)throw new Exception("gap timing");
   calls++;
  }
 }
 long targetM5BarTime=600,lastQueryTarget,runId=1;
 string baseCurrency="USD",quoteCurrency="JPY",calculationVersion="v";
 int currentGap,historyRevision,startIndex=0,points=0;
 ulong tick=1,lastQueryTicks,refreshMilliseconds=15000;
 bool enabled,waiting,currentAvailable,tester=false,querySucceeded,cachedResultReady,success=true;
 Gap pairRankInfo,history,cachedResult;
 void reset(){}
 bool isExactM5Bar(){return true;}
 bool prepareHistory(){return true;}
 int getLongMediumRankDifference(){return 1;}
 ulong GetTickCount64(){return tick;}
 bool refresh(long first,long last,bool force,ref long start,ref bool changed){changed=success;return success;}
 static class CurrencyStrengthRankGapDirectionEvaluator {public static void evaluate(int rows,int start,Gap info,Gap result){}}
 void load(Gap fromExecutionInfo,Gap fromResult){""" + load + r"""}
 public string Run(){
  history=pairRankInfo=this;
  load(this,new Gap());load(this,new Gap());
  if(DrawWorkload.calls!=1 || historyRevision!=1)throw new Exception("reused history");
  tick+=15000;success=false;load(this,new Gap());
  var result=new Gap();load(this,result);
  if(DrawWorkload.calls!=2 || querySucceeded || !result.enabled || !result.waiting || !result.currentAvailable)
   throw new Exception("history failure or premature retry");
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(program, "(New-Object Gap).Run()"))

    def test_queries_only_selected_rank_source(self):
        service = ROOT / "Include/Mstng/Database/Service"
        provider = (service / "CurrencyStrengthExecutionInfoProvider.mqh").read_text(encoding="utf-8-sig")
        yearly = (service / "CurrencyStrengthYearlyRankQueryService.mqh").read_text(encoding="utf-8-sig")
        status = "ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS"
        load = extracted_methods(provider.replace(status, "int"),
                                 ("loadLiveThenTester", "loadSingleProfile", "queryCandidate", "applyCandidate"))
        load = load.replace("CurrencyStrengthExecutionInfo", "Info").replace("CurrencyStrengthRankCandidate", "Candidate")
        load = re.sub(r"Candidate (\w+);", r"Candidate \1=new Candidate();", load)
        load = load.replace("CurrencyStrengthRankInfo ranks[];", "int[] ranks=new int[8];")
        load = load.replace("__FUNCTION__", '"test"').replace("ArrayResize(ranks, 0)", "ranks=new int[0]")
        exact = method(provider.replace(status, "int"), "applyExactMode")
        select = method(yearly, "selectRankSource").replace("fromYear, exists", "fromYear, ref exists")
        program = r"""
using System;
public class Choice {
 const string workloadStrengthLive="LIVE",workloadStrengthTester="TESTER";
 static class DrawWorkload {
  public static string ranks;
  public static ulong startStrengthPart(){return 7;}
  public static void recordStrengthPart(string group,ulong start){
   if(start!=7)throw new Exception("rank timing");
   ranks+=group;
  }
 }
 const int CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND=2,CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND=1,
 CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND=0,CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR=-1,
 CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=3,CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR=-1,
 CURRENCY_STRENGTH_EXECUTION_STATUS_DATABASE_NOT_FOUND=1,CURRENCY_STRENGTH_EXECUTION_STATUS_RECORD_NOT_FOUND=2,
 CURRENCY_STRENGTH_RANK_QUERY_MODE_EXACT=1;
 class CurrencyStrengthCalculationProfile {public static string getSourceMode(bool t){return t?"TESTER":"LIVE";}}
 public class Pair {public long m5BarTime,runId;public void reset(){m5BarTime=runId=0;}}
 public class Info {public string calculationVersion="v",sourceMode,sourceFileName;public Pair pairRankInfo;
  public int status,rankCount;public long targetM5BarTime=600;}
 public class Candidate {
  public string sourceMode,sourceFileName;public int status,year;public Pair pairRankInfo=new Pair();
 }
 bool usesTesterDatabaseProfile(bool runtime){return runtime;}
 int live=2,tester=2,queryMode,year,calls,rankYear,liveBar=600,testerBar=600,testerYear=2026;
 long run;bool available=true,ranksAvailable=true;int searches;
 Choice queryService,logger;
 bool retained;
 void retainRankSource(){if(live!=2 || searches!=1 || retained)throw new Exception("retain");retained=true;}
 void releaseRankSource(){retained=false;}
 string activeFileName;
 void error(string source,string text){}
 int getActiveYear(){return year;}
 string getActiveFileName(){return activeFileName;}
 bool openForYear(int next,ref bool exists,bool measure){
  if(!measure)throw new Exception("reopening selected ranks must be timed");
  exists=available;if(exists){year=next;activeFileName=year.ToString();}return true;
 }
 int findLatestPairRanksAtOrBefore(long time,string version,string mode,string server,long login,string a,string b,Pair pair){
  if(mode=="TESTER" && searches==1 && live==2 && (queryMode==0 || liveBar==600) && !retained)
    throw new Exception("LIVE source not retained");
  searches++;
  if(time!=600 || version!="v" || server!="server" || login!=1 || a!="USD" || b!="JPY")throw new Exception("args");
  bool real=mode=="LIVE";year=real?2026:testerYear;activeFileName=year.ToString();
  pair.m5BarTime=real?liveBar:testerBar;pair.runId=8;if(!real && year==2026){pair.runId=9;}return real?live:tester;}
 bool loadCurrencyRanks(long id,int[] rows){calls++;rankYear=year;run=id;return ranksAvailable;}
 void copyCurrencyRanks(int[] ranks,Info info){info.rankCount=ranks.Length;}
 bool selectRankSource(int fromYear,string fromFileName){""" + select + r"""}
 int applyExactMode(int fromQueryStatus,Pair fromPairRankInfo,Info fromInfo){""" + exact + r"""}
""" + load + r"""
 void check(int status,int expectedYear,int expectedRun,string single=""){
  queryService=logger=this;calls=rankYear=searches=0;run=0;var result=new Info();
  DrawWorkload.ranks="";
  int expectedSearches=2,expectedCalls=1;
  if(single==""){
   loadLiveThenTester(600,"server",1,"USD","JPY",result);
   if(retained)throw new Exception("leaked comparison");
  }else{
   expectedSearches=1;
   loadSingleProfile(600,single=="TESTER","server",1,"USD","JPY",result);
   if(result.sourceMode!=single)throw new Exception("wrong profile");
  }
  if(expectedRun==0){expectedCalls=0;}
  if(DrawWorkload.ranks!=(expectedCalls>0?result.sourceMode:""))throw new Exception("selected rank timing");
  if(result.status!=status || rankYear!=expectedYear || run!=expectedRun || calls!=expectedCalls
     || searches!=expectedSearches || (calls>0 && result.sourceFileName!=rankYear.ToString()))
      throw new Exception("selection "+result.status+"/"+rankYear+"/"+run);
  if(status==3 && (result.pairRankInfo.runId!=run || (result.rankCount==8)!=ranksAvailable))
      throw new Exception("rank fallback");
 }
 public string Run(){
  check(3,2026,8);liveBar=300;check(3,2026,9);
  testerYear=2025;testerBar=100;check(3,2026,8);
  available=false;check(-1,0,0);available=true;
  live=1;check(3,2025,8);live=2;queryMode=1;check(2,0,0);
  liveBar=600;tester=1;check(3,2026,8);tester=-1;check(-1,0,0);live=tester=0;check(1,0,0);
  live=2;tester=2;queryMode=0;
  check(3,2026,8,"LIVE");check(3,2025,8,"TESTER");
  ranksAvailable=false;check(3,2026,8);check(3,2025,8,"TESTER");ranksAvailable=true;
  queryMode=1;check(2,0,0,"TESTER");
  live=0;check(1,0,0,"LIVE");live=-1;check(-1,0,0,"LIVE");check(-1,0,0);
  live=0;tester=1;check(2,0,0);
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(program, "(New-Object Choice).Run()"))


if __name__ == "__main__":
    unittest.main()
