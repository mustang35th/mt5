"""Register immutable H1 observation references in a separate subwave study DB.

Stage 1 only: no subwave tracking or aggregation rows are written yet. The source
is validated inside one read-only snapshot; only metadata and hashes are copied.
Registration is atomic and repeat calls compare existing rows without replacing
them. Verification distinguishes internal consistency from source replay.
"""

import argparse
import json
from pathlib import Path
import sqlite3

from import_elliot_wave_history import (
    APPLICATION_ID as SOURCE_APPLICATION_ID, COHORT_FIELDS, canonical, check_collection,
    connect_database as connect_source_database, digest, read_observations, validate_payload,
)
from verify_elliot_asof_probe import require


APPLICATION_ID = 0x454C5357
SCHEMA = Path(__file__).with_name('elliot_subwave_history_schema.sql')
TABLES = {'subwave_sources', 'subwave_source_observations', 'subwave_tracking_runs',
          'subwave_keys', 'subwave_candidate_observations', 'subwave_events', 'subwave_gaps',
          'subwave_first_completions', 'subwave_geometry_links', 'subwave_aggregation_runs',
          'subwave_shape_items', 'subwave_shape_members', 'subwave_tracking_items'}
OBSERVATION_FIELDS = ('original_observation_id', 'sequence_no', 'anchor_time', 'evaluated_time',
                      'closed_bar_time', 'source_status', 'validation_status', 'error_code',
                      'error_detail', 'payload_version', 'payload_hash')
SOURCE_FIELDS = ('source_hash', 'original_collection_id', 'original_schema_version',
                 'original_application_id', 'cohort_json', 'metadata_json', 'period_start',
                 'period_end_exclusive', 'expected_observations', 'data_quality')


def connect_database(path, readonly=False):
    """Open ELSW only; never extend or migrate the parent observation database."""
    path = Path(path).resolve()
    if readonly:
        connection = sqlite3.connect(path.as_uri() + '?mode=ro', uri=True)
    else:
        path.parent.mkdir(parents=True, exist_ok=True)
        connection = sqlite3.connect(path)
    connection.row_factory = sqlite3.Row
    try:
        connection.execute('PRAGMA foreign_keys=ON')
        require(connection.execute('PRAGMA foreign_keys').fetchone()[0] == 1, 'foreign keys unavailable')
        version = connection.execute('PRAGMA user_version').fetchone()[0]
        application = connection.execute('PRAGMA application_id').fetchone()[0]
        objects = connection.execute("SELECT type,name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'").fetchall()
        tables = {row['name'] for row in objects if row['type'] == 'table'}
        if not readonly and not objects and version == 0 and application == 0:
            connection.executescript(SCHEMA.read_text(encoding='utf-8'))
        else:
            require(version == 1 and application == APPLICATION_ID and tables == TABLES,
                    'foreign or unsupported subwave database schema')
        if readonly:
            connection.execute('PRAGMA query_only=ON')
            connection.execute('BEGIN')
    except BaseException:
        connection.close()
        raise
    return connection


def binding_hash(source, observations):
    """Bind source scope and all reference metadata, independent of filesystem location."""
    metadata = {field: source[field] for field in SOURCE_FIELDS}
    # Include full metadata as well as the original ID/sequence/time/payload mapping.
    # This also detects altered error flags, closed-bar times or provenance on replay.
    return digest(canonical(dict(version=1, source=metadata, observations=observations)).encode('utf-8'))


