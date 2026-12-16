"""Import immutable ElliotAsOfProbe observations into a separate research SQLite DB.

Every snapshot keeps all four parsed CSV tables, original strings and row order.
Missing/malformed tables remain distinguishable from successful empty tables.
Tracking/aggregation tables are created but are not populated by this importer.
Use import INDEX --database DB, verify --database DB --collection-id ID,
or restore --database DB --collection-id ID --output NEW_DIRECTORY.
"""

import argparse
import base64
import csv
import hashlib
import io
import json
from pathlib import Path
import sqlite3

from verify_elliot_asof_probe import HEADERS, require, validate
from elliot_probe_monthly import build_snapshots, index_rows, part_record


SCHEMA = Path(__file__).with_name("elliot_wave_history_schema.sql")
APPLICATION_ID = 1163351624
INDEX_FIELDS = "anchor_time closed_bar_time evaluated_time status run_file".split()
COLLECTION_FIELDS = "status start_time end_time last_anchor snapshots failures".split()
COHORT_FIELDS = "symbol analysis_hash analysis_version wave_limit max_bars model_label tester_period".split()
TABLES = {"wave_collections", "wave_observations", "wave_tracking_runs", "wave_legs",
          "wave_leg_observations", "wave_events", "wave_number_links", "wave_aggregation_runs",
          "wave_aggregation_items"}


def canonical(value):
    """Keep list order and sort dictionary keys for portable payload hashes."""
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def parse_csv(data, fields):
    reader = csv.reader(io.StringIO(data.decode("utf-8-sig"), newline=""), strict=True)
    require(next(reader, None) == fields, "incompatible CSV header")
    rows = []
    for line, values in enumerate(reader, 2):
        require(len(values) == len(fields), f"line {line}: invalid field count")
        rows.append(dict(zip(fields, values)))

    return rows


def safe_name(name):
    require(bool(name) and name not in (".", "..") and not any(char in name for char in '/\\:'),
            "unsafe source filename")

    return name


def file_record(root, name):
    """Hash bytes without modifying the source; error identity excludes absolute paths."""
    path = root / safe_name(name)
    require(path.resolve().parent == root.resolve(), "source file escapes collection directory")
    try:
        data = path.read_bytes()
    except FileNotFoundError:
        return dict(name=name, status="MISSING", sha256=None), None
    except OSError as error:
        return dict(name=name, status="UNREADABLE", sha256=None, errno=error.errno), None

    return dict(name=name, status="PRESENT", sha256=digest(data)), data


def build_manifest(index_path):
    """Freeze source identity before writes; malformed control CSVs fail preflight."""
    index_path = Path(index_path).resolve()
    require(index_path.name.endswith("-index.csv"), "expected *-index.csv")
    prefix = index_path.name[:-len("index.csv")]
    index_file, index_bytes = file_record(index_path.parent, index_path.name)
    collection_file, collection_bytes = file_record(index_path.parent, prefix + "collection.csv")
    require(index_bytes is not None and collection_bytes is not None, "index/collection CSV unavailable")
    rows, monthly = index_rows(index_bytes)
    completion = parse_csv(collection_bytes, COLLECTION_FIELDS)
    if monthly:
        snapshots, physical = build_snapshots(index_path.parent, prefix, rows)
        return dict(version=1, storage_format="MONTHLY_V1", index_file=index_file,
                    collection_file=collection_file, collection_rows=completion,
                    snapshots=snapshots, monthly_files=physical)
    snapshots = []
    for row in rows:
        name = safe_name(row["run_file"])
        require(name.startswith(prefix) and name.endswith("-run.csv"), "foreign snapshot filename")
        files = {role: file_record(index_path.parent, name[:-len("run.csv")] + role + ".csv")[0]
                 for role in HEADERS}
        snapshots.append(dict(index=row, files=files))

    return dict(version=1, index_file=index_file, collection_file=collection_file,
                collection_rows=completion, snapshots=snapshots)


