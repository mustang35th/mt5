"""Exercise the production scan cursor and stopping rules with a controlled clock."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_elliot_panel import syntax
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def scan_cycle_fixture():
    source = (ROOT / 'Include/Mstng/Indicator/ZigZagElliotMonitor/Scan/ZigZagElliotMonitorScanCycle.mqh').read_text(encoding='utf-8-sig')
    # Expose fields only in this adapter so integration tests can inspect the cursor.
    result = 'public class ZigZagElliotMonitorScanCycle:Api {\n'
    result += ''.join('public '+kind+' '+name+';\n'
                      for kind, name in re.findall(r'^    (int|ulong|bool) (\w+);', source, re.M))
    result += 'public ZigZagElliotMonitorScanCycle(){'+syntax(method(source, 'ZigZagElliotMonitorScanCycle'))+'}\n'
    for match in re.finditer(r'^    (void|int) (\w+)\(([^)]*)\)\s*\{', source, re.M):
        result += 'public '+syntax(match[0].strip())+syntax(method(source, match[2]))+'}\n'
    return result+'}\n'


class MonitorScanCycleTests(unittest.TestCase):
    def test_boundaries_resume_completion_and_reset(self):
        source = r'''
using System;
public class Api {public static ulong now;public static ulong GetTickCount64(){return now;}}
'''+scan_cycle_fixture()+r'''
public class Fixture:Api {
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static string Run(){
  var cycle=new ZigZagElliotMonitorScanCycle();
  Check(cycle.takeNext()==-1,"no cycle before begin");
  cycle.begin(3,1000);now=1200;
  Check(cycle.takeNext()==0,"first item allowed even if preparation used budget");
  Check(cycle.takeNext()==-1 && cycle.nextIndex==1,"expired cycle preserves resume position");
  cycle.begin(3,2000);now=2149;
  Check(cycle.takeNext()==1 && cycle.takeNext()==2,"149ms allows more work and wrap");
  now=2150;Check(cycle.takeNext()==-1 && cycle.nextIndex==0,"150ms boundary stops before next item");
  cycle.begin(3,3000);now=3000;
  Check(cycle.takeNext()==0,"resume after boundary");cycle.finishEvaluation(false);
  Check(cycle.takeNext()==1,"light work continues");cycle.finishEvaluation(true);cycle.finishEvaluation(false);
  Check(cycle.takeNext()==-1 && cycle.nextIndex==2,"analysis ends cycle without moving cursor again");
  cycle.begin(3,3000);
  Check(cycle.takeNext()==2 && cycle.takeNext()==0 && cycle.takeNext()==1 && cycle.takeNext()==-1,"one full round from resume position");
  cycle.begin(0,3000);Check(cycle.takeNext()==-1 && cycle.nextIndex==2,"empty cycle leaves cursor");
  cycle.begin(-1,3000);Check(cycle.takeNext()==-1,"invalid count safe");
  cycle.reset();Check(cycle.nextIndex==0 && cycle.takeNext()==-1,"reset clears active cycle and cursor");
  cycle.begin(1,3000);Check(cycle.takeNext()==0 && cycle.takeNext()==-1,"single symbol at most once");
  var other=new ZigZagElliotMonitorScanCycle();other.begin(2,3000);
  Check(other.takeNext()==0 && cycle.takeNext()==-1,"independent controller cycles");
  return "PASS scan cycle";
 }
}
'''
        self.assertIn('PASS scan cycle', run_csharp(source, '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
