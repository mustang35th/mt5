"""Validate/compare ElliotAsOfProbe CSVs without treating observed legs as confirmed.

Pass one or two *-run.csv paths. The other three CSVs must share each prefix.
Example: python verify_elliot_asof_probe.py first-run.csv second-run.csv --output result.json
Tester mode and date range must additionally be checked against the tester log.
"""

import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
import math
from pathlib import Path


HEADERS = {
    "run": "status symbol requested_time evaluated_time delay_seconds tick_msc model_label analysis_version analysis_hash wave_limit max_bars terminal_max_bars warmup_status warmup_bar tester_period".split(),
    "frames": "frame frame_name status history_status history_error required_start prepared_bars requested_bars available_bars first_date current_time current_open current_high current_low current_close previous_time previous_open previous_high previous_low previous_close is_buy waves ohlc_audit audit_minutes".split(),
    "points": "frame wave_index point_index elliot_index label sub_label time next_time bar_index price pips is_peak is_added is_correct is_motive is_uptrend wave_confirmed".split(),
    "legs": "wave_index elliot_index status is_uptrend start_time end_time start_price end_price pip_size pips endpoint_segment_pips bars elapsed_seconds start_added end_added start_correct end_correct real_successor_in_wave wave_confirmed start_point_index end_point_index constituent_points".split(),
}
FRAMES = ("49153", "32769", "16408", "16388", "16385")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def number(value):
    result = float(value)
    require(math.isfinite(result), f"non-finite number: {value}")
    return result


def truth(value):
    require(value in ("true", "false"), f"invalid boolean: {value}")
    return value == "true"


def load(run_path):
    run_path = Path(run_path)
    require(run_path.name.endswith("-run.csv"), "expected *-run.csv")
    prefix = str(run_path)[:-len("run.csv")]
    tables = {}
    for name, header in HEADERS.items():
        with Path(prefix + name + ".csv").open(encoding="utf-8-sig", newline="") as stream:
            reader = csv.reader(stream, strict=True)
            require(next(reader, None) == header, f"{name}: incompatible header")
            rows = []
            for line, values in enumerate(reader, 2):
                require(len(values) == len(header), f"{name}:{line}: field count")
                rows.append(dict(zip(header, values)))
            tables[name] = rows
    return tables


def expected_legs(points):
    """Collapse consecutive equal wave indexes (e.g. wave 3 i-v) into a parent leg."""
    groups = defaultdict(list)
    for point in points:
        if point["frame"] == "16385" and truth(point["is_motive"]):
            groups[point["wave_index"]].append(point)
    expected = {}
    for wave_index, group in groups.items():
        group.sort(key=lambda row: int(row["point_index"]))
        position = 1
        while position < len(group):
            end = group[position]
            if end["elliot_index"] not in ("1", "3", "5"):
                position += 1
                continue
            start = group[position - 1]
            while position + 1 < len(group) and group[position + 1]["elliot_index"] == end["elliot_index"]:
                position += 1
                end = group[position]
            key = (wave_index, start["point_index"], end["point_index"])
            expected[key] = (start, end)
            position += 1
    return expected


