"""Run production timeframe acquisition/reset with owned-resource substitutes."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def wrap(path, name, signature):
    source = path.read_text(encoding='utf-8-sig')
    source = re.sub(r'\bElliot\s*\*\s*(?=' + re.escape(name) + r'\s*\()', 'int ', source)
    body = method(source, name)
    body = body.replace('NULL', 'null').replace('::', '.').replace('__FUNCTION__', '"test"')
    body = re.sub(r'\bElliot\s*\*', 'Elliot ', body)
    body = re.sub(r'delete ([\w.]+);', r'\1.Dispose();', body)
    return 'public ' + signature + '{' + body + '}\n'


class TimeframeReuseTests(unittest.TestCase):
    def test_reuse_reset_scope_failure_and_ownership(self):
        elliot = ROOT / 'Include/Mstng/Elliot/Elliot.mqh'
        root = ROOT / 'Include/Mstng/Elliot/ElliotAll.mqh'
        source = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int PERIOD_MN1=8;public static int serial,failFrame;
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string StringFormat(string format,params object[] values){return format;}
}
public struct MarketContext {
 public string symbolName;public int timeFrame;
 public MarketContext(string name,int frame){symbolName=name;timeFrame=frame;}
 public void setTimeFrame(int frame){timeFrame=frame;}
}
public class Logger {public bool isDebugOutputEnabled(){return false;}public void debug(string name,string text){}public void error(string name,string text){}}
public class LogUtil {public static void printMethodStart(Logger log,string name){}public static void printMethodEnd(Logger log,string name,bool result){}}
public class TimeUtil {public static string convertTimeFrameToString(int frame){return frame.ToString();}}
public class Resource : Api {public bool disposed;public virtual void Dispose(){Check(!disposed,"double disposal");disposed=true;}}
public class Result {public int value;public void clear(){value=0;}}
public class Ema {public Resource pool;public void setEma200HandlePool(Resource value){pool=value;}}
public class Oscillator {public int value;public Ema ema200=new Ema();public void setMarketContext(MarketContext context){value=0;}}
public class Children {public List<Resource> items=new List<Resource>(16);public void Clear(){foreach(var value in items)value.Dispose();items.Clear();}}
public class Elliot : Resource {
 public static int created;public MarketContext marketContext;public Logger logger=new Logger();
 public Result observationPrices=new Result();
 public Children waveList=new Children(),zigZagPointList=new Children();public Oscillator oscillator=new Oscillator();
 public long currentOhlcBarTime,previousOhlcBarTime;public Result currentOhlcInfo=new Result(),previousOhlcInfo=new Result(),fiboExpansionPriceInfo=new Result();
 public bool isBuy;public string buySellLabel="";public int generation;public bool horizontalPointsPending,reusePastSegments;
 public Elliot(MarketContext context){created++;setMarketContext(context);}
 void initializeMarketContext(MarketContext context){marketContext=context;oscillator.setMarketContext(context);}
 public bool analyze(Elliot higher,Resource pool){
  Check(!disposed && waveList.items.Count==0 && zigZagPointList.items.Count==0,"old waves cleared");
  Check(currentOhlcBarTime==0 && previousOhlcBarTime==0 && currentOhlcInfo.value==0 && previousOhlcInfo.value==0 && fiboExpansionPriceInfo.value==0 && oscillator.value==0 && !isBuy && buySellLabel=="","old scalar results cleared");
  Check(oscillator.ema200.pool==null,"old borrowed pool detached");
  if(higher!=null)Check(higher.generation==serial && higher.marketContext.symbolName==marketContext.symbolName,"uses current higher analysis");
  generation=serial;waveList.items.Add(new Resource());zigZagPointList.items.Add(new Resource());
  currentOhlcBarTime=previousOhlcBarTime=123;currentOhlcInfo.value=previousOhlcInfo.value=fiboExpansionPriceInfo.value=oscillator.value=9;
  oscillator.ema200.pool=pool;isBuy=true;buySellLabel="BUY";
  return marketContext.timeFrame!=failFrame;
 }
 public void setParentElliot(Elliot self){Check(self==this,"self parent binding");}
 public override void Dispose(){waveList.Clear();zigZagPointList.Clear();base.Dispose();}
}
'''
        methods = wrap(elliot, 'setMarketContext', 'void setMarketContext(MarketContext fromMarketContext)')
        methods += wrap(elliot, 'deferHorizontalPointList', 'void deferHorizontalPointList()')
        methods += wrap(elliot, 'enablePastSegmentReuse', 'void enablePastSegmentReuse()')
        methods += wrap(elliot, 'resetForAnalysis', 'void resetForAnalysis()')
        source = source.replace(' public bool analyze(Elliot higher,Resource pool){', methods + ' public bool analyze(Elliot higher,Resource pool){')
        source = source.replace('public bool analyze(Elliot higher,Resource pool){',
                                'public bool analyze(Elliot higher,Resource pool,bool fromKeepPrices){')
        source += r'''
public class OwnedList {
 public List<Elliot> items=new List<Elliot>(8);public bool failAdd;
 public int Total(){return items.Count;}public Elliot At(int index){return items[index];}
 public Elliot Detach(int index){var value=items[index];items.RemoveAt(index);return value;}
 public bool Add(Elliot value){if(failAdd)return false;items.Add(value);return true;}
 public void Clear(){foreach(var value in items)value.Dispose();items.Clear();}
}
public class Root : Resource {
 public bool deferHorizontalPoints,reusePastSegments;
 public MarketContext marketContext=new MarketContext("USDJPY",1);public Logger logger=new Logger();
 public OwnedList elliotList=new OwnedList(),reusableElliotList=new OwnedList();public Resource oscillatorHandlePool=new Resource();
 public Elliot getElliot(int frame,int offset){foreach(var value in elliotList.items)if(value.marketContext.timeFrame==frame+1)return value;return null;}
 public override void Dispose(){elliotList.Clear();reusableElliotList.Clear();oscillatorHandlePool.Dispose();base.Dispose();}
'''
        source += wrap(root, 'recycleElliots', 'void recycleElliots()')
        source += wrap(root, 'acquireElliot', 'Elliot acquireElliot(MarketContext fromMarketContext)')
        source += wrap(root, 'setElliot', 'Elliot setElliot(int fromTimeFrame,bool fromKeepPrices=false)')
        source += r'''
}
public class Fixture : Api {
 static void Analyze(Root root,int lowest=1){
  for(int frame=8;frame>=lowest;frame--){var value=root.setElliot(frame);if(value==null)break;root.elliotList.Add(value);}
 }
 public static string Run(){
  var root=new Root();serial=1;Analyze(root);Check(Elliot.created==8,"initial eight allocations");
  var original=root.elliotList.items.ToArray();var wave=original[0].waveList.items[0];var capacity=original[0].waveList.items;
  root.recycleElliots();Check(root.elliotList.Total()==0 && root.reusableElliotList.Total()==8,"active list emptied and ownership transferred");
  Check(wave.disposed && !original[0].disposed && original[0].oscillator.ema200.pool==null && !root.oscillatorHandlePool.disposed,"child disposed; outer shell and shared pool retained");
  root.deferHorizontalPoints=true;serial++;Analyze(root);Check(Elliot.created==8 && Object.ReferenceEquals(capacity,root.elliotList.At(0).waveList.items),"all frames and list storage reused");
  for(int i=0;i<8;i++)Check(Object.ReferenceEquals(original[i],root.elliotList.At(i)),"correct frame identity");
  foreach(var frame in original)Check(frame.horizontalPointsPending && !frame.reusePastSegments,"deferred display alone does not enable reuse");
  root.recycleElliots();root.deferHorizontalPoints=false;
  foreach(var frame in original)Check(!frame.horizontalPointsPending,"reuse clears pending state");
  root.reusePastSegments=true;serial++;Analyze(root);
  foreach(var frame in original)Check(frame.reusePastSegments && !frame.horizontalPointsPending,"reuse without deferred display");
  root.recycleElliots();root.reusePastSegments=false;
  foreach(var frame in original)Check(!frame.reusePastSegments,"analysis reset clears reuse permission");
  serial++;Analyze(root,5);Check(root.elliotList.Total()==4 && root.reusableElliotList.Total()==4,"target range shrinks without publishing stale lower frames");
  root.recycleElliots();serial++;Analyze(root);Check(Elliot.created==8 && root.elliotList.Total()==8,"target range expands from pool");
  root.recycleElliots();failFrame=4;serial++;Analyze(root);Check(root.elliotList.Total()==4 && original[4].disposed,"failed frame disposed and lower frames not analyzed");
  root.recycleElliots();failFrame=0;serial++;Analyze(root);Check(Elliot.created==9 && root.elliotList.Total()==8,"failed frame replaced and remaining frames reused");
  root.recycleElliots();var unrelated=root.acquireElliot(new MarketContext("GBPJPY",1));Check(unrelated.marketContext.symbolName=="GBPJPY" && root.reusableElliotList.Total()==8,"different symbol never borrows old frame");unrelated.Dispose();
  root.Dispose();foreach(var item in original)Check(item.disposed,"shutdown releases all active/dormant frames once");
  var rejected=new Root();serial++;Analyze(rejected);var rejectedItems=rejected.elliotList.items.ToArray();rejected.reusableElliotList.failAdd=true;
  rejected.recycleElliots();Check(rejected.reusableElliotList.Total()==0,"pool add failure does not retain invalid ownership");foreach(var item in rejectedItems)Check(item.disposed,"pool add failure frees object");rejected.Dispose();
  var bounded=new Root();for(int i=0;i<10;i++)bounded.elliotList.Add(new Elliot(new MarketContext("USDJPY",i+1)));
  bounded.recycleElliots();Check(bounded.reusableElliotList.Total()==8,"retained shells bounded");bounded.Dispose();
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
