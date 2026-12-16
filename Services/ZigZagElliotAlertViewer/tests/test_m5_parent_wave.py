"""Parent snapshot API compatibility using old and additively migrated fixtures."""
from pathlib import Path
import json
import re
import tempfile
import unittest
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from m5_observations import M5ObservationDatabase, PARENT_WAVE_COLUMNS
from test_m5_observations import PROJECT_ROOT, TIMEFRAME_TABLE, add_observation, add_run, create_fixture


class M5ParentWaveTests(unittest.TestCase):
    def test_legacy_and_mixed_records_are_read_only_and_null_is_not_zero(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name) / "fixture.sqlite"
        writer = create_fixture(path)
        self.addCleanup(writer.close)
        add_run(writer)
        old = add_observation(writer)
        writer.commit()
        before = path.read_bytes()
        database = M5ObservationDatabase(path)
        try:
            result = database.detail(old)
            self.assertTrue(all(row[name] is None for row in result['timeframes'] for name in PARENT_WAVE_COLUMNS))
        finally:
            database.close()
        self.assertEqual(before, path.read_bytes())
        source = (PROJECT_ROOT / "Include/Mstng/Database/Dao/Migration/Observation/ZigZagElliotObservationParentWaveMigration.mqh").read_text(encoding="utf-8-sig")
        arrays = [json.loads("[" + re.search(r"string " + name + r"\[\]\s*=\s*\{([^}]+)\}", source)[1] + "]") for name in ('columnNames','columnDefinitions')]
        for name, kind in zip(*arrays, strict=True):
            writer.execute(f"ALTER TABLE {TIMEFRAME_TABLE} ADD COLUMN {name} {kind}")
        writer.execute(f"UPDATE {TIMEFRAME_TABLE} SET parent_info_status='AVAILABLE', parent_wave_label='3', parent_wave_index=3, parent_is_uptrend=0, parent_pips_diff=0, parent_ratio_status='AVAILABLE', parent_ratio_type='FE', parent_ratio=0, parent_start_time=100, parent_end_time=200, parent_start_rate=150, parent_end_rate=150 WHERE time_frame=16385")
        writer.execute(f"UPDATE {TIMEFRAME_TABLE} SET parent_info_status='NOT_APPLICABLE', parent_ratio_status='NOT_APPLICABLE' WHERE time_frame=5")
        writer.commit()
        before = path.read_bytes()
        database = M5ObservationDatabase(path)
        try:
            frames = {row['time_frame']:row for row in database.detail(old)['timeframes']}
            self.assertEqual((0, 0, 0), tuple(frames[16385][name] for name in ('parent_pips_diff','parent_ratio','parent_is_uptrend')))
            self.assertEqual('NOT_APPLICABLE', frames[5]['parent_info_status'])
            self.assertIsNone(frames[5]['parent_pips_diff'])
            self.assertIsNone(frames[15]['parent_info_status'])
        finally:
            database.close()
        self.assertEqual(before, path.read_bytes())


if __name__ == '__main__':
    unittest.main()
