"""Execute production row-selection logic with recorded draws and resize failures."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp, syntax

DRAW = ROOT / 'Include/Mstng/Draw/Monitor/DrawZigZagElliotMonitor.mqh'


class MonitorRowUpdateTests(unittest.TestCase):
    def test_preparation_colors_reason_and_previous_bar(self):
        row = method(DRAW.read_text(encoding='utf-8-sig'), 'drawRow')
        status = row[row.index('color rowColor'):row.index('string symbolText')]
        status = re.sub(r"C'(\d+,\d+,\d+)'", r'"\1"', status.replace('color ', 'string '))
        sort = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor/Selection/ZigZagElliotMonitorSort.mqh'
        priority = method(sort.read_text(encoding='utf-8-sig'), 'getJudgmentPriority')
        source = r'''
using System;
public class Fixture {
 const int ZIGZAG_MONITOR_ENTRY=2,ZIGZAG_MONITOR_NOT_MATCHED=1,ZIGZAG_MONITOR_ERROR=3;
 const string clrGold="gold",clrHotPink="pink",clrAqua="aqua",clrOrange="orange",clrRed="red";
 const string ZZE_BACKGROUND_BUY_PREPARING="blue",ZZE_BACKGROUND_SELL_PREPARING="red";
 string canonicalSymbolName="USDJPY",symbolName="USDJPY",activeSymbol="",shortMessage,reason="M1 ZigZag追加中";
 int status=1,preparationDirection,evaluatedAtSrv=1,lastAttemptBarTime=60,targetBarTime=60;
 bool detailView,isBuy=false,completed=true;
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

    def test_only_changed_rows_and_all_invalidation_paths(self):
        body = syntax(method(DRAW.read_text(encoding='utf-8-sig'), 'drawChangedRows')).replace("this.registry.", "this.").replace('this.layout.', 'this.')
        body = body.replace('ZigZagElliotMonitorSymbolState *', 'ZigZagElliotMonitorSymbolState ')
        body = body.replace('(int)this.detailView', 'Convert.ToInt32(this.detailView)')
        body = re.sub(r'ArrayResize\((this\.\w+),', r'ArrayResize(ref \1,', body)
        source = r'''
using System;
using System.Collections.Generic;
public class ZigZagElliotMonitorSymbolState {
 public string canonicalSymbolName,symbolName;public bool displayDirty=true;
 public ZigZagElliotMonitorSymbolState(string name){canonicalSymbolName=name;symbolName=name+".a";}
}
public class CArrayObj : List<ZigZagElliotMonitorSymbolState> {public ZigZagElliotMonitorSymbolState At(int index){return this[index];}}
public class ZigZagElliotMonitorProgress {public long targetBarTime=60;public string activeSymbol="";}
public class View {
 public const int TERMINAL_SCREEN_DPI=1;public static int currentDpi=96;
 static long TerminalInfoInteger(int property){return currentDpi;}
 static string IntegerToString(int value){return value.ToString();}
 public int panelLeft=10,panelWidth=1400,rowsTop=100,rowHeight=24,bodyFontSize=10,visibleRowCount=28;
 public bool detailView,rowDrawFailed,failDraw,failResize;
 public string rowLayoutKey="";public long rowTargetBarTime;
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
  view.rowSymbols=new string[0];view.rowActive=new bool[0];view.rowLayoutKey="";view.rowTargetBarTime=0;
  view.Update(states,indexes,progress);Check(view.draws.Count==28,"reinitialize rebuilds all rows");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
