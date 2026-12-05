"""Persist versioned wave histories, events and renumbering candidates from raw DB observations.

One source observation is committed atomically with its tracking checkpoint.
Resume replays and compares the committed prefix; it never replaces existing rows.
Completion evidence refers to zero-based rows of the immutable points payload.
No source CSV, operational DB or aggregate table is changed.
"""

import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import sqlite3

from import_elliot_wave_history import (
    COHORT_FIELDS, canonical, connect_database, digest, read_observations, verify_collection,
)
from track_elliot_wave_history import Tracker, observations, real_closed
from verify_elliot_asof_probe import number, require, truth, validate


TRACKER_VERSION = "WAVE_HISTORY_DB_V1"
COMPLETION_POLICY = "REAL_CLOSED_OPPOSITE_SUCCESSOR_V1"
LINK_POLICY = "SAME_ENDPOINTS_DIFFERENT_NUMBER_V1"


def implementation_hash():
    """Bind a run to the writer, tracker, raw reader and validation implementation."""
    folder = Path(__file__).parent
    names = (Path(__file__).name, "track_elliot_wave_history.py",
             "import_elliot_wave_history.py", "verify_elliot_asof_probe.py")

    return digest(canonical({name: digest((folder / name).read_bytes()) for name in names}).encode("utf-8"))


def leg_key(leg):
    direction = "DOWN"
    if truth(leg["is_uptrend"]):
        direction = "UP"

    return f"H1:{direction}:{leg['elliot_index']}:{leg['start_time']}"


def configuration_hash(collection):
    return digest(canonical(dict(source_hash=collection["source_hash"], timeframe=16385,
                                 payload_version=1, link_policy=LINK_POLICY)).encode("utf-8"))


def point_groups(tables):
    groups = defaultdict(list)
    for position, point in enumerate(tables["points"]):
        if point["frame"] == "16385":
            groups[point["wave_index"]].append((position, point))
    for group in groups.values():
        group.sort(key=lambda entry: int(entry[1]["point_index"]))

    return groups


def completion_evidence(leg, groups, anchor):
    """Locate a witness independently and compare presence with Tracker's completion flag."""
    group = groups[leg["wave_index"]]
    start, end = group[int(leg["start_point_index"])], group[int(leg["end_point_index"])]
    if leg["status"] != "OBSERVED" or not real_closed(start[1], anchor) or not real_closed(end[1], anchor):
        return None

    candidates = []
    next_index = int(leg["end_point_index"]) + 1
    if next_index < len(group):
        following = group[next_index]
        if int(following[1]["elliot_index"]) == int(leg["elliot_index"]) + 1:
            candidates.append(("same_wave", following, None))
    elif leg["elliot_index"] == "5":
        for other in groups.values():
            if len(other) < 2 or truth(other[0][1]["is_motive"]):
                continue
            origin, following = other[:2]
            if (origin[1]["time"] == end[1]["time"] and origin[1]["price"] == end[1]["price"]
                    and real_closed(origin[1], anchor) and origin[1]["is_uptrend"] != leg["is_uptrend"]
                    and following[1]["elliot_index"] == "1"):
                candidates.append(("corrective_wave", following, origin))

    for route, following, origin in candidates:
        point = following[1]
        if not (real_closed(point, anchor) and int(point["time"]) > int(end[1]["time"])
                and truth(point["is_peak"]) != truth(end[1]["is_peak"])):
            continue
        delta = number(end[1]["price"]) - number(point["price"])
        if (truth(end[1]["is_peak"]) and delta > 0) or (not truth(end[1]["is_peak"]) and delta < 0):
            origin_row = None
            if origin is not None:
                origin_row = origin[0]

            return dict(version=1, policy=COMPLETION_POLICY, route=route, start_row=start[0],
                        end_row=end[0], successor_row=following[0], corrective_origin_row=origin_row)

    return None


def advance(tracker, row, payload, previous_anchor, period_start):
    """Preserve CSV tracker's gap-before-analysis behavior, including valid observations after gaps."""
    anchor, closed = row["anchor_time"], row["closed_bar_time"]
    if previous_anchor is None and anchor != period_start:
        tracker.gap(anchor, "START_NOT_OBSERVED")
    if previous_anchor is not None and closed is not None and 0 < closed < anchor and closed != previous_anchor:
        tracker.gap(anchor, "MISSING_H1_OBSERVATION")
    tables = payload["tables"]
    try:
        require(closed is not None and 0 < closed < anchor, "invalid closed bar time")
        if payload["read_errors"]:
            # Use portable stored error codes, not file paths from another machine.
            raise ValueError(canonical(payload["read_errors"]))
        validate(tables)
        run = tables["run"][0]
        require(int(run["requested_time"]) == anchor and run["evaluated_time"] == payload["index"]["evaluated_time"],
                "snapshot time/index mismatch")
        require(run["status"] == payload["index"]["status"], "snapshot status/index mismatch")
        require(tables["frames"][-1]["previous_time"] == payload["index"]["closed_bar_time"], "closed bar/index mismatch")
    except (ValueError, KeyError, IndexError) as error:
        tracker.gap(anchor, str(error))
        return None

    items = observations(tables, anchor)
    tracker.accept(anchor, items, tables)

    return items


