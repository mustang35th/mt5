"""同一PCの指標・計測EA・Windowsの到着間隔を突き合わせる。"""

import argparse
import csv
import io
import re
import time
from collections import Counter
from datetime import datetime, timedelta
from itertools import combinations
from pathlib import Path
from typing import NamedTuple

from CollectTimerDelay import FIELDS, journal
from RecordWindowsTimer import GAP_US, HEADER


SOURCES = {'指標': 'TimerDelayMonitor', 'EA': 'TimerDelayProbeEA'}
EVENT = re.compile(r'\b(PROBE|EA_TIMER)_(WINDOW|GAP)\b')
TOLERANCE = 32  # tickMsの丸めとmeanUsの端数を許容するミリ秒


class Window(NamedTuple):
    start: int
    end: int
    calls: int
    total: int
    maximum: int
    handler: int


class Gap(NamedTuple):
    start: int
    end: int
    name: str
    activity: str


class Stream:
    def __init__(self, name):
        self.name = name
        self.windows = []
        self.spans = []
        self.pending = []
        self.gaps = []
        self.invalid = 0

    def add(self, event, data):
        end = int(data['tickMs'])
        if self.spans and end <= self.spans[-1][1]:
            return
        if event == 'GAP':
            length = int(data['gapUs'])
            if length >= GAP_US:
                activity = {'指標': 'calculate', 'EA': 'ticks'}.get(self.name)
                self.pending.append(Gap(end - round(length / 1000), end, self.name,
                                        data.get(activity, '')))
            return
        calls = int(data['calls'])
        total = calls * int(data['meanUs'])
        start = end - round(total / 1000)
        maximum = int(data['maxUs'])
        gaps = [g for g in self.pending if g.start >= start - TOLERANCE and g.end <= end + TOLERANCE]
        self.pending.clear()
        if (calls <= 0 or total <= 0 or len(gaps) != int(data['gaps'])
                or bool(gaps) != (maximum >= GAP_US)):
            self.invalid += 1
            return
        self.gaps.extend(gaps)
        block = Window(start, end, calls, total, maximum, int(data['handlerMaxUs']))
        if self.spans and abs(start - self.spans[-1][1]) <= TOLERANCE:
            self.spans[-1] = (self.spans[-1][0], end)
            # Windowsの秒別記録だけを最大10秒程度にまとめて常駐メモリを抑える。
            prev = self.windows[-1]
            if self.name == 'Windows' and end - prev.start <= 10_100:
                self.windows[-1] = Window(prev.start, end, calls + prev.calls, total + prev.total,
                                          max(maximum, prev.maximum), max(block.handler, prev.handler))
                return
        else:
            self.spans.append((start, end))
        self.windows.append(block)


def intersect(left, right):
    """両方に記録がある区間だけを返す。欠測を正常扱いしない。"""
    result = []
    i = j = 0
    while i < len(left) and j < len(right):
        start = max(left[i][0], right[j][0])
        end = min(left[i][1], right[j][1])
        if end > start:
            result.append((start, end))
        if left[i][1] <= right[j][1]:
            i += 1
        else:
            j += 1
    return result


def covered(items, spans):
    i = 0
    for item in items:
        while i < len(spans) and spans[i][1] < item.end:
            i += 1
        if i == len(spans):
            return
        if spans[i][0] <= item.start:
            yield item


def classify(gaps):
    """1秒以上共通する組を抽出。3者一致の内訳を2者一致として重複計上しない。"""
    active = []
    pairs = set()
    triples = []
    for gap in sorted(gaps):
        active = [other for other in active if other.end >= gap.start + 1000]
        for other in active:
            pairs.add((other, gap))
        for first, second in combinations(active, 2):
            triples.append((first, second, gap))
        active.append(gap)
    singles = [(g,) for g in set(gaps).difference(*pairs)]
    for group in triples:
        pairs.difference_update(combinations(group, 2))
    return sorted(singles + list(pairs) + triples, key=lambda group: max(g.start for g in group))


