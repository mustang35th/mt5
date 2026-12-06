"""Persist period-specific V3 shape and continuous-tracking decisions atomically.

Rebuild from saved candidates and verify all tracking rows before aggregation.
Creation additionally requires source replay. Read-only verification can run with
or without the original source, explicitly reporting its verification scope.
The cutoff remains the complete tracking run's end, not the requested period end.
"""

import argparse
from collections import defaultdict
import json
from pathlib import Path
import sqlite3

from aggregate_elliot_wave_history import parse_time, server_time
from import_elliot_wave_history import canonical, digest
from persist_elliot_subwave_history import check_internal, connect_database, require_separate_paths
from persist_elliot_subwave_tracking import (
    TrackingStore, advance, ensure_row, implementation, run_metadata, verify_tracking,
)
from study_elliot_subwaves import POLICY, PilotTracker, summarize
from verify_elliot_asof_probe import require


def aggregator_hash():
    """Pin aggregation semantics and the exact writer/engine used for source replay."""
    _, tracker_hash = implementation()
    return digest(canonical(dict(version=1, writer=digest(Path(__file__).read_bytes()),
                                 tracker=tracker_hash)).encode('utf-8'))


def rebuild_tracking(connection, tracking_run_id):
    """Read candidates from the destination and verify every stored tracking representation."""
    run = connection.execute('SELECT * FROM subwave_tracking_runs WHERE id=?', (tracking_run_id,)).fetchone()
    require(run is not None and run['status'] == 'READY', 'verified READY tracking required')
    run = dict(run)
    source, _ = check_internal(connection, run['source_id'])
    expected = run_metadata(source)
    require(all(run[field] == value for field, value in expected.items()), 'tracking implementation/configuration differs')
    require(run['last_committed_sequence_no'] == source['expected_observations'], 'incomplete tracking checkpoint')
    tracker = PilotTracker(source['period_start'], source['period_end_exclusive'], POLICY,
                           dict(cohort=json.loads(source['cohort_json']), source_hash=source['source_hash'],
                                collection_id=source['original_collection_id']))
    store = TrackingStore(connection, run)
    metadata = list(connection.execute('SELECT * FROM subwave_source_observations WHERE source_id=? ORDER BY sequence_no', (source['id'],)))
    previous = None
    for row in metadata:
        candidates = [json.loads(item['candidate_json']) for item in connection.execute(
            'SELECT candidate_json FROM subwave_candidate_observations WHERE tracking_run_id=? AND observation_id=? ORDER BY candidate_ordinal',
            (tracking_run_id, row['id']))]
        require(row['validation_status'] == 'OK' or not candidates, 'failed observation has candidates')
        event_start, gap_start = len(tracker.events), len(tracker.gaps)
        advance(tracker, row, previous, candidates)
        store.save_step(row, row['id'], candidates, tracker, event_start, gap_start, False)
        previous = row['anchor_time']
    store.verify_totals()
    require(tracker.last_observation is not None, 'no successful classification cutoff')
    return run, source, metadata, tracker, store


def parameters(run, source, metadata, tracker, start, end):
    """Fix the requested period and both processed/successful cutoffs explicitly."""
    start = source['period_start'] if start is None else start
    end = source['period_end_exclusive'] if end is None else end
    require(source['period_start'] <= start < end <= source['period_end_exclusive'], 'aggregation period outside source or empty')
    processed = metadata[-1]
    classified = metadata[tracker.last_observation['sequence_no'] - 1]
    config = dict(version=1, policy_version=POLICY, source_binding_hash=source['source_binding_hash'],
                  tracker_implementation_hash=run['implementation_hash'], tracker_config_hash=run['config_hash'],
                  period_start=start, period_end_exclusive=end,
                  processed_cutoff_sequence=processed['sequence_no'],
                  processed_cutoff_original_observation_id=processed['original_observation_id'],
                  classification_cutoff=tracker.last_observation,
                  percentile_method='LINEAR_N_MINUS_ONE', pips_unit='NATIVE',
                  shape_gap_free_sensitivity=True, cutoff_mode='COMPLETE_TRACKING_RUN')
    fields = dict(source_id=source['id'], policy_version=POLICY, parameters_json=canonical(config),
                  period_start=start, period_end_exclusive=end,
                  processed_cutoff_observation_id=processed['id'], classification_cutoff_observation_id=classified['id'])
    return config, fields


