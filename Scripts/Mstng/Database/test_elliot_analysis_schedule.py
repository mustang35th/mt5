"""Exercise production analysis cadence independently of chart-event cadence."""
import unittest

from test_m5_observation_history_reader import ROOT, method, run_csharp


def analysis_schedule_fixture():
    source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliot/ElliotAnalysisSchedule.mqh').read_text(encoding='utf-8-sig')
    result = '''public class ElliotAnalysisSchedule {
 const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15;
 int intervalSeconds=30;bool initialized;ulong lastAttemptTick;
'''
    for name, signature in (
        ('reset', 'void reset(int fromInitialSeconds)'),
        ('prepare', 'void prepare(int fromTimeFrame)'),
        ('isDue', 'bool isDue(ulong fromNowTick)'),
        ('recordAttempt', 'void recordAttempt(ulong fromNowTick)'),
        ('getIntervalSeconds', 'int getIntervalSeconds()'),
        ('getLastAttemptTick', 'ulong getLastAttemptTick()'),
    ):
        result += 'public ' + signature + '{' + method(source, name) + '}\n'
    return result + '}\n'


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
   Check(schedule.isDue(1),"unsigned rollback behavior preserved");
  }
  schedule.reset(30);Check(schedule.isDue(1) && schedule.getLastAttemptTick()==0,"reset releases previous attempt");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
