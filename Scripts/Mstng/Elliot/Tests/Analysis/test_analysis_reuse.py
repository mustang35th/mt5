"""Exercise production reset/controller lifecycles with owned-resource substitutes."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class AnalysisReuseTests(unittest.TestCase):
    def test_reuse_resets_results_settings_and_owned_children_after_failure(self):
        elliot = (ROOT / 'Include/Mstng/Elliot/ElliotAll.mqh').read_text(encoding='utf-8-sig')
        controller = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotAnalysisController.mqh').read_text(encoding='utf-8-sig')

        inputs = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ZigZagElliotAnalysisInputs.mqh').read_text(encoding='utf-8-sig')
        output = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotAnalysisCsvOutput.mqh').read_text(encoding='utf-8-sig')
        close_csv = method(output, 'close').replace('this.elliotAllFile.close();', 'closes++;')

        def wrap(source, name, signature):
            source = source.replace('ElliotAll *' + name + '(', 'int ' + name + '(')
            body = method(source, name).replace('NULL', 'null').replace('::', '.')
            body = re.sub(r'\bTimeFrameInfo\s*\*', 'TimeFrameInfo ', body)
            body = re.sub(r'delete ([\w.]+);', r'\1.Dispose();', body)
            body = body.replace('ElliotAll *analysis', 'ElliotAll analysis')
            for kind in ('TodayRate', 'LossCut'):
                body = re.sub(kind + r' (\w+);', kind + r' \1=new ' + kind + '();', body)
            return 'public ' + signature + '{\n' + body + '\n}\n'

        fixture = r'''
using System;
using System.Collections.Generic;
public class Resource {
 public bool disposed;public virtual void Dispose(){if(disposed)throw new Exception("double release");disposed=true;}
}
public class Context {public string symbolName;public int timeFrame=1;public Context(string name){symbolName=name;}}
public class Logger {public void error(string scope,string message){}}
public class Pool : Resource {}
public class Csv {public int closes;public bool fileInitialized;public void close(){''' + close_csv + r'''}}
public class Value {public int value;public void clear(){value=0;}}
public class ExecutionInfo {public int value;public void reset(){value=0;}}
public class TodayRate {public Context marketContext;public double bid,ask,spread;public string bidLabel="",askLabel="";public void setMarketContext(Context context){marketContext=context;}}
public class LossCut {public Context marketContext;public double lc0,lc5,lc10,lc15,rate,diff,diffJpy;public bool isBuy;public void setMarketContext(Context context){marketContext=context;}}
public class Elliot : Resource {public int resets;public void resetForAnalysis(){resets++;}}
public class OwnedList {
 public List<Elliot> items=new List<Elliot>(16);public int Total(){return items.Count;}
 public Elliot Detach(int index){var value=items[index];items.RemoveAt(index);return value;}
 public bool Add(Elliot value){items.Add(value);return true;}
 public void Clear(){foreach(var item in items)item.Dispose();items.Clear();}
}
public class TimeFrameInfo {public bool isElliotTarget;}
public class FrameList {
 public TimeFrameInfo[] items=new TimeFrameInfo[8];public FrameList(){for(int i=0;i<8;i++)items[i]=new TimeFrameInfo();}
 public int Total(){return items.Length;}public TimeFrameInfo At(int index){return items[index];}
}
public class TimeFrameInfoAll : Resource {public FrameList timeFrameInfoList=new FrameList();}
public class ElliotAll : Resource {
 public Value h1RangeWarning=new Value();
 public const int PERIOD_CURRENT=0;public static int created;
 public Context marketContext;public OwnedList elliotList=new OwnedList(),reusableElliotList=new OwnedList();public Elliot elliotCurrent,h1W1ConfirmationElliot;
 public TimeFrameInfoAll timeFrameInfoAll=new TimeFrameInfoAll();public bool isAnalysisSucceeded,isTimer,deferHorizontalPoints,reusePastSegments,isSendMail,isMailValidationFileEnabled,isH1DisplayWaveEntryLimitEnabled,isCurrencyStrengthEntryFilterEnabled;
 public int secondCorrectionTimeFrame,execTime,timerSeconds,startTimeFrame,analysisStartTimeFrame;public string mailTitile="";
 public Value tradeTimeInfo=new Value(),trendAlignDecision=new Value(),higherStochasticMainOrderDecision=new Value();
 public TodayRate todayRate=new TodayRate();public LossCut lossCut=new LossCut();
 public ExecutionInfo currencyStrengthExecutionInfo=new ExecutionInfo();public Pool oscillatorHandlePool;
 public static bool failNext;public string snapshot;
 public ElliotAll(Context context){created++;marketContext=context;todayRate.setMarketContext(context);lossCut.setMarketContext(context);}
 public void setAnalysisStartTimeFrame(int value){analysisStartTimeFrame=value;}
 public void setOscillatorHandlePool(Pool pool){oscillatorHandlePool=pool;}
 public void setCurrencyStrengthExecutionInfo(ExecutionInfo info){currencyStrengthExecutionInfo.value=info.value;}
 public void analyze(){
  Check(reusePastSegments==isTimer,"only the chart timer reuses segments");
  Check(deferHorizontalPoints==isTimer,"only the chart timer defers horizontal points");
  Check(h1RangeWarning.value==0,"previous H1 range warning cleared");h1RangeWarning.value=9;
  Check(!isAnalysisSucceeded && elliotCurrent==null && elliotList.Total()==0 && h1W1ConfirmationElliot==null,"no previous waves or success");
  Check(execTime==0 && mailTitile=="" && tradeTimeInfo.value==0 && trendAlignDecision.value==0 && higherStochasticMainOrderDecision.value==0,"derived state reset");
  Check(todayRate.bid==0 && todayRate.ask==0 && todayRate.spread==0 && todayRate.bidLabel=="" && todayRate.askLabel=="","price reset");
  Check(lossCut.lc0==0 && lossCut.lc5==0 && lossCut.lc10==0 && lossCut.lc15==0 && lossCut.rate==0 && lossCut.diff==0 && lossCut.diffJpy==0 && !lossCut.isBuy,"loss-cut reset");
  Check(todayRate.marketContext==marketContext && lossCut.marketContext==marketContext,"context retained");
  foreach(var frame in timeFrameInfoAll.timeFrameInfoList.items)Check(!frame.isElliotTarget,"old target flags cleared");
  Check(oscillatorHandlePool!=null && !oscillatorHandlePool.disposed,"borrowed pool alive");
  snapshot=marketContext.symbolName+"|"+analysisStartTimeFrame+"|"+currencyStrengthExecutionInfo.value+"|"+timerSeconds+"|"+isTimer+"|"+isSendMail+"|"+isMailValidationFileEnabled+"|"+isH1DisplayWaveEntryLimitEnabled+"|"+isCurrencyStrengthEntryFilterEnabled;
  elliotCurrent=new Elliot();elliotList.items.Add(elliotCurrent);h1W1ConfirmationElliot=new Elliot();
  execTime=99;mailTitile="previous";tradeTimeInfo.value=trendAlignDecision.value=higherStochasticMainOrderDecision.value=9;
  todayRate.bid=todayRate.ask=todayRate.spread=9;todayRate.bidLabel=todayRate.askLabel="previous";
  lossCut.lc0=lossCut.lc5=lossCut.lc10=lossCut.lc15=lossCut.rate=lossCut.diff=lossCut.diffJpy=9;lossCut.isBuy=true;
  foreach(var frame in timeFrameInfoAll.timeFrameInfoList.items)frame.isElliotTarget=true;
  isAnalysisSucceeded=!failNext;
 }
 public override void Dispose(){elliotList.Clear();reusableElliotList.Clear();setH1W1ConfirmationElliot(null);timeFrameInfoAll.Dispose();base.Dispose();}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
'''
        fixture += wrap(elliot, 'resetForAnalysis', 'void resetForAnalysis()')
        fixture += wrap(elliot, 'recycleElliots', 'void recycleElliots()').replace('Elliot *', 'Elliot ')
        fixture += wrap(elliot, 'setH1W1ConfirmationElliot', 'void setH1W1ConfirmationElliot(Elliot fromElliotW1)')
        fixture += r'''
}
public class ElliotAnalysisResultStore {
 public ElliotAll elliotAll,heldChartResult,judgmentOriginal;
'''
        store = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Analysis/ElliotAnalysisResultStore.mqh').read_text(encoding='utf-8-sig')
        fixture += wrap(store, 'prepareElliotAll', 'ElliotAll prepareElliotAll(Context fromMarketContext)')
        fixture += wrap(store, 'getElliotAll', 'ElliotAll getElliotAll()')
        fixture += wrap(store, 'retainJudgmentOriginal', 'void retainJudgmentOriginal()')
        fixture += wrap(store, 'releaseJudgmentOriginal', 'void releaseJudgmentOriginal()')
        fixture += wrap(store, 'canHoldChartResult', 'bool canHoldChartResult()')
        fixture += wrap(store, 'holdChartResult', 'void holdChartResult()')
        fixture += wrap(store, 'finishChartResult', 'void finishChartResult(bool fromDrawn)')
        fixture += wrap(store, 'clear', 'void clear()')
        fixture += r'''
}
public class ZigZagElliotAnalysisInputs {
'''
        fixture += wrap(inputs, 'configure', 'static void configure(ElliotAll fromAnalysis,bool fromTimerMode,'
                        'int fromStartFrame,Pool fromPool,bool fromLimitH1,bool fromFilterStrength)')
        fixture += wrap(inputs, 'applyExecutionInfo', 'static void applyExecutionInfo(ElliotAll fromAnalysis,'
                        'ExecutionInfo fromExecutionInfo,int fromTimerSeconds)')
        fixture += r'''
}
public class Controller {
 public ElliotAnalysisResultStore results=new ElliotAnalysisResultStore();
 const string __FUNCTION__="analyze";public Context marketContext=new Context("CHFJPY");Logger logger=new Logger();
 public Pool oscillatorHandlePool=new Pool();public Csv csvOutput=new Csv();
 public bool timerMode=true,mailValidationFileEnabled,h1DisplayWaveEntryLimitEnabled,currencyStrengthEntryFilterEnabled;
 public int analysisStartTimeFrame=49153;
'''
        fixture += wrap(controller, 'analyze', 'bool analyze(ExecutionInfo fromExecutionInfo,int fromTimerSeconds)')
        fixture += wrap(controller, 'getElliotAll', 'ElliotAll getElliotAll()')
        fixture += wrap(controller, 'configureAnalysis', 'void configureAnalysis(ElliotAll fromAnalysis)')
        fixture += wrap(controller, 'applyExecutionInfo', 'void applyExecutionInfo(ElliotAll fromAnalysis,ExecutionInfo fromExecutionInfo,int fromTimerSeconds)')
        fixture += wrap(controller, 'canHoldChartResult', 'bool canHoldChartResult()')
        fixture += wrap(controller, 'holdChartResult', 'void holdChartResult()')
        fixture += wrap(controller, 'finishChartResult', 'void finishChartResult(bool fromDrawn)')
        fixture += wrap(controller, 'destroy', 'void destroy()')
        fixture += r'''
}
public class Fixture {
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static string Run(){
  var reused=new Controller();var info=new ExecutionInfo{value=1};
  Check(reused.analyze(info,15),"initial successful analysis");
  var root=reused.getElliotAll();var frames=root.timeFrameInfoAll;var frameArray=frames.timeFrameInfoList.items;
  var list=root.elliotList;var backing=list.items;int capacity=backing.Capacity;var pool=reused.oscillatorHandlePool;
  for(int i=0;i<6;i++){
   var previousChild=root.elliotCurrent;var previousW1=root.h1W1ConfirmationElliot;
   info.value=100+i;reused.timerMode=i%2==0;reused.mailValidationFileEnabled=i%2!=0;
   reused.h1DisplayWaveEntryLimitEnabled=i%3==0;reused.currencyStrengthEntryFilterEnabled=i%3!=0;
   reused.analysisStartTimeFrame=i%2==0?49153:16408;ElliotAll.failNext=i==2;
   int allocations=ElliotAll.created;bool success=reused.analyze(info,5+i);
   Check(success==!ElliotAll.failNext,"success/failure result not retained");
   Check(ElliotAll.created==allocations && reused.getElliotAll()==root,"root object reused");
   Check(root.timeFrameInfoAll==frames && frames.timeFrameInfoList.items==frameArray,"eight frame metadata objects reused");
   Check(root.elliotList==list && list.items==backing && backing.Capacity==capacity,"list capacity retained");
   Check(!previousChild.disposed && previousChild.resets==1 && previousW1.disposed,"frame shell reset and retained; W1 result released");
   Check(root.oscillatorHandlePool==pool && !pool.disposed,"shared indicator pool retained");
   var fresh=new Controller{timerMode=reused.timerMode,mailValidationFileEnabled=reused.mailValidationFileEnabled,
    h1DisplayWaveEntryLimitEnabled=reused.h1DisplayWaveEntryLimitEnabled,currencyStrengthEntryFilterEnabled=reused.currencyStrengthEntryFilterEnabled,
    analysisStartTimeFrame=reused.analysisStartTimeFrame};
   Check(fresh.analyze(info,5+i)==success && fresh.getElliotAll().snapshot==root.snapshot,"fresh and reused execution settings identical");fresh.destroy();
  }
  ElliotAll.failNext=false;reused.csvOutput.fileInitialized=true;reused.destroy();reused.destroy();
  Check(root.disposed && frames.disposed && pool.disposed && reused.getElliotAll()==null && reused.oscillatorHandlePool==null,"destroy owns resources once");
  Check(reused.csvOutput.closes==1,"CSV closed once");
  reused.marketContext=new Context("USDJPY");reused.oscillatorHandlePool=new Pool();
  Check(reused.analyze(info,15) && reused.getElliotAll()!=root && reused.getElliotAll().marketContext.symbolName=="USDJPY","reinitialization starts with new context");
  var pinned=reused.getElliotAll();var point=pinned.elliotCurrent;
  reused.results.retainJudgmentOriginal();reused.holdChartResult();
  Check(!reused.canHoldChartResult() && reused.getElliotAll()==pinned,"no deferred alias while pinned");
  Check(reused.analyze(info,15) && reused.getElliotAll()!=pinned && pinned.elliotCurrent==point,"original preserved");
  var live=reused.getElliotAll();
  for(int i=0;i<100;i++)Check(reused.analyze(info,15) && reused.getElliotAll()==live,"working storage reused");
  reused.results.releaseJudgmentOriginal();
  Check(pinned.disposed && !live.disposed,"only detached original released");
  reused.results.releaseJudgmentOriginal();
  Check(!live.disposed && reused.getElliotAll()==live,"repeated release leaves live result intact");
  reused.results.retainJudgmentOriginal();reused.results.releaseJudgmentOriginal();
  Check(!live.disposed && reused.getElliotAll()==live,"release before first same-bar refresh preserves live result");
  reused.results.retainJudgmentOriginal();ElliotAll.failNext=true;
  Check(!reused.analyze(info,15),"failure during correction");
  var bad=reused.getElliotAll();reused.results.releaseJudgmentOriginal();ElliotAll.failNext=false;
  Check(reused.getElliotAll()==live && bad.disposed && !live.disposed,"fallback to original on failure");
  var original=reused.getElliotAll();
  reused.holdChartResult();reused.holdChartResult();
  Check(reused.getElliotAll()==null && !reused.canHoldChartResult(),"held result is not exposed or replaced");
  reused.finishChartResult(false);
  Check(reused.getElliotAll()==original && !original.disposed,"no data restores previous result");
  reused.holdChartResult();ElliotAll.failNext=true;Check(!reused.analyze(info,15),"failed replacement");
  var failed=reused.getElliotAll();reused.finishChartResult(false);
  Check(failed.disposed && reused.getElliotAll()==original && original.isAnalysisSucceeded,"failed analysis rolled back");
  reused.holdChartResult();ElliotAll.failNext=false;Check(reused.analyze(info,15),"successful replacement");
  var replacement=reused.getElliotAll();reused.finishChartResult(true);
  Check(original.disposed && !replacement.disposed && reused.getElliotAll()==replacement,"release previous after drawing");
  reused.holdChartResult();reused.destroy();Check(replacement.disposed && reused.results.heldChartResult==null,"release held result");
  reused.destroy();return "PASS analysis reuse lifecycle";
 }
}
'''
        self.assertIn('PASS analysis reuse lifecycle', run_csharp(fixture, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
