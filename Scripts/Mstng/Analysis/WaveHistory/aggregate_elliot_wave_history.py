"""Persist FIRST_CONTINUOUS_COMPLETION_V1 decisions and statistics from a verified tracking DB.

All keys at the observation cutoff receive a decision, including never-complete keys.
First-completion values and last-observed values remain separate. A single transaction
publishes all decisions and summary; an identical invocation verifies and reuses them.
Time integers encode MT5 server wall time, not an asserted UTC instant.
"""

import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
from decimal import Decimal
from functools import lru_cache
import json
from pathlib import Path
import sqlite3
from statistics import mean, median

from import_elliot_wave_history import canonical, connect_database, digest
from persist_elliot_wave_history import ensure_row, implementation_hash, verify_tracking
from verify_elliot_asof_probe import require


POLICY_VERSION = "FIRST_CONTINUOUS_COMPLETION_V1"
COMPLETIONS = {"COMPLETED", "BASELINE_COMPLETE", "COMPLETE_AFTER_GAP", "REVISED_COMPLETE"}
VALUE_FIELDS = "elliot_index is_uptrend start_time end_time start_price end_price pip_size pips status start_added end_added start_correct end_correct constituent_points".split()


def aggregator_hash():
    return digest(canonical(dict(aggregator=digest(Path(__file__).read_bytes()),
                                 tracking_implementation=implementation_hash())).encode("utf-8"))


def server_time(value):
    """Render the numeric server clock without local-machine timezone conversion."""
    return datetime.fromtimestamp(int(value), timezone.utc).strftime("%Y-%m-%d %H:%M")


def parse_time(value):
    parsed = datetime.fromisoformat(value)
    require(parsed.tzinfo is None, "provide server wall time without a timezone offset")

    return int(parsed.replace(tzinfo=timezone.utc).timestamp())


def statistics(values):
    if not values:
        return dict(count=0, mean=None, median=None, p25=None, p75=None, p90=None, min=None, max=None)

    ordered = sorted(values)

    def percentile(fraction):
        position = (len(ordered) - 1) * fraction
        lower = int(position)
        upper = min(lower + 1, len(ordered) - 1)

        return ordered[lower] + (ordered[upper] - ordered[lower]) * (position - lower)

    return dict(count=len(values), mean=mean(values), median=median(values), p25=percentile(.25),
                p75=percentile(.75), p90=percentile(.9), min=min(values), max=max(values))


def metrics(values):
    pip_size = Decimal(values["pip_size"])
    require(pip_size.is_finite() and pip_size > 0, "invalid pip size")
    pips = abs(Decimal(values["end_price"]) - Decimal(values["start_price"])) / pip_size
    elapsed = int(values["end_time"]) - int(values["start_time"])
    require(pips.is_finite() and elapsed > 0, "invalid completed interval")
    require(abs(pips - Decimal(values["pips"])) < Decimal("0.000001"), "stored pips disagree with prices")

    return dict(pips=float(pips), elapsed_hours=elapsed / 3600)


def summarize(items):
    return dict(count=len(items), first_pips=statistics([item["first"]["pips"] for item in items]),
        first_elapsed_hours=statistics([item["first"]["elapsed_hours"] for item in items]),
        completion_delay_hours=statistics([item["completion_delay_hours"] for item in items]),
        last_seen_pips=statistics([item["last"]["pips"] for item in items]),
        last_seen_elapsed_hours=statistics([item["last"]["elapsed_hours"] for item in items]),
        pips_change=statistics([item["pips_change"] for item in items]),
        reopened_count=sum(item["reopened_after_first"] for item in items),
        latest_geometry_changed_count=sum(item["latest_geometry_changed"] for item in items),
        last_status_counts=dict(Counter(item["last_status"] for item in items)))


def month_names(start, end):
    current = datetime.fromtimestamp(start, timezone.utc).replace(day=1, hour=0, minute=0, second=0)
    result = []
    while current.timestamp() < end:
        result.append(current.strftime("%Y-%m"))
        if current.month == 12:
            current = current.replace(year=current.year + 1, month=1)
        else:
            current = current.replace(month=current.month + 1)

    return result


