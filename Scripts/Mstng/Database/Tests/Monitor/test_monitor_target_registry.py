"""Exercise production target switching with allocation and ownership substitutes."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp
from Monitor.test_monitor_scan_cycle import scan_cycle_fixture


MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def adapt(source):
    # Model deletion explicitly: assigning null would hide double frees and leaks.
    source = re.sub(r'\bdelete\s+([\w.]+);', r'\1.Dispose();', source)
    source = syntax(source)
    source = re.sub(r'\b(CArrayObj|SymbolNameInfo|ZigZagElliotMonitorSymbolState)\s*\*', r'\1 ', source)
    source = source.replace('ENUM_ZIGZAG_MONITOR_TARGET', 'int')
    source = source.replace('SymbolNameInfoAll symbols;', 'SymbolNameInfoAll symbols=new SymbolNameInfoAll();')
    source = source.replace('string[] targetNames;', 'string[] targetNames=new string[0];')
    return source.replace('ArrayResize(targetNames,', 'ArrayResize(ref targetNames,')


def methods(source, declarations):
    # The shared method extractor accepts scalar return types, so normalize the getter signature.
    source = source.replace('CArrayObj *getSelectedStates(', 'long getSelectedStates(')
    return '\n'.join('public '+signature+'{'+adapt(method(source, name))+'}'
                     for signature, name in declarations)


class MonitorTargetRegistryTests(unittest.TestCase):
    def test_switch_rollback_progress_and_resource_ownership(self):
        registry = (MONITOR / 'Scan/ZigZagElliotMonitorTargetRegistry.mqh').read_text(encoding='utf-8-sig')
        controller = (MONITOR / 'ZigZagElliotMonitorController.mqh').read_text(encoding='utf-8-sig')
        selector = (MONITOR / 'Scan/ZigZagElliotMonitorTarget.mqh').read_text(encoding='utf-8-sig')
        definitions = (ROOT / 'Include/Mstng/Constant/SymbolNameInfoAll.mqh').read_text(encoding='utf-8-sig')
        # Use the repository's 28-symbol and GMO definitions, not a separate test list.
        pairs = re.sub(r'ConstantCurrency::(\w+)', r'"\1"', method(definitions, 'setCurrencyPairs'))
        self.assertEqual(28, pairs.count('this.add('))
        symbol_methods = methods(definitions, [('void setAll()', 'setAll'), ('void setGmo()', 'setGmo')])
        symbol_methods += 'void clearSymbolNameInfoList(){items.Clear();}'
        symbol_methods += 'void add(string name,int code,bool flag){items.Add(new SymbolNameInfo(name,flag));}'
        symbol_methods += 'void setCurrencyPairs(bool fromIncludeNonGmo){' + pairs + '}'
        source = r'''
using System;using System.Collections.Generic;using System.Linq;
public class Api {
 public static ulong GetTickCount64(){return 0;}
 public const int ZIGZAG_MONITOR_TARGET_ALL=0,ZIGZAG_MONITOR_TARGET_GMO=1,ZIGZAG_MONITOR_TARGET_NON_GMO=2;
 public static int ArrayResize(ref string[] values,int count){Array.Resize(ref values,count);return count;}
 public static int StringCompare(string left,string right){return String.CompareOrdinal(left,right);}
 public static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
}
'''+scan_cycle_fixture()+r'''
public class SymbolNameInfo {
 public string symbolName;public bool isTarget;
 public SymbolNameInfo(string name,bool target){symbolName=name;isTarget=target;}
}
public class SymbolNameInfoAll {
 List<SymbolNameInfo> items=new List<SymbolNameInfo>();
 public int size(){return items.Count;}
 public SymbolNameInfo getSymbolNameInfo(int index){return items[index];}
 public SymbolNameInfo getSymbolNameInfo(string name){return items.Find(info=>info.symbolName==name);}
'''+symbol_methods+r'''}
public class ZigZagElliotMonitorTarget:Api {
 SymbolNameInfoAll symbols=new SymbolNameInfoAll();
'''+methods(selector, [
            ('ZigZagElliotMonitorTarget()', 'ZigZagElliotMonitorTarget'),
            ('static bool isValid(int fromMode)', 'isValid'),
            ('bool isSelected(string fromCanonicalSymbolName,int fromMode)', 'isSelected'),
        ])+r'''}
public class Result {public long evaluatedAtSrv;public double durationMs;}
public class ZigZagElliotMonitorSymbolState:Api {
 public static List<ZigZagElliotMonitorSymbolState> created=new List<ZigZagElliotMonitorSymbolState>();
 public string canonicalSymbolName,symbolName;public int resets,releases,disposed,signalCount=7;public long lastEntryTime=42;
 public Result result=new Result();
 public ZigZagElliotMonitorSymbolState(string canonical,string actual){canonicalSymbolName=canonical;symbolName=actual;created.Add(this);}
 public void resetForMonitoring(){resets++;result=new Result();}
 public void releaseAnalysisResources(){releases++;}
 public void Dispose(){disposed++;Check(disposed==1,"state deleted twice");releaseAnalysisResources();}
}
public class CArrayObj:Api {
 public static int failAfter=-1,liveLists;
 public List<ZigZagElliotMonitorSymbolState> items=new List<ZigZagElliotMonitorSymbolState>();
 bool owning=true;public bool disposed;
 public CArrayObj(){liveLists++;}
 public void FreeMode(bool value){owning=value;}
 public int Total(){Check(!disposed,"read deleted list");return items.Count;}
 public ZigZagElliotMonitorSymbolState At(int index){Check(!disposed,"read deleted list");return items[index];}
 public bool Add(ZigZagElliotMonitorSymbolState value){if(failAfter==0)return false;if(failAfter>0)failAfter--;items.Add(value);return true;}
 public void Clear(){if(owning)foreach(var state in items)state.Dispose();items.Clear();}
 public void Dispose(){Check(!disposed,"list deleted twice");Clear();disposed=true;liveLists--;}
}
public class Registry:Api {
 CArrayObj states=new CArrayObj();CArrayObj selectedStates;int targetMode;
 ZigZagElliotMonitorTarget targetSelector=new ZigZagElliotMonitorTarget();
'''+methods(registry, [
            ('Registry()', 'ZigZagElliotMonitorTargetRegistry'),
            ('bool buildTargets()', 'buildTargets'),
            ('bool applyTargetMode(int fromTargetMode)', 'applyTargetMode'),
            ('CArrayObj getSelectedStates()', 'getSelectedStates'),
            ('void resetSelectedForMonitoring()', 'resetSelectedForMonitoring'),
            ('void destroy()', 'destroy'),
        ])+r'''
 public void Dispose(){destroy();states.Dispose();}
}
public class Config {public int targetMode;}
public class Progress {
 public string lastSymbol="";public double lastDurationMs;public int resets;
 public void reset(){resets++;lastSymbol="";lastDurationMs=0;}
}
public class Controller:Api {
 public Registry targetRegistry=new Registry();public CArrayObj selectedStates;
 public ZigZagElliotMonitorScanCycle scanCycle=new ZigZagElliotMonitorScanCycle();
 public int nextIndex {get{return scanCycle.nextIndex;}set{scanCycle.nextIndex=value;}}
 public Config config=new Config();public Progress progress=new Progress();public long lastEvaluationTime;
 public Progress selection=new Progress();
'''+methods(controller, [
            ('bool buildTargets()', 'buildTargets'),
            ('bool applyTargetMode(int fromTargetMode)', 'applyTargetMode'),
            ('void resetBaselines()', 'resetBaselines'),
        ])+r'''
 public string Run(){
  Check(buildTargets(),"initial build");var all=selectedStates.items.ToArray();var old=selectedStates;
  Check(all.Length==28 && all.Select(s=>s.canonicalSymbolName).SequenceEqual(all.Select(s=>s.canonicalSymbolName).OrderBy(s=>s,StringComparer.Ordinal)),"28 sorted canonical symbols");
  Check(all.All(s=>s.symbolName=="" && s.resets==1),"no eager symbol resolution; initial reset once");
  var selector=new ZigZagElliotMonitorTarget();
  var gmo=all.Where(s=>selector.isSelected(s.canonicalSymbolName,1)).ToArray();
  var non=all.Where(s=>selector.isSelected(s.canonicalSymbolName,2)).ToArray();
  Check(gmo.Length==18 && non.Length==10,"GMO partition");
  gmo[0].result.evaluatedAtSrv=100;gmo[0].result.durationMs=12;
  gmo[1].result.evaluatedAtSrv=100;gmo[1].result.durationMs=99;
  nextIndex=9;int resets=progress.resets;int selectionResets=selection.resets;
  Check(applyTargetMode(0) && selectedStates==old && nextIndex==9 && progress.resets==resets,"same target is no-op");
  Check(!applyTargetMode(9) && selectedStates==old && nextIndex==9,"invalid target is no-op");
  CArrayObj.failAfter=2;
  Check(!applyTargetMode(1) && selectedStates==old && !old.disposed && config.targetMode==0 && nextIndex==9 && progress.resets==resets,"failed candidate preserves controller state");
  Check(selection.resets==selectionResets,"failed switch preserves selection round");
  Check(all.All(s=>s.resets==1 && s.releases==0 && s.disposed==0) && CArrayObj.liveLists==2,"failed candidate neither mutates nor deletes states; no list leak");
  CArrayObj.failAfter=-1;
  Check(applyTargetMode(1) && old.disposed && selectedStates.Total()==18 && nextIndex==0,"successful replacement");
  Check(selection.resets==selectionResets+1,"target change resets selection round");
  Check(non.All(s=>s.releases==1) && gmo.All(s=>s.resets==1 && s.releases==0),"only removed symbols release resources");
  Check(lastEvaluationTime==100 && progress.lastSymbol==gmo[0].canonicalSymbolName && progress.lastDurationMs==12,"latest progress and canonical tie order");
  Check(applyTargetMode(2) && selectedStates.Total()==10 && lastEvaluationTime==0 && progress.lastSymbol=="","new selection has fresh progress");
  Check(non.All(s=>s.resets==2) && gmo.All(s=>s.releases==1),"only entering symbols reset");
  nextIndex=4;selectionResets=selection.resets;resetBaselines();
  Check(selection.resets==selectionResets+1,"monitor resume resets selection round");
  Check(nextIndex==0 && non.All(s=>s.resets==3) && gmo.All(s=>s.resets==1),"baseline reset only selected symbols");
  Check(all.All(s=>s.signalCount==7 && s.lastEntryTime==42 && s.disposed==0),"switches retain identity and signal history");
  selectedStates=null;targetRegistry.destroy();targetRegistry.destroy();
  Check(all.All(s=>s.disposed==1) && CArrayObj.liveLists==1,"destroy idempotently deletes each state once");
  Check(!targetRegistry.applyTargetMode(0) && CArrayObj.liveLists==1,"empty candidate cleaned up");
  CArrayObj.failAfter=2;
  Check(!targetRegistry.buildTargets(),"partial build fails");
  targetRegistry.destroy();CArrayObj.failAfter=-1;
  Check(ZigZagElliotMonitorSymbolState.created.All(s=>s.disposed==1),"partial build owns added states and frees rejected state");
  Check(targetRegistry.buildTargets() && targetRegistry.applyTargetMode(1),"reinitialize directly in GMO mode");
  Check(targetRegistry.getSelectedStates().Total()==18,"reinitialized selection");
  targetRegistry.Dispose();
  Check(CArrayObj.liveLists==0 && ZigZagElliotMonitorSymbolState.created.All(s=>s.disposed==1),"final cleanup has no leaks or double deletion");
  return "PASS target lifecycle";
 }
}
'''
        self.assertIn('PASS target lifecycle', run_csharp(source, '(New-Object Controller).Run()'))


if __name__ == '__main__':
    unittest.main()
