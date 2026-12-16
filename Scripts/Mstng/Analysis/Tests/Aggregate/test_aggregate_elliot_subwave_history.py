"""Check persisted V3 decisions, period boundaries, atomic publication and corruption detection."""

import csv
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import aggregate_elliot_subwave_history as aggregate_writer
from import_elliot_wave_history import import_collection
from persist_elliot_subwave_history import connect_database, register_source
from persist_elliot_subwave_tracking import persist_tracking, TRACKING_TABLES
from Persistence.test_persist_elliot_subwave_tracking import source_collection
from Persistence.test_track_elliot_wave_history import write_rows
from verify_elliot_asof_probe import HEADERS


class SubwaveAggregationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root/'parent.sqlite'
        self.database = self.root/'subwave.sqlite'

    def prepare(self, tail=('incomplete','complete'), limit=None):
        folder = self.root/'csv'
        folder.mkdir()
        steps = ['lost'] * 7 + list(tail)
        index = source_collection(folder, steps)
        for offset in range(7, len(steps)):
            for name, fields in (('points',('time',)), ('legs',('start_time','end_time'))):
                path = folder/f'sub-{36000 + offset * 3600}-{name}.csv'
                with path.open(encoding='utf-8-sig', newline='') as stream:
                    rows = list(csv.DictReader(stream))
                for row in rows:
                    if name == 'legs' or row['frame'] == '16385':
                        for field in fields:
                            row[field] = str(int(row[field]) + 28800)
                write_rows(path, HEADERS[name], rows)
        import_collection(index, self.source)
        register_source(self.source, self.database)
        return persist_tracking(self.database, 1, self.source, max_new_observations=limit)

    def aggregate(self, **kwargs):
        return aggregate_writer.aggregate(self.database, 1, self.source, **kwargs)

    def connect(self):
        connection = connect_database(self.database)
        self.addCleanup(connection.close)
        return connection

    def tracking_rows(self):
        connection = self.connect()
        return {table:[tuple(row) for row in connection.execute(f'SELECT * FROM {table} ORDER BY id')]
                for table in TRACKING_TABLES}

    def test_roundtrip_preserves_tracking_and_source_and_repeat_bytes(self):
        tracking = self.prepare()
        source_before = self.source.read_bytes()
        rows_before = self.tracking_rows()
        result = self.aggregate()
        self.assertEqual(result['tracking_result'], tracking['tracking_result'])
        summary = result['summary']
        self.assertEqual(summary['shape_summary']['overall']['count'], 2)
        self.assertEqual(summary['tracking_summary']['overall']['count'], 1)
        self.assertEqual(summary['shape_members'], 2)
        self.assertEqual(summary['by_endpoint_month']['1970-01'], summary['shape_summary'])
        before = self.database.read_bytes()
        repeated = self.aggregate()
        self.assertTrue(repeated['reused'])
        self.assertEqual(repeated['aggregation_run_id'], result['aggregation_run_id'])
        for source, scope in ((None,'INTERNAL'), (self.source,'SOURCE_REPLAY')):
            checked = aggregate_writer.verify_aggregation(self.database, result['aggregation_run_id'], source)
            self.assertEqual(checked['verification_scope'], scope)
            self.assertEqual(checked['summary'], summary)
        self.assertEqual(self.database.read_bytes(), before)
        self.assertEqual(self.source.read_bytes(), source_before)
        self.assertEqual(self.tracking_rows(), rows_before)

    def test_period_carryover_and_half_open_boundaries_keep_same_cutoff(self):
        self.prepare()
        full = self.aggregate()
        early = self.aggregate(end=54000)
        self.assertEqual(early['summary']['shape_summary']['overall']['count'], 0)
        self.assertEqual(len(early['summary']['carryover_shapes']), 2)
        self.assertEqual(early['parameters']['classification_cutoff'], full['parameters']['classification_cutoff'])
        connection = self.connect()
        buckets = [row[0] for row in connection.execute('SELECT period_bucket FROM subwave_shape_items WHERE aggregation_run_id=?', (early['aggregation_run_id'],))]
        self.assertEqual(buckets, ['CARRYOVER','CARRYOVER'])
        lower = self.aggregate(start=43200)
        self.assertEqual(lower['summary']['shape_summary']['overall']['count'], 2)
        upper = self.aggregate(end=43200)
        self.assertEqual(len(upper['summary']['carryover_shapes']), 0)
        self.assertEqual([row['first_completion'] for row in lower['tracking_result']['records']],
                         [row['first_completion'] for row in full['tracking_result']['records']])

    def test_gap_reference_is_separate_and_trailing_failure_has_two_cutoffs(self):
        self.prepare(('incomplete','failed','complete','failed'))
        result = self.aggregate()
        self.assertEqual(result['data_quality'], 'PARTIAL')
        self.assertEqual(result['summary']['shape_summary']['overall']['count'], 2)
        self.assertEqual(result['summary']['tracking_summary']['overall']['count'], 0)
        self.assertEqual(result['summary']['shape_gap_free_summary']['overall']['count'], 0)
        config = result['parameters']
        self.assertEqual(config['processed_cutoff_sequence'], 11)
        self.assertEqual(config['classification_cutoff']['sequence_no'], 10)
        self.assertEqual(aggregate_writer.verify_aggregation(self.database, result['aggregation_run_id'])['summary'], result['summary'])

    def test_atomic_failure_leaves_no_aggregation_and_retry_succeeds(self):
        self.prepare()
        rows_before = self.tracking_rows()
        original = aggregate_writer.store_items
        def interrupted(*args, **kwargs):
            original(*args, **kwargs)
            raise RuntimeError('interrupted publication')
        with patch.object(aggregate_writer, 'store_items', new=interrupted):
            with self.assertRaisesRegex(RuntimeError, 'interrupted'):
                self.aggregate()
        connection = self.connect()
        for table in ('subwave_aggregation_runs','subwave_shape_items','subwave_shape_members','subwave_tracking_items'):
            self.assertEqual(connection.execute(f'SELECT count(*) FROM {table}').fetchone()[0], 0)
        self.assertEqual(self.tracking_rows(), rows_before)
        self.assertFalse(self.aggregate()['reused'])

    def test_corrupted_summary_decisions_and_members_are_rejected(self):
        self.prepare()
        self.aggregate()
        connection = self.connect()
        changes = (
            "UPDATE subwave_aggregation_runs SET summary_json='{}'",
            "UPDATE subwave_shape_items SET exclusion_reasons_json='[]',disposition='EXCLUDED'",
            "DELETE FROM subwave_shape_members",
            "UPDATE subwave_tracking_items SET revisions=revisions+1",
            "UPDATE subwave_candidate_observations SET candidate_hash='wrong'",
        )
        for statement in changes:
            with self.subTest(statement=statement):
                snapshot = self.database.read_bytes()
                connection.execute(statement)
                connection.commit()
                corrupt = self.database.read_bytes()
                with self.assertRaises(ValueError):
                    aggregate_writer.verify_aggregation(self.database, 1)
                with self.assertRaises(ValueError):
                    self.aggregate()
                self.assertEqual(self.database.read_bytes(), corrupt)
                connection.close()
                self.database.write_bytes(snapshot)
                connection = self.connect()

    def test_incomplete_and_failed_tracking_cannot_publish(self):
        self.prepare(limit=8)
        with self.assertRaisesRegex(ValueError, 'READY'):
            self.aggregate()
        persist_tracking(self.database, 1, self.source)
        connection = self.connect()
        connection.execute("UPDATE subwave_tracking_runs SET status='FAILED'")
        connection.commit()
        with self.assertRaisesRegex(ValueError, 'READY'):
            self.aggregate()
        self.assertEqual(connection.execute('SELECT count(*) FROM subwave_aggregation_runs').fetchone()[0], 0)

    def test_invalid_period_rejected_without_publication(self):
        self.prepare()
        for start, end in ((36000,36000), (0,54000), (36000,72000)):
            with self.subTest(start=start, end=end):
                with self.assertRaisesRegex(ValueError, 'period'):
                    self.aggregate(start=start, end=end)
        self.assertEqual(self.connect().execute('SELECT count(*) FROM subwave_aggregation_runs').fetchone()[0], 0)

    def test_internal_verification_without_original_does_not_claim_source_replay(self):
        self.prepare()
        self.aggregate()
        self.source.rename(self.root/'moved.sqlite')
        result = aggregate_writer.verify_aggregation(self.database, 1)
        self.assertEqual(result['verification_scope'], 'INTERNAL')


if __name__ == '__main__':
    unittest.main()
