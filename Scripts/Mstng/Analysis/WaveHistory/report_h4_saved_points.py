"""Summarize a verified H4 study by endpoint year without resetting its tracking.

Annual distributions use the full-study decisions and classification cutoff.
They are retrospective samples, not statistics available at each year end.
Shape samples retain the existing V3 policy; gap-exposed shapes are counted
separately and must not be mistaken for continuous-transition samples.
"""
import argparse
from collections import Counter
import gzip
import hashlib
import json
from pathlib import Path

from aggregate_elliot_wave_history import statistics, server_time
from study_elliot_subwaves import intersects
from study_h4_from_saved_points import file_hash
from import_elliot_wave_history import canonical
from verify_elliot_asof_probe import require


def distribution(records):
    return statistics([float(row['first_completion']['values']['pips']) for row in records])


def overlap_geometry(saved):
    """Compare extracted geometry and closure, excluding database IDs and row offsets."""
    def strip_rows(value):
        if isinstance(value, dict):
            return {key:strip_rows(item) for key,item in value.items() if key != 'row'}
        if isinstance(value, list):
            return [strip_rows(item) for item in value]
        return value
    return dict(h4_current_bar=saved['h4_current_bar'], derived_legs=saved['derived_legs'],
                subwave_candidates=strip_rows(saved['subwave_candidates']),
                parent_candidates={key:[group['candidate'] for group in value['groups']]
                                   for key,value in saved['resolutions'].items()})


def verify_overlap(directory, reference):
    """Check all reference observation geometries; tracking decisions may legitimately differ."""
    def signature(saved):
        return hashlib.sha256(canonical(overlap_geometry(saved)).encode('utf-8')).hexdigest()
    prior = json.loads((reference/'verification.json').read_text(encoding='utf-8'))
    require(prior['status'] == 'OK' and file_hash(reference/'observations.jsonl.gz')
            == prior['output_hashes']['observations.jsonl.gz'], 'reference evidence hash mismatch')
    with gzip.open(reference/'observations.jsonl.gz', 'rt', encoding='utf-8') as stream:
        expected = {row['anchor_time']:signature(row) for row in map(json.loads, stream) if row.get('status') != 'GAP'}
    matched, differences = set(), []
    with gzip.open(directory/'observations.jsonl.gz', 'rt', encoding='utf-8') as stream:
        for row in map(json.loads, stream):
            anchor = row['anchor_time']
            if anchor not in expected:
                continue
            matched.add(anchor)
            if row.get('status') == 'GAP' or signature(row) != expected[anchor]:
                differences.append(anchor)
    output = dict(status='MATCH' if len(matched)==len(expected) and not differences else 'DIFFERENCE',
                  reference=str(reference), expected=len(expected), compared=len(matched),
                  difference_anchors=differences, missing_anchors=sorted(set(expected)-matched),
                  note='Compares per-observation geometry/closure, not history-dependent adoption decisions.')
    (directory/'overlap-verification.json').write_text(json.dumps(output, indent=2), encoding='utf-8')
    print(json.dumps(output))
    return output


def annual(records, labels, label_field, start, end):
    """Keep every adopted interval once, assigning it by its endpoint's server year."""
    years = range(int(server_time(start)[:4]), int(server_time(end - 1)[:4]) + 1)
    output = {}
    for year in years:
        selected = [row for row in records if int(server_time(row['first_completion']['values']['end_time'])[:4]) == year]
        output[str(year)] = {label: distribution([row for row in selected
                            if str(row[label_field] if label_field in row else row['first_completion']['values'][label_field]) == label])
                            for label in labels}
    require(sum(item['count'] for group in output.values() for item in group.values()) == len(records), 'annual count mismatch')
    return output


def report(directory):
    verification = json.loads((directory/'verification.json').read_text(encoding='utf-8'))
    require(verification['status'] == 'OK' and verification['source_database_unchanged'], 'unverified study')
    require(file_hash(directory/'result.json') == verification['output_hashes']['result.json'], 'study hash mismatch')
    result = json.loads((directory/'result.json').read_text(encoding='utf-8'))
    parents = [row for row in result['parents']['records'] if row['disposition'] == 'ADOPTED']
    shapes = [row for row in result['subwaves']['shape_records'] if row['disposition'] == 'ADOPTED']
    strict = [row for row in result['subwaves']['records'] if row['disposition'] == 'ADOPTED']
    gaps = result['subwaves']['gaps']
    exposed = [row for row in shapes if any(intersects(gap, row['first_completion']['values']['start_time'],
               row['first_completion']['anchor_time']) for gap in gaps)]
    wave5 = [row for row in result['parents']['records'] if ':5:' in row['key']]
    output = dict(status='OK', source_result_sha256=verification['output_hashes']['result.json'],
        annual_basis='ENDPOINT_SERVER_YEAR_WITH_FULL_PERIOD_DECISIONS',
        period_start=result['period_start'], period_end_exclusive=result['period_end_exclusive'],
        parents=annual(parents, ('1','3','5'), 'elliot_index', result['period_start'], result['period_end_exclusive']),
        subwave_shapes=annual(shapes, ('i','iii','v','CHANGED'), 'label', result['period_start'], result['period_end_exclusive']),
        subwave_tracking=annual(strict, ('i','iii','v'), 'label', result['period_start'], result['period_end_exclusive']),
        shape_gap_exposed_count=len(exposed), shape_gap_exposed_ids=[row['segment_id'] for row in exposed],
        parent5=dict(identities=len(wave5), adopted=sum(row['disposition']=='ADOPTED' for row in wave5),
                     exclusion_counts=dict(Counter(reason for row in wave5 for reason in row['exclusion_reasons']))),
        parent_completion_year_differs=sum(server_time(row['first_completion']['values']['end_time'])[:4]
            != server_time(row['first_completion']['observed_at'])[:4] for row in parents),
        shape_completion_year_differs=sum(server_time(row['first_completion']['values']['end_time'])[:4]
            != server_time(row['first_completion']['anchor_time'])[:4] for row in shapes),
        implementation_sha256=file_hash(Path(__file__)))
    (directory/'annual-summary.json').write_text(json.dumps(output, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(output, ensure_ascii=False, indent=2))
    return output


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--reference', type=Path)
    args = parser.parse_args()
    report(args.directory)
    if args.reference:
        verify_overlap(args.directory, args.reference)
