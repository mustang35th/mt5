"""Inventory every saved observation in the remaining 25 H4 source databases.

Read-only structural preflight, not a replacement for price verification or wave
tracking. Verify stored payload hashes and manifest order, inspect H4 structure,
retain failed observations and monthly gaps, and never rewrite source databases.
"""
import argparse
from collections import Counter, defaultdict
from decimal import Decimal
import hashlib
import json
from pathlib import Path
import sqlite3

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from aggregate_elliot_wave_history import server_time, month_names
from import_elliot_wave_history import canonical, read_observations
from report_elliot_28pair_pips import SYMBOLS, sources
from study_h4_from_saved_points import H1, H4, file_hash, validate_source_collection
from verify_elliot_asof_probe import HEADERS, require


def inspect_h4(payload, anchor, cohort):
    """Require saved fields needed by the H4 extractor; do not infer missing data."""
    require(not payload['read_errors'], 'payload read errors')
    tables = payload['tables']
    require(len(tables['run']) == 1, 'run missing/duplicate')
    run = tables['run'][0]
    require(run['status'] == 'OK' and all(run[key] == value for key,value in cohort.items()), 'run/cohort mismatch')
    frames = [row for row in tables['frames'] if row['frame'] == H4]
    require(len(frames) == 1, 'H4 frame missing/duplicate')
    frame = frames[0]
    require(frame['status'] == 'OK' and frame['ohlc_audit'] == 'MATCH', 'H4 analysis/OHLC not OK')
    cutoff = int(frame['current_time'])
    require(0 < cutoff <= anchor < cutoff + 14400, 'invalid H4 boundary')
    points = [row for row in tables['points'] if row['frame'] == H4]
    require(bool(points), 'H4 points missing')
    required = set(HEADERS['points'])
    indexes = defaultdict(list)
    for point in points:
        require(required <= point.keys(), 'H4 point fields missing')
        indexes[int(point['wave_index'])].append(int(point['point_index']))
    require(all(sorted(items) == list(range(len(items))) for items in indexes.values()), 'H4 point sequence missing/duplicate')
    pips = {Decimal(row['pip_size']) for row in tables['legs']}
    require(len(pips) == 1, 'pip size missing/inconsistent')
    pip = next(iter(pips))
    require(pip.is_finite() and pip > 0, 'invalid pip size')
    return dict(point_count=len(points), wave_count=len(indexes), pip_size=str(pip.normalize()), current_bar=cutoff)


