"""端末統計の読み取り、差分、計測時間帯の回帰テスト。"""

from datetime import datetime
import struct
import unittest

from RecordMt5Memory import difference, parse_processes, windows


def process(name, pid, step):
    record = bytearray(640)
    struct.pack_into('<IIQI', record, 0, step, 1, 2048, 17)
    struct.pack_into('<Q', record, 32, 111)
    raw = name.encode('utf-16-le')
    struct.pack_into('<H6xQ8xQ', record, 56, len(raw), 1000 + 600 + (640 if pid == 20 else 0), pid)
    struct.pack_into('<Q', record, 144, 4096)
    struct.pack_into('<Q', record, 200, 8192)
    struct.pack_into('<QQQ', record, 256 + 80, 12288, 33, 4)
    record[600:600 + len(raw)] = raw
    return record


class MemoryTests(unittest.TestCase):
    def test_only_mt5_and_no_mixing_with_write_or_soft_faults(self):
        data = process('other.exe', 1, 640) + process('terminal64.exe', 20, 0)
        self.assertEqual(dict(parse_processes(data, 1000)),
                         {(20, 111): (4096, 8192, 2048, 17, 12288, 4)})

    def test_missing_extension_is_not_reported_as_zero(self):
        data = process('terminal64.exe', 1, 0)
        struct.pack_into('<I', data, 4, 4)
        with self.assertRaises(ValueError):
            list(parse_processes(data, 1000))

    def test_counter_reset_and_first_seen(self):
        current = (1, 2, 3, 10, 100, 3)
        self.assertEqual(difference(current, None), ['', '', ''])
        self.assertEqual(difference(current, (1, 2, 3, 11, 80, 3)), ['', 20, 0])

    def test_local_windows_exclude_ended_intervals(self):
        now = datetime(2026, 12, 19, 7, 16)
        periods = list(windows(now, 2))
        self.assertEqual(len(periods), 3)
        self.assertEqual(periods[0], (datetime(2026, 12, 19, 18, 40), datetime(2026, 12, 19, 19, 16)))
        self.assertEqual(periods[1][0], datetime(2026, 12, 20, 6, 40))
        self.assertEqual(next(windows(datetime(2026, 12, 19, 7, 0), 1))[0].hour, 7)
