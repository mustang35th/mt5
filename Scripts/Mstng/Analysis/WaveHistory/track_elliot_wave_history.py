"""Track H1 motive-leg revisions from ElliotAsOfProbe's *-index.csv.

Completion means a real, uncorrected opposite successor was observed on closed
bars. It is not a repaint-free guarantee. Initial historical completions and
completions seen after gaps are distinct from continuously observed transitions.
LOST reasons describe the current H1 output, not a proven internal analysis cause
or invalidation of a wave. Wave-number changes are candidates, never automatic merges.
REAPPEARED compares against the last successful observation of that key. Identical
geometry does not imply identical flags or completion; changed fields are retained.
Wave-number links join an immediately preceding, now absent key to matching current
intervals. All candidates are retained, including ambiguous targets; identities stay separate.
Usage: python track_elliot_wave_history.py path-index.csv --output history.json
"""

import argparse
from collections import Counter, defaultdict
import csv
from decimal import Decimal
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


def matches_wave_number_change(previous, current):
    """Require direction and both endpoint times/prices, with a different wave number."""
    fields = ("is_uptrend", "elliot_index", "start_time", "end_time", "start_price", "end_price")
    if not all(field in previous and field in current for field in fields):
        return False
    if current["is_uptrend"] != previous["is_uptrend"] or int(current["elliot_index"]) == int(previous["elliot_index"]):
        return False
    same_times = all(int(current[field]) == int(previous[field]) for field in ("start_time", "end_time"))
    same_prices = all(Decimal(current[field]) == Decimal(previous[field]) for field in ("start_price", "end_price"))
    return same_times and same_prices


def describe_loss(previous, tables):
    """Explain absence using a validated snapshot; history/analysis failures stay GAPs.

    Match both endpoint times/prices and direction before suggesting a wave-number
    change. Otherwise distinguish output-range exits from missing origins or legs.
    Output bounds refer to saved H1 points, not available price-history coverage.
    """
    details = dict(reason="UNKNOWN", previous_values=dict(previous))
    if tables is None:
        return details
    points = [point for point in tables["points"] if point["frame"] == "16385"]
    if not points:
        return details
    first = min(int(point["time"]) for point in points)
    last = max(int(point["time"]) for point in points)
    details["output_range"] = dict(first_point_time=first, last_point_time=last)
    matching_numbers = set()
    for leg in tables["legs"]:
        if matches_wave_number_change(previous, leg):
            matching_numbers.add(int(leg["elliot_index"]))
    if matching_numbers:
        details.update(reason="WAVE_NUMBER_CHANGED_CANDIDATE", matching_wave_numbers=sorted(matching_numbers))
    elif int(previous["start_time"]) < first:
        details["reason"] = "BEFORE_OUTPUT_RANGE"
    elif int(previous["start_time"]) > last:
        details["reason"] = "AFTER_OUTPUT_RANGE"
    elif any(int(point["time"]) == int(previous["start_time"])
             and Decimal(point["price"]) == Decimal(previous["start_price"]) for point in points):
        details["reason"] = "ORIGIN_REMAINS_WITHOUT_SAME_LEG"
    else:
        details["reason"] = "ORIGIN_ABSENT_INSIDE_OUTPUT_RANGE"
    return details


def describe_reappearance(previous, current):
    """Classify the returning interval and retain changes across its absence.

    Geometry is both endpoint times/prices. Missing geometry is UNKNOWN rather
    than an assumed unchanged interval, including callers supplying partial data.
    """
    before = dict(previous["values"], complete=previous["complete"])
    after = dict(current)
    changed_fields = {field: dict(before=before.get(field), after=after.get(field))
                      for field in sorted(before.keys() | after.keys()) if before.get(field) != after.get(field)}
    geometry = ("start_time", "end_time", "start_price", "end_price")
    kind = "UNKNOWN"
    if all(field in before and field in after for field in geometry):
        same_times = all(int(before[field]) == int(after[field]) for field in geometry[:2])
        same_prices = all(Decimal(before[field]) == Decimal(after[field]) for field in geometry[2:])
        kind = "SAME_GEOMETRY" if same_times and same_prices else "GEOMETRY_CHANGED"
    return dict(reappearance_type=kind, previous_seen_at=previous["last_seen"],
                before=before, after=after, changed_fields=changed_fields)


