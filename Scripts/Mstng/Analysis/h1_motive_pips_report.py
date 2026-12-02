"""Read-only H1 motive-leg study from M5 observation snapshots.

Reports a conservative observed subset, not final/repaint-free Elliott history.
No terminal, broker, or source database writes are performed.
"""
import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
import html
import json
import math
from pathlib import Path
import sqlite3
import statistics

H1 = 16385
FIELDS = """o.id observationId,o.run_id runId,o.source_mode sourceMode,
o.source_server sourceServer,o.symbol_name symbol,o.anchor_time_frame anchorFrame,
o.anchor_bar_time observedAt,o.analysis_version analysisVersion,
o.analysis_input_hash analysisHash,o.pip_size pipSize,
t.is_wave_motive motive,t.is_wave_uptrend up,t.latest_elliot_index wave,
t.latest_elliot_label label,t.latest_point_time pointTime,
t.latest_point_rate price,t.latest_point_pips_diff pips,
t.latest_point_is_added added,t.latest_point_is_peak peak,
t.latest_point_is_correct corrected"""


def stamp(value):
    return datetime.fromtimestamp(value, timezone.utc).strftime("%Y-%m-%d %H:%M:%S")


def cohort(row):
    return tuple(row[k] for k in ("sourceMode", "sourceServer", "anchorFrame", "analysisVersion", "analysisHash"))


def valid(row):
    return (all(row[k] is not None and math.isfinite(row[k]) and row[k] > 0
                for k in ("pipSize", "price", "pips", "pointTime"))
            and row["added"] in (0, 1) and row["peak"] in (0, 1)
            and row["up"] in (0, 1) and row["motive"] in (0, 1)
            and row["pointTime"] <= row["observedAt"])


def origin_tick(row):
    # Native pips are absolute; the odd motive leg ends at a peak for UP.
    direction = 1 if row["up"] else -1
    return round((row["price"] - direction * row["pips"] * row["pipSize"])
                 / (row["pipSize"] / 10))


def follows(candidate, row):
    if row["pointTime"] <= candidate["pointTime"] or row["peak"] == candidate["peak"]:
        return False
    if not math.isclose(row["pipSize"], candidate["pipSize"], rel_tol=0, abs_tol=1e-12):
        return False
    same_wave = (row["motive"] == 1 and row["up"] == candidate["up"]
                 and row["wave"] == candidate["wave"] + 1)
    next_correction = (candidate["wave"] == 5 and row["motive"] == 0
                       and row["wave"] == 1 and row["up"] != candidate["up"])
    if not (same_wave or next_correction):
        return False
    delta = candidate["price"] - row["price"]
    direction = 1 if candidate["up"] else -1
    return (delta * direction > 0
            and abs(abs(delta) / row["pipSize"] - row["pips"]) <= 0.11)


def extract_legs(rows, max_gap=600):
    """One ordered cohort/symbol stream. Virtual opposite points do not close legs."""
    pending = None
    previous_time = None
    candidates = []
    excluded = Counter()
    for row in rows:
        if previous_time is not None and row["observedAt"] - previous_time > max_gap:
            if pending is not None:
                excluded["observationGap"] += 1
                pending = None
        previous_time = row["observedAt"]
        if not valid(row) or row["corrected"] != 0:
            excluded["invalidOrCorrectedRows"] += 1
            if pending is not None:
                excluded["invalidatedPending"] += 1
                pending = None
            continue
        if row["added"] == 1:
            excluded["virtualPointRows"] += 1
            continue
        if pending is not None and follows(pending, row):
            result = dict(pending)
            result.update(confirmedAt=row["observedAt"], confirmationId=row["observationId"],
                          confirmationRunId=row["runId"], confirmationPointTime=row["pointTime"])
            candidates.append(result)
            pending = None
        is_target = (row["motive"] == 1 and row["wave"] in (1, 3, 5)
                     and row["label"] == str(row["wave"]) and row["peak"] == row["up"])
        if is_target:
            first_seen = row["observedAt"]
            if pending is not None:
                same_origin = (pending["wave"] == row["wave"] and pending["up"] == row["up"]
                               and origin_tick(pending) == origin_tick(row))
                if same_origin:
                    first_seen = pending["firstSeen"]
                else:
                    excluded["reclassifiedBeforeConfirmation"] += 1
            pending = dict(row, firstSeen=first_seen)
        elif pending is not None:
            excluded["unmatchedSuccessor"] += 1
            pending = None
    if pending is not None:
        excluded["pendingAtEnd"] += 1

    # The observation schema has no segment start timestamp. Do not silently
    # count extensions/relabels or unrelated waves with the same origin price.
    by_origin = defaultdict(list)
    for row in candidates:
        by_origin[(row["up"], row["pipSize"], origin_tick(row))].append(row)
    accepted = []
    for group in by_origin.values():
        identities = {(r["pointTime"], r["wave"], round(r["price"] / (r["pipSize"] / 10))) for r in group}
        if len(identities) != 1:
            excluded["ambiguousOriginCandidates"] += len(group)
            continue
        accepted.append(group[0])
        excluded["duplicateConfirmations"] += len(group) - 1
    return accepted, dict(excluded)


