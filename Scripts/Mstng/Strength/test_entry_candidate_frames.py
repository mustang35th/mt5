"""Exercise CurrencyStrengthElliot's MQL candidate methods with the shared C# adapter."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Database/Tests"))
from Common.test_m5_observation_history_reader import method, run_csharp

BASE = ROOT / "Include/Mstng"
ENTRY = BASE / "Strength/Entry"
CANDIDATE = (ENTRY / "CurrencyStrengthEntryCandidate.mqh").read_text(encoding="utf-8-sig")
TRACKER = (ENTRY / "CurrencyStrengthEntryAndTracker.mqh").read_text(encoding="utf-8-sig")
DRAW = (BASE / "Draw/Strength/DrawCurrencyStrengthEntryCandidateList.mqh").read_text(encoding="utf-8-sig")
EMA = (BASE / "Strength/Ema/CurrencyStrengthH1EmaProvider.mqh").read_text(encoding="utf-8-sig")


def wrap(source, signature):
    name = signature.split("(")[0].split()[-1]
    body = method(source, name).replace("ENUM_TIMEFRAMES frames[]", "int[] frames")
    body = body.replace("string labels[]", "string[] labels")
    body = body.replace("ArraySize(this.states)", "this.states.Length")
    body = body.replace("ArrayResize(this.states,", "Resize(ref this.states,").replace("MathMin", "Math.Min")
    return "public " + signature + "{" + body + "}\n"


class CandidateTests(unittest.TestCase):
    def test_default_filter_is_all_frames_and_gmo(self):
        constructor = method(DRAW, "DrawCurrencyStrengthEntryCandidateList")
        self.assertIn("this.frameFilter = 1;", constructor)
        self.assertIn("this.gmoOnly = true;", constructor)

    def test_frame_directions_filters_and_new(self):
        fixture = r"""
