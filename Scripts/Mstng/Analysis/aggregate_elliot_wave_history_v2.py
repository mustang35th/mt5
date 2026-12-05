"""Aggregate verified H1 histories with gap exclusion through first completion.

V1 source and storage stay unchanged so historical provenance can still be verified.
V2 accepts finished, fully replayed PARTIAL runs only when their issue is a GAP.
Storage category COMPLETE_AFTER_GAP includes a gap within the wave window; the
precise reason and gap evidence are retained in exclusion_detail_json.
"""

import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import sqlite3

import aggregate_elliot_wave_history as legacy
from aggregate_elliot_wave_history import month_names, parse_time, store_items, summarize
from import_elliot_wave_history import canonical, connect_database, digest
from persist_elliot_wave_history import ensure_row, verify_tracking
from verify_elliot_asof_probe import require


POLICY_VERSION = "FIRST_GAP_FREE_COMPLETION_V2"
GAP_REASON = "GAP_BEFORE_FIRST_COMPLETION"


def aggregator_hash():
    return digest(canonical(dict(aggregator=digest(Path(__file__).read_bytes()),
                                 legacy_implementation=legacy.aggregator_hash())).encode("utf-8"))


def require_verified(verified):
    require(verified["verification_status"] == "OK"
            and verified["status"] in ("READY", "PARTIAL")
            and verified["calculated_status"] == verified["status"],
            "aggregation requires fully verified READY or PARTIAL tracking")


def require_finished(connection, run, collection):
    """Do not interpret unfinished, ambiguous or mixed-cohort input as usable PARTIAL."""
    require(run is not None and run["status"] in ("READY", "PARTIAL"), "tracking is not finished")
    require(collection["import_status"] in ("READY", "PARTIAL"), "collection import is not finished")
    completion = json.loads(collection["source_collection_json"])
    require(len(completion) == 1 and completion[0]["status"] == "FINISHED", "source collection is not FINISHED")
    expected = collection["expected_observations"]
    require(expected > 0 and run["last_committed_sequence_no"] == expected, "tracking is not fully processed")
    rows = connection.execute("SELECT count(*),sum(validation_status='OK'),sum(error_code='MIXED_COHORT') "
                              "FROM wave_observations WHERE collection_id=?", (collection["id"],)).fetchone()
    require(rows[0] == expected and rows[1] > 0 and not rows[2], "incomplete, empty or mixed-cohort observations")
    counts = dict(connection.execute("SELECT event_type,count(*) FROM wave_events WHERE tracking_run_id=? GROUP BY event_type",
                                     (run["id"],)))
    require(not counts.get("AMBIGUOUS", 0), "ambiguous tracking is not supported")
    if run["status"] == "PARTIAL":
        require(counts.get("GAP", 0) > 0, "PARTIAL tracking requires explicit GAP evidence")


def parameters(connection, tracking_run_id, start=None, end=None, cutoff_sequence=None):
    run = connection.execute("SELECT * FROM wave_tracking_runs WHERE id=?", (tracking_run_id,)).fetchone()
    require(run is not None, "tracking run not found")
    collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (run["collection_id"],)).fetchone()
    require_finished(connection, run, collection)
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
    config = dict(version=2, policy_version=POLICY_VERSION, tracking_run_id=tracking_run_id,
        source_hash=collection["source_hash"], tracker_source_hash=run["tracker_source_hash"],
        tracking_config_hash=run["tracking_config_hash"], period_start=start, period_end_exclusive=end,
        cutoff_sequence_no=cutoff_sequence, cutoff_anchor_time=cutoff["anchor_time"],
        cutoff_observation_id=cutoff["id"], cutoff_event_sequence_no=event_cutoff,
        source_tracking_status=run["status"], source_collection_status=collection["import_status"],
        gap_window="FIRST_START_THROUGH_FIRST_COMPLETION_INCLUSIVE",
        missing_gap_window="PREVIOUS_ANCHOR_EXCLUSIVE_THROUGH_CLOSED_BAR_INCLUSIVE",
        start_gap_window="PERIOD_START_INCLUSIVE_THROUGH_FIRST_ANCHOR_EXCLUSIVE",
        partial_policy="FINISHED_FULL_REPLAY_NO_AMBIGUITY_NO_MIXED_COHORT",
        observation_delay_limit_seconds=60,
        first_completion_required="COMPLETED", endpoint_and_completion_in_period=True,
        exclude_linked_keys_at_cutoff=True, one_row_per_key=True,
        pips_basis="ABS_PRICE_DIFFERENCE_DIVIDED_BY_NATIVE_PIP_SIZE",
        duration_basis="ELAPSED_CALENDAR_HOURS_BAR_OPEN_TIMES",
        percentile_method="LINEAR_N_MINUS_ONE", reference_basis="FIRST_COMPLETION_ENDPOINT_IN_PERIOD",
        rule_order=["NEVER_COMPLETE", "BASELINE_COMPLETE", "COMPLETE_AFTER_GAP", "END_OUTSIDE_PERIOD",
                    "COMPLETION_OUTSIDE_PERIOD", "WAVE_NUMBER_LINK_CANDIDATE", GAP_REASON, "ADOPTED"])

    return run, collection, config