class Tracker:
    """Maintain stable origin identities; never use shifting wave-list indexes as IDs."""

    def __init__(self):
        self.states = {}
        self.events = []
        self.wave_number_links = []

    def emit(self, kind, anchor, key="", **details):
        self.events.append(dict(event=kind, observed_at=anchor, key=key, **details))

    def gap(self, anchor, reason):
        self.emit("GAP", anchor, reason=reason)
        for state in self.states.values():
            state["active"] = False

    def accept(self, anchor, items, tables=None):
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
                self.emit("REAPPEARED", anchor, key, version=version, **describe_reappearance(previous, current))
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
                details = describe_loss(state["values"], tables)
                links = []
                for target_key, candidates in sorted(items.items()):
                    for candidate in candidates:
                        if not matches_wave_number_change(state["values"], candidate):
                            continue
                        links.append(dict(observed_at=anchor, from_key=key, to_key=target_key,
                            from_wave_number=int(state["values"]["elliot_index"]),
                            to_wave_number=int(candidate["elliot_index"]), previous_seen_at=state["last_seen"],
                            before=dict(state["values"], complete=state["complete"]), after=dict(candidate),
                            target_observation_count=len(candidates)))
                if links:
                    details["related_keys"] = sorted({link["to_key"] for link in links})
                    for link in links:
                        link["source_candidate_count"] = len(links)
                    self.wave_number_links.extend(links)
                self.emit("LOST", anchor, key, version=state["version"], **details)


def track(index_path):
    index_path = Path(index_path).resolve()
    require(index_path.name.endswith("-index.csv"), "expected *-index.csv")
    collection_path = index_path.with_name(index_path.name[:-len("index.csv")] + "collection.csv")
    completion = read_rows(collection_path, "status start_time end_time last_anchor snapshots failures")
    require(len(completion) == 1, "collection has no completion record; wait for tester finish")
    completion = completion[0]
    from elliot_probe_monthly import build_snapshots, index_rows, load_observation
    rows, monthly = index_rows(index_path.read_bytes())
    if monthly:
        build_snapshots(index_path.parent, index_path.name[:-len("index.csv")], rows)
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
            tables = load_observation(index_path.parent, row)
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
            tracker.accept(anchor, observations(tables, anchor), tables)
            successful += 1
        except (OSError, ValueError, csv.Error) as error:
            tracker.gap(anchor, str(error))
    require(int(completion["last_anchor"]) == previous, "last anchor/index mismatch")
    counts = dict(Counter(event["event"] for event in tracker.events))
    lost_reasons = dict(Counter(event["reason"] for event in tracker.events if event["event"] == "LOST"))
    reappearance_types = dict(Counter(event["reappearance_type"] for event in tracker.events if event["event"] == "REAPPEARED"))
    return dict(status="OK" if completion["status"] == "FINISHED" and "GAP" not in counts and "AMBIGUOUS" not in counts else "PARTIAL",
        source=str(index_path), collection=completion, cohort=cohort, observations=len(rows), successful=successful,
        timestamp_basis="SERVER; evaluation at first tick of new H1, not prior-bar close",
        completion_basis="Observed real opposite successor on closed bars; revisions remain possible",
        event_counts=counts, lost_reason_counts=lost_reasons, reappearance_type_counts=reappearance_types,
        wave_number_link_count=len(tracker.wave_number_links), wave_number_links=tracker.wave_number_links,
        states=tracker.states, events=tracker.events)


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
    print(json.dumps({key: value for key, value in report.items() if key not in ("states", "events", "wave_number_links")}, ensure_ascii=False, indent=2))
    return int(report["status"] != "OK")


if __name__ == "__main__":
    raise SystemExit(main())