using System;
public class Api {
 public const int PERIOD_H1=16385,PERIOD_M15=15,PERIOD_M5=5,PERIOD_M1=1;
}
public class Candidate:Api {
 public string symbolName="USDJPY";
 public bool isBuy,h1EmaAvailable=true,h4EmaAvailable=true,h1EmaIsBuy,h1EmaIsSell,h4EmaIsBuy,h4EmaIsSell;
 public int baseLongMediumRank=4,quoteLongMediumRank,baseMediumShortRank=4,quoteMediumShortRank;
 public int longMediumRankDifference,mediumShortRankDifference,frameMask,totalRankDifference,minimumRankDifference;
 public void Set(int h4,int h1,int lm,int ms){
  h4EmaIsBuy=h4>0;h4EmaIsSell=h4<0;h1EmaIsBuy=h1>0;h1EmaIsSell=h1<0;
  quoteLongMediumRank=4+lm;quoteMediumShortRank=4+ms;
  longMediumRankDifference=lm;mediumShortRankDifference=ms;evaluateFrames();
 }
""" + wrap(CANDIDATE, "bool hasFrameData(int fromFrame)") + wrap(CANDIDATE, "bool isH1EmaMatched()")
        fixture += wrap(CANDIDATE, "void evaluateFrames()") + r"""
}
public class Tracker {
 struct State {
  public bool known,matched,seen,isBuy; public string symbolName;
  public int detectedAt;public ulong newUntilMilliseconds;
 }
 State[] states=new State[0];bool baselineCompleted,updateActive;
 int Resize(ref State[] data,int length){Array.Resize(ref data,length);return length;}
"""
        for signature in (
            "void beginUpdate(bool fromRankingReady)", "void endUpdate()", "void suspend()",
            "int findIndex(string fromSymbolName,bool fromIsBuy)", "void clearMatch(int fromStateIndex,bool fromKnown)",
            "void observeResult(string fromSymbolName,bool fromIsBuy,bool fromKnown,bool fromMatched,int fromServerTime,ulong fromNowMilliseconds)",
            "bool isNew(string fromSymbolName,bool fromIsBuy,ulong fromNowMilliseconds)",
        ):
            fixture += wrap(TRACKER, signature)
        fixture += r"""
}
public class Panel:Api {
 Tracker[] trackers={new Tracker(),new Tracker(),new Tracker(),new Tracker()};
 int frameFilter;bool gmoOnly;
 Panel gmoSymbolNameInfoAll {get{return this;}}
 bool isTarget(string symbol){return symbol=="USDJPY";}
 void Update(Candidate c,ulong now){
  foreach(var item in trackers)item.beginUpdate(true);
  trackCandidate(c,1,now);
  foreach(var item in trackers)item.endUpdate();
 }
 int New(ulong now){
  int mask=0;
  for(int i=0;i<4;i++)if(trackers[i].isNew("USDJPY",true,now))mask|=1<<i;
  return mask;
 }
"""
        for signature in ("void trackCandidate(Candidate fromCandidate,int fromTime,ulong fromNowMs)",
                          "int getCandidateGroup(int fromMask)", "bool matchesGroup(int fromGroup)",
                          "string getGroupLabel(int fromGroup)",
                          "string getFrameStatus(Candidate fromCandidate,int fromFrame,int fromIndex)",
                          "string getCandidateTooltip(Candidate fromCandidate,string fromSide,string fromLongRanks,string fromShortRanks)",
                          "bool hasNewFrame(string fromSymbol,bool fromIsBuy,ulong fromNowMs)",
                          "bool matchesFilter(Candidate fromCandidate)", "int getFilterSettings()",
                          "void restoreDisplaySettings(int fromSettings)"):
            fixture += wrap(DRAW, signature)
        fixture += r"""
 static void Check(bool ok,string name){if(!ok)throw new Exception(name);}
 public static string Run(){
  var panel=new Panel();var c=new Candidate();
  foreach(int h4 in new[]{-1,0,1})foreach(int h1 in new[]{-1,0,1})
   foreach(int lm in new[]{-3,-1,0,1,4})foreach(int ms in new[]{-3,-1,0,1,4}){
    c.Set(h4,h1,lm,ms);
    int expected=0;
    if(h4==h1 && h1!=0){
     if(lm*h1>0)expected=1;
     if(ms*h1>0)expected=expected==1?15:8;
    }
    Check(c.frameMask==expected && (expected==0 || c.isBuy==(h4>0)),"EMA and ranks");
    int group=expected==15?1:expected==1?2:expected==8?3:0;
    Check(panel.getCandidateGroup(c.frameMask)==group,"exclusive group");
    Check(panel.getGroupLabel(group)==new[]{" ","全足","H1のみ","M1のみ"}[group],"candidate label");
    for(int filter=0;filter<=3;filter++){
     panel.restoreDisplaySettings(8+filter);
     Check(panel.getFilterSettings()==8+filter,"saved filter");
     Check(panel.matchesFilter(c)==(group!=0 && (filter==0 || group==filter)),"group filter");
    }
   }
  panel.restoreDisplaySettings(12);Check(panel.getFilterSettings()==8,"invalid group");
  c.Set(1,1,1,1);c.symbolName="USDCAD";
  Check(!panel.matchesFilter(c),"GMO only");panel.restoreDisplaySettings(0);
  Check(panel.matchesFilter(c),"all pairs");c.symbolName="USDJPY";
  c.quoteLongMediumRank=0;c.evaluateFrames();Check(c.frameMask==8,"M1 ignores missing long ranks");
  string tip=panel.getCandidateTooltip(c,"BUY","long","short");
  Check(tip.Contains("H4 BUY / H1 BUY") && tip.Contains("H1  未取得") && tip.Contains("M1  一致"),"missing rank tooltip");
  c.Set(1,1,1,1);c.quoteMediumShortRank=9;c.evaluateFrames();Check(c.frameMask==1,"H1 ignores missing short ranks");
  c.Set(1,1,1,-1);panel.Update(c,10);Check(panel.New(10)==0,"first snapshot");
  tip=panel.getCandidateTooltip(c,"BUY","long","short");
  Check(tip.Contains("H1  一致") && tip.Contains("M15 不一致") && tip.Contains("M5  不一致")
    && tip.Contains("M1  不一致"),"H1 only tooltip");
  c.Set(1,1,1,1);panel.Update(c,20);Check(panel.New(20)==14,"only newly aligned frames");
  panel.restoreDisplaySettings(1);Check(panel.New(60019)==14 && panel.New(60020)==0,"NEW expiry");
  Check(panel.hasNewFrame("USDJPY",true,60019) && !panel.hasNewFrame("USDJPY",true,60020)
    && !panel.hasNewFrame("USDJPY",false,60019),"group highlight expiry and direction");
  c.h4EmaAvailable=false;c.evaluateFrames();panel.Update(c,70000);Check(c.frameMask==0,"H4 missing");
  c.h4EmaAvailable=true;c.evaluateFrames();panel.Update(c,70001);Check(panel.New(70001)==0,"data recovery");
  c.h1EmaIsSell=true;c.evaluateFrames();Check(c.frameMask==0,"conflicting H1");
  c.Set(1,1,1,1);c.h1EmaAvailable=false;c.evaluateFrames();Check(c.frameMask==0,"H1 missing");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "[Panel]::Run()"))

    def test_closed_bars_reuse_only_successful_ema_results(self):
        update = method(EMA, "update").replace("datetime bars[2];", "int[] bars=new int[2];")
        read = method(EMA, "readClosed").replace("::", ".").replace("datetime ", "int ")
        read = read.replace("MarketContext context(", "var context=new MarketContext(")
        read = read.replace("ENUM_TIMEFRAMES timeFrames[]", "int[] timeFrames").replace("Ema200 *", "Ema200 ")
        fixture = r"""
using System;
public class MarketContext {
 public int digits=3;
 public MarketContext(string name,int frame){}
}
public class Vote {
 public int timeFrame=1,barTime=7;
 public string canonicalSymbolName="USDJPY",resolvedSymbolName="USDJPY.a";
}
public class Candidate {
 public string symbolName="USDJPY";
 public bool h4EmaAvailable,h4EmaIsBuy,h4EmaIsSell,h1EmaAvailable,h1EmaIsBuy,h1EmaIsSell;
 public double h4EmaBarTime,h4EmaValue,h4EmaDigits,h4EmaCloseDiffPips,h4EmaSlopePips;
 public double h1EmaBarTime,h1EmaValue,h1EmaDigits,h1EmaCloseDiffPips,h1EmaSlopePips;
 public void resetH4Ema(){h4EmaAvailable=false;}
 public void resetH1Ema(){h1EmaAvailable=false;}
}
public class Ema200 {
 public bool fail,isBuy=true,isSell;
 public double ema200Shift1=100,closeEma200DiffPips=5,slopePips=1;
 public int calls;
 public bool update(MarketContext c,int compare,int count,int minSlope,int close){
  calls++;return !fail && close==1 && compare==3;
 }
}
public class ZigZagElliotAnalysisProfile {
 public static int getEma200CloseShift(){return 1;}
 public static int getEma200CompareBarIndex(){return 3;}
 public static int getEma200CountBars(){return 2;}
 public static int getEma200Period(){return 200;}
 public static int getEma200MinSlopePips(){return 1;}
}
public class WarmUpSeriesUtil {
 public static bool isSeriesSynchronized(MarketContext c){return true;}
 public static void warmUp(MarketContext c,int[] frames,int count){}
}
public class Provider {
 const int PERIOD_H1=1,PERIOD_H4=4;
 const double EMPTY_VALUE=double.MaxValue;
 int[] cachedTimes=new int[5];
 Ema200[] ema200Values={null,new Ema200(),null,null,new Ema200()};
 int h4=8,h1=8;
 int getOrCreate(string symbol,int frame){return frame;}
 int PeriodSeconds(int frame){return frame;}
 int Bars(string name,int frame){return 400;}
 int iBarShift(string name,int frame,int time,bool exact){return 1;}
 int iTime(string name,int frame,int shift){return (frame==4?h4:h1)-shift*frame;}
 int CopyTime(string name,int frame,int time,int count,int[] bars){bars[0]=h4-4;bars[1]=h4;return 2;}
 bool MathIsValidNumber(double value){return !double.IsNaN(value);}
 bool update(Vote fromPairVote,int fromTargetM5BarTime,Candidate fromCandidate){""" + update + r"""}
 bool readClosed(string fromSymbolName,int fromFrame,int fromClosedTime,Candidate fromResult){""" + read + r"""}
 public string Run(){
  var vote=new Vote();var c=new Candidate();var hourly=ema200Values[1];var four=ema200Values[4];
  if(!update(vote,8,c)||!update(vote,8,c)||hourly.calls!=1||four.calls!=1)throw new Exception("same bars");
  h1=9;vote.barTime=8;
  if(!update(vote,9,c)||hourly.calls!=2||four.calls!=1)throw new Exception("H1 change");
  h1=12;vote.barTime=11;
  if(update(vote,12,c)||c.h4EmaAvailable||c.h1EmaAvailable)throw new Exception("H4 rollover pending");
  h4=12;four.fail=true;
  if(update(vote,12,c)||c.h4EmaAvailable)throw new Exception("invalid result reused");
  four.fail=false;
  if(!update(vote,12,c)||hourly.calls!=3||four.calls!=3||c.h4EmaBarTime!=8||c.h1EmaBarTime!=11)
   throw new Exception("retry");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Provider).Run()"))

    def test_snapshot_persistence_after_controller_split(self):
        db = (BASE / "Indicator/CurrencyStrengthElliot/CurrencyStrengthElliotDatabase.mqh").read_text(encoding="utf-8-sig")
        db = db.replace("CurrencyStrengthExecutionStatus saveSnapshot(", "int saveSnapshot(").replace("NULL", "null")
        save = method(db, "saveSnapshot").replace("CurrencyStrengthCalculationProfile::", "")
        save = save.replace("__FUNCTION__", '"saveSnapshot"').replace("datetime ", "long ")
        fixture = """
