"""Check period projection against the original aggregators and export boundaries."""
import copy
from decimal import Decimal
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import aggregate_elliot_wave_history_v2 as parent
import report_elliot_28pair_pips as report
from import_elliot_wave_history import import_collection
from persist_elliot_wave_history import persist_tracking
from Aggregate.test_aggregate_elliot_wave_history import observed_collection
from Aggregate.test_aggregate_elliot_subwave_history import SubwaveAggregationTests


class ReportTests(unittest.TestCase):
    def test_parent_projection_matches_original_and_preserves_source(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            source=root/'source'
            source.mkdir()
            database=root/'parent.sqlite'
            imported=import_collection(observed_collection(source,'linked'),database)
            tracked=persist_tracking(database,imported['collection_id'])
            full=parent.aggregate(database,tracked['tracking_run_id'])
            before=copy.deepcopy(full)
            for start,end in ((36000,54000),(36000,43200),(39600,54000),(43200,46800)):
                projected=report.project_parent(full,start,end)
                original=parent.aggregate(database,tracked['tracking_run_id'],start,end)
                self.assertEqual(parent.saved_summary(projected),parent.saved_summary(original))
                self.assertEqual(projected['adopted_waves'],original['adopted_waves'])
                self.assertEqual(projected['dispositions'],original['dispositions'])
            self.assertEqual(full,before)
            with self.assertRaises(ValueError):
                report.project_parent(full,0,54000)

    def test_subwave_projection_matches_original_boundaries_and_carryover(self):
        fixture=SubwaveAggregationTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        fixture.prepare()
        full=fixture.aggregate()
        before=copy.deepcopy(full)
        start=full['parameters']['period_start']
        end=full['parameters']['period_end_exclusive']
        for lower,upper in ((start,end),(start,54000),(54000,end),(end-3600,end)):
            projected=report.project_subwave(full,lower,upper)
            original=fixture.aggregate(start=lower,end=upper)
            self.assertEqual(projected['summary'],original['summary'])
            for key in ('records','shape_records'):
                self.assertEqual(projected['tracking_result'][key],original['tracking_result'][key])
        self.assertEqual(full,before)
        with self.assertRaises(ValueError):
            report.project_subwave(full,start-1,end)

    def test_empty_statistics_and_csv_keep_zero_distinct_from_missing(self):
        stats=report.exact_stats([],True)
        self.assertEqual(stats,dict(count=0,median=None,mean=None,p75=None,p90=None))
        text=report.csv_text([dict(count=0,median='',mean='0.0',note='a,b')])
        self.assertIn('0,,0.0,"a,b"',text)
        self.assertEqual(report.display(Decimal('87.45')),'87.5')

    def test_price_recalculation_rejects_wrong_saved_pips(self):
        item=dict(first_values=dict(start_price='1.0',end_price='1.0123',pip_size='0.0001',pips='123'))
        self.assertEqual(report.exact_stats([item],True)['median'],Decimal('123'))
        item['first_values']['pips']='122'
        with self.assertRaises(ValueError):
            report.exact_stats([item],True)

    def test_missing_read_only_database_is_not_created(self):
        with tempfile.TemporaryDirectory() as temporary:
            path=Path(temporary)/'missing.sqlite'
            with self.assertRaises(report.sqlite3.OperationalError):
                report.connect(path)
            self.assertFalse(path.exists())


if __name__=='__main__':
    unittest.main()
