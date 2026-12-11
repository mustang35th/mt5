"""Persist verified H4 evidence in ELFW and reproduce it from the derived database.

Import is resumable at committed observations. READY publication is atomic and
requires source-price replay, relational readback and decimal statistics checks.
Source payloads and existing H1 databases are never modified or copied wholesale.
"""
import argparse
from collections import defaultdict
from decimal import Decimal
import json
from pathlib import Path
import time

from aggregate_elliot_wave_history import server_time
from elliot_frame_wave_database import connect_database,decimal_text,digest,insert,SCHEMA
from elliot_wave_identity_database import connect_database as connect_source
from import_elliot_wave_history import canonical
from replay_elliot_frame_wave_history import load_bundle,snapshots,source_registration,replay,OBSERVATION_FIELDS
from study_elliot_subwaves import intersects
from study_h4_from_saved_points import file_hash
from verify_elliot_asof_probe import require

SAMPLES = {'PARENT_CONTINUOUS':('parents','records'),
           'SUBWAVE_SHAPE':('subwaves','shape_records'),'SUBWAVE_CONTINUOUS':('subwaves','records')}
PRICE_FIELDS = ('start_price','end_price','pip_size','pips')


def implementation():
    names = ('persist_elliot_frame_wave_history.py','replay_elliot_frame_wave_history.py',
             'elliot_frame_wave_database.py',SCHEMA.name,'study_h4_from_saved_points.py',
             'track_elliot_wave_history.py','study_elliot_subwaves.py','resolve_elliot_wave_candidates.py',
             'import_elliot_wave_history.py','verify_elliot_asof_probe.py','elliot_wave_identity_database.py')
    return {name:file_hash(Path(__file__).with_name(name)) for name in names}


def register_source(connection,source,observations,path):
    existing = connection.execute('SELECT * FROM frame_sources WHERE source_binding_hash=?',(source['source_binding_hash'],)).fetchone()
    if existing:
        require(all(existing[key]==value for key,value in source.items()),'registered source differs')
        registered = [{key:row[key] for key in OBSERVATION_FIELDS} for row in connection.execute(
            'SELECT * FROM frame_source_observations WHERE source_id=? ORDER BY sequence_no',(existing['id'],))]
        require(registered==observations and existing['registration_status']=='READY','registered observations differ')
        return existing['id']
    with connection:
        source_id = insert(connection,'frame_sources',dict(source,registration_status='BUILDING',path_hint=str(path)))
        for observation in observations:
            insert(connection,'frame_source_observations',dict(observation,source_id=source_id))
        connection.execute("UPDATE frame_sources SET registration_status='READY' WHERE id=?",(source_id,))
    return source_id


def register_keys(connection,run_id,result):
    """Register observed keys only; an unavailable parent is a nullable relationship."""
    parent = {event['key'] for event in result['parents']['events'] if event['key']}
    parent.update(row['key'] for row in result['parents']['records'])
    directory = Path(json.loads(connection.execute('SELECT artifacts_json FROM frame_tracking_runs WHERE id=?',(run_id,)).fetchone()[0])['directory'])
    subkeys = {}
    # AMBIGUOUS-only identities are present in evidence even without a tracker state.
    for saved in snapshots(directory/'observations.jsonl.gz'):
        parent.update(saved.get('resolutions',{}))
        for item in saved.get('subwave_candidates',[]):
            subkeys.setdefault(item['key'],item)
    parents = {}
    for key in sorted(parent):
        frame,direction,number,start = key.split(':')
        require(frame=='H4','foreign parent frame')
        parents[key] = insert(connection,'frame_parent_keys',dict(run_id=run_id,timeframe=16388,legacy_key=key,
            direction=direction,wave_number=int(number),start_time=int(start)))
    # Include identities represented only by ambiguous raw candidates.
    for key,item in sorted(subkeys.items()):
        parts = key.split(':')
        require(len(parts)==7 and parts[0]=='H4' and parts[4]=='sub','foreign subwave key')
        insert(connection,'frame_subwave_keys',dict(run_id=run_id,timeframe=16388,legacy_key=key,
            parent_key_text=item['parent_key'],parent_key_id=parents.get(item['parent_key']),parent_number=item['parent_number'],
            parent_start_time=int(parts[3]),direction=item['direction'],sub_label=item['label'],start_time=int(parts[6])))


