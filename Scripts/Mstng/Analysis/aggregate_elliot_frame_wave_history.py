"""Append period-filtered H4 statistics to a verified ELFW tracking Run.

Keep full-period identities, first completions and classifications. Additional
aggregates only narrow the original adoptions; published data is never replaced.
"""
import argparse
import json
from pathlib import Path
import time

from aggregate_elliot_wave_history import parse_time
from elliot_frame_wave_database import connect_database,digest,insert
from import_elliot_wave_history import canonical
from persist_elliot_frame_wave_history import initial_aggregations,statistic_groups
from study_elliot_subwaves import intersects
from study_h4_from_saved_points import file_hash
from verify_elliot_asof_probe import require

POLICY = 'FRAME_PERIOD_AGGREGATION_V1'
STAT_FIELDS = ('sample_count','mean','median','p25','p75','p90','minimum','maximum')


def implementation():
    names = (Path(__file__).name,'persist_elliot_frame_wave_history.py','elliot_frame_wave_database.py',
             'elliot_frame_wave_history_schema.sql','aggregate_elliot_wave_history.py',
             'import_elliot_wave_history.py','study_elliot_subwaves.py','study_h4_from_saved_points.py',
             'verify_elliot_asof_probe.py')
    return {name:file_hash(Path(__file__).with_name(name)) for name in names}


def statistics(records,sample_type):
    return [dict(group=group,**values) for group,values in statistic_groups(records,sample_type)]


def stored_statistics(connection,aggregation_id):
    return [dict(group=json.loads(row['group_json']),**{key:row[key] for key in STAT_FIELDS})
            for row in connection.execute('SELECT * FROM frame_statistics WHERE aggregation_run_id=? ORDER BY id',(aggregation_id,))]


def load_base(connection,aggregation):
    """Validate the immutable adoption records and their first-completion/gap evidence."""
    require(aggregation['status']=='READY','initial aggregate is not READY')
    sample_type,run_id = aggregation['sample_type'],aggregation['run_id']
    parent = sample_type=='PARENT_CONTINUOUS'
    kind = 'PARENT' if parent else 'SUBWAVE'
    gaps = [json.loads(row[0]) for row in connection.execute(
        'SELECT detail_json FROM frame_gaps WHERE run_id=? AND kind=? ORDER BY ordinal',(run_id,kind))]
    rows = [dict(row) for row in connection.execute(
        'SELECT * FROM frame_aggregation_items WHERE aggregation_run_id=? ORDER BY ordinal',(aggregation['id'],))]
    members = [dict(row) for row in connection.execute(
        'SELECT m.* FROM frame_shape_members m JOIN frame_aggregation_items i ON i.id=m.aggregation_item_id '
        'WHERE i.aggregation_run_id=? ORDER BY m.id',(aggregation['id'],))]
    for ordinal,row in enumerate(rows):
        require(row['run_id']==run_id and row['ordinal']==ordinal,'initial item Run/order differs')
        detail = json.loads(row['detail_json'])
        require(row['disposition']==detail['disposition'] and row['exclusion_reasons_json']==canonical(detail['exclusion_reasons']),
                'initial adoption columns differ')
        require((row['disposition']=='ADOPTED')==(not bool(detail['exclusion_reasons'])),'initial adoption/reasons differ')
        first = detail['first_completion']
        if first is None:
            require(row['first_completion_id'] is None and row['disposition']=='EXCLUDED','missing first completion')
            evidence = []
        else:
            stored = connection.execute('SELECT * FROM frame_first_completions WHERE id=? AND run_id=?',
                                        (row['first_completion_id'],run_id)).fetchone()
            require(stored is not None and stored['kind']==kind and stored['detail_json']==canonical(first),
                    'initial first-completion evidence differs')
            observed = first['observed_at'] if parent else first['anchor_time']
            evidence = [gap for gap in gaps if intersects(gap,int(first['values']['start_time']),observed)]
        require(row['gap_exposed']==int(bool(evidence)) and row['gap_evidence_json']==canonical(evidence),
                'initial gap evidence differs')
    expected = statistics([json.loads(row['detail_json']) for row in rows],sample_type)
    require(stored_statistics(connection,aggregation['id'])==expected and aggregation['summary_json']==canonical(expected),
            'initial statistics differ')
    return dict(aggregation=dict(aggregation),items=rows,members=members)


