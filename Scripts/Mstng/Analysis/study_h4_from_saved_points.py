"""Pilot H4 widths from immutable H1-observed frame points, without MT5 reanalysis.

The legacy pure extraction engines have a fixed H1 frame slot. A private copied
view supplies only H4 points to that slot; all published keys/evidence are mapped
back to H4 and original payload row numbers. Source/tester metadata is never
changed. Completion uses the saved H4 current-bar boundary, not the H1 clock.
This is a separate research result, not a migration of H1 tracking/aggregations.
"""
import argparse
from collections import Counter, defaultdict
from decimal import Decimal
import gzip
import hashlib
import json
from pathlib import Path

from aggregate_elliot_wave_history import COMPLETIONS, statistics, server_time
from elliot_wave_identity_database import connect_database, verify_collection
from import_elliot_wave_history import canonical, read_observations
from resolve_elliot_wave_candidates import resolve_candidates
from study_elliot_subwaves import PilotTracker, extract, POLICY, TARGETS, summarize, intersects
from track_elliot_wave_history import Tracker
from verify_elliot_asof_probe import HEADERS, require, truth

H1, H4 = '16385', '16388'
POLICY_NAME = 'H4_FROM_H1_OBSERVED_POINTS_PILOT_V1'
TOLERANCE = Decimal('0.000001')