def period_bucket(first, start, end):
    """Distinguish carryover from adoption; preserve other exclusions independently."""
    if start <= first['values']['end_time'] < end:
        if start <= first['anchor_time'] < end:
            return 'IN_PERIOD'
        if first['anchor_time'] >= end:
            return 'CARRYOVER'
    return 'OUTSIDE_PERIOD'


def build_summary(result, config):
    """Keep all decisions, plus separate monthly and gap-free reference summaries."""
    shapes = result['shape_records']
    adopted = [row for row in shapes if row['disposition'] == 'ADOPTED']
    months = defaultdict(list)
    for row in adopted:
        months[server_time(row['first_completion']['values']['end_time'])[:7]].append(row)
    carryovers = []
    for row in shapes:
        first = row['first_completion']
        if period_bucket(first, config['period_start'], config['period_end_exclusive']) == 'CARRYOVER':
            carryovers.append(dict(segment_id=row['segment_id'], first_completion_key=row['first_completion_key'],
                                   label=row['label'], direction=row['direction'], pips=first['values']['pips'],
                                   end_time=first['values']['end_time'], completion_time=first['anchor_time'],
                                   completion_kind=first['kind'], exclusion_reasons=row['exclusion_reasons']))
    gap_free = [row for row in adopted if not row['first_completion']['gap_evidence']]
    return dict(shape_summary=result['shape_summary'], tracking_summary=result['tracking_summary'],
                shape_reason_counts=result['shape_reason_counts'], tracking_reason_counts=result['reason_counts'],
                shape_items=len(shapes), tracking_items=len(result['records']),
                shape_members=sum(len(row['related_keys']) for row in shapes),
                carryover_shapes=carryovers, gap_affected_shape_count=len(adopted)-len(gap_free),
                shape_gap_free_summary=summarize(gap_free, ('i','iii','v','CHANGED')),
                by_endpoint_month={month:summarize(rows, ('i','iii','v','CHANGED')) for month,rows in sorted(months.items())},
                classification_cutoff=result['classification_cutoff'],
                note='Shape and tracking overlap; do not add counts. Classification uses the full tracking cutoff. Native pips only.')


