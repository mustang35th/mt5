"""Publish comparable H1 pips from 28 verified histories, without writing source DBs.

Reuse the original parent V2/V3 decisions and the subwave V3 classification
cutoff. Narrow only the endpoint/completion window. CSV and Markdown share one
validated row set; source hashes, policies, periods and verification are retained.
"""
import argparse
from collections import Counter
from contextlib import closing
import copy
import csv
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
import hashlib
import io
import json
from pathlib import Path
import sqlite3

import aggregate_elliot_wave_history_v2 as parent_v2
import aggregate_elliot_wave_history_v3 as parent_v3
from aggregate_elliot_wave_history import summarize as summarize_parent, month_names
import aggregate_elliot_subwave_history as subwave
from study_elliot_subwaves import POLICY, summarize

SYMBOLS = ('USDJPY','EURUSD','GBPJPY','EURJPY','AUDJPY','NZDJPY','CADJPY','CHFJPY',
           'GBPUSD','AUDUSD','NZDUSD','USDCHF','EURGBP','GBPAUD','GBPCHF','EURAUD',
           'EURCHF','AUDNZD','USDCAD','EURCAD','GBPCAD','AUDCAD','NZDCAD','CADCHF',
           'EURNZD','GBPNZD','AUDCHF','NZDCHF')
FOUR = ('NZDCAD','CADCHF','EURNZD','NZDCHF')
LABELS = ('i','iii','v','CHANGED')
PERIOD_REASONS = ('END_OUTSIDE_PERIOD','COMPLETION_OUTSIDE_PERIOD')


def timestamp(value):
    return int(datetime.fromisoformat(value).replace(tzinfo=timezone.utc).timestamp())


START, END = timestamp('2021-06-01'), timestamp('2026-10-01')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def connect(path):
    connection = sqlite3.connect(path.resolve().as_uri()+'?mode=ro', uri=True)
    connection.row_factory = sqlite3.Row
    connection.execute('PRAGMA query_only=ON')
    return connection


def load(path, hashes):
    data = path.read_bytes()
    hashes[str(path)] = hashlib.sha256(data).hexdigest()
    return json.loads(data)


def sources(root, symbol):
    """Resolve explicit research layouts; never choose a newest file heuristically."""
    output = root/'output'
    if symbol in SYMBOLS[:3]:
        parent = output/'elliot-parent-history-3pairs-20210101-20260930'/symbol
        sub = output/'elliot-subwave-history-3pairs-20210101-20260930'/symbol
        return parent/'aggregation-v2-result.json', sub/'full-result.json', parent/'elliot-wave-history.sqlite', sub/'elliot-subwave-history.sqlite'
    group = 'gmo15' if symbol in SYMBOLS[3:18] else 'nongmo10'
    base = output/f'elliot-wave-history-{group}-20210101-20260930'/symbol
    parent = base/('parent' if symbol == 'EURJPY' else 'parent-v3')
    sub = base/'subwaves'
    if symbol in FOUR:
        return base/'period-aggregation/common-parent.json', base/'period-aggregation/common-subwave.json', parent/'elliot-wave-history.sqlite', sub/'elliot-subwave-history.sqlite'
    name = 'aggregate-result.json' if symbol == 'AUDJPY' else 'full-result.json'
    return parent/name, sub/'full-result.json', parent/'elliot-wave-history.sqlite', sub/'elliot-subwave-history.sqlite'


