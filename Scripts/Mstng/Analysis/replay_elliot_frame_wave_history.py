"""Rebuild H4 extraction/tracking from immutable price evidence and compare exports."""
from decimal import Decimal
import gzip
from itertools import zip_longest
import json
from pathlib import Path

from elliot_frame_wave_database import digest
from elliot_frame_wave_progress import hash_file,sql_heartbeat,stage,update
from import_elliot_wave_history import canonical, check_collection, read_observations, validate_payload
from resolve_elliot_wave_candidates import resolve_candidates
from study_elliot_subwaves import PilotTracker, extract, POLICY
from study_h4_from_saved_points import (
    H1,H4,POLICY_NAME,TOLERANCE,derive_legs,compare_h1,frame_view,publish_evidence,
    parent_result,failed_observation_gap,group_points,validate_source_collection,
)
from track_elliot_wave_history import Tracker
from verify_elliot_asof_probe import require

OBSERVATION_FIELDS = ('original_observation_id','sequence_no','anchor_time','evaluated_time','closed_bar_time',
                      'source_status','validation_status','error_code','error_detail','payload_version','payload_hash')


def load_bundle(directory,progress=None):
    directory = Path(directory).resolve()
    verification = json.loads((directory/'verification.json').read_text(encoding='utf-8'))
    require(verification['status']=='OK' and verification['source_database_unchanged'],'unverified H4 export')
    names = ('result.json','summary.json','observations.jsonl.gz')
    hashes = {name:hash_file(directory/name,progress,'artifact_hash:'+name) for name in names}
    require(hashes==verification['output_hashes'],'H4 artifact hash mismatch')
    hashes['verification.json'] = hash_file(directory/'verification.json',progress,'artifact_hash:verification.json')
    result = json.loads((directory/'result.json').read_text(encoding='utf-8'))
    require(result['status']=='OK' and result['policy']==POLICY_NAME,'unsupported H4 study policy')
    require(result['scope']['timeframe']==int(H4) and result['scope']['observation_timeframe']==int(H1)
            and result['scope']['completion_cutoff']=='SAVED_H4_CURRENT_BAR_OPEN','unsupported timeframe/cutoff')
    require(result['subwaves']['policy']==POLICY,'unsupported subwave policy')
    return result,dict(directory=str(directory),hashes=hashes)


def snapshots(path):
    with gzip.open(path,'rt',encoding='utf-8') as stream:
        for line in stream:
            yield json.loads(line)


def source_registration(connection, collection_id,progress=None):
    """Verify the original collection in the same read transaction used for replay."""
    with stage(progress,'source_integrity') as phase, sql_heartbeat(connection,phase):
        require(connection.execute('PRAGMA integrity_check').fetchone()[0]=='ok','source integrity failure')
        require(not connection.execute('PRAGMA foreign_key_check').fetchall(),'source foreign key failure')
    row = connection.execute('SELECT * FROM wave_collections WHERE id=?',(collection_id,)).fetchone()
    require(row is not None,'source collection missing')
    collection = dict(row)
    require(collection['import_status'] in ('READY','PARTIAL'),'source unfinished')
    validate_source_collection(collection)
    manifest = json.loads(collection['manifest_json'])
    completion = check_collection(manifest)
    require(collection['source_collection_json']==canonical(manifest['collection_rows']),'source completion mismatch')
    require(collection['period_start']==int(completion['start_time'])
            and collection['period_end_exclusive']==int(completion['end_time'])
            and collection['expected_observations']==len(manifest['snapshots']),'source coverage mismatch')
    observations, previous = [], None
    cohort = json.loads(collection['cohort_json'])
    with stage(progress,'source_observations',len(manifest['snapshots']),'observations') as phase:
        for row,payload in read_observations(connection,collection_id):
            errors = validate_payload(payload,previous,collection['period_start'])
            if row['validation_status']=='OK':
                require(not errors,'source valid row fails replay')
                require(all(payload['tables']['run'][0][key]==value for key,value in cohort.items()),'mixed source cohort')
            else:
                require(errors and row['error_code']==errors[0]['code'] and row['error_detail']==canonical(errors),
                        'source error differs from replay')
            values = {key:row[key] for key in OBSERVATION_FIELDS if key!='original_observation_id'}
            observations.append(dict(values,original_observation_id=row['id']))
            previous = row['anchor_time']
            update(phase,len(observations))
    quality = 'PARTIAL' if any(row['validation_status']=='ERROR' for row in observations) else 'READY'
    require(quality==collection['import_status'],'source quality mismatch')
    metadata = {key:collection[key] for key in ('source_hash','source_format_version','cohort_json','symbol_name',
                'environment','server_name','provenance_json','period_start','period_end_exclusive',
                'expected_observations','source_collection_json','import_status')}
    metadata.update(original_collection_id=collection_id,original_application_id=connection.execute('PRAGMA application_id').fetchone()[0],
                    original_schema_version=connection.execute('PRAGMA user_version').fetchone()[0])
    return dict(source_binding_hash=digest(dict(metadata=metadata,observations=observations)),symbol=collection['symbol_name'],
                observation_timeframe=int(H1),original_collection_id=collection_id,source_hash=collection['source_hash'],
                period_start=collection['period_start'],period_end_exclusive=collection['period_end_exclusive'],
                expected_observations=len(observations),data_quality=quality,metadata_json=canonical(metadata)),observations


