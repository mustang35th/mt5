"""Run production layout/header gating with recorded drawing calls."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp

DRAW = ROOT / 'Include/Mstng/Draw/Monitor/DrawZigZagElliotMonitor.mqh'


class MonitorHeaderUpdateTests(unittest.TestCase):
    def test_summary_separates_current_entries_and_uses_chart_policy(self):
        summary = DRAW.with_name("DrawMonitorSummary.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("fromProgress.completedCount, fromProgress.totalCount, fromProgress.entryCount", summary)
        self.assertIn("前回の対象足を含む）\", fromEntryCount", summary)
        self.assertIn("ZigZagElliotMonitorPriority::getSelectionGuide()", summary)
        self.assertNotIn("P75未満", summary)
        self.assertNotIn("P50未満", summary)
        priority = ROOT / "Include/Mstng/Indicator/ZigZagElliotMonitor/Selection/ZigZagElliotMonitorPriority.mqh"
        guide = method(priority.read_text(encoding="utf-8-sig"), "getSelectionGuide")
        self.assertIn("range.mode = MonitorFrame::rangeMode();", guide)
        self.assertIn("getCategoryText(i, thresholdLabel)", guide)
        self.assertIn("spread/P50", guide)

    def test_sort_columns_and_detail_spread(self):
        root = ROOT / "Include/Mstng/Indicator/ZigZagElliotMonitor/Selection"
        columns = (root / "ZigZagElliotMonitorSortColumns.mqh").read_text(encoding="utf-8-sig")
        constants = ''.join('const int ' + name + '=' + value + ';' for name, value in
                            re.findall(r'(monitorSort\w+) = (\d+)', columns))
        source = '''
public class Columns {
''' + constants + '''
 static string label(int fromColumn){''' + method(columns, 'label') + '''}
 static bool isSelectable(int fromColumn,bool fromDetailView){''' + method(columns, 'isSelectable') + '''}
 static bool initialAscending(int fromColumn){''' + method(columns, 'initialAscending') + '''}
 public static string Run(){
  for(int i=-1;i<14;i++){
   bool valid=i==0 || i==1 || i==3 || i==4 || i==5;
   if(isSelectable(i,false)!=valid || isSelectable(i,true)!=(valid && i!=5))
       throw new System.Exception("column "+i);
   if(valid && initialAscending(i)!=(i<2))throw new System.Exception("direction");
  }
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Columns]::Run()'))

    def test_controls_are_forwarded_and_open_combo_consumes_events_first(self):
        panel = DRAW.read_text(encoding="utf-8-sig")
        header = DRAW.with_name("DrawMonitorHeader.mqh").read_text(encoding="utf-8-sig")
        for name in ("handleControlEvent", "handleSortClick", "handleViewClick"):
            self.assertIn("return this.header." + name + "(", method(panel, name))
        self.assertIn("fromObjectName, this.previousRowCount", method(panel, "handleViewClick"))
        events = method(header, "handleControlEvent")
        target_first = events.split("if (this.targetCombo.isPopupOpen()) {", 1)[1].split(
            "if (sortHandled && this.sortCombo.isPopupOpen())", 1)[0]
        self.assertLess(target_first.index("this.targetCombo.handleEvent("),
                        target_first.index("this.sortCombo.blockEvent("))
        self.assertLess(target_first.rindex("this.sortCombo.handleEvent("),
                        target_first.index("this.targetCombo.blockEvent("))
        self.assertLess(events.index("if (sortHandled || targetHandled)"),
                        events.index("this.handleSortClick("))

    def test_layout_header_invalidation_and_failure_retry(self):
        panel = DRAW.read_text(encoding="utf-8-sig")
        source = DRAW.with_name("DrawMonitorHeader.mqh").read_text(encoding="utf-8-sig")
        source = source.replace("this.registry.", "this.").replace("this.layout.", "this.")
        layout = DRAW.with_name("ZigZagElliotMonitorLayout.mqh").read_text(encoding="utf-8-sig")
        frame = (ROOT / "Include/Mstng/Indicator/ZigZagElliotMonitor/ZigZagElliotMonitorFrame.mqh").read_text(encoding="utf-8-sig")
        fields = source[source.index('private:'):]
        int_fields = re.findall(r'^    int (\w+);', fields + layout, re.M)
        methods = ''
        for name, signature in {
            'updateLayout': 'bool updateLayout(long fromChartId, int fromStateCount, int fromFontSize, bool fromDetailView)',
            'prepareLayout': 'void prepareLayout(int fromStateCount)',
            'prepareDetailColumns': 'void prepareDetailColumns(int fromLeft, int fromTextWidth)',
            'drawToolbar': 'void drawToolbar(int fromStateCount, bool fromMonitoring, bool fromAutoOpen)',
            'drawPanelHeader': 'void drawPanelHeader(int fromStateCount, bool fromMonitoring, bool fromAutoOpen)',
            'handleViewClick': 'bool handleViewClick(string fromObjectName, int fromPreviousRowCount=0)',
        }.items():
            owner = layout if name in ("updateLayout", "prepareDetailColumns") else source
            body = method(owner, name).replace('::', '.')
            body = re.sub(r"C'\d+,\d+,\d+'", '0', body)
            body = re.sub(r'\bcolor\b', 'int', body)
            body = re.sub(r'int (\w+)\[\d+\] =', r'int[] \1 =', body)
            body = re.sub(r'\(int\)(this\.detailView|fromDetailView|fromMonitoring|fromAutoOpen|this\.sortOrder\.isAscending\(\)|this\.sortOrder\.isEntryPriority\(\))', r'Convert.ToInt32(\1)', body)
            methods += 'public ' + signature + '{' + body + '}\n'
        fixture = r'''
using System;
using System.Collections.Generic;
public class SortOrder {
 public int column;public bool ascending,priority;
 public int getColumnIndex(){return column;}public bool isAscending(){return ascending;}
 public bool isEntryPriority(){return priority;}
}
public class ZigZagElliotMonitorTarget { public static string getLabel(int target){return "Target"+target;} }
public class View {
 public static int _Period=1; const int PERIOD_M5=5,PERIOD_D1=16408;
 class ElliotTimeFrameRange {
  public static int countThrough(int frame){return frame==PERIOD_M5?7:8;}
  public static int indexOf(int frame){if(frame!=PERIOD_D1)throw new Exception("start frame");return 2;}
 }
 class MonitorFrame {
  public static int directionCount(){''' + method(frame, 'directionCount').replace('::', '.') + r'''}
  public static string label(){''' + method(frame, 'label') + r'''}
 }
 public const int CHART_WIDTH_IN_PIXELS=1,CHART_HEIGHT_IN_PIXELS=2,TERMINAL_SCREEN_DPI=3,OBJPROP_STATE=4,clrWhiteSmoke=5;
 public int chartWidth=1400,chartHeight=1000,dpi=96,targetMode;
 public long chartId;public bool initialized=true,detailView,rowDrawFailed,failHeader;
 public string layoutInputKey="",headerKey="",objectPrefix="Test:",titlePrefix="";
 public SortOrder sortOrder=new SortOrder();
 public int[] columnWidth=new int[14],columnLeft=new int[14];
 public int headerDraws;public List<string> drawn=new List<string>();
 public Dictionary<string,string> texts=new Dictionary<string,string>();
 static int ArraySize<T>(T[] values){return values.Length;}
 long ChartGetInteger(long id,int property,int window){return property==CHART_WIDTH_IN_PIXELS?chartWidth:chartHeight;}
 long TerminalInfoInteger(int property){return dpi;}
 static int MathMax(int a,int b){return Math.Max(a,b);}static int MathMin(int a,int b){return Math.Min(a,b);}
 static string StringFormat(string format,params object[] args){return format+String.Join("|",args);}
 static string IntegerToString(int value){return value.ToString();}
 void ObjectSetInteger(long chart,string name,int property,bool value){}
 public List<string> removed=new List<string>();
 void removeObject(string name){removed.Add(name);}
 void drawRectangle(string name,params object[] args){drawn.Add(name);}
 void drawLabel(string name,int left,int top,int width,int size,int color,string text,string tooltip){drawn.Add(name);texts[name]=text;}
 void drawButton(string name,int left,int top,int width,string text,int color,string tooltip){drawn.Add(name);texts[name]=text;}
 void drawColumnHeaders(){headerDraws++;if(failHeader)rowDrawFailed=true;}
''' + '\n'.join('public int ' + name + ';' for name in int_fields) + methods + r'''
}
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static void Header(View view,int count,bool monitoring=true,bool autoOpen=true){view.drawPanelHeader(count,monitoring,autoOpen);}
 public static string Run(){
  View._Period=5;var five=new View();five.requestedFontSize=10;five.prepareLayout(28);Header(five,28);
  Check(five.texts["Title"].EndsWith("M5") && five.columnWidth[13]==0 && five.columnLeft[12]+five.columnWidth[12]==five.columnLeft[8],"M5 title and columns");
  View._Period=1;
  var view=new View();view.requestedFontSize=10;view.prepareLayout(28);Header(view,28);
  Check(view.headerDraws==1 && view.drawn.Count==6,"initial panel title buttons headers");
  string key=view.layoutInputKey;int width=view.columnWidth[0];view.columnWidth[0]=-999;
  view.prepareLayout(28);Check(view.columnWidth[0]==-999 && view.layoutInputKey==key,"same layout skips calculation");view.columnWidth[0]=width;
  Header(view,28);Check(view.headerDraws==1 && view.drawn.Count==6,"same settings skip all header work");
  Header(view,28,false);Check(view.headerDraws==2 && view.texts["MonitorButton"].EndsWith("OFF"),"monitor toggle");
  Header(view,28,false,false);Check(view.headerDraws==3 && view.texts["AutoButton"].EndsWith("OFF"),"auto toggle");
  view.sortOrder.priority=true;Header(view,28,false,false);Check(view.headerDraws==4 && view.texts["EntryPriorityButton"].EndsWith("ON"),"priority toggle");
  view.sortOrder.column=3;Header(view,28,false,false);Check(view.headerDraws==5,"sort column");
  view.sortOrder.ascending=true;Header(view,28,false,false);Check(view.headerDraws==6,"sort direction");
  view.targetMode=2;Header(view,28,false,false);Check(view.headerDraws==7 && view.texts["Title"].Contains("Target2"),"target change same count");
  foreach(int cause in new[]{0,1,2,3,4,5}){
   key=view.layoutInputKey;int count=28;
   if(cause==0)view.chartWidth=600;
   if(cause==1)view.chartHeight=500;
   if(cause==2)count=18;
   if(cause==3)view.requestedFontSize=7;
   if(cause==4)view.detailView=true;
   if(cause==5)view.dpi=144;
   view.columnWidth[0]=-999;view.prepareLayout(count);
   Check(view.layoutInputKey!=key && view.columnWidth[0]>=0 && view.headerKey=="","layout invalidation "+cause);
   int draws=view.headerDraws;Header(view,count);Header(view,count);Check(view.headerDraws==draws+1,"redraw once "+cause);
  }
  view.headerKey="";view.failHeader=true;view.rowDrawFailed=false;int before=view.headerDraws;
  Header(view,28);Check(view.headerKey=="" && view.rowDrawFailed,"header failure not cached");
  Header(view,28);Check(view.headerDraws==before+2,"header failure retries");
  view.failHeader=false;Header(view,28);Check(view.headerKey!="" && view.rowDrawFailed,"successful retry preserves prior failure");
  before=view.headerDraws;Header(view,28);Check(view.headerDraws==before,"recovered header reused");
  view.detailView=false;view.handleViewClick("Test:ViewButton",2);
  Check(view.detailView && view.removed.Count==9 && view.removed.Contains("Test:Row1Column13"),"remove hidden columns");
  view.handleViewClick("Test:ViewButton",2);
  Check(view.headerKey=="","double mode toggle invalidates removed headers even if final mode unchanged");
  view.prepareLayout(28);Header(view,28);Check(view.headerDraws==before+1,"double toggle refreshes");
  view.chartWidth=0;view.prepareLayout(28);Header(view,28);
  Check(view.layoutInputKey=="" && view.headerKey=="","invalid chart size not cached");
  view.chartWidth=1400;view.prepareLayout(28);Header(view,28);Check(view.headerKey!="","chart size recovery");
  foreach(int count in new[]{0,10,28})foreach(int chartWidth in new[]{1,400,750,1400}){
   view.chartWidth=chartWidth;view.chartHeight=900;view.prepareLayout(count);
   var fresh=new View();fresh.chartWidth=chartWidth;fresh.chartHeight=900;fresh.dpi=view.dpi;
   fresh.requestedFontSize=view.requestedFontSize;fresh.detailView=view.detailView;fresh.prepareLayout(count);
   Check(view.visibleRowCount==fresh.visibleRowCount && view.panelHeight==fresh.panelHeight,"same geometry as fresh layout");
   for(int i=0;i<(view.detailView?11:14);i++)Check(view.columnWidth[i]==fresh.columnWidth[i] && view.columnLeft[i]==fresh.columnLeft[i],"same visible columns as fresh layout");
  }
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Fixture]::Run()'))
        # Both initialization and destruction reset the two cache keys.
        self.assertIn('this.layout.layoutInputKey = "";', method(panel, 'destroy'))
        self.assertIn('this.header.destroy();', method(panel, 'destroy'))
        self.assertIn('this.headerKey = "";', method(source, 'destroy'))


if __name__ == '__main__':
    unittest.main()
