"""Compare NONE/EXCLUDE H4 statistics and verify every adoption transition.

Read existing explicit aggregation IDs only. Keep exact decimal changes and
removed-sample evidence in JSON; report native pips without mixing currencies.
"""
import argparse
from copy import deepcopy
from datetime import datetime, timezone
from decimal import Decimal
import hashlib
import json
from pathlib import Path

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from aggregate_elliot_frame_wave_history import stored_statistics
from elliot_frame_wave_database import connect_database
from import_elliot_wave_history import canonical
from report_h4_28pair_pips import load_pair, display, SECTIONS
from report_elliot_28pair_pips import SYMBOLS, START, END
from study_elliot_subwaves import intersects
from verify_elliot_asof_probe import require


def change(before, after):
    if before is None or after is None:
        return dict(pips=None,percent=None)
    delta = Decimal(after)-Decimal(before)
    return dict(pips=str(delta),percent=None if Decimal(before)==0 else str(delta/Decimal(before)*100))


def comparison(symbol, kind, label, before, after):
    removed = before['sample_count']-after['sample_count']
    require(removed>=0, 'EXCLUDE added samples')
    return dict(symbol=symbol,sample_type=kind,label=label,before=before,after=after,removed=removed,
                removed_percent=None if before['sample_count']==0 else str(Decimal(removed)/before['sample_count']*100),
                median_change=change(before['median'],after['median']),p90_change=change(before['p90'],after['p90']))


def verify_pair(root, symbol):
    provenance = {}
    labels = {}
    for mode in ('NONE','EXCLUDE'):
        labels[mode],provenance[mode] = load_pair(root,symbol,mode)
    before_ref,after_ref = provenance['NONE'],provenance['EXCLUDE']
    require(before_ref['run_hash']==after_ref['run_hash'] and before_ref['source_binding_hash']==after_ref['source_binding_hash'],
            'filter comparison changed tracking Run')
    database = Path(before_ref['database'])
    before_stat = database.stat()
    connection = connect_database(database,readonly=True)
    overall,removed_samples = [],[]
    try:
        for kind,_,_ in SECTIONS:
            refs = [next(row for row in provenance[mode]['aggregations'] if row['sample_type']==kind) for mode in ('NONE','EXCLUDE')]
            settings = [{key:value for key,value in ref['parameters'].items() if key!='gap_filter'} for ref in refs]
            require(settings[0]==settings[1], 'filter comparison changed other settings')
            items = [[dict(row) for row in connection.execute('SELECT * FROM frame_aggregation_items WHERE aggregation_run_id=? ORDER BY ordinal',
                                                             (ref['aggregation_id'],))] for ref in refs]
            require(len(items[0])==len(items[1]), 'comparison item count differs')
            gaps = [json.loads(row[0]) for row in connection.execute('SELECT detail_json FROM frame_gaps WHERE run_id=? AND kind=? ORDER BY ordinal',
                (before_ref['run_id'],'PARENT' if kind=='PARENT_CONTINUOUS' else 'SUBWAVE'))]
            for before,after in zip(*items):
                first = json.loads(before['detail_json'])['first_completion']
                observed = None if first is None else first['observed_at' if kind=='PARENT_CONTINUOUS' else 'anchor_time']
                evidence = [] if first is None else [gap for gap in gaps if intersects(gap,int(first['values']['start_time']),observed)]
                require(before['gap_exposed']==int(bool(evidence)) and before['gap_evidence_json']==canonical(evidence),
                        'gap evidence differs from interval intersections')
                expected = deepcopy(before)
                detail = json.loads(expected['detail_json'])
                if before['gap_exposed']:
                    detail['exclusion_reasons'].append('GAP_EXPOSED_AGGREGATION_FILTER')
                detail['disposition'] = 'EXCLUDED' if detail['exclusion_reasons'] else 'ADOPTED'
                expected.update(disposition=detail['disposition'],exclusion_reasons_json=canonical(detail['exclusion_reasons']),detail_json=canonical(detail))
                expected = {key:value for key,value in expected.items() if key not in ('id','aggregation_run_id')}
                actual = {key:value for key,value in after.items() if key not in ('id','aggregation_run_id')}
                require(expected==actual, 'unexpected change beyond gap exclusion')
                if before['disposition']=='ADOPTED' and after['disposition']=='EXCLUDED':
                    removed_samples.append(dict(symbol=symbol,sample_type=kind,sample_key=before['sample_key'],
                        label=before['label'],parent_number=before['parent_number'],first_completion=first,gap_evidence=evidence))
            stats = [stored_statistics(connection,ref['aggregation_id']) for ref in refs]
            if kind!='SUBWAVE_SHAPE':
                require(stats[0]==stats[1], 'continuous statistics unexpectedly changed')
            totals = [next(row for row in values if row['group']==dict(kind='overall')) for values in stats]
            overall.append(comparison(symbol,kind,'ALL',*totals))
    finally:
        connection.close()
    after_stat = database.stat()
    require((before_stat.st_size,before_stat.st_mtime_ns)==(after_stat.st_size,after_stat.st_mtime_ns),'database changed')
    indexed = {(row['sample_type'],row['label']):row for row in labels['EXCLUDE']}
    rows = [comparison(symbol,row['sample_type'],row['label'],row,indexed[(row['sample_type'],row['label'])]) for row in labels['NONE']]
    require(sum(row['removed'] for row in rows)==len(removed_samples)==sum(row['removed'] for row in overall), 'removed totals differ')
    return dict(symbol=symbol,overall=overall,labels=rows,removed_samples=removed_samples,sources=provenance)