def gap_intervals(connection, run, collection, config):
    """Use saved bar continuity, not a calendar-hour grid that invents weekend gaps."""
    result = []
    for row in connection.execute("""SELECT e.id,e.reason_code,o.sequence_no,o.anchor_time,o.closed_bar_time,
            (SELECT p.anchor_time FROM wave_observations p WHERE p.collection_id=o.collection_id
             AND p.sequence_no=o.sequence_no-1) AS previous_anchor
            FROM wave_events e JOIN wave_observations o ON o.id=e.observation_id
            WHERE e.tracking_run_id=? AND e.event_type='GAP' AND e.event_sequence_no<=?
            ORDER BY e.event_sequence_no""", (run["id"], config["cutoff_event_sequence_no"])):
        require(row["sequence_no"] <= config["cutoff_sequence_no"], "gap exceeds cutoff")
        lower = upper = row["anchor_time"]
        lower_inclusive = upper_inclusive = True
        if row["reason_code"] == "MISSING_H1_OBSERVATION":
            lower, upper = row["previous_anchor"], row["closed_bar_time"]
            require(lower is not None and lower < upper < row["anchor_time"], "invalid missing-observation interval")
            lower_inclusive = False
        elif row["reason_code"] == "START_NOT_OBSERVED":
            lower = collection["period_start"]
            upper_inclusive = False
        result.append(dict(event_id=row["id"], reason=row["reason_code"], detected_at=row["anchor_time"],
                           lower=lower, upper=upper, lower_inclusive=lower_inclusive, upper_inclusive=upper_inclusive))

    return result


def intersects(gap, start, completion):
    """Intersect an inclusive wave window with a gap's recorded boundary semantics."""
    if completion < gap["lower"] or start > gap["upper"]:
        return False
    if completion == gap["lower"] and not gap["lower_inclusive"]:
        return False
    if start == gap["upper"] and not gap["upper_inclusive"]:
        return False

    return True


def build_result(connection, run, collection, config):
    result, decisions = legacy.build_result(connection, run, collection, config)
    gaps = gap_intervals(connection, run, collection, config)
    records = {item["key"]: item for item in result["adopted_waves"]}
    for items in result["reference_waves"].values():
        records.update((item["key"], item) for item in items)
    adopted, references = [], defaultdict(list)
    affected, newly_excluded = 0, 0
    for decision, brief in zip(decisions, result["dispositions"]):
        record = records.get(brief["key"])
        related = []
        if record is not None:
            related = [gap for gap in gaps if intersects(gap, int(record["first_values"]["start_time"]),
                                                         record["first_completion_at"])]
        detail = json.loads(decision["exclusion_detail_json"])
        detail["gap_evidence"] = related
        if related:
            affected += 1
            detail["matching_reasons"].append(GAP_REASON)
            if decision["disposition"] == "ADOPTED":
                newly_excluded += 1
                # Existing schema category; preserve exact V2 reason separately.
                decision["disposition"] = "COMPLETE_AFTER_GAP"
                brief["reason"] = decision["disposition"]
        decision["exclusion_detail_json"] = canonical(detail)
        brief["matching_reasons"] = detail["matching_reasons"]
        brief["gap_event_ids"] = [gap["event_id"] for gap in related]
        if record is not None:
            record["disposition"] = decision["disposition"]
            record["gap_evidence"] = related
            if decision["disposition"] == "ADOPTED":
                adopted.append(record)
            else:
                references[decision["disposition"]].append(record)

    adopted.sort(key=lambda item: (item["first_completion_at"], item["key"]))
    start, end = config["period_start"], config["period_end_exclusive"]
    result.update(adopted_waves=adopted, reference_waves=dict(references),
        disposition_counts=dict(Counter(item["disposition"] for item in decisions)),
        quality=dict(source_tracking_status=run["status"], source_collection_status=collection["import_status"],
            gap_event_count=len(gaps), completed_keys_intersecting_gap=affected,
            additional_gap_exclusions=newly_excluded, gap_intervals=gaps),
        summary=dict(overall=summarize(adopted),
            by_wave={str(wave): summarize([item for item in adopted if item["wave"] == wave]) for wave in (1, 3, 5)},
            by_wave_direction={f"{wave}_{direction}": summarize([item for item in adopted if item["wave"] == wave and item["direction"] == direction])
                               for wave in (1, 3, 5) for direction in ("UP", "DOWN")},
            by_end_month={month: summarize([item for item in adopted if item["first_end_time"].startswith(month)])
                          for month in month_names(start, end)}),
        reference_summary={reason: dict(total_count=len(items), endpoint_in_period=summarize(
            [item for item in items if start <= int(item["first_values"]["end_time"]) < end])) for reason, items in references.items()})

    return result, decisions


def saved_summary(result):
    return dict(legacy.saved_summary(result), quality=result["quality"])


def aggregate(database, tracking_run_id, start=None, end=None, cutoff_sequence=None):
    verified = verify_tracking(database, tracking_run_id)
    require_verified(verified)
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
        require_verified(verified)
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
