"""Verify correction reports against the production SQLite schema and WAL."""
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "EA"))

import report_m5_correction_performance as monitor

DATABASE_TESTS = Path(__file__).resolve().parents[3] / 'Database/Tests'
sys.path.insert(0, str(DATABASE_TESTS))
from Common import test_correction_history as history


class CorrectionPerformanceTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.path = Path(self.directory.name) / 'correction.sqlite'
        self.fixture = history.CorrectionHistoryTests()
        memory = self.fixture.create_db()
        self.db = sqlite3.connect(self.path)
        memory.backup(self.db)
        memory.close()
        self.addCleanup(self.db.close)
        source = history.DATABASE.read_text(encoding='utf-8-sig')
        self.db.execute(history.sql_variable(history.method(source, 'openWriter'), 'links'))
        self.link_sql = history.sql_prepare(history.method(source, 'saveObservation'), 'INSERT INTO elliot_correction_observation_links ')
        self.run = self.fixture.add_run(self.db, 'live-run', mode='LIVE')
        self.db.commit()

    def add(self, bar, analysis=100, correction=20, state='APPLIED', linked=True, run=None):
        run = self.run if run is None else run
        self.fixture.add_record(self.db, run, bar=bar, state=state)
        if linked:
            self.db.execute(self.link_sql, ('obs.sqlite', 1, 'original', 45, bar, 'hash', analysis, correction,
                                           run, 'USDJPY', bar))
        self.db.commit()

    def test_missing_and_invalid_database_never_become_empty_success(self):
        missing = self.path.parent / 'not-created.sqlite'
        self.assertEqual(monitor.report(missing)['status'], 'MISSING')
        self.assertFalse(missing.exists())
        invalid = self.path.parent / 'invalid.sqlite'
        invalid.write_bytes(b'not sqlite')
        self.assertEqual(monitor.report(invalid)['status'], 'ERROR')
        self.assertEqual(invalid.read_bytes(), b'not sqlite')

    def test_bounded_sample_states_percentiles_and_missing_timings(self):
        self.add(300, correction=9999)
        self.add(600, analysis=0, correction=0, state='NONE')
        self.add(900, correction=100)
        self.add(1200, correction=200, state='ANALYSIS_FAILED')
        self.add(1500, linked=False, state='NOT_APPLICABLE')
        result = monitor.report(self.path, limit=4)
        self.assertEqual(result['status'], 'OK')
        self.assertEqual(result['run_records'], 5)
        self.assertEqual(result['sample']['count'], 4)
        summary = result['sample']['summary']
        self.assertEqual(summary['linked'], 3)
        self.assertEqual(summary['correction'], dict(count=3, mean_ms=100, p50_ms=100, p90_ms=180, max_ms=200))
        self.assertEqual(summary['analysis']['count'], 3)
        self.assertEqual(result['sample']['first_bar'], 600)
        self.assertEqual(result['sample']['by_state']['NONE']['correction']['p50_ms'], 0)
        self.assertEqual(result['sample']['by_state']['NOT_APPLICABLE']['correction']['count'], 0)
        self.assertEqual(result['sample']['by_symbol']['USDJPY']['records'], 4)
        self.assertIn('直近 4件', monitor.markdown(result))
        self.assertEqual(monitor.timing([None, -1])['mean_ms'], None)

    def test_selection_does_not_mix_runs_modes_or_unknown_versions(self):
        self.add(300)
        tester = self.fixture.add_run(self.db, 'test-run', mode='TESTER')
        self.add(600, correction=999, run=tester)
        unknown = self.fixture.add_run(self.db, 'future', mode='LIVE')
        self.db.execute('UPDATE elliot_correction_runs SET schema_version=99 WHERE id=?', (unknown,))
        self.db.commit()
        self.assertEqual(monitor.report(self.path)['run']['id'], tester)
        self.assertEqual(monitor.report(self.path, mode='LIVE')['sample']['summary']['correction']['mean_ms'], 20)
        self.assertIsNone(monitor.report(self.path, run_id=unknown)['run'])
        self.assertIsNone(monitor.report(self.path, run_id=self.run, mode='TESTER')['run'])

    def test_wal_data_and_growth_are_visible_without_checkpoint_or_db_rewrite(self):
        self.db.execute('PRAGMA journal_mode=WAL')
        self.db.execute('PRAGMA wal_autocheckpoint=0')
        self.add(300)
        paths = [self.path, Path(str(self.path) + '-wal')]
        before = [hashlib.sha256(path.read_bytes()).hexdigest() for path in paths]
        first = monitor.report(self.path)
        self.assertGreater(first['storage']['wal'], 0)
        self.assertEqual(first['database_records'], 1)
        self.assertEqual([hashlib.sha256(path.read_bytes()).hexdigest() for path in paths], before)
        self.add(600)
        second = monitor.report(self.path, previous=json.loads(json.dumps(first)))
        self.assertTrue(second['delta']['available'])
        self.assertEqual(second['delta']['database_records'], 1)
        self.assertEqual(second['delta']['run_records'], 1)
        self.assertGreaterEqual(second['delta']['storage_bytes']['total'], 0)
        different = dict(first, file_identity=[-1, -1])
        self.assertFalse(monitor.compare(different, second)['available'])
        self.db.execute('DELETE FROM elliot_correction_observation_links')
        self.db.execute('DELETE FROM elliot_correction_observations')
        self.db.commit()
        self.assertFalse(monitor.report(self.path, previous=second)['delta']['available'])

    def test_empty_run_and_legacy_unlinked_data_are_not_zero_ms(self):
        empty = monitor.report(self.path)
        self.assertEqual(empty['sample']['count'], 0)
        self.assertIsNone(empty['sample']['summary']['correction']['mean_ms'])
        self.db.execute('DROP TABLE elliot_correction_observation_links')
        self.db.execute('UPDATE elliot_correction_runs SET schema_version=1,source_mode=?', ('TESTER',))
        self.add(300, linked=False)
        result = monitor.report(self.path)
        self.assertEqual(result['sample']['count'], 1)
        self.assertEqual(result['sample']['summary']['correction']['count'], 0)
        self.assertIsNone(result['sample']['summary']['correction']['p50_ms'])
        with self.assertRaises(ValueError):
            monitor.report(self.path, limit=0)

    def test_cli_writes_new_reports_and_refuses_overwrite(self):
        output = self.path.parent / 'report'
        command = [sys.executable, '-X', 'utf8', '-B', str(Path(monitor.__file__)), str(self.path),
                   '--output-base', str(output)]
        first = subprocess.run(command, capture_output=True, text=True, encoding='utf-8', timeout=10)
        self.assertEqual(first.returncode, 0, first.stderr)
        saved = Path(str(output) + '.json').read_bytes()
        second = subprocess.run(command, capture_output=True, text=True, encoding='utf-8', timeout=10)
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(Path(str(output) + '.json').read_bytes(), saved)


if __name__ == '__main__':
    unittest.main()
