"""Exercise production LIVE/TESTER selection with year-specific rank sources."""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class SelectedStrengthTests(unittest.TestCase):
    def test_queries_only_selected_rank_source(self):
        service = ROOT / "Include/Mstng/Database/Service"
        provider = (service / "CurrencyStrengthExecutionInfoProvider.mqh").read_text(encoding="utf-8-sig")
        yearly = (service / "CurrencyStrengthYearlyRankQueryService.mqh").read_text(encoding="utf-8-sig")
        status = "ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS"
        load = method(provider, "loadLiveThenTester").replace("::", ".").replace(status, "int")
        load = re.sub(r"CurrencyStrengthPairRankInfo (\w+);", r"Pair \1=new Pair();", load)
        load = load.replace("CurrencyStrengthRankInfo ranks[];", "int[] ranks=new int[8];")
        load = load.replace("__FUNCTION__", '"test"').replace("ArrayResize(ranks, 0)", "ranks=new int[0]")
        exact = method(provider.replace(status, "int"), "applyExactMode")
        select = method(yearly, "selectRankSource").replace("fromYear, exists", "fromYear, ref exists")
        program = r"""
using System;
public class Choice {
 const int CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND=2,CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND=1,
 CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND=0,CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR=-1,
 CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=3,CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR=-1,
 CURRENCY_STRENGTH_EXECUTION_STATUS_DATABASE_NOT_FOUND=1,CURRENCY_STRENGTH_EXECUTION_STATUS_RECORD_NOT_FOUND=2,
 CURRENCY_STRENGTH_RANK_QUERY_MODE_EXACT=1;
 class CurrencyStrengthCalculationProfile {public static string getSourceMode(bool t){return t?"TESTER":"LIVE";}}
 class Pair {public long m5BarTime,runId;public void reset(){m5BarTime=runId=0;}}
 class Info {public string calculationVersion="v",sourceMode,sourceFileName;public Pair pairRankInfo;
  public int status;public long targetM5BarTime=600;}
 int live=2,tester=2,queryMode,year,calls,rankYear,liveBar=600,testerBar=600,testerYear=2026;
 long run;bool available=true;
 Choice queryService,logger;
 string activeFileName;
 void error(string source,string text){}
 int getActiveYear(){return year;}
 string getActiveFileName(){return activeFileName;}
 bool openForYear(int next,ref bool exists){exists=available;if(exists){year=next;activeFileName=year.ToString();}return true;}
 int findLatestPairRanksAtOrBefore(long time,string version,string mode,string server,long login,string a,string b,Pair pair){
  bool real=mode=="LIVE";year=real?2026:testerYear;activeFileName=year.ToString();
  pair.m5BarTime=real?liveBar:testerBar;pair.runId=8;if(!real && year==2026){pair.runId=9;}return real?live:tester;}
 bool loadCurrencyRanks(long id,int[] rows){calls++;rankYear=year;run=id;return true;}
 void copyCurrencyRanks(int[] ranks,Info info){}
 bool selectRankSource(int fromYear,string fromFileName){""" + select + r"""}
 int applyExactMode(int fromQueryStatus,Pair fromPairRankInfo,Info fromInfo){""" + exact + r"""}
 void loadLiveThenTester(long fromTargetM5BarTime,string fromSourceServer,long fromSourceLogin,
   string fromBaseCurrency,string fromQuoteCurrency,Info fromInfo){""" + load + r"""}
 void check(int status,int expectedYear,int expectedRun){
  queryService=logger=this;calls=rankYear=0;run=0;var result=new Info();
  loadLiveThenTester(600,"server",1,"USD","JPY",result);
  if(result.status!=status||rankYear!=expectedYear||run!=expectedRun||calls!=(expectedRun==0?0:1)
     || (calls>0 && result.sourceFileName!=rankYear.ToString()))throw new Exception("selection "+result.status+"/"+rankYear+"/"+run);
 }
 public string Run(){
  check(3,2026,8);liveBar=300;check(3,2026,9);
  testerYear=2025;testerBar=100;check(3,2026,8);
  available=false;check(-1,0,0);available=true;
  live=1;check(3,2025,8);live=2;queryMode=1;check(2,0,0);
  liveBar=600;tester=1;check(3,2026,8);tester=-1;check(-1,0,0);live=tester=0;check(1,0,0);
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(program, "(New-Object Choice).Run()"))


if __name__ == "__main__":
    unittest.main()
