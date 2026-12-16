"""Extract H1 internal i/iii/v from verified saved observations for a pilot study.

Read-only input; no parent history, production rule or schema is changed. Parent
1/3/5 are in scope. Other parent labels are counted separately. A closed real
opposite successor is observed completion, not a repaint-free guarantee. First
seen completions enter V2/V3 historical shapes, never continuous-transition adoptions.
"""

import argparse
from collections import Counter, defaultdict
from decimal import Decimal
import hashlib
import json
from pathlib import Path

from aggregate_elliot_wave_history import server_time, statistics
from import_elliot_wave_history import canonical, connect_database, read_observations, verify_collection
from track_elliot_wave_history import real_closed
from verify_elliot_asof_probe import require, truth


POLICY_V1 = 'H1_INTERNAL_SUBWAVE_PILOT_V1'
POLICY_V2 = 'H1_INTERNAL_SUBWAVE_PILOT_V2'
POLICY = 'H1_INTERNAL_SUBWAVE_PILOT_V3'
POLICIES = (POLICY_V1, POLICY_V2, POLICY)
LABELS = ('i', 'ii', 'iii', 'iv', 'v')
LONG_LABELS = LABELS + ('vi', 'vii', 'viii', 'ix')
TARGETS = ('i', 'iii', 'v')


def opposite_successor(end, following, anchor):
    """Require an observed closed real point after the endpoint, in reverse direction."""
    if not real_closed(following, anchor) or int(following['time']) <= int(end['time']):
        return False
    delta = Decimal(following['price']) - Decimal(end['price'])
    return truth(following['is_peak']) != truth(end['is_peak']) and (
        delta < 0 if truth(end['is_peak']) else delta > 0)


def point_ref(point, row_number):
    """Retain the original zero-based payload row and point values for audit."""
    return dict(row=row_number, **point)


def other_wave_evidence(groups, wave_index, end, anchor):
    """Audit exact boundary matches; reject multiple interpretations rather than choosing one."""
    matches = []
    for other_index, other in groups.items():
        if other_index == wave_index or not other:
            continue
        origin, origin_row = other[0]
        if (origin['point_index'] != '0' or origin['elliot_index'] != '0'
                or origin['time'] != end['time'] or Decimal(origin['price']) != Decimal(end['price'])
                or origin['is_peak'] != end['is_peak'] or origin['is_uptrend'] == end['is_uptrend']):
            continue
        following = other[1][0] if len(other) > 1 else None
        reason = 'VALID'
        if not real_closed(origin, anchor):
            reason = 'INVALID_ORIGIN'
        elif following is None:
            reason = 'NO_FIRST_LEG'
        elif (following['point_index'] != '1' or following['elliot_index'] != '1'
              or following['is_uptrend'] != origin['is_uptrend']
              or following['is_motive'] != origin['is_motive']):
            reason = 'INVALID_FIRST_LEG'
        elif (not opposite_successor(end, following, anchor)
              or int(origin['bar_index']) <= int(following['bar_index'])):
            reason = 'INVALID_REVERSAL'
        matches.append(dict(origin=point_ref(origin, origin_row),
                            following=point_ref(following, other[1][1]) if following is not None else None,
                            reason=reason))
    return matches


def sequence_status(sequence, points, leg, policy):
    """Validate literal labels and long-span structure without requiring later points to be real."""
    lengths = (3, 5, 7, 9) if policy == POLICY else (3, 5)
    labels = LONG_LABELS if policy == POLICY else LABELS
    if len(sequence) not in lengths or sequence != list(labels[:len(sequence)]):
        return 'INVALID_LABEL_SEQUENCE'
    if policy != POLICY or len(sequence) <= 5:
        return 'OBSERVED'
    begin, finish = int(leg['start_point_index']), int(leg['end_point_index'])
    span = points[begin:finish + 1]
    if (len(span) != len(sequence) + 1 or int(leg['constituent_points']) != len(sequence)
            or span[0][0]['time'] != leg['start_time']):
        return 'INVALID_PARENT_CONTEXT'
    for offset, (point, _) in enumerate(span):
        if (point['frame'] != '16385' or point['wave_index'] != leg['wave_index']
                or int(point['point_index']) != begin + offset
                or point['is_uptrend'] != leg['is_uptrend'] or not truth(point['is_motive'])
                or (offset > 0 and point['elliot_index'] != leg['elliot_index'])):
            return 'INVALID_PARENT_CONTEXT'
    for (previous, _), (following, _) in zip(span, span[1:]):
        if (int(previous['time']) >= int(following['time'])
                or int(previous['bar_index']) <= int(following['bar_index'])
                or previous['is_peak'] == following['is_peak']):
            return 'INVALID_POINT_ORDER'
    return 'OBSERVED'