def audit(root, symbol, destination):
    path = sources(root, symbol)[2].resolve()
    require(path.is_file(), f'missing source: {path}')
    target = destination/f'{symbol}.json'
    require(not target.exists(), 'choose a new output directory')
    before = path.stat()
    connection = sqlite3.connect(path.as_uri()+'?mode=ro', uri=True)
    connection.row_factory = sqlite3.Row
    connection.execute('PRAGMA query_only=ON')
    connection.execute('BEGIN')
    try:
        collections = connection.execute('SELECT * FROM wave_collections').fetchall()
        require(len(collections) == 1, 'expected one source collection')
        collection = dict(collections[0])
        require(collection['symbol_name'] == symbol, 'source symbol mismatch')
        require(collection['import_status'] in ('READY','PARTIAL'), 'source not ready')
        validate_source_collection(collection)
        cohort = json.loads(collection['cohort_json'])
        completion = json.loads(collection['source_collection_json'])[0]
        require(int(completion['snapshots']) == collection['expected_observations'], 'completion count mismatch')
        months = {month:Counter() for month in month_names(collection['period_start'],collection['period_end_exclusive'])}
        statuses, pip_sizes, issues = Counter(), Counter(), Counter()
        failures, structure_failures, missing = [], [], []
        first_good = last_good = previous = None
        h4_bars = set()
        content = hashlib.sha256()
        total = usable = points = 0
        for row,payload in read_observations(connection,collection['id']):
            total += 1
            anchor, sequence = row['anchor_time'], row['sequence_no']
            content.update(canonical([sequence,anchor,row['payload_hash']]).encode('utf-8')+b'\n')
            month = server_time(anchor)[:7]
            require(month in months, 'observation outside collection period')
            months[month]['observations'] += 1
            statuses[f"{row['validation_status']}:{row['source_status']}"] += 1
            if previous is not None and row['closed_bar_time'] and row['closed_bar_time'] != previous:
                missing.append(dict(sequence_no=sequence, previous_anchor=previous,
                                    closed_bar_time=row['closed_bar_time'], anchor_time=anchor))
                months[month]['missing_bar_boundaries'] += 1
            previous = anchor
            if row['validation_status'] != 'OK':
                failures.append(dict(sequence_no=sequence, observation_id=row['id'], anchor_time=anchor,
                                     source_status=row['source_status'], error_detail=row['error_detail']))
                months[month]['failed'] += 1
                months[month][row['source_status']] += 1
            else:
                months[month]['source_valid'] += 1
                try:
                    info = inspect_h4(payload,anchor,cohort)
                except (ValueError,KeyError,TypeError) as error:
                    issues[str(error)] += 1
                    structure_failures.append(dict(sequence_no=sequence, observation_id=row['id'],
                                                   anchor_time=anchor, error=str(error)))
                    months[month]['h4_structure_failed'] += 1
                else:
                    usable += 1
                    months[month]['h4_usable'] += 1
                    points += info['point_count']
                    pip_sizes[info['pip_size']] += 1
                    h4_bars.add(info['current_bar'])
                    first_good = anchor if first_good is None else first_good
                    last_good = anchor
            if sequence % 6000 == 0:
                print(f'{symbol}: {sequence}/{collection["expected_observations"]}', flush=True)
        require(total == collection['expected_observations'], 'observation count mismatch')
        require(total == usable + len(failures) + len(structure_failures), 'outcome count mismatch')
        after = path.stat()
        require((before.st_size,before.st_mtime_ns) == (after.st_size,after.st_mtime_ns), 'source file changed')
        status = 'STRUCTURE_READY_WITH_GAPS' if failures or missing else 'STRUCTURE_READY'
        if structure_failures or not usable:
            status = 'REQUIRES_REVIEW'
        result = dict(status=status, symbol=symbol, source_database=str(path), source_bytes=before.st_size,
            source_file_stat_unchanged=True, source_collection_hash=collection['source_hash'],
            observed_payload_chain_sha256=content.hexdigest(), collection_id=collection['id'],
            import_status=collection['import_status'], cohort=cohort,
            period_start=collection['period_start'], period_end_exclusive=collection['period_end_exclusive'],
            observations=total, source_status_counts=dict(statuses), failed=len(failures), h4_usable=usable,
            h4_structure_failed=len(structure_failures), h4_point_rows=points, unique_h4_current_bars=len(h4_bars),
            first_usable_anchor=first_good,last_usable_anchor=last_good,pip_sizes=dict(pip_sizes),
            months={key:dict(value) for key,value in months.items()}, failures=failures,
            h4_structure_issues=dict(issues), h4_structure_failures=structure_failures, missing_bar_boundaries=missing,
            checks=['READ_ONLY_TRANSACTION','MANIFEST_AND_PAYLOAD_HASHES','SEQUENCE_AND_INDEX_METADATA',
                    'ALL_VALID_OBSERVATIONS_H4_STRUCTURE','SAVED_NATIVE_PIP_SIZE','FILE_SIZE_AND_MTIME_UNCHANGED'],
            not_performed=['FULL_SQLITE_INTEGRITY_CHECK','RECOMPUTED_PRICE_PIPS','H4_TRACKING_OR_AGGREGATION','MT5_RECOLLECTION'],
            implementation_sha256=file_hash(Path(__file__)))
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
        print(f'{symbol}: {status}, usable={usable}, failed={len(failures)}, H4 issues={len(structure_failures)}',flush=True)
        return result
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path('.'))
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--symbols', nargs='+', choices=SYMBOLS[3:], required=True)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    for symbol in args.symbols:
        audit(args.root,symbol,args.destination)


if __name__ == '__main__':
    main()
