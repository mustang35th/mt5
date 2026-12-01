"""Run production correction and M1 owner lifecycles with deterministic wave/API stubs.

Companion reuse tests exercise the real reset methods; this fixture checks correction
input replacement, parent ownership and transitions without requiring market history.
"""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database'))
from test_m5_observation_history_reader import ROOT, method, run_csharp


def wrap(path, name, signature):
    source = path.read_text(encoding='utf-8-sig')
    source = re.sub(r'\bElliot(?:All)?\s*\*\s*(?=' + name + r'\s*\()', 'int ', source)
    body = method(source, name).replace('NULL', 'null').replace('::', '.')
    body = body.replace('__FUNCTION__', '"fixture"').replace('GetPointer(this)', 'this')
    body = re.sub(r'\b(Elliot|ElliotAll)\s*\*', r'\1 ', body)
    body = body.replace('ENUM_TIMEFRAMES', 'int').replace('uint startCount', 'int startCount')
    body = body.replace('int timeFrames[];', 'int[] timeFrames=new int[0];')
    body = body.replace('ArrayResize(timeFrames,', 'ArrayResize(ref timeFrames,')
    body = re.sub(r'delete ([\w.]+);', r'\1.Dispose();', body)
    body = body.replace('fromOriginal, correctionTimeFrame)', 'fromOriginal, ref correctionTimeFrame)')
    return 'public ' + signature + '{' + body + '}\n'


