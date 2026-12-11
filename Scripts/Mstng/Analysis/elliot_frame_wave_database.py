"""Open only ELFW databases and protect completed sources, Runs and aggregates."""
from decimal import Decimal
from functools import lru_cache
import hashlib
from pathlib import Path
import sqlite3

from import_elliot_wave_history import canonical
from verify_elliot_asof_probe import require

SCHEMA = Path(__file__).with_name('elliot_frame_wave_history_schema.sql')
APPLICATION_ID = 0x454C4657
RUN_TABLES = ('frame_observations','frame_parent_keys','frame_parent_candidates','frame_parent_resolutions',
              'frame_subwave_keys','frame_subwave_candidates','frame_events','frame_gaps',
              'frame_identity_links','frame_first_completions')


def digest(value):
    return hashlib.sha256(canonical(value).encode('utf-8')).hexdigest()


def decimal_text(value):
    number = Decimal(str(value))
    require(number.is_finite(), 'non-finite decimal')
    return '0' if number == 0 else format(number.normalize(), 'f')


def insert(connection, table, values):
    """Internal table/column names only; data always uses parameter binding."""
    fields = list(values)
    return connection.execute(f'INSERT INTO {table} ({",".join(fields)}) VALUES ({",".join("?" for _ in fields)})',
                              [values[field] for field in fields]).lastrowid


def protect(connection, table, condition):
    for operation in ('INSERT','UPDATE','DELETE'):
        aliases = ('OLD','NEW') if operation == 'UPDATE' else (('OLD',) if operation == 'DELETE' else ('NEW',))
        check = ' OR '.join('('+condition.format(row=alias)+')' for alias in aliases)
        connection.execute(f"CREATE TRIGGER protect_{table}_{operation.lower()} BEFORE {operation} ON {table} "
                           f"WHEN {check} BEGIN SELECT RAISE(ABORT,'completed data is immutable'); END")


def initialize(connection):
    connection.executescript(SCHEMA.read_text(encoding='utf-8'))
    for table in RUN_TABLES:
        protect(connection,table,"EXISTS(SELECT 1 FROM frame_tracking_runs WHERE id={row}.run_id AND status='READY')")
    protect(connection,'frame_source_observations',
            "EXISTS(SELECT 1 FROM frame_sources WHERE id={row}.source_id AND registration_status='READY')")
    for table,field in [('frame_sources','registration_status'),('frame_tracking_runs','status'),('frame_aggregation_runs','status')]:
        for operation in ('UPDATE','DELETE'):
            connection.execute(f"CREATE TRIGGER protect_{table}_{operation.lower()} BEFORE {operation} ON {table} "
                               f"WHEN OLD.{field}='READY' BEGIN SELECT RAISE(ABORT,'completed data is immutable'); END")
    protect(connection,'frame_aggregation_items',
            "EXISTS(SELECT 1 FROM frame_aggregation_runs WHERE id={row}.aggregation_run_id AND status='READY')")
    protect(connection,'frame_statistics',
            "EXISTS(SELECT 1 FROM frame_aggregation_runs WHERE id={row}.aggregation_run_id AND status='READY')")
    protect(connection,'frame_shape_members',
            "EXISTS(SELECT 1 FROM frame_aggregation_items i JOIN frame_aggregation_runs a ON a.id=i.aggregation_run_id "
            "WHERE i.id={row}.aggregation_item_id AND a.status='READY')")
    connection.commit()


def fingerprint(connection):
    return [tuple(row) for row in connection.execute(
        "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name")]


@lru_cache(maxsize=1)
def expected_schema():
    connection = sqlite3.connect(':memory:')
    try:
        initialize(connection)
        return fingerprint(connection)
    finally:
        connection.close()


def connect_database(path, readonly=False):
    path = Path(path).resolve()
    if not readonly:
        path.parent.mkdir(parents=True,exist_ok=True)
    connection = sqlite3.connect(path.as_uri()+'?mode=ro',uri=True) if readonly else sqlite3.connect(path)
    connection.row_factory = sqlite3.Row
    try:
        connection.execute('PRAGMA foreign_keys=ON')
        require(connection.execute('PRAGMA foreign_keys').fetchone()[0]==1,'foreign keys unavailable')
        application = connection.execute('PRAGMA application_id').fetchone()[0]
        version = connection.execute('PRAGMA user_version').fetchone()[0]
        if not readonly and application==0 and version==0 and not fingerprint(connection):
            initialize(connection)
        require(connection.execute('PRAGMA application_id').fetchone()[0]==APPLICATION_ID
                and connection.execute('PRAGMA user_version').fetchone()[0]==1,'unsupported frame database')
        require(fingerprint(connection)==expected_schema(),'frame database schema differs')
        if readonly:
            connection.execute('PRAGMA query_only=ON')
            connection.execute('BEGIN')
        return connection
    except BaseException:
        connection.close()
        raise
