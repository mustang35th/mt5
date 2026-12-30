"""Run production auxiliary scheduling with a monotonic-clock substitute."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, draw_sync_policy_fixture, method, run_csharp


def schedule_class():
    path = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Schedule/AuxiliaryUpdateSchedule.mqh'
    source = path.read_text(encoding='utf-8-sig')
    body = re.sub(r'\bconst\s+', '', method(source, 'isDue'))
    body = body.replace('DrawSyncPolicy::', 'DrawSyncPolicy.')
    phase = method(source, 'isPhaseDue')
    return (draw_sync_policy_fixture() + 'public class AuxiliaryUpdateSchedule { public static bool isDue('
            'ulong fromNowTick,ulong fromLastTick,ulong fromInterval,long fromChartId,'
            'int fromTaskIndex,bool fromTester){' + body + '} '
            'public static bool isPhaseDue(ulong fromNowTick,ulong fromLastTick,ulong fromInterval,'
            'ulong fromPhase,bool fromTester){' + phase + '} }\n')


class AuxiliaryScheduleTests(unittest.TestCase):
    def test_distribution_boundaries_late_events_and_tester_compatibility(self):
        fixture = 'using System;using System.Collections.Generic;\n' + schedule_class() + r'''
public class Fixture {
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static string Run(){
  foreach(ulong interval in new ulong[]{10000,15000,60000}){
   var slots=new HashSet<ulong>();
   for(long chart=100000;chart<100018;chart++){
    ulong last=1000,next=last;
    while(!AuxiliaryUpdateSchedule.isDue(next,last,interval,chart,1,false))next++;
    Check(next>last && next-last<=interval,"next frame within one interval");
    slots.Add(next/1000);
    Check(!AuxiliaryUpdateSchedule.isDue(next-1,last,interval,chart,1,false),"not early");
    Check(!AuxiliaryUpdateSchedule.isDue(next,next,interval,chart,1,false),"OnCalculate/OnTimer cannot duplicate");
    Check(!AuxiliaryUpdateSchedule.isDue(next+interval-1,next,interval,chart,1,false),"fixed interval after aligned frame");
    Check(AuxiliaryUpdateSchedule.isDue(next+interval,next,interval,chart,1,false),"next fixed frame");
    ulong late=next+interval*5+432;
    Check(AuxiliaryUpdateSchedule.isDue(late,next,interval,chart,1,false),"late events execute once");
    Check(!AuxiliaryUpdateSchedule.isDue(late,late,interval,chart,1,false),"no catch-up burst");
   }
   Check(slots.Count>=8,"18 adjacent chart IDs distributed across seconds");
   for(int task=1;task<=3;task++){
    Check(!AuxiliaryUpdateSchedule.isDue(interval+999,1000,interval,1,task,true),"tester not early");
    Check(AuxiliaryUpdateSchedule.isDue(interval+1000,1000,interval,1,task,true),"tester original elapsed interval");
   }
  }
  Check(AuxiliaryUpdateSchedule.isDue(1000,0,15000,1,1,false),"first display immediate");
  Check(AuxiliaryUpdateSchedule.isDue(999,1000,15000,1,1,false),"clock reset recovers");
  Check(!AuxiliaryUpdateSchedule.isDue(1000,0,0,1,1,false),"invalid interval rejected");
  var phases=new HashSet<ulong>();
  DrawSyncPolicy.setAnalysisSlot(2,5);
  for(int i=0;i<12;i++){
   DrawSyncPolicy.setDisplayShift("terminal-"+i,42);
   ulong shift=DrawSyncPolicy.getDisplayShift();
   phases.Add(shift/1000);
   DrawSyncPolicy.setDisplayShift("terminal-"+i,42);
   Check(shift==DrawSyncPolicy.getDisplayShift() && shift<30000,"stable phase");
   Check(DrawSyncPolicy.isLiveAnalysisSlot(2000) && !DrawSyncPolicy.isLiveAnalysisSlot(3000),"analysis slot");
   Check(DrawSyncPolicy.idleFitDue(7000,2000) && !DrawSyncPolicy.idleFitDue(2200,2000),"fit bounds");
   Check(!AuxiliaryUpdateSchedule.isDue(10999,1000,10000,42,1,true),"tester unchanged");
  }
  Check(phases.Count>=6,"terminal distribution");
  DrawSyncPolicy.setAnalysisSlot(-1,5);
  Check(DrawSyncPolicy.getDisplayShift()==0,"tester reset");
  Check(!DrawSyncPolicy.idleFitDue(19999,0,true,2) && DrawSyncPolicy.idleFitDue(20000,0,true,2),"idle backoff");
  Check(!DrawSyncPolicy.idleFitDue(29999,0,true,4) && DrawSyncPolicy.idleFitDue(30000,0,true,4),"idle cap");
  Check(!DrawSyncPolicy.idleFitDue(29999,0,true,1,false,true) && DrawSyncPolicy.idleFitDue(30000,0,true,1,false,true),"behind first check");
  Check(DrawSyncPolicy.idleFitDue(10000,0,true,1),"foreground unchanged");
  Check(!DrawSyncPolicy.idleFitDue(59999,0,true,2,false,true) && DrawSyncPolicy.idleFitDue(60000,0,true,2,false,true),"stable behind");
  Check(DrawSyncPolicy.idleFitDue(5000,0,false,4,false,true),"unstable behind");
  Check(!DrawSyncPolicy.idleFitDue(25000,0,true,0,true) && DrawSyncPolicy.idleFitDue(1,2,true,4),"minimized and clock rollback");
  return "PASS auxiliary schedule";
 }
}
'''
        self.assertIn('PASS auxiliary schedule', run_csharp(fixture, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