def project_subwave(saved, start, end):
    """Reapply only period reasons, preserving geometry, identity and gap decisions."""
    config = copy.deepcopy(saved['parameters'])
    require(config['period_start'] <= start < end <= config['period_end_exclusive'], 'Subwave window outside source')
    require(config['policy_version'] == POLICY, 'Unsupported subwave policy')
    config.update(period_start=start, period_end_exclusive=end)
    result = copy.deepcopy(saved['tracking_result'])
    for name in ('records','shape_records'):
        for item in result[name]:
            reasons = [reason for reason in item['exclusion_reasons'] if reason not in PERIOD_REASONS]
            gap_reason = 'GAP_BEFORE_COMPLETION' in reasons
            if name == 'records' and gap_reason:
                reasons.remove('GAP_BEFORE_COMPLETION')
            first = item['first_completion']
            if first is not None:
                if not start <= first['values']['end_time'] < end:
                    reasons.append(PERIOD_REASONS[0])
                if not start <= first['anchor_time'] < end:
                    reasons.append(PERIOD_REASONS[1])
            if name == 'records' and gap_reason:
                reasons.append('GAP_BEFORE_COMPLETION')
            item.update(exclusion_reasons=reasons, disposition='EXCLUDED' if reasons else 'ADOPTED')
    adopted = [item for item in result['records'] if item['disposition']=='ADOPTED']
    shapes = [item for item in result['shape_records'] if item['disposition']=='ADOPTED']
    result.update(tracking_summary=summarize(adopted), shape_summary=summarize(shapes,LABELS),
        reason_counts=dict(Counter(reason for item in result['records'] for reason in item['exclusion_reasons'])),
        shape_reason_counts=dict(Counter(reason for item in result['shape_records'] for reason in item['exclusion_reasons'])))
    # Do not expose stale all-period reference summaries as projected statistics.
    result = {key:result[key] for key in ('policy','records','shape_records','tracking_summary',
        'shape_summary','reason_counts','shape_reason_counts','classification_cutoff')}
    return dict(parameters=config, summary=subwave.build_summary(result,config), tracking_result=result)


def project_parent(saved,start,end):
    """Apply the original primary-reason precedence to frozen completion evidence."""
    config=saved['parameters']
    require(config['period_start'] <= start < end <= config['period_end_exclusive'],'Parent window outside source')
    records={item['key']:copy.deepcopy(item) for item in saved['adopted_waves']}
    for items in saved['reference_waves'].values():
        records.update({item['key']:copy.deepcopy(item) for item in items})
    dispositions=copy.deepcopy(saved['dispositions'])
    adopted,references=[],{}
    additional=0
    for brief in dispositions:
        item=records.get(brief['key'])
        reasons=[]
        if item is None:
            require('NEVER_COMPLETE' in brief['matching_reasons'],'Missing completed parent')
            reasons.append('NEVER_COMPLETE')
        else:
            kind=item['first_completion_kind']
            if kind in ('BASELINE_COMPLETE','COMPLETE_AFTER_GAP'):
                reasons.append(kind)
            if not start <= int(item['first_values']['end_time']) < end:
                reasons.append(PERIOD_REASONS[0])
            if not start <= item['first_completion_at'] < end:
                reasons.append(PERIOD_REASONS[1])
        if brief['linked_candidate']:
            reasons.append('WAVE_NUMBER_LINK_CANDIDATE')
        disposition=reasons[0] if reasons else 'ADOPTED'
        if item is not None and item['gap_evidence']:
            reasons.append('GAP_BEFORE_FIRST_COMPLETION')
            if disposition=='ADOPTED':
                disposition='COMPLETE_AFTER_GAP'
                additional+=1
        brief.update(reason=disposition,matching_reasons=reasons)
        if item is not None:
            item['disposition']=disposition
            if disposition=='ADOPTED':
                adopted.append(item)
            else:
                references.setdefault(disposition,[]).append(item)
    adopted.sort(key=lambda item:(item['first_completion_at'],item['key']))
    quality=copy.deepcopy(saved['quality'])
    quality['additional_gap_exclusions']=additional
    return dict(adopted_waves=adopted,reference_waves=references,dispositions=dispositions,quality=quality,
        disposition_counts=dict(Counter(item['reason'] for item in dispositions)),
        summary=dict(overall=summarize_parent(adopted),
            by_wave={str(wave):summarize_parent([item for item in adopted if item['wave']==wave]) for wave in (1,3,5)},
            by_wave_direction={f'{wave}_{direction}':summarize_parent([item for item in adopted if item['wave']==wave and item['direction']==direction])
                               for wave in (1,3,5) for direction in ('UP','DOWN')},
            by_end_month={month:summarize_parent([item for item in adopted if item['first_end_time'].startswith(month)]) for month in month_names(start,end)}),
        reference_summary={reason:dict(total_count=len(items),endpoint_in_period=summarize_parent(
            [item for item in items if start <= int(item['first_values']['end_time']) < end])) for reason,items in references.items()})


def percentile(values, fraction):
    position = Decimal(len(values)-1)*fraction
    lower = int(position)
    return values[lower]+(values[min(lower+1,len(values)-1)]-values[lower])*(position-lower)


