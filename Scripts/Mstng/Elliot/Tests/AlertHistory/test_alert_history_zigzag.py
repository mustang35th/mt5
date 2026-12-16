"""Run production saved-wave drawing branches with a recording line renderer.

Checks coordinates, wave boundaries, style and ordering, without native MT5 UI.
"""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, method, run_csharp, syntax


def fixture():
    draw = (ROOT / 'Include/Mstng/Draw/Alert/DrawZigZagElliotAlertHistory.mqh').read_text(encoding='utf-8-sig').replace('color ', 'int ')
    style = (ROOT / 'Include/Mstng/Draw/Wave/ZigZag/ZigZagLineStyle.mqh').read_text(encoding='utf-8-sig').replace('color ', 'int ')
    result = API + '\npublic class ZigZagLineStyle : MqlApi {\n'
    for signature, name in [
        ('static int detailWidth(bool fromIsHigher)', 'detailWidth'),
        ('static int mainWidth()', 'mainWidth'),
        ('static int lineColor(bool fromIsUptrend,bool fromIsHigher)', 'lineColor'),
        ('static bool isMainStart(int fromElliotIndex,int fromSubElliotIndex)', 'isMainStart'),
    ]:
        result += 'public ' + signature + '{' + syntax(method(style, name)).replace('::', '.') + '}\n'
    result += '}\npublic class Drawer : MqlApi {\n' + STUBS
    for signature, name in [
        ('bool isPriceValid(double fromPrice)', 'isPriceValid'),
        ('int segmentColor(bool fromIsUptrend,bool fromIsHigher)', 'segmentColor'),
        ('int findTimeFrame(Frame[] fromRows,int fromTimeFrame)', 'findTimeFrame'),
        ('int findPoint(Point[] fromRows,int fromTimeFrame,int fromPointOrder)', 'findPoint'),
        ('int findValidPoint(Point[] fromPoints,int fromTimeFrame,int fromOrder)', 'findValidPoint'),
        ('string fiboPercentText(int fromAvailable,double fromPercent)', 'fiboPercentText'),
        ('string latestPointDetails(Frame fromTimeFrame,Point fromPoint)', 'latestPointDetails'),
        ('void drawPointLabel(string fromKey,string fromLabel,Frame fromTimeFrame,Point fromPoint,bool fromCorrected,bool fromComparison,int fromHigherIndex,int fromHigherCount,int fromColor,string fromModeLabel)', 'drawPointLabel'),
        ('void drawMainWave(Frame fromTimeFrame,Point[] fromPoints,string fromKey,int fromStyle,int fromWidth,string fromModeLabel)', 'drawMainWave'),
        ('void drawWave(Frame fromTimeFrame,Point[] fromPoints,bool fromCorrected,bool fromComparison,int fromHigherIndex,int fromHigherCount,string fromModeLabel)', 'drawWave'),
        ('void drawAnalysis(Frame[] fromTimeFrames,Point[] fromPoints,bool fromCorrected,bool fromComparison,int fromHigherCount,bool fromShowPrices,string fromModeLabel,long fromEventTime)', 'drawAnalysis'),
    ]:
        body = syntax(method(draw, name)).replace('color ', 'int ')
        body = body.replace('pointX, pointY))', 'out pointX, out pointY))')
        result += 'public ' + signature + '{' + body + '}\n'
    return result + '}\n'


API = r'''
using System;
using System.Collections.Generic;
using System.Linq;
public class Constant { public const int DELETE_FLG=-1; }
public class MqlApi {
 public const int PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,PERIOD_H4=16388;
 public const int STYLE_SOLID=0,STYLE_DASH=1,clrBlue=10,clrDodgerBlue=11,clrRed=12,clrMagenta=13;
 public const double EMPTY_VALUE=double.MaxValue;
 public const int CHART_WIDTH_IN_PIXELS=1,CHART_HEIGHT_IN_PIXELS=2,ANCHOR_CENTER=0;
 public static int chartWidth=1200,chartHeight=800,screenX=600,screenY=400;
 public static long ChartGetInteger(long chart,int property,int window=0){return property==CHART_WIDTH_IN_PIXELS?chartWidth:chartHeight;}
 public static bool ChartTimePriceToXY(long chart,int window,long time,double price,out int x,out int y){x=screenX;y=screenY;return true;}
 public static int MathMin(int left,int right){return Math.Min(left,right);}
 public static int MathMax(int left,int right){return Math.Max(left,right);}
 public static string DoubleToString(double value,int digits){return value.ToString("F"+digits,System.Globalization.CultureInfo.InvariantCulture);}
 public static bool MathIsValidNumber(double value){return !double.IsNaN(value)&&!double.IsInfinity(value);}
 public static int ArraySize<T>(T[] array){return array.Length;}
 public static string IntegerToString(int value){return value.ToString();}
}
public class Frame {public int timeFrame,pointCount,isWaveConfirmed=1;public string timeFrameText="M5";}
public class Point {
 public int timeFrame=5,pointOrder,elliotIndex,subElliotIndex,isPeak;
 public long barTime;public double rate;
 public int isFibonacciAvailable,isFibonacciExpansionAvailable;
 public double fibonacciPercent,fibonacciExpansionPercent;
}
public class Label {public string key,text,tooltip;public int x,y,size;}
public class Line {
 public string key,mode;public int frame,first,last,color,width,style;
 public long firstTime,lastTime;public double firstPrice,lastPrice;
}
'''