def percentile(values, fraction):
    ordered = sorted(values)
    position = (len(ordered) - 1) * fraction
    low = math.floor(position)
    high = math.ceil(position)
    return ordered[low] + (ordered[high] - ordered[low]) * (position - low)


def summarize(values):
    if not values:
        return dict(count=0, mean=None, median=None, p75=None, p90=None, maximum=None)
    return dict(count=len(values), mean=statistics.mean(values), median=statistics.median(values),
                p75=percentile(values, .75), p90=percentile(values, .90), maximum=max(values))


def audit_sources(source_dir):
    result = []
    for path in sorted(source_dir.glob("*zigzag*sqlite")):
        if any(word in path.name for word in ("before-", "smoke", "review", "outcome")):
            continue
        item = dict(database=path.name)
        try:
            conn = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=3)
            try:
                conn.execute("PRAGMA query_only=ON")
                tables = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")}
                if "zigzag_elliot_observations" in tables:
                    columns = {r[1] for r in conn.execute("PRAGMA table_info(zigzag_elliot_observation_timeframes)")}
                    item["hasPipsColumn"] = "latest_point_pips_diff" in columns
                    item["coverage"] = [dict(mode=r[0], anchorFrame=r[1], rows=r[2], pairs=r[3], start=stamp(r[4]), end=stamp(r[5])) for r in conn.execute(
                        "SELECT source_mode,anchor_time_frame,count(*),count(DISTINCT symbol_name),min(anchor_bar_time),max(anchor_bar_time) FROM zigzag_elliot_observations GROUP BY 1,2")]
                else:
                    item["coverage"] = []
            finally:
                conn.close()
        except sqlite3.Error as error:
            item["error"] = str(error)
        result.append(item)
    return result