class CorrectionReuseTests(unittest.TestCase):
    def test_correction_reuses_shells_and_replaces_inputs_and_parents(self):
        root = ROOT / 'Include/Mstng/Elliot/ElliotAll.mqh'
        owner = ROOT / 'Include/Mstng/ExpertAdvisor/ExpertAdvisorMtf3In3M1.mqh'
        source = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=60,PERIOD_H4=240,PERIOD_D1=1440,PERIOD_W1=10080,PERIOD_MN1=43200;
 public static int serial=1,failFrame,failRateCheck;
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static int ArraySize<T>(T[] array){return array.Length;}
 public static int ArrayResize<T>(ref T[] array,int length){Array.Resize(ref array,length);return length;}
 public static int GetTickCount(){return 0;}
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
public class Elliot : Resource {
 public static int created;public MarketContext marketContext;public bool isBuy;public int input,generation;public Elliot parent;
 public Elliot(MarketContext context){marketContext=context;created++;}
 public void resetForAnalysis(){input=0;generation=0;isBuy=false;parent=null;}
 public bool analyzeFromSnapshot(Elliot original,Elliot higher,bool direction){
  Check(!disposed && generation==0 && input==0 && parent==null,"previous correction cleared");
  Check(higher==null || (higher.generation==serial && higher!=original.parent),"current correction parent used");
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
 public static int created;public int contextChanges,rateChecks,execTime;
 public MarketContext marketContext;public Logger logger=new Logger();
 public OwnedList elliotList=new OwnedList(),reusableElliotList=new OwnedList();public Elliot elliotCurrent;
 public bool isAnalysisSucceeded,isTimer,isCurrencyStrengthEntryFilterEnabled,isH1DisplayWaveEntryLimitEnabled,isSendMail,isMailValidationFileEnabled;
 public int timerSeconds,tradeTimeInfo,todayRate,currencyStrengthExecutionInfo;public string mailTitile="";public LossCut lossCut=new LossCut();
 public ElliotAll(MarketContext context){marketContext=context;created++;}
 public void resetForAnalysis(){isAnalysisSucceeded=false;elliotCurrent=null;recycleElliots();rateChecks=0;}
 public void setMarketContext(MarketContext context){elliotList.Clear();reusableElliotList.Clear();marketContext=context;contextChanges++;}
 public Elliot getElliot(int frame){foreach(var item in elliotList.items)if(item.marketContext.timeFrame==frame)return item;return null;}
 public void setAnalysisStartTimeFrame(int frame){}public void setTimeFrame(int frame){}
 public void setTrendAlignDecision(){}public void setHigherStochasticMainOrderDecision(){}
 public bool areOriginalRatesUnchanged(ElliotAll original,int[] frames){rateChecks++;return rateChecks!=failRateCheck;}
 public override void Dispose(){elliotList.Clear();reusableElliotList.Clear();base.Dispose();}
'''
        for name, signature in (
            ('analyzeWithDirectionCorrection', 'bool analyzeWithDirectionCorrection(ElliotAll fromOriginal,int fromCorrectionTimeFrame,bool fromIsBuy)'),
            ('recycleElliots', 'void recycleElliots()'),
            ('acquireElliot', 'Elliot acquireElliot(MarketContext fromMarketContext)'),
        ):
            source += wrap(root, name, signature)
        source += r'''
}
public class ExpertAdvisorMTF_3in3 {public static void resetStrategySpecificAnalysisOutcome(){}}
public class Owner : Api {
 public MarketContext marketContext=new MarketContext("USDJPY",PERIOD_M1);public Logger logger=new Logger();
 public ElliotAll correctedElliotAll;public int correctedTimeFrame,requestedFrame=PERIOD_D1;
 public bool isDirectionCorrectionEnabled=true,correctionPreparationPending;
 public bool resolveDirectionCorrectionTimeFrame(ElliotAll original,ref int frame){frame=requestedFrame;return true;}
'''
        for name, signature in (
            ('resetStrategySpecificAnalysisOutcome', 'void resetStrategySpecificAnalysisOutcome()'),
            ('selectJudgmentElliotAll', 'ElliotAll selectJudgmentElliotAll(ElliotAll fromOriginal)'),
            ('releaseCorrectedElliotAll', 'void releaseCorrectedElliotAll()'),
        ):
            source += wrap(owner, name, signature)
        source += r'''
}
public class Fixture : Api {
 static ElliotAll Original(int frame,string symbol="USDJPY"){
  var result=new ElliotAll(new MarketContext(symbol,frame));
  foreach(int item in new[]{PERIOD_MN1,PERIOD_W1,PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1}){
   if(item<frame)continue;
   var value=new Elliot(new MarketContext(symbol,item)){input=serial*100+item,isBuy=true,generation=serial};result.elliotList.Add(value);
  }
  result.elliotCurrent=result.getElliot(frame);result.isAnalysisSucceeded=true;result.currencyStrengthExecutionInfo=serial;return result;
 }
 public static string Run(){
  foreach(int frame in new[]{PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1}){
   var original=Original(frame);var corrected=new ElliotAll(original.marketContext);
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
   failFrame=0;serial++;Check(corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,true),"retry succeeds");
   failRateCheck=2;Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false) && !corrected.isAnalysisSucceeded && corrected.elliotList.Total()==0,"post-analysis price change rejected");
   failRateCheck=1;Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,false) && corrected.elliotList.Total()==0,"pre-analysis price change rejected");failRateCheck=0;
   Check(corrected.analyzeWithDirectionCorrection(original,PERIOD_D1,true),"recover after price change");
   Check(!corrected.analyzeWithDirectionCorrection(original,PERIOD_MN1,true) && corrected.elliotCurrent==null,"unsupported correction clears prior result");
   var other=Original(frame,"GBPJPY");Check(corrected.analyzeWithDirectionCorrection(other,PERIOD_D1,true) && corrected.contextChanges==1,"market switch rebuilds pool");
   corrected.Dispose();original.Dispose();other.Dispose();
  }
  var owner=new Owner();var first=Original(PERIOD_M1);owner.resetStrategySpecificAnalysisOutcome();
  var saved=owner.selectJudgmentElliotAll(first);Check(saved!=null,"owner first correction");
  int created=ElliotAll.created;owner.resetStrategySpecificAnalysisOutcome();
  Check(!saved.isAnalysisSucceeded && saved.elliotList.Total()==0 && owner.correctedTimeFrame==PERIOD_CURRENT,"owner reset clears result");
  owner.requestedFrame=PERIOD_CURRENT;Check(owner.selectJudgmentElliotAll(first)==first && !saved.disposed,"no correction keeps empty pool");
  owner.resetStrategySpecificAnalysisOutcome();owner.requestedFrame=PERIOD_H4;
  Check(owner.selectJudgmentElliotAll(first)==saved && ElliotAll.created==created,"owner reuses same root");
  owner.resetStrategySpecificAnalysisOutcome();failFrame=PERIOD_H1;
  Check(owner.selectJudgmentElliotAll(first)==null && saved.disposed && owner.correctedElliotAll==null && owner.correctionPreparationPending,"owner failure releases pool and preserves pending state");
  failFrame=0;owner.resetStrategySpecificAnalysisOutcome();Check(!owner.correctionPreparationPending && owner.selectJudgmentElliotAll(first)!=null,"owner recovers");
  var last=owner.correctedElliotAll;owner.releaseCorrectedElliotAll();owner.releaseCorrectedElliotAll();Check(last.disposed,"owner releases once");first.Dispose();
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
