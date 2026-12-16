"""Archive DB-verified probe collections, verify bytes, and restore on demand.

Prepare a plan from database-inventory.json; pack verifies every ZIP member.
Cleanup is a separate operation, permitted only for the exact verified archive
hash. Original CSVs are rehashed before removal. DBs/importer provenance stay intact.
"""
import argparse
from contextlib import closing
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import sqlite3
import time
import zipfile

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from import_elliot_wave_history import canonical
from relocate_elliot_probe_files import PATTERN, digest, require

MANIFEST = "archive-manifest.json"


def save(path, value):
    temp = path.with_suffix(path.suffix + ".tmp")
    temp.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    temp.replace(path)


def read_bytes(path):
    for attempt in range(6):
        try:
            return path.read_bytes()
        except PermissionError:
            if attempt == 5:
                raise
            time.sleep(0.1 * (attempt + 1))


def remove_verified(path, checksum):
    # A scanner can briefly lock a CSV after hashing; recheck before each retry.
    for attempt in range(6):
        try:
            require(not path.is_symlink() and digest(path) == checksum, "source changed before cleanup")
            path.unlink()
            return
        except PermissionError:
            if attempt == 5:
                raise
            time.sleep(0.1 * (attempt + 1))


def checked_paths(plan, run):
    root = Path(plan["common_root"]).resolve(strict=True)
    require(PATTERN.fullmatch(run["prefix"] + "index.csv") is not None
            and Path(run["prefix"]).name == run["prefix"], "invalid run prefix")
    source = Path(run["source"])
    archive = Path(run["archive"])
    require(source.resolve() == root / "ElliotAsOfProbe" / run["prefix"], "source path escapes run folder")
    require(archive.resolve().parent == root / "ElliotAsOfProbeArchives", "archive path escapes archive folder")
    require(archive.name == run["prefix"].rstrip("-") + ".zip", "archive name differs")
    require(not source.is_symlink() and not archive.is_symlink(), "symlink path")
    return source, archive


def check_names(prefix, names):
    require(all(PATTERN.fullmatch(name) is not None and name.startswith(prefix) for name in names), "invalid member name")


def prepare(common, inventory, plan_path):
    require(not plan_path.exists(), "plan already exists")
    common = common.resolve(strict=True)
    rows = json.loads(inventory.read_text(encoding="utf-8"))
    selected = {}
    for row in rows:
        if row["verification_reports"] and row["import_status"] in ("READY", "PARTIAL"):
            selected.setdefault(row["index_name"], row)
    plan = dict(version=1, common_root=str(common), created_utc=datetime.now(timezone.utc).isoformat(), runs=[])
    metadata = plan_path.parent / "manifests"
    metadata.mkdir(parents=True, exist_ok=True)
    for index_name, row in sorted(selected.items()):
        prefix = index_name.removesuffix("index.csv")
        source = common / "ElliotAsOfProbe" / prefix
        require(source.is_dir(), f"source missing: {source}")
        with closing(sqlite3.connect(Path(row["database"]).resolve().as_uri() + "?mode=ro", uri=True)) as db:
            raw, source_hash = db.execute("SELECT manifest_json,source_hash FROM wave_collections WHERE id=?", (row["id"],)).fetchone()
        manifest = json.loads(raw)
        require(hashlib.sha256(canonical(manifest).encode()).hexdigest() == source_hash == row["source_hash"], "DB manifest hash differs")
        require(manifest["collection_rows"][0]["status"] == "FINISHED", "collection unfinished")
        records = [manifest["index_file"], manifest["collection_file"]]
        if manifest.get("storage_format") == "MONTHLY_V1":
            records += manifest["monthly_files"]
        else:
            records += [record for snapshot in manifest["snapshots"] for record in snapshot["files"].values()]
        require(all(record["status"] == "PRESENT" for record in records), "missing/unreadable source in DB")
        expected = {record["name"]: record["sha256"] for record in records}
        require(len(expected) == len(records), "duplicate manifest filename")
        timing = source / (prefix + "timing.csv")
        if timing.exists():
            expected[timing.name] = digest(timing)
        check_names(prefix, expected)
        require({p.name for p in source.iterdir()} == set(expected), "source inventory differs")
        for report in row["verification_reports"]:
            require(Path(report).is_file(), "verification report missing")
        proof = dict(prefix=prefix, source_hash=source_hash, expected=expected,
                     database=row["database"], collection_id=row["id"],
                     verification_reports={name: digest(Path(name)) for name in row["verification_reports"]})
        proof_path = metadata / (prefix + "manifest.json")
        save(proof_path, proof)
        run = dict(prefix=prefix, source=str(source), archive=str(common / "ElliotAsOfProbeArchives" / (prefix.rstrip("-") + ".zip")),
                   proof=str(proof_path.resolve()), proof_sha256=digest(proof_path), files=len(expected), status="PLANNED")
        checked_paths(plan, run)
        require(not Path(run["archive"]).exists(), "archive already exists")
        plan["runs"].append(run)
    save(plan_path, plan)
    return dict(runs=len(plan["runs"]), files=sum(run["files"] for run in plan["runs"]))


def verify_zip(archive, proof=None):
    with zipfile.ZipFile(archive) as stream:
        metadata = json.loads(stream.read(MANIFEST))
        expected = metadata["expected"]
        check_names(metadata["prefix"], expected)
        entries = stream.infolist()
        require(len(entries) == len(expected) + 1 and {e.filename for e in entries} == set(expected) | {MANIFEST}, "ZIP inventory differs")
        if proof is not None:
            require(metadata["prefix"] == proof["prefix"] and expected == proof["expected"]
                    and metadata["source_hash"] == proof["source_hash"], "ZIP proof differs")
        for name, checksum in expected.items():
            data = stream.read(name)  # Decompression also validates ZIP CRC.
            require(hashlib.sha256(data).hexdigest() == checksum, f"ZIP SHA-256 differs: {name}")
            require(len(data) == metadata["sizes"][name], "ZIP size differs")
    return metadata


