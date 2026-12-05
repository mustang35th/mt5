"""Track H1 motive-leg revisions from ElliotAsOfProbe's *-index.csv.

Completion means a real, uncorrected opposite successor was observed on closed
bars. It is not a repaint-free guarantee. Initial historical completions and
completions seen after gaps are distinct from continuously observed transitions.
Usage: python track_elliot_wave_history.py path-index.csv --output history.json
"""

import argparse
from collections import Counter, defaultdict
import csv
import json
from pathlib import Path

from verify_elliot_asof_probe import load, number, require, truth, validate


def read_rows(path, fields):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        require(reader.fieldnames == fields.split(), f"invalid header: {path.name}")
        rows = list(reader)
    require(all(None not in row and None not in row.values() for row in rows), f"incomplete CSV: {path.name}")
    return rows


def real_closed(point, anchor):
    return (0 < int(point["time"]) < anchor and not truth(point["is_added"])
            and not truth(point["is_correct"]))


def has_successor(leg, waves, anchor):
    group = waves[leg["wave_index"]]
    start = group[int(leg["start_point_index"])]
    end = group[int(leg["end_point_index"])]
    if leg["status"] != "OBSERVED" or not real_closed(start, anchor) or not real_closed(end, anchor):
        return False
    candidates = []
    next_index = int(leg["end_point_index"]) + 1
    if next_index < len(group):
        following = group[next_index]
        if int(following["elliot_index"]) == int(leg["elliot_index"]) + 1:
            candidates.append(following)
    elif leg["elliot_index"] == "5":
        # Wave 5 may finish at the origin of a separate corrective Wave.
        for other in waves.values():
            if len(other) < 2 or truth(other[0]["is_motive"]):
                continue
            origin, following = other[:2]
            if (origin["time"] == end["time"] and origin["price"] == end["price"]
                    and real_closed(origin, anchor) and origin["is_uptrend"] != leg["is_uptrend"]
                    and following["elliot_index"] == "1"):
                candidates.append(following)
    for following in candidates:
        if (real_closed(following, anchor) and int(following["time"]) > int(end["time"])
                and truth(following["is_peak"]) != truth(end["is_peak"])):
            delta = number(end["price"]) - number(following["price"])
            if (truth(end["is_peak"]) and delta > 0) or (not truth(end["is_peak"]) and delta < 0):
                return True
    return False


def observations(tables, anchor):
    waves = defaultdict(list)
    for point in tables["points"]:
        if point["frame"] == "16385":
            waves[point["wave_index"]].append(point)
    for group in waves.values():
        group.sort(key=lambda point: int(point["point_index"]))
    result = defaultdict(list)
    for leg in tables["legs"]:
        direction = "UP" if truth(leg["is_uptrend"]) else "DOWN"
        key = f"H1:{direction}:{leg['elliot_index']}:{leg['start_time']}"
        item = {field: leg[field] for field in (
            "elliot_index", "is_uptrend", "start_time", "end_time", "start_price", "end_price",
            "pip_size", "pips", "status", "start_added", "end_added", "start_correct", "end_correct",
            "constituent_points")}
        item["complete"] = has_successor(leg, waves, anchor)
        result[key].append(item)
    return result


class Tracker:
    """Maintain stable origin identities; never use shifting wave-list indexes as IDs."""

    def __init__(self):
        self.states = {}
        self.events = []

    def emit(self, kind, anchor, key="", **details):
        self.events.append(dict(event=kind, observed_at=anchor, key=key, **details))

    def gap(self, anchor, reason):
        self.emit("GAP", anchor, reason=reason)
        for state in self.states.values():
            state["active"] = False

    def accept(self, anchor, items):
        present = set()
        for key, candidates in sorted(items.items()):
            present.add(key)
            if len(candidates) != 1:
                self.emit("AMBIGUOUS", anchor, key)
                if key in self.states:
                    self.states[key]["active"] = False
                continue
            current = candidates[0]
            previous = self.states.get(key)
            signature = {field: value for field, value in current.items() if field != "complete"}
            new = previous is None
            continuous = previous is not None and previous["active"]
            changed = previous is not None and signature != previous["values"]
            prior_complete = previous is not None and previous["complete"]
            version = 1 if new else previous["version"] + int(changed)
            completed_at = 0 if new else previous["completion_observed_at"]
            known = False if new else previous["completion_transition_known"]
            if new:
                self.emit("DISCOVERED", anchor, key, version=version, values=signature)
            elif not continuous:
                self.emit("REAPPEARED", anchor, key, version=version)
            if changed:
                self.emit("UPDATED", anchor, key, version=version, before=previous["values"], after=signature)
            if continuous and prior_complete and (changed or not current["complete"]):
                self.emit("REOPENED", anchor, key, version=version)
            if changed or not continuous or not current["complete"]:
                completed_at = 0
                known = False
            if current["complete"] and (new or changed or not continuous or not prior_complete):
                completed_at = anchor
                known = continuous and not prior_complete
                if new:
                    kind = "BASELINE_COMPLETE"
                elif not continuous:
                    kind = "COMPLETE_AFTER_GAP"
                elif prior_complete:
                    kind = "REVISED_COMPLETE"
                else:
                    kind = "COMPLETED"
                self.emit(kind, anchor, key, version=version, values=signature)
            self.states[key] = dict(first_seen=anchor if new else previous["first_seen"],
                last_seen=anchor, version=version, active=True, complete=current["complete"],
                completion_observed_at=completed_at, completion_transition_known=known, values=signature)
        for key, state in self.states.items():
            if state["active"] and key not in present:
                state["active"] = False
                self.emit("LOST", anchor, key, version=state["version"])