def rank(row):
    return max(abs(Decimal(row[field]['percent'] or '0')) for field in ('median_change','p90_change'))


def percent(value):
    return '—' if value is None else display(value)+'%'


def table_row(row, label=False):
    before,after = row['before'],row['after']
    cells = [row['symbol']]
    if label:
        cells.append('ラベル変更' if row['label']=='CHANGED' else row['label'])
    cells.extend([f'{before["sample_count"]}→{after["sample_count"]}',f'{row["removed"]}（{percent(row["removed_percent"])}）',
        f'{display(before["median"])}→{display(after["median"])}',percent(row['median_change']['percent']),
        f'{display(before["p90"])}→{display(after["p90"])}',percent(row['p90_change']['percent'])])
    return '| '+' | '.join(cells)+' |'


def markdown(report):
    shapes = [row for pair in report['pairs'] for row in pair['overall'] if row['sample_type']=='SUBWAVE_SHAPE']
    labels = [row for pair in report['pairs'] for row in pair['labels'] if row['sample_type']=='SUBWAVE_SHAPE']
    total_before = sum(row['before']['sample_count'] for row in shapes)
    total_after = sum(row['after']['sample_count'] for row in shapes)
    top = sorted(shapes,key=rank,reverse=True)
    lines = ['# H4値幅：全28ペアの欠測追加除外比較','',
        '対象：2021-06-01以上〜2026-10-01未満（MT5サーバー時刻）。NONE→EXCLUDEを比較。', '',
        '## 結果','',
        '- 親波・連続完了と副次波・連続完了は、全28ペアの全保存統計が一致した。元の採用ルールですでに欠測影響を除外している。',
        f'- 副次波・形状は合計{total_before:,}→{total_after:,}件。{total_before-total_after:,}件（{percent(str(Decimal(total_before-total_after)/total_before*100))}）を追加除外した。',
        '- 除外は起点〜初回完了確認までの欠測区間との交差で決まる。値幅の大小による除外や価格誤りの認定ではない。',
        '- 通常pips。差率は（EXCLUDE−NONE）÷NONE。表示は小数第1位に四捨五入。異なるペアのpipsをまとめた平均・百分位は計算しない。',
        '- 件数0の統計・比較不能な差率は「—」。少数標本では数件の除外でも百分位が大きく動く。','',
        '## 副次波・形状：全体への影響が大きいペア','',
        '中央値・P90の変化率の絶対値のうち、大きい方で並べた上位10ペア。順位は比較結果の整理用であり、統計的有意差を示さない。','',
        '| ペア | 件数 | 除外数（率） | 中央値（P50） | 中央値差率 | P90 | P90差率 |',
        '|---|---:|---:|---:|---:|---:|---:|']
    lines.extend(table_row(row) for row in top[:10])
    lines.extend(['','## 副次波・形状：全28ペア','',
        '| ペア | 件数 | 除外数（率） | 中央値（P50） | 中央値差率 | P90 | P90差率 |',
        '|---|---:|---:|---:|---:|---:|---:|'])
    lines.extend(table_row(row) for row in shapes)
    lines.extend(['','## 波番号別：変化率が大きい区分','',
        '同じ指標で並べた上位12区分。件数を必ず併記し、少数標本の大きな変化を安定した傾向とは扱わない。','',
        '| ペア | 副次波 | 件数 | 除外数（率） | 中央値（P50） | 中央値差率 | P90 | P90差率 |',
        '|---|---|---:|---:|---:|---:|---:|---:|'])
    lines.extend(table_row(row,True) for row in sorted(labels,key=rank,reverse=True)[:12])
    lines.extend(['','## 波番号別：全112区分','',
        '| ペア | 副次波 | 件数 | 除外数（率） | 中央値（P50） | 中央値差率 | P90 | P90差率 |',
        '|---|---|---:|---:|---:|---:|---:|---:|'])
    lines.extend(table_row(row,True) for row in labels)
    lines.extend(['','## 表示・閾値に使う条件の提案','',
        '- 親波・副次波の連続完了は、今回の欠測追加除外で値が変わらない。',
        '- 副次波の形状は、欠測影響を抑えたEXCLUDEを主表示候補とし、NONEを比較用に残す。フィルター名と件数を併記する。',
        '- EXCLUDEでも元の観測が完全になるわけではなく、少数標本の安定性も保証されない。閾値の採用は次の年別偏り確認後に判断する。',
        '- 今回は比較資料を作成した段階で、インジケーター・パネル・メールの条件は変更していない。','',
        '## 検証・再実行','',
        '- 両条件のDBを読み取り専用で参照し、同一Run・同一期間・同一採用ポリシーで欠測フィルターだけが違うことを確認した。',
        '- 両条件の保存統計を採用明細の始終点価格から再計算し、実行レポートとも一致した。',
        '- 全採否明細を照合し、追加変更が欠測除外理由と採否だけであること、欠測根拠が区間交差の再計算と一致することを確認した。',
        '- DBサイズ・更新時刻は前後で不変。全DBのSHA-256や元観測の再分析は今回実施していない。',
        '- JSONには全84全体統計・280波番号統計の前後差、除外標本の初回完了・欠測根拠、参照IDと設定を保存する。', '',
        '[追加除外前の値幅一覧](H4WavePips28Pairs20210601To20260930.md) ／ '
        '[比較スクリプト](../../../Scripts/Mstng/Analysis/Reports/compare_h4_28pair_gaps.py)', '',
        '```powershell',
        'python -X utf8 -B Scripts/Mstng/Analysis/Reports/compare_h4_28pair_gaps.py `',
        '  --report output/h4-28pair-gap-comparison-recheck/result.json `',
        '  --document Docs/Analysis/H4/H4WaveGapComparison28PairsRecheck.md',
        '```','', '再実行には未使用の出力先を指定する。',''])
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path('.'))
    parser.add_argument('--report',type=Path,required=True)
    parser.add_argument('--document',type=Path,required=True)
    args = parser.parse_args()
    require(not args.report.exists() and not args.document.exists() and args.report.resolve()!=args.document.resolve(), 'choose distinct new outputs')
    report = dict(status='OK',period_start=START,period_end_exclusive=END,pairs=[])
    for symbol in SYMBOLS:
        report['pairs'].append(verify_pair(args.root.resolve(),symbol))
        print(symbol+': adoption transitions and statistics verified',flush=True)
    document = markdown(report)
    report.update(created_utc=datetime.now(timezone.utc).isoformat(),document_sha256=hashlib.sha256(document.encode('utf-8')).hexdigest(),
                  implementation_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
    for path,content in ((args.report,json.dumps(report,ensure_ascii=False,indent=2)+'\n'),(args.document,document)):
        path.parent.mkdir(parents=True,exist_ok=True)
        with path.open('x',encoding='utf-8',newline='\n') as stream:
            stream.write(content)
    print('OK: 28 pairs, 84 overall groups, 280 label groups')


if __name__=='__main__':
    main()
