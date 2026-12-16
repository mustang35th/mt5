"""Persist and verify V3 subwave tracking with atomic observation checkpoints.

Reuse the research engine without changing its completion/adoption rules. Replay
the committed prefix before resuming; compare every stored field and reject extra
rows instead of repairing history. Source payloads remain read-only. Aggregation
tables are not populated by this stage.
"""

import argparse
from collections import Counter
import json
from pathlib import Path
import sqlite3

from import_elliot_wave_history import canonical, digest, read_observations
from persist_elliot_subwave_history import (
    OBSERVATION_FIELDS, check_internal, connect_database, connect_source_database,
    require_separate_paths, verify_source,
)
from study_elliot_subwaves import POLICY, PilotTracker, extract, geometry_key
from verify_elliot_asof_probe import require


FIRST_KINDS = {'FIRST_SEEN_COMPLETE', 'OBSERVED_TRANSITION', 'AFTER_GAP',
               'AFTER_DISAPPEARANCE', 'AFTER_INVALID_ENDPOINT', 'AFTER_AMBIGUOUS_EVIDENCE'}
TRACKING_TABLES = ('subwave_keys', 'subwave_candidate_observations', 'subwave_events',
                   'subwave_gaps', 'subwave_first_completions', 'subwave_geometry_links')


def implementation():
    """Pin the writer, schema, registration, engine and all analytical dependencies."""
    names = ('persist_elliot_subwave_tracking.py', 'persist_elliot_subwave_history.py',
             'elliot_subwave_history_schema.sql', 'study_elliot_subwaves.py',
             'aggregate_elliot_wave_history.py', 'import_elliot_wave_history.py',
             'track_elliot_wave_history.py', 'verify_elliot_asof_probe.py')
    hashes = {name: digest(Path(__file__).with_name(name).read_bytes()) for name in names}
    return canonical(hashes), digest(canonical(hashes).encode('utf-8'))


def run_metadata(source):
    """Keep paths and local destination IDs outside deterministic configuration hashes."""
    provenance, implementation_hash = implementation()
    config = canonical(dict(version=1, source_binding_hash=source['source_binding_hash'],
                            policy=POLICY, timeframe=16385, candidate_ordinal_base=0))
    return dict(policy_version=POLICY, implementation_hash=implementation_hash,
                implementation_json=provenance, config_hash=digest(config.encode('utf-8')),
                config_json=config, data_quality=source['data_quality'])


def ensure_row(connection, table, identity, values, writing):
    """Compare immutable fields before returning a saved ID; never replace a row."""
    fields = dict(identity, **values)
    where = ' AND '.join(field + '=?' for field in identity)
    row = connection.execute(f'SELECT * FROM {table} WHERE {where}', tuple(identity.values())).fetchone()
    if row is not None:
        require(all(row[field] == value for field, value in fields.items()), f'stored {table} differs; refusing overwrite')
        return row['id']
    require(writing, f'missing committed row in {table}')
    cursor = connection.execute(f"INSERT INTO {table} ({','.join(fields)}) VALUES ({','.join('?' for _ in fields)})", tuple(fields.values()))
    return cursor.lastrowid


def advance(tracker, metadata, previous_anchor, candidates):
    """Match study() boundary/failure handling; failures do not manufacture LOST events."""
    anchor, sequence = metadata['anchor_time'], metadata['sequence_no']
    closed = metadata['closed_bar_time']
    if previous_anchor is None and anchor != tracker.start:
        tracker.gap(sequence, tracker.start, anchor, 'START_NOT_OBSERVED', upper_inclusive=False)
    if previous_anchor is not None and closed is not None and closed > 0 and closed != previous_anchor:
        require(previous_anchor < closed < anchor, 'invalid missing-bar gap')
        tracker.gap(sequence, previous_anchor, closed, 'MISSING_H1_OBSERVATION', lower_inclusive=False)
    if metadata['validation_status'] != 'OK':
        tracker.gap(sequence, anchor, anchor, metadata['error_detail'])
    else:
        tracker.observe(sequence, anchor, metadata['original_observation_id'], metadata['payload_hash'], candidates)


