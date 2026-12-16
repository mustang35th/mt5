"""Publish comparable H4 widths from explicit saved 64-month aggregation IDs.

Read-only DB access; validate Run/period/filter bindings and recompute statistics
from adopted price evidence. Preserve exact decimals in JSON and round only the
Markdown display. Parent, shape and continuous subwave samples remain separate.
"""
import argparse
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
import hashlib
import json
from pathlib import Path

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from aggregate_elliot_frame_wave_history import POLICY, STAT_FIELDS, stored_statistics
from elliot_frame_wave_database import connect_database, digest
from persist_elliot_frame_wave_history import statistic_groups
from report_elliot_28pair_pips import SYMBOLS, START, END
from verify_elliot_asof_probe import require

SECTIONS = (
    ('PARENT_CONTINUOUS', '親波・連続完了', (('1','第1波'),('3','第3波'),('5','第5波'))),
    ('SUBWAVE_SHAPE', '副次波・形状', (('i','i'),('iii','iii'),('v','v'),('CHANGED','ラベル変更'))),
    ('SUBWAVE_CONTINUOUS', '副次波・連続完了', (('i','i'),('iii','iii'),('v','v'))),
)


def load_pair(root, symbol, gap_filter):
    folder = root/'output'/'elliot-frame-wave-history'/symbol
    database = folder/'elliot-frame-wave-history.sqlite'
    report_path = folder/f'aggregation-64months-{gap_filter}.json'
    report_bytes = report_path.read_bytes()
    report = json.loads(report_bytes)
    require(report['status']=='OK' and report['symbol']==symbol and report['gap_filter']==gap_filter
            and report['period_start']==START and report['period_end_exclusive']==END
            and report['verification_level']=='INTERNAL' and report['tracking_verification_level']=='SOURCE_REPLAY',
            'unexpected saved aggregate report: '+symbol)
    expected_types = {section[0] for section in SECTIONS}
    require(len(report['aggregations'])==3 and {row['sample_type'] for row in report['aggregations']}==expected_types,
            'missing or duplicate sample types: '+symbol)
    before = database.stat()
    connection = connect_database(database, readonly=True)
    output, references = [], []
    try:
        run = connection.execute('SELECT * FROM frame_tracking_runs WHERE id=?',(report['run_id'],)).fetchone()
        require(run is not None and run['status']=='READY' and run['verification_level']=='SOURCE_REPLAY'
                and run['analysis_timeframe']==16388, 'unverified H4 Run: '+symbol)
        source = connection.execute('SELECT * FROM frame_sources WHERE id=?',(run['source_id'],)).fetchone()
        verification = json.loads(run['verification_json'])
        require(source['symbol']==symbol and source['registration_status']=='READY' and source['observation_timeframe']==16385
                and run['last_committed_sequence_no']==source['expected_observations']
                and verification['status']=='OK' and verification['readback']['status']=='MATCH', 'incomplete source: '+symbol)
        for entry in report['aggregations']:
            aggregate = connection.execute('SELECT * FROM frame_aggregation_runs WHERE id=?',(entry['aggregation_id'],)).fetchone()
            require(aggregate is not None and aggregate['run_id']==run['id'] and aggregate['status']=='READY'
                    and aggregate['sample_type']==entry['sample_type'] and aggregate['period_start']==START
                    and aggregate['period_end_exclusive']==END, 'aggregation binding differs: '+symbol)
            parameters = json.loads(aggregate['parameters_json'])
            require(digest(parameters)==aggregate['parameters_hash']==entry['parameters_hash']
                    and parameters['aggregation_policy']==POLICY and parameters['gap_filter']==gap_filter
                    and parameters['period_start']==START and parameters['period_end_exclusive']==END
                    and parameters['sample_type']==aggregate['sample_type']
                    and parameters['tracking_run_hash']==run['run_hash']
                    and parameters['source_binding_hash']==source['source_binding_hash'], 'aggregation settings differ: '+symbol)
            items = connection.execute('SELECT disposition,detail_json FROM frame_aggregation_items '
                                       'WHERE aggregation_run_id=? ORDER BY ordinal',(aggregate['id'],)).fetchall()
            details = [json.loads(row['detail_json']) for row in items]
            require(all(row['disposition']==detail['disposition'] for row,detail in zip(items,details)), 'adoption columns differ')
            stats = stored_statistics(connection, aggregate['id'])
            recalculated = [dict(group=group,**values) for group,values in statistic_groups(details,aggregate['sample_type'])]
            require(stats==recalculated==json.loads(aggregate['summary_json'])==entry['statistics'],
                    'stored statistics differ from price evidence: '+symbol)
            labels = next(section[2] for section in SECTIONS if section[0]==aggregate['sample_type'])
            total = next(row['sample_count'] for row in stats if row['group']==dict(kind='overall'))
            selected = []
            for label,_ in labels:
                matching = [row for row in stats if row['group']==dict(kind='label',label=label)]
                require(len(matching)==1, 'label missing or duplicate')
                values = {field:matching[0][field] for field in STAT_FIELDS}
                require(values['sample_count']>0 or all(values[field] is None for field in STAT_FIELDS if field!='sample_count'),
                        'empty sample must have NULL statistics')
                selected.append(dict(symbol=symbol,sample_type=aggregate['sample_type'],label=label,**values))
            require(sum(row['sample_count'] for row in selected)==total==entry['adopted'], 'label totals differ')
            output.extend(selected)
            references.append(dict(sample_type=aggregate['sample_type'],aggregation_id=aggregate['id'],
                parameters_hash=aggregate['parameters_hash'],parameters=parameters,statistics_hash=digest(stats),adopted=total))
        provenance = dict(symbol=symbol,database=str(database),run_id=run['id'],run_hash=run['run_hash'],
            source_binding_hash=source['source_binding_hash'],data_quality=run['data_quality'],
            observations=source['expected_observations'],report=str(report_path),
            report_sha256=hashlib.sha256(report_bytes).hexdigest(),aggregations=references)
    finally:
        connection.close()
    after = database.stat()
    require((before.st_size,before.st_mtime_ns)==(after.st_size,after.st_mtime_ns), 'source file changed: '+symbol)
    provenance['file_size_and_mtime_unchanged'] = True
    return output,provenance


