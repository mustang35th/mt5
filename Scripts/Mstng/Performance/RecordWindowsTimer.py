"""Windows独立タイマー。MT5やログ集計に接続せず、単調時計の到着間隔を記録する。"""

import argparse
import csv
import ctypes
from datetime import datetime
from pathlib import Path
import time


HEADER = ('localTime', 'event', 'tickMs', 'intervalMs', 'calls', 'meanUs',
          'maxUs', 'gaps', 'gapUs', 'handlerMaxUs')
GAP_US = 5_000_000


def record(path, interval, duration, tick, clock=time.perf_counter_ns, sleep=time.sleep):
    """起床の遅れをそのまま数え、休止後に取り逃した回数を連続実行しない。"""
    stop = path.parent / 'STOP'
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8-sig', newline='') as output:
        writer = csv.writer(output)
        writer.writerow(HEADER)
        step = interval * 1_000_000
        previous = start = window = clock()
        deadline = start + duration * 1_000_000_000
        last_flush = start
        calls = maximum = gaps = handler = 0

        def emit(event, stamp, gap=0):
            mean = (previous - window) // (1000 * calls) if calls else 0
            writer.writerow((datetime.now().isoformat(timespec='milliseconds'), event,
                             stamp, interval, calls, mean, maximum, gaps, gap, handler))

        emit('START', tick())
        output.flush()
        while True:
            remaining = previous + step - clock()
            if remaining > 0:
                sleep(remaining / 1_000_000_000)
            now = clock()
            stamp = tick()
            elapsed = (now - previous) // 1000
            previous = now
            calls += 1
            maximum = max(maximum, elapsed)
            if elapsed >= GAP_US:
                gaps += 1
                emit('GAP', stamp, elapsed)
            if now - window >= 1_000_000_000 or now >= deadline:
                emit('WINDOW', stamp)
                window = now
                calls = maximum = gaps = handler = 0
                if now >= deadline or stop.exists():
                    emit('STOP', stamp)
                    return
            if now - last_flush >= 10_000_000_000 or elapsed >= GAP_US:
                output.flush()
                last_flush = now
            handler = max(handler, (clock() - now) // 1000)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    parser.add_argument('--interval', type=int, choices=(100, 1000), default=100)
    parser.add_argument('--seconds', type=int, default=72 * 3600)
    args = parser.parse_args()
    if args.seconds < 1 or (args.folder / 'STOP').exists():
        parser.error('Use a positive duration and a fresh measurement folder')
    tick = ctypes.WinDLL('kernel32').GetTickCount64
    tick.restype = ctypes.c_ulonglong
    record(args.folder / 'windows-timer.csv', args.interval, args.seconds, tick)


if __name__ == '__main__':
    main()
