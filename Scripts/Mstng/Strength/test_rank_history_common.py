"""Run shared MQL rank-history decisions against deterministic times and sorted rows."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Database/Tests"))
from Common.rank_history_fixture import RANK, rank_policy
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp


class RankHistoryCommonTests(unittest.TestCase):
    def test_intervals_and_reuse(self):
        time = (RANK / "CurrencyStrengthHistoryTime.mqh").read_text(encoding="utf-8-sig")
        policy = rank_policy("unchanged", "recheckStart")
        times = extracted_methods(time, ("floorToM5", "displayStart"))
        program = """
using System;
public class Fixture {
""" + policy + times + """
 static void Check(bool ok){if(!ok)throw new Exception("rank history boundary");}
 public string Run(){
  Check(floorToM5(3619)==3600 && floorToM5(3899)==3600 && floorToM5(3900)==3900);
  Check(displayStart(3600,1)==0 && displayStart(3600,1,300)==300);
  Check(displayStart(90000,1)==3600);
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