class TrackingStore:
    """Resolve local IDs while retaining the exact engine's original source IDs in JSON."""

    def __init__(self, connection, run):
        self.connection = connection
        self.run = run
        self.key_ids = {}
        self.accepted_sequences = {}
        self.previous_ids = {}
        self.geometries = set()
        self.counts = Counter()

    def key(self, candidate, sequence, unique, writing):
        """Create all keys, including ambiguous-only keys; record first acceptance separately."""
        key = candidate['key']
        if key not in self.key_ids:
            fields = dict(timeframe=16385, direction=candidate['direction'], parent_number=candidate['parent_number'],
                          parent_start_time=int(candidate['parent_key'].split(':')[-1]),
                          sub_label=candidate['label'], sub_start_time=candidate['start_time'])
            self.key_ids[key] = ensure_row(self.connection, 'subwave_keys',
                dict(tracking_run_id=self.run['id'], legacy_key=key), fields, writing)
            self.accepted_sequences[key] = None
            self.counts['subwave_keys'] += 1
        key_id = self.key_ids[key]
        if unique and self.accepted_sequences[key] is None:
            saved = self.connection.execute('SELECT first_accepted_sequence_no FROM subwave_keys WHERE id=?', (key_id,)).fetchone()[0]
            if saved is None:
                require(writing, 'missing first accepted sequence')
                self.connection.execute('UPDATE subwave_keys SET first_accepted_sequence_no=? WHERE id=? AND first_accepted_sequence_no IS NULL', (sequence, key_id))
            else:
                require(saved == sequence, 'first accepted sequence differs')
            self.accepted_sequences[key] = sequence
        return key_id

    def save_step(self, metadata, observation_id, candidates, tracker, event_start, gap_start, writing):
        """Persist the complete observation delta inside the caller's transaction."""
        run_id, source_id = self.run['id'], self.run['source_id']
        sequence = metadata['sequence_no']
        key_counts = Counter(item['key'] for item in candidates)
        key_ordinals, current_ids = Counter(), {}
        for ordinal, item in enumerate(candidates):
            key = item['key']
            unique = key_counts[key] == 1
            key_id = self.key(item, sequence, unique, writing)
            text = canonical(item)
            fields = dict(source_id=source_id, key_id=key_id, key_candidate_ordinal=key_ordinals[key],
                          key_candidate_count=key_counts[key], start_time=item['start_time'], end_time=item['end_time'],
                          start_price=item['start_price'], end_price=item['end_price'], pip_size=item['pip_size'], pips=item['pips'],
                          parent_sequence_json=canonical(item['parent_sequence']), candidate_status=item['status'],
                          is_complete=int(item['complete']), completion_reason=item['completion_reason'], successor_kind=item['successor_kind'],
                          start_point_row=item['start']['row'], end_point_row=item['end']['row'],
                          successor_point_row=item['successor']['row'] if item['successor'] is not None else None,
                          successor_origin_row=item['successor_origin']['row'] if item['successor_origin'] is not None else None,
                          candidate_json=text, candidate_hash=digest(text.encode('utf-8')))
            candidate_id = ensure_row(self.connection, 'subwave_candidate_observations',
                dict(tracking_run_id=run_id, observation_id=observation_id, candidate_ordinal=ordinal), fields, writing)
            self.counts['subwave_candidate_observations'] += 1
            key_ordinals[key] += 1
            if unique:
                current_ids[key] = candidate_id
                if item['status'] == 'OBSERVED':
                    geometry = canonical(list(geometry_key(item)))
                    if (geometry, key) not in self.geometries:
                        ensure_row(self.connection, 'subwave_geometry_links',
                            dict(tracking_run_id=run_id, key_id=key_id, geometry_key=geometry),
                            dict(first_candidate_id=candidate_id), writing)
                        self.geometries.add((geometry, key))
                        self.counts['subwave_geometry_links'] += 1
        for index in range(event_start, len(tracker.events)):
            event = tracker.events[index]
            key = event['key']
            key_id = self.key_ids[key]
            require(event['observation_id'] == metadata['original_observation_id'], 'event observation differs')
            ensure_row(self.connection, 'subwave_events', dict(tracking_run_id=run_id, event_sequence_no=index + 1),
                       dict(source_id=source_id, observation_id=observation_id, key_id=key_id, event_type=event['event'],
                            before_candidate_id=self.previous_ids.get(key), after_candidate_id=current_ids.get(key),
                            detail_json=canonical(event)), writing)
            self.counts['subwave_events'] += 1
            if event['event'] in FIRST_KINDS:
                first = tracker.states[key]['first_completion']
                ensure_row(self.connection, 'subwave_first_completions', dict(tracking_run_id=run_id, key_id=key_id),
                           dict(source_id=source_id, observation_id=observation_id, candidate_id=current_ids[key],
                                completion_kind=first['kind'], first_values_json=canonical(first)), writing)
                self.counts['subwave_first_completions'] += 1
        for index in range(gap_start, len(tracker.gaps)):
            gap = tracker.gaps[index]
            ensure_row(self.connection, 'subwave_gaps', dict(tracking_run_id=run_id, gap_sequence_no=index + 1),
                       dict(source_id=source_id, detected_observation_id=observation_id,
                            lower_time=gap['lower'], upper_time=gap['upper'], lower_inclusive=int(gap['lower_inclusive']),
                            upper_inclusive=int(gap['upper_inclusive']), reason=gap['reason']), writing)
            self.counts['subwave_gaps'] += 1
        self.previous_ids.update(current_ids)

    def verify_totals(self):
        """Reject missing/extra committed data, including rows beyond the checkpoint."""
        for table in TRACKING_TABLES:
            actual = self.connection.execute(f'SELECT count(*) FROM {table} WHERE tracking_run_id=?', (self.run['id'],)).fetchone()[0]
            require(actual == self.counts[table], f'unexpected rows in {table}')
        for key, key_id in self.key_ids.items():
            saved = self.connection.execute('SELECT first_accepted_sequence_no FROM subwave_keys WHERE id=?', (key_id,)).fetchone()[0]
            require(saved == self.accepted_sequences[key], 'stored key acceptance differs')