def read_source(database, collection_id):
    """Verify metadata and payloads in the same source snapshot before any destination write."""
    connection = connect_source_database(database, readonly=True)
    try:
        require(connection.execute('PRAGMA integrity_check').fetchone()[0] == 'ok', 'source integrity check failed')
        require(not connection.execute('PRAGMA foreign_key_check').fetchall(), 'source foreign key violations')
        collection = connection.execute('SELECT * FROM wave_collections WHERE id=?', (collection_id,)).fetchone()
        require(collection is not None, 'source collection not found')
        require(collection['import_status'] in ('READY', 'PARTIAL'), 'source collection is not complete')
        manifest = json.loads(collection['manifest_json'])
        require(digest(canonical(manifest).encode('utf-8')) == collection['source_hash'], 'source manifest hash mismatch')
        completion = check_collection(manifest)
        require(completion['status'] == 'FINISHED', 'unfinished source collection')
        require(collection['source_collection_json'] == canonical(manifest['collection_rows']), 'source collection metadata differs')
        require(collection['period_start'] == int(completion['start_time'])
                and collection['period_end_exclusive'] == int(completion['end_time'])
                and collection['expected_observations'] == len(manifest['snapshots']), 'source period/count differs')
        cohort = json.loads(collection['cohort_json'] or 'null')
        require(isinstance(cohort, dict) and cohort.get('tester_period') == '16385', 'H1 source cohort required')
        require(collection['symbol_name'] == cohort.get('symbol'), 'source symbol differs')
        observations, previous, successful, failed = [], None, 0, 0
        for row, payload in read_observations(connection, collection_id):
            errors = validate_payload(payload, previous, collection['period_start'])
            run_rows = payload['tables']['run']
            if run_rows is not None and len(run_rows) == 1:
                current = {field: run_rows[0][field] for field in COHORT_FIELDS}
                require(current == cohort, 'source mixes analysis cohorts')
            if errors:
                require(row['validation_status'] == 'ERROR' and row['error_code'] == errors[0]['code']
                        and row['error_detail'] == canonical(errors), 'source stored error differs from validation')
                failed += 1
            else:
                require(row['validation_status'] == 'OK' and row['error_code'] is None
                        and row['error_detail'] is None, 'source successful observation differs')
                successful += 1
            metadata = {field: row[field] for field in OBSERVATION_FIELDS if field != 'original_observation_id'}
            metadata['original_observation_id'] = row['id']
            observations.append(metadata)
            previous = row['anchor_time']
        require(successful > 0, 'source has no validated H1 observations')
        quality = 'PARTIAL' if failed else 'READY'
        require(collection['import_status'] == quality, 'source data quality differs')
        source = dict(source_hash=collection['source_hash'], original_collection_id=collection_id,
                      original_schema_version=1, original_application_id=SOURCE_APPLICATION_ID,
                      cohort_json=canonical(cohort),
                      metadata_json=canonical({field: collection[field] for field in (
                          'source_format_version', 'environment', 'server_name', 'provenance_json', 'source_collection_json')}),
                      period_start=collection['period_start'], period_end_exclusive=collection['period_end_exclusive'],
                      expected_observations=collection['expected_observations'], data_quality=quality)
        source['source_binding_hash'] = binding_hash(source, observations)
        return source, observations
    finally:
        connection.close()


def check_internal(connection, source_id):
    """Validate saved references without claiming that external price payloads were replayed."""
    require(connection.execute('PRAGMA integrity_check').fetchone()[0] == 'ok', 'subwave integrity check failed')
    require(not connection.execute('PRAGMA foreign_key_check').fetchall(), 'subwave foreign key violations')
    source = connection.execute('SELECT * FROM subwave_sources WHERE id=?', (source_id,)).fetchone()
    require(source is not None and source['registration_status'] == 'READY', 'READY source registration required')
    source = dict(source)
    observations = [{field: row[field] for field in OBSERVATION_FIELDS} for row in connection.execute(
        'SELECT * FROM subwave_source_observations WHERE source_id=? ORDER BY sequence_no', (source_id,))]
    require(len(observations) == source['expected_observations'], 'registered observation count differs')
    previous = None
    for sequence, row in enumerate(observations, 1):
        require(row['sequence_no'] == sequence, 'registered sequence is not contiguous')
        anchor = row['anchor_time']
        require(source['period_start'] <= anchor < source['period_end_exclusive']
                and (previous is None or previous < anchor), 'registered observation time differs')
        previous = anchor
    require(binding_hash(source, observations) == source['source_binding_hash'], 'registered binding hash mismatch')
    quality = 'PARTIAL' if any(row['validation_status'] == 'ERROR' for row in observations) else 'READY'
    require(source['data_quality'] == quality, 'registered data quality differs')
    return source, observations


def compare_source(saved_source, saved_observations, source, observations):
    """Reject altered or extra saved references; no UPDATE/REPLACE repair is permitted."""
    require(all(saved_source[field] == value for field, value in source.items()),
            'registered source differs; refusing overwrite')
    require(saved_observations == observations, 'registered observations differ; refusing overwrite')


def insert_observation(connection, source_id, observation):
    """Insert one reference inside the caller's atomic registration transaction."""
    fields = ('source_id',) + OBSERVATION_FIELDS
    connection.execute(f"INSERT INTO subwave_source_observations ({','.join(fields)}) VALUES ({','.join('?' for _ in fields)})",
                       (source_id,) + tuple(observation[field] for field in OBSERVATION_FIELDS))


