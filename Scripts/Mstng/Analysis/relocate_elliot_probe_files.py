"""Plan/resume a verified move of FINISHED probe collections into per-run folders.

Only flat elliot-series CSVs are eligible. Original names/bytes are preserved;
the importer and saved DB provenance do not change. SQLite records a checksum
before each batch moves, making interruption between rename and commit resumable.
No files are overwritten or deleted. Run plan first, then apply its journal.
"""

import argparse
import csv
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import time


PATTERN = re.compile(r"^(elliot-series-[A-Za-z0-9.]+-\d+-\d+-)(?:(\d+)-(run|frames|points|legs)|index|collection|timing)\.csv$")
ROLES = ("run", "frames", "points", "legs")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    # Scanners can briefly hold a newly renamed file; persistent failures stop.
    for attempt in range(6):
        try:
            with path.open("rb") as stream:
                return hashlib.file_digest(stream, "sha256").hexdigest()
        except PermissionError:
            if attempt == 5:
                raise
            time.sleep(0.1 * (attempt + 1))


def connect(journal):
    connection = sqlite3.connect(journal)
    connection.row_factory = sqlite3.Row
    return connection


def destination(root, prefix):
    target = root / "ElliotAsOfProbe" / prefix
    require(target.resolve().is_relative_to(root.resolve()) and target.resolve() != root.resolve(),
            "destination escapes Common/Files")
    require(not target.is_symlink() and not target.parent.is_symlink(), "symlink destination")
    return target