def ensure_row(connection, table, identity, values, writing):
    """Insert a new row or compare every stored field; table/column names are internal constants."""
    fields = dict(identity, **values)
    where = " AND ".join(f"{field}=?" for field in identity)
    saved = connection.execute(f"SELECT * FROM {table} WHERE {where}", tuple(identity.values())).fetchone()
    if saved is not None:
        require(all(saved[field] == value for field, value in fields.items()), f"stored {table} differs; refusing overwrite")
        return saved["id"]

    require(writing, f"missing committed row in {table}")
    cursor = connection.execute(f"INSERT INTO {table} ({','.join(fields)}) VALUES ({','.join('?' for field in fields)})",
                                tuple(fields.values()))

    return cursor.lastrowid


class TrackingStore:
    """Map replayed keys to persistent rows while retaining the last unambiguous observation."""

    def __init__(self, connection, run):
        self.connection = connection
        self.run = run
        self.leg_ids = {}
        self.previous_ids = {}
        self.counts = Counter()

    def ensure_leg(self, key, writing):
        if key not in self.leg_ids:
            frame, direction, wave, start = key.split(":")
            require(frame == "H1", "only H1 legs supported")
            self.leg_ids[key] = ensure_row(self.connection, "wave_legs",
                dict(tracking_run_id=self.run["id"], timeframe=16385, direction=direction,
                     wave_number=int(wave), start_time=int(start)), dict(legacy_key=key), writing)

        return self.leg_ids[key]

    def save_observation(self, row, payload, items, tracker, event_start, link_start, writing):
        current = defaultdict(list)
        if items is not None:
            groups = point_groups(payload["tables"])
            for position, leg in enumerate(payload["tables"]["legs"]):
                key = leg_key(leg)
                candidate_no = len(current[key]) + 1
                candidate = items[key][candidate_no - 1]
                candidate_count = len(items[key])
                identity_status, version = "AMBIGUOUS", None
                if candidate_count == 1:
                    identity_status, version = "UNIQUE", tracker.states[key]["version"]
                evidence = completion_evidence(leg, groups, row["anchor_time"])
                require((evidence is not None) == candidate["complete"], "completion witness disagrees with tracker")
                evidence_text = None
                if evidence is not None:
                    evidence_text = canonical(evidence)
                values = dict(collection_id=self.run["collection_id"], candidate_count=candidate_count,
                    identity_status=identity_status, tracker_version_no=version, source_wave_index=int(leg["wave_index"]),
                    source_leg_row_no=position, start_point_index=int(leg["start_point_index"]),
                    end_point_index=int(leg["end_point_index"]), start_time=int(leg["start_time"]), end_time=int(leg["end_time"]),
                    start_price=number(leg["start_price"]), end_price=number(leg["end_price"]), pip_size=number(leg["pip_size"]),
                    pips=number(leg["pips"]), elapsed_seconds=int(leg["elapsed_seconds"]), leg_status=leg["status"],
                    start_added=int(truth(leg["start_added"])), end_added=int(truth(leg["end_added"])),
                    start_correct=int(truth(leg["start_correct"])), end_correct=int(truth(leg["end_correct"])),
                    constituent_points=int(leg["constituent_points"]), is_complete=int(candidate["complete"]),
                    completion_evidence_json=evidence_text)
                identifier = ensure_row(self.connection, "wave_leg_observations",
                    dict(tracking_run_id=self.run["id"], observation_id=row["id"], leg_id=self.ensure_leg(key, writing),
                         candidate_no=candidate_no), values, writing)
                current[key].append((identifier, candidate))
                self.counts["wave_leg_observations"] += 1

        lost_events = {}
        for index in range(event_start, len(tracker.events)):
            event = tracker.events[index]
            key = event["key"]
            leg_id, before_id, after_id = None, None, None
            if key:
                leg_id = self.ensure_leg(key, writing)
                before_id = self.previous_ids.get(key)
                if len(current[key]) == 1:
                    after_id = current[key][0][0]
            values = dict(collection_id=self.run["collection_id"], observation_id=row["id"], leg_id=leg_id,
                event_type=event["event"], tracker_version_no=event.get("version"), before_leg_observation_id=before_id,
                after_leg_observation_id=after_id, reason_code=event.get("reason"), reappearance_type=event.get("reappearance_type"),
                previous_seen_at=event.get("previous_seen_at"), detail_version=1, detail_json=canonical(event))
            identifier = ensure_row(self.connection, "wave_events",
                dict(tracking_run_id=self.run["id"], event_sequence_no=index + 1), values, writing)
            if event["event"] == "LOST":
                lost_events[key] = identifier
            self.counts["wave_events"] += 1

        # Identical candidates still have distinct row IDs. Consume them in source row order.
        used_targets = set()
        for link in tracker.wave_number_links[link_start:]:
            target_id = None
            for identifier, candidate in current[link["to_key"]]:
                token = (link["from_key"], identifier)
                if candidate == link["after"] and token not in used_targets:
                    target_id = identifier
                    used_targets.add(token)
                    break
            require(target_id is not None and link["from_key"] in self.previous_ids, "missing link observation")
            ensure_row(self.connection, "wave_number_links",
                dict(lost_event_id=lost_events[link["from_key"]], from_leg_observation_id=self.previous_ids[link["from_key"]],
                     to_leg_observation_id=target_id),
                dict(tracking_run_id=self.run["id"], match_policy_version=LINK_POLICY,
                     source_candidate_count=link["source_candidate_count"], target_observation_count=link["target_observation_count"]), writing)
            self.counts["wave_number_links"] += 1

        for key, candidates in current.items():
            if len(candidates) == 1:
                self.previous_ids[key] = candidates[0][0]

    def check_counts(self):
        expected = dict(self.counts, wave_legs=len(self.leg_ids))
        for table in ("wave_legs", "wave_leg_observations", "wave_events", "wave_number_links"):
            actual = self.connection.execute(f"SELECT count(*) FROM {table} WHERE tracking_run_id=?", (self.run["id"],)).fetchone()[0]
            require(actual == expected.get(table, 0), f"unexpected rows in {table}")


