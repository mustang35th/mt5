"""Exercise transfer validation and retry scheduling with deterministic file and clock APIs."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Database/Tests"))
from Common.rank_history_fixture import rank_policy
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class RankGapExchangeTests(unittest.TestCase):
    def test_transfer_and_retry(self):
        rank = ROOT / "Include/Mstng/Strength/Rank"
        display = ROOT / "Include/Mstng/Indicator/CurrencyStrengthRankDeltaHistory"
        exchange = (rank / "CurrencyStrengthRankDeltaExchange.mqh").read_text(encoding="utf-8-sig")
        controller = (display / "CurrencyStrengthRankDeltaHistoryController.mqh").read_text(encoding="utf-8-sig")
        read = method(exchange, "readRows").replace("datetime", "long")
        read = read.replace("CurrencyStrengthRankDeltaRow rows[];", "Row[] rows=null;")
        read = read.replace("sizeof(CurrencyStrengthRankDeltaRow)", "44UL")
        read = read.replace("ArrayResize(", "ArrayResize(ref ").replace(".unpack(toPoints", ".unpack(ref toPoints")
        program = """
using System;
public struct Point {
 public long runId,m5BarTime,updatedAt;
 public string sourceMode;
 public int baseLongMediumTermAverageRank,quoteLongMediumTermAverageRank;
 public int baseMediumShortTermAverageRank,quoteMediumShortTermAverageRank;
}
public struct Row {
 public long runId,barTime,updatedAt;
 public int source,baseLong,quoteLong,baseShort,quoteShort;
 public bool pack(Point fromPoint){""" + method(exchange, "pack") + """}
 public bool valid(){""" + method(exchange, "valid") + """}
 public void unpack(ref Point toPoint){""" + method(exchange, "unpack") + """}
}
public class Fixture {
 string key="same",savedKey="same";
 ulong clock=5000,deadline=6500,bytes=88;
 long saved=10,local=10;
 int count=2,readCount=2;
 Row[] file=new Row[2];
 ulong queryInterval=60000,refreshMilliseconds=60000;
 int StringLen(string text){return text.Length;}
 ulong GetTickCount64(){return clock;}
 long TimeLocal(){return local;}
 int reads;
 long FileReadLong(int h){return reads++==0?(long)deadline:saved;}
 string FileReadString(int h,int length){return savedKey;}
 int FileReadInteger(int h){return count;}
 ulong FileSize(int h){return bytes;}
 ulong FileTell(int h){return 0;}
 int ArrayResize<T>(ref T[] target,int size){Array.Resize(ref target,size);return size;}
 uint FileReadArray(int h,Row[] target,int start,int size){Array.Copy(file,target,size);return (uint)readCount;}
 bool readRows(int fromHandle,long fromStart,long fromEnd,ref Point[] toPoints){""" + read + """}
 """ + rank_policy("interval") + """
 ulong nextQueryInterval(bool fromAvailable,bool fromReset){""" + method(controller, "nextQueryInterval").replace("CurrencyStrengthHistoryRefreshPolicy::", "") + """}
 void verify(bool expected,string label){
  reads=0;
  Point[] output=new Point[0];
  if(readRows(1,300,900,ref output)!=expected)throw new Exception(label);
  if(!expected && output.Length!=0)throw new Exception("partial result");
  if(expected && (output.Length!=2 || output[0].m5BarTime!=300 || output[1].m5BarTime!=900
    || output[0].sourceMode!="LIVE" || output[1].sourceMode!="TESTER" || output[1].runId!=44
    || output[0].updatedAt!=444 || output[1].quoteMediumShortTermAverageRank!=7
    || output[1].baseLongMediumTermAverageRank!=3 || output[1].baseMediumShortTermAverageRank!=2
    || output[0].quoteLongMediumTermAverageRank!=4))throw new Exception("row parity");
 }
 public string Run(){
  Point point=new Point{runId=44,m5BarTime=300,updatedAt=444,sourceMode="LIVE",
   baseLongMediumTermAverageRank=3,quoteLongMediumTermAverageRank=4,
   baseMediumShortTermAverageRank=2,quoteMediumShortTermAverageRank=7};
  if(!file[0].pack(point))throw new Exception("pack live");
  point.sourceMode="TESTER";point.m5BarTime=900;
  if(!file[1].pack(point))throw new Exception("pack tester");
  verify(true,"valid missing middle");
  savedKey="other";verify(false,"scope");savedKey=key;
  clock=6500;verify(false,"expired");clock=4999;verify(false,"clock rollback");clock=5000;
  local=13;verify(false,"old file");local=10;
  count=4;verify(false,"oversize");count=2;
  bytes=87;verify(false,"truncated");bytes=88;
  readCount=1;verify(false,"short read");readCount=2;
  file[1].barTime=300;verify(false,"duplicate");file[1].barTime=901;verify(false,"time");
  file[1].barTime=900;file[1].baseLong=0;verify(false,"rank");file[1].baseLong=3;
  file[1].source=0;verify(false,"unknown mode");
  foreach(ulong delay in new ulong[]{5000,10000,20000,40000,60000,60000}){
   queryInterval=nextQueryInterval(false,delay==5000);
   if(queryInterval!=delay)throw new Exception("retry");
  }
  if(nextQueryInterval(true,true)!=60000 || nextQueryInterval(false,true)!=5000)
   throw new Exception("reset");
  return "PASS";
 }
}"""
        self.assertIn("PASS", run_csharp(program, "(New-Object Fixture).Run()"))


if __name__ == "__main__":
    unittest.main()