def key_maps(connection,run_id):
    return {kind:{row['legacy_key']:row['id'] for row in connection.execute(f'SELECT * FROM frame_{kind}_keys WHERE run_id=?',(run_id,))}
            for kind in ('parent','subwave')}


def price_columns(item):
    return dict(start_time=int(item['start_time']),end_time=int(item['end_time']),
                **{key:decimal_text(item[key]) for key in PRICE_FIELDS})


def save_snapshot(connection,run,reference,saved,keys):
    run_id,source_id = run['id'],run['source_id']
    base = {key:value for key,value in saved.items() if key not in ('derived_legs','resolutions','subwave_candidates')}
    frame_id = insert(connection,'frame_observations',dict(run_id=run_id,source_id=source_id,observation_id=reference['id'],
        status=saved.get('status','OK'),frame_current_bar_time=saved.get('h4_current_bar'),base_json=canonical(base),snapshot_hash=digest(saved)))
    if saved.get('status')=='GAP':
        return
    used = set()
    for key,resolution in saved['resolutions'].items():
        key_id = keys['parent'][key]
        insert(connection,'frame_parent_resolutions',dict(run_id=run_id,frame_observation_id=frame_id,key_id=key_id,
            resolution_kind=resolution['resolution_kind'],resolution_json=canonical(resolution)))
        for group in resolution['groups']:
            for member in group['members']:
                ordinal = member['source_leg_row_no']
                require(ordinal not in used,'duplicate source interval')
                used.add(ordinal)
                leg = saved['derived_legs'][ordinal]
                insert(connection,'frame_parent_candidates',dict(run_id=run_id,frame_observation_id=frame_id,key_id=key_id,
                    source_interval_no=ordinal,**price_columns(leg),is_complete=int(group['candidate']['complete']),
                    leg_json=canonical(leg),candidate_json=canonical(group['candidate']),member_json=canonical(member)))
    require(used==set(range(len(saved['derived_legs']))),'unresolved derived interval')
    for ordinal,item in enumerate(saved['subwave_candidates']):
        insert(connection,'frame_subwave_candidates',dict(run_id=run_id,frame_observation_id=frame_id,key_id=keys['subwave'][item['key']],
            ordinal=ordinal,**price_columns(item),is_complete=int(item['complete']),candidate_json=canonical(item)))


def restore_snapshots(connection,run_id):
    """Reassemble each exported snapshot from normalized tables, checking typed columns."""
    for frame in connection.execute('SELECT * FROM frame_observations WHERE run_id=? ORDER BY id',(run_id,)):
        saved = json.loads(frame['base_json'])
        require(frame['frame_current_bar_time']==saved.get('h4_current_bar') and frame['status']==saved.get('status','OK'),'frame columns differ')
        if frame['status']=='OK':
            legs = []
            for ordinal,row in enumerate(connection.execute('SELECT * FROM frame_parent_candidates WHERE run_id=? AND frame_observation_id=? ORDER BY source_interval_no',(run_id,frame['id']))):
                require(row['source_interval_no']==ordinal,'parent interval order differs')
                leg = json.loads(row['leg_json'])
                require(all(row[key]==value for key,value in price_columns(leg).items()),'parent numeric columns differ')
                require(row['is_complete']==int(json.loads(row['candidate_json'])['complete']),'parent completion column differs')
                legs.append(leg)
            resolutions = {row['legacy_key']:json.loads(row['resolution_json']) for row in connection.execute(
                'SELECT r.*,k.legacy_key FROM frame_parent_resolutions r JOIN frame_parent_keys k ON k.id=r.key_id WHERE r.run_id=? AND r.frame_observation_id=? ORDER BY k.legacy_key',(run_id,frame['id']))}
            for key,resolution in resolutions.items():
                for group in resolution['groups']:
                    for member in group['members']:
                        row = connection.execute('SELECT c.*,k.legacy_key FROM frame_parent_candidates c JOIN frame_parent_keys k ON k.id=c.key_id WHERE c.run_id=? AND c.frame_observation_id=? AND c.source_interval_no=?',
                                                 (run_id,frame['id'],member['source_leg_row_no'])).fetchone()
                        require(row is not None and row['legacy_key']==key and row['candidate_json']==canonical(group['candidate'])
                                and row['member_json']==canonical(member),'parent resolution member differs')
            children = []
            for ordinal,row in enumerate(connection.execute('SELECT c.*,k.legacy_key FROM frame_subwave_candidates c JOIN frame_subwave_keys k ON k.id=c.key_id WHERE c.run_id=? AND c.frame_observation_id=? ORDER BY ordinal',(run_id,frame['id']))):
                item = json.loads(row['candidate_json'])
                require(row['ordinal']==ordinal and row['legacy_key']==item['key'],'subwave identity/order differs')
                require(all(row[key]==value for key,value in price_columns(item).items()) and row['is_complete']==int(item['complete']),'subwave columns differ')
                children.append(item)
            saved.update(derived_legs=legs,resolutions=resolutions,subwave_candidates=children)
        require(digest(saved)==frame['snapshot_hash'],'stored snapshot hash differs')
        yield saved


