"""Run production button updates and check writes, clicks and retry behavior."""
import re
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp


class ElliotButtonAppearanceTests(unittest.TestCase):
    def test_button_state_and_appearance_updates(self):
        source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        methods = ''
        for name, signature in {
            'updateElliotInfoButton': 'void updateElliotInfoButton()',
            'updateElliotInfoModeButton': 'void updateElliotInfoModeButton()',
            'updateElliotVerticalFitButton': 'void updateElliotVerticalFitButton()',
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
 void Draw(){updateElliotInfoButton();updateElliotInfoModeButton();updateElliotVerticalFitButton();}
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
   test.buttonAppearanceReady[0]=false;failProperty=property;test.updateElliotInfoButton();Check(!test.buttonAppearanceReady[0],"failed update not cached");
   failProperty=-1;Reset();test.updateElliotInfoButton();Check(writes==4 && test.buttonAppearanceReady[0],"all appearance retried");
   Reset();test.updateElliotInfoButton();Check(writes==1,"successful retry cached");
  }
  objects.Remove("Info");Reset();test.updateElliotInfoButton();Check(writes==0 && !test.buttonAppearanceReady[0],"missing button invalidates cache");
  objects.Add("Info");test.updateElliotInfoButton();Check(writes==4,"replacement gets full appearance");
  Array.Clear(test.buttonAppearanceReady,0,3);Reset();test.Draw();Check(writes==12,"reinitialization resends appearance");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture, '[Fixture]::Run()'))
        for index, name in enumerate(('createElliotInfoButton', 'createElliotInfoModeButton', 'createElliotVerticalFitButton')):
            create = method(source, name)
            self.assertLess(create.index(f'this.buttonAppearanceReady[{index}] = false;'), create.index('ObjectCreate('))
        self.assertIn('ArrayInitialize(this.buttonAppearanceReady, false);', method(source, 'destroy'))


if __name__ == '__main__':
    unittest.main()
