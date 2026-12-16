"""Inspect endpoint-year concentration of frozen H4 adoptions, read-only.

Reproduce stored annual label statistics for NONE and EXCLUDE. Normalize counts
for partial calendar years and inspect leave-one-year-out sensitivity. These are
retrospective descriptive checks, not annual as-of backtests or confidence bounds.
"""
import argparse
from datetime import datetime, timezone
from decimal import Decimal
import hashlib
import json
from pathlib import Path

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from aggregate_elliot_frame_wave_history import STAT_FIELDS, stored_statistics
from aggregate_elliot_wave_history import server_time
from compare_h4_28pair_gaps import change
from elliot_frame_wave_database import connect_database
from persist_elliot_frame_wave_history import exact_statistics
from report_h4_28pair_pips import load_pair, display, SECTIONS
from report_elliot_28pair_pips import SYMBOLS, START, END
from verify_elliot_asof_probe import require

MONTHS = {'2021':7,'2022':12,'2023':12,'2024':12,'2025':12,'2026':9}


def endpoint_year(record):
    return server_time(record['first_completion']['values']['end_time'])[:4]


def label_of(record, kind):
    return record['first_completion']['values']['elliot_index'] if kind=='PARENT_CONTINUOUS' else record['label']


def annual_metrics(records):
    """Keep zero years explicit; removing the sole occupied year yields NULL."""
    total = exact_statistics(records)
    annual, omitted = [],[]
    for year,months in MONTHS.items():
        selected = [row for row in records if endpoint_year(row)==year]
        stats = exact_statistics(selected)
        annual.append(dict(year=year,months=months,per_month=str(Decimal(len(selected))/months),**stats))
        remaining = exact_statistics([row for row in records if endpoint_year(row)!=year])
        omitted.append(dict(year=year,removed_count=len(selected),remaining=remaining,
                            median_change=change(total['median'],remaining['median']),p90_change=change(total['p90'],remaining['p90'])))
    require(sum(row['sample_count'] for row in annual)==total['sample_count'], 'annual counts differ')
    peak = max(row['sample_count'] for row in annual)
    return dict(total=total,annual=annual,omit_year=omitted,
        peak_years=[row['year'] for row in annual if row['sample_count']==peak] if peak else [],
        peak_year_share=None if not total['sample_count'] else str(Decimal(peak)/total['sample_count']*100),
        years_under_five=sum(row['sample_count']<5 for row in annual))


def load_years(root, symbol, mode):
    _,source = load_pair(root,symbol,mode)
    database = Path(source['database'])
    before = database.stat()
    connection = connect_database(database,readonly=True)
    groups = []
    try:
        for kind,_,labels in SECTIONS:
            reference = next(row for row in source['aggregations'] if row['sample_type']==kind)
            require(reference['parameters']['year_mode']=='ENDPOINT_YEAR_OF_PERIOD_ADOPTIONS', 'unsupported year mode')
            records = [json.loads(row[0]) for row in connection.execute(
                "SELECT detail_json FROM frame_aggregation_items WHERE aggregation_run_id=? AND disposition='ADOPTED' ORDER BY ordinal",
                (reference['aggregation_id'],))]
            saved = stored_statistics(connection,reference['aggregation_id'])
            indexed = {(row['group']['year'],row['group']['label']):row for row in saved if row['group']['kind']=='endpoint_year'}
            present_years = {endpoint_year(row) for row in records}
            require(present_years<=set(MONTHS), 'adoption outside comparison years')
            require(set(indexed)=={(year,label) for year in present_years for label,_ in labels}, 'annual groups missing or extra')
            for label,_ in (('ALL','全波番号'),*labels):
                selected = records if label=='ALL' else [row for row in records if label_of(row,kind)==label]
                metrics = annual_metrics(selected)
                for annual in metrics['annual']:
                    if label!='ALL' and annual['year'] in present_years:
                        require({field:annual[field] for field in STAT_FIELDS}==
                                {field:indexed[(annual['year'],label)][field] for field in STAT_FIELDS}, 'annual statistics mismatch')
                groups.append(dict(symbol=symbol,sample_type=kind,label=label,**metrics))
    finally:
        connection.close()
    after = database.stat()
    require((before.st_size,before.st_mtime_ns)==(after.st_size,after.st_mtime_ns), 'database changed')
    return dict(symbol=symbol,gap_filter=mode,source=source,groups=groups)