def candidate_at(connection,run_id,kind,key_id,frame_id,previous=False):
    """Choose a unique logical candidate; coalesced parents use their stored representative."""
    if kind=='parent':
        query = 'SELECT * FROM frame_parent_resolutions WHERE run_id=? AND key_id=? AND frame_observation_id'+('<' if previous else '=')+'? ORDER BY frame_observation_id DESC'
        for row in connection.execute(query,(run_id,key_id,frame_id)):
            groups = json.loads(row['resolution_json'])['groups']
            if len(groups)==1:
                return connection.execute('SELECT id FROM frame_parent_candidates WHERE run_id=? AND frame_observation_id=? AND source_interval_no=?',
                    (run_id,row['frame_observation_id'],groups[0]['representative_row'])).fetchone()[0]
            if not previous:
                return None
    else:
        query = 'SELECT frame_observation_id,MIN(id) candidate_id,COUNT(*) count FROM frame_subwave_candidates WHERE run_id=? AND key_id=? AND frame_observation_id'+('<' if previous else '=')+'? GROUP BY frame_observation_id ORDER BY frame_observation_id DESC'
        for row in connection.execute(query,(run_id,key_id,frame_id)):
            if row['count']==1:
                return row['candidate_id']
            if not previous:
                return None
    return None


def save_tracking(connection,run_id,result,keys):
    frames = {row['anchor_time']:row['id'] for row in connection.execute(
        'SELECT f.id,o.anchor_time FROM frame_observations f JOIN frame_source_observations o ON o.id=f.observation_id WHERE f.run_id=?',(run_id,))}
    event_number = 0
    completions = {}
    for kind,section in [('parent','parents'),('subwave','subwaves')]:
        for event in result[section]['events']:
            event_number += 1
            anchor = event.get('observed_at',event.get('anchor_time',event.get('anchor')))
            frame_id = frames[anchor]
            key_id = keys[kind].get(event['key'])
            values = dict(run_id=run_id,frame_observation_id=frame_id,event_sequence_no=event_number,
                          kind=kind.upper(),event_type=event['event'],detail_json=canonical(event))
            if key_id is not None:
                values[kind+'_key_id'] = key_id
                values['before_'+kind+'_id'] = candidate_at(connection,run_id,kind,key_id,frame_id,True)
                values['after_'+kind+'_id'] = candidate_at(connection,run_id,kind,key_id,frame_id)
            insert(connection,'frame_events',values)
        for ordinal,gap in enumerate(result[section]['gaps']):
            anchor = next(value for value in sorted(frames) if value>=gap['upper'])
            insert(connection,'frame_gaps',dict(run_id=run_id,frame_observation_id=frames[anchor],kind=kind.upper(),ordinal=ordinal,
                lower_time=gap['lower'],upper_time=gap['upper'],lower_inclusive=int(gap['lower_inclusive']),
                upper_inclusive=int(gap['upper_inclusive']),reason=gap['reason'],detail_json=canonical(gap)))
        links = result[section]['wave_number_links' if kind=='parent' else 'identity_change_candidates']
        for ordinal,link in enumerate(links):
            insert(connection,'frame_identity_links',dict(run_id=run_id,kind=kind.upper(),ordinal=ordinal,detail_json=canonical(link)))
        for record in result[section]['records']:
            first = record['first_completion']
            if first is None:
                continue
            anchor = first['observed_at'] if kind=='parent' else first['anchor_time']
            key_id = keys[kind][record['key']]
            candidate = candidate_at(connection,run_id,kind,key_id,frames[anchor])
            require(candidate is not None,'completion has no unique evidence')
            values = dict(run_id=run_id,frame_observation_id=frames[anchor],kind=kind.upper(),
                          completion_kind=first['event'] if kind=='parent' else first['kind'],detail_json=canonical(first))
            values[kind+'_key_id'] = key_id
            values[kind+'_candidate_id'] = candidate
            completions[record['key']] = insert(connection,'frame_first_completions',values)
    return completions,frames