def parameters(connection, tracking_run_id, start=None, end=None, cutoff_sequence=None):
    run = connection.execute("SELECT * FROM wave_tracking_runs WHERE id=?", (tracking_run_id,)).fetchone()
    require(run is not None and run["status"] == "READY", "aggregation requires a READY tracking run")
    collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (run["collection_id"],)).fetchone()
    require(collection["import_status"] == "READY", "aggregation requires a READY collection")
    if start is None:
        start = collection["period_start"]
    if end is None:
        end = collection["period_end_exclusive"]
    if cutoff_sequence is None:
        cutoff_sequence = run["last_committed_sequence_no"]
    require(collection["period_start"] <= start < end <= collection["period_end_exclusive"], "period outside collection")
    require(0 < cutoff_sequence <= run["last_committed_sequence_no"], "invalid observation cutoff")
    cutoff = connection.execute("SELECT * FROM wave_observations WHERE collection_id=? AND sequence_no=?",
                                (collection["id"], cutoff_sequence)).fetchone()
    require(cutoff is not None, "cutoff observation missing")
    event_cutoff = connection.execute("""SELECT coalesce(max(e.event_sequence_no),0) FROM wave_events e
        JOIN wave_observations o ON o.id=e.observation_id WHERE e.tracking_run_id=? AND o.sequence_no<=?""",
        (tracking_run_id, cutoff_sequence)).fetchone()[0]
    config = dict(version=1, policy_version=POLICY_VERSION, tracking_run_id=tracking_run_id,
        source_hash=collection["source_hash"], tracker_source_hash=run["tracker_source_hash"],
        tracking_config_hash=run["tracking_config_hash"], period_start=start, period_end_exclusive=end,
        cutoff_sequence_no=cutoff_sequence, cutoff_anchor_time=cutoff["anchor_time"],
        cutoff_observation_id=cutoff["id"], cutoff_event_sequence_no=event_cutoff,
        first_completion_required="COMPLETED", endpoint_and_completion_in_period=True,
        exclude_linked_keys_at_cutoff=True, one_row_per_key=True,
        pips_basis="ABS_PRICE_DIFFERENCE_DIVIDED_BY_NATIVE_PIP_SIZE",
        duration_basis="ELAPSED_CALENDAR_HOURS_BAR_OPEN_TIMES",
        percentile_method="LINEAR_N_MINUS_ONE", reference_basis="FIRST_COMPLETION_ENDPOINT_IN_PERIOD",
        rule_order=["NEVER_COMPLETE", "BASELINE_COMPLETE", "COMPLETE_AFTER_GAP", "END_OUTSIDE_PERIOD",
                    "COMPLETION_OUTSIDE_PERIOD", "WAVE_NUMBER_LINK_CANDIDATE", "ADOPTED"])

    return run, collection, config


