"""Run the production rank band update against deterministic M5 observations."""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, run_csharp


def history_fixture():
    path = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Strength/ZigZagElliotRankDeltaBandHistory.mqh"
    text = path.read_text(encoding="utf-8-sig")
    structs = text[text.index("struct RankDeltaBandPeriod"):text.index("class ZigZagElliotRankDeltaBandHistory")]
    structs = re.sub(r"^    (?=(?:bool|int|datetime|RankDeltaBandPeriod) )", "    public ", structs, flags=re.M)
    body = text[text.index("    int getRevision()"):text.rindex("};")]
    body = body.replace("private:", "").replace("CurrencyStrengthRankDeltaHistoryProvider *provider;", "")
    body = body.replace("NULL", "null").replace("::", ".").replace("const ", "")
    body = body.replace("datetime &fromTime[]", "long[] fromTime")
    body = body.replace("ArrayRemove(this.bars,", "ArrayRemove(ref this.bars,")
    body = body.replace("ArrayResize(this.bars,", "ArrayResize(ref this.bars,")
    body = body.replace("RankDeltaBandPeriod empty = {};", "RankDeltaBandPeriod empty = new RankDeltaBandPeriod();")
    body = body.replace("RankDeltaBandPeriod &fromPrevious", "RankDeltaBandPeriod fromPrevious")
    body = body.replace("this.comparePeriod(empty, this.", "this.comparePeriod(empty, ref this.")
    body = re.sub(r"(this\.comparePeriod\(this\.[^,]+, )this\.", r"\1ref this.", body)
    body = body.replace("lookup, this.bars[", "ref lookup, ref this.bars[")
    body = body.replace("changedStart, changed);", "ref changedStart, ref changed);")
    body = body.replace("target, changedStart);", "target, ref changedStart);")
    body = body.replace("ZeroMemory(toPeriod);", "toPeriod=new RankDeltaBandPeriod();")
    body = re.sub(r"\b(int|bool|datetime|RankDeltaBandPeriod) &(\w+)", r"ref \1 \2", body)
    body = body.replace("MathMin(", "Math.Min(").replace("MathMax(", "Math.Max(")
    body = re.sub(r"toPeriod\.(baseRank|quoteRank|gap),", r"ref toPeriod.\1,", body).replace("gap, toLookup);", "gap, ref toLookup);")
    body = body.replace("oldCount, removed);", "oldCount, ref removed);")
    return (structs + API + body + CASES).replace("datetime", "long")


API = r"""
public class Fixture {
    RankDeltaBandBar[] bars=new RankDeltaBandBar[0];
    bool series,failRemove,failResize;
    ulong ticks=1;
    class Provider {
        public int points,startIndex=0,calls;
        public long correction;
        public void refresh(long start,long target,bool force,ref long changedStart,ref bool changed) {
            calls++; changed=correction>0;
            if(changed){changedStart=correction;points++;correction=0;}
        }
    }
    Provider provider=new Provider();
    class CurrencyStrengthRankDeltaEvaluator {
        public static bool evaluateGap(int version,int index,long time,bool lm,ref int a,ref int b,ref int gap,ref int lookup) {
            if(time==900 && lm)return false;
            gap=(int)(time/300)*(lm?1:-1)+version;
            return true;
        }
    }
    static int ArraySize<T>(T[] items){return items.Length;}
    bool ArrayGetAsSeries(long[] times){return series;}
    ulong GetTickCount64(){return ticks;}
    bool ArrayRemove(ref RankDeltaBandBar[] items,int start,int count){
        if(failRemove)return false;
        System.Array.Copy(items,count,items,0,items.Length-count);
        System.Array.Resize(ref items,items.Length-count);return true;
    }
    int ArrayResize(ref RankDeltaBandBar[] items,int count,int extra){
        if(failResize)return -1;
        System.Array.Resize(ref items,count);return count;
    }
    static void check(bool ok,string label){if(!ok)throw new System.Exception(label);}
"""


CASES = r"""
    bool apply(long[] times,int previous,long now){
        long[] input=(long[])times.Clone();
        if(series)System.Array.Reverse(input);
        return update(input.Length,previous,input,now);
    }
    void exercise(bool reverse){
        series=reverse;tester=true;refreshMilliseconds=1000;
        long[] times={300,360,600,900,1200};
        check(apply(times,0,0) && getRevision()==1 && provider.calls==1,"first update");
        check(bars[1].longMedium.delta==0 && bars[2].longMedium.direction==1 && bars[2].mediumShort.direction==-1,"two periods");
        check(!bars[3].longMedium.valid && !bars[4].longMedium.comparable && bars[4].mediumShort.comparable,"missing rank");
        check(apply(times,5,1200) && getRevision()==1 && provider.calls==1,"unchanged");
        times[1]=420;
        check(apply(times,0,1200) && bars[1].time==420 && getRevision()==2,"history correction");
        check(apply(times,5,600) && !bars[4].mediumShort.valid,"clock reversal");
        check(apply(times,5,1200) && bars[4].mediumShort.valid,"clock advance");
        tester=false;provider.correction=600;ticks+=1000;
        check(apply(times,5,1200) && bars[2].longMedium.gap==3 && bars[0].longMedium.gap==1,"late data");
        failRemove=true;
        check(!apply(times,5,2592600) && lastRatesTotal==0 && lastBarTime==0,"remove failure");
        failRemove=false;
        check(apply(times,5,2592600) && bars.Length==3 && !bars[0].longMedium.comparable,"rebuild");
        check(apply(times,5,2592900) && bars.Length==2 && !bars[0].mediumShort.comparable,"expiry");
        failResize=true;
        check(!apply(times,0,1200) && lastRatesTotal==0 && lastBarTime==0,"resize failure");
        failResize=false;
        check(apply(times,5,1200) && bars.Length==5,"resize retry");
    }
    public static string Run(){new Fixture().exercise(false);new Fixture().exercise(true);return "OK";}
}
"""


class RankDeltaBandHistoryTests(unittest.TestCase):
    def test_update_reuse_clock_and_recovery_in_both_time_orders(self):
        self.assertEqual("OK", run_csharp("using System;\n" + history_fixture(), "[Fixture]::Run()").strip())