def exact_statistics(records):
    values = []
    for record in records:
        item = record['first_completion']['values']
        value = abs(Decimal(item['end_price'])-Decimal(item['start_price']))/Decimal(item['pip_size'])
        require(abs(value-Decimal(item['pips']))<=Decimal('0.000001'),'adopted price/pips mismatch')
        values.append(value)
    values.sort()
    fields = ('mean','median','p25','p75','p90','minimum','maximum')
    if not values:
        return dict(sample_count=0,**{key:None for key in fields})
    def percentile(fraction):
        position = Decimal(len(values)-1)*Decimal(fraction)
        lower = int(position)
        return values[lower]+(values[min(lower+1,len(values)-1)]-values[lower])*(position-lower)
    numbers = (sum(values)/len(values),percentile('.5'),percentile('.25'),percentile('.75'),percentile('.9'),values[0],values[-1])
    return dict(sample_count=len(values),**{key:decimal_text(value) for key,value in zip(fields,numbers)})


def statistic_groups(records,sample_type):
    adopted = [row for row in records if row['disposition']=='ADOPTED']
    groups = [(dict(kind='overall'),adopted)]
    labels = ('1','3','5') if sample_type=='PARENT_CONTINUOUS' else ('i','iii','v','CHANGED') if sample_type=='SUBWAVE_SHAPE' else ('i','iii','v')
    def label(row):
        return row['first_completion']['values']['elliot_index'] if sample_type=='PARENT_CONTINUOUS' else row['label']
    for value in labels:
        groups.append((dict(kind='label',label=value),[row for row in adopted if label(row)==value]))
    if sample_type!='PARENT_CONTINUOUS':
        for parent in (0,1,3,5):
            for value in labels:
                groups.append((dict(kind='parent_label',parent_number=parent,label=value),
                               [row for row in adopted if row['parent_number']==parent and label(row)==value]))
    for direction in ('UP','DOWN'):
        groups.append((dict(kind='direction',direction=direction),[row for row in adopted if
            (('UP' if row['first_completion']['values']['is_uptrend']=='true' else 'DOWN') if sample_type=='PARENT_CONTINUOUS' else row['direction'])==direction]))
    for year in sorted({server_time(row['first_completion']['values']['end_time'])[:4] for row in adopted}):
        for value in labels:
            groups.append((dict(kind='endpoint_year',year=year,label=value),[row for row in adopted
                if label(row)==value and server_time(row['first_completion']['values']['end_time'])[:4]==year]))
    return [(group,exact_statistics(items)) for group,items in groups]


