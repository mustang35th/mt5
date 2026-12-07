"""Read MONTHLY_V1 probe CSVs using committed byte ranges in the run index.

Offsets are UTF-8 byte offsets, not row numbers or character positions. Every
monthly table has one legacy header; zero-byte observations remain empty tables.
The source is read-only. Overlaps, truncation and unindexed tails are rejected.
"""

from contextlib import ExitStack
import csv
from datetime import datetime, timezone
import hashlib
import io
from pathlib import Path

from verify_elliot_asof_probe import HEADERS, load, require

INDEX_FIELDS = "anchor_time closed_bar_time evaluated_time status run_file".split()
MONTHLY_FIELDS = INDEX_FIELDS + ["storage_format"] + [field for role in HEADERS for field in (role + "_offset", role + "_bytes")]


def parse(data, fields):
    reader = csv.reader(io.StringIO(data.decode("utf-8-sig"), newline=""), strict=True)
    require(next(reader, None) == fields, "incompatible CSV header")
    rows = []
    for values in reader:
        require(len(values) == len(fields), "invalid field count")
        rows.append(dict(zip(fields, values)))
    return rows


def index_rows(data):
    header = next(csv.reader(io.StringIO(data.decode("utf-8-sig"))), None)
    require(header in (INDEX_FIELDS, MONTHLY_FIELDS), "incompatible index header")
    rows = parse(data, header)
    if header == MONTHLY_FIELDS:
        require(all(row["storage_format"] == "MONTHLY_V1" for row in rows), "unsupported monthly format")
    return rows, header == MONTHLY_FIELDS


def checked_path(root, name):
    require(bool(name) and not any(char in name for char in '/\\:') and name not in ('.', '..'), "unsafe monthly filename")
    path = root / name
    require(path.resolve().parent == root.resolve(), "monthly file escapes collection directory")
    return path


def part(stream, role, offset, size):
    require(offset >= 0 and size >= 0, "negative monthly range")
    stream.seek(0)
    header = stream.readline()
    parse(header, HEADERS[role])
    require(offset >= len(header), "range overlaps monthly header")
    stream.seek(0, 2)
    require(offset + size <= stream.tell(), "truncated monthly range")
    stream.seek(offset - 1)
    require(stream.read(1) == b'\n', "monthly offset is not a row boundary")
    stream.seek(offset)
    data = stream.read(size)
    require(not data or data.endswith(b'\n'), "monthly range ends inside a row")
    return header + data


def part_record(root, name, role, offset, size):
    with checked_path(root, name).open('rb') as stream:
        data = part(stream, role, offset, size)
    return dict(name=name, status="PRESENT", sha256=hashlib.sha256(data).hexdigest(),
                offset=offset, bytes=size), data


def build_snapshots(root, prefix, rows):
    """Open only the current month's four files and hash each physical file once."""
    snapshots, physical = [], []
    active_name, stack = None, ExitStack()
    streams, ends = {}, {}

    def finish_month():
        for role, stream in streams.items():
            stream.seek(0, 2)
            require(stream.tell() == ends[role], "unindexed monthly tail")
        stack.close()

    try:
        previous = 0
        for row in rows:
            anchor = int(row['anchor_time'])
            require(anchor > previous, "unordered/duplicate monthly anchor")
            previous = anchor
            month = datetime.fromtimestamp(anchor, timezone.utc).strftime('%Y%m')
            name = prefix + month + '-run.csv'
            require(row['run_file'] == name, "monthly filename/anchor mismatch")
            if name != active_name:
                finish_month()
                streams, ends = {}, {}
                for role in HEADERS:
                    filename = name[:-len('run.csv')] + role + '.csv'
                    stream = stack.enter_context(checked_path(root, filename).open('rb'))
                    checksum = hashlib.file_digest(stream, 'sha256').hexdigest()
                    stream.seek(0)
                    header = stream.readline()
                    parse(header, HEADERS[role])
                    streams[role], ends[role] = stream, len(header)
                    physical.append(dict(name=filename, status='PRESENT', sha256=checksum))
                active_name = name
            files = {}
            for role, stream in streams.items():
                offset, size = int(row[role + '_offset']), int(row[role + '_bytes'])
                require(offset == ends[role], "non-contiguous monthly range")
                data = part(stream, role, offset, size)
                files[role] = dict(name=name[:-len('run.csv')] + role + '.csv', status='PRESENT',
                    sha256=hashlib.sha256(data).hexdigest(), offset=offset, bytes=size)
                ends[role] = offset + size
            snapshots.append(dict(index=row, files=files))
        finish_month()
    finally:
        stack.close()
    return snapshots, physical


def load_observation(root, row):
    """Load one index row from either storage layout for tracking/comparisons."""
    root = Path(root)
    if 'storage_format' not in row:
        return load(root / row['run_file'])
    require(row['storage_format'] == 'MONTHLY_V1', 'unsupported monthly format')
    tables = {}
    for role, fields in HEADERS.items():
        name = row['run_file'][:-len('run.csv')] + role + '.csv'
        record, data = part_record(root, name, role, int(row[role + '_offset']), int(row[role + '_bytes']))
        tables[role] = parse(data, fields)
    return tables