def registration_result(source_id, source, observations, inserted=0, verification_scope=None):
    """Keep processing success distinct from known gaps in the source collection."""
    result = dict(status='READY', source_id=source_id, source_binding_hash=source['source_binding_hash'],
                  data_quality=source['data_quality'], observations=len(observations),
                  successful=sum(row['validation_status'] == 'OK' for row in observations),
                  failed=sum(row['validation_status'] == 'ERROR' for row in observations))
    if verification_scope is None:
        result.update(inserted=inserted, reused=len(observations)-inserted)
    else:
        result.update(verification_status='OK', verification_scope=verification_scope)
    return result


def require_separate_paths(source, destination):
    """Reject both identical paths and filesystem aliases before opening a writer."""
    source, destination = Path(source).resolve(), Path(destination).resolve()
    require(source != destination and not (source.exists() and destination.exists() and source.samefile(destination)),
            'source and destination databases must be different')


def register_source(source_database, database, collection_id=1):
    """Validate first, then atomically register all references or compare a prior registration."""
    require_separate_paths(source_database, database)
    source, observations = read_source(source_database, collection_id)
    connection = connect_database(database)
    try:
        connection.execute('BEGIN IMMEDIATE')
        existing = connection.execute('SELECT id FROM subwave_sources WHERE source_binding_hash=?',
                                      (source['source_binding_hash'],)).fetchone()
        if existing is not None:
            saved_source, saved_observations = check_internal(connection, existing['id'])
            compare_source(saved_source, saved_observations, source, observations)
            connection.rollback()
            return registration_result(existing['id'], source, observations)
        # Reimported source IDs may legitimately differ, but a corrupted saved
        # binding must not be hidden by adding another registration alongside it.
        for previous in connection.execute('SELECT id FROM subwave_sources WHERE source_hash=? AND original_collection_id=?',
                                           (source['source_hash'], collection_id)).fetchall():
            check_internal(connection, previous['id'])
        values = dict(source, registration_status='REGISTERING', original_path_hint=str(Path(source_database).resolve()))
        cursor = connection.execute(f"INSERT INTO subwave_sources ({','.join(values)}) VALUES ({','.join('?' for _ in values)})", tuple(values.values()))
        source_id = cursor.lastrowid
        for observation in observations:
            insert_observation(connection, source_id, observation)
        connection.execute("UPDATE subwave_sources SET registration_status='READY' WHERE id=?", (source_id,))
        saved_source, saved_observations = check_internal(connection, source_id)
        compare_source(saved_source, saved_observations, source, observations)
        connection.commit()
        return registration_result(source_id, source, observations, inserted=len(observations))
    except BaseException:
        connection.rollback()
        raise
    finally:
        connection.close()


def verify_source(database, source_id, source_database=None):
    """Check internal hashes, optionally replaying the explicitly supplied read-only source."""
    connection = connect_database(database, readonly=True)
    try:
        source, observations = check_internal(connection, source_id)
        scope = 'INTERNAL'
        if source_database is not None:
            require_separate_paths(source_database, database)
            replayed_source, replayed_observations = read_source(source_database, source['original_collection_id'])
            compare_source(source, observations, replayed_source, replayed_observations)
            scope = 'SOURCE_REPLAY'
        return registration_result(source_id, source, observations, verification_scope=scope)
    finally:
        connection.close()


def main():
    """Expose stage-one register/verify commands without claiming tracking is implemented."""
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    register = commands.add_parser('register')
    register.add_argument('--source', type=Path, required=True)
    register.add_argument('--collection-id', type=int, default=1)
    register.add_argument('--database', type=Path, required=True)
    verify = commands.add_parser('verify')
    verify.add_argument('--database', type=Path, required=True)
    verify.add_argument('--source-id', type=int, required=True)
    verify.add_argument('--source', type=Path)
    args = parser.parse_args()
    try:
        if args.command == 'register':
            result = register_source(args.source, args.database, args.collection_id)
        else:
            result = verify_source(args.database, args.source_id, args.source)
        print(json.dumps(result, ensure_ascii=False, indent=2))
    except (ValueError, OSError, sqlite3.Error, KeyError, TypeError) as error:
        parser.exit(1, json.dumps(dict(status='FAILED', error=str(error)), ensure_ascii=False) + '\n')


if __name__ == '__main__':
    main()