def exact_stats(items, parent):
    """Recalculate from decimal endpoint prices, not rounded reported pips."""
    values=[]
    for item in items:
        source = item['first_values'] if parent else item['first_completion']['values']
        pip = Decimal(str(source['pip_size']))
        require(pip > 0, 'Nonpositive pip size')
        value=abs(Decimal(str(source['end_price']))-Decimal(str(source['start_price'])))/pip
        require(abs(value-Decimal(str(source['pips']))) < Decimal('1e-8'), 'Price/pips mismatch')
        values.append(value)
    values.sort()
    if not values:
        return dict(count=0,median=None,mean=None,p75=None,p90=None)
    return dict(count=len(values),mean=sum(values)/len(values),median=percentile(values,Decimal('.5')),
                p75=percentile(values,Decimal('.75')),p90=percentile(values,Decimal('.9')))


def display(value):
    if value is None:
        return ''
    return str(Decimal(str(value)).quantize(Decimal('.000000001'),rounding=ROUND_HALF_UP)
               .quantize(Decimal('.1'),rounding=ROUND_HALF_UP))


def statistics_row(symbol, period, kind, label, parent_number, items, stored, policy, gap='MAIN'):
    parent = kind == 'PARENT'
    exact = exact_stats(items,parent)
    require(exact['count']==stored['count'], 'Count differs: '+symbol+period+label)
    for key in ('median','mean','p75','p90'):
        actual=stored[key]
        if exact[key] is None:
            require(actual is None,'Empty sample must be blank')
        else:
            require(abs(exact[key]-Decimal(str(actual))) < Decimal('1e-8'), 'Statistic differs: '+symbol+period+label+key)
            require(display(exact[key])==display(actual),'Displayed statistic differs')
    return dict(symbol=symbol,period=period,kind=kind,wave=label,parent_number=parent_number,
                sample=gap,count=exact['count'],**{key:display(exact[key]) for key in ('median','mean','p75','p90')},
                unit='NATIVE_PIPS',policy=policy)


def rows_for(symbol, period, parent, sub, policy):
    rows=[]
    parents=parent['adopted_waves']
    shapes=[item for item in sub['tracking_result']['shape_records'] if item['disposition']=='ADOPTED']
    for label in ('1','3','5'):
        rows.append(statistics_row(symbol,period,'PARENT',label,'',
            [item for item in parents if str(item['wave'])==label],parent['summary']['by_wave'][label]['first_pips'],policy))
    for label in LABELS:
        rows.append(statistics_row(symbol,period,'SUBWAVE',label,'ALL',
            [item for item in shapes if item['label']==label],sub['summary']['shape_summary']['by_label'][label]['pips'],POLICY))
        for number in (1,3,5,0):
            rows.append(statistics_row(symbol,period,'SUBWAVE',label,str(number),
                [item for item in shapes if item['label']==label and item['parent_number']==number],
                sub['summary']['shape_summary']['by_parent_label'][f'{number}:{label}']['pips'],POLICY))
    rows.append(statistics_row(symbol,period,'SUBWAVE','ALL','ALL',
        [item for item in shapes if not item['first_completion']['gap_evidence']],
        sub['summary']['shape_gap_free_summary']['overall']['pips'],POLICY,'GAP_FREE_REFERENCE'))
    return rows