def display(value):
    return '—' if value is None else format(Decimal(value).quantize(Decimal('.1'),rounding=ROUND_HALF_UP),'.1f')


def markdown(report):
    lines = ['# H4値幅一覧：全28通貨ペア・共通64か月','',
        '対象：2021-06-01 00:00以上〜2026-10-01 00:00未満（MT5サーバー時刻）。H4分析／H1観測。', '',
        f'集計条件：`gap_filter={report["gap_filter"]}`。', '',
        '- 単位は通貨ペア固有の通常pips。JPY換算ではない。表示のみ小数第1位へ四捨五入。',
        '- 中央値（P50）・P75・P90は、件数−1を使った線形補間。0件は「—」とし、値幅0と区別する。',
        '- NONEでも元の採用ルールによる欠測除外は維持する。EXCLUDEはさらに欠測影響のある標本を除外する。',
        '- 親波・副次波の形状・副次波の連続完了は別の標本であり、相互に合算しない。',
        '- 副次波のラベル変更はi・iii・vへ振り分けず、独立した表に残す。副次波は親番号を合算した表示。',
        '- 上昇・下降を合わせた集計。終点と初回完了確認時刻の両方を共通期間で絞り、分類時点は元の最終時点を維持する。',
        '- 少数標本も件数とともにそのまま表示する。閾値としての採用はまだ行っていない。','',
        '## 採用件数の一覧','',
        '| 通貨ペア | 親波・連続完了 | 副次波・形状 | 副次波・連続完了 |',
        '|---|---:|---:|---:|']
    for symbol in SYMBOLS:
        counts = [sum(row['sample_count'] for row in report['rows'] if row['symbol']==symbol and row['sample_type']==kind)
                  for kind,_,_ in SECTIONS]
        lines.append('| '+symbol+' | '+' | '.join(map(str,counts))+' |')
    for kind,title,labels in SECTIONS:
        lines.extend(['',f'## {title}'])
        for label,name in labels:
            lines.extend(['',f'### {name}','',
                '| 通貨ペア | 件数 | 中央値（P50） | 平均 | P75 | P90 |',
                '|---|---:|---:|---:|---:|---:|'])
            for symbol in SYMBOLS:
                row = next(row for row in report['rows'] if row['symbol']==symbol and row['sample_type']==kind and row['label']==label)
                lines.append(f'| {symbol} | {row["sample_count"]} | '+' | '.join(display(row[field]) for field in ('median','mean','p75','p90'))+' |')
    lines.extend(['','## 参照・検証','',
        '- 各ペアの`aggregation-64months-'+report['gap_filter']+'.json`に記録されたRun・集計IDを明示的に選択した。最新IDの推測選択や全集計の合算はしない。',
        '- 全28 DBを読み取り専用で開き、READY／SOURCE_REPLAY、時間足・期間・欠測条件・設定ハッシュを照合した。',
        '- 保存した採用明細の始終点価格から統計を再計算し、DB統計・DB内summary・実行レポートが一致した。各波番号の件数合計も全体件数と一致した。',
        '- DBファイルのサイズ・更新時刻は前後で一致。今回の一覧作成では全DBのSHA-256や全観測の元価格再分析は行っていない。',
        '- JSONには丸め前の値と参照元・Run・集計ID・設定・統計ハッシュを保存する。', '',
        '[一覧生成スクリプト](../../../Scripts/Mstng/Analysis/Reports/report_h4_28pair_pips.py) ／ '
        '[正式登録の検証記録](H4WaveHistoryStorage25Pairs20261211.md)', '',
        '```powershell',
        'python -X utf8 -B Scripts/Mstng/Analysis/Reports/report_h4_28pair_pips.py --gap-filter '+report['gap_filter']+' `',
        '  --report output/h4-28pair-pips-64months-recheck/result.json `',
        '  --document Docs/Analysis/H4/H4WavePips28PairsRecheck.md',
        '```','', '再実行には未使用の出力先を指定する。',''])
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path('.'))
    parser.add_argument('--gap-filter',choices=('NONE','EXCLUDE'),default='NONE')
    parser.add_argument('--report',type=Path,required=True)
    parser.add_argument('--document',type=Path,required=True)
    args = parser.parse_args()
    require(not args.report.exists() and not args.document.exists() and args.report.resolve()!=args.document.resolve(),
            'choose distinct new output paths')
    report = dict(status='OK',period_start=START,period_end_exclusive=END,gap_filter=args.gap_filter,
                  timeframe='H4',observation_timeframe='H1',unit='NATIVE_PIPS',rows=[],sources=[])
    for symbol in SYMBOLS:
        rows,source = load_pair(args.root.resolve(),symbol,args.gap_filter)
        report['rows'].extend(rows)
        report['sources'].append(source)
        print(f'{symbol}: verified {len(rows)} label rows',flush=True)
    require(len(report['rows'])==280, 'expected 28 pairs x 10 labels')
    document = markdown(report)
    report.update(created_utc=datetime.now(timezone.utc).isoformat(),document_sha256=hashlib.sha256(document.encode('utf-8')).hexdigest(),
                  implementation_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
    args.report.parent.mkdir(parents=True,exist_ok=True)
    args.document.parent.mkdir(parents=True,exist_ok=True)
    with args.report.open('x',encoding='utf-8',newline='\n') as stream:
        stream.write(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    with args.document.open('x',encoding='utf-8',newline='\n') as stream:
        stream.write(document)
    print(json.dumps(dict(status='OK',pairs=28,rows=280,report=str(args.report),document=str(args.document))))


if __name__=='__main__':
    main()