def select_item(item,sample_type,start,end,gap_filter):
    """Narrow adoptions without restarting tracking or reclassifying shape members."""
    detail = json.loads(item['detail_json'])
    reasons = list(detail['exclusion_reasons'])
    first = detail['first_completion']
    if first is not None:
        endpoint = int(first['values']['end_time'])
        observed = int(first['observed_at'] if sample_type=='PARENT_CONTINUOUS' else first['anchor_time'])
        if not start<=endpoint<end:
            reasons.append('END_OUTSIDE_AGGREGATION_PERIOD')
        if not start<=observed<end:
            reasons.append('COMPLETION_OUTSIDE_AGGREGATION_PERIOD')
    if gap_filter=='EXCLUDE' and item['gap_exposed']:
        reasons.append('GAP_EXPOSED_AGGREGATION_FILTER')
    detail['exclusion_reasons'] = reasons
    detail['disposition'] = 'EXCLUDED' if reasons else 'ADOPTED'
    values = {key:value for key,value in item.items() if key not in ('id','aggregation_run_id')}
    values.update(disposition=detail['disposition'],exclusion_reasons_json=canonical(reasons),detail_json=canonical(detail))
    return values


def verify_saved(connection,aggregation,expected_items,base):
    """Read back every new item, membership and statistic before publication/reuse."""
    rows = connection.execute('SELECT * FROM frame_aggregation_items WHERE aggregation_run_id=? ORDER BY ordinal',
                              (aggregation['id'],)).fetchall()
    require(len(rows)==len(expected_items),'additional item count differs')
    for row,expected,origin in zip(rows,expected_items,base['items']):
        actual = {key:row[key] for key in row.keys() if key not in ('id','aggregation_run_id')}
        require(actual==expected,'additional item differs')
        original_members = [{key:value for key,value in member.items() if key not in ('id','aggregation_item_id')}
                            for member in base['members'] if member['aggregation_item_id']==origin['id']]
        saved_members = [{key:member[key] for key in member.keys() if key not in ('id','aggregation_item_id')}
                         for member in connection.execute('SELECT * FROM frame_shape_members WHERE aggregation_item_id=? ORDER BY id',(row['id'],))]
        require(saved_members==original_members,'additional shape membership differs')
    expected_stats = statistics([json.loads(row['detail_json']) for row in expected_items],aggregation['sample_type'])
    require(stored_statistics(connection,aggregation['id'])==expected_stats
            and aggregation['summary_json']==canonical(expected_stats),'additional statistics differ')
    return expected_stats