def verify_source(connection, result, parent):
    table='wave_aggregation_runs' if parent else 'subwave_aggregation_runs'
    saved=connection.execute(f'SELECT * FROM {table} WHERE id=?',(result['aggregation_run_id'],)).fetchone()
    require(saved is not None and saved['status']=='READY','Missing READY source aggregation')
    expected=parent_v2.saved_summary(result) if parent else result['summary']
    require(json.loads(saved['summary_json'])==expected,'Source DB/JSON summary mismatch')
    require(json.loads(saved['parameters_json'])==result['parameters'],'Source parameters mismatch')
    if parent:
        briefs={item['key']:item for item in result['dispositions']}
        records={item['key']:item for item in result['adopted_waves']}
        for items in result['reference_waves'].values():
            records.update({item['key']:item for item in items})
        seen=set()
        for item in connection.execute('SELECT a.*,l.legacy_key FROM wave_aggregation_items a JOIN wave_legs l ON l.id=a.leg_id WHERE aggregation_run_id=?',
                                       (result['aggregation_run_id'],)):
            key=item['legacy_key']
            brief=briefs[key]
            detail=json.loads(item['exclusion_detail_json'])
            require(brief['reason']==item['disposition'] and brief['matching_reasons']==detail['matching_reasons'],'Parent saved decision differs')
            if key in records:
                record=records[key]
                require(record['gap_evidence']==detail['gap_evidence'],'Parent gap evidence differs')
                require(record['first_completion_kind']==item['first_completion_kind'],'Parent completion differs')
                event=connection.execute('SELECT o.anchor_time FROM wave_events e JOIN wave_observations o ON o.id=e.observation_id WHERE e.id=?',
                                         (item['first_completion_event_id'],)).fetchone()
                require(event[0]==record['first_completion_at'],'Parent completion time differs')
                for prefix,column in (('first','first_leg_observation_id'),('last','last_leg_observation_id')):
                    observation=connection.execute('SELECT * FROM wave_leg_observations WHERE id=?',(item[column],)).fetchone()
                    values=record[prefix+'_values']
                    for field in ('start_time','end_time','start_price','end_price','pip_size','pips'):
                        require(abs(Decimal(str(observation[field]))-Decimal(str(values[field])))<Decimal('1e-8'),'Parent saved price/time differs: '+field)
            else:
                require(item['first_completion_event_id'] is None,'Missing completed parent record')
            seen.add(key)
        require(seen==briefs.keys(),'Parent decision count differs')
    else:
        rows=connection.execute('SELECT detail_json FROM subwave_shape_items WHERE aggregation_run_id=?',
                                (result['aggregation_run_id'],))
        shapes={item['segment_id']:item for item in (json.loads(row[0]) for row in rows)}
        require(shapes=={item['segment_id']:item for item in result['tracking_result']['shape_records']},'Source shapes differ from DB')
        rows=connection.execute('SELECT detail_json FROM subwave_tracking_items WHERE aggregation_run_id=?',
                                (result['aggregation_run_id'],))
        records={item['key']:item for item in (json.loads(row[0]) for row in rows)}
        require(records=={item['key']:item for item in result['tracking_result']['records']},'Source tracking differs from DB')
    return dict(saved)


def reconcile_years(common, annual, completion=None):
    """No duplicate annual identity; omitted identities must straddle calendar years."""
    counts=[]
    for parent in (True,False):
        key='key' if parent else 'segment_id'
        def items(pair):
            if parent:
                return pair[0]['adopted_waves']
            return [row for row in pair[1]['tracking_result']['shape_records'] if row['disposition']=='ADOPTED']
        all_items={row[key]:row for row in items(common)}
        seen=set()
        for pair in annual:
            for row in items(pair):
                require(row[key] not in seen and all_items.get(row[key])==row,'Annual duplicate or changed sample')
                seen.add(row[key])
        missing=all_items.keys()-seen
        for identity in missing:
            row=all_items[identity]
            endpoint=int(row['first_values']['end_time']) if parent else row['first_completion']['values']['end_time']
            completed=row['first_completion_at'] if parent else row['first_completion']['anchor_time']
            require(datetime.fromtimestamp(endpoint,timezone.utc).year!=datetime.fromtimestamp(completed,timezone.utc).year,
                    'Unexplained annual omission')
        counts.append(len(missing))
    return counts


