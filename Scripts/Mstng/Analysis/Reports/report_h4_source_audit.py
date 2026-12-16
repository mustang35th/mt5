"""Summarize all 25 H4 structural preflights with explicit coverage limitations."""
import argparse
from collections import Counter
from datetime import datetime, timezone
import json
from pathlib import Path

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from aggregate_elliot_wave_history import server_time
from report_elliot_28pair_pips import SYMBOLS
from study_h4_from_saved_points import file_hash
from verify_elliot_asof_probe import require


def complete_month_start(anchor):
    """Use the next calendar month unless the first usable instant is its start."""
    value = datetime.fromtimestamp(anchor, timezone.utc)
    month = value.replace(day=1,hour=0,minute=0,second=0)
    if value != month:
        month = month.replace(year=month.year+1,month=1) if month.month==12 else month.replace(month=month.month+1)
    return int(month.timestamp())


def summarize(directory, reference_path, document):
    reference = json.loads(reference_path.read_text(encoding='utf-8'))['contract']
    rows, hashes = [], {}
    implementation = file_hash(Path(__file__).with_name('audit_h4_saved_sources.py'))
    for symbol in SYMBOLS[3:]:
        path = directory/f'{symbol}.json'
        row = json.loads(path.read_text(encoding='utf-8'))
        require(row['symbol']==symbol and row['implementation_sha256']==implementation, 'unexpected audit source')
        require(row['source_file_stat_unchanged'], 'source changed during audit')
        require({key:value for key,value in row['cohort'].items() if key!='symbol'}==reference['cohort'], 'analysis cohort mismatch')
        require(row['period_start']==reference['period_start'] and row['period_end_exclusive']==reference['period_end_exclusive'], 'period mismatch')
        require(row['observations']==sum(month.get('observations',0) for month in row['months'].values()), 'monthly observation mismatch')
        require(row['h4_usable']==sum(month.get('h4_usable',0) for month in row['months'].values()), 'monthly H4 mismatch')
        require(row['observations']==row['h4_usable']+row['failed']+row['h4_structure_failed'], 'outcome mismatch')
        hashes[symbol] = file_hash(path)
        rows.append(row)
    require(all(row['first_usable_anchor'] is not None for row in rows), 'source has no usable H4 observation')
    common_start = max(complete_month_start(row['first_usable_anchor']) for row in rows)
    common_month = server_time(common_start)[:7]
    available_months = sorted(set.intersection(*(set(row['months']) for row in rows)))
    analysis_ready_months = [month for month in available_months if all(
        values.get('h4_usable',0)>0 and values.get('ANALYSIS_FAILED',0)==0 and values.get('h4_structure_failed',0)==0
        for row in rows for key,values in row['months'].items() if key>=month)]
    first_analysis_ready_month = analysis_ready_months[0] if analysis_ready_months else None
    totals = {key:sum(row[key] for row in rows) for key in ('observations','h4_usable','failed','h4_structure_failed','h4_point_rows','source_bytes')}
    statuses = Counter(row['status'] for row in rows)
    common = {}
    for row in rows:
        counts = Counter()
        for month,values in row['months'].items():
            if month >= common_month:
                counts.update(values)
        common[row['symbol']] = dict(counts)
    result = dict(status='OK', scope='25_REMAINING_PAIRS_ALL_SAVED_OBSERVATIONS_STRUCTURE_ONLY',
                  totals=totals, source_status_counts=dict(statuses), reference_contract=reference,
                  common_full_month_start=common_start, common_period_end_exclusive=reference['period_end_exclusive'],
                  first_common_month_without_analysis_failure=first_analysis_ready_month,
                  common_period_quality=common, sources=rows, input_sha256=hashes,
                  implementation_sha256=file_hash(Path(__file__)))
    (directory/'summary.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
    lines = ['# H4集計に向けた残り25ペアの保存データ検査','', '確認日：2026-12-11','',
        '## 検査範囲','',
        '既存3ペアを除く25ペアについて、全保存観測のハッシュ・順序・メタデータと、正常観測のH4保存構造を検査した。サンプリング検査ではない。元DBは読み取り専用トランザクションで開き、ファイルサイズ・更新時刻が前後で変わらないことを確認した。元DB全体のSHA-256不変検証ではない。','',
        '全DBの保存期間は2021.01.01以上〜2026.10.01未満の69か月。分析版ELLIOT_MN1_V7、分析ハッシュ・H1観測・M1_OHLC・Wave設定5・取得上限200,000本は検証済み3ペアと一致。時刻はMT5サーバー時刻。','',
        f"対象{totals['source_bytes']/1e9:.2f} GB、{totals['observations']:,}観測。H4構造を利用できる正常観測{totals['h4_usable']:,}件、既存の失敗観測{totals['failed']:,}件、正常観測内で今回新たに見つかったH4構造不備{totals['h4_structure_failed']:,}件。",'',
        '今回の範囲は再利用に向けた事前検査。価格差からのpips再計算、全SQLite整合性検査、H4の完了・消失・再出現の追跡、集計、MT5での再収集は行っていない。','',
        '## ペア別一覧','',
        '「分析失敗」「遅延超過」は元のsource_status。「その他」は開始未観測など。H4構造不備は正常と保存されていた観測の追加検査結果。観測が存在しない境界は別の列で示し、既存失敗との重複もあり得る。','',
        '| ペア | 全観測 | H4利用可 | 分析失敗 | 遅延超過 | その他失敗 | H4構造不備 | 欠落境界 | 最初の利用可能観測 |',
        '|---|---:|---:|---:|---:|---:|---:|---:|---|']
    for row in rows:
        analysis = row['source_status_counts'].get('ERROR:ANALYSIS_FAILED',0)
        missed = row['source_status_counts'].get('ERROR:TARGET_MISSED',0)
        lines.append(f"| {row['symbol']} | {row['observations']:,} | {row['h4_usable']:,} | {analysis:,} | {missed:,} | {row['failed']-analysis-missed:,} | {row['h4_structure_failed']:,} | {len(row['missing_bar_boundaries']):,} | {server_time(row['first_usable_anchor'])} |")
    lines += ['', '## 共通期間の候補','',
        f"全25ペアでその月以後に分析失敗・正常観測のH4構造不備がなく、毎月利用可能な観測がある最初の月は **{first_analysis_ready_month}**。これは構造検査による期間候補で、遅延・欠測ゼロや価格検証済みを意味しない。",'',
        f"初回正常観測の翌月へ保守的に揃える開始日は **{server_time(common_start)}**。既存H1の28ペア比較と揃える場合は、この開始日以上〜2026.10.01未満を使える。初回正常観測が週明けであるだけで、その月全体を利用不能とは扱わない。以下はこの保守的な共通期間の品質。",'',
        '| ペア | 共通期間のH4利用可 | 分析失敗 | 遅延超過 | その他失敗 | H4構造不備 |',
        '|---|---:|---:|---:|---:|---:|']
    for row in rows:
        quality = common[row['symbol']]
        analysis, missed = quality.get('ANALYSIS_FAILED',0),quality.get('TARGET_MISSED',0)
        lines.append(f"| {row['symbol']} | {quality.get('h4_usable',0):,} | {analysis:,} | {missed:,} | {quality.get('failed',0)-analysis-missed:,} | {quality.get('h4_structure_failed',0):,} |")
    lines += ['', '## 分析失敗のあるペア','',
              '| ペア | 分析失敗件数 | 最初の分析失敗 | 最後の分析失敗 |',
              '|---|---:|---|---|']
    for row in rows:
        failed = [item['anchor_time'] for item in row['failures'] if item['source_status']=='ANALYSIS_FAILED']
        if failed:
            lines.append(f"| {row['symbol']} | {len(failed):,} | {server_time(min(failed))} | {server_time(max(failed))} |")
    lines += ['', '## 判定の読み方・次工程','',
        '- 正常観測のH4構造不備が0であれば、保存ポイントから再構成するための入力は揃っている。全H4価格・完了根拠の検証成功や採用波動数を保証する結果ではない。',
        '- 分析失敗の期間まで含めて完全な69か月を求める場合、失敗原因の解決と再収集を別途検討する。既存の失敗観測からH4を推測して補完しない。',
        '- 共通期間で比較する場合も、全保存期間の追跡履歴を保ったうえで、採用した波動の終点・初回完了確認を期間で絞る。既存3ペアの69か月統計をそのまま並べない。',
        '- 次はH4の正式保存仕様を固め、その後、再利用可能なペアから全価格照合・追跡・集計を順に進める。','',
        '## 成果物・再実行','',
        '[全検査結果](../../../output/h4-source-audit-25pairs-20261211/summary.json)に月別品質、欠測理由、元DBパス、元collectionハッシュ、観測payloadハッシュ列のハッシュ、入力成果物ハッシュを保存した。各ペアJSONにも全失敗と構造不備の観測IDを残す。','',
        '[検査スクリプト](../../../Scripts/Mstng/Analysis/Reports/audit_h4_saved_sources.py)／[集約スクリプト](../../../Scripts/Mstng/Analysis/Reports/report_h4_source_audit.py)／[回帰テスト](../../../Scripts/Mstng/Analysis/Tests/Probe/test_audit_h4_saved_sources.py)。','',
        '```powershell',
        'python -X utf8 -B Scripts/Mstng/Analysis/Reports/audit_h4_saved_sources.py --destination output/h4-source-audit-recheck --symbols EURJPY AUDJPY NZDJPY CADJPY CHFJPY GBPUSD AUDUSD NZDUSD USDCHF EURGBP GBPAUD GBPCHF EURAUD EURCHF AUDNZD USDCAD EURCAD GBPCAD AUDCAD NZDCAD CADCHF EURNZD GBPNZD AUDCHF NZDCHF',
        'python -X utf8 -B Scripts/Mstng/Analysis/Reports/report_h4_source_audit.py --directory output/h4-source-audit-recheck --document Docs/Analysis/H4/H4SourceAuditRecheck.md',
        'python -X utf8 -B Scripts/Mstng/Analysis/Tests/Probe/test_audit_h4_saved_sources.py',
        '```','',
        '元DBを変更せず、新しい出力先へ実行する。既存ペアJSONへの上書きは拒否する。H4欠落・重複、ポイント列欠落、確定境界、pipサイズ・分析条件不一致、月境界の回帰テスト6件に成功。MQL5の変更はないためMetaEditorコンパイルは対象外。','']
    document.write_text('\n'.join(lines),encoding='utf-8')
    print(json.dumps(dict(totals=totals,statuses=dict(statuses),common_start=server_time(common_start)),ensure_ascii=False,indent=2))
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--directory',type=Path,required=True)
    parser.add_argument('--reference',type=Path,default=Path('output/h4-saved-points-3pairs-20210101-20260930/comparison.json'))
    parser.add_argument('--document',type=Path,required=True)
    args = parser.parse_args()
    summarize(args.directory,args.reference,args.document)