STUBS = r'''
 public List<Line> lines=new List<Line>();
 public List<Label> labels=new List<Label>();
 public long chartId;
 public string pointWaveLabel(Point point){return "label";}
 public int directionColor(int peak,bool confirmed){return 0;}
 public string pointTooltip(Frame frame,Point point,string mode){return mode+":"+point.pointOrder;}
 public void drawLabel(string key,string text,int x,int y,int size,int color,string tooltip,int anchor){labels.Add(new Label{key=key,text=text,x=x,y=y,size=size,tooltip=tooltip});}
 public void drawFiboPrices(Frame frame,bool corrected,bool comparison,string mode,long time){}
 public void drawSegment(string key,Frame frame,Point first,Point last,int color,int style,int width,string mode){
  lines.Add(new Line{key=key,mode=mode,frame=frame.timeFrame,first=first.pointOrder,last=last.pointOrder,
   firstTime=first.barTime,lastTime=last.barTime,firstPrice=first.rate,lastPrice=last.rate,color=color,style=style,width=width});
 }
'''

CHECK = r'''
public class Check : MqlApi {
 static void That(bool value,string message){if(!value)throw new Exception(message);}
 static Point[] Points(int frame=5){
  // Split wave 1 (i,ii,iii), wave 2 (i,ii), wave 3 (i).
  int[] sub={0,1,2,3,1,2,1};double[] price={100,110,105,120,108,112,125};
  return Enumerable.Range(0,7).Select(index=>new Point{timeFrame=frame,pointOrder=index,
   barTime=1000+index*300,rate=price[index],elliotIndex=index<4?1:index<6?2:3,subElliotIndex=sub[index]}).ToArray();
 }
 static Frame FrameFor(int frame=5){return new Frame{timeFrame=frame,pointCount=7};}
 BODY
}
'''