def plan(root, journal):
    root = Path(root).resolve(strict=True)
    require(not journal.exists(), "journal already exists; resume apply instead")
    groups = {}
    with os.scandir(root) as entries:
        for entry in entries:
            match = PATTERN.fullmatch(entry.name)
            if match and entry.is_file(follow_symlinks=False):
                groups.setdefault(match[1], set()).add(entry.name)
    journal.parent.mkdir(parents=True, exist_ok=True)
    with closing(connect(journal)) as database:
        database.executescript("""
            CREATE TABLE config(root TEXT NOT NULL);
            CREATE TABLE runs(prefix TEXT PRIMARY KEY, status TEXT NOT NULL, files INTEGER NOT NULL);
            CREATE TABLE files(name TEXT PRIMARY KEY, prefix TEXT NOT NULL, priority INTEGER NOT NULL,
                status TEXT NOT NULL DEFAULT 'PLANNED', size INTEGER, mtime INTEGER, sha256 TEXT);
            CREATE INDEX pending ON files(prefix,status,priority,name);
        """)
        skipped = []
        with database:
            database.execute("INSERT INTO config VALUES (?)", (str(root),))
            for prefix, names in sorted(groups.items()):
                collection = root / (prefix + "collection.csv")
                if not collection.is_file():
                    skipped.append(dict(prefix=prefix, reason="NO_COMPLETION", files=len(names)))
                    continue
                with collection.open(encoding="utf-8-sig", newline="") as stream:
                    completion = list(csv.DictReader(stream))
                if len(completion) != 1 or completion[0]["status"] != "FINISHED":
                    skipped.append(dict(prefix=prefix, reason="NOT_FINISHED", files=len(names)))
                    continue
                require(not destination(root, prefix).exists(), f"destination exists: {prefix}")
                with (root / (prefix + "index.csv")).open(encoding="utf-8-sig", newline="") as stream:
                    observations = list(csv.DictReader(stream))
                require(len(observations) == int(completion[0]["snapshots"]), f"snapshot count: {prefix}")
                require(len({row["anchor_time"] for row in observations}) == len(observations), "duplicate anchor")
                require(sum(row["status"] != "OK" for row in observations) == int(completion[0]["failures"]), "failure count")
                expected = {prefix + "index.csv", prefix + "collection.csv"}
                for row in observations:
                    name = row["run_file"]
                    require(name == prefix + row["anchor_time"] + "-run.csv", "foreign snapshot filename")
                    expected.update(name[:-len("run.csv")] + role + ".csv" for role in ROLES)
                if prefix + "timing.csv" in names:
                    expected.add(prefix + "timing.csv")
                require(expected == names, f"missing/extra collection files: {prefix}")
                database.execute("INSERT INTO runs VALUES (?,?,?)", (prefix, "PLANNED", len(names)))
                database.executemany("INSERT INTO files(name,prefix,priority) VALUES (?,?,?)",
                    ((name, prefix, int(name.endswith(("-index.csv", "-collection.csv")))) for name in sorted(names)))
        count = database.execute("SELECT count(*) FROM files").fetchone()[0]
        runs = database.execute("SELECT count(*) FROM runs").fetchone()[0]
        report = dict(status="PLANNED", root=str(root), runs=runs, files=count, skipped=skipped)
        journal.with_suffix(".plan.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        return report


def fingerprint(root, target, prefix, original):
    row = dict(original)
    source, dest = root / row["name"], target / row["name"]
    require(PATTERN.fullmatch(row["name"]) is not None and row["name"].startswith(prefix), "path escape")
    if row["status"] == "PLANNED":
        require(not dest.exists(), f"destination collision: {dest}")
        require(source.is_file() and not source.is_symlink(), f"invalid source: {source}")
        stat = source.stat()
        checksum = digest(source)
        after = source.stat()
        require((after.st_size, after.st_mtime_ns) == (stat.st_size, stat.st_mtime_ns), "source changed during hashing")
        row.update(size=stat.st_size, mtime=stat.st_mtime_ns, sha256=checksum)
    return row


def move_verified(root, target, row):
    source, dest = root / row["name"], target / row["name"]
    if source.exists():
        require(not dest.exists(), f"destination collision: {dest}")
        stat = source.stat()
        require((stat.st_size, stat.st_mtime_ns) == (row["size"], row["mtime"]), "source changed before rename")
        # Windows rename fails on collisions; it never replaces existing files.
        source.rename(dest)
    require(dest.is_file() and not dest.is_symlink(), f"missing moved file: {dest}")
    stat = dest.stat()
    require((stat.st_size, stat.st_mtime_ns) == (row["size"], row["mtime"])
            and digest(dest) == row["sha256"], f"moved content differs: {dest}")
    return row["name"]


def apply(journal):
    require(os.name == "nt", "Windows rename-without-replacement required")
    with closing(connect(journal)) as database:
        root = Path(database.execute("SELECT root FROM config").fetchone()[0]).resolve(strict=True)
        # A partial index avoids sorting all remaining filenames for every batch.
        with database:
            database.execute("CREATE INDEX IF NOT EXISTS pendingMove ON files(prefix,priority,name) WHERE status!='VERIFIED'")
        moved = 0
        started = time.perf_counter()
        for run in database.execute("SELECT * FROM runs WHERE status != 'VERIFIED' ORDER BY files,prefix").fetchall():
            prefix = run["prefix"]
            target = destination(root, prefix)
            target.mkdir(parents=True, exist_ok=True)
            require(target.stat().st_dev == root.stat().st_dev, "cross-volume move forbidden")
            while True:
                batch = database.execute("SELECT * FROM files WHERE prefix=? AND status!='VERIFIED' ORDER BY priority,name LIMIT 256", (prefix,)).fetchall()
                if not batch:
                    break
                # Keep filesystem I/O sequential to avoid contention in the large source directory.
                checked = [fingerprint(root, target, prefix, row) for row in batch]
                # All checksums are durable before any file in this batch is renamed.
                with database:
                    database.executemany("UPDATE files SET status='HASHED',size=?,mtime=?,sha256=? WHERE name=?",
                        ((row["size"], row["mtime"], row["sha256"], row["name"]) for row in checked))
                finished = [move_verified(root, target, row) for row in checked]
                with database:
                    database.executemany("UPDATE files SET status='VERIFIED' WHERE name=?", ((name,) for name in finished))
                moved += len(finished)
                if moved % 4096 < 256:
                    print(json.dumps(dict(phase="MOVING", files_this_session=moved, seconds=round(time.perf_counter()-started, 1))), flush=True)
            actual = {entry.name for entry in target.iterdir()}
            expected = {row[0] for row in database.execute("SELECT name FROM files WHERE prefix=?", (prefix,))}
            require(actual == expected and len(actual) == run["files"], "destination inventory differs")
            with database:
                database.execute("UPDATE runs SET status='VERIFIED' WHERE prefix=?", (prefix,))
            print(json.dumps(dict(phase="RUN_VERIFIED", prefix=prefix, files=run["files"])), flush=True)
        remaining = database.execute("SELECT count(*) FROM files WHERE status!='VERIFIED'").fetchone()[0]
        mapping = {run["prefix"]: str(destination(root, run["prefix"]))
                   for run in database.execute("SELECT * FROM runs WHERE status='VERIFIED'")}
        report = dict(status="VERIFIED" if remaining == 0 else "PARTIAL", root=str(root),
                      files=database.execute("SELECT count(*) FROM files WHERE status='VERIFIED'").fetchone()[0],
                      remaining=remaining, destinations=mapping)
        journal.with_suffix(".result.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("plan", "apply"))
    parser.add_argument("--root", type=Path)
    parser.add_argument("--journal", type=Path, required=True)
    args = parser.parse_args()
    if args.action == "plan":
        require(args.root is not None, "plan requires --root")
        result = plan(args.root, args.journal)
    else:
        result = apply(args.journal)
    print(json.dumps(result, ensure_ascii=False), flush=True)