def validate(tables):
    require(len(tables["run"]) == 1, "run: expected exactly one completion record")
    run = tables["run"][0]
    require(run["status"] == "OK", f"probe failed: {run['status']}")
    actual = int(run["evaluated_time"])
    requested = int(run["requested_time"])
    require(requested > 0 and requested % 3600 == 0, "invalid requested time")
    require(0 <= actual - requested <= 60, "evaluation delay exceeds comparison limit (60s)")
    require(int(run["delay_seconds"]) == actual - requested, "delay does not match times")
    require(int(run["tick_msc"]) // 1000 == actual, "tick time differs from evaluation")
    require(run["tester_period"] == "16385", "expected H1 tester")
    require(run["model_label"] in ("M1_OHLC", "REAL_TICKS"), "unexpected model label")
    require(len(run["analysis_hash"]) == 64, "analysis hash missing")
    require(int(run["wave_limit"]) > 0, "invalid wave limit")
    require(tuple(row["frame"] for row in tables["frames"]) == FRAMES, "missing/duplicate/unordered frames")
    for row in tables["frames"]:
        require(row["status"] == "OK" and row["ohlc_audit"] == "MATCH", f"{row['frame_name']}: analysis/OHLC audit failed")
        require(0 < int(row["previous_time"]) < int(row["current_time"]) <= actual, "OHLC time invalid")
        require(int(row["audit_minutes"]) > 0 and int(row["waves"]) > 0, "empty analysis/audit")
        for prefix in ("current", "previous"):
            opening, high, low, close = (number(row[f"{prefix}_{field}"]) for field in ("open", "high", "low", "close"))
            require(0 < low <= min(opening, close) <= max(opening, close) <= high, "invalid OHLC prices")
    groups = defaultdict(list)
    for row in tables["points"]:
        require(row["frame"] in FRAMES, "unexpected point frame")
        require(0 < int(row["time"]) <= actual, "future/invalid point time")
        require(number(row["price"]) > 0 and int(row["bar_index"]) >= 0, "invalid point price/index")
        number(row["pips"])
        for field in ("is_peak", "is_added", "is_correct", "is_motive", "is_uptrend", "wave_confirmed"):
            truth(row[field])
        groups[(row["frame"], int(row["wave_index"]))].append(int(row["point_index"]))
    for row in tables["frames"]:
        frame = row["frame"]
        require(sorted(wave for period, wave in groups if period == frame) == list(range(int(row["waves"]))), "missing wave points")
    for indexes in groups.values():
        require(indexes == list(range(len(indexes))), "missing/duplicate/unordered point")
    expected = expected_legs(tables["points"])
    require(bool(expected), "no H1 motive legs; cannot validate extraction")
    seen = set()
    for row in tables["legs"]:
        key = (row["wave_index"], row["start_point_index"], row["end_point_index"])
        require(key in expected and key not in seen, "unexpected/duplicate parent leg")
        seen.add(key)
        start, end = expected[key]
        require(row["elliot_index"] == end["elliot_index"], "leg wave index mismatch")
        for prefix, point in (("start", start), ("end", end)):
            require(row[f"{prefix}_time"] == point["time"] and row[f"{prefix}_price"] == point["price"], "leg endpoint mismatch")
            require(row[f"{prefix}_added"] == point["is_added"] and row[f"{prefix}_correct"] == point["is_correct"], "leg endpoint flags mismatch")
        constituents = int(end["point_index"]) - int(start["point_index"])
        require(int(row["constituent_points"]) == constituents, "wrong constituent count")
        pip_size = number(row["pip_size"])
        require(pip_size > 0, "invalid pip size")
        require(row["status"] in ("OBSERVED", "VIRTUAL_ENDPOINT", "CORRECTED_ENDPOINT", "INCOMPLETE_ENDPOINT", "INVALID_SEGMENT"), "unknown leg status")
        require(int(row["bars"]) == int(start["bar_index"]) - int(end["bar_index"]), "wrong bar count")
        require(int(row["elapsed_seconds"]) == int(end["time"]) - int(start["time"]), "wrong elapsed time")
        if row["status"] != "INVALID_SEGMENT":
            require(int(end["time"]) > int(start["time"]) and int(row["bars"]) > 0, "invalid leg chronology")
            expected_pips = abs(number(end["price"]) - number(start["price"])) / pip_size
            require(abs(number(row["pips"]) - expected_pips) < 1e-6, "wrong parent leg pips")
        require(row["endpoint_segment_pips"] == end["pips"], "endpoint segment pips mismatch")
    require(seen == set(expected), "missing H1 parent legs")
    return {
        "symbol": run["symbol"], "requested_time": requested, "evaluated_time": actual,
        "points": len(tables["points"]), "h1_waves": int(tables["frames"][-1]["waves"]),
        "h1_parent_legs": len(seen), "leg_statuses": dict(Counter(row["status"] for row in tables["legs"])),
        "ohlc_audits": len(tables["frames"]),
    }


def comparable(tables):
    # Available-history counters may grow when the tester end date changes.
    excluded = {"available_bars", "first_date", "prepared_bars", "history_error"}
    run = tables["run"][0]
    return {
        "run": {key: run[key] for key in HEADERS["run"] if key not in ("warmup_status", "warmup_bar")},
        "frames": [{key: value for key, value in row.items() if key not in excluded} for row in tables["frames"]],
        "points": tables["points"], "legs": tables["legs"],
    }


def compare(first, second):
    validate(first)
    validate(second)
    left, right = comparable(first), comparable(second)
    for name in left:
        require(left[name] == right[name], f"comparison differs: {name}")
    return hashlib.sha256(json.dumps(left, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runs", nargs="+", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if len(args.runs) not in (1, 2):
        parser.error("provide one or two *-run.csv paths")
    try:
        tables = [load(path) for path in args.runs]
        report = {"status": "OK", "files": [str(path.resolve()) for path in args.runs], "runs": [validate(table) for table in tables]}
        if len(tables) == 2:
            report["comparison_sha256"] = compare(*tables)
            report["identical"] = True
    except (ValueError, OSError, csv.Error) as error:
        report = {"status": "FAILED", "error": str(error)}
    text = json.dumps(report, ensure_ascii=False, indent=2)
    if args.output:
        args.output.write_text(text + "\n", encoding="utf-8")
    print(text)
    return int(report["status"] != "OK")


if __name__ == "__main__":
    raise SystemExit(main())