def build_result(connection, run, collection, config):
    """Derive decisions from stored histories/events/links, with no previous report as input."""
    tracking_id = run["id"]
    cutoff = config["cutoff_sequence_no"]
    start, end = config["period_start"], config["period_end_exclusive"]
    events = defaultdict(list)
    gaps = []
    for event in connection.execute("""SELECT e.*,o.sequence_no AS observation_sequence,o.anchor_time FROM wave_events e
            JOIN wave_observations o ON o.id=e.observation_id WHERE e.tracking_run_id=? AND e.event_sequence_no<=?
            ORDER BY e.event_sequence_no""", (tracking_id, config["cutoff_event_sequence_no"])):
        require(event["observation_sequence"] <= cutoff, "event exceeds observation cutoff")
        if event["event_type"] == "GAP":
            gaps.append(event)
        else:
            events[event["leg_id"]].append(event)
    linked = defaultdict(list)
    for link in connection.execute("""SELECT l.id,a.leg_id AS from_leg,b.leg_id AS to_leg FROM wave_number_links l
            JOIN wave_leg_observations a ON a.id=l.from_leg_observation_id
            JOIN wave_leg_observations b ON b.id=l.to_leg_observation_id
            JOIN wave_events e ON e.id=l.lost_event_id WHERE l.tracking_run_id=? AND e.event_sequence_no<=?
            ORDER BY l.id""", (tracking_id, config["cutoff_event_sequence_no"])):
        linked[link["from_leg"]].append(link["id"])
        linked[link["to_leg"]].append(link["id"])
    seen, last = set(), {}
    for observation in connection.execute("""SELECT l.*,o.sequence_no AS observation_sequence,o.anchor_time
            FROM wave_leg_observations l JOIN wave_observations o ON o.id=l.observation_id
            WHERE l.tracking_run_id=? AND o.sequence_no<=? ORDER BY o.sequence_no,l.id""", (tracking_id, cutoff)):
        seen.add(observation["leg_id"])
        if observation["identity_status"] == "UNIQUE":
            last[observation["leg_id"]] = observation

    @lru_cache(maxsize=16)
    def payload(identifier):
        row = connection.execute("SELECT payload_json,payload_hash FROM wave_observations WHERE id=? AND collection_id=?",
                                 (identifier, collection["id"])).fetchone()
        require(row is not None and digest(row["payload_json"].encode("utf-8")) == row["payload_hash"], "invalid source payload")

        return json.loads(row["payload_json"])

    def values(observation):
        raw = payload(observation["observation_id"])["tables"]["legs"][observation["source_leg_row_no"]]

        return {field: raw[field] for field in VALUE_FIELDS}

    decisions, adopted, references, dispositions = [], [], defaultdict(list), []
    for leg in connection.execute("SELECT * FROM wave_legs WHERE tracking_run_id=? ORDER BY id", (tracking_id,)):
        identifier = leg["id"]
        if identifier not in seen:
            continue
        history = events[identifier]
        completed = [event for event in history if event["event_type"] in COMPLETIONS]
        first, first_observation, first_values, last_values = None, None, None, None
        if completed:
            first = completed[0]
            require(first["event_type"] != "REVISED_COMPLETE", "first completion cannot be REVISED_COMPLETE")
            first_observation = connection.execute("SELECT * FROM wave_leg_observations WHERE id=?",
                                                   (first["after_leg_observation_id"],)).fetchone()
            require(first_observation is not None and first_observation["leg_id"] == identifier
                    and first_observation["observation_id"] == first["observation_id"]
                    and first_observation["is_complete"] == 1, "invalid first completion reference")
            first_values = values(first_observation)
        latest = last.get(identifier)
        if latest is not None:
            last_values = values(latest)
        presence = "UNKNOWN"
        if latest is not None:
            if latest["observation_sequence"] == cutoff:
                presence = "PRESENT"
            else:
                signals = [(event["event_sequence_no"], "ABSENT") for event in history
                           if event["event_type"] == "LOST" and event["observation_sequence"] > latest["observation_sequence"]]
                signals += [(event["event_sequence_no"], "UNKNOWN") for event in [*gaps, *history]
                            if event["event_type"] in ("GAP", "AMBIGUOUS")
                            and event["observation_sequence"] > latest["observation_sequence"]]
                if signals:
                    presence = max(signals)[1]
        reasons = []
        if first is None:
            reasons.append("NEVER_COMPLETE")
        else:
            if first["event_type"] in ("BASELINE_COMPLETE", "COMPLETE_AFTER_GAP"):
                reasons.append(first["event_type"])
            if not start <= int(first_values["end_time"]) < end:
                reasons.append("END_OUTSIDE_PERIOD")
            if not start <= first["anchor_time"] < end:
                reasons.append("COMPLETION_OUTSIDE_PERIOD")
        if identifier in linked:
            reasons.append("WAVE_NUMBER_LINK_CANDIDATE")
        disposition = "ADOPTED"
        if reasons:
            disposition = reasons[0]
        reopened = []
        changed = None
        if first is not None:
            reopened = [event for event in history if event["event_type"] == "REOPENED" and event["anchor_time"] > first["anchor_time"]]
            require(latest is not None, "completed leg lacks last observation")
            changed = any(Decimal(first_values[field]) != Decimal(last_values[field])
                          for field in ("start_time", "end_time", "start_price", "end_price"))
        detail = dict(matching_reasons=reasons, related_link_ids=linked.get(identifier, []),
                      continuous_completion_count=sum(event["event_type"] == "COMPLETED" for event in history))
        item = dict(tracking_run_id=tracking_id, leg_id=identifier, disposition=disposition,
            first_completion_event_id=None, first_completion_kind=None, first_leg_observation_id=None,
            last_leg_observation_id=None, last_presence_status=presence, last_seen_complete=None,
            reopened_count=len(reopened), latest_geometry_changed=changed, exclusion_detail_json=canonical(detail))
        brief = dict(key=leg["legacy_key"], reason=disposition, linked_candidate=identifier in linked,
                     continuous_completion_count=detail["continuous_completion_count"])
        if latest is not None:
            item.update(last_leg_observation_id=latest["id"], last_seen_complete=latest["is_complete"])
        if first is not None:
            item.update(first_completion_event_id=first["id"], first_completion_kind=first["event_type"],
                        first_leg_observation_id=first_observation["id"])
            brief.update(first_completion_kind=first["event_type"], first_completion_at=first["anchor_time"],
                         first_end_time=int(first_values["end_time"]))
            first_metrics, last_metrics = metrics(first_values), metrics(last_values)
            last_status = presence
            if presence == "PRESENT":
                last_status = "PRESENT_INCOMPLETE"
                if latest["is_complete"]:
                    last_status = "PRESENT_COMPLETE"
            record = dict(key=leg["legacy_key"], wave=leg["wave_number"], direction=leg["direction"], disposition=disposition,
                first_completion_kind=first["event_type"], first_completion_at=first["anchor_time"],
                first_completion_time=server_time(first["anchor_time"]), first_start_time=server_time(first_values["start_time"]),
                first_end_time=server_time(first_values["end_time"]), first=first_metrics, first_values=first_values,
                completion_delay_hours=(first["anchor_time"] - int(first_values["end_time"])) / 3600,
                last_seen_at=latest["anchor_time"], last_seen_time=server_time(latest["anchor_time"]), last_status=last_status,
                last_seen_complete=bool(latest["is_complete"]), last=last_metrics, last_values=last_values,
                pips_change=last_metrics["pips"] - first_metrics["pips"], reopened_after_first=bool(reopened),
                reopen_event_count=len(reopened), latest_geometry_changed=changed,
                lost_after_first=any(event["event_type"] == "LOST" and event["anchor_time"] > first["anchor_time"] for event in history),
                continuous_completion_count=detail["continuous_completion_count"],
                first_source=payload(first["observation_id"])["index"]["run_file"])
            if disposition == "ADOPTED":
                adopted.append(record)
            else:
                references[disposition].append(record)
        decisions.append(item)
        dispositions.append(brief)

    adopted.sort(key=lambda item: (item["first_completion_at"], item["key"]))
    summary = dict(overall=summarize(adopted),
        by_wave={str(wave): summarize([item for item in adopted if item["wave"] == wave]) for wave in (1, 3, 5)},
        by_wave_direction={f"{wave}_{direction}": summarize([item for item in adopted if item["wave"] == wave and item["direction"] == direction])
                           for wave in (1, 3, 5) for direction in ("UP", "DOWN")},
        by_end_month={month: summarize([item for item in adopted if item["first_end_time"].startswith(month)])
                      for month in month_names(start, end)})
    reference_summary = {reason: dict(total_count=len(items), endpoint_in_period=summarize(
        [item for item in items if start <= int(item["first_values"]["end_time"]) < end])) for reason, items in references.items()}

    return dict(disposition_counts=dict(Counter(item["disposition"] for item in decisions)), summary=summary,
                reference_summary=reference_summary, adopted_waves=adopted, reference_waves=dict(references),
                dispositions=dispositions), decisions