def make_report(source_path, output_dir, max_gap):
    output_dir.mkdir(parents=True, exist_ok=True)
    output_path = output_dir / "h1-motive-pips.sqlite"
    if output_path.exists():
        raise FileExistsError("Use a new output directory; existing results are never overwritten")
    source = sqlite3.connect(source_path.resolve().as_uri() + "?mode=ro", uri=True, timeout=10)
    source.row_factory = sqlite3.Row
    destination = sqlite3.connect(output_path)
    try:
        source.execute("PRAGMA query_only=ON")
        source.execute("BEGIN")
        cutoff = source.execute("SELECT max(id) FROM zigzag_elliot_observations").fetchone()[0]
        query = "SELECT " + FIELDS + " FROM zigzag_elliot_observations o LEFT JOIN zigzag_elliot_observation_timeframes t ON t.observation_id=o.id AND t.time_frame=16385 WHERE o.anchor_time_frame=5 AND o.id<=? ORDER BY o.id"
        cursor = source.execute(query, (cutoff,))
        names = [c[0] for c in cursor.description]
        destination.execute("CREATE TABLE observations (" + ",".join(names) + ")")
        insert = "INSERT INTO observations VALUES (" + ",".join("?" for _ in names) + ")"
        total = 0
        while batch := cursor.fetchmany(10000):
            destination.executemany(insert, [tuple(r) for r in batch])
            total += len(batch)
            if total % 100000 == 0:
                print(f"Captured {total} observation rows", flush=True)
        destination.commit()
        source.rollback()
    finally:
        source.close()
    destination.row_factory = sqlite3.Row
    data = defaultdict(list)
    for raw in destination.execute("SELECT * FROM observations ORDER BY sourceMode,sourceServer,anchorFrame,analysisVersion,analysisHash,symbol,observedAt,observationId"):
        row = dict(raw)
        data[(cohort(row), row["symbol"])].append(row)
    cohorts = {key: f"C{i+1}" for i, key in enumerate(sorted({k[0] for k in data}))}
    details, coverage, all_excluded = [], [], Counter()
    for (key, symbol), rows in data.items():
        legs, excluded = extract_legs(rows, max_gap)
        all_excluded.update(excluded)
        for leg in legs:
            leg["cohort"] = cohorts[key]
        details.extend(legs)
        coverage.append(dict(cohort=cohorts[key], symbol=symbol, rows=len(rows),
                             start=stamp(rows[0]["observedAt"]), end=stamp(rows[-1]["observedAt"]),
                             confirmedLegs=len(legs), excluded=excluded,
                             missingPipsRows=sum(r["pips"] is None for r in rows)))
    summary = []
    for item in coverage:
        legs = [r for r in details if r["cohort"] == item["cohort"] and r["symbol"] == item["symbol"]]
        for wave in (0, 1, 3, 5):
            for direction in ("ALL", "UP", "DOWN"):
                selected = [r for r in legs if (wave == 0 or r["wave"] == wave)
                            and (direction == "ALL" or r["up"] == (direction == "UP"))]
                summary.append(dict(cohort=item["cohort"], symbol=item["symbol"], wave=wave,
                                    direction=direction, **summarize([r["pips"] for r in selected])))
    for table, rows in (("legs", details), ("summary", summary)):
        if rows:
            names = list(rows[0])
            destination.execute("CREATE TABLE " + table + " (" + ",".join(names) + ")")
            destination.executemany("INSERT INTO " + table + " VALUES (" + ",".join("?" for _ in names) + ")",
                                    [[r[n] for n in names] for r in rows])
    result = dict(sourceDatabase=source_path.name, maxObservationId=cutoff, capturedRows=total,
                  timestampBasis="SERVER (no timezone conversion)", unit="native pips (not JPY converted)",
                  scope="Observed motive legs 1/3/5 with non-virtual successor evidence; not final Elliott history",
                  maxObservationGapSeconds=max_gap, confirmedLegs=len(details), exclusions=dict(all_excluded),
                  cohorts=[dict(id=value, sourceMode=key[0], sourceServer=key[1], anchorFrame=key[2],
                                analysisVersion=key[3], analysisHash=key[4]) for key, value in cohorts.items()],
                  coverage=coverage, summary=summary)
    destination.execute("CREATE TABLE metadata (json TEXT)")
    destination.execute("INSERT INTO metadata VALUES (?)", (json.dumps(result, ensure_ascii=False),))
    destination.commit()
    destination.close()
    (output_dir / "summary.json").write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    audit = audit_sources(source_path.parent)
    (output_dir / "source-audit.json").write_text(json.dumps(audit, ensure_ascii=False, indent=2), encoding="utf-8")
    render_html(result, audit, output_dir / "report.html")
    print(json.dumps(dict(output=str(output_dir), capturedRows=total, confirmedLegs=len(details), exclusions=dict(all_excluded)), ensure_ascii=False), flush=True)


