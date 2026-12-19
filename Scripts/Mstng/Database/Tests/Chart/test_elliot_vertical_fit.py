"""Exercise the production vertical-fit lifecycle with chart and price-axis stubs."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


def fit_fixture():
    source = (DIRECTORY / 'Chart/ElliotVerticalFitController.mqh').read_text(encoding='utf-8-sig')
    body = source[source.index('class ElliotVerticalFitController'):source.rindex('};')]
    body = body.replace('class ElliotVerticalFitController {', 'public class ElliotVerticalFitController : Api {')
    body = body.replace('public:', '').replace('private:', '').replace('NULL', 'null').replace('::', '.')
    body = body.replace('~ElliotVerticalFitController()', 'void Dispose()')
    body = re.sub(r'^    (?=(?:bool |void |ElliotVerticalFitController\())', '    public ', body, flags=re.M)
    body = body.replace('const int', 'int').replace('delete this.fit;', 'this.fit.release();')
    body = re.sub(r'(ElliotAll|DrawElliotVerticalFit|DrawElliotButtons|Logger) [*&]', r'\1 ', body)
    body = body.replace('const string fromMethod', 'string fromMethod')
    body = body.replace('bool &fromButtonState', 'ref bool fromButtonState')
    body = body.replace('__FUNCTION__, buttonState))', '__FUNCTION__, ref buttonState))')
    body = body.replace('buttonStateValue))', 'ref buttonStateValue))')
    body = body.replace('(bool)buttonStateValue', 'buttonStateValue != 0').replace('(string)', '')
    return body + '}\n'


class VerticalFitTests(unittest.TestCase):
    def test_button_sync_initial_retry_and_restoration(self):
        chart = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Api {
 public static bool tester,visual,button,missing,failRead;
 public const int MQL_VISUAL_MODE=1,OBJPROP_STATE=2;
 public const string __FUNCTION__="fit";
 public static int ObjectFind(int chart,string name){if(missing)return -1;return 0;}
 public static bool ObjectGetInteger(int chart,string name,int prop,int index,ref long value){
  if(failRead)return false;value=Convert.ToInt64(button);return true;
 }
 public static bool MQLInfoInteger(int field){return visual;}
 public static void ResetLastError(){}
 public static int GetLastError(){return 1;}
 public static string StringFormat(string format,params object[] args){return format;}
 public static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
}
public class Util:Api {public static bool isStrategyTester(){return tester;}}
public class ElliotAll {public bool isAnalysisSucceeded;}
public class Logger {
 public int errors;
 public void error(string method,string text){errors++;}
 public void debug(string method,string text){}
 public void info(string method,string text){}
}
public class DrawElliotButtons:Api {
 public string getElliotVerticalFitButtonName(){return "Fit";}
 public void updateElliotVerticalFitButton(bool value){button=value;}
}
public class DrawElliotVerticalFit:Api {
 public static DrawElliotVerticalFit latest;
 public bool enabled,clamp,failEnable,failRestore,changed;
 public int count,forced,views,attempts,restores,releases;
 public DrawElliotVerticalFit(bool mode,int frames){latest=this;clamp=mode;count=frames;}
 public bool isEnabled(){return enabled;}
 public bool enable(ElliotAll data){attempts++;if(failEnable)return false;enabled=true;return true;}
 public bool restore(){restores++;if(failRestore)return false;enabled=false;return true;}
 public void release(){releases++;}
 public bool update(ElliotAll data,bool force){if(force){forced++;}else{views++;}return enabled && changed;}
}
''' + fit_fixture() + r'''
public class Chart:Api {
 ElliotVerticalFitController verticalFit=new ElliotVerticalFitController();
 Logger logger=new Logger();DrawElliotButtons buttons=new DrawElliotButtons();
 int redraws;void redraw(ElliotAll data){redraws++;}
'''
        for name in ('updateIdle', 'syncVerticalFitButtonState'):
            fixture += 'bool ' + name + '(ElliotAll fromElliotAll){' + method(chart, name) + '}\n'
        fixture += r'''
 public string Run(){
  var data=new ElliotAll();
  Check(!updateIdle(data) && !syncVerticalFitButtonState(data),"before initialization");
  Check(verticalFit.initialize(3),"initialize");
  var fit=DrawElliotVerticalFit.latest;
  Check(!fit.clamp && fit.count==3 && !verticalFit.isEnabled(),"chart options");
  verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(fit.forced==1 && fit.attempts==0,"incomplete analysis");
  data.isAnalysisSucceeded=true;fit.failEnable=true;
  verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(fit.attempts==1 && !button && !verticalFit.updateView(data) && fit.attempts==1,"view does not retry initial fit");
  fit.failEnable=false;
  Check(updateIdle(data) && fit.attempts==2 && button && redraws==1 && fit.views==1,"retry once on idle");
  Check(!updateIdle(data) && !syncVerticalFitButtonState(data) && redraws==1,"unchanged view and button");
  fit.changed=true;
  Check(updateIdle(data) && redraws==2 && !verticalFit.isLabelClampEnabled(),"view change on live chart");
  button=false;missing=true;
  Check(!syncVerticalFitButtonState(data) && logger.errors==0 && fit.enabled && redraws==2,"missing button");
  missing=false;failRead=true;Check(!syncVerticalFitButtonState(data) && logger.errors==1 && fit.enabled && redraws==2,"read error");
  failRead=false;fit.failRestore=true;
  Check(!syncVerticalFitButtonState(data) && button && redraws==2,"failed restore resets button");
  fit.failRestore=false;button=false;
  Check(syncVerticalFitButtonState(data) && !button && redraws==3,"manual disable");
  verticalFit.updateAfterAnalysis(data,buttons,logger);
  Check(!updateIdle(data) && fit.attempts==2 && fit.forced==3 && !button,"manual disable retained");
  fit.failEnable=true;button=true;
  Check(!syncVerticalFitButtonState(data) && !button && redraws==3,"failed enable resets button");
  fit.failEnable=false;button=true;
  Check(syncVerticalFitButtonState(data) && redraws==4,"manual enable");
  tester=true;visual=true;verticalFit.initialize(2);
  Check(fit.restores==3 && fit.releases==1 && !fit.enabled,"reinitialization restores scale");
  fit=DrawElliotVerticalFit.latest;
  Check(fit.clamp && !verticalFit.isLabelClampEnabled(),"visual tester starts disabled");
  Check(updateIdle(data) && verticalFit.isLabelClampEnabled(),"visual label clamp");
  verticalFit.destroy();verticalFit.destroy();verticalFit.Dispose();
  Check(fit.restores==1 && fit.releases==1 && !verticalFit.isEnabled(),"idempotent cleanup");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Chart).Run()'))

    def test_chart_routes_fit_before_wave_drawing_and_button_cleanup(self):
        source = (DIRECTORY / 'Chart/ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        redraw = method(source, 'redraw')
        self.assertLess(redraw.index('this.verticalFit.updateAfterAnalysis('), redraw.index('waveDrawFit'))
        self.assertLess(redraw.index('waveDrawFit'), redraw.index('this.displaySettings.buildDrawOptions(options, this.panelDisplay,'))
        self.assertLess(redraw.index('this.verticalFit.isLabelClampEnabled()'), redraw.index('this.draw.drawAll('))
        settings = (DIRECTORY / 'Chart/ElliotChartDisplaySettings.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('fromOptions.clampVertical = fromClampVertical;', method(settings, 'buildDrawOptions'))
        self.assertIn('this.verticalFit.updateView(fromElliotAll)', method(source, 'onChartChange'))
        self.assertIn('this.syncVerticalFitButtonState(fromElliotAll)', method(source, 'onObjectClick'))
        destroy = method(source, 'destroy')
        self.assertLess(destroy.index('this.verticalFit.destroy()'), destroy.index('this.buttons.clear()'))


if __name__ == '__main__':
    unittest.main()