def replay(connection, run, collection, max_new_observations=None, readonly=False):
    """Replay persisted prefixes for comparison, and atomically append only new observations."""
    tracker = Tracker()
    store = TrackingStore(connection, run)
    previous, processed, successful, inserted = None, 0, 0, 0
    committed = run["last_committed_sequence_no"]
    require(0 <= committed <= collection["expected_observations"], "invalid tracking checkpoint")
    if committed == 0:
        store.check_counts()
    for row, payload in read_observations(connection, collection["id"]):
        if readonly and row["sequence_no"] > committed:
            break
        event_start, link_start = len(tracker.events), len(tracker.wave_number_links)
        items = advance(tracker, row, payload, previous, collection["period_start"])
        writing = row["sequence_no"] > committed
        if writing:
            connection.execute("BEGIN IMMEDIATE")
            try:
                progress = connection.execute("SELECT last_committed_sequence_no FROM wave_tracking_runs WHERE id=?", (run["id"],)).fetchone()[0]
                require(progress == row["sequence_no"] - 1, "tracking progress changed concurrently")
                store.save_observation(row, payload, items, tracker, event_start, link_start, True)
                connection.execute("UPDATE wave_tracking_runs SET last_committed_sequence_no=? WHERE id=?", (row["sequence_no"], run["id"]))
                connection.commit()
            except BaseException:
                connection.rollback()
                raise
            inserted += 1
        else:
            store.save_observation(row, payload, items, tracker, event_start, link_start, False)
        processed = row["sequence_no"]
        if items is not None:
            successful += 1
        previous = row["anchor_time"]
        if processed == committed:
            store.check_counts()
        if max_new_observations is not None and inserted >= max_new_observations:
            break

    store.check_counts()
    require(processed >= committed, "tracking checkpoint exceeds stored observations")
    event_counts = dict(Counter(event["event"] for event in tracker.events))
    status = "BUILDING"
    if processed == collection["expected_observations"]:
        status = "PARTIAL"
        if collection["import_status"] == "READY" and "GAP" not in event_counts and "AMBIGUOUS" not in event_counts:
            status = "READY"
    if readonly:
        require(run["status"] not in ("READY", "PARTIAL") or status == run["status"], "stored tracking status mismatch")
    else:
        with connection:
            connection.execute("UPDATE wave_tracking_runs SET status=?,error_detail=NULL WHERE id=?", (status, run["id"]))
    cohort = json.loads(collection["cohort_json"] or "null")
    if cohort is not None:
        cohort = [cohort[field] for field in COHORT_FIELDS]

    return dict(status=status, tracking_run_id=run["id"], collection_id=collection["id"],
        observations=processed, successful=successful, inserted=inserted, replayed=min(committed, processed),
        cohort=cohort, event_counts=event_counts,
        lost_reason_counts=dict(Counter(event["reason"] for event in tracker.events if event["event"] == "LOST")),
        reappearance_type_counts=dict(Counter(event["reappearance_type"] for event in tracker.events if event["event"] == "REAPPEARED")),
        wave_number_link_count=len(tracker.wave_number_links), wave_number_links=tracker.wave_number_links,
        states=tracker.states, events=tracker.events,
        stored_counts=dict(wave_legs=len(store.leg_ids), wave_leg_observations=store.counts["wave_leg_observations"],
                           wave_events=store.counts["wave_events"], wave_number_links=store.counts["wave_number_links"]))