def store_items(connection, aggregation_id, run_id, result, config, store, writing):
    """Save or compare every decision and related-key reference, including excluded records."""
    first_ids = {row['key_id']:row['id'] for row in connection.execute(
        'SELECT id,key_id FROM subwave_first_completions WHERE tracking_run_id=?', (run_id,))}
    geometry_ids = {(row['geometry_key'],row['key_id']):row['first_candidate_id'] for row in connection.execute(
        'SELECT geometry_key,key_id,first_candidate_id FROM subwave_geometry_links WHERE tracking_run_id=?', (run_id,))}
    members = 0
    for row in result['shape_records']:
        geometry = canonical(row['geometry'])
        fields = dict(tracking_run_id=run_id, geometry_key=geometry,
                      first_completion_id=first_ids[store.key_ids[row['first_completion_key']]],
                      label=row['label'], direction=row['direction'], parent_number=row['parent_number'],
                      period_bucket=period_bucket(row['first_completion'], config['period_start'], config['period_end_exclusive']),
                      disposition=row['disposition'], exclusion_reasons_json=canonical(row['exclusion_reasons']), detail_json=canonical(row))
        shape_id = ensure_row(connection, 'subwave_shape_items', dict(aggregation_run_id=aggregation_id, segment_id=row['segment_id']), fields, writing)
        for key in row['related_keys']:
            key_id = store.key_ids[key]
            ensure_row(connection, 'subwave_shape_members', dict(shape_item_id=shape_id, key_id=key_id),
                       dict(tracking_run_id=run_id, is_source=int(key in row['source_keys']), is_related=1,
                            interpretation_candidate_id=geometry_ids[(geometry,key_id)],
                            first_completion_id=first_ids.get(key_id)), writing)
            members += 1
    for row in result['records']:
        key_id = store.key_ids[row['key']]
        ensure_row(connection, 'subwave_tracking_items', dict(aggregation_run_id=aggregation_id, key_id=key_id),
                   dict(tracking_run_id=run_id, first_completion_id=first_ids.get(key_id),
                        last_candidate_id=store.previous_ids[row['key']], disposition=row['disposition'],
                        exclusion_reasons_json=canonical(row['exclusion_reasons']), revisions=row['revisions'],
                        reopenings=row['reopenings'], reappearances=row['reappearances'], detail_json=canonical(row)), writing)
    for table, expected in (('subwave_shape_items',len(result['shape_records'])),('subwave_tracking_items',len(result['records']))):
        actual = connection.execute(f'SELECT count(*) FROM {table} WHERE aggregation_run_id=?', (aggregation_id,)).fetchone()[0]
        require(actual == expected, f'unexpected rows in {table}')
    actual = connection.execute('SELECT count(*) FROM subwave_shape_members m JOIN subwave_shape_items s ON s.id=m.shape_item_id WHERE s.aggregation_run_id=?', (aggregation_id,)).fetchone()[0]
    require(actual == members, 'unexpected rows in subwave_shape_members')


def prepare(connection, tracking_run_id, start, end, database, source_database):
    """Reconstruct stored tracking first; optionally prove equality to original source replay."""
    run, source, metadata, tracker, store = rebuild_tracking(connection, tracking_run_id)
    if source_database is not None:
        verified = verify_tracking(database, tracking_run_id, source_database)
        require(verified['status'] == verified['calculated_status'] == 'READY', 'source replay is not READY')
        require(canonical(tracker.result()) == canonical(verified['tracking_result']), 'DB tracking differs from source replay')
    config, fields = parameters(run, source, metadata, tracker, start, end)
    # Change only the selection period after complete tracking. Interpretation
    # history and the first completion remain frozen at the same cutoff.
    tracker.start, tracker.end = config['period_start'], config['period_end_exclusive']
    result = tracker.result()
    summary = build_summary(result, config)
    return run, source, config, fields, result, summary, store


def aggregate(database, tracking_run_id, source_database, start=None, end=None):
    """Publish run, all decision rows and summary in one transaction; reuse only exact matches."""
    require_separate_paths(source_database, database)
    connection = connect_database(database)
    try:
        connection.execute('BEGIN IMMEDIATE')
        run, source, config, fields, result, summary, store = prepare(connection, tracking_run_id, start, end, database, source_database)
        identity = dict(tracking_run_id=tracking_run_id, aggregator_hash=aggregator_hash(),
                        parameters_hash=digest(canonical(config).encode('utf-8')))
        existing = connection.execute('SELECT * FROM subwave_aggregation_runs WHERE tracking_run_id=? AND aggregator_hash=? AND parameters_hash=?', tuple(identity.values())).fetchone()
        reused = existing is not None
        if reused:
            require(existing['status'] == 'READY', 'existing aggregation is not READY; refusing overwrite')
            aggregation_id = ensure_row(connection, 'subwave_aggregation_runs', identity,
                                        dict(fields, status='READY', summary_json=canonical(summary), error_detail=None), False)
        else:
            aggregation_id = ensure_row(connection, 'subwave_aggregation_runs', identity,
                                        dict(fields, status='BUILDING', summary_json=None, error_detail=None), True)
        store_items(connection, aggregation_id, tracking_run_id, result, config, store, not reused)
        if reused:
            connection.rollback()
        else:
            connection.execute("UPDATE subwave_aggregation_runs SET status='READY',summary_json=? WHERE id=?", (canonical(summary), aggregation_id))
            connection.commit()
        return dict(status='READY', aggregation_run_id=aggregation_id, tracking_run_id=tracking_run_id,
                    source_id=source['id'], data_quality=source['data_quality'], reused=reused,
                    verification_scope='SOURCE_REPLAY', parameters=config, summary=summary, tracking_result=result)
    except BaseException:
        connection.rollback()
        raise
    finally:
        connection.close()