def replay(connection, raw, source, run, writing=False, max_new_observations=None):
    """Compare the entire prefix before committing new observations; never mutate READY runs."""
    expected_metadata = run_metadata(source)
    require(all(run[field] == value for field, value in expected_metadata.items()), 'tracking implementation/configuration differs')
    checkpoint = run['last_committed_sequence_no']
    require(0 <= checkpoint <= source['expected_observations'], 'invalid tracking checkpoint')
    require(run['status'] != 'READY' or checkpoint == source['expected_observations'], 'READY tracking is incomplete')
    tracker = PilotTracker(source['period_start'], source['period_end_exclusive'], POLICY,
                           dict(cohort=json.loads(source['cohort_json']), source_hash=source['source_hash'],
                                collection_id=source['original_collection_id']))
    store = TrackingStore(connection, run)
    metadata_rows = {row['sequence_no']: dict(row) for row in connection.execute(
        'SELECT * FROM subwave_source_observations WHERE source_id=? ORDER BY sequence_no', (source['id'],))}
    previous_anchor, processed, inserted = None, 0, 0
    statuses, ignored = Counter(), Counter()
    prefix_verified = False
    if checkpoint == 0:
        store.verify_totals()
        prefix_verified = True
    try:
        for row, payload in read_observations(raw, source['original_collection_id']):
            sequence = row['sequence_no']
            if not writing and sequence > checkpoint:
                break
            registered = metadata_rows[sequence]
            current = {field: row[field] for field in OBSERVATION_FIELDS if field != 'original_observation_id'}
            current['original_observation_id'] = row['id']
            require(all(registered[field] == value for field, value in current.items()), 'source observation changed since registration')
            candidates, outside = [], {}
            if row['validation_status'] == 'OK':
                candidates, outside = extract(payload['tables'], row['anchor_time'], POLICY)
            event_start, gap_start = len(tracker.events), len(tracker.gaps)
            advance(tracker, registered, previous_anchor, candidates)
            new = writing and sequence > checkpoint
            if new:
                require(prefix_verified and run['status'] != 'READY', 'cannot append before prefix validation')
                connection.execute('BEGIN IMMEDIATE')
                live = connection.execute('SELECT last_committed_sequence_no,status FROM subwave_tracking_runs WHERE id=?', (run['id'],)).fetchone()
                require(live['last_committed_sequence_no'] == sequence - 1 and live['status'] != 'READY', 'tracking checkpoint changed concurrently')
            store.save_step(registered, registered['id'], candidates, tracker, event_start, gap_start, new)
            if new:
                connection.execute("UPDATE subwave_tracking_runs SET last_committed_sequence_no=?,status='BUILDING',error_detail=NULL WHERE id=?",
                                   (sequence, run['id']))
                connection.commit()
                inserted += 1
            processed = sequence
            statuses.update(item['status'] for item in candidates)
            ignored.update(outside)
            previous_anchor = row['anchor_time']
            if processed == checkpoint:
                store.verify_totals()
                prefix_verified = True
            if max_new_observations is not None and inserted >= max_new_observations:
                break
        require(prefix_verified, 'source ended before committed checkpoint')
        store.verify_totals()
        complete = processed == source['expected_observations']
        if writing and complete and run['status'] != 'READY':
            connection.execute('BEGIN IMMEDIATE')
            live = connection.execute('SELECT last_committed_sequence_no FROM subwave_tracking_runs WHERE id=?', (run['id'],)).fetchone()[0]
            require(live == processed, 'tracking checkpoint changed concurrently')
            store.verify_totals()
            connection.execute("UPDATE subwave_tracking_runs SET status='READY',error_detail=NULL WHERE id=?", (run['id'],))
            connection.commit()
        calculated_status = 'READY' if complete else 'BUILDING'
        reported_status = calculated_status if writing else run['status']
        return dict(status=reported_status, calculated_status=calculated_status, tracking_run_id=run['id'], source_id=source['id'],
                    data_quality=source['data_quality'], processed_observations=processed, inserted_observations=inserted,
                    reused_observations=processed-inserted, saved_counts={table: store.counts[table] for table in TRACKING_TABLES},
                    candidate_status_counts=dict(statuses), ignored_point_occurrences=dict(ignored),
                    tracking_result=tracker.result())
    except BaseException as error:
        if writing:
            connection.rollback()
            # Do not change a prior READY run or a prefix that failed verification.
            if prefix_verified and run['status'] != 'READY':
                with connection:
                    connection.execute("UPDATE subwave_tracking_runs SET status='FAILED',error_detail=? WHERE id=? AND last_committed_sequence_no=? AND status!='READY'",
                                       (str(error), run['id'], processed))
        raise


