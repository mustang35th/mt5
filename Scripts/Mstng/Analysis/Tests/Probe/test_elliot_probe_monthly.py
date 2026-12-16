"""Check monthly boundaries, lossless observations, DB roundtrips and corruption."""

import csv
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import shutil
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Probe"))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import archive_elliot_probe_files as archive
from elliot_probe_monthly import MONTHLY_FIELDS, index_rows, load_observation
import import_elliot_wave_history as importer
from Persistence.test_track_elliot_wave_history import collection, write_rows
from track_elliot_wave_history import track
from verify_elliot_asof_probe import HEADERS, load


def monthly_copy(index, destination):
    """Independent fixture writer: concatenate raw table bodies, record byte spans."""
    destination.mkdir()
    prefix = index.name[:-len('index.csv')]
    with index.open(encoding='utf-8', newline='') as stream:
        rows = list(csv.DictReader(stream))
    output = []
    for original in rows:
        row = dict(original, storage_format='MONTHLY_V1')
        month = datetime.fromtimestamp(int(row['anchor_time']), timezone.utc).strftime('%Y%m')
        row['run_file'] = prefix + month + '-run.csv'
        for role in HEADERS:
            data = (index.parent / (original['run_file'][:-len('run.csv')] + role + '.csv')).read_bytes()
            header, body = data.split(b'\n', 1)
            target = destination / (prefix + month + '-' + role + '.csv')
            with target.open('ab') as stream:
                if stream.tell() == 0:
                    stream.write(header + b'\n')
                row[role + '_offset'] = str(stream.tell())
                row[role + '_bytes'] = str(len(body))
                stream.write(body)
        output.append(row)
    write_rows(destination / index.name, MONTHLY_FIELDS, output)
    shutil.copy2(index.with_name(prefix + 'collection.csv'), destination / (prefix + 'collection.csv'))
    return destination / index.name


class MonthlyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.legacy = self.root / 'legacy'
        self.legacy.mkdir()
        self.index = collection(self.legacy)
        self.database = self.root / 'monthly.sqlite'

    def monthly(self):
        return monthly_copy(self.index, self.root / 'monthly')

    def test_same_month_db_track_restore_and_resume_match_legacy(self):
        index = self.monthly()
        self.assertEqual(len(list(index.parent.glob('*.csv'))), 6)
        legacy_rows, _ = index_rows(self.index.read_bytes())
        rows, monthly = index_rows(index.read_bytes())
        self.assertTrue(monthly)
        for before, after in zip(legacy_rows, rows):
            self.assertEqual(load(self.legacy / before['run_file']), load_observation(index.parent, after))
        first = importer.import_collection(index, self.database, max_new_observations=1)
        self.assertEqual(first['status'], 'IMPORTING')
        second = importer.import_collection(index, self.database)
        self.assertEqual((second['status'], second['inserted'], second['reused']), ('READY', 1, 1))
        self.assertEqual(importer.verify_collection(self.database, second['collection_id'])['successful'], 2)
        for field in ('states', 'events', 'event_counts', 'wave_number_links'):
            self.assertEqual(track(self.index)[field], track(index)[field])
        restored = Path(importer.restore_collection(self.database, second['collection_id'], self.root / 'restored')['index'])
        self.assertEqual(track(restored)['states'], track(self.index)['states'])
        self.assertEqual(importer.import_collection(restored, self.root / 'restored.sqlite')['status'], 'READY')

    def test_month_boundary_resets_offsets_and_keeps_utf8_bytes(self):
        rows, _ = index_rows(self.index.read_bytes())
        for row, anchor in zip(rows, (2674800, 2678400)):
            tables = load(self.legacy / row['run_file'])
            tables['run'][0].update(requested_time=str(anchor), evaluated_time=str(anchor), tick_msc=str(anchor * 1000), warmup_status='準備完了')
            for frame in tables['frames']:
                frame.update(current_time=str(anchor), previous_time=str(anchor - 3600))
            for role, fields in HEADERS.items():
                write_rows(self.legacy / (row['run_file'][:-len('run.csv')] + role + '.csv'), fields, tables[role])
            row.update(anchor_time=str(anchor), evaluated_time=str(anchor), closed_bar_time=str(anchor - 3600))
        write_rows(self.index, importer.INDEX_FIELDS, rows)
        write_rows(self.legacy / 'series-collection.csv', importer.COLLECTION_FIELDS, [dict(status='FINISHED', start_time=2674800, end_time=2682000, last_anchor=2678400, snapshots=2, failures=0)])
        index = self.monthly()
        self.assertEqual(len(list(index.parent.glob('*.csv'))), 10)
        monthly_rows, _ = index_rows(index.read_bytes())
        self.assertNotEqual(monthly_rows[0]['run_file'], monthly_rows[1]['run_file'])
        self.assertEqual(monthly_rows[0]['run_offset'], monthly_rows[1]['run_offset'])
        self.assertEqual(load_observation(index.parent, monthly_rows[1])['run'][0]['warmup_status'], '準備完了')
        self.assertEqual(importer.import_collection(index, self.database)['status'], 'READY')

    def test_failed_observation_empty_ranges_remain_failed(self):
        collection(self.legacy, 'failed')
        for role in ('frames', 'points', 'legs'):
            write_rows(self.legacy / ('series-39600-' + role + '.csv'), HEADERS[role], [])
        index = self.monthly()
        result = importer.import_collection(index, self.database)
        self.assertEqual((result['status'], result['failed']), ('PARTIAL', 1))
        rows, _ = index_rows(index.read_bytes())
        self.assertEqual(rows[1]['points_bytes'], '0')
        self.assertEqual(load_observation(index.parent, rows[1])['points'], [])
        self.assertEqual(importer.verify_collection(self.database, result['collection_id'])['failed'], 1)

    def test_overlaps_gaps_wrong_month_and_unsafe_names_rejected(self):
        index = self.monthly()
        original = index.read_bytes()
        for field, value in (('points_offset', '0'), ('points_offset', '99999999'), ('points_bytes', '-1'),
                             ('run_file', '../escape-run.csv'), ('run_file', 'series-197002-run.csv'), ('storage_format', 'UNKNOWN')):
            with self.subTest(field=field, value=value):
                rows, _ = index_rows(original)
                rows[1][field] = value
                write_rows(index, MONTHLY_FIELDS, rows)
                with self.assertRaises(ValueError):
                    importer.build_manifest(index)

    def test_truncation_unindexed_tail_and_missing_file_rejected(self):
        index = self.monthly()
        path = index.parent / 'series-197001-points.csv'
        original = path.read_bytes()
        for data in (original[:-5], original + b'unindexed\r\n'):
            path.write_bytes(data)
            with self.assertRaisesRegex(ValueError, 'truncated|unindexed'):
                importer.build_manifest(index)
        path.unlink()
        with self.assertRaises(FileNotFoundError):
            importer.build_manifest(index)

    def test_source_change_after_manifest_is_rejected(self):
        index = self.monthly()
        item = importer.build_manifest(index)['snapshots'][0]
        path = index.parent / item['files']['run']['name']
        path.write_bytes(path.read_bytes().replace(b'USDJPY', b'EURJPY'))
        with self.assertRaisesRegex(ValueError, 'source changed'):
            importer.read_payload(index.parent, item)

    def test_timing_comparison_accepts_monthly_and_legacy_sources(self):
        from summarize_elliot_probe_timing import summarize, verify_collection
        from Probe.test_summarize_elliot_probe_timing import timing_rows
        index = self.monthly()
        timing = timing_rows()
        extra = timing_rows()
        for row in extra:
            row['anchor_time'] = '39600'
        report = verify_collection(index.with_name('series-timing.csv'), summarize(timing + extra), self.index)
        self.assertEqual(report['baseline_comparison'], 'EQUAL')
        self.assertEqual(report['checked']['ok_validated_equal'], 2)

    def test_monthly_archive_restores_exact_source_hash(self):
        prefix = 'elliot-series-USDJPY-36000-123-'
        for path in list(self.legacy.iterdir()):
            data = path.read_bytes().replace(b'series-', prefix.encode())
            path.unlink()
            (self.legacy / path.name.replace('series-', prefix)).write_bytes(data)
        self.index = self.legacy / (prefix + 'index.csv')
        common = self.root / 'Common'
        (common / 'ElliotAsOfProbe').mkdir(parents=True)
        index = monthly_copy(self.index, common / 'ElliotAsOfProbe' / prefix)
        result = importer.import_collection(index, self.database)
        report = self.root / 'verified.json'
        archive.save(report, importer.verify_collection(self.database, result['collection_id']))
        inventory = self.root / 'inventory.json'
        archive.save(inventory, [dict(index_name=index.name, id=result['collection_id'], import_status=result['status'],
            source_hash=result['source_hash'], database=str(self.database), verification_reports=[str(report)])])
        plan = self.root / 'plan.json'
        self.assertEqual(archive.prepare(common, inventory, plan)['files'], 6)
        archive.pack(plan)
        archive.cleanup(plan)
        run = json.loads(plan.read_text())['runs'][0]
        destination = self.root / 'restored-monthly'
        archive.restore(Path(run['archive']), destination)
        manifest = importer.build_manifest(destination / index.name)
        self.assertEqual(hashlib.sha256(importer.canonical(manifest).encode()).hexdigest(), result['source_hash'])


if __name__ == '__main__':
    unittest.main()