def connect_database(path, readonly=False):
    """Reject foreign/unsupported databases; never migrate an operational database."""
    path = Path(path).resolve()
    if readonly:
        connection = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)
    else:
        path.parent.mkdir(parents=True, exist_ok=True)
        connection = sqlite3.connect(path)
    connection.row_factory = sqlite3.Row
    try:
        connection.execute("PRAGMA foreign_keys=ON")
        require(connection.execute("PRAGMA foreign_keys").fetchone()[0] == 1, "foreign keys unavailable")
        version = connection.execute("PRAGMA user_version").fetchone()[0]
        application = connection.execute("PRAGMA application_id").fetchone()[0]
        tables = {row[0] for row in connection.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        if not readonly and not tables and version == 0 and application == 0:
            connection.executescript(SCHEMA.read_text(encoding="utf-8"))
        else:
            require(version == 1 and application == APPLICATION_ID and tables == TABLES,
                    "foreign or unsupported database schema")
        if readonly:
            connection.execute("PRAGMA query_only=ON")
            connection.execute("BEGIN")
    except BaseException:
        connection.close()
        raise

    return connection


def check_collection(manifest):
    """Collection order/count failures are fatal, not fabricated observations."""
    completions = manifest["collection_rows"]
    require(len(completions) == 1, "expected one collection completion record")
    completion = completions[0]
    snapshots = manifest["snapshots"]
    require(bool(snapshots), "empty collection")
    start, end = int(completion["start_time"]), int(completion["end_time"])
    require(0 < start < end, "invalid collection period")
    require(len(snapshots) == int(completion["snapshots"]), "snapshot count mismatch")
    require(sum(item["index"]["status"] != "OK" for item in snapshots) == int(completion["failures"]),
            "failure count mismatch")
    previous = 0
    for item in snapshots:
        anchor = int(item["index"]["anchor_time"])
        require(start <= anchor < end and anchor % 3600 == 0 and anchor > previous,
                "unordered/duplicate/out-of-period anchor")
        previous = anchor
    require(previous == int(completion["last_anchor"]), "last anchor mismatch")

    return completion


def read_payload(root, item):
    """Preserve malformed bytes as base64, instead of silently replacing text."""
    tables, errors, invalid = {}, [], {}
    for role, expected in item["files"].items():
        if "offset" in expected:
            actual, data = part_record(root, expected["name"], role, expected["offset"], expected["bytes"])
        else:
            actual, data = file_record(root, expected["name"])
        require(actual == expected, f"source changed during import: {expected['name']}")
        tables[role] = None
        if data is None:
            errors.append(dict(code=actual["status"], role=role, detail=actual["status"]))
            continue
        try:
            tables[role] = parse_csv(data, HEADERS[role])
        except (UnicodeError, ValueError, csv.Error) as error:
            errors.append(dict(code="INVALID_CSV", role=role, detail=str(error)))
            invalid[role] = base64.b64encode(data).decode("ascii")

    return dict(index=item["index"], tables=tables, invalid_csv_base64=invalid, read_errors=errors)


def optional_int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def validate_payload(payload, previous_anchor, start):
    errors = list(payload["read_errors"])
    row, tables = payload["index"], payload["tables"]
    if not errors:
        try:
            validate(tables)
            run = tables["run"][0]
            anchor, closed = int(row["anchor_time"]), int(row["closed_bar_time"])
            require(int(run["requested_time"]) == anchor and run["evaluated_time"] == row["evaluated_time"],
                    "snapshot/index time mismatch")
            require(run["status"] == row["status"], "snapshot/index status mismatch")
            require(0 < closed < anchor and tables["frames"][-1]["previous_time"] == row["closed_bar_time"],
                    "closed bar/index mismatch")
            if previous_anchor is None:
                require(anchor == start, "START_NOT_OBSERVED")
            else:
                require(closed == previous_anchor, "MISSING_H1_OBSERVATION")
        except (ValueError, KeyError, IndexError) as error:
            errors.append(dict(code="VALIDATION_FAILED", detail=str(error)))

    return errors


def collection_result(connection, collection_id, inserted=0, reused=0):
    collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (collection_id,)).fetchone()
    counts = dict(connection.execute("SELECT validation_status, count(*) FROM wave_observations WHERE collection_id=? GROUP BY validation_status", (collection_id,)))

    return dict(collection_id=collection_id, source_hash=collection["source_hash"], status=collection["import_status"],
                observations=sum(counts.values()), successful=counts.get("OK", 0), failed=counts.get("ERROR", 0),
                inserted=inserted, reused=reused)


