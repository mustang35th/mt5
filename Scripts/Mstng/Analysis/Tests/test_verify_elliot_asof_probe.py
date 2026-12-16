"""Regression checks for snapshot completeness, future data and parent wave ranges."""

import copy
import csv
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from verify_elliot_asof_probe import FRAMES, HEADERS, compare, expected_legs, load, validate


def fixture():
    tables = {name: [] for name in HEADERS}
    run = dict.fromkeys(HEADERS["run"], "1")
    run.update(status="OK", symbol="USDJPY", requested_time="36000", evaluated_time="36000",
               delay_seconds="0", tick_msc="36000000", model_label="M1_OHLC",
               analysis_hash="a" * 64, tester_period="16385")
    tables["run"] = [run]
    for frame in FRAMES:
        row = dict.fromkeys(HEADERS["frames"], "1")
        row.update(frame=frame, frame_name=frame, status="OK", ohlc_audit="MATCH",
                   previous_time="32400", current_time="36000")
        tables["frames"].append(row)
        for index, (wave, price) in enumerate(((0, 100), (1, 102), (2, 101),
                                             (3, 103), (3, 102), (3, 104), (4, 103), (5, 105))):
            if frame != "16385" and index > 0:
                break
            point = dict.fromkeys(HEADERS["points"], "0")
            point.update(frame=frame, wave_index="0", point_index=str(index), elliot_index=str(wave),
                         time=str(3600 * (index + 1)), bar_index=str(9 - index), price=str(price),
                         is_peak=str(index % 2 == 1).lower(), is_added="false", is_correct="false",
                         is_motive="true", is_uptrend="true", wave_confirmed="false")
            tables["points"].append(point)
    # Hand-specified endpoints: the middle leg spans all three internal points.
    h1 = [row for row in tables["points"] if row["frame"] == "16385"]
    for start_index, end_index, pips in ((0, 1, 200), (2, 5, 300), (6, 7, 200)):
        start, end = h1[start_index], h1[end_index]
        row = dict.fromkeys(HEADERS["legs"], "0")
        row.update(wave_index="0", elliot_index=end["elliot_index"], status="OBSERVED", is_uptrend="true",
                   start_time=start["time"], end_time=end["time"], start_price=start["price"],
                   end_price=end["price"], pip_size="0.01", pips=str(pips), endpoint_segment_pips="0",
                   bars=str(end_index - start_index), elapsed_seconds=str(3600 * (end_index - start_index)),
                   start_added="false", end_added="false", start_correct="false", end_correct="false",
                   real_successor_in_wave="false", wave_confirmed="false", start_point_index=str(start_index),
                   end_point_index=str(end_index), constituent_points=str(end_index - start_index))
        tables["legs"].append(row)
    return tables


class ProbeTests(unittest.TestCase):
    def test_internal_third_wave_is_one_parent_leg(self):
        tables = fixture()
        self.assertEqual(validate(tables)["h1_parent_legs"], 3)
        self.assertEqual(set(expected_legs(tables["points"])), {("0", "0", "1"), ("0", "2", "5"), ("0", "6", "7")})

    def test_identical_snapshot_ignores_history_cache_size(self):
        first, second = fixture(), fixture()
        second["frames"][0]["available_bars"] = "9000"
        self.assertEqual(len(compare(first, second)), 64)

    def test_future_point_nan_and_missing_point_fail(self):
        for field, value in (("time", "36001"), ("price", "nan"), ("point_index", "9")):
            tables = fixture()
            tables["points"][0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                validate(tables)

    def test_failed_run_missing_frame_and_bad_ohlc_fail(self):
        for variant in range(3):
            tables = fixture()
            if variant == 0:
                tables["run"][0]["status"] = "ANALYSIS_FAILED"
            elif variant == 1:
                tables["frames"].pop()
            else:
                tables["frames"][0]["ohlc_audit"] = "OHLC_AUDIT_MISMATCH"
            with self.subTest(variant=variant), self.assertRaises(ValueError):
                validate(tables)

    def test_missing_duplicate_and_wrong_pips_legs_fail(self):
        for variant in range(3):
            tables = fixture()
            if variant == 0:
                tables["legs"].pop()
            elif variant == 1:
                tables["legs"].append(copy.deepcopy(tables["legs"][0]))
            else:
                tables["legs"][1]["pips"] = "100"
            with self.subTest(variant=variant), self.assertRaises(ValueError):
                validate(tables)

    def test_different_settings_or_points_do_not_compare_equal(self):
        for table, field, value in (("run", "analysis_hash", "b" * 64), ("points", "label", "changed")):
            first, second = fixture(), fixture()
            second[table][0][field] = value
            with self.subTest(table=table), self.assertRaisesRegex(ValueError, "comparison differs"):
                compare(first, second)

    def test_csv_roundtrip_and_truncated_row(self):
        with tempfile.TemporaryDirectory() as folder:
            run_path = Path(folder) / "test-run.csv"
            for name, rows in fixture().items():
                with (Path(folder) / f"test-{name}.csv").open("w", encoding="utf-8", newline="") as stream:
                    writer = csv.DictWriter(stream, fieldnames=HEADERS[name])
                    writer.writeheader()
                    writer.writerows(rows)
            self.assertEqual(validate(load(run_path))["h1_parent_legs"], 3)
            with (Path(folder) / "test-points.csv").open("a", encoding="utf-8") as stream:
                stream.write("16385,0\n")
            with self.assertRaisesRegex(ValueError, "field count"):
                load(run_path)


if __name__ == "__main__":
    unittest.main()
