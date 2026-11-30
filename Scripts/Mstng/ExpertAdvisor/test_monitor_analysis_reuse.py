"""Execute production Monitor evaluation/cleanup with resource-counting substitutes."""
import re
import unittest

from test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax

MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def adapt(path, name):
    value = syntax(method(path.read_text(encoding='utf-8-sig'), name))
    value = re.sub(r'\b(ElliotAll|ExpertAdvisorMTF_3in3)\s*\*', r'\1 ', value)
    value = re.sub(r'delete ([\w.]+);', r'\1.Dispose();', value)
    value = value.replace('datetime ', 'long ')
    value = value.replace('SignalCount provisionalCount(fromState.marketContext);',
                          'SignalCount provisionalCount = new SignalCount(fromState.marketContext);')
    return value


class MonitorAnalysisReuseTests(unittest.TestCase):
    def test_repeated_analysis_failures_and_resource_lifetime(self):
        source = r'''
using System;
public class Api {
 public const int ZIGZAG_MONITOR_ERROR=3,ZIGZAG_MONITOR_WAITING=0,ZIGZAG_MONITOR_NOT_MATCHED=1,ZIGZAG_MONITOR_ENTRY=2;
 public static int mode,stableCalls;public static bool failStrategy;
 public static SignalCount GetPointer(SignalCount count){return count;}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Resource : Api {
 public bool disposed;public virtual void Dispose(){Check(!disposed,"double release");disposed=true;}
}
public class MarketContext {public string symbolName;public MarketContext(string name){symbolName=name;}}
public class SignalCount {public int count;public SignalCount(MarketContext context){}public int addCount(long time,bool buy){return ++count;}}
public class MqlTick {}
public class CurrencyStrengthExecutionInfo {public bool isDirectionAligned(bool buy){return true;}}
public class Point {public long barTime=777;}
public class Elliot {public bool isBuy=true;public Point getLatestPoint2(){return new Point();}}
public class ElliotAll : Resource {
 public static int created;public MarketContext marketContext;public Resource pool;
 public bool isTimer,isSendMail,isMailValidationFileEnabled,isH1DisplayWaveEntryLimitEnabled,isCurrencyStrengthEntryFilterEnabled,isAnalysisSucceeded;
 public int timerSeconds;public Elliot elliotCurrent;public CurrencyStrengthExecutionInfo strength;
 public ExpertAdvisorMTF_3in3 borrower;public object frameStorage=new object();
 public ElliotAll(MarketContext context){marketContext=context;created++;}
 public void setAnalysisStartTimeFrame(int frame){}
 public void setOscillatorHandlePool(Resource value){pool=value;}
 public void setCurrencyStrengthExecutionInfo(CurrencyStrengthExecutionInfo value){strength=value;}
 public bool analyze(MqlTick quote){
  stableCalls=0;Check(!isAnalysisSucceeded && elliotCurrent==null,"old analysis leaked");
  Check(pool!=null && !pool.disposed && strength!=null && isTimer && timerSeconds==5,"configuration reapplied");
  elliotCurrent=new Elliot();isAnalysisSucceeded=mode!=1;return isAnalysisSucceeded;
 }
 public void resetForAnalysis(){
  Check(borrower==null || borrower.source==null,"strategy must release references first");
  isAnalysisSucceeded=false;elliotCurrent=null;pool=null;strength=null;isTimer=false;timerSeconds=0;
 }
 public override void Dispose(){Check(borrower==null || borrower.disposed,"strategy destroyed before original");base.Dispose();}
}
public class OwnedList {public int items;public void Clear(){items=0;}}
public class Mtf3In3AlertResult {public bool isJudge,isEntry;}
public class ExpertAdvisorMTF_3in3 : Resource {
 public static int created;public MarketContext marketContext;public ElliotAll source;public SignalCount counter;
 public Resource corrected,expertAdvisorEma200;public OwnedList elliottWaveInfoList=new OwnedList();
 public bool outcome;public string lastGmmaState="";
 public ExpertAdvisorMTF_3in3(MarketContext context){marketContext=context;created++;}
 public void analyze(ElliotAll original,SignalCount provisional){
  Check(source==null && counter==null && corrected==null && !outcome && lastGmmaState=="","old strategy state leaked");
  Check(original.marketContext.symbolName==marketContext.symbolName,"cross-symbol reuse");
  source=original;original.borrower=this;counter=provisional;counter.addCount(777,true);
  corrected=new Resource();expertAdvisorEma200=new Resource();elliottWaveInfoList.items=8;outcome=true;lastGmmaState="previous";
 }
 public Mtf3In3AlertResult getAlertResult(){return new Mtf3In3AlertResult{isJudge=true,isEntry=true};}
 public bool isJudgmentPreparationPending(){return mode==4;}
 public object getJudgmentElliotAll(){return source;}
 public int getCorrectionTimeFrame(){return 1;}
 public int getJudgeStep(){return 1;}
 public string getJudgmentAlertText(){return "ENTRY";}
 void resetAnalysisReferences(){source=null;counter=null;outcome=false;}
 void resetStrategySpecificAnalysisOutcome(){if(corrected!=null){corrected.Dispose();corrected=null;}}
 public void resetForAnalysis(){
''' + adapt(ROOT / 'Include/Mstng/ExpertAdvisor/AbstractExpertAdvisor.mqh', 'resetForAnalysis') + r'''
  lastGmmaState="";
 }
 public override void Dispose(){resetForAnalysis();base.Dispose();}
}
public class Capture {public int signalCount;public string value="";public void capture(params object[] values){value="captured";}}
public class ZigZagElliotMonitorResult {
 public int status;public bool completed,isBuy;public long signalTime,barTime;public string message,shortMessage;
 public Capture directions=new Capture(),waves=new Capture(),details=new Capture();
 public string Snapshot(){return status+"|"+completed+"|"+isBuy+"|"+signalTime+"|"+message+"|"+shortMessage+"|"+directions.value+"|"+waves.value+"|"+details.signalCount;}
}
public class Config {public int retrySeconds=5;}
public class ZigZagElliotAnalysisProfile {public static int getAnalysisStartTimeFrame(){return 1;}}
public class State {
 public MarketContext marketContext;public Resource strengthProvider,oscillatorHandlePool=new Resource();
 public ElliotAll analysis;public ExpertAdvisorMTF_3in3 strategy;public SignalCount signalCount;
 public State(string name){marketContext=new MarketContext(name);signalCount=new SignalCount(marketContext);}
 public void clearAnalysisResults(){
''' + adapt(MONITOR / 'ZigZagElliotMonitorSymbolState.mqh', 'clearAnalysisResults') + r'''}
 public void releaseAnalysisResources(){
''' + adapt(MONITOR / 'ZigZagElliotMonitorSymbolState.mqh', 'releaseAnalysisResources') + r'''}
}
public class Evaluator : Api {
 public Config config=new Config();
 ExpertAdvisorMTF_3in3 createStrategy(MarketContext context){if(failStrategy)return null;return new ExpertAdvisorMTF_3in3(context);}
 bool isEvaluationStable(State state,ElliotAll original){stableCalls++;return !(mode==2 || (mode==3 && stableCalls==2));}
 public void evaluateAnalysis(State fromState,CurrencyStrengthExecutionInfo fromExecutionInfo,MqlTick fromQuote,ZigZagElliotMonitorResult fromResult){
''' + adapt(MONITOR / 'ZigZagElliotMonitorEvaluator.mqh', 'evaluateAnalysis') + r'''}
}
public class Fixture : Api {
 static ZigZagElliotMonitorResult Run(Evaluator evaluator,State state){
  var result=new ZigZagElliotMonitorResult();evaluator.evaluateAnalysis(state,new CurrencyStrengthExecutionInfo(),new MqlTick(),result);
  Check(state.analysis==null || (!state.analysis.isAnalysisSucceeded && state.analysis.elliotCurrent==null && state.analysis.pool==null),"results and borrowed pool cleared");
  Check(state.strategy==null || (state.strategy.source==null && state.strategy.counter==null && state.strategy.corrected==null && state.strategy.expertAdvisorEma200==null && !state.strategy.outcome && state.strategy.elliottWaveInfoList.items==0),"strategy results/references cleared");
  Check(!state.oscillatorHandlePool.disposed,"shared handles retained");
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
   fresh.releaseAnalysisResources();fresh.oscillatorHandlePool=new Resource();
  }
  Check(reused.signalCount.count==3,"failures must not consume persistent count");
  var other=new State("GBPJPY");mode=0;Check(Run(evaluator,other).status==ZIGZAG_MONITOR_ENTRY,"other symbol starts independently");
  Check(!Object.ReferenceEquals(other.analysis,reused.analysis),"no shared mutable analysis across symbols");
  var oldPool=reused.oscillatorHandlePool;int oldCount=reused.signalCount.count;
  reused.releaseAnalysisResources();reused.releaseAnalysisResources();
  Check(oldPool.disposed && reused.analysis==null && reused.strategy==null && reused.signalCount.count==oldCount,"target removal releases resources but retains signal count");
  reused.oscillatorHandlePool=new Resource();Run(evaluator,reused);
  Check(!Object.ReferenceEquals(original,reused.analysis),"rejoin creates fresh resources");
  var partial=new State("EURJPY");failStrategy=true;Check(Run(evaluator,partial).status==ZIGZAG_MONITOR_ERROR,"partial creation failure");
  var retained=partial.analysis;failStrategy=false;Run(evaluator,partial);Check(Object.ReferenceEquals(retained,partial.analysis),"retry uses surviving empty analysis");
  reused.releaseAnalysisResources();fresh.releaseAnalysisResources();other.releaseAnalysisResources();partial.releaseAnalysisResources();
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
