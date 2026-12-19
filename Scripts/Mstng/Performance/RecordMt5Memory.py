"""Windows x64 の MT5 端末別にページフォールト・ディスク読み込みと常駐量を計測する。

端末に接続せず、1秒ごとにシステムのプロセス統計を一括取得する。
通常のページフォールトやプロセスの総I/Oをディスク読み込みとして数えない。
"""

import argparse
import csv
import ctypes
from datetime import datetime, timedelta
from pathlib import Path
import struct
import sys
import time


HEADER = ('localTime', 'pid', 'terminal', 'intervalMs', 'workingMiB', 'privateMiB',
          'privateWorkingMiB', 'hardFaults', 'diskReadBytes', 'diskReadOperations')
PROCESS_SIZE = 256
THREAD_SIZE = 80
MIB = 1024 * 1024


def parse_processes(data, base):
    """SystemProcessInformation (NT x64) から terminal64.exe の統計だけを取り出す。

    https://ntdoc.m417z.com/system_process_information
    https://ntdoc.m417z.com/system_process_information_extension
    未対応のレイアウトは誤ったディスク統計を記録せず停止する。
    """
    pos = 0
    while pos + PROCESS_SIZE <= len(data):
        step, threads, resident, faults = struct.unpack_from('<IIQI', data, pos)
        end = pos + step if step else len(data)
        if end > len(data) or end < pos + PROCESS_SIZE:
            raise ValueError('Invalid process record')
        length, pointer, pid = struct.unpack_from('<H6xQ8xQ', data, pos + 56)
        start = pointer - base
        if length == 28 and pos <= start <= end - length:
            name = bytes(data[start:start + length]).decode('utf-16-le', errors='replace')
            if name.lower() == 'terminal64.exe':
                extension = pos + PROCESS_SIZE + threads * THREAD_SIZE
                if extension + 40 > start:
                    raise ValueError('Disk counters unavailable')
                created = struct.unpack_from('<Q', data, pos + 32)[0]
                working = struct.unpack_from('<Q', data, pos + 144)[0]
                private = struct.unpack_from('<Q', data, pos + 200)[0]
                read, operations = struct.unpack_from('<Q8xQ', data, extension)
                yield (pid, created), (working, private, resident, faults, read, operations)
        if not step:
            return
        pos = end
    raise ValueError('Incomplete process record')


class ProcessReader:
    """読み取り専用でプロセス統計を参照し、初回だけ端末フォルダー名を取得する。"""

    def __init__(self):
        if sys.platform != 'win32' or ctypes.sizeof(ctypes.c_void_p) != 8 or sys.getwindowsversion().major != 10:
            raise RuntimeError('Windows 10/11 x64 required')
        self.buffer = ctypes.create_string_buffer(4 * MIB)
        self.query = ctypes.WinDLL('ntdll').NtQuerySystemInformation
        self.kernel = ctypes.WinDLL('kernel32', use_last_error=True)
        self.kernel.OpenProcess.restype = ctypes.c_void_p
        self.kernel.CloseHandle.argtypes = [ctypes.c_void_p]
        self.kernel.QueryFullProcessImageNameW.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_wchar_p, ctypes.POINTER(ctypes.c_ulong)]

    def label(self, pid):
        handle = self.kernel.OpenProcess(0x1000, False, pid)
        if not handle:
            return 'unknown'
        try:
            path = ctypes.create_unicode_buffer(32768)
            size = ctypes.c_ulong(len(path))
            if self.kernel.QueryFullProcessImageNameW(handle, 0, path, ctypes.byref(size)):
                return Path(path.value).parent.name
            return 'unknown'
        finally:
            self.kernel.CloseHandle(handle)

    def sample(self):
        size = ctypes.c_ulong()
        while True:
            status = self.query(5, self.buffer, len(self.buffer), ctypes.byref(size))
            if status == 0:
                data = memoryview(self.buffer)[:size.value]
                return dict(parse_processes(data, ctypes.addressof(self.buffer)))
            if status & 0xffffffff != 0xc0000004 or size.value > 64 * MIB:
                raise OSError(f'NtQuerySystemInformation {status & 0xffffffff:#x}')
            self.buffer = ctypes.create_string_buffer(size.value + MIB)


def difference(current, previous):
    """初回・再起動・カウンター逆行時の差分は空欄にする。"""
    if previous is None:
        return ['', '', '']
    return [new - old if new >= old else '' for new, old in zip(current[3:], previous[3:])]


def windows(start, days):
    """ローカル時刻の正時前20分から16分後まで、直前の比較区間も含める。"""
    for day in range(days):
        for hour in (7, 19):
            at = (start + timedelta(days=day)).replace(hour=hour, minute=0, second=0, microsecond=0)
            end = at + timedelta(minutes=16)
            if end > start:
                yield max(start, at - timedelta(minutes=20)), end


def record(folder, start, end):
    stop = folder / 'STOP'
    while datetime.now() < start:
        if stop.exists():
            return
        time.sleep(max(0, min(30, (start - datetime.now()).total_seconds())))
    if stop.exists() or datetime.now() >= end:
        return
    reader = ProcessReader()
    labels = {}
    previous = {}
    last = None
    due = time.monotonic()
    path = folder / start.strftime('memory-io-%Y%m%d-%H%M%S.csv')
    with path.open('x', encoding='utf-8-sig', newline='') as file:
        writer = csv.writer(file)
        writer.writerow(HEADER)
        while not stop.exists() and datetime.now() < end:
            now = time.monotonic()
            stamp = datetime.now().isoformat(timespec='milliseconds')
            current = reader.sample()
            for key, values in current.items():
                if key not in labels:
                    labels[key] = reader.label(key[0])
                elapsed = round((now - last) * 1000) if key in previous else ''
                writer.writerow([stamp, key[0], labels[key], elapsed,
                                 *(round(n / MIB, 2) for n in values[:3]),
                                 *difference(values, previous.get(key))])
            file.flush()
            previous, last = current, now
            due = max(due + 1, time.monotonic())
            time.sleep(max(0, due - time.monotonic()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--days', type=int, choices=range(1, 8))
    mode.add_argument('--seconds', type=int)
    args = parser.parse_args()
    if args.seconds is not None and args.seconds < 2:
        parser.error('Use at least two seconds')
    args.folder.mkdir(parents=True, exist_ok=True)
    start = datetime.now()
    periods = windows(start, args.days) if args.days else [(start, start + timedelta(seconds=args.seconds))]
    for begin, end in periods:
        if (args.folder / 'STOP').exists():
            break
        print(begin.isoformat(), end.isoformat(), flush=True)
        record(args.folder, begin, end)


if __name__ == '__main__':
    main()