def saved_summary(result):
    return {key: result[key] for key in ("disposition_counts", "summary", "reference_summary")}


def store_items(connection, aggregation_id, decisions, writing):
    for decision in decisions:
        values = {key: value for key, value in decision.items() if key != "leg_id"}
        ensure_row(connection, "wave_aggregation_items", dict(aggregation_run_id=aggregation_id, leg_id=decision["leg_id"]), values, writing)
    count = connection.execute("SELECT count(*) FROM wave_aggregation_items WHERE aggregation_run_id=?", (aggregation_id,)).fetchone()[0]
    require(count == len(decisions), "unexpected aggregation items")


def aggregate(database, tracking_run_id, start=None, end=None, cutoff_sequence=None):
    verified = verify_tracking(database, tracking_run_id)
    require(verified["status"] == "READY" and verified["calculated_status"] == "READY", "aggregation requires verified READY tracking")
    connection = connect_database(database)
    aggregation_id, previously_ready = None, False
    try:
        connection.execute("BEGIN IMMEDIATE")
        run, collection, config = parameters(connection, tracking_run_id, start, end, cutoff_sequence)
        identity = dict(tracking_run_id=tracking_run_id, policy_version=POLICY_VERSION,
            aggregator_source_hash=aggregator_hash(), parameters_hash=digest(canonical(config).encode("utf-8")),
            cutoff_observation_id=config["cutoff_observation_id"], cutoff_event_sequence_no=config["cutoff_event_sequence_no"])
        where = " AND ".join(f"{field}=?" for field in identity)
        existing = connection.execute(f"SELECT * FROM wave_aggregation_runs WHERE {where}", tuple(identity.values())).fetchone()
        metadata = dict(collection_id=collection["id"], parameters_json=canonical(config),
                        period_start=config["period_start"], period_end_exclusive=config["period_end_exclusive"])
        if existing is None:
            aggregation_id = ensure_row(connection, "wave_aggregation_runs", identity,
                dict(metadata, status="BUILDING", summary_json=None), True)
        else:
            aggregation_id = existing["id"]
            previously_ready = existing["status"] == "READY"
            require(all(existing[key] == value for key, value in metadata.items()), "stored aggregation parameters differ")
            if not previously_ready:
                require(connection.execute("SELECT count(*) FROM wave_aggregation_items WHERE aggregation_run_id=?", (aggregation_id,)).fetchone()[0] == 0,
                        "unfinished aggregation has unexpected saved items")
        connection.commit()
        connection.execute("BEGIN IMMEDIATE")
        # Keep the data snapshot and publication in one write transaction.
        current_run, current_collection, current_config = parameters(connection, tracking_run_id, start, end, cutoff_sequence)
        require(current_config == config and current_run["tracker_source_hash"] == run["tracker_source_hash"], "tracking input changed")
        result, decisions = build_result(connection, current_run, current_collection, config)
        text = canonical(saved_summary(result))
        if previously_ready:
            require(existing["summary_json"] == text, "stored aggregation summary differs")
            store_items(connection, aggregation_id, decisions, False)
        else:
            store_items(connection, aggregation_id, decisions, True)
            connection.execute("UPDATE wave_aggregation_runs SET status='READY',summary_json=? WHERE id=?", (text, aggregation_id))
        connection.commit()

        return dict(result, status="READY", aggregation_run_id=aggregation_id, tracking_run_id=tracking_run_id,
                    parameters=config, reused=previously_ready, saved_items=len(decisions))
    except BaseException as error:
        connection.rollback()
        if aggregation_id is not None and not previously_ready:
            with connection:
                connection.execute("UPDATE wave_aggregation_runs SET status='FAILED',summary_json=? WHERE id=?",
                                   (canonical(dict(failure=str(error))), aggregation_id))
        raise
    finally:
        connection.close()