def extract(tables, anchor, policy=POLICY):
    """Build internal legs from parent span references; never use absolute point pips as parent pips."""
    require(policy in POLICIES, 'unsupported pilot policy')
    labels = LONG_LABELS if policy == POLICY else LABELS
    groups = defaultdict(list)
    ignored = Counter()
    for row_number, point in enumerate(tables['points']):
        if point['frame'] != '16385':
            continue
        groups[point['wave_index']].append((point, row_number))
        if point['sub_label'] in TARGETS and (not truth(point['is_motive']) or point['elliot_index'] not in ('1', '3', '5')):
            ignored[f"parent={point['elliot_index']};motive={point['is_motive']};sub={point['sub_label']}"] += 1
    for points in groups.values():
        points.sort(key=lambda item: int(item[0]['point_index']))
    candidates = []
    for leg in tables['legs']:
        # Verified source legs contain H1 only; the leg schema has no frame column.
        if leg['elliot_index'] not in ('1', '3', '5'):
            continue
        points = groups[leg['wave_index']]
        begin, finish = int(leg['start_point_index']), int(leg['end_point_index'])
        parent_start = points[begin][0]
        sequence = [point['sub_label'] for point, _ in points[begin + 1:finish + 1]]
        if not any(sequence):
            continue
        sequence_result = sequence_status(sequence, points, leg, policy)
        parent_number = int(leg['elliot_index'])
        up = truth(leg['is_uptrend'])
        direction = 'UP' if up else 'DOWN'
        parent_key = f"H1:{direction}:{parent_number}:{leg['start_time']}"
        for index in range(begin + 1, finish + 1):
            end, end_row = points[index]
            label = end['sub_label']
            if label not in TARGETS:
                continue
            start, start_row = points[index - 1]
            pip_size = Decimal(leg['pip_size'])
            require(pip_size.is_finite() and pip_size > 0, 'invalid native pip size')
            pips = abs(Decimal(end['price']) - Decimal(start['price'])) / pip_size
            status = 'OBSERVED'
            if sequence_result != 'OBSERVED':
                status = sequence_result
            elif int(end['time']) <= int(start['time']) or int(start['bar_index']) <= int(end['bar_index']):
                status = 'INVALID_SEGMENT'
            elif truth(end['is_peak']) != up or truth(start['is_peak']) == up or (
                    (Decimal(end['price']) <= Decimal(start['price'])) if up else
                    (Decimal(end['price']) >= Decimal(start['price']))):
                status = 'DIRECTION_MISMATCH'
            elif truth(parent_start['is_added']) or truth(parent_start['is_correct']):
                status = 'UNSTABLE_PARENT_ORIGIN'
            elif any(truth(point['is_added']) or truth(point['is_correct']) for point in (start, end)):
                status = 'VIRTUAL_OR_CORRECTED_ENDPOINT'
            elif abs(pips - Decimal(end['pips'])) > Decimal('0.000001'):
                status = 'POINT_PIPS_MISMATCH'
            successor = None
            successor_kind = None
            successor_origin = None
            alternatives = []
            completion_reason = status if status != 'OBSERVED' else 'ENDPOINT_NOT_CLOSED'
            if status == 'OBSERVED' and real_closed(start, anchor) and real_closed(end, anchor):
                completion_reason = 'NO_SAME_WAVE_SUCCESSOR'
                if index + 1 < len(points):
                    completion_reason = 'INVALID_SAME_WAVE_SUCCESSOR'
                    following, following_row = points[index + 1]
                    label_index = labels.index(label)
                    internal = (index < finish and label_index + 1 < len(labels)
                                and following['sub_label'] == labels[label_index + 1])
                    boundary = index == finish and int(following['elliot_index']) == parent_number + 1
                    if (internal or boundary) and opposite_successor(end, following, anchor):
                        successor = point_ref(following, following_row)
                        successor_kind = 'INTERNAL' if internal else 'NEXT_PARENT_LEG'
                elif policy != POLICY_V1 and index == finish:
                    alternatives = other_wave_evidence(groups, leg['wave_index'], end, anchor)
                    if len(alternatives) > 1:
                        completion_reason = 'AMBIGUOUS_OTHER_WAVE'
                    elif alternatives:
                        evidence = alternatives[0]
                        completion_reason = 'OTHER_WAVE_' + evidence['reason']
                        if evidence['reason'] == 'VALID':
                            successor = evidence['following']
                            successor_origin = evidence['origin']
                            successor_kind = 'OTHER_WAVE'
                elif policy == POLICY_V1 and parent_number == 5 and index == finish:
                    for other in groups.values():
                        if len(other) < 2 or truth(other[0][0]['is_motive']):
                            continue
                        origin, following = other[0][0], other[1][0]
                        if (origin['time'] == end['time'] and origin['price'] == end['price']
                                and real_closed(origin, anchor) and truth(origin['is_uptrend']) != up
                                and following['elliot_index'] == '1' and opposite_successor(end, following, anchor)):
                            successor = point_ref(following, other[1][1])
                            successor_kind = 'CORRECTIVE_WAVE'
                            break
            candidates.append(dict(key=f"{parent_key}:sub:{label}:{start['time']}", parent_key=parent_key,
                parent_number=parent_number, direction=direction, label=label, parent_sequence=sequence,
                start_time=int(start['time']), end_time=int(end['time']), start_price=start['price'], end_price=end['price'],
                pip_size=leg['pip_size'], pips=str(pips), elapsed_hours=(int(end['time']) - int(start['time'])) / 3600,
                status=status, complete=successor is not None, successor_kind=successor_kind,
                start=point_ref(start, start_row), end=point_ref(end, end_row), successor=successor,
                parent_wave_index=leg['wave_index']))
            if policy != POLICY_V1:
                candidates[-1].update(successor_origin=successor_origin, alternative_evidence=alternatives,
                                      completion_reason=successor_kind if successor is not None else completion_reason)
    return candidates, dict(ignored)


