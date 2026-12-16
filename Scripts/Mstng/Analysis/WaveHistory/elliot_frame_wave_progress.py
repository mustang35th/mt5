"""Report H4 import progress and nested inclusive/exclusive stage timings.

Progress never changes transaction boundaries or analysis results. SQLite
callbacks emit a heartbeat when work counts are unknown, without inventing a %.
"""
from contextlib import contextmanager
import hashlib
import math
from pathlib import Path
import time


class ImportProgress:
    def __init__(self,interval=5.0,sink=None,printer=print,clock=time.perf_counter):
        if not math.isfinite(interval) or interval<=0:
            raise ValueError('progress interval must be finite and positive')
        self.interval = interval
        self.sink = sink
        self.printer = printer
        self.clock = clock
        self.started = clock()
        self.stack = []
        self.records = []

    @contextmanager
    def stage(self,name,total=None,unit=None,initial=0):
        parent = self.stack[-1] if self.stack else None
        phase = ProgressPhase(self,name,len(self.records)+1,parent,total,unit,initial)
        self.records.append(phase.record)
        self.stack.append(phase)
        phase.emit('START')
        try:
            yield phase
        except BaseException as error:
            phase.finish('INTERRUPTED' if isinstance(error,KeyboardInterrupt) else 'ERROR',type(error).__name__)
            raise
        else:
            phase.finish(phase.success_status)
        finally:
            self.stack.pop()
            if parent is not None:
                parent.child_seconds += phase.record['elapsed_seconds']


class ProgressPhase:
    def __init__(self,owner,name,ident,parent,total,unit,initial):
        self.owner = owner
        self.started = owner.clock()
        self.last_emitted = self.started
        self.child_seconds = 0.0
        self.success_status = 'DONE'
        self.record = dict(id=ident,name=name,parent_id=None if parent is None else parent.record['id'],
                           total=total,unit=unit,initial_completed=initial,completed=initial,status='RUNNING')
        if initial<0 or (total is not None and not 0<=initial<=total):
            raise ValueError('invalid progress count')

    def update(self,completed=None):
        if completed is not None:
            if completed<self.record['completed'] or (self.record['total'] is not None and completed>self.record['total']):
                raise ValueError('progress count moved backwards or exceeded total')
            self.record['completed'] = completed
        if self.owner.clock()-self.last_emitted>=self.owner.interval:
            self.emit('PROGRESS')

    def emit(self,event):
        now = self.owner.clock()
        total = self.record['total']
        percent = None if total is None or total==0 else round(100*self.record['completed']/total,1)
        record = dict(self.record,event=event,elapsed_seconds=round(now-self.started,6),
                      import_elapsed_seconds=round(now-self.owner.started,6),percent=percent)
        if self.owner.sink is not None:
            self.owner.sink(record)
        if self.owner.printer is not None:
            count = '' if total is None else f' {self.record["completed"]}/{total} {self.record["unit"] or "items"}'
            percentage = '' if percent is None else f' ({percent:.1f}%)'
            level = 'ERROR' if event in ('ERROR','INTERRUPTED') else 'INFO'
            self.owner.printer(f'[{level}] H4 {self.record["name"]} {event}{count}{percentage}'
                               f' stage={record["elapsed_seconds"]:.1f}s total={record["import_elapsed_seconds"]:.1f}s',flush=True)
        self.last_emitted = now

    def finish(self,status,error_type=None):
        elapsed = self.owner.clock()-self.started
        self.record.update(status=status,elapsed_seconds=round(elapsed,6),
                           exclusive_seconds=round(max(0,elapsed-self.child_seconds),6))
        if error_type is not None:
            self.record['error_type'] = error_type
        self.emit(status)


@contextmanager
def stage(progress,name,total=None,unit=None,initial=0):
    """Keep existing helper calls silent when no import reporter was supplied."""
    if progress is None:
        yield None
    else:
        with progress.stage(name,total,unit,initial) as phase:
            yield phase


def update(phase,completed=None):
    if phase is not None:
        phase.update(completed)


@contextmanager
def sql_heartbeat(connection,phase):
    """No DB work inside the callback; remove it even if SQL raises."""
    if phase is None:
        yield
        return
    def callback():
        phase.update()
        return 0
    connection.set_progress_handler(callback,100000)
    try:
        yield
    finally:
        connection.set_progress_handler(None,0)


def hash_file(path,progress=None,name='file_hash'):
    path = Path(path)
    hashed = hashlib.sha256()
    with stage(progress,name,path.stat().st_size,'bytes') as phase:
        completed = 0
        with path.open('rb') as stream:
            for chunk in iter(lambda:stream.read(1024*1024),b''):
                hashed.update(chunk)
                completed += len(chunk)
                update(phase,completed)
    return hashed.hexdigest()
