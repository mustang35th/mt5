"""Execute redraw scheduling and event routing with a controllable monotonic clock."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class ScrollScheduleTests(unittest.TestCase):
    def test_bursts_continuous_scroll_final_frame_reload_and_tester(self):
        schedule = (ROOT / 'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGapSchedule.mqh').read_text(encoding='utf-8-sig')
        indicator = (ROOT / 'Indicators/CurrencyStrengthRankDeltaHistory.mq5').read_text(encoding='utf-8-sig')
        source = r'''
using System;
public class Api {
 public const int CHARTEVENT_OBJECT_CLICK=1,CHARTEVENT_CHART_CHANGE=2;
 public static ulong now;public static ulong GetTickCount64(){return now;}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Schedule : Api {
 bool pending;ulong pendingSince,lastCheck;
'''
        for name, signature in [('reset', 'void reset(ulong fromNow)'), ('request', 'void request(ulong fromNow)'),
                                ('isPending', 'bool isPending()'), ('takeDue', 'bool takeDue(ulong fromNow)')]:
            source += 'public ' + signature + '{' + method(schedule, name) + '}\n'
        source += r'''}
public class Panel {public bool handleReloadClick(string name){return name=="reload";}}
public class Controller : Api {
 public bool gIsTester;public Schedule gDrawSchedule=new Schedule();public Panel gPanel=new Panel();
 public int draws,reloads,currentPosition,lastDrawPosition,currentData,lastDrawData;public bool checkViewport;
 void reloadHistory(){reloads++;currentData++;}
 void checkRankLabelObjects(){}
 void drawDisplay(bool check){draws++;lastDrawPosition=currentPosition;lastDrawData=currentData;checkViewport=check;}
'''
        source += 'public void OnTimer(){' + method(indicator, 'OnTimer') + '}\n'
        source += 'public void OnChartEvent(int fromEventId,long fromLongValue,double fromDoubleValue,string fromStringValue){' + method(indicator, 'OnChartEvent').replace('NULL', 'null') + '}\n'
        # Run the actual drawing gate after data updates in OnCalculate.
        gate = method(indicator, 'OnCalculate')
        gate = gate[gate.index('    if (gIsTester || !gDrawSchedule.isPending())'):gate.index('    return ratesTotal;')]
        source += 'public void Tick(){currentData++;' + gate + '}\n'
        source += r'''}
public class Fixture : Api {
 static void Scroll(Controller value,int position){value.currentPosition=position;value.OnChartEvent(CHARTEVENT_CHART_CHANGE,0,0,"");}
 public static string Run(){
  var item=new Controller();item.gDrawSchedule.reset(0);now=0;item.Tick();Check(item.draws==1 && !item.checkViewport,"ordinary calculate draws immediately");
  now=1;Scroll(item,1);now=40;Scroll(item,2);now=90;Scroll(item,3);item.Tick();Check(item.draws==1 && item.currentData==2,"tick updates data while pending but does not bypass batch");
  now=100;item.OnTimer();Check(item.draws==1,"waits for first request deadline");now=200;item.OnTimer();
  Check(item.draws==2 && item.lastDrawPosition==3 && item.lastDrawData==2 && item.checkViewport && !item.gDrawSchedule.isPending(),"one draw uses latest position and data without another tick");
  item.OnTimer();Check(item.draws==2,"consumed batch cannot duplicate");
  int before=item.draws;for(int i=201;i<=1200;i++){now=(ulong)i;Scroll(item,i);if(i%100==0)item.OnTimer();}
  Check(item.draws>before && item.draws-before<=10,"continuous requests do not starve periodic drawing");
  now=1201;Scroll(item,9999);now=1400;item.OnTimer();Check(item.lastDrawPosition==9999 && !item.gDrawSchedule.isPending(),"last scroll state eventually drawn");
  before=item.draws;for(int i=1500;i<11400;i+=100){now=(ulong)i;item.OnTimer();}Check(item.draws==before,"idle timer does no viewport work before ten seconds");
  now=11400;item.OnTimer();Check(item.draws==before+1,"ten-second object recovery retained");
  now=11401;Scroll(item,8);before=item.draws;item.OnChartEvent(CHARTEVENT_OBJECT_CLICK,0,0,"reload");
  Check(item.reloads==1 && item.draws==before+1 && !item.gDrawSchedule.isPending(),"manual reload immediately draws and cancels pending batch");
  now=11600;item.OnTimer();Check(item.draws==before+1,"reload not followed by redundant pending draw");
  item.OnChartEvent(99,0,0,"");item.OnChartEvent(CHARTEVENT_OBJECT_CLICK,0,0,"unrelated");Check(!item.gDrawSchedule.isPending() && item.draws==before+1,"unrelated events ignored");
  var tester=new Controller{gIsTester=true};Scroll(tester,7);tester.Tick();tester.OnTimer();Check(tester.draws==2 && !tester.gDrawSchedule.isPending(),"tester uses immediate draw and no timer work");
  var clock=new Schedule();clock.reset(1000);Check(clock.takeDue(900),"clock rollback prompts check");clock.request(950);Check(clock.takeDue(900),"pending clock rollback cannot remain blocked");
  clock.request(1000);clock.request(900);Check(!clock.takeDue(999) && clock.takeDue(1000),"request timestamp rollback restarts bounded delay");
  clock.request(1100);clock.reset(0);Check(!clock.isPending() && !clock.takeDue(0),"shutdown/reset removes pending state");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_timer_does_not_query_db_and_tester_does_not_install_it(self):
        code = (ROOT / 'Indicators/CurrencyStrengthRankDeltaHistory.mq5').read_text(encoding='utf-8-sig')
        self.assertIn('!gIsTester && !EventSetMillisecondTimer(100)', method(code, 'OnInit'))
        self.assertIn('EventKillTimer()', method(code, 'OnDeinit'))
        timer = method(code, 'OnTimer')
        self.assertNotIn('refreshHistory(', timer)
        self.assertNotIn('reloadHistory(', timer)
        self.assertLess(timer.index('takeDue('), timer.index('drawDisplay('))
        calculate = method(code, 'OnCalculate')
        self.assertLess(calculate.index('updateBuffers('), calculate.index('gDrawSchedule.isPending()'))


if __name__ == '__main__':
    unittest.main()