def import_collection(index_path, database_path, max_new_observations=None):
    """Commit one observation at a time; a bounded batch can be resumed safely."""
    require(max_new_observations is None or max_new_observations > 0, "batch size must be positive")
    index_path = Path(index_path).resolve()
    manifest = build_manifest(index_path)
    manifest_text = canonical(manifest)
    source_hash = digest(manifest_text.encode("utf-8"))
    connection = connect_database(database_path)
    collection_id = None
    try:
        provenance = canonical(dict(importer_sha256=digest(Path(__file__).read_bytes()),
                               validator_sha256=digest(Path(__file__).with_name("verify_elliot_asof_probe.py").read_bytes()),
                               monthly_reader_sha256=digest(Path(__file__).with_name("elliot_probe_monthly.py").read_bytes())))
        existing = connection.execute("SELECT * FROM wave_collections WHERE source_hash=?", (source_hash,)).fetchone()
        if existing is None:
            with connection:
                cursor = connection.execute("""INSERT INTO wave_collections
                    (source_hash,source_format_version,manifest_json,provenance_json,source_collection_json,import_status)
                    VALUES (?,1,?,?,?,'IMPORTING')""",
                    (source_hash, manifest_text, provenance, canonical(manifest["collection_rows"])))
                collection_id = cursor.lastrowid
        else:
            # Reject another importer version before touching its recorded status.
            require(existing["provenance_json"] == provenance, "importer/validator changed; use a new study database")
            collection_id = existing["id"]
            require(existing["manifest_json"] == manifest_text, "stored manifest differs")
        completion = check_collection(manifest)
        with connection:
            connection.execute("""UPDATE wave_collections SET period_start=?,period_end_exclusive=?,expected_observations=?,
                import_status='IMPORTING',import_error=NULL WHERE id=?""",
                (int(completion["start_time"]), int(completion["end_time"]), len(manifest["snapshots"]), collection_id))
        inserted, reused, previous, cohort = 0, 0, None, None
        for sequence, item in enumerate(manifest["snapshots"], 1):
            payload = read_payload(index_path.parent, item)
            errors = validate_payload(payload, previous, int(completion["start_time"]))
            run_rows = payload["tables"]["run"]
            mixed = False
            if run_rows is not None and len(run_rows) == 1:
                current = {field: run_rows[0][field] for field in COHORT_FIELDS}
                if cohort is None:
                    cohort = current
                elif current != cohort:
                    mixed = True
                    errors.append(dict(code="MIXED_COHORT", detail="collection mixes symbols or analysis configurations"))
            text = canonical(payload)
            payload_hash = digest(text.encode("utf-8"))
            row = item["index"]
            validation_status, error_code, error_detail = "OK", None, None
            if errors:
                validation_status, error_code, error_detail = "ERROR", errors[0]["code"], canonical(errors)
            values = (int(row["anchor_time"]), optional_int(row["evaluated_time"]), optional_int(row["closed_bar_time"]),
                      row["status"], validation_status, error_code, error_detail, 1, payload_hash, text)
            with connection:
                saved = connection.execute("""SELECT anchor_time,evaluated_time,closed_bar_time,source_status,
                    validation_status,error_code,error_detail,payload_version,payload_hash,payload_json
                    FROM wave_observations WHERE collection_id=? AND sequence_no=?""", (collection_id, sequence)).fetchone()
                if saved is None:
                    connection.execute("""INSERT INTO wave_observations (collection_id,sequence_no,anchor_time,evaluated_time,
                        closed_bar_time,source_status,validation_status,error_code,error_detail,payload_version,payload_hash,payload_json)
                        VALUES (?,?,?,?,?,?,?,?,?,?,?,?)""", (collection_id, sequence, *values))
                    inserted += 1
                else:
                    require(tuple(saved) == values, "existing observation differs; refusing overwrite")
                    reused += 1
                if cohort is not None:
                    connection.execute("UPDATE wave_collections SET cohort_json=?,symbol_name=? WHERE id=?",
                                       (canonical(cohort), cohort["symbol"], collection_id))
            require(not mixed, "collection mixes symbols or analysis configurations")
            previous = int(row["anchor_time"])
            if max_new_observations is not None and inserted >= max_new_observations:
                if sequence < len(manifest["snapshots"]):
                    return collection_result(connection, collection_id, inserted, reused)
        # Reject a source that changed after any of its observations were read.
        require(build_manifest(index_path) == manifest, "source collection changed during import")
        counts = collection_result(connection, collection_id, inserted, reused)
        require(counts["observations"] == len(manifest["snapshots"]), "stored observation count mismatch")
        status = "PARTIAL"
        if counts["failed"] == 0 and completion["status"] == "FINISHED" and cohort is not None:
            status = "READY"
        with connection:
            connection.execute("UPDATE wave_collections SET import_status=? WHERE id=?", (status, collection_id))

        return collection_result(connection, collection_id, inserted, reused)
    except Exception as error:
        if collection_id is not None:
            with connection:
                connection.execute("UPDATE wave_collections SET import_status='FAILED',import_error=? WHERE id=?",
                                   (str(error), collection_id))
        raise
    finally:
        connection.close()