def signature(item):
    """Exclude shifting array indexes from revision identity."""
    return tuple(item[field] for field in ('start_time', 'end_time', 'start_price', 'end_price', 'pips', 'status', 'complete'))


class PilotTracker:
    """Keep immutable first-completion values and conservative gap/identity exclusions."""

    def __init__(self, start, end, policy=POLICY, scope=None):
        require(policy in POLICIES, 'unsupported pilot policy')
        self.policy = policy
        self.scope = scope or {}
        self.start = start
        self.end = end
        self.states = {}
        self.events = []
        self.gaps = []
        self.last_gap_sequence = 0
        self.geometry_keys = defaultdict(dict)
        self.ambiguous_keys = set()
        self.last_observation = None

    def gap(self, sequence, lower, upper, reason, lower_inclusive=True, upper_inclusive=True):
        """Keep actual saved-bar boundaries; do not manufacture weekend observations."""
        self.gaps.append(dict(lower=lower, upper=upper, lower_inclusive=lower_inclusive,
                             upper_inclusive=upper_inclusive, reason=reason))
        self.last_gap_sequence = sequence

    def observe(self, sequence, anchor, observation_id, payload_hash, candidates):
        """Count one identity once; log disappearance/reappearance without automatic merging."""
        self.last_observation = dict(sequence_no=sequence, anchor_time=anchor, observation_id=observation_id)
        grouped = defaultdict(list)
        for candidate in candidates:
            grouped[candidate['key']].append(candidate)
        present = set(grouped)
        for key, items in grouped.items():
            if len(items) != 1:
                self.ambiguous_keys.add(key)
                self.events.append(dict(event='AMBIGUOUS', key=key, anchor=anchor, observation_id=observation_id))
                continue
            item = items[0]
            source = dict(observation_id=observation_id, sequence_no=sequence, anchor_time=anchor, payload_hash=payload_hash)
            old = self.states.get(key)
            if old is None:
                state = dict(key=key, parent_key=item['parent_key'], parent_number=item['parent_number'],
                    direction=item['direction'], label=item['label'], first_seen=anchor, first_completion=None,
                    observations=0, revisions=0, reopenings=0, reappearances=0)
                self.states[key] = state
            else:
                state = old
                if state['last_sequence'] != sequence - 1:
                    state['reappearances'] += 1
                    self.events.append(dict(event='REAPPEARED', key=key, **source))
                if signature(state['last']) != signature(item):
                    state['revisions'] += 1
                    self.events.append(dict(event='UPDATED', key=key, before=signature(state['last']), after=signature(item), **source))
                if self.policy != POLICY_V1 and (state['last'].get('completion_reason') != item.get('completion_reason')
                                              or state['last'].get('successor_kind') != item.get('successor_kind')):
                    self.events.append(dict(event='COMPLETION_EVIDENCE_CHANGED', key=key,
                                            before=state['last'].get('completion_reason'),
                                            after=item.get('completion_reason'), **source))
                if state['last']['complete'] and not item['complete']:
                    state['reopenings'] += 1
                    self.events.append(dict(event='REOPENED', key=key, **source))
            if item['complete'] and state['first_completion'] is None:
                kind = 'FIRST_SEEN_COMPLETE'
                if old is not None:
                    if self.last_gap_sequence > state['last_sequence']:
                        kind = 'AFTER_GAP'
                    elif state['last_sequence'] != sequence - 1:
                        kind = 'AFTER_DISAPPEARANCE'
                    elif state['last']['status'] != 'OBSERVED':
                        kind = 'AFTER_INVALID_ENDPOINT'
                    elif self.policy != POLICY_V1 and state['last'].get('completion_reason') == 'AMBIGUOUS_OTHER_WAVE':
                        kind = 'AFTER_AMBIGUOUS_EVIDENCE'
                    else:
                        kind = 'OBSERVED_TRANSITION'
                state['first_completion'] = dict(kind=kind, values=dict(item), **source)
                self.events.append(dict(event=kind, key=key, **source))
            state.update(last=dict(item), last_source=source, last_sequence=sequence, active=True,
                         observations=state['observations'] + 1)
            if item['status'] == 'OBSERVED':
                geometry = geometry_key(item)
                self.geometry_keys[geometry].setdefault(key, source)
        for key, state in self.states.items():
            if state['active'] and key not in present:
                state['active'] = False
                self.events.append(dict(event='LOST', key=key, anchor_time=anchor, observation_id=observation_id))

    def result(self):
        """Publish strict transition adoptions plus separately labelled completion references."""
        links = [dict(geometry=list(geometry), sources=sources) for geometry, sources in self.geometry_keys.items() if len(sources) > 1]
        linked = {key for link in links for key in link['sources']}
        records = []
        for key, state in sorted(self.states.items()):
            first = state['first_completion']
            reasons = []
            if key in self.ambiguous_keys:
                reasons.append('AMBIGUOUS_IDENTITY')
            if key in linked:
                reasons.append('IDENTITY_CHANGE_CANDIDATE')
            if first is None:
                reasons.append('NEVER_COMPLETE')
            else:
                if first['kind'] != 'OBSERVED_TRANSITION':
                    reasons.append(first['kind'])
                values = first['values']
                if not self.start <= values['end_time'] < self.end:
                    reasons.append('END_OUTSIDE_PERIOD')
                if not self.start <= first['anchor_time'] < self.end:
                    reasons.append('COMPLETION_OUTSIDE_PERIOD')
                evidence = [gap for gap in self.gaps if intersects(gap, values['start_time'], first['anchor_time'])]
                if evidence:
                    reasons.append('GAP_BEFORE_COMPLETION')
                first['gap_evidence'] = evidence
            records.append(dict(state, disposition='EXCLUDED' if reasons else 'ADOPTED', exclusion_reasons=reasons))
        adopted = [record for record in records if record['disposition'] == 'ADOPTED']
        reference = [record for record in records if record['first_completion'] is not None
                     and self.start <= record['first_completion']['values']['end_time'] < self.end
                     and self.start <= record['first_completion']['anchor_time'] < self.end]
        unambiguous = [record for record in reference if record['key'] not in linked | self.ambiguous_keys]
        result = dict(policy=self.policy, records=records, adopted_summary=summarize(adopted),
                    observed_completion_reference_summary=summarize(reference),
                    identity_filtered_reference_summary=summarize(unambiguous),
                    reference_note='Raw reference includes adoptions and excluded cases. Identity-filtered reference excludes all ambiguous/linked keys, but still includes first-seen/gap cases. Neither is a confirmed-wave sample.',
                    reason_counts=dict(Counter(reason for row in records for reason in row['exclusion_reasons'])),
                    event_counts=dict(Counter(row['event'] for row in self.events)), events=self.events, gaps=self.gaps,
                    identity_change_candidates=links)
        if self.policy != POLICY_V1:
            shapes = shape_records(records, self.geometry_keys, self.ambiguous_keys, self.scope)
            accepted = [row for row in shapes if row['disposition'] == 'ADOPTED']
            result.update(shape_records=shapes, shape_summary=summarize(accepted, TARGETS + ('CHANGED',)),
                          tracking_summary=result['adopted_summary'], classification_cutoff=self.last_observation,
                          shape_reason_counts=dict(Counter(reason for row in shapes for reason in row['exclusion_reasons'])),
                          aggregation_note='Shape is the primary historical sample. Tracking is a conservative subset, not additive. CHANGED uses interpretations observed through classification_cutoff; first-completion values remain frozen.')
        return result