def extract_snapshot(row, payload):
    """Recompute saved H4 geometry and all source-row mappings from price payloads."""
    tables = payload['tables']
    frames = [frame for frame in tables['frames'] if frame['frame']==H4]
    require(len(frames)==1 and frames[0]['status']=='OK' and frames[0]['ohlc_audit']=='MATCH','H4 source unavailable')
    cutoff = int(frames[0]['current_time'])
    require(0<cutoff<=row['anchor_time']<cutoff+14400,'invalid H4 current boundary')
    require(len({Decimal(leg['pip_size']) for leg in tables['legs']})==1,'invalid saved pip sizes')
    pip = tables['legs'][0]['pip_size']
    compare_h1(derive_legs(tables['points'],H1,pip),tables['legs'])
    legs = derive_legs(tables['points'],H4,pip)
    view, rows = frame_view(tables,H4,legs)
    for points in group_points(view['points']).values():
        for start,end in zip(points,points[1:]):
            require(abs(abs(Decimal(end['price'])-Decimal(start['price']))/Decimal(pip)-Decimal(end['pips']))<=TOLERANCE,
                    'source point pips mismatch')
    items,resolutions = resolve_candidates(view,cutoff)
    children,ignored = extract(view,cutoff)
    saved = dict(sequence_no=row['sequence_no'],observation_id=row['id'],anchor_time=row['anchor_time'],
        payload_hash=row['payload_hash'],h4_current_bar=cutoff,source_point_rows=rows,derived_legs=legs,
        resolutions=publish_evidence(resolutions,rows),subwave_candidates=publish_evidence(children,rows),ignored_subwave_labels=ignored)
    return saved,publish_evidence(items,rows),view


def replay(connection, source, saved_snapshots, expected,progress=None,prefix='replay'):
    """Recalculate complete tracking/decisions, rather than trusting saved summaries."""
    parents = Tracker()
    children = PilotTracker(source['period_start'],source['period_end_exclusive'],POLICY,expected['scope'])
    previous = None
    gaps, index = [], {}
    count = 0
    with stage(progress,prefix+'_observations',source['expected_observations'],'observations') as phase:
        for pair,saved in zip_longest(read_observations(connection,source['original_collection_id']),saved_snapshots):
            require(pair is not None and saved is not None,'snapshot/source length differs')
            row,payload = pair
            anchor,sequence = row['anchor_time'],row['sequence_no']
            index[str(anchor)] = dict(observation_id=row['id'],sequence_no=sequence,payload_hash=row['payload_hash'])
            if row['validation_status']!='OK':
                gap = failed_observation_gap(previous,source['period_start'],anchor,'FAILED_SOURCE_OBSERVATION')
                fresh = dict(sequence_no=sequence,observation_id=row['id'],anchor_time=anchor,payload_hash=row['payload_hash'],
                             status='GAP',gap=gap,source_status=row['source_status'],error_detail=row['error_detail'])
                parents.gap(anchor,gap['reason']); children.gap(sequence,**gap); gaps.append(gap)
            else:
                fresh,items,view = extract_snapshot(row,payload)
                if previous is not None and row['closed_bar_time']!=previous:
                    gap = dict(lower=previous,upper=anchor,lower_inclusive=False,upper_inclusive=False,reason='MISSING_H1_OBSERVATION')
                    gaps.append(gap); parents.gap(anchor,gap['reason']); children.gap(sequence,**gap)
                parents.accept(anchor,items,view)
                children.observe(sequence,anchor,row['id'],row['payload_hash'],fresh['subwave_candidates'])
                index[str(anchor)]['h4_current_bar'] = fresh['h4_current_bar']
            require(canonical(fresh)==canonical(saved),f'H4 source evidence differs at observation {sequence}')
            previous = anchor
            count += 1
            update(phase,count)
    with stage(progress,prefix+'_tracking'):
        parent = parent_result(parents,source['period_start'],source['period_end_exclusive'],gaps)
        sub = children.result()
        for event in parent['events']:
            event['source'] = index[str(event['observed_at'])]
        require(canonical(parent)==canonical(expected['parents']),'parent replay differs')
        require(canonical(sub)==canonical(expected['subwaves']),'subwave replay differs')
        require(canonical(index)==canonical(expected['source_observations']),'observation evidence index differs')
        require(count==source['expected_observations'],'replay count differs')
    return dict(parents=parent,subwaves=sub,source_observations=index),dict(observations=count,
        parent_keys=len(parent['records']),subwave_keys=len(sub['records']),
        parent_events=len(parent['events']),subwave_events=len(sub['events']),status='MATCH')