def verify_aggregation(database, aggregation_id, source_database=None):
    """Verify read-only; internal consistency is not a claim of original-point verification."""
    if source_database is not None:
        require_separate_paths(source_database, database)
    connection = connect_database(database, readonly=True)
    try:
        saved = connection.execute('SELECT * FROM subwave_aggregation_runs WHERE id=?', (aggregation_id,)).fetchone()
        require(saved is not None and saved['status'] == 'READY', 'READY aggregation required')
        require(saved['aggregator_hash'] == aggregator_hash(), 'aggregation implementation differs')
        run, source, config, fields, result, summary, store = prepare(connection, saved['tracking_run_id'], saved['period_start'], saved['period_end_exclusive'], database, source_database)
        identity = dict(tracking_run_id=run['id'], aggregator_hash=aggregator_hash(), parameters_hash=digest(canonical(config).encode('utf-8')))
        actual_id = ensure_row(connection, 'subwave_aggregation_runs', identity,
                               dict(fields, status='READY', summary_json=canonical(summary), error_detail=None), False)
        require(actual_id == aggregation_id, 'aggregation parameters/identity differs')
        store_items(connection, aggregation_id, run['id'], result, config, store, False)
        return dict(status='READY', verification_status='OK', verification_scope='SOURCE_REPLAY' if source_database is not None else 'INTERNAL',
                    aggregation_run_id=aggregation_id, tracking_run_id=run['id'], source_id=source['id'], data_quality=source['data_quality'],
                    parameters=config, summary=summary, tracking_result=result)
    finally:
        connection.close()


def main():
    """Aggregate a complete run or verify saved decisions; exports never overwrite files."""
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    writer = commands.add_parser('aggregate')
    writer.add_argument('--tracking-run-id', type=int, required=True)
    writer.add_argument('--source', type=Path, required=True)
    writer.add_argument('--start', type=parse_time)
    writer.add_argument('--end', type=parse_time)
    reader = commands.add_parser('verify')
    reader.add_argument('--aggregation-id', type=int, required=True)
    reader.add_argument('--source', type=Path)
    for command in (writer, reader):
        command.add_argument('--database', type=Path, required=True)
        command.add_argument('--result-json', type=Path)
    args = parser.parse_args()
    try:
        if args.result_json is not None:
            require(not args.result_json.exists(), 'result JSON must be a new file')
        if args.command == 'aggregate':
            result = aggregate(args.database, args.tracking_run_id, args.source, args.start, args.end)
        else:
            result = verify_aggregation(args.database, args.aggregation_id, args.source)
        if args.result_json is not None:
            with args.result_json.open('x', encoding='utf-8') as stream:
                stream.write(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
        report = {key: value for key,value in result.items() if key not in ('summary','tracking_result','parameters')}
        report.update(shape_count=result['summary']['shape_summary']['overall']['count'],
                      tracking_count=result['summary']['tracking_summary']['overall']['count'],
                      carryover_count=len(result['summary']['carryover_shapes']))
        print(json.dumps(report, ensure_ascii=False, indent=2))
    except (ValueError, OSError, sqlite3.Error, KeyError, TypeError) as error:
        parser.exit(1, json.dumps(dict(status='FAILED', error=str(error)), ensure_ascii=False) + '\n')


if __name__ == '__main__':
    main()