def save_aggregations(connection,run_id,result,keys,completions,frames):
    for sample_type,(section,field) in SAMPLES.items():
        parameters = dict(sample_type=sample_type,period_start=result['period_start'],period_end_exclusive=result['period_end_exclusive'],
            policy=result['policy'] if section=='parents' else result['subwaves']['policy'],gap_filter='NONE',
            year_mode='ENDPOINT_YEAR_OF_PERIOD_ADOPTIONS',classification_cutoff=result['subwaves']['classification_cutoff'])
        rows = result[section][field]
        aggregation_id = insert(connection,'frame_aggregation_runs',dict(run_id=run_id,sample_type=sample_type,
            parameters_hash=digest(parameters),parameters_json=canonical(parameters),period_start=result['period_start'],
            period_end_exclusive=result['period_end_exclusive'],status='BUILDING'))
        for ordinal,row in enumerate(rows):
            first = row['first_completion']
            key = row.get('first_completion_key',row.get('key'))
            shape = sample_type=='SUBWAVE_SHAPE'
            parent = section=='parents'
            evidence = [] if first is None else [gap for gap in result[section]['gaps'] if intersects(gap,int(first['values']['start_time']),first['observed_at'] if parent else first['anchor_time'])]
            values = dict(run_id=run_id,aggregation_run_id=aggregation_id,ordinal=ordinal,
                sample_key=row['segment_id'] if shape else row['key'],first_completion_id=completions.get(key),
                disposition=row['disposition'],exclusion_reasons_json=canonical(row['exclusion_reasons']),
                gap_exposed=int(bool(evidence)),gap_evidence_json=canonical(evidence),
                label=str(row['state']['values']['elliot_index']) if parent else row['label'],
                parent_number=int(row['state']['values']['elliot_index']) if parent else row['parent_number'],detail_json=canonical(row))
            if not shape:
                values['parent_key_id' if parent else 'subwave_key_id'] = keys['parent' if parent else 'subwave'][key]
            item_id = insert(connection,'frame_aggregation_items',values)
            if shape:
                for related in row['related_keys']:
                    origin = row['interpretation_sources'][related]
                    candidate = candidate_at(connection,run_id,'subwave',keys['subwave'][related],frames[origin['anchor_time']])
                    require(candidate is not None,'shape interpretation evidence missing')
                    insert(connection,'frame_shape_members',dict(run_id=run_id,aggregation_item_id=item_id,
                        subwave_key_id=keys['subwave'][related],interpretation_candidate_id=candidate,
                        first_completion_id=completions.get(related),is_source=int(related in row['source_keys'])))
        summary = []
        for group,stats in statistic_groups(rows,sample_type):
            insert(connection,'frame_statistics',dict(aggregation_run_id=aggregation_id,group_json=canonical(group),**stats))
            summary.append(dict(group=group,**stats))
        connection.execute('UPDATE frame_aggregation_runs SET summary_json=? WHERE id=?',(canonical(summary),aggregation_id))


def restore_result(connection,run_id):
    config = json.loads(connection.execute('SELECT config_json FROM frame_tracking_runs WHERE id=?',(run_id,)).fetchone()[0])
    result = config['result_header']
    result['parents'],result['subwaves'] = config['parent_header'],config['subwave_header']
    for sample_type,(section,field) in SAMPLES.items():
        aggregation = connection.execute('SELECT id FROM frame_aggregation_runs WHERE run_id=? AND sample_type=?',(run_id,sample_type)).fetchall()
        require(len(aggregation)==1,'expected one initial aggregate per sample type')
        result[section][field] = [json.loads(row[0]) for row in connection.execute(
            'SELECT detail_json FROM frame_aggregation_items WHERE aggregation_run_id=? ORDER BY ordinal',(aggregation[0][0],))]
    for kind,section in [('PARENT','parents'),('SUBWAVE','subwaves')]:
        result[section]['events'] = [json.loads(row[0]) for row in connection.execute(
            'SELECT detail_json FROM frame_events WHERE run_id=? AND kind=? ORDER BY event_sequence_no',(run_id,kind))]
        result[section]['gaps'] = [json.loads(row[0]) for row in connection.execute(
            'SELECT detail_json FROM frame_gaps WHERE run_id=? AND kind=? ORDER BY ordinal',(run_id,kind))]
        result[section]['wave_number_links' if kind=='PARENT' else 'identity_change_candidates'] = [json.loads(row[0]) for row in connection.execute(
            'SELECT detail_json FROM frame_identity_links WHERE run_id=? AND kind=? ORDER BY ordinal',(run_id,kind))]
    result['source_observations'] = {}
    for row in connection.execute('SELECT base_json FROM frame_observations WHERE run_id=? ORDER BY id',(run_id,)):
        base = json.loads(row[0])
        index = {key:base[key] for key in ('observation_id','sequence_no','payload_hash')}
        if 'h4_current_bar' in base:
            index['h4_current_bar'] = base['h4_current_bar']
        result['source_observations'][str(base['anchor_time'])] = index
    return result


