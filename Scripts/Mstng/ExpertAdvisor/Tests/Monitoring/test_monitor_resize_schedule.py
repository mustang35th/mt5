"""Exercise actual Monitor event routing, timer fallback and shared scheduling."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import ROOT, method, run_csharp
from Timing.test_elliot_chart_redraw_schedule import schedule_fixture

CONTROLLER = ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor/ZigZagElliotMonitorController.mqh'


def fixture():
    source = CONTROLLER.read_text(encoding='utf-8-sig')
    events = (CONTROLLER.parent / 'Chart/ZigZagElliotMonitorChartEvent.mqh').read_text(encoding='utf-8-sig')
    methods = ''.join(f'const int {name}={value};\n' for name, value in
                      re.findall(r'(ZIGZAG_MONITOR_ACTION_\w+) = (\d+)', events))
    resolve = method(events.replace('ZigZagElliotMonitorChartAction resolve(', 'int resolve('), 'resolve')
    resolve = resolve.replace('fromObjectName, sortChanged, targetChanged, fromSelectedTarget)',
                              'fromObjectName, ref sortChanged, ref targetChanged, ref fromSelectedTarget)')
    methods += ('static int resolve(View fromView,int fromId,string fromObjectName,long fromLongParam,'
                'double fromDoubleParam,ref int fromSelectedTarget){' + resolve + '}\n')
    for name, signature in {
        'startTimer': 'bool startTimer()',
        'onTimer': 'void onTimer()',
        'requestLayoutUpdate': 'void requestLayoutUpdate()',
        'toggleControl': 'void toggleControl(int fromAction,string fromObjectName)',
        'handleChartEvent': 'void handleChartEvent(int fromId,string fromObjectName,long fromLongParam=0,double fromDoubleParam=0)',
    }.items():
        body = method(source, name).replace('ENUM_ZIGZAG_MONITOR_TARGET', 'int')
        body = body.replace('ZigZagElliotMonitorChartAction', 'int').replace('ZigZagElliotMonitorChartEvent::resolve', 'resolve')
        body = body.replace('fromDoubleParam, selectedTarget)', 'fromDoubleParam, ref selectedTarget)')
        body = body.replace('__FUNCTION__', '"test"')
        methods += 'public ' + signature + '{' + body + '}\n'
    shutdown = method(source, 'destroy').split('this.view.destroy();')[0]
    return r'''
using System;
using System.Collections.Generic;
''' + schedule_fixture() + r'''
public class Api {
 public const int CHARTEVENT_CHART_CHANGE=1,CHARTEVENT_OBJECT_CLICK=2,OBJPROP_STATE=3;
 public static ulong now;public static int size;
 public static bool fastSuccess=true,slowSuccess=true;public static int fastCalls,slowCalls;
 public static ulong GetTickCount64(){return now;}
 public static bool EventSetMillisecondTimer(int delay){if(delay!=100)throw new Exception("fast interval");fastCalls++;return fastSuccess;}
 public static bool EventSetTimer(int delay){if(delay!=1)throw new Exception("fallback interval");slowCalls++;return slowSuccess;}
 public static void ObjectSetInteger(long chart,string name,int property,bool value){}
}
public class Config {public int targetMode;}
public class Logger {public void error(string name,string text){}}
public class View : Api {
 public int events;public bool consume,sort,target;
 public bool handleControlEvent(int id,long value,double value2,string name,ref bool sorted,ref bool targeted,ref int selected){events++;sorted=sort;targeted=target;return consume;}
 public string getMonitorButtonName(){return "Monitor";}public string getAutoButtonName(){return "Auto";}
 public bool handleViewClick(string name){return name=="View";}public bool handleSortClick(string name){return name=="Sort";}
}
public class Controller : Api {
 public bool initialized=true,executing,chartChangeBatchingEnabled,monitoring,autoOpen;
 public long chartId;public Config config=new Config();public View view=new View();public Logger logger=new Logger();
 public ElliotChartRedrawSchedule chartRedrawSchedule=new ElliotChartRedrawSchedule();
 public int draws,lastSize,scans,cycles,resets,manual,targets;public ulong slowWork;
 public List<int> sizes=new List<int>();
 public void updateView(bool refresh=true,bool force=true){draws++;lastSize=size;sizes.Add(size);if(refresh)scans++;}
 public void processNext(){cycles++;now+=slowWork;}
 public void resetBaselines(){resets++;}
 public void openManualChart(string name){manual++;}
 public bool applyTargetMode(int mode){targets++;return true;}
 public void Stop(){
''' + shutdown + '}' + methods + r'''
}
public class Fixture : Api {
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
 BODY
 return "OK";
 }
}
'''


class MonitorResizeScheduleTests(unittest.TestCase):
    def run_fixture(self, body):
        self.assertIn('OK', run_csharp(fixture().replace(' BODY', body), '[Fixture]::Run()'))

    def test_bursts_latest_size_cadence_and_immediate_controls(self):
        self.run_fixture(r'''
  now=1000;var test=new Controller();Check(test.startTimer(),"timer starts");
  now=1010;size=1200;test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");
  now=1040;size=900;test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");
  now=1100;size=600;test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");
  now=1109;test.onTimer();Check(test.draws==0 && test.cycles==0,"burst deferred");
  now=1110;test.onTimer();Check(test.draws==1 && test.lastSize==600 && test.scans==0,"latest size once without chart enumeration");
  now=1200;test.onTimer();Check(test.draws==1 && test.view.events==3,"idle no redraw and controls receive chart events");
  now=1250;test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");
  test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"Monitor");Check(test.monitoring && test.resets==1 && test.draws==2,"monitor button immediate while resize pending");
  test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"Auto");Check(test.autoOpen && test.draws==3,"auto button immediate");
  test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"View");test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"Sort");Check(test.draws==5,"view and sort immediate");
  test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"PAIR");Check(test.manual==1,"manual open immediate");
  test.view.consume=true;test.view.sort=true;test.handleChartEvent(99,"");Check(test.draws==6,"combo selection immediate");
  test.view.sort=false;test.view.target=true;test.handleChartEvent(99,"");Check(test.targets==1 && test.draws==7,"target selection immediate");
  test.view.target=false;test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"Monitor");
  test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"PAIR");
  Check(test.monitoring && test.manual==1 && test.draws==7,"consumed click cannot reach buttons");
  test.view.consume=false;test.handleChartEvent(CHARTEVENT_OBJECT_CLICK,"Monitor");
  Check(!test.monitoring && test.resets==1,"pause keeps baselines");
  now=0;test=new Controller();test.startTimer();
  for(ulong time=0;time<=3000;time+=10){now=time;size=(int)time;test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");if(time%100==0)test.onTimer();}
  // First paint at 100 ms, then every three 100 ms ticks through 2800 ms.
  Check(test.draws==10 && test.lastSize==2800 && test.cycles==3,"continuous resize follows the three-tick cadence and keeps one-second monitoring");
  now=3200;test.onTimer();Check(test.draws==11 && test.lastSize==3000,"last size flush without another change event");
  now=3999;test.onTimer();Check(test.cycles==3,"no premature monitoring");
  now=4000;test.slowWork=2500;test.onTimer();Check(test.cycles==4 && now==6500,"slow monitoring finishes once");
  test.slowWork=0;test.onTimer();Check(test.cycles==5,"late callback skips missed periods");
  test.onTimer();Check(test.cycles==5,"no catch-up burst");
  now=7000;test.onTimer();Check(test.cycles==6,"cadence preserved after delay");
  now=10;test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");now=5;test.onTimer();Check(!test.chartRedrawSchedule.isPending(),"clock rollback flushes pending resize");
  test.executing=true;int before=test.cycles;test.onTimer();Check(test.cycles==before,"reentry blocked");
''')

    def test_timer_fallback_and_lifecycle(self):
        self.run_fixture(r'''
  now=1000;var test=new Controller();Check(test.startTimer() && test.chartChangeBatchingEnabled && fastCalls==1 && slowCalls==0,"fast timer preferred");
  test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");test.Stop();
  Check(!test.chartChangeBatchingEnabled && !test.chartRedrawSchedule.isPending(),"shutdown discards requests");
  test.onTimer();Check(test.draws==0 && test.cycles==0,"no callbacks after shutdown");
  int calls=fastCalls;Check(!test.startTimer() && fastCalls==calls,"uninitialized cannot start timer");
  test.initialized=true;fastSuccess=false;
  Check(test.startTimer() && !test.chartChangeBatchingEnabled && slowCalls==1,"one-second fallback");
  test.handleChartEvent(CHARTEVENT_CHART_CHANGE,"");Check(test.draws==1,"fallback chart event immediate");
  test.onTimer();Check(test.cycles==1,"fallback timer monitors normally");
  slowSuccess=false;Check(!test.startTimer(),"both timers failed");
  fastSuccess=true;now=3000;Check(test.startTimer(),"restart");
  now=3999;test.onTimer();Check(test.cycles==1,"restart resets service phase");
  now=4000;test.onTimer();Check(test.cycles==2,"restart first second");
''')
        source = (ROOT / 'Indicators/ZigZagElliotMonitor.mq5').read_text(encoding='utf-8-sig')
        self.assertIn('monitorController.startTimer()', method(source, 'OnInit'))
        self.assertIn('monitorController.onTimer()', method(source, 'OnTimer'))
        self.assertIn('EventKillTimer();', method(source, 'OnDeinit'))


if __name__ == '__main__':
    unittest.main()