def track(index_path):
    index_path = Path(index_path).resolve()
    require(index_path.name.endswith("-index.csv"), "expected *-index.csv")
    collection_path = index_path.with_name(index_path.name[:-len("index.csv")] + "collection.csv")
    completion = read_rows(collection_path, "status start_time end_time last_anchor snapshots failures")
    require(len(completion) == 1, "collection has no completion record; wait for tester finish")
    completion = completion[0]
    rows = read_rows(index_path, "anchor_time closed_bar_time evaluated_time status run_file")
    require(bool(rows), "collection contains no observations")
    require(len(rows) == int(completion["snapshots"]), "index count differs from collection")
    require(sum(row["status"] != "OK" for row in rows) == int(completion["failures"]), "failure count differs from collection")
    tracker = Tracker()
    cohort = None
    previous = None
    successful = 0
    for row in rows:
        anchor = int(row["anchor_time"])
        require(int(completion["start_time"]) <= anchor < int(completion["end_time"]), "anchor outside requested range")
        require(anchor % 3600 == 0 and (previous is None or anchor > previous), "unordered/duplicate anchor")
        closed_bar = int(row["closed_bar_time"])
        if previous is None and anchor != int(completion["start_time"]):
            tracker.gap(anchor, "START_NOT_OBSERVED")
        if previous is not None and 0 < closed_bar < anchor and closed_bar != previous:
            tracker.gap(anchor, "MISSING_H1_OBSERVATION")
        previous = anchor
        # Only read companion files in this collection directory, never an arbitrary CSV path.
        filename = row["run_file"]
        require(Path(filename).name == filename and filename.startswith(index_path.name[:-len("index.csv")]), "foreign snapshot filename")
        try:
            require(0 < closed_bar < anchor, "invalid closed bar time")
            tables = load(index_path.parent / filename)
            require(len(tables["run"]) == 1, "snapshot completion missing")
            run = tables["run"][0]
            current_cohort = tuple(run[field] for field in ("symbol", "analysis_hash", "analysis_version", "wave_limit", "max_bars", "model_label", "tester_period"))
            if cohort is not None and current_cohort != cohort:
                raise RuntimeError("collection mixes symbols or analysis configurations")
            cohort = current_cohort
            require(int(run["requested_time"]) == anchor and run["evaluated_time"] == row["evaluated_time"], "snapshot time/index mismatch")
            require(run["status"] == row["status"], "snapshot status/index mismatch")
            validate(tables)
            require(tables["frames"][-1]["previous_time"] == row["closed_bar_time"], "closed bar/index mismatch")
            tracker.accept(anchor, observations(tables, anchor))
            successful += 1
        except (OSError, ValueError, csv.Error) as error:
            tracker.gap(anchor, str(error))
    require(int(completion["last_anchor"]) == previous, "last anchor/index mismatch")
    counts = dict(Counter(event["event"] for event in tracker.events))
    return dict(status="OK" if completion["status"] == "FINISHED" and "GAP" not in counts and "AMBIGUOUS" not in counts else "PARTIAL",
        source=str(index_path), collection=completion, cohort=cohort, observations=len(rows), successful=successful,
        timestamp_basis="SERVER; evaluation at first tick of new H1, not prior-bar close",
        completion_basis="Observed real opposite successor on closed bars; revisions remain possible",
        event_counts=counts, states=tracker.states, events=tracker.events)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("index", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        report = track(args.index)
    except (OSError, ValueError, RuntimeError, csv.Error) as error:
        print(f"FAILED: {error}")
        return 1
    # Exclusive creation preserves prior analyses and manual review annotations.
    with args.output.open("x", encoding="utf-8") as stream:
        json.dump(report, stream, ensure_ascii=False, indent=2)
        stream.write("\n")
    print(json.dumps({key: value for key, value in report.items() if key not in ("states", "events")}, ensure_ascii=False, indent=2))
    return int(report["status"] != "OK")


if __name__ == "__main__":
    raise SystemExit(main())
