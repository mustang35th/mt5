"""Execute M1 production gates with data/GMMA API stubs, not a native backtest."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import DIRECTORY, ROOT, code_only, method, run_csharp, syntax


class M1IndicatorPolicyTests(unittest.TestCase):
    def test_adopted_d1_wave_direction_and_existing_m5_m1_waves(self):
        source = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M1Indicator.mqh').read_text(encoding='utf-8-sig')
        base = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M1.mqh').read_text(encoding='utf-8-sig')

        def wrap(text, name, signature):
            body = syntax(method(text, name))
            body = re.sub(r'\bElliot\s*\*', 'Elliot ', body)
            body = body.replace('ExpertAdvisorMtf3In3M1.', 'base.')
            return 'public ' + signature + '{' + body + '}\n'

        fixture = r'''
using System;
public class Api {public const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_D1=16408;}
public class Context {public int timeFrame;public string symbolName="USDJPY";}
public class Point {public string elliotLabel="1";}
public class Wave {public bool isUptrend=true;}
public class Elliot {
 public Context marketContext;public bool isBuy=true;public Point point=new Point();public Wave wave=new Wave();
 public Elliot(int frame){marketContext=new Context{timeFrame=frame};}
 public Point getLatestPoint(){return point;}public Wave getLatestWave(){return wave;}
}
public class Analysis : Api {
 public Elliot d1=new Elliot(PERIOD_D1);
 public Elliot getElliot(int frame){if(frame!=PERIOD_D1)throw new Exception("unexpected frame");return d1;}
}
public class Legacy : Api {
 public Context marketContext=new Context{timeFrame=PERIOD_M1};public bool isBuy=true;
 public Analysis elliotAll=new Analysis();
 public Elliot elliotM5=new Elliot(PERIOD_M5),elliotM1=new Elliot(PERIOD_M1);
'''
        fixture += wrap(base, 'isEntryWave', 'bool isEntryWave(Elliot fromElliot)')
        fixture += wrap(base, 'isTimeFrameWaveConditionMatched', 'virtual bool isTimeFrameWaveConditionMatched()')
        shared = (DIRECTORY / 'Entry/Mtf3In3IndicatorEntryFilter.mqh').read_text(encoding='utf-8-sig')
        fixture += '}\npublic class Mtf3In3IndicatorEntryFilter : Api {\n'
        fixture += wrap(shared, 'matchesLatestWaveDirection',
                        'static bool matchesLatestWaveDirection(Elliot fromDaily,bool fromIsBuy)')
        fixture += wrap(shared, 'matchesDailyWave',
                        'static bool matchesDailyWave(Analysis fromAdopted,string fromSymbol,bool fromIsBuy)')
        fixture += '}\npublic class Strategy : Legacy {\n'
        fixture += wrap(source, 'isTimeFrameWaveConditionMatched', 'override bool isTimeFrameWaveConditionMatched()')
        fixture += r'''
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 public static string Run(){
  foreach(bool side in new[]{true,false}){
   foreach(bool up in new[]{true,false}){
    foreach(string m5 in new[]{"1","2","3","5","A","C"}){
     foreach(string m1 in new[]{"1","2","3","5","A","C"}){
      var current=new Strategy();current.isBuy=side;
      current.elliotAll.d1.wave.isUptrend=up;current.elliotAll.d1.isBuy=side;
      current.elliotM5.point.elliotLabel=m5;current.elliotM1.point.elliotLabel=m1;
      bool expected=up==side && (m5=="1"||m5=="3"||m5=="5") && (m1=="1"||m1=="3"||m1=="5");
      Check(current.isTimeFrameWaveConditionMatched()==expected,"D1 wave and M5/M1 labels");
     }
    }
   }
   var adopted=new Strategy();adopted.isBuy=side;
   var original=new Analysis();original.d1.wave.isUptrend=!side;
   adopted.elliotAll.d1.wave.isUptrend=side;
   foreach(string label in new[]{"1","2","3","4","5","A","B","C"}){
    adopted.elliotAll.d1.point.elliotLabel=label;
    Check(adopted.isTimeFrameWaveConditionMatched(),"adopted D1 wave passes regardless of D1 number or original wave");
   }
   adopted.elliotAll.d1.isBuy=side;adopted.elliotAll.d1.wave.isUptrend=!side;
   Check(!adopted.isTimeFrameWaveConditionMatched(),"aligned BuySell cannot bypass opposing Wave");
  }
  var missing=new Strategy();missing.elliotAll.d1=null;Check(!missing.isTimeFrameWaveConditionMatched(),"missing D1");
  missing=new Strategy();missing.elliotAll.d1.wave=null;Check(!missing.isTimeFrameWaveConditionMatched(),"missing wave");
  missing=new Strategy();missing.elliotAll.d1.point=null;Check(!missing.isTimeFrameWaveConditionMatched(),"missing point");
  missing=new Strategy();missing.elliotAll.d1.marketContext.timeFrame=PERIOD_M5;Check(!missing.isTimeFrameWaveConditionMatched(),"wrong frame");
  missing=new Strategy();missing.elliotAll.d1.marketContext.symbolName="EURUSD";Check(!missing.isTimeFrameWaveConditionMatched(),"wrong symbol");
  missing=new Strategy();missing.elliotAll=null;Check(!missing.isTimeFrameWaveConditionMatched(),"missing analysis");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Strategy]::Run()'))

    def test_gmma_boundaries_correction_scope_and_ema_direction(self):
        source = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M1Indicator.mqh').read_text(encoding='utf-8-sig')
        base = (DIRECTORY / 'Strategy/ExpertAdvisorMtf3In3M1.mqh').read_text(encoding='utf-8-sig')
        decision = (DIRECTORY / 'Entry/Mtf3In3HigherTimeFrameDecision.mqh').read_text(encoding='utf-8-sig')
        gmma = (ROOT / 'Include/Mstng/Oscillator/Gmma.mqh').read_text(encoding='utf-8-sig')
        common = (DIRECTORY / 'ExpertAdvisorMTF_3in3.mqh').read_text(encoding='utf-8-sig')
        policy = (DIRECTORY.parent / 'Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh').read_text(encoding='utf-8-sig')
        shared = (DIRECTORY / 'Entry/Mtf3In3IndicatorEntryFilter.mqh').read_text(encoding='utf-8-sig')
        added = (DIRECTORY / 'Entry/Mtf3In3AddedPointPolicy.mqh').read_text(encoding='utf-8-sig')
        abstract = (DIRECTORY / 'AbstractExpertAdvisor.mqh').read_text(encoding='utf-8-sig')
        result = (DIRECTORY / 'Alert/Mtf3In3AlertResult.mqh').read_text(encoding='utf-8-sig')
        steps = re.search(r'enum Mtf3In3JudgeStep\s*\{([^}]+)\}', result)[1]
        constants = ','.join(f'{name.strip()}={i}' for i, name in enumerate(steps.split(',')))
        analyze = method(abstract, 'analyze')
        count_block = analyze[analyze.index('if (this.isCurrencyStrengthEntryAllowed())'):analyze.index('if (this.isAlert)')]

        def wrap(text, name, signature):
            body = syntax(method(text.replace('Mtf3In3JudgeStep', 'int'), name))
            if name == 'evaluateEma200JudgeStep':
                self.assertIn('evaluateFrameEma200(PERIOD_M1,', body)
                gate = method(shared.replace('Mtf3In3JudgeStep', 'int'), 'evaluateFrameEma200')
                self.assertIn('if (!policy.load(fromTimeFrame))', gate)
                call = gate[gate.index('return evaluateEma200('):].strip()
                args = body.split('PERIOD_M1,', 1)[1].split(');', 1)[0].split(',')
                for param, arg in zip(('fromH1Matched', 'fromSource', 'fromSymbol', 'fromIsBuy'), args, strict=True):
                    call = call.replace(param, arg.strip())
                body = call.replace('return evaluateEma200(', 'return Mtf3In3IndicatorEntryFilter.evaluateEma200(')
                for field, value in re.findall(r'this\.(\w+)\s*=\s*(\w+);', method(policy, 'loadM1')):
                    body = body.replace('policy.' + field, value)
            body = re.sub(r'\b(Elliot|ElliotAll|OscillatorHandlePool|ZigZagPoint)\s*\*', r'\1 ', body)
            body = body.replace('ENUM_TIMEFRAMES timeFrames[]', 'int[] timeFrames')
            body = body.replace('ENUM_TIMEFRAMES', 'int').replace('Mtf3In3JudgeStep', 'int')
            body = body.replace('Mtf3In3HigherTimeFrameDecision decision;',
                                'Mtf3In3HigherTimeFrameDecision decision=new Mtf3In3HigherTimeFrameDecision();')
            body = body.replace('MarketContext m5Context(', 'MarketContext m5Context=new MarketContext(')
            body = body.replace('m5Context, m5Trend, m5Cross, ema30, ema60, 1)',
                                'm5Context, ref m5Trend, ref m5Cross, ref ema30, ref ema60, 1)')
            # MQL local destructors run at scope exit, including early return.
            if 'Gmma confirmedM5Gmma(' in body:
                body = body.replace('Gmma confirmedM5Gmma(m5Context, pool.getGmmaHandlePool());',
                                    'using (Gmma confirmedM5Gmma=new Gmma(m5Context, pool.getGmmaHandlePool())) {')
                body = body.replace('string reason =', '}\nstring reason =')
            return 'public ' + signature + '{\n' + body + '\n}\n'

        fixture = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,PERIOD_H4=16388,PERIOD_D1=16408;
 public const int ''' + constants + r''';
 public const string __FUNCTION__="GMMA";
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static string StringFormat(string format,params object[] values){return String.Join("|",values);}
}
public class MarketContext {public int timeFrame;public string symbolName;
 public MarketContext(string symbol,int frame){symbolName=symbol;timeFrame=frame;}}
public class Ema {public MarketContext marketContext;public bool isBuy=true,isSell=false;public double ema200Shift1=150;
 public string label="BUY";public string getBuySellLabel(){return label;}}
public class Oscillator {public MarketContext marketContext;public bool isBuy=true;
 public int gmmaTrendCount=2,gmmaCrossCount=2;public Ema ema200;}
public class ZigZagPoint {public bool isAddedPoint;}
public class Elliot {public ZigZagPoint point=new ZigZagPoint();public ZigZagPoint getLatestPoint(){return point;}
 public MarketContext marketContext;public Oscillator oscillator;public bool isBuy=true;public string buySellLabel="BUY";
 public Elliot(int frame){marketContext=new MarketContext("USDJPY",frame);oscillator=new Oscillator{marketContext=marketContext,ema200=new Ema{marketContext=marketContext}};}
 public void Side(bool side){isBuy=oscillator.isBuy=side;buySellLabel=side?"BUY":"SELL";}}
public class ElliotAll : Api {public bool isAnalysisSucceeded=true;public MarketContext marketContext=new MarketContext("USDJPY",PERIOD_M1);
 public OscillatorHandlePool pool=new OscillatorHandlePool();public OscillatorHandlePool getOscillatorHandlePool(){return pool;}
 public Dictionary<int,Elliot> frames=new Dictionary<int,Elliot>();public Elliot elliotCurrent;
 public ElliotAll(){foreach(int frame in new[]{PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1})frames[frame]=new Elliot(frame);elliotCurrent=frames[PERIOD_M1];}
 public Elliot getElliot(int frame){return frames.ContainsKey(frame)?frames[frame]:null;}}
public class GmmaHandlePool {public int trend=2,cross=2,lastShift=-1,lastFrame=0;public bool available=true,alive=true;}
public class OscillatorHandlePool {public GmmaHandlePool gmma=new GmmaHandlePool();public GmmaHandlePool getGmmaHandlePool(){return gmma;}}
public class Gmma : IDisposable {
 const int INVALID_HANDLE=-1;int ema30Handle=30,ema60Handle=60;GmmaHandlePool gmmaHandlePool;
 public static int disposals,releases;
 public Gmma(MarketContext context,GmmaHandlePool pool){gmmaHandlePool=pool;}
 void IndicatorRelease(int handle){releases++;gmmaHandlePool.alive=false;}
 public bool getAnalysisValues(MarketContext context,ref int fromTrend,ref int fromCross,ref double ema30,ref double ema60,int shift){
  var pool=gmmaHandlePool;pool.lastShift=shift;pool.lastFrame=context.timeFrame;
  fromTrend=pool.trend;fromCross=pool.cross;return pool.available && pool.alive;}
'''
        fixture += wrap(gmma, 'releaseHandles', 'void releaseHandles()')
        fixture += 'public void Dispose(){disposals++;' + syntax(method(gmma, '~Gmma')) + '}\n}\n'
        fixture += r'''
public class Logger {public List<string> lines=new List<string>();public void info(string scope,string text){lines.Add(text);}}
public class Mtf3In3HigherTimeFrameDecision : Api {
'''
        for name, signature in (
                ('isDirectionStateValid', 'bool isDirectionStateValid(Elliot fromElliot,int fromTimeFrame)'),
                ('isEma200StateValid', 'bool isEma200StateValid(Elliot fromElliot,int fromTimeFrame)'),
                ('isEma200DirectionMatched', 'bool isEma200DirectionMatched(Elliot fromElliot,int fromTimeFrame,bool fromIsBuy)')):
            fixture += wrap(decision, name, signature)
        fixture += r'''
}
public class Mtf3In3IndicatorEntryFilter : Api {
 const double EMPTY_VALUE=double.MaxValue;
 static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
''' + wrap(shared, 'isValidEma200Price', 'static bool isValidEma200Price(double fromPrice)') + r'''
''' + wrap(shared, 'evaluateEma200', 'static int evaluateEma200(bool fromH1Matched,bool fromRequireH4,ElliotAll fromSource,string fromSymbol,bool fromIsBuy)') + r'''
}
public class Legacy : Api {
'''+wrap(base, 'isD1DirectionCorrectionAllowed', 'virtual bool isD1DirectionCorrectionAllowed()')+r'''
}
public class ElliotTimeFrameRange:Api {
 static int[] frames={100,101,PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1};
 public static int indexOf(int frame){return Array.IndexOf(frames,frame);}
 public static int at(int index){return frames[index];}
}
public class Mtf3In3AddedPointPolicy:Api {
''' + wrap(added,'countHigher','static int countHigher(ElliotAll fromAnalysis)') + r'''
''' + wrap(added,'allows','static bool allows(ElliotAll fromSelected,int fromLimit)') + r'''
}
public class LegacyCorrection {
 public bool enabled=false;
 public bool matches(ElliotAll original,ElliotAll selected,int first,bool buy){throw new Exception("legacy path");}
}
public class Strategy : Legacy {
 public int higherAddedPointLimit=1;
 public LegacyCorrection directionCorrection=new LegacyCorrection();
 public int getCorrectionTimeFrame(){return 0;}
 public MarketContext marketContext=new MarketContext("USDJPY",PERIOD_M1);
 public ElliotAll elliotAll=new ElliotAll();public bool isBuy=true;
 public GmmaHandlePool confirmedM5Gmma {get{return elliotAll.pool.gmma;}}
 public bool m5GmmaRequired=true;
 public Logger logger=new Logger();public string lastGmmaState="";
 public ElliotAll original;
 public ElliotAll getSourceElliotAll(){return original??elliotAll;}
 const double EMPTY_VALUE=double.MaxValue;
 static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 public bool ZZE_M1_H4_EMA200_FILTER_ENABLED=true;
 bool isUptrend {get{return isBuy;}}
 bool isSpread(){return true;}
 bool isTimeFrameAnalysisDirectionConditionMatched(){return true;}
 bool isTimeFrameDirectionAlignmentConditionMatched(){return true;}
 bool isTimeFrameZigZagConfirmedConditionMatched(){return !elliotAll.elliotCurrent.point.isAddedPoint;}
 bool isTimeFrameWaveConditionMatched(){return true;}
 bool isTimeFrameHigherConfirmationConditionMatched(){return true;}
 bool isCurrencyStrengthEntryAllowed(){return true;}
 bool isJudge(){return evaluateJudgeStep()==MTF3IN3_JUDGE_PASSED;}
 const int EA_CSV_DISABLED=0,EA_CSV_ON_MATCH=1,EA_CSV_ON_ENTRY=2;
 bool isJudgeMatched,isAlert,isEntryEvaluated,isEntry,allowEntry=true;
 int signalCountResult,attempts,csvCalls,stopLossCalls;
 string mailTitile,name="M1";
 Strategy sourceElliotAll {get{return this;}}
 int addCount(long time,bool buy){return ++attempts;}
 void setCsvText(){csvCalls++;}
 void setStopLoss(){stopLossCalls++;}
 void setEntry(){Check(isAlert && isEntryEvaluated && signalCountResult==1,"first alert only");isEntry=allowEntry;}
 void nextBar(int fromCsvMode=EA_CSV_ON_MATCH){
  Strategy fromSignalCount=this;long sourceSignalTime=777;bool sourceIsBuy=isBuy;int entryCount=1;
  isJudgeMatched=isAlert=isEntryEvaluated=isEntry=false;signalCountResult=0;
''' + syntax(count_block) + r'''
 }
'''
        for name, signature in (
                ('isD1DirectionCorrectionAllowed', 'override bool isD1DirectionCorrectionAllowed()'),
                ('isCurrencyStrengthDirectionOnly', 'bool isCurrencyStrengthDirectionOnly()'),
                ('isTimeFrameEma200ConditionMatched', 'bool isTimeFrameEma200ConditionMatched()'),
                ('evaluateEma200JudgeStep', 'int evaluateEma200JudgeStep()'),
                ('evaluateGmmaJudgeStep', 'int evaluateGmmaJudgeStep()'),
                ('isGmmaCountMatched', 'bool isGmmaCountMatched(int fromCount)'),
                ('recordGmmaState', 'int recordGmmaState(string fromReason,int fromStep,int fromM5Trend,int fromM5Cross,int fromM1Trend,int fromM1Cross)')):
            fixture += wrap(source, name, signature)
        fixture += wrap(common, 'evaluateJudgeStep', 'int evaluateJudgeStep()')
        fixture += wrap(base, 'resolveDirectionCorrectionTimeFrame',
                        'bool resolveDirectionCorrectionTimeFrame(ElliotAll fromOriginal,ref int fromCorrectionTimeFrame)')
        fixture += r'''
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 public static string Run(){
  foreach(bool side in new[]{true,false}){
   foreach(bool requireM5 in new[]{false,true}){
   foreach(int position in new[]{0,1,2,3}){
    foreach(int count in new[]{-3,-2,-1,0,1,2,3}){
     var strategy=new Strategy();strategy.isBuy=side;strategy.m5GmmaRequired=requireM5;int pass=side?2:-2;
     strategy.confirmedM5Gmma.trend=strategy.confirmedM5Gmma.cross=pass;
     var m1=strategy.elliotAll.elliotCurrent.oscillator;m1.gmmaTrendCount=m1.gmmaCrossCount=pass;
     if(position==0)strategy.confirmedM5Gmma.trend=count;
     if(position==1)strategy.confirmedM5Gmma.cross=count;
     if(position==2)m1.gmmaTrendCount=count;
     if(position==3)m1.gmmaCrossCount=count;
     bool expected=(!requireM5 && position<2) || (side?count>=2:count<=-2);int step=strategy.evaluateGmmaJudgeStep();
     Check((step==MTF3IN3_JUDGE_PASSED)==expected,"GMMA threshold "+side+"/"+position+"/"+count);
     string[] reasons={"M5_GMMA_TREND_WAIT","M5_GMMA_CROSS_WAIT","M1_GMMA_TREND_WAIT","M1_GMMA_CROSS_WAIT"};
     Check(strategy.lastGmmaState.Contains(expected?"GMMA_PASSED":reasons[position]),"wait reason");
     Check(strategy.confirmedM5Gmma.lastShift==(requireM5?1:-1),"M5 read only when required");
     strategy.evaluateGmmaJudgeStep();Check(strategy.logger.lines.Count==1,"deduplicate same state");
    }
   }
  }
  }
  var current=new Strategy();current.confirmedM5Gmma.available=false;
  Check(current.evaluateGmmaJudgeStep()!=MTF3IN3_JUDGE_PASSED && current.lastGmmaState.Contains("M5_GMMA_UNAVAILABLE"),"failed CopyBuffer blocks");
  current.m5GmmaRequired=false;
  Check(current.evaluateGmmaJudgeStep()==MTF3IN3_JUDGE_PASSED,"normal ignores unavailable M5 GMMA");
  current.elliotAll.pool=null;
  Check(current.evaluateGmmaJudgeStep()==MTF3IN3_JUDGE_PASSED,"normal does not require M5 handles");
  current.elliotAll.isAnalysisSucceeded=false;
  Check(current.evaluateGmmaJudgeStep()!=MTF3IN3_JUDGE_PASSED,"failed analysis blocks");
  // Monitor creates/discards strategies while retaining the symbol's pool.
  int[] order={PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1};
  for(int idx=2;idx<order.Length;idx++)for(int mask=0;mask<64;mask++){
   var adopted=new ElliotAll();adopted.marketContext.timeFrame=order[idx];adopted.elliotCurrent=adopted.getElliot(order[idx]);
   int expected=0;
   for(int i=0;i<order.Length;i++){
    bool added=(mask & (1<<i))!=0;
    adopted.getElliot(order[i]).point.isAddedPoint=added;
    if(i<idx && added)expected++;
   }
   Check(Mtf3In3AddedPointPolicy.countHigher(adopted)==expected,"higher frames only "+idx+"/"+mask);
   foreach(int limit in new[]{-1,0,1,2})
    Check(Mtf3In3AddedPointPolicy.allows(adopted,limit)==(limit<0||expected<=limit),"added-point limit "+limit);
  }
  var missing=new ElliotAll();missing.getElliot(PERIOD_H4).point=null;
  Check(!Mtf3In3AddedPointPolicy.allows(missing,2) && Mtf3In3AddedPointPolicy.allows(missing,-1),"missing point");
  missing.frames.Remove(PERIOD_H4);
  Check(Mtf3In3AddedPointPolicy.countHigher(missing)==-1,"missing frame");
  var shared=new ElliotAll();int before=Gmma.disposals;
  for(int i=0;i<3;i++){
   current=new Strategy();current.elliotAll=shared;
   Check(current.evaluateGmmaJudgeStep()==MTF3IN3_JUDGE_PASSED,"next Monitor evaluation can reuse M5 handles");
   Check(shared.pool.gmma.alive && Gmma.releases==0,"borrower must not release shared handles");
  }
  Check(Gmma.disposals==before+3,"local reader destroyed after every evaluation");
  current=new Strategy();current.elliotAll.pool=null;
  Check(current.evaluateGmmaJudgeStep()!=MTF3IN3_JUDGE_PASSED && current.lastGmmaState.Contains("M5_GMMA_UNAVAILABLE"),"missing pool blocks without private handles");
  foreach(bool buy in new[]{true,false}){
   current=new Strategy{isBuy=buy,original=new ElliotAll()};
   var h1=current.elliotAll.getElliot(PERIOD_H1).oscillator.ema200;
   h1.isBuy=buy;h1.isSell=!buy;h1.label=buy?"BUY":"SELL";
   var h4=current.original.getElliot(PERIOD_H4).oscillator.ema200;
   var corrected=current.elliotAll.getElliot(PERIOD_H4).oscillator.ema200;
   corrected.isBuy=buy;corrected.isSell=!buy;corrected.label=h1.label;
   h4.isBuy=!buy;h4.isSell=buy;h4.label=buy?"SELL":"BUY";
   current.m5GmmaRequired=false;
   var m1Signal=current.original.getElliot(PERIOD_M1).oscillator;
   m1Signal.gmmaTrendCount=m1Signal.gmmaCrossCount=buy?2:-2;
   Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_H4_EMA200_MISMATCH,"original H4 blocks despite corrected direction");
   current.nextBar();
   Check(!current.isAlert && !current.isEntryEvaluated && current.attempts==0,"H4 mismatch leaves first signal available");
   current.ZZE_M1_H4_EMA200_FILTER_ENABLED=false;
   Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_PASSED,"disabled H4 filter retains H1-only behavior");
   current.ZZE_M1_H4_EMA200_FILTER_ENABLED=true;
   h4.isBuy=buy;h4.isSell=!buy;h4.label=h1.label;
   current.elliotAll.getElliot(PERIOD_D1).point.isAddedPoint=true;
   current.elliotAll.getElliot(PERIOD_H1).point.isAddedPoint=true;
   current.nextBar();
   Check(current.attempts==0 && current.evaluateJudgeStep()==MTF3IN3_JUDGE_ZIGZAG,"two higher added points block before count");
   current.elliotAll.getElliot(PERIOD_H1).point.isAddedPoint=false;
   current.elliotAll.elliotCurrent.point.isAddedPoint=true;
   current.nextBar();
   Check(current.attempts==0 && current.evaluateJudgeStep()==MTF3IN3_JUDGE_ZIGZAG,"current added point still blocks");
   current.elliotAll.elliotCurrent.point.isAddedPoint=false;
   current.original.getElliot(PERIOD_H4).point.isAddedPoint=true;
   current.original.getElliot(PERIOD_H1).point.isAddedPoint=true;
   Check(current.csvCalls==0 && current.stopLossCalls==0,"no work before a match");
   current.nextBar(EA_CSV_DISABLED);
   Check(current.isAlert && current.isEntryEvaluated && current.attempts==1,"first eligible bar after H4 aligns");
   Check(current.csvCalls==0 && current.stopLossCalls==1,"skip only CSV on entry");
   current.nextBar(EA_CSV_DISABLED);
   Check(!current.isAlert && !current.isEntryEvaluated && current.attempts==2,"no duplicate after first signal");
   Check(current.csvCalls==0 && current.stopLossCalls==2,"skip only CSV on repeated signals");
   current.nextBar();
   Check(current.csvCalls==1 && current.stopLossCalls==3,"default builds CSV for every match");
   current.attempts=0;current.allowEntry=false;
   current.nextBar(EA_CSV_ON_ENTRY);
   Check(current.isAlert && !current.isEntry && current.csvCalls==1,"no trade CSV for alert only");
   current.attempts=0;current.allowEntry=true;
   current.nextBar(EA_CSV_ON_ENTRY);
   Check(current.isEntry && current.csvCalls==2,"entry keeps original trade CSV");
   current.nextBar(EA_CSV_ON_ENTRY);
   Check(!current.isEntry && current.csvCalls==2 && current.stopLossCalls==6,"repeated match skips CSV only");
   foreach(double price in new[]{140.0,150.0,160.0}){
    h4.ema200Shift1=price;
    Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_PASSED,"matching H4 allows any line order");
   }
   h4.isBuy=h4.isSell=false;h4.label="NONE";
   Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_H4_EMA200_NONE,"valid NONE");
   foreach(double price in new[]{0.0,double.NaN,EMPTY_VALUE}){
    h4.ema200Shift1=price;
    Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE,"empty EMA is not NONE");
   }
   h4.ema200Shift1=150;h4.isBuy=h4.isSell=true;
   Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE,"inconsistent H4 flags");
   h4.isBuy=buy;h4.isSell=!buy;h4.label=h1.label;h4.marketContext.symbolName="EURJPY";
   Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE,"different symbol");
   current.original.frames.Remove(PERIOD_H4);
   Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE,"missing H4");
  }
  current=new Strategy();Check(current.evaluateJudgeStep()==MTF3IN3_JUDGE_PASSED,"BUY H1 and H4");
  current.isBuy=false;Check(current.evaluateEma200JudgeStep()==MTF3IN3_JUDGE_EMA200,"opposite H1 checked before H4");
  var ema=current.elliotAll.getElliot(PERIOD_H1).oscillator.ema200;ema.isBuy=false;ema.isSell=true;ema.label="SELL";
  Check(current.isTimeFrameEma200ConditionMatched(),"SELL H1");
  ema.isSell=false;ema.label="NONE";Check(!current.isTimeFrameEma200ConditionMatched(),"NONE blocks");
  current.elliotAll.frames.Remove(PERIOD_H1);Check(!current.isTimeFrameEma200ConditionMatched(),"missing H1 blocks");
  Check(current.isCurrencyStrengthDirectionOnly() && !new Legacy().isD1DirectionCorrectionAllowed(),"normal-only policy");
  foreach(bool side in new[]{true,false}){
   foreach(int frame in new[]{PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5}){
    current=new Strategy();foreach(var elliot in current.elliotAll.frames.Values)elliot.Side(side);
    current.elliotAll.getElliot(frame).Side(!side);int correction=-1;
    bool allowed=current.resolveDirectionCorrectionTimeFrame(current.elliotAll,ref correction);
    Check(allowed==(frame!=PERIOD_M5),"single correction "+frame);
    if(allowed)Check(correction==frame,"selected correction");
   }
  }
  current=new Strategy();current.elliotAll.getElliot(PERIOD_D1).Side(false);current.elliotAll.getElliot(PERIOD_H4).Side(false);
  int rejected=-1;Check(!current.resolveDirectionCorrectionTimeFrame(current.elliotAll,ref rejected) && rejected==PERIOD_CURRENT,"two mismatches rejected");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Strategy]::Run()'))

    def test_shift_override_and_normal_run_metadata(self):
        gmma = (ROOT / 'Include/Mstng/Oscillator/Gmma.mqh').read_text(encoding='utf-8-sig')
        body = method(gmma, 'getAnalysisValues')
        self.assertIn('if (fromShift >= 0)', body)
        self.assertIn('shift = fromShift;', body)
        self.assertIn('CopyBuffer(this.ema30Handle, 0, shift,', body)
        self.assertIn('CopyBuffer(this.ema60Handle, 0, shift,', body)
        self.assertIn('const int fromShift = -1', gmma)
        normal = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        self.assertRegex(normal, r'const M1CurrencyStrengthGapDirectionMode m1CurrencyStrengthGapDirectionMode\s*=\s*M1_CURRENCY_STRENGTH_GAP_OFF')
        controller = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        controller += (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunInputBuilder.mqh').read_text(encoding='utf-8-sig')
        controller += (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/Mtf3In3StrategyVersion.mqh').read_text(encoding='utf-8-sig')
        policy = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotEntryPolicy.mqh').read_text(encoding='utf-8-sig')
        self.assertRegex(policy, r'const bool ZZE_M1_H4_EMA200_FILTER_ENABLED\s*=\s*true;')
        self.assertNotIn('m1H4Ema200EntryPolicy=', controller)
        for value in ('MTF3IN3_M1_D1_WAVE_H1_EMA_GMMA_M1_ONLY_H4_EMA_SIGNAL_H1_RANGE_V46',
                      'policy.loadM1();', 'getEma200Policy(policy.requireH4Ema200)', 'return "H1_ONLY"', 'return "H1_H4"',
                      'm1Ema200DirectionPolicy=" + ema200Policy', 'm1Ema200SignalPolicy=" + ema200Policy',
                      'm1H4Ema200FilterEnabled=',
                      'appendWaveSettings(inputText, "m1", "M5", "M1");',
                      'D1WaveDirectionCondition=ADOPTED_WAVE_MATCH_ENTRY',
                      'getRangeFilterText("m1", policy.limitH1Range, policy.rangeMode)',
                      'H1RangeFilterEnabled=', 'H1RangeFilterMode=', 'H1RangeFilterStatisticsPeriod=',
                      'H1RangeFilterPolicy=ADOPTED_PARENT_135_SAME_DIRECTION_NATIVE_GTE_UNKNOWN_ALLOW',
                      'm1CurrencyStrengthCondition=MEDIUM_SHORT_DIRECTION_ONLY', 'm1GmmaCondition=M1_TREND_CROSS_2', 'm1M5GmmaRequired=false',
                      'D1_OR_H4_OR_H1_OR_M15_ONE_WITH_M5_REQUIRED'):
            self.assertIn(value, controller)


if __name__ == '__main__':
    unittest.main()