def persist_tracking(database, source_id, source_database, max_new_observations=None):
    """Persist or resume the current immutable V3 implementation for a registered source."""
    require(max_new_observations is None or max_new_observations > 0, 'batch size must be positive')
    require_separate_paths(source_database, database)
    verify_source(database, source_id, source_database)
    connection = connect_database(database)
    raw = None
    try:
        source, _ = check_internal(connection, source_id)
        fields = run_metadata(source)
        connection.execute('BEGIN IMMEDIATE')
        # Processing state is mutable; it must not be part of the immutable comparison.
        run = connection.execute('SELECT * FROM subwave_tracking_runs WHERE source_id=? AND policy_version=? AND implementation_hash=? AND config_hash=?',
                                 (source_id, POLICY, fields['implementation_hash'], fields['config_hash'])).fetchone()
        if run is None:
            values = dict(source_id=source_id, **fields, status='BUILDING', last_committed_sequence_no=0)
            cursor = connection.execute(f"INSERT INTO subwave_tracking_runs ({','.join(values)}) VALUES ({','.join('?' for _ in values)})", tuple(values.values()))
            run_id = cursor.lastrowid
        else:
            run_id = run['id']
        connection.commit()
        run = dict(connection.execute('SELECT * FROM subwave_tracking_runs WHERE id=?', (run_id,)).fetchone())
        raw = connect_source_database(source_database, readonly=True)
        return replay(connection, raw, source, run, writing=True, max_new_observations=max_new_observations)
    finally:
        if raw is not None:
            raw.close()
        connection.close()


def verify_tracking(database, tracking_run_id, source_database):
    """Read-only source replay verifies every persisted tracking field and the complete prefix."""
    require_separate_paths(source_database, database)
    connection = connect_database(database, readonly=True)
    raw = None
    try:
        run = connection.execute('SELECT * FROM subwave_tracking_runs WHERE id=?', (tracking_run_id,)).fetchone()
        require(run is not None, 'tracking run not found')
        run = dict(run)
        verify_source(database, run['source_id'], source_database)
        source, _ = check_internal(connection, run['source_id'])
        raw = connect_source_database(source_database, readonly=True)
        result = replay(connection, raw, source, run)
        result.update(verification_status='OK', verification_scope='SOURCE_REPLAY', stored_status=run['status'])
        return result
    finally:
        if raw is not None:
            raw.close()
        connection.close()


def main():
    """Track/resume or verify; optionally export the verified engine result for comparison."""
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    track = commands.add_parser('track')
    track.add_argument('--source-id', type=int, required=True)
    track.add_argument('--max-new-observations', type=int)
    verify = commands.add_parser('verify')
    verify.add_argument('--tracking-run-id', type=int, required=True)
    for command in (track, verify):
        command.add_argument('--database', type=Path, required=True)
        command.add_argument('--source', type=Path, required=True)
        command.add_argument('--result-json', type=Path)
    args = parser.parse_args()
    try:
        if args.result_json is not None:
            require(not args.result_json.exists(), 'result JSON must be a new file')
        if args.command == 'track':
            result = persist_tracking(args.database, args.source_id, args.source, args.max_new_observations)
        else:
            result = verify_tracking(args.database, args.tracking_run_id, args.source)
        if args.result_json is not None:
            with args.result_json.open('x', encoding='utf-8') as stream:
                stream.write(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
        print(json.dumps({key: value for key, value in result.items() if key != 'tracking_result'}, ensure_ascii=False, indent=2))
    except (ValueError, OSError, sqlite3.Error, KeyError, TypeError) as error:
        parser.exit(1, json.dumps(dict(status='FAILED', error=str(error)), ensure_ascii=False) + '\n')


if __name__ == '__main__':
    main()
