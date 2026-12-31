"""Execute production row-selection logic with recorded draws and resize failures."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax

DRAW = ROOT / 'Include/Mstng/Draw/Monitor/DrawZigZagElliotMonitor.mqh'


def active_method():
    progress = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor/Scan/ZigZagElliotMonitorProgress.mqh'
    return 'public bool isActive(string fromCanonical,string fromSymbol){' + method(
        progress.read_text(encoding='utf-8-sig'), 'isActive') + '}'


class MonitorRowUpdateTests(unittest.TestCase):
    def test_preparation_colors_reason_and_previous_bar(self):
        style = DRAW.with_name("MonitorRowStyle.mqh").read_text(encoding="utf-8-sig")
        status = method(style, 'resolve').replace('fromDetailView', 'this.detailView')
        status = re.sub(r"C'(\d+,\d+,\d+)'", r'"\1"', status.replace('color ', 'string '))
        sort = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor/Selection/ZigZagElliotMonitorSort.mqh'
        priority = method(sort.read_text(encoding='utf-8-sig'), 'getJudgmentPriority')
        types = (sort.parent.parent / 'ZigZagElliotMonitorTypes.mqh').read_text(encoding='utf-8-sig')
        constants = ''.join(f'public const int {name}={value};\n' for name, value in
                            re.findall(r'(ZIGZAG_MONITOR_(?:REASON|GROUP)_\w+) = (\d+)', types))
        group_type = 'ZigZagElliotMonitorJudgmentGroup'
        group = method(types.replace(group_type, 'int'), 'getJudgmentGroup')
        priority = priority.replace(group_type, 'int')
        status = status.replace(group_type, 'int')
        source = r'''
using System;
public class Fixture {
''' + constants + active_method() + r'''
 int getJudgmentGroup(){
''' + group + r'''
 }
 int reasonCode;
 const int ZIGZAG_MONITOR_ENTRY=2,ZIGZAG_MONITOR_NOT_MATCHED=1,ZIGZAG_MONITOR_ERROR=3;
 const string clrGold="gold",clrHotPink="pink",clrAqua="aqua",clrOrange="orange",clrRed="red";
 const string ZZE_BACKGROUND_BUY_PREPARING="blue",ZZE_BACKGROUND_SELL_PREPARING="red";
 string canonicalSymbolName="USDJPY",symbolName="USDJPY",activeSymbol="",shortMessage,reason="M1 ZigZag追加中";
 int status=1,preparationDirection,evaluatedAtSrv=1,lastAttemptBarTime=60,targetBarTime=60;
 bool detailView,isBuy=false,completed=true;
 string rowColor,statusText,statusColor;
 bool active;
 Fixture result,details;
 int Priority(Fixture fromState){
''' + priority + r'''
 }
 string Draw(Fixture fromState,Fixture fromProgress,int fromRowIndex=0){
''' + status + r'''
  return statusText+"|"+statusColor+"|"+rowColor;
 }
 void Check(string expected){
  string actual=Draw(this,this);
  if(actual!=expected || Priority(this)!=1)throw new Exception(actual);
 }
 public string Run(){
  result=details=this;
  status=2;shortMessage="ENTRY";isBuy=true;
  if(Draw(this,this)!="ENTRY|aqua|17,38,43" || Priority(this)!=0)throw new Exception("entry");
  completed=false;if(Priority(this)!=4)throw new Exception("incomplete");
  completed=true;isBuy=false;status=3;shortMessage="";
  if(Draw(this,this)!="エラー|red|12,15,20" || Priority(this)!=5)throw new Exception("error");
  status=0;
  if(Draw(this,this)!="待機|gold|12,15,20" || Priority(this)!=4)throw new Exception("waiting");
  status=1;
  foreach(int code in new[]{ZIGZAG_MONITOR_REASON_H4_EMA,ZIGZAG_MONITOR_REASON_H1_RANGE}){
   reasonCode=code;
   if(Draw(this,this)!="不成立|158,170,185|12,15,20" || Priority(this)!=3)throw new Exception("other");
  }
  reasonCode=ZIGZAG_MONITOR_REASON_M1;shortMessage="別の文言";Check("別の文言|orange|12,15,20");
  reasonCode=ZIGZAG_MONITOR_REASON_CONFIRMED;shortMessage="M1未達";
  if(Draw(this,this)!="M1未達|201,211,222|12,15,20" || Priority(this)!=2)throw new Exception("confirmed");
  reasonCode=ZIGZAG_MONITOR_REASON_STRENGTH;shortMessage="確認済み";
  if(Draw(this,this)!="確認済み|158,170,185|12,15,20" || Priority(this)!=3)throw new Exception("strength");
  preparationDirection=1;shortMessage="買い準備";Check("買い準備|aqua|blue");
  preparationDirection=-1;shortMessage="売り準備";Check("売り準備|pink|red");
  detailView=true;Check("売り準備 / M1 ZigZag追加中|pink|red");
  detailView=false;targetBarTime=120;Check("前回 売り準備|119,132,148|12,15,20");
  activeSymbol=symbolName;Check("確認中|135,206,250|24,42,57");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_display_order_preserves_source_and_counts_retained_entries(self):
        order = DRAW.with_name('MonitorDisplayOrder.mqh').read_text(encoding='utf-8-sig')
        body = syntax(method(order, 'prepare')).replace("ZigZagElliotMonitorSymbolState *", "State ")
        body = body.replace("*current, *previous", "current, previous")
        body = body.replace("ArrayResize(this.indexes,", "ArrayResize(ref this.indexes,")
        source = r'''
using System;
public class State {
 public int rank,status;public bool baselineReady,completed;
 public State result {get{return this;}}
}
public class Fixture {
 const int ZIGZAG_MONITOR_ENTRY=2;
 int stateCount,entryCount,confirmedCount;int[] indexes;
 State[] rows={new State{rank=2,completed=true},null,new State{rank=1,status=2,baselineReady=true},new State{rank=1}};
 int Total(){return rows.Length;}
 State At(int i){return rows[i];}
 bool comesBefore(State current,State previous,long target){return target==60 && current.rank<previous.rank;}
 int ArrayResize(ref int[] values,int size){Array.Resize(ref values,size);return size;}
 void Prepare(Fixture fromStates,Fixture fromSortOrder,long fromTargetBarTime){
''' + body + r'''
 }
 public string Run(){
  Prepare(this,this,60);
  if(stateCount!=3 || confirmedCount!=2 || entryCount!=1 || rows[0].rank!=2 ||
      indexes[0]!=2 || indexes[1]!=3 || indexes[2]!=0)throw new Exception("display order");
  rows[0].rank=0;Prepare(this,this,60);
  if(indexes[0]!=0 || indexes[1]!=2 || indexes[2]!=3)throw new Exception("changed rank in same M1");
  rows=new State[0];Prepare(this,this,120);
  if(stateCount!=0 || confirmedCount!=0 || entryCount!=0)throw new Exception("stale counts");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_order_reuse_invalidation_and_failed_rebuild(self):
        order = DRAW.with_name('MonitorDisplayOrder.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
public class Order {
 const int monitorSortSymbol=0,ZIGZAG_MONITOR_ENTRY=2;
 bool ready,fail,completed,baselineReady;
 int status,column;
 Order result {get{return this;}}
 int getColumnIndex(){return column;}
 void beforeResultUpdate(Order fromSortOrder,Order fromState,Order fromResult){
''' + method(order, 'beforeResultUpdate') + r'''}
 long barTime;
 int stateCount,calls,total=28;
 int Total(){return total;}
 void prepare(Order states,Order sort,long time){calls++;stateCount=fail?0:total;}
 void invalidate(){''' + method(order, 'invalidate') + r'''}
 bool refresh(Order fromStates,Order fromSortOrder,long fromTargetBarTime,bool fromForceRows){
''' + method(order, 'refresh') + r'''
 }
 public string Run(){
  if(!refresh(this,this,60,false) || refresh(this,this,60,false) || calls!=1)throw new Exception("checking");
  var next=new Order();
  beforeResultUpdate(this,this,next);
  if(refresh(this,this,60,false))throw new Exception("still waiting");
  next.completed=true;beforeResultUpdate(this,this,next);
  if(!refresh(this,this,60,false))throw new Exception("first confirmation");
  baselineReady=true;beforeResultUpdate(this,this,next);
  if(refresh(this,this,60,false))throw new Exception("same non-entry counts");
  next.status=2;beforeResultUpdate(this,this,next);
  if(!refresh(this,this,60,false))throw new Exception("new entry");
  status=2;next.status=1;beforeResultUpdate(this,this,next);
  if(!refresh(this,this,60,false))throw new Exception("old entry removed");
  status=1;column=3;beforeResultUpdate(this,this,next);
  if(!refresh(this,this,60,false) || !refresh(this,this,120,false))throw new Exception("result and bar");
  if(!refresh(this,this,120,true))throw new Exception("sort or scope");
  total=18;fail=true;
  if(!refresh(this,this,120,false))throw new Exception("target change");
  fail=false;
  if(!refresh(this,this,120,false) || refresh(this,this,120,false))throw new Exception("retry");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '(New-Object Order).Run()'))

    def test_only_changed_rows_and_all_invalidation_paths(self):
        cache = DRAW.with_name('MonitorRowUpdateState.mqh').read_text(encoding='utf-8-sig')
        body = syntax(method(DRAW.read_text(encoding='utf-8-sig'), 'drawChangedRows'))
        body = body.replace('this.registry.', 'this.').replace('this.layout.', 'this.')
        body = body.replace('this.rowUpdates.', 'this.').replace('this.layout,', 'this,')
        body = body.replace('this.header.detailView', 'this.detailView')
        body = body.replace('ZigZagElliotMonitorSymbolState *', 'ZigZagElliotMonitorSymbolState ')
        helpers = ''
        for name, signature in {
            'reset': 'void reset()',
            'begin': 'void begin(View fromLayout, bool fromDetailView, long fromTargetBarTime, bool fromForceRows)',
            'needsDraw': 'bool needsDraw(int fromIndex, string fromSymbol, bool fromActive, bool fromDirty)',
            'remember': 'void remember(int fromIndex, string fromSymbol, bool fromActive)',
        }.items():
            helpers += 'public ' + signature + '{' + method(cache, name) + '}\n'
        helpers = helpers.replace('(int)fromDetailView', 'Convert.ToInt32(fromDetailView)')
        helpers = re.sub(r'ArrayResize\((this\.\w+),', r'ArrayResize(ref \1,', helpers)
        source = r'''
using System;
using System.Collections.Generic;
public class ZigZagElliotMonitorSymbolState {
 public string canonicalSymbolName,symbolName;public bool displayDirty=true;
 public ZigZagElliotMonitorSymbolState(string name){canonicalSymbolName=name;symbolName=name+".a";}
}
public class CArrayObj : List<ZigZagElliotMonitorSymbolState> {public ZigZagElliotMonitorSymbolState At(int index){return this[index];}}
public class ZigZagElliotMonitorProgress {public long targetBarTime=60;public string activeSymbol="";''' + active_method() + r'''}
public class View {
 public const int TERMINAL_SCREEN_DPI=1;public static int currentDpi=96;
 static long TerminalInfoInteger(int property){return currentDpi;}
 static string IntegerToString(int value){return value.ToString();}
 public int panelLeft=10,panelWidth=1400,rowsTop=100,rowHeight=24,bodyFontSize=10,visibleRowCount=28;
 public bool detailView,rowDrawFailed,failDraw,failResize;
 public string rowLayoutKey="";public long rowTargetBarTime;
 int previousCount;bool forceRows,cacheReady;
''' + helpers + r'''
 public string[] rowSymbols=new string[0];public bool[] rowActive=new bool[0];
 public List<int> draws=new List<int>();
 static string StringFormat(string format,params object[] values){return String.Join("|",values);}
 static int ArraySize<T>(T[] values){return values.Length;}
 int ArrayResize<T>(ref T[] values,int size){if(failResize){failResize=false;return -1;}Array.Resize(ref values,size);return size;}
 void drawRow(int index,ZigZagElliotMonitorSymbolState state,ZigZagElliotMonitorProgress progress){draws.Add(index);rowDrawFailed=failDraw;}
 public void drawChangedRows(CArrayObj fromStates,int[] fromIndexes,ZigZagElliotMonitorProgress fromProgress,bool fromForceRows){
''' + body + r'''
 }
 public string Update(CArrayObj states,int[] indexes,ZigZagElliotMonitorProgress progress,bool force=false){
  draws.Clear();drawChangedRows(states,indexes,progress,force);return String.Join(",",draws);
 }
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var view=new View();var states=new CArrayObj();var indexes=new int[28];var progress=new ZigZagElliotMonitorProgress();
  for(int i=0;i<28;i++){states.Add(new ZigZagElliotMonitorSymbolState("PAIR"+i));indexes[i]=i;}
  view.Update(states,indexes,progress);Check(view.draws.Count==28,"initial full draw");
  Check(view.Update(states,indexes,progress)=="","unchanged rows skipped");
  states[5].displayDirty=true;Check(view.Update(states,indexes,progress)=="5","result update one row");
  progress.activeSymbol="PAIR3.a";Check(view.Update(states,indexes,progress)=="3","checking suffix symbol");
  progress.activeSymbol="PAIR6";Check(view.Update(states,indexes,progress)=="3,6","old/new checking rows");
  progress.activeSymbol="";Check(view.Update(states,indexes,progress)=="6","checking removed");
  indexes[0]=5;indexes[5]=0;Check(view.Update(states,indexes,progress)=="0,5","sorting moves rows and buttons");
  states[5].displayDirty=true;Check(view.Update(states,indexes,progress)=="0","dirty symbol follows sorted row");
  progress.targetBarTime+=60;view.Update(states,indexes,progress);Check(view.draws.Count==28,"M1 stale-state transition all rows");
  view.panelWidth--;view.Update(states,indexes,progress);Check(view.draws.Count==28,"width change");
  view.rowHeight--;view.Update(states,indexes,progress);Check(view.draws.Count==28,"height compression");
  view.detailView=true;view.Update(states,indexes,progress);Check(view.draws.Count==28,"detail mode");
  View.currentDpi=144;view.Update(states,indexes,progress);Check(view.draws.Count==28,"DPI change redraws unchanged rows");
  Check(view.Update(states,indexes,progress)=="","same DPI keeps row reuse");
  view.Update(states,indexes,progress,true);Check(view.draws.Count==28,"explicit full update");
  view.visibleRowCount=5;view.Update(states,indexes,progress);states[20].displayDirty=true;
  Check(view.Update(states,indexes,progress)=="" && states[20].displayDirty,"hidden changes retained");
  view.visibleRowCount=28;view.Update(states,indexes,progress);Check(view.draws.Count==23 && !states[20].displayDirty,"newly visible rows rebuilt");
  states[9].displayDirty=true;view.failDraw=true;Check(view.Update(states,indexes,progress)=="9" && states[9].displayDirty,"failed row remains dirty");
  view.failDraw=false;Check(view.Update(states,indexes,progress)=="9" && !states[9].displayDirty,"failed row retried");
  view.failResize=true;view.Update(states,indexes,progress);Check(view.draws.Count==28,"cache allocation failure falls back to full draw");
  states[2]=new ZigZagElliotMonitorSymbolState("REPLACED");Check(view.Update(states,indexes,progress)=="2","target replacement");
  view.visibleRowCount=0;Check(view.Update(states,indexes,progress)=="","zero visible rows");
  view.visibleRowCount=28;view.Update(states,indexes,progress);Check(view.draws.Count==28,"restore from zero visible rows");
  view.reset();
  view.Update(states,indexes,progress);Check(view.draws.Count==28,"reinitialize rebuilds all rows");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