def build_pair(root,symbol,hashes,output):
    parent_path,sub_path,parent_db,sub_db=sources(root,symbol)
    parent=load(parent_path,hashes)
    sub=load(sub_path,hashes)
    policy=parent['parameters']['policy_version']
    require(policy in (parent_v2.POLICY_VERSION,parent_v3.POLICY_VERSION),'Unsupported parent policy')
    module=parent_v3 if policy==parent_v3.POLICY_VERSION else parent_v2
    all_rows=[]
    annual=[]
    with closing(connect(parent_db)) as db, closing(connect(sub_db)) as sdb:
        saved=verify_source(db,parent,True)
        sub_saved=verify_source(sdb,sub,False)
        run,collection,config=module.parameters(db,parent['tracking_run_id'],START,END)
        cohort=json.loads(collection['cohort_json'])
        require(cohort['symbol']==symbol and cohort['tester_period']=='16385','Unexpected symbol/timeframe')
        require(cohort['model_label']=='M1_OHLC' and cohort['wave_limit']=='5'
                and cohort['max_bars']=='200000','Unexpected collection settings')
        rebuilt=project_parent(parent,parent['parameters']['period_start'],parent['parameters']['period_end_exclusive'])
        require(parent_v2.saved_summary(rebuilt)==parent_v2.saved_summary(parent),'Parent source replay of decisions differs')
        require(rebuilt['adopted_waves']==parent['adopted_waves'],'Parent adopted details differ')
        for period,start,end in [('COMMON',START,END)]+[(str(year),max(START,timestamp(f'{year}-01-01')),
                min(END,timestamp(f'{year+1}-01-01'))) for year in range(2021,2027)]:
            p=project_parent(parent,start,end)
            s=project_subwave(sub,start,end)
            if symbol in FOUR:
                base=parent_path.parent
                prefix='common' if period=='COMMON' else period
                expected_p=load(base/(prefix+'-parent.json'),hashes)
                expected_s=load(base/(prefix+'-subwave.json'),hashes)
                require(parent_v2.saved_summary(p)==parent_v2.saved_summary(expected_p),'Four-pair parent regression differs')
                require(s['summary']==expected_s['summary'],'Four-pair subwave summary regression differs')
                for key in ('shape_records','records'):
                    require(s['tracking_result'][key]==expected_s['tracking_result'][key],'Four-pair detail regression differs')
            all_rows.extend(rows_for(symbol,period,p,s,policy))
            if period=='COMMON':
                common=(p,s)
            else:
                annual.append((p,s))
        observation_rows=[dict(row) for row in db.execute('SELECT source_status,validation_status,count(*) AS count '
            'FROM wave_observations WHERE collection_id=? AND anchor_time>=? AND anchor_time<? '
            'GROUP BY source_status,validation_status',(collection['id'],START,END))]
    carry=reconcile_years(common,annual)
    p,s=common
    quality=dict(symbol=symbol,period='COMMON',observations=sum(row['count'] for row in observation_rows),
        valid=sum(row['count'] for row in observation_rows if row['validation_status']=='OK'),
        analysis_failed=sum(row['count'] for row in observation_rows if row['source_status']=='ANALYSIS_FAILED'),
        target_missed=sum(row['count'] for row in observation_rows if row['source_status']=='TARGET_MISSED'),
        parent_count=p['summary']['overall']['count'],subwave_count=s['summary']['shape_summary']['overall']['count'],
        subwave_gap_affected=s['summary']['gap_affected_shape_count'],parent_year_carry=carry[0],subwave_year_carry=carry[1],
        parent_policy=policy,subwave_policy=POLICY)
    exclusions=[dict(symbol=symbol,kind='PARENT',reason=reason,count=count,basis='FULL_TRACKING_PRIMARY_DISPOSITION')
                for reason,count in p['disposition_counts'].items()]
    exclusions.extend(dict(symbol=symbol,kind='SUBWAVE',reason=reason,count=count,basis='SHAPE_REASONS_OVERLAP')
                      for reason,count in s['summary']['shape_reason_counts'].items())
    provenance=dict(symbol=symbol,cohort=cohort,parent_database=str(parent_db.relative_to(root)),
        subwave_database=str(sub_db.relative_to(root)),parent_source=str(parent_path.relative_to(root)),
        subwave_source=str(sub_path.relative_to(root)),parent_aggregation_id=saved['id'],subwave_aggregation_id=sub_saved['id'],
        parent_policy=policy,subwave_policy=POLICY,parent_parameters=parent['parameters'],subwave_parameters=sub['parameters'],
        projection_period=[START,END],verification='READ_ONLY_DB_DECISIONS_AND_DECIMAL_PRICE_STATISTICS')
    output.mkdir(parents=True,exist_ok=True)
    (output/(symbol+'.json')).write_text(json.dumps(dict(provenance=provenance,quality=quality,rows=all_rows,
        exclusions=exclusions),ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    return all_rows,quality,exclusions,provenance


def csv_text(rows):
    require(bool(rows),'Empty output table')
    stream=io.StringIO(newline='')
    writer=csv.DictWriter(stream,fieldnames=list(rows[0]))
    writer.writeheader()
    writer.writerows(rows)
    text=stream.getvalue()
    decoded=list(csv.DictReader(io.StringIO(text)))
    require(decoded==[{key:str(value) for key,value in row.items()} for row in rows],'CSV roundtrip differs')
    return text


def markdown_table(headers,rows):
    return ['| '+' | '.join(headers)+' |','| '+' | '.join(['---']*len(headers))+' |',
            *['| '+' | '.join(map(str,row))+' |' for row in rows],'']


def publish(root,destination,rows,qualities,exclusions,provenance,hashes):
    common=[row for row in rows if row['period']=='COMMON' and row['parent_number'] in ('','ALL') and row['sample']=='MAIN']
    parent_groups=[row for row in rows if row['parent_number'] not in ('','ALL')]
    annual=[row for row in rows if row['period']!='COMMON' and row['parent_number'] in ('','ALL') and row['sample']=='MAIN']
    gap_free=[row for row in rows if row['sample']=='GAP_FREE_REFERENCE']
    documents={'details.csv':csv_text(common),'annual.csv':csv_text(annual),
               'subwaves-by-parent.csv':csv_text(parent_groups),'gap-free-reference.csv':csv_text(gap_free),
               'quality.csv':csv_text(qualities),'exclusions.csv':csv_text(exclusions)}
    lines=['# H1値幅一覧：28通貨ペア', '', '対象：2021-06-01以上〜2026-10-01未満（64か月・MT5サーバー時刻）。', '',
        '値幅は採用対象の初回完了時点。単位は各通貨ペア本来のpips（JPY換算ではない）。上昇・下降を合算する。価格ソースはOANDA MT5。GMO対象という区分はGMO価格を意味しない。', '',
        '## 中央値（件数）', '',
        '親波と副次波は別の標本。副次波は親番号を合算した形状単位で、波番号変更CHANGEDを別枠にする。', '']
    lookup={(row['symbol'],row['kind'],row['wave']):row for row in common}
    overview=[]
    for symbol in SYMBOLS:
        values=[symbol]
        for kind,label in [('PARENT',label) for label in ('1','3','5')]+[('SUBWAVE',label) for label in LABELS]:
            item=lookup[(symbol,kind,label)]
            values.append((item['median'] or '—')+' ('+str(item['count'])+')')
        overview.append(values)
    lines+=markdown_table(['通貨ペア','親1波','親3波','親5波','副i','副iii','副v','CHANGED'],overview)
    lines+=['## 集計条件と比較上の扱い', '',
        '- 全69か月の追跡と最終分類時点を保持し、終点・完了観測の両方が64か月内の標本を選択。境界で値幅を分割しない。',
        '- 親波はUSDJPY・EURUSD・GBPJPY・EURJPYがV2、残り24ペアがV3。V3は同内容の確定／未確定候補の識別を追加した版。既存の採用ルールを変更せず、全ペアをV3で再追跡した結果とは区別する。',
        '- 副次波は全ペアV3。CHANGEDには副次波番号や親キーの変化を含む。親番号が複数にまたがる形状はparent_number=0として保持し、1・3・5へ重複配分しない。',
        '- 副次波の主集計には欠測影響のある形状も採用され得る。欠測影響なしの参考値を別CSVに保存。親波と欠測除外基準は同一ではない。',
        '- 年別は2021年6〜12月、2022〜2025年通年、2026年1〜9月。終点と完了観測が年をまたぐ標本は年別には含めず、本集計との差を品質表に記録。',
        '- 中央値=P50。P75・P90は(n−1)×割合の線形補間、表示は小数第1位に四捨五入。0件の統計は空欄（表では—）。',
        '- 今回はDB読み取り専用の派生集計。元観測・69か月集計・4ペアの既存64か月集計を保持。新たな独立短期テストは行っていない。', '',
        '## 詳細ファイル', '',
        '- [波動別詳細](details.csv)：親1・3・5、副i・iii・v・CHANGEDの件数・中央値・平均・P75・P90。',
        '- [年別詳細](annual.csv)：同じ分類で2021〜2026年を分離。',
        '- [親番号別の副次波](subwaves-by-parent.csv)：共通期間と年別。親1・3・5・複数親番号(0)を分離。',
        '- [欠測影響なしの副次波参考値](gap-free-reference.csv)：i・iii・v・CHANGEDを合算。',
        '- [品質・年またぎ](quality.csv)、[採用除外理由](exclusions.csv)、[元データ・採用ルール](provenance.json)。', '',
        '## 観測品質', '',
        '遅延超過は観測件数であり、欠測区間数・除外波動数とは異なる。除外CSVの親波は全追跡キーの主判定（ADOPTEDを含む）、副次波の理由は重複あり。', '']
    lines+=markdown_table(['通貨ペア','観測','分析失敗','遅延超過','親波採用','副次波採用','副の欠測影響','親の年またぎ','副の年またぎ'],[
        [q[key] for key in ('symbol','observations','analysis_failed','target_missed','parent_count','subwave_count','subwave_gap_affected','parent_year_carry','subwave_year_carry')] for q in qualities])
    for kind,title in (('PARENT','親波の詳細'),('SUBWAVE','副次波の詳細')):
        lines+=['## '+title,'']
        lines+=markdown_table(['通貨ペア','波動','件数','中央値','平均','P75','P90'],[
            [r[key] or '—' for key in ('symbol','wave','count','median','mean','p75','p90')] for r in common if r['kind']==kind])
    lines+=['## 検証', '',
        f'- {len(SYMBOLS)}ペア・{len(rows)}区分を波動始点／終点の価格からDecimalで再計算し、件数・統計値・表示丸めを照合。',
        '- 親波は保存DBの採否・欠測証拠・完了時刻・始終点価格とJSONを照合。副次波はDBの形状・追跡明細・要約をJSONと照合してから期間を変更。',
        '- 既存4ペアの本集計・年別結果と、派生集計の採否明細・要約の一致を確認。全28ペアで年別の重複なし・本集計との明細一致・年またぎ差分を照合。',
        '- CSVを読み戻して列・値を照合。入力JSONハッシュ不変を確認。元DBはmode=roとquery_onlyで参照。', '']
    documents['README.md']='\n'.join(lines).rstrip()+'\n'
    documents['provenance.json']=json.dumps(dict(period_start='2021-06-01',period_end_exclusive='2026-10-01',
        timeframe='H1',unit='NATIVE_PIPS',sources=provenance),ensure_ascii=False,indent=2)+'\n'
    for path,digest in hashes.items():
        require(hashlib.sha256(Path(path).read_bytes()).hexdigest()==digest,'Input changed during report: '+path)
    verification=dict(status='VERIFIED',symbols=list(SYMBOLS),groups=len(rows),
        regression_symbols=list(FOUR),regression_windows=7,input_sha256={str(Path(k).relative_to(root)):v for k,v in hashes.items()},
        outputs_sha256={name:hashlib.sha256(text.encode('utf-8-sig' if name.endswith('.csv') else 'utf-8')).hexdigest() for name,text in documents.items()})
    destination.mkdir(parents=True,exist_ok=True)
    for name,text in documents.items():
        (destination/name).write_text(text,encoding='utf-8-sig' if name.endswith('.csv') else 'utf-8',newline='')
    for name,digest in verification['outputs_sha256'].items():
        require(hashlib.sha256((destination/name).read_bytes()).hexdigest()==digest,'Export differs')
    (destination/'verification.json').write_text(json.dumps(verification,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[3])
    parser.add_argument('--destination',type=Path)
    args=parser.parse_args()
    root=args.root.resolve()
    destination=args.destination or root/'Docs/Analysis/H1WavePips28Pairs20210601To20260930'
    output=root/'output/elliot-28pair-pips-20210601-20260930'
    output.mkdir(parents=True,exist_ok=True)
    hashes={}
    rows,qualities,exclusions,provenance=[],[],[],[]
    state=dict(status='RUNNING',completed=[],active=None)
    try:
        for symbol in SYMBOLS:
            state['active']=symbol
            (output/'progress.json').write_text(json.dumps(state,indent=2)+'\n',encoding='utf-8')
            print('Processing '+symbol,flush=True)
            pair_rows,quality,pair_exclusions,source=build_pair(root,symbol,hashes,output)
            rows.extend(pair_rows)
            qualities.append(quality)
            exclusions.extend(pair_exclusions)
            provenance.append(source)
            state['completed'].append(symbol)
        publish(root,destination,rows,qualities,exclusions,provenance,hashes)
        state.update(status='VERIFIED',active=None,groups=len(rows),destination=str(destination))
        print(json.dumps(state),flush=True)
    except BaseException as error:
        state.update(status='FAILED',error=repr(error))
        raise
    finally:
        (output/'progress.json').write_text(json.dumps(state,indent=2)+'\n',encoding='utf-8')


if __name__=='__main__':
    main()
