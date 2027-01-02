"""Run production correction and M1 owner lifecycles with deterministic wave/API stubs.

Companion reuse tests exercise the real reset methods; this fixture checks correction
input replacement, parent ownership and transitions without requiring market history.
"""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def wrap(path, name, signature):
    source = path.read_text(encoding='utf-8-sig')
    source = re.sub(r'\b(?:Elliot(?:All)?|ExpertAdvisorMTF_3in3)\s*\*\s*(?=' + name + r'\s*\()', 'int ', source)
    body = method(source, name).replace('NULL', 'null').replace('::', '.')
    body = body.replace('__FUNCTION__', '"fixture"').replace('GetPointer(this)', 'this')
    body = re.sub(r'\b(Elliot|ElliotAll)\s*\*', r'\1 ', body)
    body = body.replace('ZigZagPriceData *', 'ZigZagPriceData ')
    body = body.replace('ENUM_TIMEFRAMES', 'int').replace('uint startCount', 'int startCount')
    body = body.replace('int timeFrames[];', 'int[] timeFrames=new int[0];')
    body = body.replace('ArrayResize(timeFrames,', 'ArrayResize(ref timeFrames,')
    body = re.sub(r'delete ([\w.]+);', r'\1.Dispose();', body)
    body = body.replace('fromOriginal, correctionTimeFrame)', 'fromOriginal, ref correctionTimeFrame)')
    body = body.replace('int frames[] = {', 'int[] frames = {')
    body = body.replace('static int supportedTimeFrames[]', 'int[] supportedTimeFrames')
    body = body.replace('Mtf3In3HigherTimeFrameDecision decision;', 'var decision=new Mtf3In3HigherTimeFrameDecision();')
    body = body.replace('fromAllowed, first, second)', 'fromAllowed, ref first, ref second)')
    body = body.replace('prepareForAnalysis(this.correctedElliotAll, this.correctedTimeFrame)',
                        'prepareForAnalysis(this.correctedElliotAll, ref this.correctedTimeFrame)')
    body = body.replace('this.correctedElliotAll, this.correctedTimeFrame);', 'ref this.correctedElliotAll, ref this.correctedTimeFrame);')
    body = body.replace('release(fromCorrected);', 'release(ref fromCorrected);')
    return 'public ' + signature + '{' + body + '}\n'