def read_observations(connection, collection_id):
    """Read payloads in source order and reject any stored hash/metadata corruption."""
    collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (collection_id,)).fetchone()
    require(collection is not None, "collection not found")
    manifest = json.loads(collection["manifest_json"])
    require(digest(canonical(manifest).encode("utf-8")) == collection["source_hash"], "manifest hash mismatch")
    count = 0
    for row in connection.execute("SELECT * FROM wave_observations WHERE collection_id=? ORDER BY sequence_no", (collection_id,)):
        count += 1
        require(row["sequence_no"] == count, "non-contiguous stored sequence")
        require(count <= len(manifest["snapshots"]), "extra stored observation")
        require(row["payload_version"] == 1, "unsupported payload version")
        require(digest(row["payload_json"].encode("utf-8")) == row["payload_hash"], "payload hash mismatch")
        payload = json.loads(row["payload_json"])
        require(payload["index"] == manifest["snapshots"][count - 1]["index"], "payload index mismatch")
        require(int(payload["index"]["anchor_time"]) == row["anchor_time"], "anchor metadata mismatch")
        require(optional_int(payload["index"]["evaluated_time"]) == row["evaluated_time"]
                and optional_int(payload["index"]["closed_bar_time"]) == row["closed_bar_time"]
                and payload["index"]["status"] == row["source_status"], "observation metadata mismatch")
        yield row, payload
    if collection["import_status"] in ("READY", "PARTIAL"):
        require(count == collection["expected_observations"], "stored observation count mismatch")


def verify_collection(database_path, collection_id):
    """Validate restored tables using the existing probe validator, with no CSV dependency."""
    connection = connect_database(database_path, readonly=True)
    try:
        require(connection.execute("PRAGMA integrity_check").fetchone()[0] == "ok", "SQLite integrity check failed")
        require(not connection.execute("PRAGMA foreign_key_check").fetchall(), "foreign key check failed")
        collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (collection_id,)).fetchone()
        require(collection is not None, "collection not found")
        manifest = json.loads(collection["manifest_json"])
        completion = check_collection(manifest)
        require(collection["source_collection_json"] == canonical(manifest["collection_rows"]), "collection metadata mismatch")
        require(collection["period_start"] == int(completion["start_time"])
                and collection["period_end_exclusive"] == int(completion["end_time"])
                and collection["expected_observations"] == len(manifest["snapshots"]), "collection period/count mismatch")
        previous, successful, failed, cohort = None, 0, 0, None
        for row, payload in read_observations(connection, collection_id):
            errors = validate_payload(payload, previous, int(completion["start_time"]))
            if row["validation_status"] == "OK":
                require(not errors, "stored successful observation fails validation")
                current = {field: payload["tables"]["run"][0][field] for field in COHORT_FIELDS}
                if cohort is None:
                    cohort = current
                require(cohort == current, "mixed successful cohorts")
                successful += 1
            else:
                require(errors or row["error_code"] == "MIXED_COHORT", "unexplained failed observation")
                failed += 1
            previous = row["anchor_time"]
        if collection["import_status"] == "READY":
            require(failed == 0 and successful == collection["expected_observations"] and completion["status"] == "FINISHED",
                    "invalid READY collection")
            require(cohort == json.loads(collection["cohort_json"]), "cohort metadata mismatch")

        return dict(status="OK", collection_status=collection["import_status"], collection_id=collection_id,
                    observations=successful + failed, successful=successful, failed=failed,
                    integrity_check="ok", foreign_key_violations=0)
    finally:
        connection.close()


