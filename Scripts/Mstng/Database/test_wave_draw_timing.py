"""Verify that WaveDrawDetail belongs to the same call as the reported maximum."""
import re
import unittest

from test_m5_observation_history_reader import method, run_csharp
from test_zigzag_elliot_diagnostics import DIRECTORY, csharp_class
from test_zigzag_elliot_event_timing import API


DRAW = DIRECTORY.parents[1] / 'Draw'
STATS = DIRECTORY.parents[1] / 'Common/SlowOperationTimingStats.mqh'
TIMING = DRAW / 'WaveDrawTiming.mqh'


def timing_fixture(path, name, enum):
    source = path.read_text(encoding='utf-8-sig')
    values = re.search(r'enum ' + enum + r'\s*\{([^}]+)\}', source)[1].split(',')
    constants = ','.join(f'{key.strip()}={index}' for index, key in enumerate(values))
    body = csharp_class(path, name).replace(enum, 'int')
    body = re.sub(r'ulong (\w+)\[(\w+)\];', r'ulong[] \1=new ulong[\2];', body)
    body = body.replace('static void mark(WaveDrawTiming *', 'public static void mark(WaveDrawTiming ')
    return ' public const int ' + constants + ';\n', body.replace('NULL', 'null')


class WaveDrawTimingTests(unittest.TestCase):
    def test_peak_threshold_throttle_and_reset(self):
        phases, draw = timing_fixture(TIMING, 'WaveDrawTiming', 'WaveDrawPhase')
        stages, stats = timing_fixture(STATS, 'SlowOperationTimingStats', 'SlowOperationTimingStage')
        api = API.replace('public static ulong clock;', phases + stages + '''
 public static ulong clock,tick,reads;
 public static ulong GetTickCount64(){return tick;}
''').replace('return clock;', 'reads++;return clock;')
        source = api + draw + stats + r'''
public class Fixture : Api {
 WaveDrawTiming timing=new WaveDrawTiming();
 SlowOperationTimingStats stats=new SlowOperationTimingStats();
 void Draw(bool analysis,ulong duration){
  timing.begin(analysis);
  if(analysis){clock+=100000;WaveDrawTiming.mark(timing,waveDrawFit);}
  clock+=duration-(analysis?100000UL:0UL)-10000;
  WaveDrawTiming.mark(timing,waveDrawZigZag);
  clock+=10000;WaveDrawTiming.mark(timing,waveDrawView);
  Check(timing.total()==duration,"wrong total");
  if(stats.record(stageWaveDraw,timing.total()))timing.keepPeak();
 }
 public string Run(){
  WaveDrawTiming.mark(null,waveDrawCleanup);Check(reads==0,"disabled clock");
  Draw(true,999999);Check(!stats.isLogDue(0) && timing.takeLog()=="","fast draw");
  Draw(true,1000000);
  Check(stats.takeLog(0).Contains("WaveDraw(count=1 maxMs=1000.0 ageMs=0)"),"threshold");
  string text=timing.takeLog();
  Check(text.Contains("path=analysis fitMs=100.0") && text.Contains("zigzagMs=890.0"),"analysis details");
  stats.markLogCompleted(10);
  tick=20;Draw(true,1300000);
  tick=30;Draw(false,1600000);
  tick=40;Draw(true,1600000);Draw(true,1200000);Draw(true,100000);
  Check(!stats.isLogDue(60009),"too early");
  Check(stats.takeLog(60010).Contains("WaveDraw(count=4 maxMs=1600.0 ageMs=59980)"),"peak timestamp");
  text=timing.takeLog();
  Check(text.Contains("path=redraw fitMs=0.0") && text.Contains("zigzagMs=1590.0") &&
        text.EndsWith("viewMs=10.0)"),"first maximum retained, no prior FIT");
  Check(timing.takeLog()=="","duplicate details");
  Draw(true,2000000);timing.reset();stats.reset();
  Check(timing.takeLog()=="" && !stats.isLogDue(70000),"pending data after reset");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(source, '(New-Object Fixture).Run()'))

    def test_production_phase_boundaries_and_flush(self):
        controller = (DIRECTORY / 'ElliotChartController.mqh').read_text(encoding='utf-8-sig')
        draw = method((DRAW / 'Draw.mqh').read_text(encoding='utf-8-sig'), 'drawAll')
        self.assertIn('this.redraw(fromElliotAll, true)', method(controller, 'drawAll'))
        redraw = method(controller, 'redraw')
        self.assertIn('if (this.slowTimingEnabled)', redraw)
        self.assertIn('this.slowOperationTimes.record(stageWaveDraw, timing.total())', redraw)
        self.assertIn('this.waveDrawTiming.takeLog()', method(controller, 'flushSlowOperationDiagnostics'))
        phases = re.findall(r'WaveDrawTiming::mark\(\w+, waveDraw(\w+)\)', redraw.replace('this.draw.drawAll(', draw))
        self.assertEqual(phases, ['Fit', 'Cleanup', 'Round', 'ZigZag', 'Elliot', 'Horizontal', 'Fe',
                                  'Apply', 'Today', 'Clock', 'BidAsk', 'Background', 'View'])


if __name__ == '__main__':
    unittest.main()
