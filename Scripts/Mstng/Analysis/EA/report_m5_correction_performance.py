"""Read M5 correction timing and storage without changing collection databases.

Reports one Run, with percentiles from a bounded latest-record sample. Physical
file sizes include WAL/SHM and are not an allocation estimate for that Run.
"""
import argparse
from collections import defaultdict
from datetime import datetime, timezone
import json
from pathlib import Path
import sqlite3
import time


def timing(values):
    values = sorted(value for value in values if value is not None and value >= 0)
    if not values:
        return dict(count=0, mean_ms=None, p50_ms=None, p90_ms=None, max_ms=None)

    def percentile(fraction):
        position = (len(values) - 1) * fraction
        lower = int(position)
        upper = min(lower + 1, len(values) - 1)
        return values[lower] + (values[upper] - values[lower]) * (position - lower)

    return dict(count=len(values), mean_ms=sum(values) / len(values),
                p50_ms=percentile(.5), p90_ms=percentile(.9), max_ms=values[-1])


def summarize(rows):
    return dict(records=len(rows), linked=sum(row['correction_id'] is not None for row in rows),
                analysis=timing(row['analysis_ms'] for row in rows),
                correction=timing(row['correction_ms'] for row in rows))


def storage(path):
    sizes = {}
    for label, suffix in (('database', ''), ('wal', '-wal'), ('shm', '-shm')):
        try:
            sizes[label] = Path(str(path) + suffix).stat().st_size
        except FileNotFoundError:
            sizes[label] = 0
    return dict(**sizes, total=sum(sizes.values()))


def compare(previous, current):
    if (previous.get('format_version') != 1 or previous.get('status') != 'OK'
            or current['status'] != 'OK' or previous.get('database') != current['database']
            or not current.get('file_identity') or previous.get('file_identity') != current['file_identity']):
        return dict(available=False, reason='同じ既存DBの正常な前回結果が必要です。')
    if current['database_records'] < previous['database_records']:
        return dict(available=False, reason='件数が減少しているため、収集増分として比較しません。')

    result = dict(available=True, previous_captured_at=previous['captured_at'],
                  database_records=current['database_records'] - previous['database_records'],
                  storage_bytes={key: current['storage'][key] - previous['storage'][key]
                                 for key in ('database', 'wal', 'shm', 'total')})
    if current.get('run') and previous.get('run') and current['run']['run_uid'] == previous['run']['run_uid']:
        result['run_records'] = current['run_records'] - previous['run_records']
    return result


def report(database, run_id=None, mode=None, limit=10000, previous=None):
    if not 1 <= limit <= 100000:
        raise ValueError('limit must be between 1 and 100000')
    path = Path(database).resolve()
    result = dict(format_version=1, captured_at=datetime.now(timezone.utc).isoformat(),
                  database=str(path), status='MISSING', sample_limit=limit)
    if not path.is_file():
        result['message'] = 'DBが存在しません。未収集と0件を区別し、負荷・容量増分は未計測とします。'
        return result

    stat = path.stat()
    result['file_identity'] = [stat.st_dev, stat.st_ino]
    result['storage'] = storage(path)
    connection = None
    try:
        connection = sqlite3.connect(path.as_uri() + '?mode=ro', uri=True, timeout=2)
        connection.row_factory = sqlite3.Row
        connection.execute('PRAGMA query_only=ON')
        deadline = time.monotonic() + 15
        connection.set_progress_handler(lambda: int(time.monotonic() > deadline), 10000)
        connection.execute('BEGIN')
        result['database_records'] = connection.execute('SELECT COUNT(*) FROM elliot_correction_observations').fetchone()[0]
        query = """SELECT id,run_uid,schema_version,source_mode,started_at,status
                   FROM elliot_correction_runs WHERE ((schema_version=1 AND source_mode='TESTER')
                   OR (schema_version=2 AND source_mode IN ('LIVE','TESTER')))"""
        parameters = []
        if run_id is not None:
            query += ' AND id=?'
            parameters.append(run_id)
        if mode is not None:
            query += ' AND source_mode=?'
            parameters.append(mode)
        run = connection.execute(query + ' ORDER BY id DESC LIMIT 1', parameters).fetchone()
        result['run'] = dict(run) if run else None
        if run:
            result['run_records'] = connection.execute('SELECT COUNT(*) FROM elliot_correction_observations WHERE run_id=?', (run['id'],)).fetchone()[0]
            has_links = connection.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='elliot_correction_observation_links'").fetchone()
            fields = 'l.correction_id,l.analysis_ms,l.correction_ms' if has_links else 'NULL AS correction_id,NULL AS analysis_ms,NULL AS correction_ms'
            join = ' LEFT JOIN elliot_correction_observation_links l ON l.correction_id=o.id' if has_links else ''
            rows = [dict(row) for row in connection.execute(
                'SELECT o.id,o.symbol_name,o.bar_time,o.state,' + fields
                + ' FROM elliot_correction_observations o' + join
                + ' WHERE o.run_id=? ORDER BY o.id DESC LIMIT ?', (run['id'], limit))]
            result['sample'] = dict(selection='latest_record_id', count=len(rows),
                                    first_bar=min((row['bar_time'] for row in rows), default=None),
                                    last_bar=max((row['bar_time'] for row in rows), default=None),
                                    summary=summarize(rows))
            for key, field in (('by_symbol', 'symbol_name'), ('by_state', 'state')):
                groups = defaultdict(list)
                for row in rows:
                    groups[row[field]].append(row)
                result['sample'][key] = {name: summarize(group) for name, group in sorted(groups.items())}
        result['status'] = 'OK'
    except sqlite3.Error as error:
        result['status'] = 'ERROR'
        result['message'] = str(error)
    finally:
        if connection is not None:
            connection.close()
    result['storage_after_read'] = storage(path)
    result['storage_changed_during_read'] = result['storage_after_read'] != result['storage']
    if previous is not None:
        result['delta'] = compare(previous, result)
    return result


