"""Summarize collector timings and optionally compare a finished run to a baseline.

FRAME rows are nested details, never additional observation time. Units are
microseconds in CSV and milliseconds in the report. Tester tick generation,
warmup and diagnostic output are excluded from observation time; check logs too.
"""

import argparse
from collections import Counter, defaultdict
import csv
import json
from pathlib import Path
from statistics import mean, median

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from verify_elliot_asof_probe import FRAMES, comparable, compare, load


STAGES = "prepare_us analysis_us audit_us write_us open_us flush_us close_us other_us".split()
HEADER = ["kind", "anchor_time", "frame", "status", *STAGES, "total_us", "requested_bars", "audit_minutes"]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_csv(path, header=None):
    with Path(path).open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, strict=True)
        if header is not None:
            require(reader.fieldnames == header, f"incompatible header: {path}")
        rows = list(reader)
        require(all(None not in row and None not in row.values() for row in rows), f"truncated row: {path}")
        return rows


def summarize(rows):
    require(bool(rows), "no timing observations")
    groups = defaultdict(list)
    for original in rows:
        row = dict(original)
        require(set(row) == set(HEADER), "invalid timing columns")
        require(row["kind"] in ("FRAME", "OBSERVATION"), "invalid timing kind")
        for key in ["anchor_time", *STAGES, "total_us", "requested_bars", "audit_minutes"]:
            row[key] = int(row[key])
            # CopyRates can return -1; preserve that diagnostic on failed audits.
            require(row[key] >= 0 or key == "audit_minutes", f"negative timing/count: {key}")
        require(sum(row[key] for key in STAGES) == row["total_us"], "stage total differs")
        groups[row["anchor_time"]].append(row)

    observations = []
    frames = defaultdict(list)
    for anchor, group in sorted(groups.items()):
        detail = [row for row in group if row["kind"] == "FRAME"]
        overall = [row for row in group if row["kind"] == "OBSERVATION"]
        require(len(overall) == 1 and overall[0]["frame"] == "0", f"duplicate/missing observation: {anchor}")
        require(Counter(row["frame"] for row in detail) == Counter(FRAMES), f"duplicate/missing frames: {anchor}")
        observation = overall[0]
        for key in STAGES[:3]:
            require(sum(row[key] for row in detail) == observation[key], f"frame sum differs: {anchor} {key}")
        require(sum(row["write_us"] for row in detail) <= observation["write_us"], "frame write exceeds total")
        require(all(row[key] == 0 for row in detail for key in STAGES[4:]), "invalid frame storage/other")
        observations.append(observation)
        for row in detail:
            frames[row["frame"]].append(row)

    total = sum(row["total_us"] for row in observations)
    stages = {key.removesuffix("_us"): {
        "total_ms": sum(row[key] for row in observations) / 1000,
        "percent": 100 * sum(row[key] for row in observations) / total if total else 0,
    } for key in STAGES}
    times = [row["total_us"] / 1000 for row in observations]
    return {
        "observations": len(observations),
        "statuses": dict(Counter(row["status"] for row in observations)),
        "total_ms": total / 1000, "mean_ms": mean(times), "median_ms": median(times), "max_ms": max(times),
        "stages": stages,
        "frames": {frame: {
            "statuses": dict(Counter(row["status"] for row in group)),
            "stages_ms": {key.removesuffix("_us"): sum(row[key] for row in group) / 1000 for key in STAGES[:4]},
            "max_requested_bars": max(row["requested_bars"] for row in group),
            "max_audit_minutes": max(row["audit_minutes"] for row in group),
        } for frame, group in frames.items()},
        "anchors": {str(row["anchor_time"]): row["status"] for row in observations},
    }


def verify_collection(timing_path, summary, baseline_index=None):
    """Require finished index coverage before claiming a complete profile."""
    prefix = str(timing_path).removesuffix("timing.csv")
    collection = read_csv(prefix + "collection.csv")
    require(len(collection) == 1 and collection[0]["status"] == "FINISHED", "collection not FINISHED")
    index = read_csv(prefix + "index.csv")
    by_anchor = {row["anchor_time"]: row for row in index}
    require(len(by_anchor) == len(index), "duplicate index anchor")
    require({anchor: row["status"] for anchor, row in by_anchor.items()} == summary["anchors"], "timing/index coverage differs")
    require(int(collection[0]["snapshots"]) == len(index), "collection count differs")
    require(int(collection[0]["failures"]) == sum(row["status"] != "OK" for row in index), "failure count differs")
    start, end = int(collection[0]["start_time"]), int(collection[0]["end_time"])
    require(start < end and all(start <= int(anchor) < end for anchor in by_anchor), "invalid collection range")
    result = {"status": "FINISHED", "start": start, "end": end, "baseline_comparison": "NOT_RUN"}
    if baseline_index is None:
        return result

    baseline = [row for row in read_csv(baseline_index) if start <= int(row["anchor_time"]) < end]
    baseline_by_anchor = {row["anchor_time"]: row for row in baseline}
    require(len(baseline_by_anchor) == len(baseline), "duplicate baseline anchor")
    require(set(baseline_by_anchor) == set(by_anchor), "baseline anchor coverage differs")
    checked = Counter()
    differences = []
    for anchor, row in by_anchor.items():
        previous = baseline_by_anchor[anchor]
        try:
            require(row["status"] == previous["status"], "index status differs")
            require(row["closed_bar_time"] == previous["closed_bar_time"] and
                    row["evaluated_time"] == previous["evaluated_time"], "index time differs")
            from elliot_probe_monthly import load_observation
            first = load_observation(Path(baseline_index).parent, previous)
            second = load_observation(Path(timing_path).parent, row)
            require(first["run"][0]["status"] == second["run"][0]["status"] == row["status"], "run status differs")
            if row["status"] == "OK":
                compare(first, second)
                checked["ok_validated_equal"] += 1
            else:
                require(comparable(first) == comparable(second), "failed snapshot differs")
                checked["failed_equal_not_adopted"] += 1
        except (ValueError, OSError, csv.Error) as error:
            differences.append({"anchor": anchor, "error": str(error)})
    result.update(baseline_comparison="EQUAL" if not differences else "DIFFERENT",
                  checked=dict(checked), differences=differences)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("timing", type=Path)
    parser.add_argument("--baseline-index", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        require(args.timing.name.endswith("-timing.csv"), "expected *-timing.csv")
        report = summarize(read_csv(args.timing, HEADER))
        report["collection"] = verify_collection(args.timing, report, args.baseline_index)
        report.pop("anchors")
        report["status"] = "OK"
        if report["collection"]["baseline_comparison"] == "DIFFERENT":
            report["status"] = "FAILED"
    except (ValueError, OSError, csv.Error) as error:
        report = {"status": "FAILED", "error": str(error)}
    text = json.dumps(report, ensure_ascii=False, indent=2)
    if args.output:
        args.output.write_text(text + "\n", encoding="utf-8")
    print(text)
    return 0 if report["status"] == "OK" else 1


if __name__ == "__main__":
    raise SystemExit(main())