def write_csv(path, fields, rows):
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def restore_collection(database_path, collection_id, output):
    """Export a READY collection to a new directory; preserve field values and order, not byte formatting."""
    report = verify_collection(database_path, collection_id)
    require(report["collection_status"] == "READY", "CSV restoration requires a READY collection")
    output = Path(output)
    connection = connect_database(database_path, readonly=True)
    try:
        collection = connection.execute("SELECT * FROM wave_collections WHERE id=?", (collection_id,)).fetchone()
        manifest = json.loads(collection["manifest_json"])
        # Check every destination before creating the output directory.
        # DB exports use independent snapshot CSVs, even for monthly sources.
        snapshots = json.loads(canonical(manifest["snapshots"]))
        if manifest.get("storage_format") == "MONTHLY_V1":
            prefix = manifest["index_file"]["name"][:-len("index.csv")]
            for item in snapshots:
                row = {field: item["index"][field] for field in INDEX_FIELDS}
                row["run_file"] = prefix + row["anchor_time"] + "-run.csv"
                item["index"] = row
                for role in HEADERS:
                    item["files"][role]["name"] = prefix + row["anchor_time"] + "-" + role + ".csv"
        names = [manifest["index_file"]["name"], manifest["collection_file"]["name"]]
        names += [file["name"] for item in snapshots for file in item["files"].values()]
        for name in names:
            safe_name(name)
        require(len(names) == len(set(names)), "duplicate export filename")
        output.mkdir(parents=True, exist_ok=False)
        for row, payload in read_observations(connection, collection_id):
            files = snapshots[row["sequence_no"] - 1]["files"]
            for role, fields in HEADERS.items():
                write_csv(output / files[role]["name"], fields, payload["tables"][role])
        write_csv(output / manifest["collection_file"]["name"], COLLECTION_FIELDS, manifest["collection_rows"])
        # Write the index last: interrupted exports do not look like complete collections.
        index_path = output / manifest["index_file"]["name"]
        write_csv(index_path, INDEX_FIELDS, [item["index"] for item in snapshots])

        return dict(status="OK", observations=report["observations"], index=str(index_path))
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    importer = commands.add_parser("import")
    importer.add_argument("index", type=Path)
    importer.add_argument("--database", type=Path, default=Path("output/elliot-wave-history-study/elliot-wave-history.sqlite"))
    importer.add_argument("--max-new-observations", type=int)
    for command in ("verify", "restore"):
        action = commands.add_parser(command)
        action.add_argument("--database", type=Path, required=True)
        action.add_argument("--collection-id", type=int, required=True)
        if command == "restore":
            action.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        if args.command == "import":
            report = import_collection(args.index, args.database, args.max_new_observations)
        elif args.command == "verify":
            report = verify_collection(args.database, args.collection_id)
        else:
            report = restore_collection(args.database, args.collection_id, args.output)
        print(json.dumps(report, ensure_ascii=False, indent=2))
        if report["status"] not in ("OK", "READY"):
            return 2
    except (OSError, ValueError, csv.Error, sqlite3.Error) as error:
        print(json.dumps(dict(status="FAILED", error=str(error)), ensure_ascii=False))
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
