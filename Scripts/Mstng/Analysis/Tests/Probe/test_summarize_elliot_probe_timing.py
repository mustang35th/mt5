"""Check timing accounting, completeness and baseline mismatch detection."""

import copy
import csv
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Probe"))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from summarize_elliot_probe_timing import HEADER, summarize, verify_collection
from Probe.test_verify_elliot_asof_probe import fixture
from verify_elliot_asof_probe import FRAMES, HEADERS


def timing_rows():
    rows = []
    for frame in FRAMES:
        row = dict.fromkeys(HEADER, "0")
        row.update(kind="FRAME", anchor_time="36000", frame=frame, status="OK",
                   prepare_us="10", analysis_us="20", audit_us="30", write_us="40",
                   total_us="100", requested_bars="300", audit_minutes="60")
        rows.append(row)
    row = dict.fromkeys(HEADER, "0")
    row.update(kind="OBSERVATION", anchor_time="36000", status="OK", prepare_us="50",
               analysis_us="100", audit_us="150", write_us="250", open_us="30",
               flush_us="70", close_us="20", other_us="130", total_us="800")
    return rows + [row]


def write_csv(path, header, rows):
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, header)
        writer.writeheader()
        writer.writerows(rows)


def collection_files(folder, prefix, tables):
    index = folder / (prefix + "index.csv")
    write_csv(index, "anchor_time closed_bar_time evaluated_time status run_file".split(),
              [dict(anchor_time="36000", closed_bar_time="32400", evaluated_time="36000",
                    status="OK", run_file=prefix + "36000-run.csv")])
    write_csv(folder / (prefix + "collection.csv"), "status start_time end_time last_anchor snapshots failures".split(),
              [dict(status="FINISHED", start_time="36000", end_time="39600", last_anchor="36000",
                    snapshots="1", failures="0")])
    for name, header in HEADERS.items():
        write_csv(folder / (prefix + "36000-" + name + ".csv"), header, tables[name])
    return index


class TimingTests(unittest.TestCase):
    def test_frames_are_not_double_counted(self):
        report = summarize(timing_rows())
        self.assertEqual(report["total_ms"], 0.8)
        self.assertEqual(report["observations"], 1)
        self.assertAlmostEqual(sum(stage["percent"] for stage in report["stages"].values()), 100)
        self.assertEqual(report["stages"]["analysis"]["percent"], 12.5)

    def test_missing_duplicate_or_truncated_rows_rejected(self):
        variants = [timing_rows()[:-1], timing_rows()[1:], timing_rows() + [timing_rows()[0]]]
        truncated = timing_rows()
        truncated[0].pop("total_us")
        variants.append(truncated)
        for rows in variants:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                summarize(rows)

    def test_inconsistent_timings_rejected(self):
        for field, value in (("analysis_us", "-1"), ("total_us", "99"), ("kind", "BOGUS")):
            rows = timing_rows()
            rows[0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                summarize(rows)
        rows = timing_rows()
        rows[0].update(prepare_us="11", analysis_us="19")
        with self.assertRaisesRegex(ValueError, "frame sum"):
            summarize(rows)

    def test_copyrates_negative_count_preserved(self):
        rows = timing_rows()
        rows[0].update(audit_minutes="-1", status="M1_AUDIT_HISTORY_MISSING")
        rows[-1]["status"] = "M1_AUDIT_HISTORY_MISSING"
        report = summarize(rows)
        self.assertEqual(report["frames"][FRAMES[0]]["max_audit_minutes"], -1)
        self.assertEqual(report["statuses"], {"M1_AUDIT_HISTORY_MISSING": 1})

    def test_finished_comparison_detects_point_changes(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            baseline = collection_files(folder, "before-", fixture())
            collection_files(folder, "after-", fixture())
            path = folder / "after-timing.csv"
            report = summarize(timing_rows())
            result = verify_collection(path, report, baseline)
            self.assertEqual(result["baseline_comparison"], "EQUAL")
            changed = copy.deepcopy(fixture())
            changed["points"][0]["label"] = "changed"
            collection_files(folder, "after-", changed)
            result = verify_collection(path, report, baseline)
            self.assertEqual(result["baseline_comparison"], "DIFFERENT")
            self.assertEqual(result["differences"][0]["anchor"], "36000")

    def test_unfinished_or_missing_index_not_complete(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            index = collection_files(folder, "test-", fixture())
            path = folder / "test-timing.csv"
            report = summarize(timing_rows())
            collection = folder / "test-collection.csv"
            collection.write_text(collection.read_text().replace("FINISHED", "RANGE_NOT_FINISHED"))
            with self.assertRaisesRegex(ValueError, "not FINISHED"):
                verify_collection(path, report)
            collection_files(folder, "test-", fixture())
            index.write_text(index.read_text().splitlines()[0] + "\n")
            with self.assertRaisesRegex(ValueError, "coverage differs"):
                verify_collection(path, report)


if __name__ == "__main__":
    unittest.main()
