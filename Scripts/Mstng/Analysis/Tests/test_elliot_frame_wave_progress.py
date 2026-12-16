"""Verify truthful progress, nested timing, SQLite heartbeats and failure reports."""
from contextlib import redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from elliot_frame_wave_progress import ImportProgress,hash_file,sql_heartbeat
import persist_elliot_frame_wave_history as persistence


class Clock:
    def __init__(self):
        self.value = 0.0

    def __call__(self):
        return self.value


class ProgressTests(unittest.TestCase):
    def test_throttle_and_nested_exclusive_time(self):
        clock,events = Clock(),[]
        tracker = ImportProgress(interval=2,sink=events.append,printer=None,clock=clock)
        with tracker.stage('parent'):
            clock.value = 2
            with tracker.stage('child',4,'observations') as phase:
                clock.value = 3
                phase.update(1)
                self.assertEqual(len(events),2)
                clock.value = 5
                phase.update(2)
                self.assertEqual(events[-1]['percent'],50.0)
                clock.value = 7
                phase.update(4)
            clock.value = 10
        self.assertEqual(tracker.records[0]['elapsed_seconds'],10)
        self.assertEqual(tracker.records[0]['exclusive_seconds'],5)
        self.assertEqual(tracker.records[1]['exclusive_seconds'],5)
        self.assertEqual(tracker.records[1]['parent_id'],tracker.records[0]['id'])
        self.assertEqual(events[-1]['event'],'DONE')
        self.assertEqual(tracker.stack,[])

    def test_errors_and_interruptions_keep_partial_count(self):
        for error,status in [(ValueError('failure'),'ERROR'),(KeyboardInterrupt(),'INTERRUPTED')]:
            events = []
            tracker = ImportProgress(sink=events.append,printer=None)
            with self.assertRaises(type(error)):
                with tracker.stage('outer'):
                    with tracker.stage('saving',100,'observations') as phase:
                        phase.update(40)
                        raise error
            self.assertEqual([row['status'] for row in tracker.records],[status,status])
            self.assertEqual(tracker.records[1]['completed'],40)
            self.assertEqual(events[-2]['percent'],40)
            self.assertEqual(tracker.stack,[])

    def test_checkpoint_and_resume_start_are_not_reported_as_complete(self):
        events = []
        tracker = ImportProgress(sink=events.append,printer=None)
        with tracker.stage('save',100,'observations',initial=30) as phase:
            phase.update(50)
            phase.success_status = 'CHECKPOINT'
        self.assertEqual(events[0]['completed'],30)
        self.assertEqual(events[-1]['event'],'CHECKPOINT')
        self.assertEqual(events[-1]['percent'],50)

    def test_unknown_work_and_empty_counts_have_no_fake_percentage(self):
        events = []
        tracker = ImportProgress(sink=events.append,printer=None)
        with tracker.stage('sql'):
            pass
        with tracker.stage('empty',0,'events'):
            pass
        self.assertTrue(all(row['percent'] is None for row in events))
        for interval in (0,-1,float('nan'),float('inf')):
            with self.assertRaises(ValueError):
                ImportProgress(interval)

    def test_sql_callback_is_read_only_and_removed_after_exception(self):
        connection = sqlite3.connect(':memory:')
        counter = [0]
        class Phase:
            def update(self):
                counter[0] += 1
        query = 'WITH RECURSIVE n(x) AS (VALUES(0) UNION ALL SELECT x+1 FROM n WHERE x<20000) SELECT SUM(x) FROM n'
        with self.assertRaisesRegex(RuntimeError,'failure'):
            with sql_heartbeat(connection,Phase()):
                self.assertEqual(connection.execute(query).fetchone()[0],200010000)
                raise RuntimeError('failure')
        self.assertGreater(counter[0],0)
        calls = counter[0]
        connection.execute(query).fetchone()
        self.assertEqual(counter[0],calls)
        connection.close()

    def test_file_hash_matches_sha256_and_reports_real_bytes(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)/'input.bin'
            data = b'abcdef'*400000
            path.write_bytes(data)
            tracker = ImportProgress(printer=None)
            self.assertEqual(hash_file(path,tracker),hashlib.sha256(data).hexdigest())
            self.assertEqual(tracker.records[0]['total'],len(data))
            self.assertEqual(tracker.records[0]['completed'],len(data))
            self.assertEqual(path.read_bytes(),data)

    def test_cli_failure_keeps_stage_log_and_report(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            report = path/'failure.json'
            def fail(*args,**kwargs):
                with kwargs['progress'].stage('input_validation'):
                    raise ValueError('invalid evidence')
            argv = ['persist','--bundle',str(path/'bundle'),'--database',str(path/'db.sqlite'),'--report',str(report)]
            with patch.object(sys,'argv',argv),patch.object(persistence,'run_import',side_effect=fail),redirect_stdout(io.StringIO()):
                with self.assertRaisesRegex(ValueError,'invalid evidence'):
                    persistence.main()
            result = json.loads(report.read_text(encoding='utf-8'))
            self.assertEqual(result['status'],'ERROR')
            self.assertEqual(result['timings'][-1]['name'],'input_validation')
            self.assertEqual(result['timings'][-1]['status'],'ERROR')
            events = [json.loads(row) for row in report.with_suffix('.progress.jsonl').read_text(encoding='utf-8').splitlines()]
            self.assertEqual(events[-1]['event'],'ERROR')
            self.assertFalse((path/'db.sqlite').exists())


if __name__=='__main__':
    unittest.main()