def pack(plan_path):
    plan = json.loads(plan_path.read_text(encoding="utf-8"))
    for run in sorted(plan["runs"], key=lambda row: row["files"]):
        if run["status"] in ("VERIFIED", "CLEANING", "ARCHIVED"):
            continue
        source, archive = checked_paths(plan, run)
        proof_path = Path(run["proof"])
        require(digest(proof_path) == run["proof_sha256"], "proof changed")
        proof = json.loads(proof_path.read_text(encoding="utf-8"))
        require({p.name for p in source.iterdir()} == set(proof["expected"]), "source inventory changed")
        archive.parent.mkdir(exist_ok=True)
        temp = archive.with_suffix(".partial.zip")
        if not archive.exists():
            if temp.exists():
                require(run["status"] == "PACKING", "unowned partial archive")
                temp.unlink()
            run["status"] = "PACKING"
            save(plan_path, plan)
            sizes = {}
            with zipfile.ZipFile(temp, "x", compression=zipfile.ZIP_DEFLATED, compresslevel=1, allowZip64=True) as stream:
                for index, (name, checksum) in enumerate(sorted(proof["expected"].items()), 1):
                    data = read_bytes(source / name)
                    require(hashlib.sha256(data).hexdigest() == checksum, f"source SHA-256 differs: {name}")
                    stream.writestr(name, data)
                    sizes[name] = len(data)
                    if index % 20000 == 0:
                        print(json.dumps(dict(phase="PACKING", prefix=run["prefix"], files=index)), flush=True)
                stream.writestr(MANIFEST, json.dumps(proof | {"version": 1, "sizes": sizes}, ensure_ascii=False))
            # Verify the complete temporary ZIP before publishing its final name.
            verify_zip(temp, proof)
            require(not archive.exists(), "archive collision")
            temp.rename(archive)
        else:
            require(run["status"] == "PACKING", "unowned archive")
            verify_zip(archive, proof)
        run.update(status="VERIFIED", archive_sha256=digest(archive), archive_bytes=archive.stat().st_size,
                   original_bytes=sum(verify_zip_sizes(archive).values()))
        save(plan_path, plan)
        print(json.dumps(dict(phase="ZIP_VERIFIED", prefix=run["prefix"], files=run["files"], bytes=run["archive_bytes"])), flush=True)
    return dict(status="VERIFIED", runs=len(plan["runs"]), files=sum(r["files"] for r in plan["runs"]))


def verify_zip_sizes(archive):
    with zipfile.ZipFile(archive) as stream:
        return json.loads(stream.read(MANIFEST))["sizes"]


def cleanup(plan_path):
    plan = json.loads(plan_path.read_text(encoding="utf-8"))
    require(all(run["status"] in ("VERIFIED", "CLEANING", "ARCHIVED") for run in plan["runs"]), "not all ZIPs verified")
    for run in sorted(plan["runs"], key=lambda row: row["files"]):
        if run["status"] == "ARCHIVED":
            continue
        source, archive = checked_paths(plan, run)
        require(digest(archive) == run["archive_sha256"], "verified ZIP changed")
        proof_path = Path(run["proof"])
        require(digest(proof_path) == run["proof_sha256"], "proof changed")
        proof = json.loads(proof_path.read_text(encoding="utf-8"))
        actual = {p.name for p in source.iterdir()} if source.exists() else set()
        require(actual <= set(proof["expected"]), "unexpected source file")
        if run["status"] == "VERIFIED":
            require(actual == set(proof["expected"]), "source files missing before cleanup")
        run["status"] = "CLEANING"
        save(plan_path, plan)
        for index, name in enumerate(sorted(actual), 1):
            path = source / name
            remove_verified(path, proof["expected"][name])
            if index % 20000 == 0:
                print(json.dumps(dict(phase="CLEANING", prefix=run["prefix"], files=index)), flush=True)
        if source.exists():
            source.rmdir()  # Empty run folder only; never recursive deletion.
        run["status"] = "ARCHIVED"
        save(plan_path, plan)
        print(json.dumps(dict(phase="ARCHIVED", prefix=run["prefix"], files=run["files"])), flush=True)
    return dict(status="ARCHIVED", runs=len(plan["runs"]), files=sum(r["files"] for r in plan["runs"]))


def restore(archive, destination):
    require(not destination.exists(), "restore destination must not exist")
    metadata = verify_zip(archive)
    destination.mkdir(parents=True)
    root = destination.resolve()
    with zipfile.ZipFile(archive) as stream:
        for name, checksum in metadata["expected"].items():
            path = root / name
            require(path.parent == root, "restore path escape")
            data = stream.read(name)
            require(hashlib.sha256(data).hexdigest() == checksum, "archive changed during restore")
            with path.open("xb") as target:
                target.write(data)
    return dict(status="RESTORED", files=len(metadata["expected"]), destination=str(root))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("prepare", "pack", "cleanup", "restore"))
    parser.add_argument("--plan", type=Path)
    parser.add_argument("--common", type=Path)
    parser.add_argument("--inventory", type=Path)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--destination", type=Path)
    args = parser.parse_args()
    if args.action == "prepare":
        result = prepare(args.common, args.inventory, args.plan)
    elif args.action == "pack":
        result = pack(args.plan)
    elif args.action == "cleanup":
        result = cleanup(args.plan)
    else:
        result = restore(args.archive, args.destination)
    print(json.dumps(result, ensure_ascii=False), flush=True)