def verify_aggregation(database, aggregation_id):
    connection = connect_database(database, readonly=True)
    try:
        saved = connection.execute("SELECT * FROM wave_aggregation_runs WHERE id=?", (aggregation_id,)).fetchone()
        require(saved is not None and saved["status"] == "READY", "READY aggregation not found")
        require(saved["policy_version"] == POLICY_VERSION and saved["aggregator_source_hash"] == aggregator_hash(), "aggregation implementation differs")
        verified = verify_tracking(database, saved["tracking_run_id"])
        require(verified["status"] == "READY" and verified["calculated_status"] == "READY", "tracking is not READY")
        config = json.loads(saved["parameters_json"])
        run, collection, expected = parameters(connection, saved["tracking_run_id"], saved["period_start"],
                                                saved["period_end_exclusive"], config["cutoff_sequence_no"])
        require(config == expected and saved["parameters_hash"] == digest(canonical(config).encode("utf-8")), "aggregation parameters differ")
        require(saved["collection_id"] == collection["id"] and saved["cutoff_observation_id"] == config["cutoff_observation_id"]
                and saved["cutoff_event_sequence_no"] == config["cutoff_event_sequence_no"], "aggregation cutoff differs")
        result, decisions = build_result(connection, run, collection, config)
        require(saved["summary_json"] == canonical(saved_summary(result)), "stored aggregation summary differs")
        store_items(connection, aggregation_id, decisions, False)

        return dict(result, status="READY", verification_status="OK", aggregation_run_id=aggregation_id,
                    tracking_run_id=run["id"], parameters=config, saved_items=len(decisions))
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    writer = commands.add_parser("aggregate")
    writer.add_argument("--tracking-run-id", type=int, required=True)
    writer.add_argument("--start", type=parse_time)
    writer.add_argument("--end", type=parse_time)
    writer.add_argument("--cutoff-sequence", type=int)
    verifier = commands.add_parser("verify")
    verifier.add_argument("--aggregation-id", type=int, required=True)
    for command in (writer, verifier):
        command.add_argument("--database", type=Path, required=True)
        command.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        require(args.output is None or not args.output.exists(), "output already exists")
        if args.command == "aggregate":
            result = aggregate(args.database, args.tracking_run_id, args.start, args.end, args.cutoff_sequence)
        else:
            result = verify_aggregation(args.database, args.aggregation_id)
        if args.output is not None:
            with args.output.open("x", encoding="utf-8") as stream:
                json.dump(result, stream, ensure_ascii=False, indent=2)
                stream.write("\n")
        print(json.dumps({key: result[key] for key in ("status", "aggregation_run_id", "tracking_run_id", "saved_items", "disposition_counts")}, ensure_ascii=False, indent=2))
        print(json.dumps(result["summary"]["overall"], ensure_ascii=False, indent=2))
    except (OSError, ValueError, KeyError, sqlite3.Error) as error:
        print(json.dumps(dict(status="FAILED", error=str(error)), ensure_ascii=False))
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
