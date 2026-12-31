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
