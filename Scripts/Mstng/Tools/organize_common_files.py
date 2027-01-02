"""Inventory MT5 Common/Files and reversibly group inactive, flat legacy CSVs on Windows."""

import argparse
import csv
from datetime import date, datetime
import hashlib
import json
import os
from pathlib import Path
import re
import stat


SERIES = re.compile(r"(elliot-series-([A-Za-z0-9.]+)-\d+-\d+-)(?:index|collection|\d+-(?:frames|legs|points|run))\.csv")
SINGLE = re.compile(r"elliot-asof-[A-Za-z0-9.]+-\d+-\d+-(?:frames|legs|points|run)\.csv")
LOG = re.compile(r"StrengthLog(\d{8})(?: - コピー)?\.csv")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def linked(info):
    return stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT


def destination(name):
    if match := SERIES.fullmatch(name):
        prefix, symbol = match.groups()
        require(symbol.isalnum(), f"Unexpected series name: {name}")
        return Path("ElliotAsOfProbe", "Incomplete", symbol, prefix, name)
    if SINGLE.fullmatch(name):
        return Path("ElliotAsOfProbe", "Snapshot", name)
    if match := LOG.fullmatch(name):
        year = datetime.strptime(match[1], "%Y%m%d").year
        return Path("Archive", "StrengthLog", str(year), name)
    return None


def inventory(folder):
    with os.scandir(folder) as entries:
        for entry in entries:
            info = entry.stat(follow_symlinks=False)
            path = Path(entry.path)
            require(not linked(info), f"Unexpected link: {path}")
            if stat.S_ISDIR(info.st_mode):
                yield from inventory(path)
            elif stat.S_ISREG(info.st_mode):
                yield path, info


def fingerprint(path):
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and not linked(info), f"Not a regular file: {path}")
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    after = path.lstat()
    require((info.st_size, info.st_mtime_ns) == (after.st_size, after.st_mtime_ns), f"Changed: {path}")
    return dict(size=info.st_size, mtime=info.st_mtime_ns, sha256=digest)


def plan(root, report, before):
    require(before <= date.today(), "Cutoff must be today or earlier")
    report.mkdir(parents=True, exist_ok=False)
    series = {}
    candidates = []
    total = size = direct = 0
    with (report / "inventory.csv").open("x", newline="", encoding="utf-8-sig") as stream:
        writer = csv.writer(stream)
        writer.writerow(("relative_path", "bytes", "modified_local"))
        for path, info in inventory(root):
            modified = datetime.fromtimestamp(info.st_mtime)
            writer.writerow((path.relative_to(root).as_posix(), info.st_size, modified.isoformat()))
            total += 1
            size += info.st_size
            if path.parent != root:
                continue
            direct += 1
            if match := SERIES.fullmatch(path.name):
                series.setdefault(match[1], []).append(path)
            elif destination(path.name) and modified.date() < before:
                candidates.append(path)
    for prefix, paths in series.items():
        # Only the old, header-only collections belong in Incomplete. Never split a run.
        completion = root / (prefix + "collection.csv")
        if completion not in paths or root / (prefix + "index.csv") not in paths:
            continue
        with completion.open(encoding="utf-8-sig", newline="") as stream:
            rows = csv.reader(stream)
            if next(rows, []) != "status,start_time,end_time,last_anchor,snapshots,failures".split(",") or any(rows):
                continue
        if all(datetime.fromtimestamp(path.stat().st_mtime).date() < before for path in paths):
            candidates.extend(paths)
    records = []
    for path in sorted(candidates):
        target = destination(path.name)
        require(not os.path.lexists(root / target), f"Collision: {target}")
        details = fingerprint(path)
        require(datetime.fromtimestamp(details["mtime"] / 1e9).date() < before, f"Recent file: {path}")
        records.append(dict(name=path.name, target=target.as_posix(), **details))
    summary = dict(root=str(root), before=before.isoformat(), files=total, bytes=size,
                   direct=direct, planned=len(records), moving_bytes=sum(r["size"] for r in records))
    with (report / "plan.json").open("x", encoding="utf-8") as stream:
        json.dump(dict(**summary, records=records), stream, indent=2)
    print(json.dumps(summary))


def paths(root, record):
    name = record["name"]
    relative = destination(name)
    require(relative and relative.as_posix() == record["target"], f"Unexpected target: {name}")
    parent = root
    for part in relative.parts[:-1]:
        parent /= part
        if os.path.lexists(parent):
            info = parent.lstat()
            require(stat.S_ISDIR(info.st_mode) and not linked(info), f"Unsafe folder: {parent}")
    return root / name, root / relative


def verify(path, record):
    require(all(record[key] == value for key, value in fingerprint(path).items()), f"Changed: {path}")


def execute(root, report, action):
    data = json.loads((report / "plan.json").read_text(encoding="utf-8"))
    records = data["records"]
    require(data["root"] == str(root) and data["planned"] == len(records), "Plan mismatch")
    require(len({r["name"].lower() for r in records}) == len(records), "Duplicate plan entries")
    require(action == "verify" or os.name == "nt", "Non-overwriting rename requires Windows")
    pending = []
    for record in records:
        source, target = paths(root, record)
        if action == "undo":
            source, target = target, source
        present = os.path.lexists(source)
        require(present != os.path.lexists(target), f"Missing or collision: {source.name}")
        verify(source if present else target, record)
        if present:
            pending.append(record)
    if action == "verify":
        require(not pending, f"{len(pending)} pending moves")
    for record in pending:
        source, target = paths(root, record)
        if action == "undo":
            source, target = target, source
        target.parent.mkdir(parents=True, exist_ok=True)
        paths(root, record)
        verify(source, record)
        source.rename(target)  # On Windows an existing target always raises FileExistsError.
        verify(target, record)
    result = dict(action=action, moved=len(pending), verified=len(records),
                  direct=sum(p.is_file() for p in root.iterdir()), time=datetime.now().isoformat())
    with (report / "history.jsonl").open("a", encoding="utf-8") as stream:
        print(json.dumps(result), file=stream)
    print(json.dumps(result))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["plan", "apply", "verify", "undo"])
    parser.add_argument("root", type=Path)
    parser.add_argument("report", type=Path)
    parser.add_argument("--before", type=date.fromisoformat)
    args = parser.parse_args()
    common = args.root.resolve(strict=True)
    output = args.report.resolve()
    require(not output.is_relative_to(common), "Keep reports outside Common/Files")
    if args.action == "plan":
        require(args.before is not None, "Specify --before YYYY-MM-DD")
        plan(common, output, args.before)
    else:
        execute(common, output, args.action)
