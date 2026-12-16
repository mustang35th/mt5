"""Publish parent aggregation V3 over verified identity V2 tracking.

Reuse V2 gap/adoption decisions unchanged. Unresolved ambiguity still rejects
publication; all source-candidate mappings are replay-verified before publishing.
Existing V1/V2 aggregator files and their provenance remain immutable.
"""

import argparse
import json
from pathlib import Path
import sqlite3

import aggregate_elliot_wave_history_v2 as gap
from aggregate_elliot_wave_history import parse_time, store_items
from import_elliot_wave_history import canonical, digest
from elliot_wave_identity_database import connect_database
from persist_elliot_wave_history import ensure_row
from persist_elliot_wave_history_v2 import TRACKER_VERSION, implementation_hash, verify_tracking
from resolve_elliot_wave_candidates import IDENTITY_POLICY
from verify_elliot_asof_probe import require

POLICY_VERSION = "FIRST_GAP_FREE_EQUIVALENT_COMPLETION_V3"
require_verified = gap.require_verified
build_result = gap.build_result
saved_summary = gap.saved_summary


def aggregator_hash():
    """Bind both unchanged adoption semantics and the new identity verifier."""
    return digest(canonical(dict(writer=digest(Path(__file__).read_bytes()),
        adoption=gap.aggregator_hash(), tracker=implementation_hash())).encode("utf-8"))


def parameters(connection, tracking_run_id, start=None, end=None, cutoff_sequence=None):
    """Preserve all V2 eligibility gates and cutoff rules, including ambiguity."""
    run, collection, config = gap.parameters(connection, tracking_run_id, start, end, cutoff_sequence)
    require(run["tracker_version"] == TRACKER_VERSION and run["tracker_source_hash"] == implementation_hash(),
            "identity V2 tracking required")
    config.update(version=3, policy_version=POLICY_VERSION, identity_policy=IDENTITY_POLICY)
    return run, collection, config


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
