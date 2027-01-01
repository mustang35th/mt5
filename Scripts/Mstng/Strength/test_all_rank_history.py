"""Exercise the All Rank MQL decisions with simulated DB replies and chart events."""

from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database/Tests'))
from Common.rank_history_fixture import rank_policy
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

MSTNG = ROOT / 'Include/Mstng'
MODULE = MSTNG / 'Indicator/CurrencyStrengthAllRankHistory'
PROVIDER = (MSTNG / 'Strength/Rank/CurrencyStrengthAllRankHistoryProvider.mqh').read_text(encoding='utf-8-sig')
LABELS = (MODULE / 'CurrencyStrengthAllRankLabels.mqh').read_text(encoding='utf-8-sig')


class AllRankHistoryTests(unittest.TestCase):
    def test_buffers_and_selection(self):
        buffers = (MODULE / 'CurrencyStrengthAllRankBuffers.mqh').read_text(encoding='utf-8-sig')
        names = ['usd', 'jpy', 'eur', 'gbp', 'aud', 'nzd', 'cad', 'chf']
        expected = [cc + kind + 'RankBuffer' for kind in ['Display', 'Actual'] for cc in names]
        self.assertEqual(re.findall(r'initializeBuffer\((\d+), (\w+)\)', method(buffers, 'initializeBuffers')),
                         [(str(i), name) for i, name in enumerate(expected)])
        selection = (MODULE / 'CurrencyStrengthAllRankSelection.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('context.floorToM5(clickedTime)', method(selection, 'sendRankHistorySelection'))
        for direction in (-1, 1):
            self.assertIn(f'provider.adjacent(fromTime, {direction})', method(selection, 'publishRankHistorySelection'))

    def test_version_window_failures_and_recovery(self):
        source = r'''
using System;
using datetime = System.Int64;
public class Fixture {
 const int PERIOD_M5=5, CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR=-1,
    CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND=-2;
 public int intervalSeconds=15, unchanged, failures, missing;
 public bool tester;
 Fixture context, timing, rankQueryService, history;
 bool waiting,rankPointCacheReady,same=true;
 string queryProblem="";
 long successfulTarget,successfulStart,dataVersion,lastQueryTargetM5BarTime;
 ulong lastQueryTickCount, now;
 int rankPointStartIndex=0, calls, status=1;
 long revision=1, last;
 struct Point {
    public long m5BarTime;
    public bool isValid(){return true;}
    public bool isSame(Point other){return m5BarTime==other.m5BarTime;}
 }
 Point[] rankPoints=new Point[0];
 int ArraySize(Point[] points){return points.Length;}
 int getRankPointCount(){return rankPoints.Length;}
 int PeriodSeconds(int tf){return 300;}
 ulong GetTickCount64(){return now;}
 ulong GetMicrosecondCount(){return now*1000;}
 void record(ulong started){}
 long getObservationDataVersion(long begin,long end,ref bool sameConnection){
    sameConnection=same;return revision;
 }
 bool isSameRankPointDisplay(Point left,Point right){return left.isSame(right);}
 int ArrayResize(ref Point[] rows,int count,int reserve){Array.Resize(ref rows,count);return count;}
 void pruneRankPoints(long begin){}
 static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
'''
        service = (MSTNG / "Database/Service/CurrencyStrengthYearlyRankQueryService.mqh").read_text(encoding="utf-8-sig")
        source += "long getHistoryVersion(bool fromFullLoad,bool fromTester,long fromStart,long fromTarget,ref bool fromSameConnection){" + method(
            service, "getHistoryVersion").replace("fromTarget, fromSameConnection", "fromTarget, ref fromSameConnection") + "}"
        cache = (MSTNG / "Strength/Rank/CurrencyStrengthHistoryCache.mqh").read_text(encoding='utf-8-sig')
        source += "int lowerBound(Point[] fromPoints,int fromStart,long fromTime){" + method(cache, "lowerBound") + "}"
        source += "bool isCacheRangeChanged(int fromReplaceStartIndex,Point[] fromPoints,ref bool fromDisplayChanged){" + method(
            PROVIDER, "isCacheRangeChanged") + "}"
        source += "bool resizeTail(ref Point[] fromCache,int fromRequired,int fromReserve){" + method(
            cache, "resizeTail").replace("ArrayResize(fromCache,", "ArrayResize(ref fromCache,") + "}"
        source += "bool replaceTail(ref Point[] fromCache,int fromIndex,Point[] fromRows,int fromReserve){" + method(
            cache, "replaceTail").replace("resizeTail(fromCache,", "resizeTail(ref fromCache,") + "}"
        source += rank_policy("unchanged", "due", "waitingInterval", "recheckStart").replace("unchanged(", "unchangedRange(")
        for name, signature in [
                ('canSkipQuery', 'bool canSkipQuery(bool fromSameConnection,long fromVersion,long fromStart,long fromTarget)'),
                ('getRecheckStart', 'long getRecheckStart(long fromStart,long fromTarget,long fromLast)'),
                ('shouldRefreshRankPoints', 'bool shouldRefreshRankPoints(long fromTargetM5BarTime,bool fromTester)'),
                ('refreshRankPoints', 'bool refreshRankPoints(long fromStart,long fromTarget,ref long fromChangedStart,ref bool fromChanged,bool fromForce)'),
                ('loadRankPoints', 'bool loadRankPoints(long fromDisplayStartM5BarTime,long fromTargetM5BarTime,ref long fromChangedStartM5BarTime,ref bool fromDataChanged,bool fromForce)')]:
            body = method(PROVIDER, name).replace("CurrencyStrengthHistoryRefreshPolicy::", "").replace("unchanged(", "unchangedRange(")
            if name == 'loadRankPoints':
                body = body.replace("CurrencyStrengthHistoryCache::", "")
                body = body.replace("rankPoints, replaceStartIndex,", "ref rankPoints, replaceStartIndex,")
                # Replace only the DB fetch and logging. The production guards and cache commit run below.
                body = body[:body.index('CurrencyStrengthAllRankPoint queriedPoints')] + '''
                calls++;
                int queryStatus=status;
                Point[] queriedPoints=status==1 ? new Point[]{new Point{m5BarTime=last}} : new Point[0];
                ''' + body[body.index('if (queryStatus =='):]
                body = re.sub(r'context.logger\.(error|info)\(.*?;', '', body, flags=re.S)
                body = body.replace('fromTargetM5BarTime, sameConnection', 'fromTargetM5BarTime, ref sameConnection')
                body = body.replace('            displayRangeChanged\n', '            ref displayRangeChanged\n')
            if name == 'refreshRankPoints':
                body = body.replace('fromChangedStart, fromChanged,', 'ref fromChangedStart, ref fromChanged,')
                body = re.sub(r'context.timing.report\(.*?;', '', body)
            source += signature + '{' + body + '}\n'
        source += r'''
 bool Fetch(long target,bool force){
    long start=0;bool changed=false;
    return refreshRankPoints(300,target,ref start,ref changed,force);
 }
 void Exercise(){
    context=timing=rankQueryService=history=this;
    Check(getRecheckStart(300,3000,2700)==2400,"recent three");
    Check(getRecheckStart(300,3000,900)==900,"bridge missed intervals");
    Check(getRecheckStart(2700,3000,3000)==2700,"bounded by display");
    last=3000;
    Check(Fetch(3000,false)&&successfulStart==300,"initial");
    rankPoints=new Point[]{new Point{m5BarTime=300},new Point{m5BarTime=1800},new Point{m5BarTime=2700}};
    rankPointStartIndex=1;
    Check(Fetch(3000,false)&&successfulStart==2400&&calls==2,"changed range");
    Check(rankPoints.Length==3 && rankPoints[1].m5BarTime==1800 && rankPoints[2].m5BarTime==3000,"retain active prefix");
    rankPoints=new Point[]{rankPoints[2]};
    rankPointStartIndex=0;
    Check(Fetch(3000,false)&&calls==2&&unchanged==1,"skip unchanged");
    same=false;Check(Fetch(3000,false)&&calls==3,"connection changed");
    same=true;revision=0;Check(Fetch(3000,false)&&Fetch(3000,false)&&calls==5,"unavailable version");
    revision=2;Check(Fetch(3000,false)&&calls==6,"committed");
    status=-1;revision=3;Check(!Fetch(3000,false)&&rankPoints[0].m5BarTime==3000,"error retains");
    status=-2;revision=2;Check(!Fetch(3000,false)&&getRankPointCount()==1&&failures==2,"no DB retains");
    status=0;Check(Fetch(3000,false)&&getRankPointCount()==0&&queryProblem=="","valid empty result");
    now=4999;Check(!shouldRefreshRankPoints(3000,false),"too early");
    now=5000;Check(shouldRefreshRankPoints(3000,false)&&!shouldRefreshRankPoints(3000,true),"live retry only");
    status=1;revision=4;Check(Fetch(3300,false)&&waiting,"M5 advanced");
    last=3300;Check(Fetch(3300,true)&&successfulStart==300&&!waiting,"manual full reload");
    last=2700;Check(Fetch(2700,false)&&successfulStart==300,"rollback");
    tester=true;int before=calls;Fetch(2700,false);Fetch(2700,false);
    Check(calls==before+2,"no version skip in tester");
 }
 public static string Run(){new Fixture().Exercise();return "OK";}
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_ties_retry_scroll_and_visibility(self):
        schedule = (MSTNG / 'Draw/Strength/RankGap/DrawCurrencyStrengthRankGapSchedule.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
using datetime = System.Int64;
public class Fixture {
 class Schedule {bool pending;ulong pendingSince,lastCheck;
'''
        for name, signature in [('reset', 'void reset(ulong fromNow)'), ('request', 'void request(ulong fromNow)'),
                                ('isPending', 'bool isPending()'), ('takeDue', 'bool takeDue(ulong fromNow)')]:
            source += 'public ' + signature + '{' + method(schedule, name) + '}\n'
        source += r'''}
 class Visibility {public bool hidden,next;public bool canDefer(){return hidden;}public void refresh(ulong tick){hidden=next;}}
 Visibility visibility=new Visibility(); Schedule schedule=new Schedule();
 bool timerActive=true,rankPeriodLabelReady=false,latestRankLabelsDirty=false,ok=true;
 ulong now,retryAt; int draws,conversions;
 int[] latestRanks={1,2,3,4,5,6,7,8}; long latestRankBarTime=3000;
 ulong GetTickCount64(){return now;}
 void drawCachedLatestRankLabels(){draws++;latestRankLabelsDirty=false;rankPeriodLabelReady=true;}
 long getLatestRankLabelTime(int window,long stamp,double price,int offset,ref bool resolved){
    conversions++;resolved=ok;return stamp+offset;
 }
 static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
'''
        for name in ['onTimer', 'onChartChange']:
            source += 'void ' + name + '(){' + method(LABELS, name) + '}\n'
        body = method(LABELS, 'resolveLabelTimes')
        body = re.sub(r'(\w+) (\w+)\[(\d+)\];', r'\1[] \2=new \1[\3];', body)
        body = re.sub(r'ArrayInitialize\(.*?;', '', body).replace('48, resolved', '48, ref resolved')
        source += 'bool resolveLabelTimes(int fromSubWindow,long[] fromTimes){' + body + '}\n'
        source += r'''
 void Exercise(){
    long[] times=new long[8];
    Check(resolveLabelTimes(1,times)&&conversions==1&&times[7]==3018,"one conversion");
    latestRanks=new int[]{1,1,1,4,5,5,7,8};conversions=0;
    Check(resolveLabelTimes(1,times)&&conversions==3&&times[1]==times[5]&&times[2]==3114,"tied positions");
    ok=false;Check(!resolveLabelTimes(1,times),"unresolved coordinates");
    onChartChange();now=90;onChartChange();onTimer();Check(draws==0,"coalesce");
    now=100;onTimer();Check(draws==1&&rankPeriodLabelReady,"draw burst");
    visibility.next=true;now=200;onChartChange();now=400;onTimer();Check(draws==1,"hidden");
    visibility.next=false;now=500;onTimer();onTimer();Check(draws==2,"one restore without tick");
    latestRankLabelsDirty=true;retryAt=1500;now=1499;onTimer();Check(draws==2,"wait retry");
    now=1500;onTimer();Check(draws==3,"retry");
    timerActive=false;onChartChange();onTimer();Check(draws==4,"tester or timer fallback");
 }
 public static string Run(){new Fixture().Exercise();return "OK";}
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))