def geometry_key(item):
    """Identify one exact price interval inside the result's collection/cohort scope."""
    return (item['direction'], item['start_time'], item['end_time'],
            str(Decimal(item['start_price']).normalize()), str(Decimal(item['end_price']).normalize()))


def shape_records(records, geometry_keys, ambiguous_keys, scope):
    """Deduplicate first completions by exact geometry without joining evolving endpoints."""
    by_key = {row['key']: row for row in records}
    grouped = defaultdict(list)
    first_geometries = {}
    for row in records:
        if row['first_completion'] is not None:
            geometry = geometry_key(row['first_completion']['values'])
            first_geometries[row['key']] = geometry
            grouped[geometry].append(row)
    result = []
    for geometry, members in sorted(grouped.items()):
        members.sort(key=lambda row: (row['first_completion']['sequence_no'], row['key']))
        first = members[0]['first_completion']
        related_keys = sorted(set(geometry_keys.get(geometry, {})) | {row['key'] for row in members})
        related = [by_key[key] for key in related_keys]
        labels = sorted({row['label'] for row in related})
        parents = sorted({row['parent_key'] for row in related})
        parent_numbers = {row['parent_number'] for row in related}
        changed = len(labels) > 1 or len(parents) > 1
        reasons = []
        if any(key in ambiguous_keys for key in related_keys):
            reasons.append('AMBIGUOUS_IDENTITY')
        if any(key in first_geometries and first_geometries[key] != geometry for key in related_keys):
            reasons.append('CROSS_GEOMETRY_IDENTITY')
        if len({Decimal(row['first_completion']['values']['pip_size']) for row in members}) != 1:
            reasons.append('PIP_SIZE_CONFLICT')
        reasons.extend(reason for reason in members[0]['exclusion_reasons']
                       if reason in ('END_OUTSIDE_PERIOD', 'COMPLETION_OUTSIDE_PERIOD'))
        result.append(dict(segment_id=hashlib.sha256(canonical(dict(scope=scope, geometry=geometry)).encode('utf-8')).hexdigest(),
                           geometry=list(geometry), source_keys=[row['key'] for row in members], related_keys=related_keys,
                           interpretation_sources=geometry_keys.get(geometry, {}), labels=labels, parent_keys=parents,
                           label='CHANGED' if changed else labels[0], direction=geometry[0],
                           parent_number=next(iter(parent_numbers)) if len(parent_numbers) == 1 else 0,
                           first_completion=first, first_completion_key=members[0]['key'],
                           simultaneous_first_keys=[row['key'] for row in members
                                                    if row['first_completion']['sequence_no'] == first['sequence_no']],
                           disposition='EXCLUDED' if reasons else 'ADOPTED', exclusion_reasons=reasons))
    return result


