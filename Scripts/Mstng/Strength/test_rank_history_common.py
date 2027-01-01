"""Run shared MQL rank-history decisions against deterministic times and sorted rows."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Database/Tests"))
from Common.rank_history_fixture import RANK, gap_search, rank_policy, rank_time
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp, struct_fixture


class RankHistoryCommonTests(unittest.TestCase):
    def test_intervals_and_reuse(self):
        policy = rank_policy("unchanged", "recheckStart")
        times = rank_time()
        program = """
using System;
""" + times + """public class Fixture {
""" + policy + """
 static void Check(bool ok){if(!ok)throw new Exception("rank history boundary");}
 public string Run(){
  Check(CurrencyStrengthHistoryTime.floorToM5(3619)==3600 && CurrencyStrengthHistoryTime.floorToM5(3899)==3600 && CurrencyStrengthHistoryTime.floorToM5(3900)==3900);
  Check(!CurrencyStrengthHistoryTime.isM5Start(0) && CurrencyStrengthHistoryTime.isM5Start(3600) && !CurrencyStrengthHistoryTime.isM5Start(3899) && CurrencyStrengthHistoryTime.floorToM5(3899,60)==3840);
  Check(CurrencyStrengthHistoryTime.displayStart(3600,1)==0 && CurrencyStrengthHistoryTime.displayStart(3600,1,300)==300);
  Check(CurrencyStrengthHistoryTime.displayStart(90000,1)==3600);
  Check(recheckStart(300,3000,2700,0)==2700 && recheckStart(300,3000,2700,2)==2400);
  Check(recheckStart(300,3000,900,2)==900 && recheckStart(300,3000,3300,0)==300);
  Check(unchanged(true,3,3,300,900,300,900));
  Check(!unchanged(false,3,3,300,900,300,900) && !unchanged(true,0,0,300,900,300,900));
  Check(!unchanged(true,4,3,300,900,300,900) && !unchanged(true,3,3,600,900,300,900));
  Check(!unchanged(true,3,3,300,1200,300,900));
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_entry_change_search_respects_m5_gaps_and_thirty_days(self):
        entry = RANK.parent / "Entry/CurrencyStrengthEntryGapDirectionEvaluator.mqh"
        evaluate = extracted_methods(entry.read_text(encoding="utf-8-sig"), ("evaluate",))
        delta = extracted_methods((RANK / "CurrencyStrengthRankDeltaEvaluator.mqh").read_text(encoding="utf-8-sig"),
                                  ("validRanks", "calculateGap", "calculateDelta", "directionForDelta"))
        info = (RANK / "CurrencyStrengthRankGapDirectionInfo.mqh").read_text(encoding="utf-8-sig")
        fields, reset = info.split("void reset()", 1)
        result = struct_fixture(fields + "void reset()" + reset.split("}", 1)[0] + "}\n};",
                                "CurrencyStrengthRankGapDirectionInfo", "reset")
        program = "using System;\n" + result + """
public class Fixture {
 public class CurrencyStrengthEntryCandidate {
  public string symbolName="USDJPY";
  public int baseLongMediumRank=1,quoteLongMediumRank=3,baseMediumShortRank=3,quoteMediumShortRank=1;
 }
 public class CurrencyStrengthAllRankPoint {
  public int runId=1,quote=3;
  public long m5BarTime;
  public int getLongMediumRank(string c){return c=="USD"?1:quote;}
  public int getMediumShortRank(string c){return c=="USD"?quote:1;}
 }
 static int ArraySize<T>(T[] points){return points.Length;}
 static int StringLen(string s){return s.Length;}
 static string StringSubstr(string s,int i,int n){return s.Substring(i,n);}
 static class CurrencyStrengthRankDeltaEvaluator {""" + delta + """}
""" + rank_time() + gap_search("CurrencyStrengthAllRankPoint") + evaluate + """
 public string Run(){
  const long target=3000000;
  var rows=new CurrencyStrengthAllRankPoint[8643];
  for(int i=0;i<rows.Length;i++)rows[i]=new CurrencyStrengthAllRankPoint{m5BarTime=target+(i-8641)*300};
  var candidate=new CurrencyStrengthEntryCandidate();
  var result=new CurrencyStrengthRankGapDirectionInfo();
  rows[0].quote=4; rows[8641].quote=5; rows[8642].quote=7;
  evaluate(rows,target,candidate,result);
  if(result.waiting || result.direction!=0 || !result.hasPrevious)throw new Exception("outside window");
  rows[1].quote=2;
  evaluate(rows,target,candidate,result);
  if(result.direction!=1 || result.directionChangedAt!=rows[2].m5BarTime || result.lastChangeAvailable)
   throw new Exception("boundary");
  evaluate(rows,target,candidate,result,false);
  if(result.direction!=-1 || result.previousGap!=-2)throw new Exception("short period");
  rows[8639].runId=0;
  evaluate(rows,target,candidate,result);
  if(result.waiting || result.direction!=0)throw new Exception("older gap");
  rows[8640].quote=9;
  evaluate(rows,target,candidate,result);
  if(!result.waiting || result.hasPrevious)throw new Exception("invalid previous");
  rows[8640].quote=2;
  evaluate(rows,target,candidate,result);
  if(result.directionChangedAt!=target || result.direction!=1)throw new Exception("immediate change");
  rows[8640].m5BarTime--;
  evaluate(rows,target,candidate,result);
  if(!result.waiting || result.hasPrevious)throw new Exception("missing previous");
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_live_priority_for_all_and_pair(self):
        service = ROOT / "Include/Mstng/Database/Service/CurrencyStrengthYearlyRankQueryService.mqh"
        merge = method(service.read_text(encoding="utf-8-sig"), "mergeRankPointsPreferLive")
        merge = re.sub(r"this\.logger\.error\(.*?;", "", merge, flags=re.S)
        merge = merge.replace("ArraySwap(fromDestination, ", "ArraySwap(ref fromDestination, ref ")
        merge = merge.replace("ArrayResize(fromDestination,", "ArrayResize(ref fromDestination,")
        program = """
using System;
public class Fixture {
 struct Point {public long m5BarTime;public bool live;}
 int ArraySize(Point[] rows){return rows.Length;}
 int ArrayResize(ref Point[] rows,int size){Array.Resize(ref rows,size);return size;}
 bool ArraySwap(ref Point[] left,ref Point[] right){var old=left;left=right;right=old;return true;}
 void ResetLastError(){}
 void logPointLimitExceeded(long start,long end,int limit){}
 bool Merge(bool fromPair, Point[] fromLivePoints, Point[] fromTesterPoints,
            long fromStartM5BarTime,long fromEndM5BarTime,int fromMaximumPointCount,ref Point[] fromDestination){
""" + merge + """
 }
 Point[] Rows(int mask,bool live){
  var rows=new System.Collections.Generic.List<Point>();
  for(int i=0;i<5;i++)if((mask & (1<<i))!=0)
    rows.Add(new Point{m5BarTime=300*(i+1),live=live});
  return rows.ToArray();
 }
 public string Run(){
  foreach(bool pair in new[]{true,false})for(int live=0;live<32;live++)for(int tester=0;tester<32;tester++){
   var output=new Point[0];
   if(!Merge(pair,Rows(live,true),Rows(tester,false),300,1500,5,ref output))throw new Exception("merge");
   int count=0;
   for(int i=0;i<5;i++)if(((live|tester)&(1<<i))!=0){
    var row=output[count++];
    if(row.m5BarTime!=300*(i+1)||row.live!=((live&(1<<i))!=0))throw new Exception("order/source");
   }
   if(output.Length!=count)throw new Exception("duplicate");
   if(count>1 && Merge(pair,Rows(live,true),Rows(tester,false),300,1500,count-1,ref output))
    throw new Exception("limit");
  }
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_exact_search_and_tail_replacement(self):
        entry = (RANK.parent / "Entry/CurrencyStrengthEntryGapDirectionProvider.mqh").read_text(encoding="utf-8-sig")
        replace_history = method(entry, "replaceHistory").replace("CurrencyStrengthHistoryCache::", "")
        replace_history = replace_history.replace("replaceTail(this.points,", "replaceTail(ref this.points,")
        cache = (RANK / "CurrencyStrengthHistoryCache.mqh").read_text(encoding="utf-8-sig")
        source = """
using System;
using datetime = System.Int64;
public class Fixture {
 struct Point {
  public long m5BarTime;
  public int revision;
  public bool isSame(Point other){return m5BarTime==other.m5BarTime && revision==other.revision;}
 }
 bool fail;
 int ArraySize(Point[] rows){return rows.Length;}
 int ArrayResize(ref Point[] rows,int count,int reserve){
  if(fail)return -1;
  Array.Resize(ref rows,count);
  return count;
 }
 int lowerBound(Point[] fromPoints,int fromStart,long fromTime){
""" + method(cache, "lowerBound") + """
 }
 int findExact(Point[] fromPoints,int fromStart,long fromM5BarTime,int fromPreviousPointIndex,int fromSeconds){
""" + method(cache, "findExact") + """
 }
 bool resizeTail(ref Point[] fromCache,int fromRequired,int fromReserve){
""" + method(cache, "resizeTail").replace("ArrayResize(fromCache,", "ArrayResize(ref fromCache,") + """
 }
 bool replaceTail(ref Point[] fromCache,int fromIndex,Point[] fromRows,int fromReserve){
""" + method(cache, "replaceTail").replace("resizeTail(fromCache,", "resizeTail(ref fromCache,") + """
 }
 Point[] points;
 bool replaceHistory(long fromFirstTime,long fromQueryStartTime,Point[] fromQueriedPoints){
""" + replace_history + """
 }
 public string Run(){
  var rows=new Point[6];
  long[] times={300,600,1200,1500,1800,2100};
  for(int i=0;i<times.Length;i++)rows[i].m5BarTime=times[i];
  foreach(int step in new[]{0,300})for(int start=0;start<=rows.Length;start++)
   for(int previous=-1;previous<=rows.Length;previous++)for(long bar=0;bar<=2400;bar+=300){
    int expected=Array.IndexOf(times,bar,start);
    if(findExact(rows,start,bar,previous,step)!=expected)throw new Exception("expired or missing point");
   }
  var tail=new[]{new Point{m5BarTime=1500,revision=4},new Point{m5BarTime=2400,revision=1}};
  points=(Point[])rows.Clone();
  if(!replaceHistory(600,1500,tail) || points.Length!=4 || points[0].m5BarTime!=600 ||
     points[1].m5BarTime!=1200 || points[2].revision!=4 || points[3].m5BarTime!=2400)
   throw new Exception("expiry and overlapping query");
  if(!replaceHistory(600,600,new Point[0]) || points.Length!=0)throw new Exception("empty refresh");
  fail=true;
  if(replaceTail(ref rows,3,tail,288)||rows.Length!=6||rows[3].revision!=0)throw new Exception("resize failure");
  fail=false;
  if(!replaceTail(ref rows,3,tail,288)||rows.Length!=5||rows[2].m5BarTime!=1200||
     rows[3].revision!=4||rows[4].m5BarTime!=2400)throw new Exception("replace");
  if(!replaceTail(ref rows,3,new Point[0],288)||rows.Length!=3)throw new Exception("clear tail");
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_history_controller_refresh_rules(self):
        path = ROOT / "Include/Mstng/Indicator/CurrencyStrengthRankHistory"
        base = (path / "CurrencyStrengthRankHistoryControllerBase.mqh").read_text(encoding="utf-8-sig")
        source = """
using System;
public class Fixture {
 long lastDisplayStartM5BarTime=300,lastCalculatedBarTime=900;
 bool needsFullRefresh(int fromTotal,int fromPrevious,long fromStart){
""" + method(base, "needsFullRefresh") + """
 }
 bool chartChanged(int fromTotal,int fromPrevious,long fromBar,long fromStart){
""" + method(base, "chartChanged") + """
 }
 public string Run(){
  if(!needsFullRefresh(4,0,300)||!needsFullRefresh(4,5,300)||!needsFullRefresh(4,4,0))
   throw new Exception("initial or extended history");
  if(needsFullRefresh(4,4,600)||chartChanged(4,4,900,300))throw new Exception("unchanged");
  if(!chartChanged(4,4,1200,300)||!chartChanged(4,4,900,600)||!chartChanged(5,4,900,300))
   throw new Exception("chart change");
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(source, "(New-Object Fixture).Run()"))

    def test_panel_cleanup_filters_active_and_retries_failures(self):
        path = ROOT / "Include/Mstng/Draw/Strength/CurrencyStrengthPanelCleanup.mqh"
        panel = path.read_text(encoding="utf-8-sig")
        program = """
using System;
using System.Collections.Generic;
public class Fixture {
 struct Family { public string prefix,active,legacy; }
 Family[] families = new Family[0];
 List<string> names = new List<string>{"Pair_1_text","Pair_10_text","Other","Old_3","Score_4","Score_5"};
 int scans, redraws;
 bool fail=true;
 int ObjectsTotal(long chart,int window,int type){scans++;return names.Count;}
 string ObjectName(long chart,int i,int window,int type){return names[i];}
 bool ObjectDelete(long chart,string name){return !(fail && name=="Old_3") && names.Remove(name);}
 void request(long chart){redraws++;}
 int StringFind(string name,string prefix){return name.IndexOf(prefix,StringComparison.Ordinal);}
 int ArraySize(Family[] list){return list.Length;}
 int ArrayResize(ref Family[] list,int size,int reserve){Array.Resize(ref list,size);return size;}
 bool add(string fromPrefix,string fromActive,string fromLegacy=""){
""" + method(panel,"add").replace("ArrayResize(this.", "ArrayResize(ref this.") + """
 }
 bool isObsolete(string fromName){
""" + method(panel,"isObsolete") + """
 }
 bool execute(long fromChartId){
""" + method(panel,"execute").replace("DrawChartRedrawBatch::request", "request") + """
 }
 public string Run(){
  if(add("","Pair_1_")||add("Pair_","Wrong_")||!add("Pair_","Pair_1_","Old_")||!add("Score_","Score_4"))
   throw new Exception("registration");
  if(execute(0)||scans!=1||redraws!=1||String.Join(",",names)!="Pair_1_text,Other,Old_3,Score_4")
   throw new Exception("cleanup");
  fail=false;
  if(!execute(0)||String.Join(",",names)!="Pair_1_text,Other,Score_4"||!execute(0)||redraws!=2)
   throw new Exception("retry");
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_label_retries_only_failed_fields_and_restores_missing_period(self):
        path = ROOT / "Include/Mstng/Draw/Strength/Label/CurrencyStrengthRankLabel.mqh"
        label = path.read_text(encoding="utf-8-sig")
        program = """
using System;
public class Fixture {
 int window=-1, lastSubWindow=-1, lastColor, finds, prepares, colors, texts, tips;
 bool colorReady, textReady, tooltipReady;
 long chartId=0;
 string objectName="name", lastText="", lastTooltip="";
 const int OBJPROP_COLOR=1, OBJPROP_TEXT=2, OBJPROP_TOOLTIP=3;
 Fixture redrawRequest=null;
 void request(){}
 void ChartRedraw(long chart){}
 int ObjectFind(long chart,string name){finds++;return window;}
 bool prepare(int target,int previous){prepares++;window=target;return true;}
 bool ObjectSetInteger(long chart,string name,int field,int value){colors++;return true;}
 bool ObjectSetString(long chart,string name,int field,string value){
  if(field==OBJPROP_TEXT)return ++texts>1;
  tips++;return true;
 }
 void reset(){
""" + method(label, "reset") + """
 }
 bool draw(int fromSubWindow,string fromText,int fromColor,bool fromCheckExistence=false,
           bool fromUseTooltip=false,string fromTooltip=""){
""" + method(label, "draw").replace("NULL", "null") + """
 }
 public string Run(){
  if(draw(1,"a",7,false,true,"tip")||!draw(1,"a",7,false,true,"tip")
      ||texts!=2||colors!=1||tips!=1||prepares!=1)throw new Exception("retry");
  if(!draw(1,"a",7,false,true,"tip")||finds!=2)throw new Exception("unchanged");
  window=-1;
  if(!draw(1,"a",7,true)||prepares!=2||texts!=3||colors!=2)throw new Exception("restore");
  if(!draw(2,"a",7,true)||prepares!=3||window!=2)throw new Exception("move");
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_m5_buffer_cache_is_local_to_each_update(self):
        base = (RANK / "CurrencyStrengthRankBuffersBase.mqh").read_text(encoding="utf-8-sig")
        fill = extracted_methods(base, ("fillChangedBuffers",))
        for arg in ("cachedM5BarTime", "cachedBufferIndex", "cachedPointIndex"):
            fill = re.sub(r"(?<!int )(?<!long )\b" + arg + r"\b", "ref " + arg, fill)
        program = """
using System;
""" + rank_time() + """
public class Fixture {
 long[] values={-1,-1,-1,-1,-1};
 int reads,copies;
 int getM5Seconds(){return 300;}
 void setBufferValues(int index,long time,long target,ref int hint){
  if(index==0 && hint!=-1)throw new Exception("hint leaked");
  values[index]=time>target?0:time;
  hint=index;
  reads++;
 }
 void copyBufferValues(int index,int cached){values[index]=values[cached];copies++;}
 void setCachedBufferValues(int fromBufferIndex,long fromBarM5Time,long fromTargetM5BarTime,
        ref long fromCachedM5BarTime,ref int fromCachedBufferIndex,ref int fromCachedPointIndex){
""" + method(base, "setCachedBufferValues").replace(", fromCachedPointIndex", ", ref fromCachedPointIndex") + """
 }
""" + fill + """
 public string Run(){
  long[] times={960,900,840,600,540};
  fillChangedBuffers(5,times,600,600,600,0);
  if(reads!=2||copies!=2||String.Join(",",values)!="0,0,600,600,-1")throw new Exception("full");
  fillChangedBuffers(5,times,900,600,900,0);
  if(reads!=3||copies!=3||String.Join(",",values)!="900,900,600,600,-1")throw new Exception("delta");
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_rank_boundaries_and_stale_label_cleanup(self):
        draw = ROOT / "Include/Mstng/Draw/Strength"
        validator = (RANK / "CurrencyStrengthRankValidator.mqh").read_text(encoding="utf-8-sig")
        cleanup = (draw / "Label/CurrencyStrengthRankLabelCleanup.mqh").read_text(encoding="utf-8-sig")
        prefix = (draw / "CurrencyStrengthPanelPrefix.mqh").read_text(encoding="utf-8-sig")
        program = """
using System;
public class Fixture {
 const double EMPTY_VALUE=double.MaxValue;
 const int OBJ_TEXT=1,OBJ_LABEL=2,OBJ_BUTTON=3;
 static class Constant {public const string PREFIX_FIXED="P_";}
 static string removed="";
 static int ObjectsDeleteAll(long chart,string name,int window,int type){
  if(chart!=7 || window!=2 || !name.StartsWith("P_CurrencyStrength"))throw new Exception("scope");
  removed+=name.Substring("P_CurrencyStrength".Length)+type+",";
  return name.EndsWith("LatestBase_") ? -1 : 0;
 }
 static string IntegerToString(int value){return value.ToString();}
 static int ObjectFind(long chart,string name){
  return name=="A_0_Panel" || name=="A_1_Title" ? 0 : -1;
 }
""" + extracted_methods(validator, ("isValidRank", "isActualRankBufferValue")) + """
""" + extracted_methods(cleanup, ("clear", "remove")).replace("ENUM_OBJECT", "int") + """
""" + extracted_methods(prefix, ("allocate",)).replace("int fromNextIndex", "ref int fromNextIndex") + """
 public string Run(){
  if(isValidRank(0)||!isValidRank(1)||!isValidRank(8)||isValidRank(9)
    ||isActualRankBufferValue(EMPTY_VALUE)||isActualRankBufferValue(0.9)||!isActualRankBufferValue(1)
    ||!isActualRankBufferValue(3.5)||!isActualRankBufferValue(8)||isActualRankBufferValue(8.1))
    throw new Exception("rank bounds");
  int next=0;
  if(allocate(7,"A_",ref next,"Title")!="A_2_"||allocate(7,"A_",ref next)!="A_3_")
    throw new Exception("prefix collision");
  if(clear(7,0,true)||removed!=""||!clear(7,2,true)
    ||removed!="AllLatest_1,AllRankSummary_2,RankPeriod_2,RankSource_2,RankReload_AllRank_3,")
    throw new Exception("all ranks");
  removed="";
  if(clear(7,2,false)
    ||removed!="LatestBase_1,LatestQuote_1,RankAlignment_2,RankSignal_2,RankPeriod_2,RankSource_2,RankReload_3,")
    throw new Exception("pair cleanup after error");
  return "OK";
 }
}
"""
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))

    def test_rank_query_binding_order_and_failure(self):
        path = ROOT / "Include/Mstng/Database/Dao/Strength/CurrencyStrengthResultDao.mqh"
        dao = path.read_text(encoding="utf-8-sig")
        program = """
using System;
public class Fixture {
 int failAt, next;
 string[] expected;
 bool DatabaseBind(int handle,int index,object value){
  if(handle!=17 || index!=next++ || value.ToString()!=expected[index])throw new Exception("binding order");
  return index!=failAt;
 }
""" + extracted_methods(dao, ("bindPair", "bindRankRange", "bindRankSource")) + """
 public string Run(){
  const int requestHandle=17,fromMaximumPointCount=9;
  const long fromStartM5BarTime=300,fromEndM5BarTime=900,fromTargetM5BarTime=900,fromSourceLogin=4400000000;
  const string fromBaseCurrency="USD",fromQuoteCurrency="JPY",fromCalculationVersion="weighted",
      fromSourceMode="LIVE",fromSourceServer="server";
"""
        for name, first, last in [
                ("findLatestPairRanksAtOrBefore", "USD,JPY,900", ""),
                ("findAllRankPointsInRange", "300,900", ",10"),
                ("findPairRankPointsInRange", "USD,JPY,300,900", ",10")]:
            body = method(dao, name)
            start = "int readLimit =" if last else "bool isBound ="
            binds = body[body.index(start):body.index("if (!isBound)")]
            program += 'expected="' + first + ',weighted,LIVE,server,4400000000' + last + '''".Split(',');
  for(failAt=-1;failAt<expected.Length;failAt++){
    next=0;
''' + binds + '''
    if(isBound!=(failAt<0)||next!=(failAt<0 ? expected.Length : failAt+1))
      throw new Exception("failure did not stop bindings");
  }
'''
        program += 'return "OK";}}'
        self.assertIn("OK", run_csharp(program, "(New-Object Fixture).Run()"))