class CorrectionReuseTests(unittest.TestCase):
    def test_alignment_loads_only_required_frames_and_rejects_missing_inputs(self):
        path = ROOT / "Include/Mstng/Elliot/Decision/ElliotAlignmentWaves.mqh"
        source = r"""
using System;
public class Elliot {}
public class ElliotAll {
 public int missing;
 public string calls="";
 public Elliot getElliot(int frame){calls+=frame;return frame==missing?null:new Elliot();}
}
public class Waves {
 const int PERIOD_H1=1,PERIOD_H4=2,PERIOD_D1=3,PERIOD_W1=4,PERIOD_MN1=5;
 Elliot h1,h4,d1,w1,mn1;
""" + wrap(path, "load", "bool load(ElliotAll fromAnalysis,int fromFirst,bool fromMonthly)") + r"""
 public static string Run(){
  var waves=new Waves();
  for(int first=1;first<=3;first++)foreach(bool monthly in new[]{true,false}){
   int last=monthly?5:4;
   for(int missing=0;missing<=5;missing++){
    var input=new ElliotAll{missing=missing};
    bool valid=waves.load(input,first,monthly);
    if(valid!=(missing<first||missing>last)||input.calls!="12345".Substring(first-1,last-first+1))
     throw new Exception("unexpected frames "+input.calls+" missing="+missing);
   }
  }
  if(waves.load(null,1,true)||waves.load(new ElliotAll(),4,true))throw new Exception("invalid input");
  return "PASS";
 }
}
"""
        self.assertEqual("PASS", run_csharp(source, "[Waves]::Run()").strip())

    def test_m5_frozen_prices_keep_bar_guard_and_regular_analysis_still_checks_ohlc(self):
        root = ROOT / 'Include/Mstng/Elliot/ElliotAll.mqh'
        guard = wrap(root, 'areOriginalRatesUnchanged',
                     'bool verify(ElliotAll fromOriginal,int[] fromTimeFrames,string fromPhase)')
        guard = guard.replace('MqlRates rates[];', 'MqlRates[] rates=new MqlRates[2];')
        source = r"""
using System;
public struct MqlRates { public long time;public double open,high,low,close; }
public class MarketContext {public string symbolName="USDJPY";public int timeFrame=60;}
public class TimeUtil {public static string convertTimeFrameToString(int frame){return "H1";}}
public class Logger {
 public bool isDebugOutputEnabled(){return false;}
 public void debug(string name,string text){}public void error(string name,string text){}
}
public class ZigZagPriceData {
 public bool current=true;
 public bool matches(MarketContext context){return true;}
 public bool isCurrent(){return current;}
 public long getTime(int shift){return shift==0?7200:3600;}
}
public class Elliot {
 public MarketContext marketContext=new MarketContext();
 public ZigZagPriceData prices;
 public ZigZagPriceData getObservationPrices(){return prices;}
 public long currentOhlcBarTime=7200,previousOhlcBarTime=3600;
 public MqlRates currentOhlcInfo=new MqlRates{close=100},previousOhlcInfo=new MqlRates{close=99};
 public object getLatestWave(){return this;}public object getLatestPoint(){return this;}
}
public class ElliotAll {
 MarketContext marketContext=new MarketContext();Logger logger=new Logger();string correctionFailureReason;
 Elliot item=new Elliot();int calls;long previous=3600;bool fail;double latest=101;
 Elliot getElliot(int frame){return item;}
 int ArraySize(int[] frames){return frames.Length;}
 void ArraySetAsSeries(MqlRates[] rates,bool series){}
 long iTime(string symbol,int frame,int shift){return previous;}
 int CopyRates(string symbol,int frame,int shift,int count,MqlRates[] rates){
  calls++;rates[0]=new MqlRates{time=7200,close=latest};rates[1]=new MqlRates{time=previous,close=99};
  return fail?0:2;
 }
 string StringFormat(string message,string text){return message;}
 public string Run(){
  int[] frames={60};
  if(verify(this,frames,"補正前")||!correctionFailureReason.Contains("補正前 H1 のOHLC"))throw new Exception("regular movement");
  latest=100;if(!verify(this,frames,"補正前"))throw new Exception("regular stable");
  fail=true;if(verify(this,frames,"補正後")||!correctionFailureReason.Contains("補正後 H1 の照合用価格"))throw new Exception("copy failed");
  item.prices=new ZigZagPriceData();latest=103;
  if(!verify(this,frames,"補正後")||calls!=3)throw new Exception("frozen path queried new price");
  previous=3500;
  if(verify(this,frames,"補正後")||!correctionFailureReason.Contains("補正後 H1 の固定系列"))throw new Exception("previous bar");
  previous=3600;item.prices.current=false;
  if(verify(this,frames,"補正前")||calls!=3)throw new Exception("rollover or history");
  return "OK";
 }
""" + guard + "}"
        self.assertIn("OK", run_csharp(source, "(New-Object ElliotAll).Run()"))

    @staticmethod
    def correction_fixture():
        """Production correction policy and wave pool, with simulated per-frame waves."""
        root = ROOT / 'Include/Mstng/Elliot/ElliotAll.mqh'
        source = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=60,PERIOD_H4=240,PERIOD_D1=1440,PERIOD_W1=10080,PERIOD_MN1=43200;
 public static int serial=1,failFrame,failRateCheck;
 public const double EMPTY_VALUE=double.MaxValue;
 public static bool MathIsValidNumber(double v){return !double.IsNaN(v)&&!double.IsInfinity(v);}
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static int ArraySize<T>(T[] array){return array.Length;}
 public static int ArrayResize<T>(ref T[] array,int length){Array.Resize(ref array,length);return length;}
 public static int GetTickCount(){return 0;}
 public static int PeriodSeconds(int frame){return frame*60;}
 public static string StringFormat(string text,params object[] args){return text;}
}
public struct MarketContext {
 public string symbolName,timeFrameLabel;public int timeFrame,digits;
 public MarketContext(string symbol,int frame){symbolName=symbol;timeFrame=frame;timeFrameLabel=frame.ToString();digits=3;}
}
public class Logger {public void error(string scope,string text){}}
public class LogUtil {public static void printMethodStart(Logger log,string name){}public static void printMethodEnd(Logger log,string name,bool ok){}}
public class TimeUtil {public static string convertTimeFrameToString(int frame){return frame.ToString();}}
public class Resource : Api {public bool disposed;public virtual void Dispose(){Check(!disposed,"double disposal");disposed=true;}}
public class ZigZagPriceData { public string getFailure(){return "";} }
public class Ema {
 public MarketContext marketContext;public bool isBuy,isSell;public double ema200Shift1=120;
 public string getBuySellLabel(){return isBuy?"BUY":isSell?"SELL":"NONE";}
}
public class Oscillator { public MarketContext marketContext;public bool isBuy;public Ema ema200=new Ema(); }
public class ElliotCorrectionReason { public const string M5_CORRECTION_ANALYSIS_FAILED="M5_CORRECTION_ANALYSIS_FAILED"; }
public class Elliot : Resource {
 public Oscillator oscillator=new Oscillator();
 public string buySellLabel {get{return isBuy?"BUY":"SELL";}}
 public ZigZagPriceData getObservationPrices(){return null;}
 public static int created;public MarketContext marketContext;public bool isBuy;public int input,generation;public Elliot parent;
 public Elliot(MarketContext context){marketContext=context;created++;}
 public void resetForAnalysis(){input=0;generation=0;isBuy=false;parent=null;}
 public bool analyzeFromSnapshot(Elliot original,Elliot higher,bool direction){
  Check(!disposed && generation==0 && input==0 && parent==null,"previous correction cleared");
  Check(higher==null || (higher.generation==serial && higher!=original.parent),"current correction parent used");
  oscillator=original.oscillator;
  input=original.input;isBuy=direction;parent=higher;generation=serial;return marketContext.timeFrame!=failFrame;
 }
 public void setParentElliot(Elliot self){Check(self==this,"self binding");}
}
public class OwnedList {
 public List<Elliot> items=new List<Elliot>();
 public int Total(){return items.Count;}public Elliot At(int index){return items[index];}
 public Elliot Detach(int index){var value=items[index];items.RemoveAt(index);return value;}
 public bool Add(Elliot value){items.Add(value);return true;}
 public bool Insert(Elliot value,int index){items.Insert(index,value);return true;}
 public void Clear(){foreach(var item in items)item.Dispose();items.Clear();}
}
public class LossCut {public void setData(Elliot current,int rate){}}
public class ElliotAll : Resource {
 public int secondCorrectionTimeFrame;
 public string correctionFailureReason;public static int created;public int contextChanges,rateChecks,execTime;
 public MarketContext marketContext;public Logger logger=new Logger();
 public OwnedList elliotList=new OwnedList(),reusableElliotList=new OwnedList();public Elliot elliotCurrent;
 public bool isAnalysisSucceeded,isTimer,isCurrencyStrengthEntryFilterEnabled,isH1DisplayWaveEntryLimitEnabled,isSendMail,isMailValidationFileEnabled;
 public int timerSeconds,tradeTimeInfo,todayRate,currencyStrengthExecutionInfo;public string mailTitile="";public LossCut lossCut=new LossCut();
 public ElliotAll(MarketContext context){marketContext=context;created++;}
 public void resetForAnalysis(){isAnalysisSucceeded=false;secondCorrectionTimeFrame=0;elliotCurrent=null;recycleElliots();rateChecks=0;}
 public void setMarketContext(MarketContext context){elliotList.Clear();reusableElliotList.Clear();marketContext=context;contextChanges++;}
 public Elliot getElliot(int frame){foreach(var item in elliotList.items)if(item.marketContext.timeFrame==frame)return item;return null;}
 public void setAnalysisStartTimeFrame(int frame){}public void setTimeFrame(int frame){}
 public void setTrendAlignDecision(){}public void setHigherStochasticMainOrderDecision(){}
 public bool areOriginalRatesUnchanged(ElliotAll original,int[] frames,string phase){rateChecks++;return rateChecks!=failRateCheck;}
 public override void Dispose(){elliotList.Clear();reusableElliotList.Clear();base.Dispose();}
'''
        for name, signature in (
            ('updateAnalysisDecisions', 'void updateAnalysisDecisions()'),
            ('analyzeWithDirectionCorrection', 'bool analyzeWithDirectionCorrection(ElliotAll fromOriginal,int fromCorrectionTimeFrame,bool fromIsBuy,int fromSecondTimeFrame=0)'),
            ('recycleElliots', 'void recycleElliots()'),
            ('acquireElliot', 'Elliot acquireElliot(MarketContext fromMarketContext)'),
        ):
            source += wrap(root, name, signature)
        source += r'''
}
public class ElliotTimeFrameRange : Api {
'''
        frames = ROOT / 'Include/Mstng/Elliot/ElliotTimeFrameRange.mqh'
        source += wrap(frames, 'size', 'static int size()')
        source += wrap(frames, 'at', 'static int at(int fromIndex)')
        source += wrap(frames, 'indexOf', 'static int indexOf(int fromTimeFrame)')
        source += wrap(frames, 'correctionCount', 'static int correctionCount(int fromCurrentTimeFrame)')
        source += r'''
}
public class AlertCorrectionTimeFrame : Api {
 public static string label(int frame){return frame.ToString();}
'''
        rules = ROOT / 'Include/Mstng/Common/AlertCorrectionTimeFrame.mqh'
        source += wrap(rules, 'isAllowed', 'static bool isAllowed(int fromCurrentTimeFrame,int fromCorrectionTimeFrame)')
        source += wrap(rules, 'isPair', 'static bool isPair(int fromCurrent,int fromFirst,int fromSecond)')
        entry = ROOT / 'Include/Mstng/ExpertAdvisor/Entry'
        source += '}\npublic class Mtf3In3HigherTimeFrameDecision : Api {\n'
        for name, args in (
            ('isDirectionStateValid', 'Elliot fromElliot,int fromTimeFrame'),
            ('isCorrectedDirectionStateValid', 'Elliot fromElliot,Elliot fromOriginal,int fromTimeFrame,bool fromIsBuy'),
            ('isEma200StateValid', 'Elliot fromElliot,int fromTimeFrame'),
            ('isEma200DirectionMatched', 'Elliot fromElliot,int fromTimeFrame,bool fromIsBuy'),
        ):
            source += wrap(entry/'Mtf3In3HigherTimeFrameDecision.mqh', name, 'bool '+name+'('+args+')')
        source += '}\npublic class Policy : Api {public bool enabled,pending;public string reason;\n'
        for name, signature in (
            ('reset', 'void reset()'),
            ('select', 'ElliotAll select(ElliotAll fromOriginal,MarketContext fromMarket,bool fromAllowed,ref ElliotAll fromCorrected,ref int fromFirst)'),
            ('matches', 'bool matches(ElliotAll fromOriginal,ElliotAll fromSelected,int fromFirst,bool fromIsBuy)'),
            ('matchesEma', 'bool matchesEma(ElliotAll fromOriginal,int fromFrame,bool fromIsBuy)'),
            ('appendTarget', 'bool appendTarget(int fromCurrent,int fromFrame,bool fromAllowed,ref int fromFirst,ref int fromSecond)'),
        ):
            source += wrap(entry/'Mtf3In3DirectionCorrection.mqh', name, signature)
        return source + '}\n'

    def test_correction_reuses_shells_and_replaces_inputs_and_parents(self):
        entry = ROOT / 'Include/Mstng/ExpertAdvisor/Entry'
        owner = entry.parent / 'Strategy/ExpertAdvisorMtf3In3M1.mqh'
        shared = entry / 'ElliotCorrectionResources.mqh'
        source = self.correction_fixture() + 'public class ElliotCorrectionResources : Api {'
        source += wrap(shared, 'prepareForAnalysis', 'static void prepareForAnalysis(ElliotAll fromCorrected, ref int fromTimeFrame)')
        source += wrap(shared, 'release', 'static void release(ref ElliotAll fromCorrected)')
        source += wrap(shared, 'reset', 'static void reset(ref ElliotAll fromCorrected, ref int fromTimeFrame)')
        executor = entry / 'ElliotDirectionCorrectionExecutor.mqh'
        source += '} public class ElliotDirectionCorrectionExecutor : Api {'
        source += wrap(executor, 'isSourceValid', 'static bool isSourceValid(ElliotAll fromOriginal, MarketContext fromMarketContext, int fromExpected)')
        source += wrap(executor, 'execute', 'static bool execute(ElliotAll fromOriginal, MarketContext fromMarketContext, int fromTarget, bool fromIsBuy, ref ElliotAll fromCorrected, ref int fromTimeFrame)').replace(
            'reset(fromCorrected, fromTimeFrame)', 'reset(ref fromCorrected, ref fromTimeFrame)')
        source += r'''
}
public class RangeStub {public bool enabled;public void clear(){}}
public class Owner : Api {
 public int higherAddedPointLimit=-1;public void setHigherAddedPointLimit(int limit){higherAddedPointLimit=limit;}
 public MarketContext marketContext=new MarketContext("USDJPY",PERIOD_M1);public Logger logger=new Logger();
 public Policy directionCorrection=new Policy();
 public ElliotAll correctedElliotAll,elliotAll;public int correctedTimeFrame,requestedFrame=PERIOD_D1;
 RangeStub entryH1Range=new RangeStub();
 const int MTF3IN3_JUDGE_NOT_EVALUATED=0;public int judgeStep=-1;
 void resetTimeFrameDirectionAlignmentResult(){}
 void resetTimeFrameHigherConfirmationResult(){}
 public bool isDirectionCorrectionEnabled=true,correctionPreparationPending;
 public bool resolveDirectionCorrectionTimeFrame(ElliotAll original,ref int frame){frame=requestedFrame;return true;}
'''
        strategy = entry.parent / 'ExpertAdvisorMTF_3in3.mqh'
        source += wrap(strategy, 'resetStrategySpecificAnalysisOutcome', 'void resetCommon()')
        source += wrap(strategy, 'releaseCorrectedElliotAll', 'void releaseCorrectedElliotAll()')
        source += wrap(strategy, 'getCorrectionTimeFrame', 'int getCorrectionTimeFrame()')
        for name, signature in (
            ('resetStrategySpecificAnalysisOutcome', 'void resetStrategySpecificAnalysisOutcome()'),
            ('selectJudgmentElliotAll', 'ElliotAll selectJudgmentElliotAll(ElliotAll fromOriginal)'),
        ):
            source += wrap(owner, name, signature).replace(
                'ExpertAdvisorMTF_3in3.resetStrategySpecificAnalysisOutcome()', 'this.resetCommon()')
        source += wrap(entry.parent / 'ExpertAdvisorMTF_3in3.mqh', 'enableIndicatorDirectionCorrection',
                       'void enableIndicatorDirectionCorrection()')
        # Exercise both production factory paths with the existing M1 correction owner.
        factory = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotStrategyFactory.mqh'
        source += r'''
}
public class Config {public int higherAddedPointLimit=1;public bool useIndicatorDirectionCorrection=true,m1DirectionCorrectionEnabled=true;}
public class ExpertAdvisorMtf3In3M1Indicator : Owner {
 public ExpertAdvisorMtf3In3M1Indicator(MarketContext market,bool draw,bool correction,bool requireM5){
  marketContext=market;isDirectionCorrectionEnabled=correction;
 }
}
public class ZigZagElliotStrategyFactory : Api {
 static Owner createOtherTimeFrame(MarketContext context,Config config,bool draw){throw new Exception("expected M1");}
'''
        for name in ('create', 'createM1', 'createIndicator'):
            args = 'MarketContext fromMarketContext,Config fromConfig'
            args += ',bool fromIsDrawArrow'
            if name == 'create':
                args += '=true'
            source += wrap(factory, name, 'static Owner '+name+'('+args+')').replace('ExpertAdvisorMTF_3in3 *', 'Owner ')
        source += r'''
}
public class Fixture : Api {
 static void VerifyM1Callers(ElliotAll original,bool valid,bool buy){
  var config=new Config();
  var chart=ZigZagElliotStrategyFactory.create(original.marketContext,config);
  var monitor=ZigZagElliotStrategyFactory.createM1(original.marketContext,config,false);
  Check(chart.higherAddedPointLimit==1 && monitor.higherAddedPointLimit==1,"both callers use the configured limit");
  Check(chart.directionCorrection.enabled && monitor.directionCorrection.enabled,"both callers opt in");
  var left=chart.selectJudgmentElliotAll(original);
  var right=monitor.selectJudgmentElliotAll(original);
  Check((left!=null)==valid && (right!=null)==valid,"M1 selection parity");
  Check(chart.correctedTimeFrame==monitor.correctedTimeFrame &&
    chart.directionCorrection.reason==monitor.directionCorrection.reason &&
    chart.correctionPreparationPending==monitor.correctionPreparationPending,"M1 reason and retry parity");
  if(valid){
   Check(left.secondCorrectionTimeFrame==right.secondCorrectionTimeFrame &&
      chart.directionCorrection.matches(original,left,chart.correctedTimeFrame,buy) &&
      monitor.directionCorrection.matches(original,right,monitor.correctedTimeFrame,buy),"M1 adopted pair parity");
  }
  chart.releaseCorrectedElliotAll();monitor.releaseCorrectedElliotAll();
 }
 static ElliotAll Original(int frame,string symbol="USDJPY"){
  var result=new ElliotAll(new MarketContext(symbol,frame));
  foreach(int item in new[]{PERIOD_MN1,PERIOD_W1,PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1}){
   if(item<frame)continue;
   var value=new Elliot(new MarketContext(symbol,item)){input=serial*100+item,isBuy=true,generation=serial};result.elliotList.Add(value);
  }
  result.elliotCurrent=result.getElliot(frame);result.isAnalysisSucceeded=true;result.currencyStrengthExecutionInfo=serial;return result;
 }
 static void Verify(int frame){
  var policy=new Policy();int[] frames={PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1};
  int n=Array.IndexOf(frames,frame);ElliotAll pool=null;
  foreach(bool buy in new[]{true,false})for(int mask=0;mask<(1<<n);mask++){
   var original=Original(frame);var targets=new List<int>();int first=-1;
   for(int i=0;i<=n;i++){
    var item=original.getElliot(frames[i]);bool opposite=(mask&(1<<i))!=0;
    item.oscillator.marketContext=item.oscillator.ema200.marketContext=item.marketContext;
    item.oscillator.isBuy=item.isBuy=buy!=opposite;
    item.oscillator.ema200.isBuy=buy;item.oscillator.ema200.isSell=!buy;
    if(opposite)targets.Add(frames[i]);
   }
   bool valid=targets.Count<=2&&!targets.Contains(PERIOD_M5);
   if(frame==PERIOD_M1)VerifyM1Callers(original,valid,buy);
   var selected=policy.select(original,original.marketContext,true,ref pool,ref first);
   Check(valid==(selected!=null)&&!policy.pending,"direction set");
   if(valid){
    Check(policy.matches(original,selected,first,buy),"adopted directions");
    Check(first==(targets.Count==0?0:targets[0]) && selected.secondCorrectionTimeFrame==(targets.Count==2?targets[1]:0),"target order");
    Check((selected==original)==(mask==0),"original used only on alignment");
    if(mask!=0){
     Check(policy.select(original,original.marketContext,false,ref pool,ref first)==null&&first==0,"off");
     foreach(int tf in new[]{PERIOD_H1,PERIOD_H4}){
      var ema=original.getElliot(tf).oscillator.ema200;
      ema.isBuy=!buy;ema.isSell=buy;
      if(frame==PERIOD_M1)VerifyM1Callers(original,false,buy);
      Check(policy.select(original,original.marketContext,true,ref pool,ref first)==null,"opposite");
      ema.isBuy=ema.isSell=false;
      Check(policy.select(original,original.marketContext,true,ref pool,ref first)==null,"none");
      ema.isBuy=buy;ema.isSell=!buy;ema.ema200Shift1=EMPTY_VALUE;
      Check(policy.select(original,original.marketContext,true,ref pool,ref first)==null,"missing");
      ema.ema200Shift1=120;
     }
     failFrame=frame;
     if(frame==PERIOD_M1)VerifyM1Callers(original,false,buy);
     Check(policy.select(original,original.marketContext,true,ref pool,ref first)==null&&policy.pending&&first==0,"failure");
     failFrame=0;
     Check(policy.select(original,original.marketContext,true,ref pool,ref first)!=null&&!policy.pending,"recovery");
    }
   }
   original.Dispose();
  }
  pool.Dispose();
 }
 public static string Run(){
  foreach(int frame in new[]{PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1}){
   Verify(frame);
   var original=Original(frame);var corrected=new ElliotAll(original.marketContext);
   if(frame==PERIOD_M5){
    foreach(int upper in new[]{PERIOD_D1,PERIOD_H4,PERIOD_H1})foreach(int lower in new[]{PERIOD_H4,PERIOD_H1,PERIOD_M15}){
     bool valid=corrected.analyzeWithDirectionCorrection(original,upper,false,lower);
     Check(valid==(upper>lower),"order and distinct frames");
     if(valid)foreach(var item in corrected.elliotList.items){
      int tf=item.marketContext.timeFrame;
      Check(item.isBuy==(tf!=upper && tf!=lower) && original.getElliot(tf).isBuy,"only two directions changed");
     }
    }
    Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false,PERIOD_M5),"M5 cannot be corrected");
   }else{
    Check(corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false,PERIOD_H4),"D1 and H4 available");
   }
   Check(corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false),"first correction");
   var previous=corrected.elliotList.items.ToArray();int allocations=Elliot.created;
   for(int i=0;i<4;i++){
    serial++;foreach(var item in original.elliotList.items)item.input=serial*100+item.marketContext.timeFrame;
    original.currencyStrengthExecutionInfo=serial;
    Check(corrected.analyzeWithDirectionCorrection(original,PERIOD_H4,i%2==0),"repeat correction");
    Check(Elliot.created==allocations && corrected.contextChanges==0,"same market reuses all shells and metadata");
    Check(corrected.currencyStrengthExecutionInfo==serial,"fresh strength inputs");
    foreach(var item in previous){
     Check(corrected.getElliot(item.marketContext.timeFrame)==item && item.input==serial*100+item.marketContext.timeFrame,"identity preserved, inputs replaced");
     Check(item.isBuy==(item.marketContext.timeFrame!=PERIOD_H4 || i%2==0),"direction replaced");
     Check(original.getElliot(item.marketContext.timeFrame).isBuy,"original direction unchanged");
    }
   }
   failFrame=PERIOD_H1;Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false) && corrected.elliotCurrent==null && corrected.elliotList.Total()==0,"failed wave not published");
   Check(corrected.correctionFailureReason.Contains("60 "),"failing wave frame retained");
   failFrame=0;serial++;Check(corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,true),"retry succeeds");
   Check(corrected.correctionFailureReason=="","successful retry clears reason");
   failRateCheck=2;Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false) && !corrected.isAnalysisSucceeded && corrected.elliotList.Total()==0,"post-analysis price change rejected");
   failRateCheck=1;Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false) && corrected.elliotList.Total()==0,"pre-analysis price change rejected");failRateCheck=0;
   Check(corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,true),"recover after price change");
   Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_MN1,true) && corrected.elliotCurrent==null,"unsupported correction clears prior result");
   var other=Original(frame,"GBPJPY");Check(corrected.analyzeWithDirectionCorrection(other,PERIOD_D1,true) && corrected.contextChanges==1,"market switch rebuilds pool");
   corrected.Dispose();original.Dispose();other.Dispose();
  }
  foreach(int tf in new[]{PERIOD_M15,PERIOD_H1}){
   var input=Original(tf);
   var context=input.marketContext;
   Check(ElliotDirectionCorrectionExecutor.isSourceValid(input,context,tf),"same market");
   Check(!ElliotDirectionCorrectionExecutor.isSourceValid(input,new MarketContext("GBPJPY",tf),tf),"different symbol");
   Check(!ElliotDirectionCorrectionExecutor.isSourceValid(input,context,PERIOD_M5),"different timeframe");
   ElliotAll work=null;int target=PERIOD_CURRENT;
   Check(ElliotDirectionCorrectionExecutor.execute(input,context,PERIOD_D1,true,ref work,ref target) && target==PERIOD_D1,"first run");
   var allocated=work;
   Check(ElliotDirectionCorrectionExecutor.execute(input,context,PERIOD_H4,false,ref work,ref target) && target==PERIOD_H4 && work==allocated,"reuse");
   failFrame=PERIOD_H1;
   Check(!ElliotDirectionCorrectionExecutor.execute(input,context,PERIOD_D1,true,ref work,ref target) && work==null && allocated.disposed && target==PERIOD_CURRENT,"release on failure");
   failFrame=0;
   Check(ElliotDirectionCorrectionExecutor.execute(input,context,PERIOD_D1,true,ref work,ref target),"recover");
   work.Dispose();input.Dispose();
  }
  var owner=new Owner();var first=Original(PERIOD_M1);owner.resetStrategySpecificAnalysisOutcome();
  Check(owner.judgeStep==0,"base reset clears judge step");
  var saved=owner.selectJudgmentElliotAll(first);Check(saved!=null,"owner first correction");
  owner.elliotAll=first;Check(owner.getCorrectionTimeFrame()==PERIOD_CURRENT,"original not corrected");
  owner.elliotAll=saved;Check(owner.getCorrectionTimeFrame()==PERIOD_D1,"adopted correction");
  int created=ElliotAll.created;owner.resetStrategySpecificAnalysisOutcome();
  Check(!saved.isAnalysisSucceeded && saved.elliotList.Total()==0 && owner.correctedTimeFrame==PERIOD_CURRENT,"owner reset clears result");
  owner.requestedFrame=PERIOD_CURRENT;Check(owner.selectJudgmentElliotAll(first)==first && !saved.disposed,"no correction keeps empty pool");
  owner.resetStrategySpecificAnalysisOutcome();owner.requestedFrame=PERIOD_H4;
  Check(owner.selectJudgmentElliotAll(first)==saved && ElliotAll.created==created,"owner reuses same root");
  owner.resetStrategySpecificAnalysisOutcome();failFrame=PERIOD_H1;
  Check(owner.selectJudgmentElliotAll(first)==null && saved.disposed && owner.correctedElliotAll==null && owner.correctionPreparationPending,"owner failure releases pool and preserves pending state");
  failFrame=0;owner.resetStrategySpecificAnalysisOutcome();Check(!owner.correctionPreparationPending && owner.selectJudgmentElliotAll(first)!=null,"owner recovers");
  var last=owner.correctedElliotAll;owner.releaseCorrectedElliotAll();owner.releaseCorrectedElliotAll();Check(last.disposed && owner.correctedTimeFrame==PERIOD_CURRENT,"owner releases once and resets timeframe");first.Dispose();
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
