"""Run production button updates and check writes, clicks and retry behavior."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method, run_csharp


class ElliotButtonAppearanceTests(unittest.TestCase):
    def test_chart_toggles_follow_panel_even_after_external_change(self):
        source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        state = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Panel/ElliotPanelDisplayState.mqh').read_text(encoding='utf-8-sig')
        display = extracted_methods(state, ('reset', 'setPanel', 'shouldDrawTable', 'isElliotInfoVisible',
                                            'isElliotInfoSimple', 'syncButtons', 'onButtonClick'))
        display = display.replace('DrawElliotPanel *', 'Fixture ').replace('DrawElliotButtons ', 'Fixture ').replace('NULL', 'null')
        methods = ''
        for name, signature in {
            'setElliotPanel': 'void setElliotPanel(Fixture fromPanel)',
            'syncElliotPanelState': 'void syncElliotPanelState()',
            'onObjectClick': 'bool onObjectClick(string fromObjectName,Fixture fromElliotAll=null)',
        }.items():
            methods += signature + '{' + method(source, name).replace('NULL', 'null').replace('DrawWorkload::', '') + '}\n'
        fixture = r'''
using System;
public class Fixture {
 class Display {
  Fixture elliotPanel;bool elliotInfoVisible,elliotInfoSimple;
''' + display + r'''
 }
 Display panelDisplay=new Display();
 Fixture buttons;
 bool visible=true,expanded,shown,simple;int redraws;
 string getElliotInfoButtonName(){return "show";}
 string getElliotInfoModeButtonName(){return "mode";}
 string getElliotVerticalFitButtonName(){return "fit";}
 bool isAnalysisSucceeded;int releases,resets;
 Fixture draw {get{return this;}}
 const int waveManualReset=1;
 void recordCheck(int key){}
 string getWaveRedrawButtonName(){return "restore";}
 void releaseWaveRedrawButton(){releases++;}
 void resetWaveDrawing(){resets++;}
 bool syncVerticalFitButtonState(object data){return false;}
 void redraw(object data){redraws++;}
 bool isVisible(){return visible;} void setVisible(bool value){visible=value;}
 bool isExpanded(){return expanded;} void setExpanded(bool value){expanded=value;}
 void updateElliotInfoButton(bool value){shown=value;}
 void updateElliotInfoModeButton(bool value){simple=value;}
''' + methods + r'''
 public static string Run(){
  var chart=new Fixture();chart.buttons=chart;
  chart.panelDisplay.reset();
  if(!chart.panelDisplay.shouldDrawTable() || chart.onObjectClick("ignored") || chart.redraws!=0)throw new Exception("initial");
  var panel=new Fixture();chart.setElliotPanel(panel);
  if(chart.panelDisplay.shouldDrawTable())throw new Exception("double table");
  panel.visible=false;panel.expanded=true;
  chart.onObjectClick("show");chart.onObjectClick("mode");
  if(!panel.visible || panel.expanded || !chart.shown || !chart.simple)throw new Exception("panel");
  panel.visible=false;panel.expanded=true;chart.syncElliotPanelState();
  if(chart.shown || chart.simple)throw new Exception("sync");
  chart.setElliotPanel(null);chart.onObjectClick("show");chart.onObjectClick("mode");
  if(chart.redraws!=4 || !chart.panelDisplay.shouldDrawTable())throw new Exception("redraw");
  if(!chart.shown || !chart.simple || panel.visible || !panel.expanded)throw new Exception("detached");
  if(chart.onObjectClick("restore") || chart.onObjectClick("restore",panel) || chart.resets!=0)
    throw new Exception("keep display until data ready");
  panel.isAnalysisSucceeded=true;
  if(!chart.onObjectClick("restore",panel) || chart.releases!=3 || chart.resets!=1 || chart.redraws!=5)
    throw new Exception("manual redraw");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Fixture]::Run()'))

    def test_width_button_tracks_chart_setting_and_keeps_tester_isolated(self):
        base = ROOT / 'Include/Mstng'
        settings = (base / 'Indicator/ZigZagElliot/Chart/ElliotChartDisplaySettings.mqh').read_text(encoding='utf-8-sig')
        layout = (base / 'Draw/Info/DrawZigZagElliotInfoLayout.mqh').read_text(encoding='utf-8-sig')
        buttons = (base / 'Draw/Summary/DrawElliotButtons.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
using System.Collections.Generic;
public class Fixture {
 public class Logger {}
 static int chart=1;
 static string IntegerToString(int value){return value.ToString();}
 static int ChartID(){return chart;}
 const string __FUNCTION__="toggleInfoWidth";
 static class Util {public static bool tester;public static bool isStrategyTester(){return tester;}}
 static class CurrencyStrengthDisplaySettings {
  public static Dictionary<string,int> saved=new Dictionary<string,int>();
  public static bool load(string key,int min,int max,ref int width){return saved.TryGetValue(key,out width);}
  public static void save(string key,int width,Logger logger,string caller,string error){saved[key]=width;}
 }
 static class DrawZigZagElliotInfoLayout {
  static bool compact;
''' + extracted_methods(layout, ('configure', 'isCompact', 'getWidth', 'getMinimumRightDistance',
                                  'getXDistance', 'getButtonWidth', 'getButtonGap', 'getButtonFontSize')) + r'''
 }
''' + extracted_methods(settings, ('restoreInfoWidth', 'toggleInfoWidth', 'infoWidthKey',
        'panelKey', 'savePanelOption', 'loadAutoReturnSeconds', 'loadAlertMode', 'loadAlertEntryOnly')).replace(
            ', width)', ', ref width)').replace(', seconds)', ', ref seconds)').replace(', mode)', ', ref mode)') + r'''
 const int clrNavy=1,OBJPROP_TOOLTIP=2,OBJ_BUTTON=3,OBJPROP_CORNER=4,CORNER_RIGHT_LOWER=5,
  OBJPROP_XDISTANCE=6,OBJPROP_YDISTANCE=7,OBJPROP_XSIZE=8,OBJPROP_YSIZE=9,OBJPROP_FONTSIZE=10,
  OBJPROP_SELECTABLE=11,OBJPROP_HIDDEN=12,OBJPROP_BACK=13,OBJPROP_ZORDER=14,OBJPROP_BORDER_COLOR=15,
  clrWhite=16,OBJPROP_FONT=17;
 string caption;
 bool[] buttonAppearanceReady=new bool[5];
 Dictionary<string,int[]> geometry=new Dictionary<string,int[]>();
 void ObjectDelete(int id,string name){geometry.Remove(name);}
 bool ObjectCreate(int id,string name,int type,int window,int time,int price){geometry[name]=new int[18];return true;}
 void ObjectSetInteger(int id,string name,int key,object value){geometry[name][key]=Convert.ToInt32(value);}
 string getInfoWidthButtonName(){return "width";}
 string getWaveRedrawButtonName(){return "redraw";}
 string getElliotInfoButtonName(){return "info";}
 string getElliotInfoModeButtonName(){return "mode";}
 string getElliotVerticalFitButtonName(){return "fit";}
 void updateElliotInfoButton(bool visible){}
 void updateElliotInfoModeButton(bool simple){}
 void updateElliotVerticalFitButton(bool enabled){}
 void CheckBox(string name,int left,int bottom,int width){
  int[] box=geometry[name];
  if(box[OBJPROP_CORNER]!=CORNER_RIGHT_LOWER || box[OBJPROP_XDISTANCE]!=14+left ||
     box[OBJPROP_YDISTANCE]!=bottom || box[OBJPROP_XSIZE]!=width || box[OBJPROP_YSIZE]!=24)
   throw new Exception("position: "+name);
 }
 void updateButtonAppearance(int index,string name,bool pressed,string text,int color){
  if(pressed)throw new Exception("pressed");
  caption=text;
 }
 void ObjectSetString(int id,string name,int key,string value){}
''' + extracted_methods(buttons, ('createButton', 'createInfoWidthButton', 'createWaveRedrawButton',
                                   'createElliotInfoButton', 'createElliotInfoModeButton', 'createElliotVerticalFitButton')) + r'''
 void Check(int width,string text){
  createWaveRedrawButton(14);createInfoWidthButton(14);
  createElliotInfoModeButton(14,true);createElliotVerticalFitButton(14,false);createElliotInfoButton(14,true);
  int upper=117,lower=76,gap=6;
  if(width==280){upper=136;lower=88;gap=8;}
  CheckBox("redraw",width,73,upper);CheckBox("width",upper,73,upper);
  CheckBox("mode",width,45,lower);CheckBox("fit",lower*2+gap,45,lower);CheckBox("info",lower,45,lower);
  if(DrawZigZagElliotInfoLayout.getWidth()!=width || caption!=text)throw new Exception(text);
 }
 public static string Run(){
  var item=new Fixture();var logger=new Logger();
  restoreInfoWidth();item.Check(240,"幅:狭");
  item.toggleInfoWidth(logger);item.Check(280,"幅:標準");
  if(loadAutoReturnSeconds()!=60 || loadAlertMode()!=1 || !loadAlertEntryOnly())throw new Exception("initial options");
  foreach(int seconds in new int[]{120,300,60,0}){
   savePanelOption("AutoReturn",seconds,logger);
   if(loadAutoReturnSeconds()!=seconds)throw new Exception("restore duration");
  }
  foreach(int mode in new[]{0,1,2}){
   savePanelOption("AlertMode",mode,logger);
   if(loadAlertMode()!=mode || loadAlertEntryOnly()!=(mode!=2))throw new Exception("restore alert mode");
  }
  chart=2;restoreInfoWidth();item.Check(240,"幅:狭");
  if(loadAutoReturnSeconds()!=60 || loadAlertMode()!=1 || !loadAlertEntryOnly())throw new Exception("chart isolation");
  savePanelOption("AutoReturn",75,logger);
  if(loadAutoReturnSeconds()!=60)throw new Exception("invalid duration");
  CurrencyStrengthDisplaySettings.saved[infoWidthKey()]=260;
  restoreInfoWidth();item.Check(240,"幅:狭");
  chart=1;restoreInfoWidth();item.Check(280,"幅:標準");
  if(loadAutoReturnSeconds()!=0 || loadAlertMode()!=2 || loadAlertEntryOnly())throw new Exception("restore both options");
  Util.tester=true;restoreInfoWidth();item.Check(240,"幅:狭");
  if(loadAutoReturnSeconds()!=60 || loadAlertMode()!=1 || !loadAlertEntryOnly())throw new Exception("tester read isolation");
  savePanelOption("AutoReturn",120,logger);savePanelOption("AlertMode",0,logger);
  item.toggleInfoWidth(logger);item.toggleInfoWidth(logger);
  Util.tester=false;restoreInfoWidth();item.Check(280,"幅:標準");
  if(loadAutoReturnSeconds()!=0 || loadAlertMode()!=2 || loadAlertEntryOnly())throw new Exception("tester write isolation");
  item.toggleInfoWidth(logger);restoreInfoWidth();item.Check(240,"幅:狭");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Fixture]::Run()'))

    def test_button_state_and_appearance_updates(self):
        source = (ROOT / 'Include/Mstng/Draw/Summary/DrawElliotButtons.mqh').read_text(encoding='utf-8-sig')
        methods = ''
        for name, signature in {
            'updateElliotInfoButton': 'void updateElliotInfoButton(bool fromVisible)',
            'updateElliotInfoModeButton': 'void updateElliotInfoModeButton(bool fromSimple)',
            'updateElliotVerticalFitButton': 'void updateElliotVerticalFitButton(bool fromEnabled)',
            'updateButtonAppearance': 'void updateButtonAppearance(int fromIndex,string fromObjectName,bool fromState,string fromText,int fromBackground)',
        }.items():
            body = method(source, name).replace('NULL', 'null')
            body = re.sub(r'\bcolor\b', 'int', body)
            methods += 'public ' + signature + '{' + body + '}\n'
        fixture = r'''
using System;
using System.Collections.Generic;
public class Fit {public bool enabled;public bool isEnabled(){return enabled;}}
public class Fixture {
 const int OBJPROP_STATE=1,OBJPROP_COLOR=2,OBJPROP_BGCOLOR=3,OBJPROP_TEXT=4;
 const int clrWhite=5,clrDarkGreen=6,clrDimGray=7,clrNavy=8;
 bool[] buttonAppearanceReady=new bool[3],buttonAppearanceStates=new bool[3];
 bool elliotInfoVisible=true,elliotInfoSimple=true;Fit drawElliotVerticalFit=new Fit();
 static HashSet<string> objects=new HashSet<string>{"Info","Mode","Fit"};
 static Dictionary<string,object> values=new Dictionary<string,object>();
 static int writes,states,failProperty=-1;
 static int ObjectFind(long chart,string name){return objects.Contains(name)?0:-1;}
 static bool ObjectSetInteger(long chart,string name,int property,object value){writes++;if(property==OBJPROP_STATE)states++;if(property==failProperty)return false;values[name+property]=value;return true;}
 static bool ObjectSetString(long chart,string name,int property,string value){writes++;if(property==failProperty)return false;values[name+property]=value;return true;}
 string getElliotInfoButtonName(){return "Info";}string getElliotInfoModeButtonName(){return "Mode";}string getElliotVerticalFitButtonName(){return "Fit";}
 void Draw(){updateElliotInfoButton(elliotInfoVisible);updateElliotInfoModeButton(elliotInfoSimple);updateElliotVerticalFitButton(drawElliotVerticalFit!=null && drawElliotVerticalFit.isEnabled());}
 static void Reset(){writes=states=0;}static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
''' + methods + r'''
 public static string Run(){
  var test=new Fixture();test.Draw();Check(writes==12 && states==3,"initial appearance and state");
  Check((string)values["Info4"]=="波動情報:ON" && (string)values["Mode4"]=="表示: 簡易" && (string)values["Fit4"]=="波動上下FIT","existing captions");
  Reset();test.Draw();Check(writes==3 && states==3,"unchanged appearance skipped");
  values["Info1"]=false;values["Mode1"]=false;values["Fit1"]=true;test.Draw();
  Check((bool)values["Info1"] && (bool)values["Mode1"] && !(bool)values["Fit1"],"pressed states synchronized even when model unchanged");
  test.elliotInfoVisible=false;Reset();test.Draw();Check(writes==6 && (string)values["Info4"]=="波動情報:OFF" && (int)values["Info3"]==clrDimGray,"only toggled info appearance sent");
  test.elliotInfoSimple=false;Reset();test.Draw();Check(writes==6 && (string)values["Mode4"]=="表示: 詳細" && (int)values["Mode3"]==clrNavy,"detail mode");
  test.drawElliotVerticalFit.enabled=true;Reset();test.Draw();Check(writes==6 && (string)values["Fit4"]=="上下FIT解除" && (bool)values["Fit1"],"fit enable");
  test.drawElliotVerticalFit=null;Reset();test.Draw();Check(writes==6 && !(bool)values["Fit1"],"missing fit controller uses disabled state");
  foreach(int property in new[]{OBJPROP_STATE,OBJPROP_COLOR,OBJPROP_BGCOLOR,OBJPROP_TEXT}){
   test.buttonAppearanceReady[0]=false;failProperty=property;test.updateElliotInfoButton(test.elliotInfoVisible);Check(!test.buttonAppearanceReady[0],"failed update not cached");
   failProperty=-1;Reset();test.updateElliotInfoButton(test.elliotInfoVisible);Check(writes==4 && test.buttonAppearanceReady[0],"all appearance retried");
   Reset();test.updateElliotInfoButton(test.elliotInfoVisible);Check(writes==1,"successful retry cached");
  }
  objects.Remove("Info");Reset();test.updateElliotInfoButton(test.elliotInfoVisible);Check(writes==0 && !test.buttonAppearanceReady[0],"missing button invalidates cache");
  objects.Add("Info");test.updateElliotInfoButton(test.elliotInfoVisible);Check(writes==4,"replacement gets full appearance");
  Array.Clear(test.buttonAppearanceReady,0,3);Reset();test.Draw();Check(writes==12,"reinitialization resends appearance");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Fixture]::Run()'))
        create = method(source, 'createButton')
        self.assertLess(create.index('this.buttonAppearanceReady[fromIndex] = false;'), create.index('ObjectCreate('))
        self.assertIn('ArrayInitialize(this.buttonAppearanceReady, false);', method(source, 'reset'))



if __name__ == '__main__':
    unittest.main()