def file_hash(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def derive_legs(points, frame, pip_size):
    """Reproduce MQL writeLegs using stored points, native pip size and flags."""
    pip = Decimal(pip_size)
    require(pip.is_finite() and pip > 0, 'invalid stored native pip size')
    groups = defaultdict(list)
    for point in points:
        if point['frame'] == frame and truth(point['is_motive']):
            groups[int(point['wave_index'])].append(point)
    legs = []
    for wave_index, group in sorted(groups.items()):
        group.sort(key=lambda point: int(point['point_index']))
        require([int(p['point_index']) for p in group] == list(range(len(group))), 'missing frame point')
        position = 1
        while position < len(group):
            start_index = position - 1
            start, end = group[start_index], group[position]
            if end['elliot_index'] not in ('1', '3', '5'):
                position += 1
                continue
            while position + 1 < len(group) and group[position + 1]['elliot_index'] == end['elliot_index']:
                position += 1
                end = group[position]
            start_price, end_price = Decimal(start['price']), Decimal(end['price'])
            elapsed = int(end['time']) - int(start['time'])
            bars = int(start['bar_index']) - int(end['bar_index'])
            status, pips = 'OBSERVED', Decimal(0)
            up = truth(end['is_uptrend'])
            if start_price <= 0 or end_price <= 0 or elapsed <= 0 or bars <= 0 or int(start['elliot_index']) != int(end['elliot_index']) - 1:
                status = 'INVALID_SEGMENT'
            else:
                pips = abs(end_price - start_price) / pip
                if truth(end['is_peak']) != up or start['is_peak'] == end['is_peak'] or (end_price <= start_price if up else end_price >= start_price):
                    status = 'INCOMPLETE_ENDPOINT'
                elif truth(start['is_added']) or truth(end['is_added']):
                    status = 'VIRTUAL_ENDPOINT'
                elif truth(start['is_correct']) or truth(end['is_correct']):
                    status = 'CORRECTED_ENDPOINT'
            successor = position + 1 < len(group) and not truth(group[position + 1]['is_added']) and int(group[position + 1]['time']) > int(end['time'])
            leg = dict(wave_index=str(wave_index), elliot_index=end['elliot_index'], status=status,
                       is_uptrend=end['is_uptrend'], start_time=start['time'], end_time=end['time'],
                       start_price=start['price'], end_price=end['price'], pip_size=pip_size, pips=format(pips, '.12f'),
                       endpoint_segment_pips=end['pips'], bars=str(bars), elapsed_seconds=str(elapsed),
                       start_added=start['is_added'], end_added=end['is_added'], start_correct=start['is_correct'],
                       end_correct=end['is_correct'], real_successor_in_wave=str(successor).lower(),
                       wave_confirmed=end['wave_confirmed'], start_point_index=str(start_index),
                       end_point_index=str(position), constituent_points=str(position - start_index))
            require(set(leg) == set(HEADERS['legs']), 'derived leg schema mismatch')
            legs.append(leg)
            position += 1
    return legs


def compare_h1(derived, saved):
    """Validate every field against MQL output; decimal widths allow float-print error."""
    require(len(derived) == len(saved), 'H1 reference leg count differs')
    for actual, expected in zip(derived, saved):
        for field in HEADERS['legs']:
            if field == 'pips':
                require(abs(Decimal(actual[field]) - Decimal(expected[field])) <= TOLERANCE, 'H1 pips differ')
            else:
                require(actual[field] == expected[field], f'H1 reference mismatch: {field}')


def frame_view(tables, frame, legs):
    """Build an isolated algorithm view and preserve original source row references."""
    rows = [i for i, point in enumerate(tables['points']) if point['frame'] == frame]
    return dict(points=[dict(tables['points'][i], frame=H1) for i in rows], legs=legs), rows


def publish_evidence(value, row_map):
    """Restore H4 identity and original payload row coordinates recursively."""
    if isinstance(value, str):
        return 'H4:' + value[3:] if value.startswith('H1:') else value
    if isinstance(value, list):
        return [publish_evidence(item, row_map) for item in value]
    if isinstance(value, dict):
        output = {}
        for key, item in value.items():
            new_key = publish_evidence(key, row_map)
            if key in ('row', 'start_row', 'end_row', 'successor_row', 'corrective_origin_row') and item is not None:
                output[new_key] = row_map[item]
            elif key == 'point_rows':
                output[new_key] = [row_map[i] for i in item]
            elif key == 'frame' and str(item) == H1:
                output[new_key] = H4
            else:
                output[new_key] = publish_evidence(item, row_map)
        return output
    return value


def parent_result(tracker, start, end, gaps):
    """Freeze first completion, exclude baseline/gaps/renumber links, retain all decisions."""
    first = {}
    linked = {link[field] for link in tracker.wave_number_links for field in ('from_key', 'to_key')}
    ambiguous = {event['key'] for event in tracker.events if event['event'] == 'AMBIGUOUS'}
    for event in tracker.events:
        if event['event'] in COMPLETIONS:
            first.setdefault(event['key'], event)
    records = []
    for key, state in sorted(tracker.states.items()):
        completion = first.get(key)
        reasons = []
        if completion is None:
            reasons.append('NEVER_COMPLETE')
        else:
            if completion['event'] != 'COMPLETED':
                reasons.append(completion['event'])
            if not start <= int(completion['values']['end_time']) < end:
                reasons.append('END_OUTSIDE_PERIOD')
            if not start <= completion['observed_at'] < end:
                reasons.append('COMPLETION_OUTSIDE_PERIOD')
            if any(intersects(gap, int(completion['values']['start_time']), completion['observed_at']) for gap in gaps):
                reasons.append('GAP_BEFORE_COMPLETION')
        if key in linked:
            reasons.append('WAVE_NUMBER_LINK_CANDIDATE')
        if key in ambiguous:
            reasons.append('AMBIGUOUS_IDENTITY')
        records.append(dict(key=key, state=state, first_completion=completion,
                            disposition='EXCLUDED' if reasons else 'ADOPTED', exclusion_reasons=reasons))
    adopted = [row for row in records if row['disposition'] == 'ADOPTED']
    def stats(rows):
        return statistics([float(row['first_completion']['values']['pips']) for row in rows])
    return dict(records=records, summary=stats(adopted),
                by_wave={str(wave): stats([r for r in adopted if int(r['first_completion']['values']['elliot_index']) == wave]) for wave in (1, 3, 5)},
                event_counts=dict(Counter(e['event'] for e in tracker.events)),
                exclusion_counts=dict(Counter(reason for row in records for reason in row['exclusion_reasons'])),
                events=tracker.events, wave_number_links=tracker.wave_number_links, gaps=gaps)


def check_completed_prices(result):
    """Independently recalculate published first-completion widths with Decimal."""
    checked = 0
    for record in result:
        first = record.get('first_completion')
        if first is None:
            continue
        values = first['values']
        calculated = abs(Decimal(values['end_price']) - Decimal(values['start_price'])) / Decimal(values['pip_size'])
        require(abs(calculated - Decimal(values['pips'])) <= TOLERANCE, 'completed pips mismatch')
        checked += 1
    return checked


def failed_observation_gap(previous, start, anchor, reason):
    """Exclude the interval after the last saved observation, including the failure."""
    return dict(lower=start if previous is None else previous, upper=anchor,
                lower_inclusive=previous is None, upper_inclusive=True, reason=reason)


def verify_export(connection, path, expected_observations):
    """Read emitted evidence back and check original H4 rows/closed-bar witnesses."""
    checks = Counter()
    with gzip.open(path, 'rt', encoding='utf-8') as stream:
        for line in stream:
            saved = json.loads(line)
            source = connection.execute('SELECT payload_json,payload_hash,sequence_no,validation_status,error_detail FROM wave_observations WHERE id=?',
                                        (saved['observation_id'],)).fetchone()
            require(source is not None and source['payload_hash'] == saved['payload_hash']
                    and source['sequence_no'] == saved['sequence_no'], 'export source mismatch')
            checks['observations'] += 1
            if saved.get('status') == 'GAP':
                require(source['validation_status'] != 'OK' and source['error_detail'] == saved['error_detail'], 'unexplained exported gap')
                checks['failed_observations'] += 1
                continue
            require(source['validation_status'] == 'OK', 'failed source used for wave evidence')
            tables = json.loads(source['payload_json'])['tables']
            points = tables['points']
            cutoff = saved['h4_current_bar']
            require(saved['source_point_rows'] == [i for i,p in enumerate(points) if p['frame']==H4], 'export row map mismatch')
            for resolution in saved['resolutions'].values():
                for group in resolution['groups']:
                    for member in group['members']:
                        leg = saved['derived_legs'][member['source_leg_row_no']]
                        interval = [points[i] for i in member['point_rows']]
                        require(all(p['frame']==H4 and int(p['wave_index'])==member['source_wave_index'] for p in interval), 'wrong parent source frame/Wave')
                        for prefix, point in [('start',interval[0]), ('end',interval[-1])]:
                            require(leg[prefix+'_time']==point['time'] and leg[prefix+'_price']==point['price'], 'derived parent source mismatch')
                        evidence = member['completion_evidence']
                        require((evidence is not None)==group['candidate']['complete'], 'export completion mismatch')
                        if evidence is not None:
                            require(evidence['start_row']==member['point_rows'][0]
                                    and evidence['end_row']==member['point_rows'][-1], 'parent endpoint reference mismatch')
                            for field in ('start_row','end_row','successor_row','corrective_origin_row'):
                                if evidence[field] is None:
                                    continue
                                point = points[evidence[field]]
                                require(point['frame']==H4 and int(point['time'])<cutoff
                                        and not truth(point['is_added']) and not truth(point['is_correct']), 'unclosed parent witness')
                            checks['parent_completion_witnesses'] += 1
                        checks['parent_source_intervals'] += 1
            for candidate in saved['subwave_candidates']:
                for field in ('start','end','successor','successor_origin'):
                    ref = candidate.get(field)
                    if ref is None:
                        continue
                    require(ref['frame']==H4 and {k:v for k,v in ref.items() if k!='row'}==points[ref['row']], 'subwave original row mismatch')
                    if candidate['complete']:
                        require(int(ref['time'])<cutoff and not truth(ref['is_added']) and not truth(ref['is_correct']), 'unclosed subwave witness')
                checks['subwave_candidates'] += 1
            checks['valid_observations'] += 1
    require(checks['observations']==expected_observations, 'export observation count mismatch')
    return dict(checks)


def validate_source_collection(collection):
    """Accept completed H1 collections with consistent saved symbol metadata."""
    cohort = json.loads(collection['cohort_json'])
    require(bool(collection['symbol_name']) and cohort['symbol'] == collection['symbol_name'], 'source symbol mismatch')
    require(cohort['tester_period'] == H1, 'H1 observations required')
    completion = json.loads(collection['source_collection_json'])
    require(len(completion) == 1 and completion[0]['status'] == 'FINISHED', 'unfinished source collection')


def study(database, collection_id, destination):
    database = database.resolve()
    require(database.is_file(), 'source database missing')
    require(not destination.exists(), 'choose a new output directory')
    print('Hashing and validating source database', flush=True)
    before = file_hash(database)
    validation = verify_collection(database, collection_id)
    require(validation['collection_status'] in ('READY', 'PARTIAL'), 'source collection is not finished')
    print(f'Source validated: {validation}', flush=True)
    connection = connect_database(database, readonly=True)
    try:
        collection = dict(connection.execute('SELECT * FROM wave_collections WHERE id=?', (collection_id,)).fetchone())
        validate_source_collection(collection)
        start, end = collection['period_start'], collection['period_end_exclusive']
        scope = dict(source_hash=collection['source_hash'], timeframe=int(H4), observation_timeframe=int(H1),
                     policy=POLICY_NAME, completion_cutoff='SAVED_H4_CURRENT_BAR_OPEN')
        parents = Tracker()
        children = PilotTracker(start, end, POLICY, scope)
        quality, statuses, resolution_counts = Counter(), Counter(), Counter()
        observed_h4_bars = set()
        previous = None
        gaps, evidence_index = [], {}
        destination.mkdir(parents=True)
        with gzip.open(destination/'observations.jsonl.gz', 'wt', encoding='utf-8') as stream:
            for row, payload in read_observations(connection, collection_id):
                sequence, anchor = row['sequence_no'], row['anchor_time']
                evidence_index[str(anchor)] = dict(observation_id=row['id'], sequence_no=sequence, payload_hash=row['payload_hash'])
                if row['validation_status'] != 'OK':
                    gap = failed_observation_gap(previous, start, anchor, 'FAILED_SOURCE_OBSERVATION')
                    gaps.append(gap)
                    parents.gap(anchor, gap['reason'])
                    children.gap(sequence, **gap)
                    stream.write(canonical(dict(sequence_no=sequence, observation_id=row['id'], anchor_time=anchor,
                        payload_hash=row['payload_hash'], status='GAP', gap=gap,
                        source_status=row['source_status'], error_detail=row['error_detail'])) + '\n')
                    quality['failed_source_observations'] += 1
                    previous = anchor
                    continue
                require(row['validation_status'] == 'OK' and not payload['read_errors'], 'unexpected failed source')
                tables = payload['tables']
                require(all(tables['run'][0][field] == value for field, value in json.loads(collection['cohort_json']).items()),
                        'source cohort metadata mismatch')
                frames = [frame for frame in tables['frames'] if frame['frame'] == H4]
                require(len(frames) == 1 and frames[0]['status'] == 'OK' and frames[0]['ohlc_audit'] == 'MATCH', 'H4 unavailable')
                frame = frames[0]
                cutoff = int(frame['current_time'])
                require(0 < cutoff <= anchor < cutoff + 4 * 3600, 'invalid H4 current bar boundary')
                observed_h4_bars.add(cutoff)
                pips = {Decimal(leg['pip_size']) for leg in tables['legs']}
                require(len(pips) == 1, 'native pip size unavailable or inconsistent')
                pip_size = tables['legs'][0]['pip_size']
                reference = derive_legs(tables['points'], H1, pip_size)
                compare_h1(reference, tables['legs'])
                quality['h1_reference_legs_matched'] += len(reference)
                legs = derive_legs(tables['points'], H4, pip_size)
                view, row_map = frame_view(tables, H4, legs)
                quality['observations'] += 1
                quality['h4_point_rows'] += len(row_map)
                quality['h4_parent_candidate_rows'] += len(legs)
                quality['observations_without_h4_legs'] += not bool(legs)
                statuses.update(leg['status'] for leg in legs)
                # Recheck each incoming width independently of parent grouping.
                for points in group_points(view['points']).values():
                    for first, last in zip(points, points[1:]):
                        width = abs(Decimal(last['price']) - Decimal(first['price'])) / Decimal(pip_size)
                        require(abs(width - Decimal(last['pips'])) <= TOLERANCE, 'stored H4 point pips mismatch')
                        quality['h4_point_price_checks'] += 1
                if previous is not None and row['closed_bar_time'] != previous:
                    gap = dict(lower=previous, upper=anchor, lower_inclusive=False, upper_inclusive=False,
                               reason='MISSING_H1_OBSERVATION')
                    gaps.append(gap)
                    parents.gap(anchor, gap['reason'])
                    children.gap(sequence, previous, anchor, gap['reason'], False, False)
                items, resolutions = resolve_candidates(view, cutoff)
                unsafe, _ = resolve_candidates(view, anchor)
                quality['premature_parent_completions_prevented'] += sum(
                    int(candidate['complete'] and not items[key][i]['complete'])
                    for key, candidates in unsafe.items() for i, candidate in enumerate(candidates)
                    if key in items and len(candidates) == len(items[key]))
                resolution_counts.update(value['resolution_kind'] for value in resolutions.values())
                candidates, ignored = extract(view, cutoff)
                unsafe_sub, _ = extract(view, anchor)
                require(len(candidates) == len(unsafe_sub), 'subwave candidate order changed')
                quality['premature_subwave_completions_prevented'] += sum(a['complete'] and not b['complete'] for a, b in zip(unsafe_sub, candidates))
                published_items = publish_evidence(items, row_map)
                candidates = publish_evidence(candidates, row_map)
                parents.accept(anchor, published_items, view)
                children.observe(sequence, anchor, row['id'], row['payload_hash'], candidates)
                evidence_index[str(anchor)] = dict(observation_id=row['id'], sequence_no=sequence, payload_hash=row['payload_hash'], h4_current_bar=cutoff)
                stream.write(canonical(dict(sequence_no=sequence, observation_id=row['id'], anchor_time=anchor,
                    payload_hash=row['payload_hash'], h4_current_bar=cutoff, source_point_rows=row_map,
                    derived_legs=legs, resolutions=publish_evidence(resolutions, row_map),
                    subwave_candidates=candidates, ignored_subwave_labels=ignored)) + '\n')
                previous = anchor
                if sequence % 300 == 0:
                    print(f'Checked {sequence}/{collection["expected_observations"]}', flush=True)
        parent = parent_result(parents, start, end, gaps)
        sub = children.result()
        quality['unique_h4_current_bars'] = len(observed_h4_bars)
        quality['parent_completed_price_checks'] = check_completed_prices(parent['records'])
        quality['subwave_completed_price_checks'] = check_completed_prices(sub['records'])
        quality['subwave_shape_price_checks'] = check_completed_prices(sub['shape_records'])
        for event in parent['events']:
            event['source'] = evidence_index[str(event['observed_at'])]
        require(quality['observations'] == validation['successful']
                and quality['failed_source_observations'] == validation['failed'], 'source outcome count mismatch')
        print('Reading back exported source evidence', flush=True)
        exported = verify_export(connection, destination/'observations.jsonl.gz', validation['observations'])
        after = file_hash(database)
        require(before == after, 'source database changed during pilot')
        result = dict(status='OK', policy=POLICY_NAME, scope=scope, symbol=collection['symbol_name'],
            period_start=start, period_end_exclusive=end, source_database=str(database), collection_id=collection_id,
            source_cohort=json.loads(collection['cohort_json']), export_verification=exported,
            source_database_sha256=before, source_database_unchanged=True, validation=validation,
            quality=dict(quality), parent_candidate_statuses=dict(statuses), parent_resolutions=dict(resolution_counts),
            parents=parent, subwaves=sub, source_observations=evidence_index,
            implementation={name:file_hash(Path(__file__).with_name(name)) for name in (
                Path(__file__).name, 'resolve_elliot_wave_candidates.py', 'track_elliot_wave_history.py',
                'study_elliot_subwaves.py', 'verify_elliot_asof_probe.py', 'import_elliot_wave_history.py')})
        (destination/'result.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
        summary = {key:result[key] for key in ('status','scope','quality','parent_candidate_statuses','parent_resolutions','source_database_sha256','source_database_unchanged')}
        summary.update(period=[server_time(start),server_time(end)], parent_by_wave=parent['by_wave'],
                       parent_events=parent['event_counts'], parent_exclusions=parent['exclusion_counts'],
                       subwave_shapes=sub['shape_summary'], subwave_tracking=sub['tracking_summary'],
                       subwave_events=sub['event_counts'], subwave_exclusions=sub['reason_counts'])
        (destination/'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding='utf-8')
        verification = dict(status='OK', source_database_unchanged=True, source_database_sha256=before,
                            checks=exported, output_hashes={name:file_hash(destination/name) for name in ('result.json','summary.json','observations.jsonl.gz')})
        (destination/'verification.json').write_text(json.dumps(verification, ensure_ascii=False, indent=2), encoding='utf-8')
        print(json.dumps(dict(status='OK', quality=dict(quality), parent_by_wave=parent['by_wave'],
                             subwave_shape_count=sub['shape_summary']['overall']['count'],
                             subwave_tracking_count=sub['tracking_summary']['overall']['count'],
                             verification=exported, destination=str(destination)), ensure_ascii=False, indent=2))
        return result
    finally:
        connection.close()


def group_points(points):
    groups = defaultdict(list)
    for point in points:
        groups[point['wave_index']].append(point)
    for group in groups.values():
        group.sort(key=lambda point: int(point['point_index']))
    return groups


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--database', type=Path, default=Path('output/elliot-wave-history-study/elliot-wave-history.sqlite'))
    parser.add_argument('--collection-id', type=int, default=1)
    parser.add_argument('--destination', type=Path, required=True)
    args = parser.parse_args()
    study(args.database, args.collection_id, args.destination)


if __name__ == '__main__':
    main()