def verify_relations(connection,run_id,result):
    require(connection.execute('PRAGMA integrity_check').fetchone()[0]=='ok','destination integrity failure')
    require(not connection.execute('PRAGMA foreign_key_check').fetchall(),'destination foreign key failure')
    keys = key_maps(connection,run_id)
    first_expected = {row['key']:row['first_completion'] for section in ('parents','subwaves') for row in result[section]['records'] if row['first_completion'] is not None}
    actual_first = {}
    completion_ids = {}
    for row in connection.execute('SELECT * FROM frame_first_completions WHERE run_id=?',(run_id,)):
        kind = row['kind'].lower()
        key = connection.execute(f'SELECT legacy_key FROM frame_{kind}_keys WHERE id=?',(row[kind+'_key_id'],)).fetchone()[0]
        first = json.loads(row['detail_json'])
        candidate = connection.execute(f'SELECT * FROM frame_{kind}_candidates WHERE id=?',(row[kind+'_candidate_id'],)).fetchone()
        require(candidate['is_complete']==1,'first completion not complete')
        require(row['completion_kind']==first['event' if kind=='parent' else 'kind'],'completion kind differs')
        values = json.loads(candidate['candidate_json'])
        require(all(decimal_text(values[field])==decimal_text(first['values'][field]) for field in PRICE_FIELDS),'first completion prices differ')
        actual_first[key] = first
        completion_ids[key] = row['id']
    require(canonical(actual_first)==canonical(first_expected),'first completions differ')
    for row in connection.execute('SELECT * FROM frame_subwave_keys WHERE run_id=?',(run_id,)):
        require(row['parent_key_id']==keys['parent'].get(row['parent_key_text']),'parent relationship differs')
        parts = row['legacy_key'].split(':')
        require(row['direction']==parts[1] and row['parent_number']==int(parts[2]) and row['parent_start_time']==int(parts[3])
                and row['sub_label']==parts[5] and row['start_time']==int(parts[6]) and row['parent_key_text']==':'.join(parts[:4]),'subwave key columns differ')
    for row in connection.execute('SELECT * FROM frame_parent_keys WHERE run_id=?',(run_id,)):
        parts = row['legacy_key'].split(':')
        require(row['direction']==parts[1] and row['wave_number']==int(parts[2]) and row['start_time']==int(parts[3]),'parent key columns differ')
    for row in connection.execute('SELECT * FROM frame_events WHERE run_id=? ORDER BY event_sequence_no',(run_id,)):
        detail = json.loads(row['detail_json'])
        require(row['event_type']==detail['event'],'event type differs')
        kind = row['kind'].lower()
        key_id = keys[kind].get(detail['key'])
        require(row[kind+'_key_id']==key_id,'event key differs')
        if key_id is not None:
            for previous,prefix in ((True,'before_'),(False,'after_')):
                require(row[prefix+kind+'_id']==candidate_at(connection,run_id,kind,key_id,row['frame_observation_id'],previous),'event candidate differs')
    counts = {}
    for aggregation in connection.execute('SELECT * FROM frame_aggregation_runs WHERE run_id=?',(run_id,)):
        sample_type = aggregation['sample_type']
        rows = []
        for item in connection.execute('SELECT * FROM frame_aggregation_items WHERE aggregation_run_id=? ORDER BY ordinal',(aggregation['id'],)):
            detail = json.loads(item['detail_json'])
            require(item['disposition']==detail['disposition'] and item['exclusion_reasons_json']==canonical(detail['exclusion_reasons']),'adoption columns differ')
            first = detail['first_completion']
            parent = sample_type=='PARENT_CONTINUOUS'
            section = 'parents' if parent else 'subwaves'
            evidence = [] if first is None else [gap for gap in result[section]['gaps'] if intersects(gap,int(first['values']['start_time']),first['observed_at'] if parent else first['anchor_time'])]
            require(item['gap_exposed']==int(bool(evidence)) and item['gap_evidence_json']==canonical(evidence),'gap exposure differs')
            expected_key = detail.get('first_completion_key',detail.get('key'))
            require(item['first_completion_id']==completion_ids.get(expected_key),'item completion reference differs')
            require(item['label']==(str(detail['state']['values']['elliot_index']) if parent else detail['label'])
                    and item['parent_number']==(int(detail['state']['values']['elliot_index']) if parent else detail['parent_number']),'item labels differ')
            if sample_type=='SUBWAVE_SHAPE':
                members = {row['legacy_key']:row for row in connection.execute(
                    'SELECT m.*,k.legacy_key FROM frame_shape_members m JOIN frame_subwave_keys k ON k.id=m.subwave_key_id WHERE m.aggregation_item_id=?',(item['id'],))}
                require(set(members)==set(detail['related_keys']),'shape member keys differ')
                for key,member in members.items():
                    require(member['is_source']==int(key in detail['source_keys']),'shape source flag differs')
                    require(member['first_completion_id']==completion_ids.get(key),'shape member completion differs')
            rows.append(detail)
        expected = [dict(group=group,**stats) for group,stats in statistic_groups(rows,sample_type)]
        stored = [dict(group=json.loads(row['group_json']),**{key:row[key] for key in ('sample_count','mean','median','p25','p75','p90','minimum','maximum')})
                  for row in connection.execute('SELECT * FROM frame_statistics WHERE aggregation_run_id=? ORDER BY id',(aggregation['id'],))]
        require(stored==expected and aggregation['summary_json']==canonical(expected),'statistics differ from adopted prices')
        counts[sample_type] = sum(row['disposition']=='ADOPTED' for row in rows)
    return counts