def strongest(row, metric):
    available = [value for value in row['omit_year'] if value[metric]['percent'] is not None]
    return max(available,key=lambda value:abs(Decimal(value[metric]['percent']))) if available else None


def sensitivity(row):
    values = [strongest(row,metric) for metric in ('median_change','p90_change')]
    return max([abs(Decimal(value[metric]['percent'])) for value,metric in zip(values,('median_change','p90_change')) if value]+[Decimal(0)])


def metric_cell(row, metric):
    value = strongest(row,metric)
    return '—' if value is None else f'{value["year"]}除外：{display(value[metric]["percent"])}%'


def group_name(row):
    kind = next(title for kind,title,_ in SECTIONS if kind==row['sample_type'])
    return kind+' '+('ラベル変更' if row['label']=='CHANGED' else row['label'])


def markdown(report):
    primary = [row for pair in report['pairs'] if pair['gap_filter']=='EXCLUDE' for row in pair['groups']]
    comparison = [row for pair in report['pairs'] if pair['gap_filter']=='NONE' for row in pair['groups']]
    labels = [row for row in primary if row['label']!='ALL']
    eligible = [row for row in labels if row['total']['sample_count']>=20]
    small = len(labels)-len(eligible)
    sensitive = sum(sensitivity(row)>=20 for row in eligible)
    removed_by_year = {}
    for year in MONTHS:
        counts = [sum(annual['sample_count'] for row in series if row['sample_type']=='SUBWAVE_SHAPE' and row['label']=='ALL'
                      for annual in row['annual'] if annual['year']==year) for series in (comparison,primary)]
        removed_by_year[year] = counts[0]-counts[1]
    removed_total = sum(removed_by_year.values())
    middle_removed = sum(removed_by_year[year] for year in ('2023','2024','2025'))
    lines = ['# H4値幅：全28ペアの年別偏り確認','',
        '対象：2021-06-01以上〜2026-10-01未満（MT5サーバー時刻）。主表示はEXCLUDE、NONEは比較用。','',
        '## 確認結果','',
        f'- 全{len(labels)}波番号区分のうち{small}区分は、64か月全体でも20件未満だった。',
        f'- 全期間20件以上の{len(eligible)}区分中{sensitive}区分で、一年を外すと中央値またはP90が20%以上変わった。標本数だけで安定性は判断できない。',
        f'- 副次波の形状で追加除外された{removed_total}件のうち、終点年2023〜2025年が{middle_removed}件。欠測除外の影響も年ごとに均一ではない。欠測の発生年で分類した数ではない。',
        '- 年別件数・値幅の差には相場の変化だけでなく、観測の欠測や採用・分類条件も影響する。今回の比較だけで差の原因は特定しない。','',
        '## 読み方','',
        '- 完了波動の終点年で分類する。2021年は6〜12月の7か月、2026年は1〜9月の9か月。それ以外は12か月。',
        '- 年別採否をやり直さず、共通64か月の採用・最終分類を年へ振り分ける。各年末時点で利用できた統計や将来予測ではない。',
        '- 件数／月は対象暦月数で割った概算。欠測や休場による有効観測時間の違いまでは補正しない。',
        '- 通常pips。異なる通貨ペアの値幅を混ぜた平均・中央値・P90は計算しない。',
        '- 0件の値幅は「—」。年5件未満を確認用の少数標本として数えるが、5件以上の信頼性を保証する基準ではない。',
        '- 各年を一つずつ外す検査は、元の採用・分類を固定した構成変化の確認。因果効果・信頼区間・運用成績を示すものではない。','',
        '## 年別件数（28ペア合計）','',
        '標本種別間は合算しない。件数のみペア間で合計する。','',
        '| 種別 | 終点年 | 対象月数 | NONE件数 | EXCLUDE件数 | EXCLUDE件数／月 |',
        '|---|---|---:|---:|---:|---:|']
    for kind,title,_ in SECTIONS:
        for year,months in MONTHS.items():
            counts = [sum(annual['sample_count'] for row in series if row['sample_type']==kind and row['label']=='ALL'
                          for annual in row['annual'] if annual['year']==year) for series in (comparison,primary)]
            lines.append(f'| {title} | {year} | {months} | {counts[0]} | {counts[1]} | {display(str(Decimal(counts[1])/months))} |')
    lines.extend(['','## 波番号別の標本数','',
        '| 種別 | 波番号区分数 | 全期間20件未満 | 年5件未満の枠／全年枠 | うち0件の年枠 |',
        '|---|---:|---:|---:|---:|'])
    for kind,title,_ in SECTIONS:
        rows = [row for row in labels if row['sample_type']==kind]
        yearly = [annual for row in rows for annual in row['annual']]
        lines.append(f'| {title} | {len(rows)} | {sum(row["total"]["sample_count"]<20 for row in rows)} | '
                     f'{sum(annual["sample_count"]<5 for annual in yearly)}／{len(yearly)} | {sum(annual["sample_count"]==0 for annual in yearly)} |')
    lines.extend(['','## 一つの年を外した影響が大きい波番号区分','',
        '全期間20件以上の区分を、中央値・P90の最大変化率（絶対値）で並べた上位15区分。20件は一覧の整理用で、統計的な合格基準ではない。差率は（当該年を除いた値−全期間値）÷全期間値。','',
        '| ペア | 区分 | 全件数 | 全期間P50 | 全期間P90 | 最大P50変化 | 最大P90変化 |',
        '|---|---|---:|---:|---:|---|---|'])
    for row in sorted((row for row in labels if row['total']['sample_count']>=20),key=sensitivity,reverse=True)[:15]:
        lines.append(f'| {row["symbol"]} | {group_name(row)} | {row["total"]["sample_count"]} | '
            f'{display(row["total"]["median"])} | {display(row["total"]["p90"])} | {metric_cell(row,"median_change")} | {metric_cell(row,"p90_change")} |')
    lines.extend(['','## 一年への件数集中が大きい波番号区分','',
        '全期間20件以上で、一年が占める件数割合の上位10区分。部分年の件数割合は小さくなりやすいため、月数の違いにも注意する。','',
        '| ペア | 区分 | 全件数 | 最大件数の年 | 一年の割合 |',
        '|---|---|---:|---|---:|'])
    for row in sorted((row for row in labels if row['total']['sample_count']>=20),key=lambda row:Decimal(row['peak_year_share']),reverse=True)[:10]:
        lines.append(f'| {row["symbol"]} | {group_name(row)} | {row["total"]["sample_count"]} | {", ".join(row["peak_years"])} | {display(row["peak_year_share"])}% |')
    lines.extend(['','## 全28ペア・波番号別の年次一覧','',
        '各セルは「件数／中央値（P50）／P90」。全期間20件未満の区分も省略せず掲載する。'])
    for kind,title,waves in SECTIONS:
        lines.extend(['',f'### {title}','',
            '| ペア | 波番号 | 2021（7か月） | 2022（12か月） | 2023（12か月） | 2024（12か月） | 2025（12か月） | 2026（9か月） |',
            '|---|---|---|---|---|---|---|---|'])
        for symbol in SYMBOLS:
            for label,name in waves:
                row = next(row for row in labels if row['symbol']==symbol and row['sample_type']==kind and row['label']==label)
                cells = [f'{annual["sample_count"]}／{display(annual["median"])}／{display(annual["p90"])}' for annual in row['annual']]
                lines.append('| '+symbol+' | '+name+' | '+' | '.join(cells)+' |')
    lines.extend(['','## 表示・閾値への扱い','',
        '- 主表示候補のEXCLUDEでも、年別の少数標本と構成変化を併せて確認する。集計条件・対象期間・件数を表示する。',
        '- 全期間の中央値を参考表示することと、売買判定の閾値として採用することは別工程。今回、閾値・パネル・メールは変更していない。',
        '- 年別P90への自動切替は行わず、件数の少ない区分は参考値として区別する。閾値を決める場合は、別期間での検証方法を先に定める。','',
        '## 検証と保存','',
        '- 明示的な集計IDからNONE／EXCLUDEを読み取り、採用明細の始終点価格から全統計・年別統計を再計算して保存DBと照合した。',
        '- 年別件数の合計と全期間件数、NONE／EXCLUDEのRun・設定対応を確認した。親波・副次波連続完了の年別結果は両条件で一致した。',
        '- JSONには両条件の全期間・6年分の統計・各年除外時の統計、Runと集計ID・設定・ハッシュを保持する。',
        '- 全DBを読み取り専用で開き、サイズ・更新時刻の不変を確認した。全DBのSHA-256や元観測の再分析は今回行っていない。','',
        '[全期間の値幅一覧](H4WavePips28Pairs20210601To20260930.md) ／ '
        '[欠測除外の比較](H4WaveGapComparison28Pairs20210601To20260930.md) ／ '
        '[年別確認スクリプト](../../../Scripts/Mstng/Analysis/Reports/report_h4_28pair_years.py)','',
        '```powershell',
        'python -X utf8 -B Scripts/Mstng/Analysis/Reports/report_h4_28pair_years.py `',
        '  --report output/h4-28pair-years-recheck/result.json `',
        '  --document Docs/Analysis/H4/H4WaveYears28PairsRecheck.md',
        '```','', '再実行には未使用の出力先を指定する。',''])
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path('.'))
    parser.add_argument('--report',type=Path,required=True)
    parser.add_argument('--document',type=Path,required=True)
    args = parser.parse_args()
    require(not args.report.exists() and not args.document.exists() and args.report.resolve()!=args.document.resolve(),'choose distinct new outputs')
    report = dict(status='OK',period_start=START,period_end_exclusive=END,months=MONTHS,pairs=[])
    for symbol in SYMBOLS:
        pair = [load_years(args.root.resolve(),symbol,mode) for mode in ('NONE','EXCLUDE')]
        require(pair[0]['source']['run_hash']==pair[1]['source']['run_hash'], 'comparison Run differs')
        for before,after in zip(pair[0]['source']['aggregations'],pair[1]['source']['aggregations']):
            require({key:value for key,value in before['parameters'].items() if key!='gap_filter'}==
                    {key:value for key,value in after['parameters'].items() if key!='gap_filter'},'comparison settings differ')
        for before,after in zip(pair[0]['groups'],pair[1]['groups']):
            require((before['sample_type'],before['label'])==(after['sample_type'],after['label']),'comparison group differs')
            if before['sample_type']!='SUBWAVE_SHAPE':
                require(before==after,'continuous annual results differ')
        report['pairs'].extend(pair)
        print(symbol+': annual statistics verified',flush=True)
    document = markdown(report)
    report.update(created_utc=datetime.now(timezone.utc).isoformat(),document_sha256=hashlib.sha256(document.encode('utf-8')).hexdigest(),
                  implementation_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
    for path,content in ((args.report,json.dumps(report,ensure_ascii=False,indent=2)+'\n'),(args.document,document)):
        path.parent.mkdir(parents=True,exist_ok=True)
        with path.open('x',encoding='utf-8',newline='\n') as stream:
            stream.write(content)
    print('OK: 28 pairs, 2 filters, 6 endpoint years')


if __name__=='__main__':
    main()
