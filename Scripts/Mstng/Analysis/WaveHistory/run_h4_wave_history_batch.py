"""Register audited H4 pairs sequentially, retaining per-stage logs and status.

Uses the existing study, persistence and aggregation CLIs without changing their
rules. Starts only fresh pair destinations; failures stop the queue and retain
evidence for explicit recovery. Existing three-pair databases are never selected.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

from report_elliot_28pair_pips import SYMBOLS
from verify_elliot_asof_probe import require


def read_json(path):
    return json.loads(path.read_text(encoding='utf-8'))


def write_status(path, value):
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
    temporary.replace(path)


def code_hashes(directory):
    return {path.name:hashlib.sha256(path.read_bytes()).hexdigest()
            for pattern in ('*.py','*.sql') for path in sorted(directory.glob(pattern))}


def run_batch(root, audit_directory, destination, symbols):
    root, audit_directory, destination = (path.resolve() for path in (root,audit_directory,destination))
    require(not destination.exists(), 'choose a new batch directory')
    require(symbols and len(symbols)==len(set(symbols)) and set(symbols)<=set(SYMBOLS[3:]), 'invalid or duplicate pairs')
    scripts = Path(__file__).resolve().parent
    implementation = code_hashes(scripts)
    jobs = []
    for symbol in symbols:
        audit_path = audit_directory/f'{symbol}.json'
        audit = read_json(audit_path)
        source = Path(audit['source_database'])
        bundle = root/'output'/f'h4-saved-points-{symbol}-20210101-20260930-verified'
        storage = root/'output'/'elliot-frame-wave-history'/symbol
        require(audit['symbol']==symbol and audit['status'] in ('STRUCTURE_READY','STRUCTURE_READY_WITH_GAPS')
                and audit['h4_structure_failed']==0, 'source audit not ready: '+symbol)
        require(source.is_file() and source.stat().st_size==audit['source_bytes'], 'source missing or size changed: '+symbol)
        require(not bundle.exists() and not storage.exists(), 'pair destination already exists: '+symbol)
        jobs.append(dict(symbol=symbol,source=str(source),bundle=str(bundle),storage=str(storage),audit=audit,
                         audit_sha256=hashlib.sha256(audit_path.read_bytes()).hexdigest()))
    destination.mkdir(parents=True)
    started = time.perf_counter()
    status = dict(status='RUNNING',started_utc=datetime.now(timezone.utc).isoformat(),pid=os.getpid(),
                  total=len(jobs),completed=[],current=None,implementation=implementation,
                  jobs=[{key:value for key,value in job.items() if key!='audit'} for job in jobs])
    status_path = destination/'status.json'

    def save():
        status.update(updated_utc=datetime.now(timezone.utc).isoformat(),elapsed_seconds=round(time.perf_counter()-started,3),
                      free_bytes=shutil.disk_usage(root).free)
        write_status(status_path,status)

    def execute(job, stage_name, script, arguments):
        require(code_hashes(scripts)==implementation, 'analysis code changed during batch; queue stopped')
        require(shutil.disk_usage(root).free>=40*1024**3, 'less than 40 GiB free before stage')
        status['current'] = dict(symbol=job['symbol'],stage=stage_name,status='RUNNING')
        save()
        phase_started = time.perf_counter()
        log_path = destination/f'{job["symbol"]}-{stage_name}.log'
        print(f'[INFO] {job["symbol"]} {stage_name} START',flush=True)
        with log_path.open('x',encoding='utf-8') as log:
            process = subprocess.Popen([sys.executable,'-X','utf8','-B',str(scripts/script),*map(str,arguments)],
                                       cwd=root,stdout=log,stderr=subprocess.STDOUT)
            try:
                while process.poll() is None:
                    require(shutil.disk_usage(root).free>=20*1024**3, 'less than 20 GiB free during stage')
                    status['current'].update(child_pid=process.pid,elapsed_seconds=round(time.perf_counter()-phase_started,3),log=str(log_path))
                    save()
                    time.sleep(5)
                require(process.returncode==0, f'{job["symbol"]} {stage_name} failed, see {log_path}')
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait()
        elapsed = round(time.perf_counter()-phase_started,3)
        print(f'[INFO] {job["symbol"]} {stage_name} DONE {elapsed}s',flush=True)
        return elapsed

    try:
        save()
        for job in jobs:
            source, bundle, storage = (Path(job[key]) for key in ('source','bundle','storage'))
            audit = job['audit']
            timings = {}
            timings['study'] = execute(job,'study','study_h4_from_saved_points.py',
                ['--database',source,'--collection-id',audit['collection_id'],'--destination',bundle])
            result = read_json(bundle/'result.json')
            require(result['scope']['source_hash']==audit['source_collection_hash']
                    and len(result['source_observations'])==audit['observations']
                    and result['quality']['failed_source_observations']==audit['failed']
                    and result['period_start']==audit['period_start']
                    and result['period_end_exclusive']==audit['period_end_exclusive'], 'study differs from audit')
            storage.mkdir(parents=True)
            database = storage/'elliot-frame-wave-history.sqlite'
            report = storage/'persistence-69months-verification.json'
            timings['persist'] = execute(job,'persist','persist_elliot_frame_wave_history.py',
                ['--bundle',bundle,'--database',database,'--report',report,'--progress-seconds',5])
            persisted = read_json(report)
            require(persisted['status']=='OK' and persisted['verification_level']=='SOURCE_REPLAY'
                    and persisted['source_database_unchanged'] and persisted['readback']['status']=='MATCH'
                    and persisted['readback']['observations']==audit['observations'], 'persistence verification failed')
            aggregates = {}
            for gap_filter in ('NONE','EXCLUDE'):
                aggregate_report = storage/f'aggregation-64months-{gap_filter}.json'
                timings[gap_filter] = execute(job,'aggregate-'+gap_filter,'aggregate_elliot_frame_wave_history.py',
                    ['--database',database,'--run-id',persisted['run_id'],'--start','2021-06-01',
                     '--end-exclusive','2026-10-01','--gap-filter',gap_filter,'--report',aggregate_report])
                aggregate = read_json(aggregate_report)
                require(aggregate['status']=='OK' and aggregate['original_aggregates_unchanged'], 'aggregation failed')
                aggregates[gap_filter] = {row['sample_type']:row['adopted'] for row in aggregate['aggregations']}
            status['completed'].append(dict(symbol=job['symbol'],run_id=persisted['run_id'],observations=audit['observations'],
                adopted_69months=persisted['adopted_counts'],adopted_64months=aggregates,database_bytes=database.stat().st_size,
                timings=timings,report=str(report)))
            status['current'] = None
            save()
        status['status'] = 'DONE'
    except BaseException as error:
        status.update(status='INTERRUPTED' if isinstance(error,KeyboardInterrupt) else 'ERROR',
                      error_type=type(error).__name__,error=str(error))
        if status['current'] is not None:
            status['current']['status'] = status['status']
        raise
    finally:
        save()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path('.'))
    parser.add_argument('--audit-directory',type=Path,required=True)
    parser.add_argument('--destination',type=Path,required=True)
    parser.add_argument('--symbols',nargs='+',choices=SYMBOLS[3:],default=list(SYMBOLS[3:]))
    args = parser.parse_args()
    run_batch(args.root,args.audit_directory,args.destination,args.symbols)


if __name__=='__main__':
    main()