class SavedZigZagTests(unittest.TestCase):
    def execute(self, body):
        source = fixture() + CHECK.replace('BODY', 'public static string Run(){' + body + 'return "OK";}')
        self.assertIn('OK', run_csharp(source, '[Check]::Run()'))

    def test_split_main_waves_and_live_tail_keep_saved_coordinates(self):
        self.execute(r'''
        var drawer=new Drawer();var points=Points();drawer.drawWave(FrameFor(),points,true,false,0,2,"selected");
        var detail=drawer.lines.Where(line=>line.width==1).ToArray();
        var main=drawer.lines.Where(line=>line.width==2).ToArray();
        That(detail.Length==6&&main.Length==3,"detail and main counts");
        That(main[0].first==0&&main[0].last==3&&main[1].first==3&&main[1].last==5
          &&main[2].first==5&&main[2].last==6,"connect main starts then latest point");
        That(main[0].color==clrDodgerBlue&&main[1].color==clrMagenta,"color by segment direction");
        That(drawer.lines.All(line=>line.style==STYLE_SOLID),"selected solid");
        foreach(var line in drawer.lines){
         That(line.firstTime==points[line.first].barTime&&line.lastTime==points[line.last].barTime
          &&line.firstPrice==points[line.first].rate&&line.lastPrice==points[line.last].rate,"saved coordinates unchanged");
        }
        That(drawer.lines.Skip(6).All(line=>line.width==2),"main overlays detail");
        ''')

    def test_comparison_and_higher_frames_use_correct_style_and_order(self):
        self.execute(r'''
        int[] frames={PERIOD_M5,PERIOD_M15,PERIOD_H1,PERIOD_H4};
        var points=frames.SelectMany(frame=>Points(frame)).ToArray();var rows=frames.Select(FrameFor).ToArray();
        var drawer=new Drawer();drawer.drawAnalysis(rows,points,false,true,3,false,"before",0);
        That(drawer.lines.All(line=>line.style==STYLE_DASH&&line.width==1),"all before lines thin dashed");
        drawer.lines.Clear();drawer.drawAnalysis(rows,points,true,true,3,false,"after",0);
        That(drawer.lines.Where(line=>line.frame!=5).All(line=>line.width==3&&line.style==STYLE_SOLID),"higher width");
        That(drawer.lines.Where(line=>line.frame!=5).All(line=>line.color==clrBlue||line.color==clrRed),"higher palette");
        That(drawer.lines.Select(line=>line.frame).SequenceEqual(drawer.lines.Select(line=>line.frame).OrderBy(value=>value)),"higher drawn after lower");
        That(drawer.lines.Count(line=>line.key.Contains("MEnd"))==1,"only M5 adds main overlay");
        drawer.lines.Clear();drawer.drawAnalysis(rows,points,false,false,2,false,"original",0);
        That(drawer.lines.All(line=>line.style==STYLE_SOLID&&line.frame!=PERIOD_H4),"standalone original and frame count");
        ''')

    def test_missing_invalid_and_deleted_points_do_not_invent_main_starts(self):
        self.execute(r'''
        var drawer=new Drawer();var points=Points();
        drawer.drawWave(FrameFor(),points.Where(point=>point.pointOrder!=2).ToArray(),true,false,0,2,"selected");
        That(drawer.lines.Where(line=>line.width==2).All(line=>line.first>=3),"no bridge across missing point");
        drawer.lines.Clear();points=Points();points[2].rate=double.NaN;
        drawer.drawWave(FrameFor(),points,true,false,0,2,"selected");
        That(drawer.lines.Where(line=>line.width==2).All(line=>line.first>=3),"no bridge across invalid price");
        drawer.lines.Clear();points=Points();foreach(var point in points)point.elliotIndex=-1;
        drawer.drawWave(FrameFor(),points,true,false,0,2,"selected");
        That(drawer.lines.Count==6&&drawer.lines.All(line=>line.width==1),"deleted labels never create main starts");
        drawer.lines.Clear();points=Points();foreach(var point in points)point.subElliotIndex=0;
        drawer.drawWave(FrameFor(),points,true,false,0,2,"selected");
        That(drawer.lines.Count(line=>line.width==2)==6,"unsplit main waves");
        That(!ZigZagLineStyle.isMainStart(1,2)&&ZigZagLineStyle.isMainStart(3,1),"shared start rule");
        ''')

    def test_latest_saved_fibo_values_only_and_missing_is_not_zero(self):
        self.execute(r'''
        var drawer=new Drawer();var points=Points();var frame=FrameFor();frame.isWaveConfirmed=0;
        points[6].isFibonacciAvailable=1;points[6].fibonacciPercent=61.8;
        points[6].isFibonacciExpansionAvailable=1;points[6].fibonacciExpansionPercent=138.2;
        drawer.drawWave(frame,points,true,false,0,2,"selected");
        var details=drawer.labels.Where(label=>label.key.EndsWith("Details")).ToArray();
        That(details.Length==1&&details[0].text=="F 61.8% / FE 138.2% / 未確定","latest only saved values");
        That(details[0].tooltip=="selected:6","detail tooltip uses same analysis and point");
        frame.isWaveConfirmed=1;points[6].fibonacciPercent=0;points[6].isFibonacciExpansionAvailable=0;
        That(drawer.latestPointDetails(frame,points[6])=="F 0.0% / FE — / 確定","zero is valid; missing stays missing");
        points[6].isFibonacciExpansionAvailable=1;points[6].fibonacciExpansionPercent=double.NaN;
        points[6].fibonacciPercent=EMPTY_VALUE;
        That(drawer.latestPointDetails(frame,points[6])=="F — / FE — / 確定","invalid numbers never displayed");
        ''')

    def test_latest_detail_layout_comparison_edges_and_small_chart(self):
        self.execute(r'''
        var drawer=new Drawer();var points=Points();var frame=FrameFor();var point=points[6];
        foreach(int peak in new[]{0,1}){
         point.isPeak=peak;screenY=peak==1?3:chartHeight-3;drawer.labels.Clear();
         drawer.drawPointLabel("before","前 M5 3",frame,point,false,true,0,2,0,"before");
         drawer.drawPointLabel("after","後 M5 3",frame,point,true,true,0,2,0,"after");
         That(drawer.labels.Count==4,"two lines per analysis");
         That(drawer.labels.All(label=>label.y>=127&&label.y<=chartHeight-24),"both lines inside vertical bounds");
         That(Math.Abs(drawer.labels[0].y-drawer.labels[2].y)>=40,"comparison lanes separated");
         That(drawer.labels[1].y>drawer.labels[0].y&&drawer.labels[1].tooltip==drawer.labels[0].tooltip,"detail below with same tooltip");
        }
        drawer.labels.Clear();chartHeight=180;screenY=150;
        drawer.drawPointLabel("small","M5 3",frame,point,true,false,0,2,0,"selected");
        That(drawer.labels.Count==1&&!drawer.labels[0].key.EndsWith("Details"),"small chart retains number only");
        drawer.labels.Clear();chartHeight=800;screenX=-1;
        drawer.drawPointLabel("hidden","M5 3",frame,point,true,false,0,2,0,"selected");
        That(drawer.labels.Count==0,"offscreen point has no detached details");
        ''')


if __name__ == '__main__':
    unittest.main()