using System;
public class Fixture {
 const int currencyStrengthExecutionSucceeded=1,currencyStrengthExecutionFailed=2,currencyStrengthExecutionNotReady=3;
 const int ACCOUNT_LOGIN=0,ACCOUNT_SERVER=0,voteWeightMode=0;
 Fixture persistenceService,calculator,state,config,logger;
 int validPairCount=28,testerPersistedSnapshotCount,saves,cleanups,errors;
 long lastSavedM5BarTime,savedAt;
 bool databaseEnabled=true,databaseSavePartialRuns,databaseSaveEveryRefresh,fail;
 int getExpectedPairCount(){return 28;}
 long TimeCurrent(){return 600;}
 long TimeLocal(){return 900;}
 int ChartID(){return 1;}
 int AccountInfoInteger(int id){return 2;}
 string AccountInfoString(int id){return "server";}
 string getCalculationVersion(bool tester,int mode){return "v";}
 string getSourceMode(bool tester){return tester?"TESTER":"LIVE";}
 void cleanupDatabase(long at){cleanups++;}
 void error(string method,string message){errors++;}
 bool save(long at,long bar,string version,string mode,string server,int login,int chart,Fixture calc){
  saves++;savedAt=at;return !fail;
 }
 string liveSaveStatus="";
 bool initializeDatabase(){if(!fail)persistenceService=this;return !fail;}
 void releaseDatabaseResources(){persistenceService=null;}
 int snapshot(long m5BarTime,bool isTester,bool isComplete){
""" + save.replace("state.config.voteWeightMode", "voteWeightMode") + """
 }
 public string Run(){
  persistenceService=calculator=state=config=logger=this;
  if(snapshot(300,false,true)!=1 || saves!=1 || savedAt!=600)throw new Exception("live");
  snapshot(300,false,true);
  if(saves!=1 || cleanups!=2 || liveSaveStatus!="ALREADY_SAVED")throw new Exception("duplicate");
  databaseSaveEveryRefresh=true;
  snapshot(300,false,true);
  if(saves!=2)throw new Exception("refresh");
  validPairCount=27;
  if(snapshot(900,true,false)!=3 || saves!=2)throw new Exception("incomplete");
  databaseSavePartialRuns=true;fail=true;
  if(snapshot(900,true,false)!=2 || testerPersistedSnapshotCount!=0 || errors!=1)throw new Exception("retry");
  fail=false;
  if(snapshot(900,true,false)!=1 || testerPersistedSnapshotCount!=1 || savedAt!=900 || cleanups!=3)
   throw new Exception("tester");
  databaseEnabled=false;persistenceService=null;
  if(snapshot(1200,true,false)!=3 || snapshot(1200,true,true)!=1 || saves!=4)throw new Exception("disabled");
  if(snapshot(1200,false,true)!=1 || liveSaveStatus!="DISABLED" || saves!=4)throw new Exception("disabled live");
  databaseEnabled=true;databaseSavePartialRuns=false;databaseSaveEveryRefresh=false;fail=true;
  if(snapshot(1200,false,validPairCount==getExpectedPairCount())!=3 || liveSaveStatus!="WAIT_PAIRS" || saves!=4)throw new Exception("wait");
  validPairCount=28;
  if(snapshot(1200,false,validPairCount==getExpectedPairCount())!=2 || liveSaveStatus!="OPEN_FAILED")throw new Exception("open");
  fail=false;
  if(snapshot(1200,false,true)!=1 || liveSaveStatus!="SAVED" || saves!=5)throw new Exception("reopen");
  fail=true;
  if(snapshot(1500,false,true)!=2 || liveSaveStatus!="SAVE_FAILED" || lastSavedM5BarTime!=1200)throw new Exception("failed write");
  fail=false;
  if(snapshot(1500,false,true)!=1 || liveSaveStatus!="SAVED" || lastSavedM5BarTime!=1500 || saves!=7)throw new Exception("write retry");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))

    def test_live_retry_budget_and_bar_change(self):
        live = (BASE / "Indicator/CurrencyStrengthElliot/CurrencyStrengthElliotLive.mqh").read_text(encoding="utf-8-sig")
        fixture = r"""
using System;
public class Fixture {
 const int PERIOD_M5=5,TIME_DATE=1,TIME_SECONDS=2,liveH1RetrySeconds=2;
 const int currencyStrengthExecutionFailed=2,currencyStrengthExecutionSucceeded=1;
 const string _Symbol="USDJPY",__FUNCTION__="test";
 Fixture state,logger,config,calculator,timing,snapshot;
 ulong now=2000,nextRegularTimerTick=62000,lastLiveAttemptTick,entryEmaRetryTick=0,liveSaveRetryTick;
 long bar=300,lastLiveAttemptM5BarTime,pendingH1M5BarTime=0;
 int liveSaveRetryCount,validPairCount=28,readyH1PairCount=28,refreshSeconds=60,attempts;
 string liveSaveStatus="",log="";
 bool databaseEnabled=true,ok,liveBarSaved,databaseSaveEveryRefresh=false;
 long iTime(string symbol,int period,int shift){return bar;}
 int PeriodSeconds(int period){return 300;}
 string TimeToString(long stamp,int flags){return stamp.ToString();}
 string IntegerToString(long number){return number.ToString();}
 bool isStrategyTester(){return false;}
 ulong GetTickCount64(){return now;}
 ulong GetMicrosecondCount(){return 0;}
 void info(string method,string msg){log+=msg+"\n";}
 void beginExecution(){}
 void updateLiveTimer(){}
 void recordStatus(int result){}
 void finishExecution(ulong tick,string trigger){}
 int execute(long target){
  if(target!=bar)throw new Exception("wrong target");
  attempts++;
  if(ok){liveSaveStatus="SAVED";return 1;}
  liveSaveStatus="SAVE_FAILED";return 2;
 }
"""
        for name, signature in (("scheduleSaveRetry", ""), ("checkLiveBarChange", "long fromBar"),
                                ("processLiveSnapshot", "bool fromForceRefresh,string fromTrigger")):
            body = method(live, name).replace("datetime ", "long ").replace("Util::", "").replace("MathMin", "Math.Min")
            fixture += "void "+name+"("+signature+"){"+body.replace("CurrencyStrengthExecutionStatus ", "int ")+"}\n"
        fixture += """
 public string Run(){
  state=config=logger=calculator=timing=snapshot=this;
  processLiveSnapshot(false,"TICK");
  if(liveSaveRetryTick!=7000)throw new Exception("5 seconds");
  now=5000;processLiveSnapshot(false,"TICK");
  if(attempts!=1)throw new Exception("tick storm");
  now=7000;processLiveSnapshot(true,"SAVE_RETRY");
  if(liveSaveRetryTick!=22000)throw new Exception("15 seconds");
  now=22000;processLiveSnapshot(true,"SAVE_RETRY");
  if(liveSaveRetryTick!=52000)throw new Exception("30 seconds");
  now=52000;processLiveSnapshot(true,"SAVE_RETRY");
  if(liveSaveRetryTick!=0||liveSaveRetryCount!=3)throw new Exception("bounded");
  now=53000;bar=900;processLiveSnapshot(false,"TICK");
  if(!log.Contains("CSE_SAVE_PENDING bar=300")||!log.Contains("intervals=1")||liveSaveRetryCount!=1)
    throw new Exception("gap and reset");
  now=58000;ok=true;processLiveSnapshot(true,"SAVE_RETRY");
  if(liveSaveRetryTick!=0||attempts!=6)throw new Exception("recovered");
  now=60000;ok=false;processLiveSnapshot(true,"TIMER");
  if(!liveBarSaved || liveSaveRetryTick!=0)throw new Exception("already saved");
  now=61000;bar=1200;log="";processLiveSnapshot(false,"TICK");
  if(liveSaveRetryTick!=0||log.Contains("CSE_BAR_GAP")||log.Contains("CSE_SAVE_PENDING"))
    throw new Exception("normal refresh earlier");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))

    def test_ema_cache_and_refresh_boundaries(self):
        store = (BASE / "Strength/Ema/CurrencyStrengthEmaStore.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("marketContext.timeFrame == fromFrame", method(store, "getOrCreate"))
        indicator = (ROOT / "Indicators/CurrencyStrengthElliot.mq5").read_text(encoding="utf-8-sig")
        self.assertNotIn("updateM1Ema", indicator)
        self.assertNotIn("entryCandidateMinRankDifference", indicator)
        self.assertNotIn("refreshEntryGapDirections", indicator)
        module = BASE / "Indicator/CurrencyStrengthElliot"
        live = (module / "CurrencyStrengthElliotLive.mqh").read_text(encoding="utf-8-sig")
        self.assertNotIn("calculateAt(", method(live, "retryEntryEma"))
        draw = method(DRAW, "draw")
        self.assertLess(draw.index("trackCandidate("), draw.index("this.gmoOnly"))
        self.assertLess(draw.index("this.gmoOnly"), draw.index("groupCounts[group]++"))
        self.assertLess(draw.index("groupCounts[group]++"), draw.index("matchesGroup("))
        self.assertLess(draw.index("matchesGroup("), draw.index("visible < this.maximumCount"))
        self.assertNotIn("isQualified(", draw)

    def test_compact_columns_and_click_targets(self):
        self.assertIn("return 6;", method(DRAW, "getColumnCount"))
        for name in ("getClickedSymbol", "getDisplayedReadySymbols"):
            self.assertIn("getCellObjectName(i, 0)", method(DRAW, name))
        row = method(DRAW, "drawRow")
        self.assertIn("setCell(fromRowIndex, 0, fromCandidate.symbolName", row)
        self.assertIn("setCell(fromRowIndex, 4, this.getGroupLabel", row)
        self.assertIn("setCell(i, 4, this.getGroupLabel", method(DRAW, "refreshNewMarkers"))
        self.assertIn("setCell(fromRowIndex, 5, percent", row)
