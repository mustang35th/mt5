"""Exercise production LIVE/TESTER selection with year-specific rank sources."""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.rank_history_fixture import adapt_delta_cache, gap_search, rank_policy, rank_time
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp, struct_fixture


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
        code = code.replace("SqliteContextResources.closeDatabase(", "SqliteContextResources.closeDatabase(ref ")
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
 static ulong GetMicrosecondCount(){return clock;}
 class Stats {public bool recordOperation(string name,ulong started,bool success){return success;}}
 Stats switchStats=new Stats();
 static class SqliteContextResources {
  public static SqliteDatabase openDatabase(string file,bool common,bool readOnly){
   if(!readOnly)throw new Exception("read only");
   var db=new SqliteDatabase(file,common);
   if(db.openReadOnly())return db;
   db.dispose();return null;
  }
  public static void closeDatabase(ref SqliteDatabase db){if(db!=null)db.dispose();db=null;}
 }
 Timings logger;
 void error(string method,string text){}
 void info(string method,string text){}
 string StringFormat(string pattern,params object[] args){return pattern;}
 string TimeToString(long time,int mode){return "";}
 static class DatabaseYear {public static bool exists(string name,bool common){return !missing;}}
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

    def gap_fixture(self):
        directory = ROOT / "Include/Mstng/Strength/Rank"

        def source(name):
            return (directory / (name + ".mqh")).read_text(encoding="utf-8-sig")

        provider = source("CurrencyStrengthRankGapDirectionProvider")
        self.assertIn("const bool fromUseRecentHistoryFirst = false", provider)
        states = re.search(r"enum CurrencyStrengthGapHistoryState\s*\{([^}]+)\}", provider)[1]
        state_values = ",".join(f"{name.strip()}={index}" for index, name in enumerate(states.split(",")))
        provider = provider.replace("CurrencyStrengthGapHistoryState", "int")
        provider = provider.replace("void load(", "void loadSingle(", 1).replace(") const {", ") {")
        load = extracted_methods(provider, ("loadSingle", "load", "refreshHistory", "inspectHistory", "rememberBreak"))
        load = load.replace("this.load(fromExecutionInfo, fromLongMediumResult)", "this.loadSingle(fromExecutionInfo, ref fromLongMediumResult)")
        load = load.replace("CurrencyStrengthRankGapDirectionInfo from", "ref CurrencyStrengthRankGapDirectionInfo from")
        load = load.replace("bool fromChanged", "ref bool fromChanged").replace("targetTime, historyChanged", "targetTime, ref historyChanged")
        load = load.replace("changedStart, ", "ref changedStart, ref ")
        load = re.sub(r"fromLongMedium, (previousGap|olderGap)\)", r"fromLongMedium, ref \1)", load)
        delta = extracted_methods(source("CurrencyStrengthRankDeltaEvaluator"),
                                  ("findIndex", "evaluateGap", "getGap", "evaluatePointGap", "validRanks",
                                   "calculateGap", "calculateDelta", "directionForDelta"))
        delta = re.sub(r"\bint (fromBaseRank|fromQuoteRank|fromGap|fromCurrentIndex)\b", r"ref int \1", delta)
        delta = delta.replace("baseRank, quoteRank, fromGap)", "ref baseRank, ref quoteRank, ref fromGap)")
        delta = delta.replace("fromBaseRank, fromQuoteRank, fromGap)", "ref fromBaseRank, ref fromQuoteRank, ref fromGap)")
        direction = extracted_methods(source("CurrencyStrengthRankGapDirectionEvaluator"), ("evaluate", "updateDirection"))
        program = "using System;\n"
        point = source("CurrencyStrengthPairRankPoint").replace(") const {", ") {")
        program += struct_fixture(point, "CurrencyStrengthPairRankPoint", "reset", ("isSameDisplay", "isSame"))
        name = "CurrencyStrengthRankGapDirectionInfo"
        fields, reset = source(name).split("void reset()", 1)
        program += struct_fixture(fields + "void reset()" + reset.split("}", 1)[0] + "}\n};", name, "reset")
        program += r"""
public class Gap {
 const int """ + state_values + r""";
 static int ArraySize<T>(T[] values){return values.Length;}
 static class CurrencyStrengthDatabaseFileResolver {
  public static int getYear(long time){return new DateTime(1970,1,1).AddSeconds(time).Year;}
 }
 static class CurrencyStrengthRankDeltaEvaluator {""" + delta + r"""}
 """ + rank_time() + gap_search("CurrencyStrengthPairRankPoint") + r"""
 static class CurrencyStrengthRankGapDirectionEvaluator {""" + direction + r"""}
 const int workloadStrengthGap=1;
 const string strengthGapExtendedFlat="F",strengthGapExtendedYear="Y",
  strengthGapStoppedMissing="M",strengthGapStoppedBreak="B";
 static class DrawWorkload {
  public static int calls;
  public static string reasons;
  public static void recordCheck(string reason){reasons+=reason;}
  public static ulong startStrengthPart(){return 23;}
  public static void recordStrengthPart(int group,ulong started){
   if(group!=workloadStrengthGap || started!=23)throw new Exception("gap timing");
   calls++;
  }
 }
 const long Target=1795500000;
 long targetM5BarTime=Target,lastQueryTarget,runId=1,recentHistoryStart,recheckM5Time;
 string baseCurrency="USD",quoteCurrency="JPY",calculationVersion="v";
 int historyRevision,startIndex=0,cachedMediumShortHistoryRevision,currentGap=2,mediumGap=2;
 ulong tick=1,lastQueryTicks,refreshMilliseconds=15000;
 bool tester,querySucceeded,cachedResultReady,cachedMediumShortResultReady,useRecentHistoryFirst=true,splitByYear=true;
 Gap pairRankInfo,history;
 CurrencyStrengthPairRankPoint[] points;
 CurrencyStrengthRankGapDirectionInfo cachedResult,cachedMediumShortResult,lm,ms;
 bool isExactM5Bar(){return true;}
 bool prepareHistory(){return true;}
 int getLongMediumRankDifference(){return currentGap;}
 int getMediumShortRankDifference(){return mediumGap;}
 ulong GetTickCount64(){return tick;}
""" + load
        return program.replace("CurrencyStrengthExecutionInfo", "Gap").replace("MathMax", "Math.Max")

    def test_gap_history_timing_only_on_refresh_attempts(self):
        program = self.gap_fixture() + r"""
 string queries="",failure="",scenario="";
 bool modified=true;
 bool refresh(long first,long last,bool force,ref long start,ref bool changed,bool metadata,long recheck){
  string range=first==Math.Min(Target,targetM5BarTime)-86400?"S":"F";
  if(last!=targetM5BarTime-300 || force || (range=="F" && first!=targetM5BarTime-30*86400))
   throw new Exception("history bounds");
  queries+=range;
  changed=false;
  if(range==failure)return false;
  changed=modified;
  if(!modified)return true;
  int count=(int)((last-first)/300+1);
  if(scenario=="empty")count=0;
  if(scenario=="one")count=1;
  bool broken=scenario=="break" || (scenario=="refill" && range=="S");
  if(broken || scenario=="missing" || scenario=="boundary")count--;
  points=new CurrencyStrengthPairRankPoint[count];
  for(int i=0;i<count;i++){
   int age=count-i;
   if((broken && age>=3) || scenario=="missing" || (scenario=="boundary" && age>=288))age++;
   points[i]=new CurrencyStrengthPairRankPoint{runId=1,m5BarTime=targetM5BarTime-age*300,
    baseLongMediumTermAverageRank=1,quoteLongMediumTermAverageRank=age==1?3:2,
    baseMediumShortTermAverageRank=1,quoteMediumShortTermAverageRank=age>288?2:age==1 && scenario!="flat"?3:4};
   if(broken && age<=2)points[i].quoteMediumShortTermAverageRank=3;
   if((scenario=="mixed" || scenario=="boundary") && age<=288)points[i].quoteMediumShortTermAverageRank=4;
  }
  if(scenario=="invalid")points[count-1].baseMediumShortTermAverageRank=9;
  if(scenario=="mixed")points[count-1].baseLongMediumTermAverageRank=0;
  return true;
 }
 void Read(string expected,bool ok=true,string reasons=""){
  history=pairRankInfo=this;
  lm=new CurrencyStrengthRankGapDirectionInfo();ms=new CurrencyStrengthRankGapDirectionInfo();
  queries="";DrawWorkload.calls=0;DrawWorkload.reasons="";
  load(this,ref lm,ref ms);
  if(queries!=expected || DrawWorkload.calls!=(expected==""?0:1) || querySucceeded!=ok)
   throw new Exception("refresh "+scenario+" expected "+expected+" got "+queries);
  if(DrawWorkload.reasons!=reasons)throw new Exception("reasons "+scenario+" expected "+reasons+" got "+DrawWorkload.reasons);
  if(!ok && (!lm.enabled || !lm.waiting || !lm.currentAvailable || !ms.waiting))throw new Exception("failure");
 }
 void CompareFull(){
  var full=new Gap{scenario=scenario,currentGap=currentGap,mediumGap=mediumGap,targetM5BarTime=targetM5BarTime,
    useRecentHistoryFirst=false};
  full.Read("F");
  foreach(var field in typeof(CurrencyStrengthRankGapDirectionInfo).GetFields()){
   if(!Equals(field.GetValue(lm),field.GetValue(full.lm)) || !Equals(field.GetValue(ms),field.GetValue(full.ms)))
    throw new Exception("different full history result "+scenario+" "+field.Name);
  }
 }
 public string Run(){
  new Gap{useRecentHistoryFirst=false}.Read("F");
  const long January=1768003200;
  new Gap{targetM5BarTime=January}.Read("F",true,"Y");
  new Gap{targetM5BarTime=January,failure="F"}.Read("F",false,"Y");
  new Gap{targetM5BarTime=January,splitByYear=false}.Read("S");
  Read("S");Read("");
  if(historyRevision!=1 || lm.direction!=1 || ms.direction!=-1 || ms.directionChangedAt!=Target-300)
   throw new Exception("short history or cached directions");
  currentGap=1;Read("");if(lm.direction!=-1 || lm.directionChangedAt!=Target)throw new Exception("current revision");
  tick+=15000;scenario="flat";Read("SF",true,"F");
  if(historyRevision!=2 || ms.previousGap!=3 || ms.direction!= -1)throw new Exception("corrected tail");
  var flat=new Gap{scenario="flat",mediumGap=3};flat.Read("SF",true,"F");
  var normal=new Gap{scenario="flat",mediumGap=3,useRecentHistoryFirst=false};normal.Read("F");
  if(flat.ms.direction!=1 || flat.ms.direction!=normal.ms.direction || flat.ms.directionChangedAt!=Target-86400
    || flat.ms.directionChangedAt!=normal.ms.directionChangedAt || flat.ms.previousGap!=normal.ms.previousGap)
   throw new Exception("full history parity");
  var invalid=new Gap{scenario="invalid"};invalid.Read("S",true,"M");
  if(invalid.lm.waiting || !invalid.ms.waiting)throw new Exception("independent periods");
  invalid.CompareFull();
  var mixed=new Gap{scenario="mixed",mediumGap=3};mixed.Read("SF",true,"F");mixed.CompareFull();
  if(!mixed.lm.waiting || mixed.ms.direction!=1)throw new Exception("independent expansion");
  var broken=new Gap{scenario="break"};broken.Read("S",true,"B");broken.CompareFull();
  if(broken.lm.direction!=1 || broken.ms.waiting || broken.ms.direction!=0)throw new Exception("broken history");
  broken.tick+=15000;broken.modified=false;broken.Read("S");
  broken.tick+=15000;broken.modified=true;broken.scenario="refill";broken.Read("SF");broken.CompareFull();
  if(broken.ms.direction!=-1)throw new Exception("backfilled history after tail correction");
  var boundary=new Gap{scenario="boundary",mediumGap=3};boundary.Read("S",true,"B");boundary.CompareFull();
  foreach(string missing in new[]{"missing","empty"}){
   var missingCase=new Gap{scenario=missing};missingCase.Read("S",true,"M");
   if(!missingCase.lm.waiting || !missingCase.ms.waiting)throw new Exception("missing previous M5");
   missingCase.CompareFull();
   missingCase.scenario="";missingCase.Read("");missingCase.tick+=15000;missingCase.Read("S");
   missingCase.CompareFull();
  }
  var one=new Gap{scenario="one"};one.Read("S",true,"B");
  if(one.lm.waiting || !one.lm.hasPrevious || one.lm.direction!=0)throw new Exception("unknown direction");
  one.CompareFull();
  var retry=new Gap();retry.Read("S");retry.tick+=15000;retry.failure="F";retry.scenario="flat";
  retry.Read("SF",false,"F");retry.Read("",false);retry.tick+=15000;retry.failure="";retry.modified=false;retry.Read("F");
  if(retry.ms.previousGap!=3)throw new Exception("stale result after failed expansion");
  var failed=new Gap{failure="S"};failed.Read("S",false);failed.Read("",false);
  failed.tick+=15000;failed.failure="";failed.Read("S");
  var testerCase=new Gap{tester=true};testerCase.Read("S");testerCase.tick+=15000;testerCase.Read("");
  testerCase.targetM5BarTime+=300;testerCase.Read("S");testerCase.targetM5BarTime-=600;testerCase.Read("F");
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(program, "(New-Object Gap).Run()"))

    def test_gap_backfill_with_unchanged_tail(self):
        # Keep both production providers and replace just the DB range query with time-filtered rows.
        path = ROOT / "Include/Mstng/Strength/Rank/CurrencyStrengthRankDeltaHistoryProvider.mqh"
        source = path.read_text(encoding="utf-8-sig").replace(") const {", ") {")
        methods = extracted_methods(source, ("refreshForChart", "refresh", "replaceRange", "lowerBound", "prune",
                                             "sameDisplay", "fail"))
        methods = adapt_delta_cache(methods)
        methods = methods.replace("CurrencyStrengthHistoryRefreshPolicy.", "") + rank_policy("unchanged")
        limit = (path.parent / "CurrencyStrengthHistoryTime.mqh").read_text(encoding="utf-8-sig")
        methods = methods.replace("CurrencyStrengthHistoryTime.pointLimit", "pointLimit") + (
            "long pointLimit(long fromStart,long fromTarget){" + method(limit, "pointLimit") + "}")
        methods = methods.replace("ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS", "int")
        methods = methods.replace("CurrencyStrengthRankDeltaExchange *", "CurrencyStrengthRankDeltaExchange ")
        methods = methods.replace("long fromChangedStart,", "ref long fromChangedStart,")
        methods = methods.replace("bool fromSkipped,", "ref bool fromSkipped,")
        methods = methods.replace("fromForce, fromChangedStart, fromChanged,", "fromForce, ref fromChangedStart, ref fromChanged,")
        methods = methods.replace("fromTarget, sameConnection)", "fromTarget, ref sameConnection)")
        methods = re.sub(r",\s*queriedPoints\);", ", ref queriedPoints);", methods)
        methods = methods.replace("long fromChangedStartM5Time,", "ref long fromChangedStartM5Time,")
        methods = methods.replace("bool fromChanged,", "ref bool fromChanged,")
        methods = methods.replace("queriedPoints, rangeChanged,", "queriedPoints, ref rangeChanged, ref")
        methods = methods.replace("CurrencyStrengthPairRankPoint queriedPoints[];", "CurrencyStrengthPairRankPoint[] queriedPoints=null;")
        methods = methods.replace("ArrayResize(this.points,", "ArrayResize(ref this.points,")
        methods = methods.replace("ArrayFree(this.points);", "Array.Resize(ref this.points, 0);")
        program = self.gap_fixture() + methods + r"""
 const int ACCOUNT_SERVER=0, ACCOUNT_LOGIN=1, CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR=-1,
  CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND=0,CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND=2;
 public class CurrencyStrengthRankDeltaExchange {
  public bool hit;public int published;public CurrencyStrengthPairRankPoint[] stored;
  public bool receive(long start,long end,string basis,string quote,ref CurrencyStrengthPairRankPoint[] result){
   if(hit)result=stored;
   return hit;
  }
  public bool wasReceived(){return hit;}
  public void publish(CurrencyStrengthPairRankPoint[] result){published++;stored=result;}
 }
 long chartVersion,version=7;bool same=true;
 long getObservationDataVersion(long start,long end,ref bool reuse){reuse=same;return version;}
 bool preferLive=true,ready,error,failQuery;
 string sourceMode="LIVE",statusText;
 long cacheStartM5Time,targetM5Time,queriedStart,observationVersion;
 int queryCount;
 Gap queryService{get{return this;}}
 string AccountInfoString(int key){return "server";}
 long AccountInfoInteger(int key){return 1;}
 static int ArrayResize<T>(ref T[] items,int size,int reserve=0){Array.Resize(ref items,size);return size;}
 CurrencyStrengthPairRankPoint[] rows;
 int findHistory(long first,long last,string version,string mode,string server,long login,
        bool live,bool pair,string basis,string quote,ref CurrencyStrengthPairRankPoint[] result){
  if(!pair||live!=preferLive||mode!=sourceMode||basis!=baseCurrency||quote!=quoteCurrency)
   throw new Exception("pair query mode");
  long limit=pointLimit(first,last);
  queryCount++;queriedStart=first;
  result=Array.FindAll(rows,row=>row.m5BarTime>=first && row.m5BarTime<=last);
  if(last!=targetM5BarTime-300 || result.Length>limit)throw new Exception("query bounds");
  if(failQuery){return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;}
  return 2;
 }
 CurrencyStrengthPairRankPoint Row(int age,int longGap,int shortGap){
  return new CurrencyStrengthPairRankPoint{runId=1,m5BarTime=targetM5BarTime-age*300,
   baseLongMediumTermAverageRank=1,quoteLongMediumTermAverageRank=1+longGap,
   baseMediumShortTermAverageRank=1,quoteMediumShortTermAverageRank=1+shortGap};
 }
 void Read(long seconds,int expectedCount=1){
  tick+=15000;queryCount=0;
  observationVersion=7;
  history=pairRankInfo=this;
  lm=new CurrencyStrengthRankGapDirectionInfo();ms=new CurrencyStrengthRankGapDirectionInfo();
  load(this,ref lm,ref ms);
  if(queryCount>0 && observationVersion!=0)throw new Exception("ordinary query retained the observation version");
  if(queryCount!=expectedCount || (expectedCount>0 && queriedStart!=targetM5BarTime-seconds))
   throw new Exception("range "+queryCount+" "+(targetM5BarTime-queriedStart)+" expected "+seconds);
 }
 public string Chart(){
  points=new CurrencyStrengthPairRankPoint[0];
  rows=new[]{Row(3,1,3),Row(1,2,2)};
  long first=Target-86400,last=Target-300,changedStart=0;
  bool changed=false,skipped=false;
  var channel=new CurrencyStrengthRankDeltaExchange();
  if(!refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel)
   || !changed || skipped || channel.published!=1 || queryCount!=1)throw new Exception("initial query");
  var peer=new Gap{points=new CurrencyStrengthPairRankPoint[0]};
  channel.hit=true;
  if(!peer.refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel)
   || !changed || peer.queryCount!=0 || peer.points.Length!=2 || peer.points[0].quoteMediumShortTermAverageRank!=4)
   throw new Exception("shared ranks");
  channel.hit=false;
  refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel);
  if(queriedStart!=last-600 || queryCount!=2)throw new Exception("recent three slots");
  refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel);
  if(changed || !skipped || queryCount!=2)throw new Exception("unchanged");
  rows=new[]{Row(3,1,3),Row(2,2,2),Row(1,2,2)};version++;
  refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel);
  if(skipped || !changed || points.Length!=3 || changedStart!=last-600)throw new Exception("late rank");
  same=false;
  refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel);
  if(skipped || queryCount!=4)throw new Exception("new connection");
  same=true;version=0;
  refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel);
  if(skipped || queryCount!=5)throw new Exception("unknown version");
  channel.hit=true;failQuery=true;
  if(refreshForChart(first,last,true,ref changedStart,ref changed,ref skipped,channel)
   || !error || points.Length!=3 || queriedStart!=first || queryCount!=6)throw new Exception("force bypass and retention");
  failQuery=false;
  if(!refreshForChart(first,last,false,ref changedStart,ref changed,ref skipped,channel)
   || error || queryCount!=7)throw new Exception("query on recovery");
  return "PASS";
 }
 public string Backfill(){
  points=new CurrencyStrengthPairRankPoint[0];
  rows=new[]{Row(3,1,3),Row(1,2,2)};
  Read(86400);
  if(lm.waiting || ms.waiting || lm.direction!=0 || ms.direction!=0)throw new Exception("initial break");
  Read(600);failQuery=true;Read(600);
  if(!lm.waiting || !ms.waiting || !error || statusText!="取得失敗")throw new Exception("query failed");
  failQuery=false;rows=new[]{Row(3,1,3),Row(2,1,3),Row(1,2,2)};
  Read(600);
  if(lm.direction!=1 || ms.direction!=-1 || lm.directionChangedAt!=Target-300 || historyRevision!=2)
   throw new Exception("unchanged tail hides late row");
  Read(300);
  var year=new Gap{targetM5BarTime=1768003200,points=new CurrencyStrengthPairRankPoint[0]};
  year.rows=new[]{year.Row(3,2,8),year.Row(2,8,2),year.Row(1,2,2)};
  year.Read(30*86400);
  year.rows=new[]{year.Row(3,2,3),year.Row(2,1,2),year.Row(1,2,2)};
  year.Read(900);
  if(year.lm.direction!=1 || year.ms.direction!=-1 || year.ms.directionChangedAt!=year.targetM5BarTime-600)
   throw new Exception("earlier of the two invalid ranks");
  year.Read(300);
  var one=new Gap{points=new CurrencyStrengthPairRankPoint[0]};
  one.rows=new[]{one.Row(1,2,2)};one.Read(86400);
  one.rows=new[]{one.Row(2,1,3),one.Row(1,2,2)};one.Read(600);
  if(one.lm.direction!=1 || one.ms.direction!=-1)throw new Exception("missing first row");
  var testerCase=new Gap{tester=true,points=new CurrencyStrengthPairRankPoint[0]};
  testerCase.rows=new[]{Row(3,1,3),Row(1,2,2)};testerCase.Read(86400);testerCase.Read(0,0);
  if(testerCase.recheckM5Time!=0)throw new Exception("tester must keep tail-only refresh");
  return "PASS";
 }
}"""
        result = run_csharp(program, "(New-Object Gap).Backfill(); (New-Object Gap).Chart()")
        self.assertEqual(result.count("PASS"), 2)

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
