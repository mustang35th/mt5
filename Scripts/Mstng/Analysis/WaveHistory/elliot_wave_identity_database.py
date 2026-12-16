"""Read raw observations in an identity V2 research database.

Keep the immutable V1 importer untouched. Only the exact V1 table set or its
explicit identity extension is accepted; raw verification remains identical.
New raw imports still use import_elliot_wave_history.py before extension setup.
"""

import json
from pathlib import Path
import sqlite3

from import_elliot_wave_history import (
    APPLICATION_ID, COHORT_FIELDS, SCHEMA, TABLES, canonical, check_collection,
    read_observations, validate_payload,
)
from verify_elliot_asof_probe import require

EXTENSION_TABLES = {"wave_identity_schema", "wave_candidate_resolutions"}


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
            require(version == 1 and application == APPLICATION_ID and tables in (TABLES, TABLES | EXTENSION_TABLES),
                    "foreign or unsupported database schema")
        if readonly:
            connection.execute("PRAGMA query_only=ON")
            connection.execute("BEGIN")
    except BaseException:
        connection.close()
        raise

    return connection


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