def markdown(result):
    lines = ['# M5補正の処理時間・容量', '', f"取得時刻（UTC）: {result['captured_at']}",
             f"DB: `{result['database']}`", f"状態: {result['status']}", '']
    if result['status'] != 'OK':
        return '\n'.join(lines + [result['message'], ''])
    lines += ['容量はDB全体です。処理時間・状態内訳は選択Runの直近記録が対象です。', '',
              '| ファイル | MiB |', '|---|---:|']
    for key, label in (('database', '本体'), ('wal', 'WAL'), ('shm', 'SHM'), ('total', '合計')):
        lines.append(f"| {label} | {result['storage'][key] / 1048576:.3f} |")
    lines += ['', f"DB全体の記録件数: {result['database_records']:,}"]
    delta = result.get('delta')
    if delta and delta['available']:
        lines += [f"前回からの記録増加: {delta['database_records']:+,}件",
                  f"前回からの本体＋WAL＋SHM増減: {delta['storage_bytes']['total'] / 1048576:+.3f} MiB"]
    else:
        lines += ['容量増分: 未計測（比較可能な前回結果なし）']
    if result['storage_changed_during_read']:
        lines += ['読込中にファイル容量が変化しました。容量と件数は同時点の厳密な対応ではありません。']
    if result['run'] is None:
        return '\n'.join(lines + ['', '対象Runなし。指定Run・モード・スキーマ版を確認してください。', ''])
    run = result['run']
    sample = result['sample']
    lines += ['', f"Run: {run['id']} / {run['run_uid']} / {run['source_mode']}",
              f"Run記録件数: {result['run_records']:,}。集計対象: 直近 {sample['count']:,}件（上限 {result['sample_limit']:,}件）。",
              'P50・P90は線形補間。NULL・負値は未計測として除外し、有効な0msは含めます。', '']
    def cell(value):
        return '—' if value is None else f'{value:.1f}'
    for title, groups in (('全体', {'全体': sample['summary']}), ('通貨別', sample['by_symbol']), ('補正状態別', sample['by_state'])):
        lines += [f'## {title}', '', '| 対象 | 記録 | 通常計測数 | 通常平均ms | 補正計測数 | 補正平均ms | 補正P50ms | 補正P90ms | 補正最大ms |', '|---|---:|---:|---:|---:|---:|---:|---:|---:|']
        for name, group in groups.items():
            analysis, correction = group['analysis'], group['correction']
            lines.append(f"| {name.replace('|', '/')} | {group['records']} | {analysis['count']} | {cell(analysis['mean_ms'])} | {correction['count']} | {cell(correction['mean_ms'])} | {cell(correction['p50_ms'])} | {cell(correction['p90_ms'])} | {cell(correction['max_ms'])} |")
        lines.append('')
    lines += ['保存所要時間・待ち件数はDBには揃わないため、`M5 correction saved`の`saveMs`と`M5_CORRECTION_QUEUE`を併用してください。',
              '補正時間には対象判定・必要な再分析・パネル固定を含みます。通常分析時間との合計は28通貨の巡回時間ではありません。',
              '容量増減にはcheckpointや再利用領域の影響があります。稼働中ファイルの測定であり、1件単価や将来容量の保証には使いません。', '']
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('database', type=Path)
    parser.add_argument('--run-id', type=int)
    parser.add_argument('--mode', choices=['LIVE', 'TESTER'])
    parser.add_argument('--limit', type=int, default=10000)
    parser.add_argument('--previous', type=Path, help='previous JSON report for the same database')
    parser.add_argument('--output-base', type=Path, help='write <base>.json and <base>.md')
    args = parser.parse_args()
    previous = json.loads(args.previous.read_text(encoding='utf-8')) if args.previous else None
    destinations = []
    if args.output_base:
        destinations = [Path(str(args.output_base) + suffix).resolve() for suffix in ('.json', '.md')]
        protected = {Path(str(args.database.resolve()) + suffix) for suffix in ('', '-wal', '-shm', '-journal')}
        if args.previous:
            protected.add(args.previous.resolve())
        if any(path in protected or path.exists() for path in destinations):
            parser.error('output must be new files, separate from the database and previous report')
    result = report(args.database, args.run_id, args.mode, args.limit, previous)
    text = markdown(result)
    if destinations:
        destinations[0].parent.mkdir(parents=True, exist_ok=True)
        destinations[0].write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        destinations[1].write_text(text, encoding='utf-8')
    print(text)
    return 0 if result['status'] == 'OK' else 1


if __name__ == '__main__':
    raise SystemExit(main())