def render_html(result, audit, path):
    escape = html.escape
    parts = ['<!doctype html><html lang="ja"><meta charset="utf-8"><title>H1推進波pips集計</title>',
             '<style>body{font-family:Meiryo,sans-serif;margin:32px;color:#182334}table{border-collapse:collapse;margin:16px 0}th,td{border:1px solid #ccd4df;padding:6px 12px;text-align:right}th{background:#eef2f7}td:first-child{text-align:left}summary{cursor:pointer}p{max-width:1000px}</style>',
             '<h1>H1推進波の区間pips集計</h1>',
             '<p>対象は第1・第3・第5波の各区間です。推進波全体（0→5）の値幅ではありません。単位は元の通貨ペアのpips、日時は保存されたサーバー時刻です。</p>',
             '<p>後続の非補完ポイントが、直前の推進区間の終点を起点としていることを価格差で確認した観測標本です。将来の再描画・再分類がない最終波動の全数統計ではありません。アラートの有無では絞っていません。</p>',
             f'<p>同じ波の反復保存は1件にまとめます。起点時刻が保存されていないため、同一起点価格で複数の終点・波番号が確認された候補は識別曖昧として除外します。補完点は終了確認に使わず、補正点・欠損・{result["maxObservationGapSeconds"]}秒超の観測途切れで候補を打ち切ります。小標本や欠損による偏りがあるため、この分布からエントリー閾値を決定する用途には不足があります。</p>',
             f'<p>入力観測 {result["capturedRows"]:,} 行／採用区間 {result["confirmedLegs"]:,} 件。分析設定別に分離しています。P75/P90は昇順データの位置を線形補間した分位点です。</p>']
    parts.append('<h2>データ所在の調査</h2><table><tr><th>DB</th><th>対象期間・状態</th></tr>')
    for item in audit:
        description = item.get("error", " / ".join(f'{r["mode"]} {r["start"]}〜{r["end"]} ({r["pairs"]}ペア)' for r in item.get("coverage", [])) or "観測テーブルなし")
        if item.get("hasPipsColumn") is False:
            description += "：ポイント間pips列なし（今回未集計）"
        parts.append(f'<tr><td>{escape(item["database"])}</td><td>{escape(description)}</td></tr>')
    parts.append('</table>')
    parts.append('<h2>除外・観測状態</h2><p>Rowsで終わる項目は観測行数、それ以外は候補の処理件数です。母数が異なるため合算しません。</p><table><tr><th>区分</th><th>件数</th></tr>')
    for reason, count in result["exclusions"].items():
        parts.append(f'<tr><td>{escape(reason)}</td><td>{count:,}</td></tr>')
    parts.append('</table>')
    for group in result["cohorts"]:
        identifier = group["id"]
        coverage = [r for r in result["coverage"] if r["cohort"] == identifier]
        parts.append(f'<h2>{identifier}：{escape(group["analysisVersion"])} / {group["analysisHash"][:12]}</h2><p>{min(r["start"] for r in coverage)}〜{max(r["end"] for r in coverage)}（ペアごとの実収録期間はsummary.jsonに記録）</p>')
        for wave in (0, 1, 3, 5):
            label = "第1・第3・第5波 合算" if wave == 0 else f"第{wave}波"
            parts.append(f'<h3>{label}（上昇・下降合算）</h3><table><tr><th>通貨ペア</th><th>件数</th><th>平均</th><th>中央値</th><th>P75</th><th>P90</th><th>最大</th></tr>')
            for row in result["summary"]:
                if row["cohort"] != identifier or row["wave"] != wave or row["direction"] != "ALL":
                    continue
                cells = [escape(row["symbol"]), str(row["count"])] + ["—" if row[k] is None else f'{row[k]:.1f}' for k in ("mean", "median", "p75", "p90", "maximum")]
                parts.append('<tr>' + ''.join('<td>' + c + '</td>' for c in cells) + '</tr>')
            parts.append('</table>')
    parts.append('<p>上昇／下降別はsummary.jsonとSQLiteのsummary表、個別明細はlegs表、再検証用の保存時点データはobservations表にあります。JPY換算・推進波全体・エントリー後の伸びは今回の対象外です。</p></html>')
    path.write_text(''.join(parts), encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--max-gap-seconds", type=int, default=600)
    args = parser.parse_args()
    if args.max_gap_seconds <= 0:
        parser.error("--max-gap-seconds must be positive")
    make_report(args.source, args.output, args.max_gap_seconds)