def persist_tracking(database, collection_id, max_new_observations=None):
    require(max_new_observations is None or max_new_observations > 0, "batch size must be positive")
    verification = verify_collection(database, collection_id)
    require(verification["collection_status"] in ("READY", "PARTIAL"), "collection import is not complete")
    connection = connect_database(database)
    run_id = None
    try:
        collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (collection_id,)).fetchone()
        identity = dict(collection_id=collection_id, tracker_version=TRACKER_VERSION,
            tracker_source_hash=implementation_hash(), tracking_config_hash=configuration_hash(collection),
            completion_policy_version=COMPLETION_POLICY)
        where = " AND ".join(f"{field}=?" for field in identity)
        with connection:
            run = connection.execute(f"SELECT * FROM wave_tracking_runs WHERE {where}", tuple(identity.values())).fetchone()
            if run is None:
                run_id = ensure_row(connection, "wave_tracking_runs", identity,
                                    dict(status="BUILDING", last_committed_sequence_no=0, error_detail=None), True)
            else:
                run_id = run["id"]
            run = connection.execute("SELECT * FROM wave_tracking_runs WHERE id=?", (run_id,)).fetchone()
            connection.execute("UPDATE wave_tracking_runs SET status='BUILDING',error_detail=NULL WHERE id=?", (run_id,))

        return replay(connection, run, collection, max_new_observations)
    except Exception as error:
        if run_id is not None:
            with connection:
                connection.execute("UPDATE wave_tracking_runs SET status='FAILED',error_detail=? WHERE id=?", (str(error), run_id))
        raise
    finally:
        connection.close()


def verify_tracking(database, run_id):
    """Read-only replay verifies every persisted column, witness and relation against raw DB data."""
    connection = connect_database(database, readonly=True)
    try:
        run = connection.execute("SELECT * FROM wave_tracking_runs WHERE id=?", (run_id,)).fetchone()
        require(run is not None, "tracking run not found")
        require(run["tracker_source_hash"] == implementation_hash() and run["completion_policy_version"] == COMPLETION_POLICY,
                "tracking implementation differs; use the recorded implementation to verify")
        collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (run["collection_id"],)).fetchone()
        verification = verify_collection(database, collection["id"])
        require(verification["collection_status"] in ("READY", "PARTIAL"), "collection import is not complete")
        require(run["tracking_config_hash"] == configuration_hash(collection), "tracking configuration differs")
        require(not connection.execute("PRAGMA foreign_key_check").fetchall(), "foreign key check failed")
        report = replay(connection, run, collection, readonly=True)
        report["calculated_status"] = report["status"]
        report["status"] = run["status"]
        report["verification_status"] = "OK"

        return report
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    writer = commands.add_parser("persist")
    writer.add_argument("--collection-id", type=int, required=True)
    writer.add_argument("--max-new-observations", type=int)
    verifier = commands.add_parser("verify")
    verifier.add_argument("--run-id", type=int, required=True)
    for command in (writer, verifier):
        command.add_argument("--database", type=Path, required=True)
        command.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        require(args.output is None or not args.output.exists(), "output already exists")
        if args.command == "persist":
            report = persist_tracking(args.database, args.collection_id, args.max_new_observations)
        else:
            report = verify_tracking(args.database, args.run_id)
        if args.output is not None:
            with args.output.open("x", encoding="utf-8") as stream:
                json.dump(report, stream, ensure_ascii=False, indent=2)
                stream.write("\n")
        print(json.dumps({key: value for key, value in report.items() if key not in ("states", "events", "wave_number_links")},
                         ensure_ascii=False, indent=2))
        if report["status"] != "READY":
            return 2
    except (OSError, ValueError, KeyError, sqlite3.Error) as error:
        print(json.dumps(dict(status="FAILED", error=str(error)), ensure_ascii=False))
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