def intersects(gap, start, end):
    """Intersect a closed wave interval with an explicitly bounded gap."""
    return not (end < gap['lower'] or start > gap['upper']
                or (end == gap['lower'] and not gap['lower_inclusive'])
                or (start == gap['upper'] and not gap['upper_inclusive']))


def summarize(records, labels=TARGETS):
    """Use first completion only, and keep label/parent/direction groups separate."""
    def group(items):
        return dict(count=len(items), pips=statistics([float(row['first_completion']['values']['pips']) for row in items]),
                    elapsed_hours=statistics([row['first_completion']['values']['elapsed_hours'] for row in items]))
    parents = (1, 3, 5, 0) if 'CHANGED' in labels else (1, 3, 5)
    return dict(overall=group(records), by_label={label: group([row for row in records if row['label'] == label]) for label in labels},
                by_parent_label={f'{parent}:{label}': group([row for row in records if row['parent_number'] == parent and row['label'] == label]) for parent in parents for label in labels},
                by_direction={direction: group([row for row in records if row['direction'] == direction]) for direction in ('UP', 'DOWN')})


def study(database, collection_id, output, policy=POLICY):
    """Verify the source, export every extraction with provenance, and save pilot decisions."""
    output = Path(output)
    require(not output.exists() or not any(output.iterdir()), 'output must be new or empty')
    verification = verify_collection(database, collection_id)
    require(verification['status'] == 'OK', 'source verification failed')
    with connect_database(database, readonly=True) as connection:
        collection = connection.execute('SELECT * FROM wave_collections WHERE id=?', (collection_id,)).fetchone()
        completion = json.loads(collection['source_collection_json'])
        require(completion[0]['status'] == 'FINISHED', 'unfinished source')
        cohort = json.loads(collection['cohort_json'])
        require(cohort['tester_period'] == '16385', 'H1 observations required')
        tracker = PilotTracker(collection['period_start'], collection['period_end_exclusive'], policy,
                               dict(cohort=cohort, source_hash=collection['source_hash'], collection_id=collection_id))
        output.mkdir(parents=True, exist_ok=True)
        ignored, statuses = Counter(), Counter()
        previous = None
        extracted_count = 0
        with (output / 'observations.jsonl').open('w', encoding='utf-8') as stream:
            for row, payload in read_observations(connection, collection_id):
                anchor, sequence = row['anchor_time'], row['sequence_no']
                if previous is None and anchor != tracker.start:
                    tracker.gap(sequence, tracker.start, anchor, 'START_NOT_OBSERVED', upper_inclusive=False)
                if (previous is not None and row['closed_bar_time'] is not None
                        and row['closed_bar_time'] > 0 and row['closed_bar_time'] != previous):
                    require(previous < row['closed_bar_time'] < anchor, 'invalid missing-bar gap')
                    tracker.gap(sequence, previous, row['closed_bar_time'], 'MISSING_H1_OBSERVATION', lower_inclusive=False)
                previous = anchor
                if row['validation_status'] != 'OK':
                    tracker.gap(sequence, anchor, anchor, row['error_detail'])
                    stream.write(canonical(dict(observation_id=row['id'], anchor_time=anchor, error=row['error_detail'])) + '\n')
                    continue
                candidates, outside = extract(payload['tables'], anchor, policy)
                ignored.update(outside)
                statuses.update(item['status'] for item in candidates)
                extracted_count += len(candidates)
                tracker.observe(sequence, anchor, row['id'], row['payload_hash'], candidates)
                stream.write(canonical(dict(observation_id=row['id'], sequence_no=sequence, anchor_time=anchor,
                    payload_hash=row['payload_hash'], candidates=candidates, ignored_parent_labels=outside)) + '\n')
        result = tracker.result()
        result.update(source_database=str(Path(database).resolve()), collection_id=collection_id,
            source_hash=collection['source_hash'], cohort=cohort, source_verification=verification,
            period_start=tracker.start, period_end_exclusive=tracker.end,
            period_display=[server_time(tracker.start), server_time(tracker.end)],
            candidate_observations=extracted_count, candidate_status_counts=dict(statuses),
            ignored_point_occurrences=dict(ignored),
            implementation_hash=hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
            dependency_hashes={name: hashlib.sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                               for name in ('aggregate_elliot_wave_history.py', 'import_elliot_wave_history.py',
                                            'track_elliot_wave_history.py', 'verify_elliot_asof_probe.py')})
        (output / 'result.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    return result


def main():
    """Run a read-only pilot against a completed saved collection."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--database', type=Path, required=True)
    parser.add_argument('--collection-id', type=int, default=1)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--policy', choices=POLICIES, default=POLICY)
    args = parser.parse_args()
    result = study(args.database, args.collection_id, args.output, args.policy)
    fields = ('policy', 'source_verification', 'candidate_observations', 'candidate_status_counts',
              'shape_summary', 'tracking_summary', 'adopted_summary', 'reason_counts', 'event_counts')
    print(json.dumps({key: result[key] for key in fields if key in result}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