def run_import(bundle,database,source_path=None,stop_after=None):
    started = time.perf_counter()
    result,artifacts = load_bundle(bundle)
    source_path = Path(source_path or result['source_database']).resolve()
    database = Path(database).resolve()
    require(database!=source_path and (not database.exists() or not database.samefile(source_path)),'destination is the source database')
    before = file_hash(source_path)
    require(before==result['source_database_sha256'],'source database differs from verified artifact')
    source_connection = connect_source(source_path,readonly=True)
    connection = None
    try:
        source,observations = source_registration(source_connection,result['collection_id'])
        require(source['symbol']==result['symbol'] and source['source_hash']==result['scope']['source_hash'],'source binding differs from study')
        print('Verifying source prices and exported tracking',flush=True)
        _,preflight = replay(source_connection,source,snapshots(Path(bundle)/'observations.jsonl.gz'),result)
        config = dict(scope=result['scope'],implementation=implementation(),source_binding_hash=source['source_binding_hash'],
            result_header={key:value for key,value in result.items() if key not in ('parents','subwaves','source_observations')},
            parent_header={key:value for key,value in result['parents'].items() if key not in ('records','events','gaps','wave_number_links')},
            subwave_header={key:value for key,value in result['subwaves'].items() if key not in ('records','shape_records','events','gaps','identity_change_candidates')})
        run_hash = digest(dict(source_binding_hash=source['source_binding_hash'],scope=result['scope'],implementation=config['implementation'],artifacts=artifacts['hashes']))
        connection = connect_database(database)
        existing_symbols = {row[0] for row in connection.execute('SELECT symbol FROM frame_sources')}
        require(not existing_symbols or existing_symbols=={source['symbol']},'destination belongs to another symbol')
        source_id = register_source(connection,source,observations,source_path)
        run = connection.execute('SELECT * FROM frame_tracking_runs WHERE run_hash=?',(run_hash,)).fetchone()
        reused = run is not None and run['status']=='READY'
        if run is None:
            with connection:
                run_id = insert(connection,'frame_tracking_runs',dict(source_id=source_id,run_hash=run_hash,analysis_timeframe=16388,
                    status='BUILDING',data_quality=source['data_quality'],verification_level='INTERNAL',config_json=canonical(config),artifacts_json=canonical(artifacts)))
                register_keys(connection,run_id,result)
            run = connection.execute('SELECT * FROM frame_tracking_runs WHERE id=?',(run_id,)).fetchone()
        run_id = run['id']
        require(run['config_json']==canonical(config),'Run configuration differs')
        require(run['status'] in ('BUILDING','READY'),'failed Run cannot be resumed automatically')
        references = {row['sequence_no']:row for row in connection.execute('SELECT * FROM frame_source_observations WHERE source_id=?',(source_id,))}
        keys = key_maps(connection,run_id)
        if not reused:
            committed = run['last_committed_sequence_no']
            existing_snapshots = iter(restore_snapshots(connection,run_id))
            # Complete and close the read cursor before writing further observations.
            existing_hashes = [digest(value) for value in existing_snapshots]
            require(len(existing_hashes)==committed,'resume checkpoint differs')
            written = 0
            for saved in snapshots(Path(bundle)/'observations.jsonl.gz'):
                sequence = saved['sequence_no']
                if sequence<=committed:
                    require(existing_hashes[sequence-1]==digest(saved),'committed snapshot differs')
                    continue
                with connection:
                    save_snapshot(connection,run,references[sequence],saved,keys)
                    connection.execute('UPDATE frame_tracking_runs SET last_committed_sequence_no=? WHERE id=?',(sequence,run_id))
                written += 1
                if sequence%300==0:
                    print(f'Saved {sequence}/{source["expected_observations"]}',flush=True)
                if stop_after is not None and written>=stop_after:
                    require(file_hash(source_path)==before,'source changed')
                    return dict(status='BUILDING',run_id=run_id,last_committed_sequence_no=sequence)
            print('Saving tracking, first completions and aggregation decisions',flush=True)
            # A failed finalization rolls back completely, retaining resumable observations.
            with connection:
                completions,frames = save_tracking(connection,run_id,result,keys)
                save_aggregations(connection,run_id,result,keys,completions,frames)
                restored = restore_result(connection,run_id)
                require(canonical(restored)==canonical(result),'database result differs from input artifact')
                counts = verify_relations(connection,run_id,restored)
                _,readback = replay(source_connection,source,restore_snapshots(connection,run_id),restored)
                require(file_hash(source_path)==before,'source changed during persistence')
                require(load_bundle(bundle)[1]['hashes']==artifacts['hashes'],'artifacts changed during persistence')
                report = dict(status='OK',verification_level='SOURCE_REPLAY',source_database_unchanged=True,
                              source_database_sha256=before,preflight=preflight,readback=readback,adopted_counts=counts)
                connection.execute("UPDATE frame_aggregation_runs SET status='READY' WHERE run_id=?",(run_id,))
                connection.execute("UPDATE frame_tracking_runs SET status='READY',verification_level='SOURCE_REPLAY',verification_json=? WHERE id=?",(canonical(report),run_id))
        else:
            restored = restore_result(connection,run_id)
            require(canonical(restored)==canonical(result),'READY result differs')
            counts = verify_relations(connection,run_id,restored)
            _,readback = replay(source_connection,source,restore_snapshots(connection,run_id),restored)
            require(file_hash(source_path)==before,'source changed during verification')
            report = json.loads(run['verification_json'])
            require(report['adopted_counts']==counts and report['readback']==readback,'READY verification differs')
        return dict(report,run_id=run_id,reused=reused,database=str(database),database_bytes=database.stat().st_size,
                    elapsed_seconds=round(time.perf_counter()-started,3),implementation=config['implementation'])
    finally:
        if connection is not None:
            connection.close()
        source_connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bundle',type=Path,required=True)
    parser.add_argument('--database',type=Path,required=True)
    parser.add_argument('--source',type=Path)
    parser.add_argument('--report',type=Path,required=True)
    args = parser.parse_args()
    require(not args.report.exists(),'choose a new report path')
    result = run_import(args.bundle,args.database,args.source)
    args.report.parent.mkdir(parents=True,exist_ok=True)
    args.report.write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps(result,ensure_ascii=False,indent=2))


if __name__ == '__main__':
    main()
