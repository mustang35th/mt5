"""Exercise production Monitor ranking and round gating with controlled quotes."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

MONITOR = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor'


def with_chart_status(source):
    """Use the production enum and its labels in the simulated terminal."""
    raw = (MONITOR / 'Chart/ZigZagElliotMonitorChartStatus.mqh').read_text(encoding='utf-8-sig')
    enum = raw[raw.index('enum ENUM_ZIGZAG_MONITOR_CHART_STATUS'):].split('};', 1)[0] + '}'
    status = raw[raw.index('class ZigZagElliotMonitorChartStatus'):raw.rindex('};') + 1]
    status = status.replace('public:', '').replace('private:', '').replace('::', '.').replace('const ', '')
    status = re.sub(r'^    (?=(?:static )?(?:void|bool|string) \w+\()', '    public ', status, flags=re.M)
    pos = source.index('public class ')
    body = re.sub(r'\b(ZIGZAG_MONITOR_CHART_\w+)', r'ENUM_ZIGZAG_MONITOR_CHART_STATUS.\1',
                  'public ' + status + '\n' + source[pos:])
    return source[:pos] + 'public ' + enum + '\n' + body


def selection_fixture(name='ZigZagElliotMonitorSelection'):
    source = (MONITOR / 'Selection' / (name + '.mqh')).read_text(encoding='utf-8-sig')
    result = 'public class ' + name + ':Api {\n'
    if name == 'ZigZagElliotMonitorPriority':
        result += 'public class MonitorFrame {public static int mode=1;public static int rangeMode(){return mode;}}\n'
    for kind, field in re.findall(r'^    (datetime|bool|string|int|double) (\w+);', source, re.M):
        result += 'public ' + syntax(kind) + ' ' + field + ';\n'
    if name + '()' in source:
        result += 'public ' + name + '(){' + syntax(method(source, name)) + '}\n'
    for code, value in re.findall(r'(ZIGZAG_MONITOR_PRIORITY_\w+) = (\d+)', source):
        result += f'public const int {code}={value};\n'
    for match in re.finditer(r'^    (?:static )?(void|int|bool|string|double) (\w+)\((.*?)\)(?: const)? \{', source, re.M | re.S):
        signature = syntax(match[0].strip()).replace(') const', ')')
        body = syntax(method(source.replace("double getSpreadRatio(", "int getSpreadRatio("), match[2]))
        body = body.replace('H1RangeWarning range;', 'H1RangeWarning range = new H1RangeWarning();')
        body = body.replace('ZigZagElliotMonitorSymbolState *', 'ZigZagElliotMonitorSymbolState ')
        body = body.replace('prepareAutoDisplay(*state,', 'prepareAutoDisplay(state,')
        result += 'public ' + signature + body + '}\n'
    return result + '}\n'


PRIORITY_API = r'''
public class H1RangeWarning {
 public int parentWaveIndex=3,sampleCount=50;
 public bool hasPips=true;public double pips=50,p50=80;
 public int mode=1;
 public double threshold {get{if(mode==1){return p50;}return p50+20;}}
 public string modeText(){if(mode==1){return "P50";}return "P75";}
}
'''


class MonitorSelectionTests(unittest.TestCase):
    def test_ranking_round_expiry_and_single_selection(self):
        source = r'''
using System;
using System.Collections.Generic;
public class Api {
 public const int ZIGZAG_MONITOR_ENTRY=2;
 public const double EMPTY_VALUE=2147483647;
 public static long currentBar=60;
 public static double MathAbs(double value){return Math.Abs(value);}
 public static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}
 public static int StringCompare(string first,string second){return String.CompareOrdinal(first,second);}
 public static string StringFormat(string format,params object[] values){return format+" "+String.Join(" ",values);}
}
''' + PRIORITY_API + selection_fixture('ZigZagElliotMonitorPriority') + r'''
public class ZigZagElliotMonitorResult {
 public bool completed=true;public long barTime=60;public int status=2;
 public ZigZagElliotMonitorPriority priority=new ZigZagElliotMonitorPriority();
}
public class EvaluationState {public long barTime=60;public bool isProcessed(long time){return barTime==time;}}
public class ZigZagElliotMonitorSymbolState {
 public string canonicalSymbolName;public ZigZagElliotMonitorChartStatus chartStatus=new ZigZagElliotMonitorChartStatus();public bool displayDirty,quote=true;
 public double spread=1;public EvaluationState evaluationState=new EvaluationState();
 public ZigZagElliotMonitorResult result=new ZigZagElliotMonitorResult();
}
public class CArrayObj:List<ZigZagElliotMonitorSymbolState> {
 public int Total(){return Count;}public ZigZagElliotMonitorSymbolState At(int index){return this[index];}
}
public class ZigZagElliotMonitorProgress:Api {public static long getCurrentBarTime(){return currentBar;}}
public class ZigZagElliotMonitorEvaluator:Api {
 public int calls;public bool rollOver;
 public bool prepareAutoDisplay(ZigZagElliotMonitorSymbolState state,long time){
  calls++;if(rollOver)currentBar+=60;state.result.priority.spreadPips=state.spread;
  return state.quote && state.spread<=3;
 }
}
''' + selection_fixture() + r'''
public class Fixture:Api {
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 static ZigZagElliotMonitorSymbolState Make(string name,double range=50,double median=80,double spread=1){
  var state=new ZigZagElliotMonitorSymbolState{canonicalSymbolName=name,spread=spread};
  state.result.priority.capture(new H1RangeWarning{pips=range,p50=median});return state;
 }
 public static string Run(){
  var a=Make("USDJPY",50,80,2);var b=Make("EURUSD",90,80,0.1);
  var c=Make("GBPJPY",50,80,1);var states=new CArrayObj{a,b,c};
  var selection=new ZigZagElliotMonitorSelection();var evaluator=new ZigZagElliotMonitorEvaluator();
  selection.begin(60,states);c.result.completed=false;
  Check(selection.select(states,evaluator,true)==-1 && !selection.finished && evaluator.calls==0,"all symbols must finish");
  c.result.completed=true;c.result.barTime=0;
  Check(selection.select(states,evaluator,true)==-1,"stale result excluded");
  c.result.barTime=60;c.evaluationState.barTime=0;
  Check(selection.select(states,evaluator,true)==-1,"processed bar must match");
  c.evaluationState.barTime=60;
  Check(selection.select(states,evaluator,true)==2,"P50 category first then spread ratio");
  Check(selection.select(states,evaluator,true)==-1 && evaluator.calls==3,"select only once per M1");
  foreach(ENUM_ZIGZAG_MONITOR_CHART_STATUS code in Enum.GetValues(typeof(ENUM_ZIGZAG_MONITOR_CHART_STATUS))){
   selection.displayedSymbol="";
   selection.recordDisplay("USDJPY",code);
   string label=ZigZagElliotMonitorChartStatus.label(code);
   bool opened=code==ZIGZAG_MONITOR_CHART_EXISTING||code==ZIGZAG_MONITOR_CHART_OPENED
      ||code==ZIGZAG_MONITOR_CHART_TEMPLATE_ACCEPTED||code==ZIGZAG_MONITOR_CHART_TEMPLATE_FAILED;
   Check(selection.displayedSymbol==(opened?"USDJPY":""),"display retention "+label);
  }
  selection.displayedSymbol="";
  selection.recordDisplay("USDJPY",ZIGZAG_MONITOR_CHART_LIMIT);Check(selection.displayedSymbol=="","failed open not retained");
  selection.recordDisplay("USDJPY",ZIGZAG_MONITOR_CHART_EXISTING);c.spread=2;selection.reset();selection.begin(60,states);
  Check(selection.select(states,evaluator,true)==0,"same cost retains displayed pair");
  selection.displayedSymbol="";selection.reset();selection.begin(60,states);
  Check(selection.select(states,evaluator,true)==2,"canonical name resolves ties independently of scan order");
  a.result.priority.capture(new H1RangeWarning{p50=0});c.quote=false;selection.reset();selection.begin(60,states);
  Check(selection.select(states,evaluator,true)==1,"known over P50 precedes unknown; bad quote excluded");
  b.result.priority.capture(new H1RangeWarning{hasPips=false});selection.reset();selection.begin(60,states);
  Check(selection.select(states,evaluator,true)==1,"unknown candidates use name tie break, not raw pips");
  selection.reset();selection.begin(60,states);Check(selection.select(states,evaluator,false)==-1 && selection.finished
   && selection.message.Contains("自動表示OFF"),"OFF still reports priority without opening");
  selection.reset();selection.begin(60,states);foreach(var state in states)state.result.status=1;
  Check(selection.select(states,evaluator,true)==-1 && selection.message.Contains("候補なし"),"no ENTRY no switch");
  selection.reset();selection.begin(60,states);a.result.completed=false;currentBar=120;
  Check(selection.select(states,evaluator,true)==-1,"minute boundary cannot select old results");
  a.chartStatus.set(ZIGZAG_MONITOR_CHART_WAIT);
  b.chartStatus.set(ZIGZAG_MONITOR_CHART_TEMPLATE_FAILED,"手動 ");
  selection.begin(120,states);
  Check(b.chartStatus.getText()=="手動 テンプレ失敗","manual display retained");
  Check(selection.message.Contains("未完了") && a.chartStatus.getText()=="前回足見送り","incomplete round visibly expires");
  Check(selection.select(states,evaluator,true)==-1,"old results not reused in new round");
  currentBar=60;selection.reset();selection.begin(60,states);a.result.completed=true;
  foreach(var state in states){state.result.status=2;state.quote=false;}
  Check(selection.select(states,evaluator,true)==-1 && selection.finished,"all quotes invalid no open");
  selection.reset();selection.begin(60,states);a.quote=true;evaluator.rollOver=true;
  Check(selection.select(states,evaluator,true)==-1,"minute changed during preflight no open");
  var priority=new ZigZagElliotMonitorPriority();
  Check(ZigZagElliotMonitorPriority.getSelectionGuide().Contains("P50未満 → P50以上 → 統計比較不能"),"M1 guide");
  priority.capture(new H1RangeWarning{pips=79});
  Check(priority.getReason().Contains("P50未満"),"reason below P50");
  priority.capture(new H1RangeWarning{pips=80});
  Check(priority.getReason().Contains("P50以上"),"reason at P50");
  priority.capture(new H1RangeWarning{hasPips=false});
  Check(priority.getReason()=="H1統計比較不能（後順位）","unknown reason");
  ZigZagElliotMonitorPriority.MonitorFrame.mode=2;
  string guide=ZigZagElliotMonitorPriority.getSelectionGuide();
  Check(guide.Contains("P75未満 → P75以上 → 統計比較不能") && guide.Contains("spread/P50"),"configured guide");
  priority.capture(new H1RangeWarning{pips=90,mode=2});priority.spreadPips=2;
  Check(priority.getCategory()==0 && priority.getReason().Contains("P75未満")
      && priority.getSpreadRatio()==0.025,"P75 selection still compares spread/P50");
  ZigZagElliotMonitorPriority.MonitorFrame.mode=1;
  foreach(double bad in new[]{0.0,-1.0,double.NaN,double.PositiveInfinity,EMPTY_VALUE}){
   priority.capture(new H1RangeWarning{p50=bad});Check(priority.getCategory()==2,"invalid median is unknown");
  }
  priority.capture(new H1RangeWarning{pips=80});Check(priority.getCategory()==1,"P50 equality is extended category");
  priority.capture(new H1RangeWarning{parentWaveIndex=2});Check(priority.getCategory()==2,"corrective wave has no impulse statistics");
  selection.reset();currentBar=60;states.Add(null);selection.begin(60,states);
  Check(selection.select(states,evaluator,true)==-1,"missing target never counts as complete");
  return "PASS selection";
 }
}
'''
        self.assertIn('PASS selection', run_csharp(with_chart_status(source), '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
