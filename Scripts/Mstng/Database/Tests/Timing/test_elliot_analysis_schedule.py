"""Exercise production analysis cadence independently of chart-event cadence."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def resolve_update_intervals(code):
    """Read production constants while keeping the expected deadlines independent."""
    path = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Schedule/ZigZagElliotUpdateInterval.mqh'
    values = dict(re.findall(r'^const int (ZZE_\w+) = (\d+);', path.read_text(encoding='utf-8-sig'), re.M))
    return re.sub(r'\bZZE_\w+\b', lambda match: values[match[0]], code)


def analysis_schedule_fixture():
    source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Schedule/ElliotAnalysisSchedule.mqh').read_text(encoding='utf-8-sig')
    result = '''public class ElliotAnalysisSchedule {
 const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15;
 int intervalSeconds=30,liveSlot=-1;bool initialized,m1RetryPending;ulong lastAttemptTick;long lastM1Bar;
 static int StringLen(string value){return value.Length;}
 static int StringGetCharacter(string value,int index){return value[index];}
'''
    for name, signature in (
        ('reset', 'void reset(int fromInitialSeconds)'),
        ('setLiveSlot', 'void setLiveSlot(string fromTerminalPath,long fromChartId)'),
        ('getLiveSlot', 'int getLiveSlot()'),
        ('resolveLiveSlot', 'static int resolveLiveSlot(string fromTerminalPath,long fromChartId)'),
        ('prepare', 'void prepare(int fromTimeFrame)'),
        ('isDue', 'bool isDue(ulong fromNowTick)'),
        ('observeM1Bar', 'bool observeM1Bar(long fromBar)'),
        ('getRemainingMilliseconds', 'ulong getRemainingMilliseconds(ulong fromNowTick)'),
        ('getOverdueMilliseconds', 'long getOverdueMilliseconds(ulong fromNowTick)'),
        ('getAttemptIntervalMilliseconds', 'ulong getAttemptIntervalMilliseconds()'),
        ('recordAttempt', 'void recordAttempt(ulong fromNowTick)'),
        ('requestM1Retry', 'void requestM1Retry()'),
        ('getIntervalSeconds', 'int getIntervalSeconds()'),
        ('getLastAttemptTick', 'ulong getLastAttemptTick()'),
    ):
        result += 'public ' + signature + '{' + method(source, name) + '}\n'
    return resolve_update_intervals(result) + '}\n'


class AnalysisScheduleTests(unittest.TestCase):
    def test_first_attempt_boundaries_failed_attempt_and_reset(self):
        source = 'using System;\n' + analysis_schedule_fixture() + '''
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var schedule=new ElliotAnalysisSchedule();
  Check(schedule.getIntervalSeconds()==30 && schedule.isDue(10),"tester initial interval and first attempt");
  int[] frames={1,5,15,60,240};int[] seconds={15,20,25,30,30};
  for(int i=0;i<frames.Length;i++){
   schedule.reset(1);Check(schedule.getIntervalSeconds()==1,"live pre-timer interval");
   schedule.prepare(frames[i]);Check(schedule.getIntervalSeconds()==seconds[i],"timeframe interval");
   schedule.prepare(1);Check(schedule.getIntervalSeconds()==seconds[i],"prepare only once");
   Check(schedule.isDue(1000),"first attempt");schedule.recordAttempt(1000);
   ulong due=1000+(ulong)seconds[i]*1000;
   Check(!schedule.isDue(due-1) && schedule.isDue(due),"exact deadline");
   schedule.recordAttempt(due);Check(!schedule.isDue(due+1),"failed attempt also consumes cadence");
   Check(schedule.getLastAttemptTick()==due,"diagnostic origin");
   Check(schedule.isDue(1),"clock rollback releases the next attempt");
  }
  schedule.reset(1);schedule.prepare(1);schedule.setLiveSlot("terminal",17);
  schedule.recordAttempt(2501);schedule.requestM1Retry();
  Check(schedule.getIntervalSeconds()==5,"retry interval for diagnostics");
  Check(schedule.getOverdueMilliseconds(7501)==0 && schedule.getOverdueMilliseconds(8101)==600,"retry deadline");
  Check(!schedule.isDue(7500) && schedule.isDue(7501),"M1 retry never rounded down to chart slot");
  schedule.recordAttempt(7501);schedule.requestM1Retry();
  Check(!schedule.isDue(12500) && schedule.isDue(12501),"repeat while waiting");
  schedule.recordAttempt(12501);
  Check(schedule.getIntervalSeconds()==15,"ordinary interval after retry starts");
  Check(!schedule.isDue(17501) && schedule.isDue(27501),"normal cadence restored");
  schedule.requestM1Retry();schedule.reset(1);schedule.prepare(5);schedule.recordAttempt(1000);
  Check(!schedule.isDue(6000),"reset cancels pending retry");
  Check(schedule.getOverdueMilliseconds(1)==-1,"rollback delay unknown");
  schedule.reset(30);Check(schedule.getOverdueMilliseconds(100)==-1,"no prior attempt");
  schedule.reset(30);Check(schedule.isDue(1) && schedule.getLastAttemptTick()==0,"reset releases previous attempt");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_first_m1_bar_and_remaining_time_follow_slot_and_retry(self):
        source = 'using System;\n' + analysis_schedule_fixture() + '''
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Run(){
  var schedule=new ElliotAnalysisSchedule();
  schedule.reset(1);schedule.prepare(1);schedule.setLiveSlot("",2);
  Check(schedule.getRemainingMilliseconds(12000)==0,"first attempt already due");
  Check(!schedule.observeM1Bar(0) && schedule.observeM1Bar(120),"first valid bar");
  Check(!schedule.observeM1Bar(120) && !schedule.observeM1Bar(60) && schedule.observeM1Bar(180),"new bars only");
  schedule.recordAttempt(13700);
  Check(schedule.getRemainingMilliseconds(14000)==13000,"next chart slot is at 27000");
  Check(schedule.getRemainingMilliseconds(26999)==1 && schedule.getRemainingMilliseconds(27000)==0,"slot boundary");
  Check(schedule.getRemainingMilliseconds(13000)==0 && schedule.getRemainingMilliseconds(28000)==0,"rollback and overdue");
  schedule.requestM1Retry();
  Check(schedule.getRemainingMilliseconds(14000)==4700 && schedule.getIntervalSeconds()==5,"retry not consumed");
  schedule.reset(1);Check(schedule.observeM1Bar(120),"new session");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_live_slots_cadence_late_attempt_and_terminal_distribution(self):
        source = 'using System;\n' + analysis_schedule_fixture() + '''
public class Fixture {
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 static ulong Next(ElliotAnalysisSchedule schedule,ulong start){
  schedule.recordAttempt(start);
  for(ulong tick=start+1000;tick<=start+30000;tick+=1000){
   if(schedule.isDue(tick))return tick;
  }
  throw new Exception("longer than nominal interval");
 }
 public static string Run(){
  var schedule=new ElliotAnalysisSchedule();
  foreach(int frame in new[]{1,5,15,16385,16388,16408}){
   for(int slot=0;slot<5;slot++){
    schedule.reset(1);schedule.setLiveSlot("",slot);schedule.prepare(frame);
    ulong interval=(ulong)schedule.getIntervalSeconds()*1000;
    ulong first=54321;
    Check(schedule.isDue(first),"initial analysis must not wait for slot");
    schedule.recordAttempt(first);
    ulong deadline=50000+(ulong)slot*1000+interval;
    Check(schedule.getOverdueMilliseconds(deadline-1)==0 && schedule.getOverdueMilliseconds(deadline+321)==321,
          "delay uses assigned slot without consuming it");
    Check(!schedule.isDue(deadline-1) && schedule.isDue(deadline),"phase boundary");
    Check(schedule.getLastAttemptTick()==first,"actual attempt tick retained");
    Check(Next(schedule,deadline)==deadline+interval,"nominal interval after alignment");
    ulong late=deadline+interval*4+4900;
    Check(schedule.isDue(late),"late update");
    schedule.recordAttempt(late);
    Check(!schedule.isDue(late+1) && !schedule.isDue(late+interval-4901),"no catch-up burst");
    Check(schedule.isDue(late+interval-4900),"slot restored after delay");
    Check(schedule.isDue(1),"clock rollback");
    schedule.reset(30);schedule.prepare(frame);
    Check(Next(schedule,first)==first+interval,"reset clears live slot");
   }
  }
  var terminals=new bool[5];var charts=new bool[5];
  for(int i=0;i<50;i++){
   schedule.reset(1);schedule.prepare(5);schedule.setLiveSlot("terminal-"+i,4001);
   ulong next=Next(schedule,1000);terminals[next/1000%5]=true;
   schedule.setLiveSlot("terminal-"+i,4001);
   Check(Next(schedule,1000)==next,"repeatable for same chart");
   schedule.setLiveSlot("terminal-0",4001+i);
   charts[Next(schedule,1000)/1000%5]=true;
  }
  Check(Array.TrueForAll(terminals,v=>v) && Array.TrueForAll(charts,v=>v),"all five slots used");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
