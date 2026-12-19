"""独立タイマーの欠測、遅延照合、ログの追記読込を検証する。"""

import csv
from datetime import datetime
from pathlib import Path
import tempfile
import unittest

from CompareTimers import Comparison, Gap, classify, intersect, Stream
from RecordWindowsTimer import HEADER, record


class TimerTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.windows = self.root / 'windows-timer.csv'

    def test_timer_counts_delayed_wakeup_once(self):
        now = 0

        def sleep(seconds):
            nonlocal now
            self.assertAlmostEqual(seconds, 0.1)
            now += 5_000_000_000 if now == 0 else 100_000_000

        record(self.windows, 100, 6, lambda: now // 1_000_000, lambda: now, sleep)
        with self.windows.open(encoding='utf-8-sig') as file:
            rows = list(csv.DictReader(file))
        self.assertEqual([r['event'] for r in rows], ['START', 'GAP', 'WINDOW', 'WINDOW', 'STOP'])
        self.assertEqual(rows[1]['gapUs'], '5000000')
        self.assertEqual([r['calls'] for r in rows[2:4]], ['1', '10'])

    def test_chain_does_not_count_as_triple(self):
        first = Gap(0, 5000, '指標', '3')
        middle = Gap(4000, 9000, 'EA', '3')
        last = Gap(8000, 13000, 'Windows', '')
        self.assertEqual(classify([last, first, middle]), [(first, middle), (middle, last)])
        self.assertEqual(classify([first, last]), [(first,), (last,)])

    def test_missing_window_and_missing_gap(self):
        self.assertEqual(intersect([(2, 8)], [(1, 3), (5, 9)]), [(2, 3), (5, 8)])
        stream = Stream('EA')
        stream.add('WINDOW', dict(tickMs=8000, calls=1, meanUs=6000000, maxUs=6000000, gaps=1))
        self.assertEqual(stream.invalid, 1)
        self.assertFalse(stream.spans)

    def test_edge_match_is_not_a_single_gap(self):
        comparison = Comparison(42)
        comparison.start = datetime.now()
        comparison.origin = 0
        comparison.interval = '100'
        data = dict(tickMs=10000, calls=1, meanUs=10000000, maxUs=10000000,
                    gaps=1, handlerMaxUs=1, gapUs=10000000)
        for name in ('EA', '指標'):
            stream = comparison.streams[name]
            for event in ('GAP', 'WINDOW'):
                stream.add(event, data)
            for event in ('GAP', 'WINDOW'):
                stream.add(event, dict(data, tickMs=20000 if name == 'EA' else 21000,
                                       meanUs=10000000 if name == 'EA' else 11000000,
                                       gapUs=10000000 if name == 'EA' else 11000000,
                                       maxUs=10000000 if name == 'EA' else 11000000))
        comparison.streams['Windows'].add('WINDOW', dict(data, tickMs=20000, calls=200,
                                                         meanUs=100000, maxUs=100000, gaps=0))
        comparison.report(self.root)
        text = (self.root / 'comparison.md').read_text(encoding='utf-8-sig')
        self.assertIn('判定保留　1組', text)
        self.assertIn('指標＋EA　1件', text)
        self.assertIn('- EA　0件', text)

    def test_partial_lines_chart_filter_and_replay(self):
        day = datetime.now().date()
        with self.windows.open('w', encoding='utf-8-sig', newline='') as out:
            writer = csv.writer(out)
            writer.writerow(HEADER)
            for event, tick, duration in [('START', 1000, 0), ('GAP', 7000, 6000000)]:
                writer.writerow((f'{day}T00:00:00', event, tick, 100, 1, duration, duration, 1, duration, 0))
            out.write(f'{day}T00:00:06,WINDOW,7000,100,1,6000000,6000000,1,0,0')
        path = self.root / f'{day:%Y%m%d}.log'
        lines = []
        for name, prefix in [('TimerDelayMonitor', 'PROBE'), ('TimerDelayProbeEA', 'EA_TIMER')]:
            header = f'LL\t0\t00:00:06.000\t{name} (GBPUSD,M1)\tOnTimer: {prefix}_'
            fields = ' chart=42 intervalMs=100 tickMs=7000'
            lines.append(header + 'GAP' + fields + ' gapUs=6000000 ticks=4 calculate=7')
            lines.append(header + 'WINDOW' + fields +
                         ' calls=1 meanUs=6000000 maxUs=6000000 gaps=1 handlerMaxUs=42')
        body = '\r\n'.join(lines)
        path.write_bytes((body.replace('chart=42', 'chart=8') + '\r\n' +
                          body.replace('intervalMs=100', 'intervalMs=1000') + '\r\n' + body).encode('utf-16-le'))
        comparison = Comparison(42)
        comparison.update(self.root, self.root)
        comparison.report(self.root)
        self.assertIn('共通記録を待っています', (self.root / 'comparison.md').read_text(encoding='utf-8-sig'))
        self.assertFalse(comparison.streams['EA'].spans)
        self.assertFalse(comparison.streams['Windows'].spans)
        for file, suffix in [(path, b'\n\x00'), (self.windows, b'\n')]:
            with file.open('ab') as out:
                out.write(suffix)
        for _ in range(2):
            comparison.update(self.root, self.root)
            comparison.report(self.root)
        with (self.root / 'overlap.csv').open(encoding='utf-8-sig') as file:
            rows = list(csv.DictReader(file))
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]['sources'], '指標＋EA＋Windows')
        self.assertEqual(rows[0]['durationMs'], '6000')
        self.assertEqual(rows[0]['ticks'], '4')
        self.assertEqual(rows[0]['calculate'], '7')


if __name__ == '__main__':
    unittest.main()