def append_aggregations(connection,run_id,start,end,gap_filter):
    """Append all three sample types atomically; caller owns the transaction."""
    require(gap_filter in ('NONE','EXCLUDE'),'unsupported gap filter')
    run = connection.execute('SELECT * FROM frame_tracking_runs WHERE id=?',(run_id,)).fetchone()
    require(run is not None and run['status']=='READY' and run['verification_level']=='SOURCE_REPLAY','tracking Run is not verified READY')
    verification = json.loads(run['verification_json'])
    require(verification.get('status')=='OK' and verification.get('readback',{}).get('status')=='MATCH','tracking verification is missing')
    source = connection.execute('SELECT * FROM frame_sources WHERE id=?',(run['source_id'],)).fetchone()
    require(source['registration_status']=='READY' and source['period_start']<=start<end<=source['period_end_exclusive'],
            'aggregation period is outside source coverage')
    require(run['last_committed_sequence_no']==source['expected_observations'],'tracking is incomplete')
    originals = initial_aggregations(connection,run_id)
    bases = [load_base(connection,row) for row in originals]
    original_digest = digest(dict(run=dict(run),source=dict(source),bases=bases))
    code = implementation()
    results = []
    for base in bases:
        original = base['aggregation']
        sample_type = original['sample_type']
        parameters = json.loads(original['parameters_json'])
        parameters.update(period_start=start,period_end_exclusive=end,gap_filter=gap_filter,
            aggregation_policy=POLICY,base_aggregation_id=original['id'],base_content_hash=digest(base),
            tracking_run_hash=run['run_hash'],source_binding_hash=source['source_binding_hash'],implementation=code)
        selected = [select_item(row,sample_type,start,end,gap_filter) for row in base['items']]
        parameter_hash = digest(parameters)
        existing = connection.execute('SELECT * FROM frame_aggregation_runs WHERE run_id=? AND sample_type=? AND parameters_hash=?',
                                      (run_id,sample_type,parameter_hash)).fetchone()
        reused = existing is not None
        if reused:
            require(existing['status']=='READY' and existing['parameters_json']==canonical(parameters)
                    and existing['period_start']==start and existing['period_end_exclusive']==end,'existing additional aggregate differs')
            aggregation_id = existing['id']
        else:
            aggregation_id = insert(connection,'frame_aggregation_runs',dict(run_id=run_id,sample_type=sample_type,
                parameters_hash=parameter_hash,parameters_json=canonical(parameters),period_start=start,period_end_exclusive=end,status='BUILDING'))
            for values,origin in zip(selected,base['items']):
                item_id = insert(connection,'frame_aggregation_items',dict(values,aggregation_run_id=aggregation_id))
                for member in base['members']:
                    if member['aggregation_item_id']==origin['id']:
                        copy = {key:value for key,value in member.items() if key not in ('id','aggregation_item_id')}
                        insert(connection,'frame_shape_members',dict(copy,aggregation_item_id=item_id))
            summary = statistics([json.loads(row['detail_json']) for row in selected],sample_type)
            for row in summary:
                insert(connection,'frame_statistics',dict(aggregation_run_id=aggregation_id,group_json=canonical(row['group']),
                    **{key:row[key] for key in STAT_FIELDS}))
            connection.execute('UPDATE frame_aggregation_runs SET summary_json=? WHERE id=?',(canonical(summary),aggregation_id))
        aggregation = connection.execute('SELECT * FROM frame_aggregation_runs WHERE id=?',(aggregation_id,)).fetchone()
        summary = verify_saved(connection,aggregation,selected,base)
        if not reused:
            connection.execute("UPDATE frame_aggregation_runs SET status='READY' WHERE id=?",(aggregation_id,))
        results.append(dict(sample_type=sample_type,aggregation_id=aggregation_id,base_aggregation_id=original['id'],
            parameters_hash=parameter_hash,reused=reused,items=len(selected),adopted=summary[0]['sample_count'],statistics=summary))
    after = dict(run=dict(connection.execute('SELECT * FROM frame_tracking_runs WHERE id=?',(run_id,)).fetchone()),
                 source=dict(connection.execute('SELECT * FROM frame_sources WHERE id=?',(run['source_id'],)).fetchone()),
                 bases=[load_base(connection,row) for row in initial_aggregations(connection,run_id)])
    require(digest(after)==original_digest,'original tracking metadata or initial aggregates changed')
    for table in ('frame_aggregation_runs','frame_aggregation_items','frame_shape_members','frame_statistics'):
        require(not connection.execute(f'PRAGMA foreign_key_check({table})').fetchall(),'additional aggregate foreign key failure')
    return dict(status='OK',verification_level='INTERNAL',tracking_verification_level='SOURCE_REPLAY',
        symbol=source['symbol'],run_id=run_id,period_start=start,period_end_exclusive=end,gap_filter=gap_filter,
        original_aggregates_unchanged=True,original_content_hash=original_digest,implementation=code,aggregations=results)


def run_aggregation(database,run_id,start,end,gap_filter='NONE'):
    started = time.perf_counter()
    database = Path(database).resolve()
    require(database.is_file(),'existing frame database is required')
    connection = connect_database(database)
    try:
        connection.execute('BEGIN IMMEDIATE')
        with connection:
            report = append_aggregations(connection,run_id,start,end,gap_filter)
        return dict(report,database=str(database),database_bytes=database.stat().st_size,
                    elapsed_seconds=round(time.perf_counter()-started,3))
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--database',type=Path,required=True)
    parser.add_argument('--run-id',type=int,required=True)
    parser.add_argument('--start',default='2021-06-01')
    parser.add_argument('--end-exclusive',default='2026-10-01')
    parser.add_argument('--gap-filter',choices=('NONE','EXCLUDE'),default='NONE')
    parser.add_argument('--report',type=Path,required=True)
    args = parser.parse_args()
    require(not args.report.exists(),'choose a new report path')
    report = run_aggregation(args.database,args.run_id,parse_time(args.start),parse_time(args.end_exclusive),args.gap_filter)
    args.report.parent.mkdir(parents=True,exist_ok=True)
    args.report.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps({key:value for key,value in report.items() if key not in ('implementation','aggregations')},ensure_ascii=False,indent=2))
    print(json.dumps([{key:value for key,value in row.items() if key!='statistics'} for row in report['aggregations']],indent=2))


if __name__=='__main__':
    main()
