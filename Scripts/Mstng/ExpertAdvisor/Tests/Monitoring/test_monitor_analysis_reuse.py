"""Execute production Monitor evaluation/cleanup with resource-counting substitutes."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax
from Common.test_m5_observation_history_reader import entry_ranks_fixture

MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def adapt(path, name):
    value = syntax(method(path.read_text(encoding='utf-8-sig'), name))
    value = re.sub(r'\b(ElliotAll|ExpertAdvisorMTF_3in3)\s*\*', r'\1 ', value)
    value = re.sub(r'delete ([\w.]+);', r'\1.Dispose();', value)
    value = value.replace('datetime ', 'long ').replace('Mtf3In3JudgeStep ', 'int ')
    value = value.replace('ZigZagElliotMonitorEvaluationGuard.isEvaluationStable(', 'this.isEvaluationStable(')
    value = value.replace('SignalCount provisionalCount(fromState.marketContext);',
                          'SignalCount provisionalCount = new SignalCount(fromState.marketContext);')
    value = value.replace('JpyPipConversion conversion;', 'JpyPipConversion conversion = new JpyPipConversion();')
    value = value.replace('H1RangeWarning range;', 'H1RangeWarning range = new H1RangeWarning();')
    value = value.replace('ZigZagElliotJudgmentResult judgment;', 'ZigZagElliotJudgmentResult judgment = new ZigZagElliotJudgmentResult();')
    value = value.replace('H1RangeWarning settings;', 'H1RangeWarning settings = new H1RangeWarning();')
    value = value.replace('ElliotEntryBackgroundResult display;', 'var display=new ElliotEntryBackgroundResult();')
    value = value.replace('fromReason, fromResult.shortMessage)', 'fromReason, ref fromResult.shortMessage)')
    return value.replace('ZigZagPoint *', 'Point ')


class MonitorAnalysisReuseTests(unittest.TestCase):
    def test_repeated_analysis_failures_and_resource_lifetime(self):
        types = (MONITOR / 'ZigZagElliotMonitorTypes.mqh').read_text(encoding='utf-8-sig')
        reasons = ''.join(f'public const int {name}={value};\n' for name, value in
                          re.findall(r'(ZIGZAG_MONITOR_REASON_\w+) = (\d+)', types))
        inputs = MONITOR.parent / 'ZigZagElliot/Analysis/ZigZagElliotAnalysisInputs.mqh'
        display = MONITOR.parent / 'ZigZagElliot/Alert/ElliotEntryBackgroundResult.mqh'
        text = MONITOR.parent / 'ZigZagElliot/Alert/Policy/ZigZagElliotEntryText.mqh'
        policy = text.with_name('ZigZagElliotEntryPolicy.mqh').read_text(encoding='utf-8-sig')
        reasons += 'public ' + re.search(r'const int ZZE_ENTRY_SIGNAL_COUNT = [0-9]+;', policy)[0]
        steps = re.findall(r'case (MTF3IN3_JUDGE_\w+):', method(text.read_text(encoding='utf-8-sig'), 'reason'))
        reasons += ''.join(f'public const int {step}={i};\n' for i, step in enumerate(steps))
        source = r'''
using System;
public class Mtf3In3AddedPointPolicy {public static int countHigher(ElliotAll selected){return 2;}}
public class Api {
 public static string IntegerToString(int value){return value.ToString();}
''' + reasons + r'''
 public const int ZIGZAG_MONITOR_ERROR=3,ZIGZAG_MONITOR_WAITING=0,ZIGZAG_MONITOR_NOT_MATCHED=1,ZIGZAG_MONITOR_ENTRY=2;
 public const int EA_CSV_DISABLED=0,PERIOD_CURRENT=0; public static int _Period=1; public const int PERIOD_M5=5,PERIOD_M15=15;
 public class MonitorFrame {public static int rangeMode(){return 1;}public static string label(){return "M1";}}
 public class TimeUtil {public static string convertTimeFrameToString(int frame){return "M"+frame;}}
 public static int upperFrame(int fromFrame){''' + adapt(text, 'upperFrame') + r'''}
 public static string wavePair(int fromFrame){''' + adapt(text, 'wavePair') + r'''}
 public class ZigZagElliotEntryText {
  public static string correctionReason(int fromFrame,string fromReason,ref string toShort){
''' + adapt(text, 'correctionReason') + r'''}
 }
 public static string reasonText(int fromFrame,int fromStep){''' + adapt(text, 'reason') + r'''}
 public static int mode,stableCalls,captures;public static bool failStrategy;
 public static SignalCount GetPointer(SignalCount count){return count;}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Resource : Api {
 public bool disposed;public virtual void Dispose(){Check(!disposed,"double release");disposed=true;}
}
public class MarketContext {public string symbolName;public MarketContext(string name){symbolName=name;}}
public class SignalCount:Api {
 public int count;public bool persistent;
 public SignalCount(MarketContext context){}
 public int addCount(long time,bool buy){if(persistent)Check(stableCalls==2 && captures==3,"capture and stability checks precede persistent count");return ++count;}
}
public class MqlTick {}
public class JpyPipConversion {public void clear(){}}
public class H1RangeWarning {public bool enabled;public int mode;}
public class H1RangeWarningAnalyzer:Api {
 public static void buildForNotification(object analysis,bool buy,H1RangeWarning entry,H1RangeWarning settings,H1RangeWarning result){
  Check(analysis!=null && buy && entry.enabled && entry.mode==1 && settings.enabled && settings.mode==1,"reuse M1 P50");
 }
}
public class Priority {public void capture(H1RangeWarning result){}}
public class CurrencyStrengthExecutionInfo {
 public bool isExactLongMediumM5Bar(){return true;} public bool isExactMediumShortM5Bar(){return true;} public bool isExactM5Bar(){return true;}
 public bool isDirectionAligned(bool buy){return false;}public bool isMediumShortDirectionAligned(bool buy){return true;}}
''' + entry_ranks_fixture() + r'''
public class Point {public bool isAddedPoint;public long barTime=777;}
public class Elliot {public bool isBuy=true;public Point getLatestPoint(){return new Point();}public Point getLatestPoint2(){return new Point();}}
public class ElliotAll : Resource {
 public static int created;public int secondCorrectionTimeFrame=15;public MarketContext marketContext;public Resource pool;
 public bool isTimer,isSendMail,isMailValidationFileEnabled,isH1DisplayWaveEntryLimitEnabled,isCurrencyStrengthEntryFilterEnabled,isAnalysisSucceeded;
 public int timerSeconds;public Elliot elliotCurrent;public CurrencyStrengthExecutionInfo strength;
 public ExpertAdvisorMTF_3in3 borrower;public object frameStorage=new object();
 public ElliotAll(MarketContext context){marketContext=context;created++;}
 public void setAnalysisStartTimeFrame(int frame){}
 public void setOscillatorHandlePool(Resource value){pool=value;}
 public void setCurrencyStrengthExecutionInfo(CurrencyStrengthExecutionInfo value){strength=value;}
 public bool analyze(MqlTick quote){
  stableCalls=0;captures=0;Check(!isAnalysisSucceeded && elliotCurrent==null,"old analysis leaked");
  Check(pool!=null && !pool.disposed && strength!=null && isTimer && timerSeconds==5 && isCurrencyStrengthEntryFilterEnabled && !isSendMail,"configuration reapplied");
  elliotCurrent=new Elliot();isAnalysisSucceeded=mode!=1;return isAnalysisSucceeded;
 }
 public void resetForAnalysis(){
  Check(borrower==null || borrower.source==null,"strategy must release references first");
  isAnalysisSucceeded=false;elliotCurrent=null;pool=null;strength=null;isTimer=false;timerSeconds=0;
 }
 public override void Dispose(){Check(borrower==null || borrower.disposed,"strategy destroyed before original");base.Dispose();}
}
public class OwnedList {public int items;public void Clear(){items=0;}}
public class Mtf3In3AlertResult {public int entryCount=Api.ZZE_ENTRY_SIGNAL_COUNT;public string entryResult;public bool isJudge,isEntry,isBuy,isAlert=true;}
public class ElliotEntryBackgroundResult {
 public bool isPreparing,isBuy,isEntry,isH1RangeRejected;
 public void applyAlert(Mtf3In3AlertResult fromResult){''' + adapt(display, 'applyAlert') + r'''}
 public void applyPreparation(int fromDirection){''' + adapt(display, 'applyPreparation') + r'''}
}
public class ExpertAdvisorMTF_3in3 : Resource {
 public static int created;public MarketContext marketContext;public ElliotAll source;public SignalCount counter;
 public Resource corrected,expertAdvisorEma200;public OwnedList elliottWaveInfoList=new OwnedList();
 public bool outcome;public string lastGmmaState="";
 public ExpertAdvisorMTF_3in3(MarketContext context){marketContext=context;created++;}
 public void analyze(ElliotAll original,SignalCount provisional,int entryCount,int csvMode){
  Check(entryCount==1 && csvMode==EA_CSV_DISABLED,"first signal only and no unused CSV");
  Check(source==null && counter==null && corrected==null && !outcome && lastGmmaState=="","old strategy state leaked");
  Check(original.marketContext.symbolName==marketContext.symbolName,"cross-symbol reuse");
  source=original;original.borrower=this;counter=provisional;counter.addCount(777,true);
  corrected=new Resource();expertAdvisorEma200=new Resource();elliottWaveInfoList.items=8;outcome=true;lastGmmaState="previous";
 }
 public Mtf3In3AlertResult getAlertResult(){
  return new Mtf3In3AlertResult{isJudge=mode!=5 && mode<8,isEntry=mode<6,entryResult=mode==7?"H1_RANGE_REJECTED":""};
 }
 public bool isJudgmentPreparationPending(){return mode==4;}
 public int getBackgroundPreparationDirection(SignalCount confirmed){
  Check(confirmed.persistent && stableCalls==2 && captures==3 && source!=null && mode!=4,"stable confirmed count only");
  if(confirmed.count>0)return 0;
  if(mode==11)return 1;
  if(mode==12)return -1;
  return 0;
 }
 public static string rejection="";
 public string getJudgmentAnalysisRejectReason(){return rejection;}
 public ElliotAll getJudgmentElliotAll(){return rejection==""?source:null;}
 public H1RangeWarning getEntryH1Range(){return new H1RangeWarning{enabled=true,mode=1};}
 public int getCorrectionTimeFrame(){return 1;}
 public int getJudgeStep(){
  if(mode==13)return MTF3IN3_JUDGE_ZIGZAG;
  if(mode==8)return MTF3IN3_JUDGE_H4_EMA200_MISMATCH;
  if(mode==9)return MTF3IN3_JUDGE_H4_EMA200_NONE;
  if(mode==10)return MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE;
  return MTF3IN3_JUDGE_GMMA_CROSS;
 }
 public string getJudgmentAlertText(){return "ENTRY";}
 void resetAnalysisReferences(){source=null;counter=null;outcome=false;}
 void resetStrategySpecificAnalysisOutcome(){if(corrected!=null){corrected.Dispose();corrected=null;}}
 public void resetForAnalysis(){
''' + adapt(ROOT / 'Include/Mstng/ExpertAdvisor/AbstractExpertAdvisor.mqh', 'resetForAnalysis') + r'''
  lastGmmaState="";
 }
 public override void Dispose(){resetForAnalysis();base.Dispose();}
}
public class Capture:Api {public int correctionTimeFrame,secondCorrectionTimeFrame;public string reason="";public int signalCount;public string value="";public void capture(params object[] values){captures++;value="captured";if(values.Length==3)reason=reasonText(_Period,(int)values[1]);}}
public class ZigZagElliotMonitorResult {
 public int reasonCode;
 public int status,preparationDirection;public bool completed,isBuy,analysisAttempted=true;public long signalTime,barTime=800,targetM5BarTime=600;public string message,shortMessage,strength="retained ranks";
 public Capture directions=new Capture(),waves=new Capture(),details=new Capture();
 public Priority priority=new Priority();
 public string Snapshot(){return status+"|"+completed+"|"+isBuy+"|"+signalTime+"|"+message+"|"+shortMessage+"|"+directions.value+"|"+waves.value+"|"+details.signalCount;}
}
public class ZigZagElliotAnalysisInputs {
 public static void configure(ElliotAll fromAnalysis,bool fromTimerMode,int fromStartFrame,Resource fromPool,bool fromLimitH1,bool fromFilterStrength){
''' + adapt(inputs, 'configure') + r'''}
 public static void applyExecutionInfo(ElliotAll fromAnalysis,CurrencyStrengthExecutionInfo fromExecutionInfo,int fromTimerSeconds){
''' + adapt(inputs, 'applyExecutionInfo') + r'''}
}
public class EntryConfig {public int currencyStrengthDatabaseProfile=3;public bool h1DisplayWaveEntryLimitEnabled,decisionLogEnabled=true,currencyStrengthEnabled=true,currencyStrengthEntryFilterEnabled=true;}
public class Config {public int retrySeconds=5;public EntryConfig entryConfig=new EntryConfig();}
public class ZigZagElliotDecisionLog:Api {
 public static void write(string source,ElliotAll original,ZigZagElliotJudgmentResult judgment,int count,bool entry,int profile){
  Check(profile==3,"effective strength profile");
  Check(source=="Monitor" && stableCalls==2 && !judgment.pending && original.isAnalysisSucceeded,"stable log only");
  Check(judgment.signalTime==777 && judgment.signalIsBuy && judgment.secondCorrectionTimeFrame==(judgment.selected==null?0:15),"original signal and adopted correction");
  Check(!entry || count==1,"only first confirmed entry");
 }
}
public class OscillatorHandlePool : Resource {
 public int setups;
 public OscillatorHandlePool(MarketContext context){}
 public void setTimeframesFromMn1To(){setups++;}
}
public class ZigZagElliotStrategyFactory : Api {
 public static ExpertAdvisorMTF_3in3 create(MarketContext context,object entryConfig,bool arrows){
  Check(!arrows && entryConfig!=null,"monitor strategy configuration");
  if(failStrategy)return null;return new ExpertAdvisorMTF_3in3(context);
 }
}
public class ZigZagElliotAnalysisProfile {public static int getAnalysisStartTimeFrame(){return 1;}}
public class State {
 public MarketContext marketContext;public Resource strengthProvider;public OscillatorHandlePool oscillatorHandlePool;
 public ElliotAll analysis;public ExpertAdvisorMTF_3in3 strategy;public SignalCount signalCount;
 public State(string name){marketContext=new MarketContext(name);}
 public bool prepareAnalysisResources(){
''' + adapt(MONITOR / 'Scan/ZigZagElliotMonitorSymbolState.mqh', 'prepareAnalysisResources') + r'''}
 public bool prepareAnalysisObjects(object fromEntryConfig){
''' + adapt(MONITOR / 'Scan/ZigZagElliotMonitorSymbolState.mqh', 'prepareAnalysisObjects') + r'''}
 public void clearAnalysisResults(){
''' + adapt(MONITOR / 'Scan/ZigZagElliotMonitorSymbolState.mqh', 'clearAnalysisResults') + r'''}
 public void releaseAnalysisResources(){
''' + adapt(MONITOR / 'Scan/ZigZagElliotMonitorSymbolState.mqh', 'releaseAnalysisResources') + r'''}
}
public class ZigZagElliotJudgmentResult:Api {
 public int step,secondCorrectionTimeFrame,preparationDirection;public H1RangeWarning entryRange;
 public long signalTime;public bool signalIsBuy;
 public bool captureSource(ElliotAll fromOriginal){
''' + adapt(MONITOR.parent / 'ZigZagElliot/Alert/ZigZagElliotJudgmentResult.mqh', 'captureSource') + r'''}
 public void capturePreparation(ExpertAdvisorMTF_3in3 fromStrategy, SignalCount fromSignalCount){
''' + adapt(MONITOR.parent / 'ZigZagElliot/Alert/ZigZagElliotJudgmentResult.mqh', 'capturePreparation') + r'''}
 public ElliotAll selected;public bool pending;public int correctionTimeFrame;public string rejectReason,higherPointReason;public Mtf3In3AlertResult result;
 public void analyzeAndCapture(ExpertAdvisorMTF_3in3 fromStrategy,ElliotAll fromOriginal,SignalCount fromCount){
''' + adapt(MONITOR.parent / 'ZigZagElliot/Alert/ZigZagElliotJudgmentResult.mqh', 'analyzeAndCapture') + r'''}
 public void capture(ExpertAdvisorMTF_3in3 fromStrategy){
''' + adapt(MONITOR.parent / 'ZigZagElliot/Alert/ZigZagElliotJudgmentResult.mqh', 'capture') + r'''}
}
public class ZigZagElliotMonitorResultBuilder:Api {
 static void applyCorrectionRejection(string fromReason,ZigZagElliotMonitorResult fromResult){
''' + adapt(MONITOR / 'Evaluation/ZigZagElliotMonitorResultBuilder.mqh', 'applyCorrectionRejection') + r'''}
 public static void captureJudgment(ElliotAll fromOriginal,ZigZagElliotJudgmentResult fromJudgment,
  CurrencyStrengthExecutionInfo fromExecutionInfo,ZigZagElliotMonitorResult fromResult){
''' + adapt(MONITOR / 'Evaluation/ZigZagElliotMonitorResultBuilder.mqh', 'captureJudgment') + r'''}
 public static void applyPreparation(int fromDirection,ZigZagElliotMonitorResult fromResult){
''' + adapt(MONITOR / 'Evaluation/ZigZagElliotMonitorResultBuilder.mqh', 'applyPreparation') + r'''}
 public static void applySignalCount(ExpertAdvisorMTF_3in3 fromStrategy,Mtf3In3AlertResult fromAlertResult,
  int fromSignalCount,ZigZagElliotMonitorResult fromResult){
''' + adapt(MONITOR / 'Evaluation/ZigZagElliotMonitorResultBuilder.mqh', 'applySignalCount') + r'''}
}
public class Evaluator : Api {
 public Config fromConfig=new Config();
 bool isEvaluationStable(State state,ElliotAll original){stableCalls++;return !(mode==2 || (mode==3 && stableCalls==2));}
 public void evaluateAnalysis(State fromState,CurrencyStrengthExecutionInfo fromExecutionInfo,MqlTick fromQuote,ZigZagElliotMonitorResult fromResult){
''' + adapt(MONITOR / 'Evaluation/ZigZagElliotMonitorAnalysisRunner.mqh', 'evaluateAnalysis') + r'''}
}
public class Fixture : Api {
 static ZigZagElliotMonitorResult Run(Evaluator evaluator,State state){
  var previousPool=state.oscillatorHandlePool;
  Check(state.prepareAnalysisResources() && state.oscillatorHandlePool.setups==1,"configure pool once");
  Check(previousPool==null || previousPool==state.oscillatorHandlePool,"reuse active pool");
  state.signalCount.persistent=true;
  var result=new ZigZagElliotMonitorResult();evaluator.evaluateAnalysis(state,new CurrencyStrengthExecutionInfo(),new MqlTick(),result);
  Check(state.analysis==null || (!state.analysis.isAnalysisSucceeded && state.analysis.elliotCurrent==null && state.analysis.pool==null),"results and borrowed pool cleared");
  Check(state.strategy==null || (state.strategy.source==null && state.strategy.counter==null && state.strategy.corrected==null && state.strategy.expertAdvisorEma200==null && !state.strategy.outcome && state.strategy.elliottWaveInfoList.items==0),"strategy results/references cleared");
  Check(!state.oscillatorHandlePool.disposed,"shared handles retained");
  Check(result.barTime==800 && result.targetM5BarTime==600 && result.analysisAttempted && result.strength=="retained ranks","builder retains timing, analysis flag and strength");
  return result;
 }
 public static string Run(){
  var evaluator=new Evaluator();var reused=new State("USDJPY");var fresh=new State("USDJPY");
  object original=null,strategy=null,frames=null;
  foreach(int nextMode in new[]{0,1,2,3,4,0,0}){
   mode=nextMode;var actual=Run(evaluator,reused);var expected=Run(evaluator,fresh);
   Check(actual.Snapshot()==expected.Snapshot() && reused.signalCount.count==fresh.signalCount.count,"fresh/reuse outcome parity");
   if(original!=null)Check(Object.ReferenceEquals(original,reused.analysis) && Object.ReferenceEquals(strategy,reused.strategy) && Object.ReferenceEquals(frames,reused.analysis.frameStorage),"same outer objects and frame storage reused");
   original=reused.analysis;strategy=reused.strategy;frames=reused.analysis.frameStorage;
   fresh.releaseAnalysisResources();
  }
  Check(reused.signalCount.count==3,"failures must not consume persistent count");
  var waiting=new State("EURUSD");mode=4;
  Check(!Run(evaluator,waiting).completed && waiting.signalCount.count==0,"pending does not consume signal");
  mode=0;Check(Run(evaluator,waiting).status==ZIGZAG_MONITOR_ENTRY && waiting.signalCount.count==1,"retry consumes first signal once");
  var other=new State("GBPJPY");mode=0;Check(Run(evaluator,other).status==ZIGZAG_MONITOR_ENTRY,"other symbol starts independently");
  Check(!Object.ReferenceEquals(other.analysis,reused.analysis),"no shared mutable analysis across symbols");
  var oldPool=reused.oscillatorHandlePool;int oldCount=reused.signalCount.count;
  reused.releaseAnalysisResources();reused.releaseAnalysisResources();
  Check(oldPool.disposed && reused.analysis==null && reused.strategy==null && reused.signalCount.count==oldCount,"target removal releases resources but retains signal count");
  Run(evaluator,reused);
  Check(!Object.ReferenceEquals(original,reused.analysis),"rejoin creates fresh resources");
  var partial=new State("EURJPY");failStrategy=true;Check(Run(evaluator,partial).status==ZIGZAG_MONITOR_ERROR,"partial creation failure");
  var retained=partial.analysis;failStrategy=false;Run(evaluator,partial);Check(Object.ReferenceEquals(retained,partial.analysis),"retry uses surviving empty analysis");
  var decisions=new State("AUDJPY");mode=5;var unmatched=Run(evaluator,decisions);
  Check(unmatched.reasonCode==ZIGZAG_MONITOR_REASON_M1 && unmatched.completed && unmatched.status==ZIGZAG_MONITOR_NOT_MATCHED && unmatched.shortMessage=="M1未達" && unmatched.message=="M1エントリー条件未達" && unmatched.signalTime==777 && unmatched.isBuy && decisions.signalCount.count==0,"no judge copies result without consuming count");
  mode=6;unmatched=Run(evaluator,decisions);
  Check(unmatched.completed && unmatched.status==ZIGZAG_MONITOR_NOT_MATCHED && unmatched.details.signalCount==1 && unmatched.shortMessage=="M1未達","first judge without entry remains unmatched");
  mode=0;var repeated=Run(evaluator,decisions);
  Check(repeated.reasonCode==ZIGZAG_MONITOR_REASON_CONFIRMED && repeated.completed && repeated.status==ZIGZAG_MONITOR_NOT_MATCHED && repeated.details.signalCount==2 && repeated.shortMessage=="確認済み" && repeated.message=="同一シグナルは確認済み","later entry does not become first entry");
  var filtered=new State("CHFJPY");mode=7;var skipped=Run(evaluator,filtered);
  Check(skipped.completed && skipped.status==ZIGZAG_MONITOR_NOT_MATCHED && skipped.details.signalCount==1
    && skipped.reasonCode==ZIGZAG_MONITOR_REASON_H1_RANGE && skipped.shortMessage=="H1値幅" && skipped.details.reason.Contains("H1親波"),"range rejection consumes first alert and explains it");
  mode=0;var afterSkip=Run(evaluator,filtered);
  Check(afterSkip.status==ZIGZAG_MONITOR_NOT_MATCHED && afterSkip.details.signalCount==2 && afterSkip.shortMessage=="確認済み","no late entry after range rejection");
  filtered.releaseAnalysisResources();
  filtered=new State("USDCHF");mode=13;skipped=Run(evaluator,filtered);
  Check(skipped.completed && skipped.details.reason.Contains("上位追加点2足") && filtered.signalCount.count==0,"added points block without consuming the signal");
  mode=0;afterSkip=Run(evaluator,filtered);
  Check(afterSkip.status==ZIGZAG_MONITOR_ENTRY && filtered.signalCount.count==1,"first signal after added points clear");
  filtered.releaseAnalysisResources();
  string[] shortReasons={"H4逆方向","H4 NONE","H4取得不可"};
  for(int i=0;i<shortReasons.Length;i++){
   filtered=new State("CHFJPY");mode=8+i;skipped=Run(evaluator,filtered);
   Check(skipped.completed && skipped.status==ZIGZAG_MONITOR_NOT_MATCHED && skipped.details.signalCount==0
     && skipped.reasonCode==ZIGZAG_MONITOR_REASON_H4_EMA && filtered.signalCount.count==0 && skipped.shortMessage==shortReasons[i] && skipped.details.reason.Contains("H4 EMA200"),"H4 failure remains uncounted "+i);
   mode=0;afterSkip=Run(evaluator,filtered);
   Check(afterSkip.reasonCode==ZIGZAG_MONITOR_REASON_NONE && afterSkip.status==ZIGZAG_MONITOR_ENTRY && afterSkip.details.signalCount==1 && afterSkip.shortMessage=="ENTRY","H4 recovery can be first signal");
   filtered.releaseAnalysisResources();
  }
  var firstEntry=new State("CADJPY");
  mode=5;
  foreach(var pair in new[]{
   new[]{"M1_M5_DIRECTION_MISMATCH","M5逆方向"},new[]{"CORRECTION_LIMIT_EXCEEDED","補正上限超"},
   new[]{"H4_EMA200_UNMATCHED_OR_UNAVAILABLE","H4補正不可"},new[]{"H1_EMA200_UNMATCHED_OR_UNAVAILABLE","H1補正不可"},
   new[]{"CORRECTION_DIRECTION_INVALID","方向不正"},new[]{"CORRECTION_INPUT_INVALID","元分析不正"},new[]{"CORRECTION_DISABLED","補正無効"}}){
   ExpertAdvisorMTF_3in3.rejection=pair[0];
   var rejected=Run(evaluator,firstEntry);
   Check(rejected.completed && rejected.status==ZIGZAG_MONITOR_NOT_MATCHED && rejected.shortMessage==pair[1]
     && rejected.message==rejected.details.reason && firstEntry.signalCount.count==0,"correction reason "+pair[0]);
  }
  ExpertAdvisorMTF_3in3.rejection="";
  foreach(int direction in new[]{1,-1}){
   mode=direction>0?11:12;var ready=Run(evaluator,firstEntry);
   Check(ready.completed && ready.status==ZIGZAG_MONITOR_NOT_MATCHED && ready.preparationDirection==direction
     && ready.shortMessage==(direction>0?"買い準備":"売り準備") && ready.message.Contains("M1 GMMAクロス未達")
     && ready.isBuy && firstEntry.signalCount.count==0,"preparation uses adopted direction without consuming original signal");
  }
  mode=4;var pending=Run(evaluator,firstEntry);
  Check(!pending.completed && pending.preparationDirection==0 && pending.shortMessage=="補正待ち","pending correction clears preparation");
  mode=0;var entry=Run(evaluator,firstEntry);
  Check(entry.completed && entry.status==ZIGZAG_MONITOR_ENTRY && entry.details.signalCount==1 && entry.shortMessage=="ENTRY" && entry.message=="ENTRY","first entry text");
  mode=11;var consumed=Run(evaluator,firstEntry);
  Check(consumed.preparationDirection==0 && consumed.shortMessage=="M1未達" && firstEntry.signalCount.count==1,"no preparation after entry");
  decisions.releaseAnalysisResources();firstEntry.releaseAnalysisResources();
  reused.releaseAnalysisResources();fresh.releaseAnalysisResources();other.releaseAnalysisResources();partial.releaseAnalysisResources();
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