class Comparison:
    def __init__(self, chart):
        self.chart = str(chart)
        self.streams = {key: Stream(key) for key in (*SOURCES, 'Windows')}
        self.offsets = {}
        self.start = None
        self.stopped = False

    def read_windows(self, path):
        with path.open('rb') as file:
            file.seek(self.offsets.get(path, 0))
            for line in file:
                if not line.endswith(b'\n'):
                    break
                values = next(csv.reader([line.decode('utf-8-sig')]))
                if tuple(values) == HEADER:
                    continue
                data = dict(zip(HEADER, values, strict=True))
                event = data['event']
                if event == 'START':
                    self.start = datetime.fromisoformat(data['localTime'])
                    self.origin = int(data['tickMs'])
                    self.interval = data['intervalMs']
                elif event == 'STOP':
                    self.stopped = True
                elif event in ('WINDOW', 'GAP'):
                    self.streams['Windows'].add(event, data)
                self.offsets[path] = file.tell()

    def update(self, folder, logs):
        self.read_windows(folder / 'windows-timer.csv')
        if not self.start:
            return
        day = self.start.date()
        while day <= min(datetime.now().date(), (self.start + timedelta(hours=74)).date()):
            path = logs / f'{day:%Y%m%d}.log'
            for stamp, tag, msg in journal(path, self.offsets):
                if not tag.startswith('TimerDelay'):
                    continue
                event = EVENT.search(msg)
                if not event:
                    continue
                name = 'EA' if event[1] == 'EA_TIMER' else '指標'
                if not tag.startswith(SOURCES[name] + ' ('):
                    continue
                data = dict(FIELDS.findall(msg))
                if data.get('chart') != self.chart or data.get('intervalMs') != self.interval:
                    continue
                if datetime.fromisoformat(f'{day}T{stamp}') < self.start:
                    continue
                if int(data['tickMs']) >= self.origin:
                    self.streams[name].add(event[2], data)
            day += timedelta(days=1)

    def local(self, tick):
        return (self.start + timedelta(milliseconds=tick - self.origin)).isoformat(' ', 'milliseconds')

    def report(self, folder):
        streams = self.streams
        common = intersect(streams['指標'].spans, streams['EA'].spans)
        common = intersect(common, streams['Windows'].spans)
        duration = sum(end - start for start, end in common) / 1000
        lines = ['# タイマー同時比較', '',
                 f'更新 {datetime.now():%Y-%m-%d %H:%M:%S} ｜ chart={self.chart} ｜ {self.interval} ms',
                 '', f'共通記録 {duration:,.3f} 秒（{len(common)}区間）']
        stale = [name for name, stream in streams.items() if not stream.spans or
                 datetime.now() - self.start - timedelta(milliseconds=stream.spans[-1][1] - self.origin)
                 > timedelta(minutes=5)]
        if self.stopped:
            lines.append('Windows計測終了。')
        elif stale:
            lines.append(f'記録待ち、または最終記録から5分経過　{"・".join(stale)}')
        if common:
            lines.append(f'初回 {self.local(common[0][0])} ～ 最終 {self.local(common[-1][1])}')
        else:
            lines.append('3種類の共通記録を待っています。')
        lines += ['', '| 計測元 | 最新の記録 | 回数 | 平均 ms | 最大 ms | 処理最大 ms | 5秒以上 | 不整合窓 |',
                  '|---|---|---:|---:|---:|---:|---:|---:|']
        gaps = set()
        for name, stream in streams.items():
            last = self.local(stream.spans[-1][1]) if stream.spans else '待機'
            windows = list(covered(stream.windows, common))
            calls = sum(w.calls for w in windows)
            events = list(covered(stream.gaps, common))
            gaps.update(events)
            if calls:
                avg = sum(w.total for w in windows) / calls
                metrics = (f'{calls:,} | {avg/1000:.3f} | {max(w.maximum for w in windows)/1000:.3f}'
                           f' | {max(w.handler for w in windows)/1000:.3f}')
            else:
                metrics = '— | — | — | —'
            count = len(events) if common else '—'
            lines.append(f'| {name} | {last} | {metrics} | {count} | {stream.invalid} |')

        lines += ['', '回数・平均・最大は共通区間に丸ごと入る集計窓のみ。端の集計窓は含みません。',
                  '5秒以上の空白は共通区間内の個別ログで判定。時刻はWindows開始時刻からの推定です。', '',
                  '## 同時に発生した空白', '']
        counts = Counter()
        detail = io.StringIO(newline='')
        writer = csv.writer(detail)
        writer.writerow(('overlapStart', 'overlapEnd', 'durationMs', 'sources',
                         'indicatorMs', 'eaMs', 'windowsMs', 'calculate', 'ticks'))
        # 共通区間をまたぐ相手がいるとき、単独遅延として先に確定しない。
        pending = 0
        all_gaps = [g for stream in streams.values() for g in stream.gaps]
        for group in classify(all_gaps):
            if not gaps.issuperset(group):
                if not gaps.isdisjoint(group):
                    pending += 1
                continue
            start, end = max(g.start for g in group), min(g.end for g in group)
            by_name = {g.name: g for g in group}
            key = '＋'.join(name for name in streams if name in by_name)
            counts[key] += 1
            lengths = {g.name: g.end - g.start for g in group}
            activity = {g.name: g.activity for g in group}
            writer.writerow((self.local(start), self.local(end), end - start, key,
                             *(lengths.get(name, '') for name in streams),
                             activity.get('指標', ''), activity.get('EA', '')))
        if common:
            for n in (3, 2, 1):
                for names in combinations(streams, n):
                    key = '＋'.join(names)
                    lines.append(f'- {key}　{counts[key]}件')
        if pending:
            lines += ['', f'共通区間の境界をまたぐため判定保留　{pending}組']
        lines += ['', '各5秒以上の空白が1秒以上重なった組を集計。3者一致は2者一致から除外しています。',
                  '同時性は原因の特定には使えません。最新の記録時刻と欠測も確認してください。', '']
        for name, body in [('overlap.csv', detail.getvalue()), ('comparison.md', '\n'.join(lines))]:
            tmp = folder / (name + '.tmp')
            with tmp.open('w', encoding='utf-8-sig', newline='') as file:
                file.write(body)
            tmp.replace(folder / name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--folder', type=Path, required=True)
    parser.add_argument('--logs', type=Path, required=True)
    parser.add_argument('--chart', type=int, required=True)
    parser.add_argument('--watch', action='store_true')
    args = parser.parse_args()
    if not args.logs.is_dir() or not (args.folder / 'windows-timer.csv').is_file():
        parser.error('Check the MT5 log directory and windows-timer.csv')
    comparison = Comparison(args.chart)
    deadline = time.monotonic() + 74 * 3600
    while True:
        try:
            comparison.update(args.folder, args.logs)
            if comparison.start:
                comparison.report(args.folder)
            elif not args.watch:
                parser.error('No complete Windows START row')
        except PermissionError:
            if not args.watch:
                raise
            if time.monotonic() < deadline:
                time.sleep(30)
                continue
        if (not args.watch or comparison.stopped or (args.folder / 'STOP').exists()
                or time.monotonic() >= deadline):
            return
        if comparison.start and datetime.now() > comparison.start + timedelta(hours=74):
            return
        time.sleep(30)


if __name__ == '__main__':
    main()
