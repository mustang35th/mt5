"""Verify archive roundtrips, cleanup guards, recovery and safe ZIP members."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Probe"))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import archive_elliot_probe_files as archive
import import_elliot_wave_history as importer
from Persistence.test_track_elliot_wave_history import collection


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.common = self.root / "Common"
        self.prefix = "elliot-series-USDJPY-36000-123-"
        self.source = self.common / "ElliotAsOfProbe" / self.prefix
        self.source.mkdir(parents=True)
        collection(self.source)
        for path in list(self.source.iterdir()):
            data = path.read_text(encoding="utf-8").replace("series-", self.prefix)
            renamed = path.with_name(path.name.replace("series-", self.prefix))
            path.rename(renamed)
            renamed.write_text(data, encoding="utf-8")
        self.original = {p.name: p.read_bytes() for p in self.source.iterdir()}
        database = self.root / "study.sqlite"
        imported = importer.import_collection(self.source / (self.prefix + "index.csv"), database)
        report = self.root / "verified.json"
        archive.save(report, importer.verify_collection(database, imported["collection_id"]))
        self.inventory = self.root / "inventory.json"
        archive.save(self.inventory, [dict(index_name=self.prefix + "index.csv", id=imported["collection_id"],
                     import_status=imported["status"], source_hash=imported["source_hash"],
                     database=str(database), verification_reports=[str(report)])])
        self.plan = self.root / "plan.json"
        archive.prepare(self.common, self.inventory, self.plan)

    def run_info(self):
        return json.loads(self.plan.read_text())["runs"][0]

    def test_pack_cleanup_restore_preserves_db_source_identity(self):
        archive.pack(self.plan)
        zipped = Path(self.run_info()["archive"])
        self.assertEqual(archive.verify_zip(zipped)["expected"],
                         {name: hashlib.sha256(data).hexdigest() for name, data in self.original.items()})
        archive.cleanup(self.plan)
        self.assertFalse(self.source.exists())
        archive.cleanup(self.plan)
        restored = self.root / "restored"
        archive.restore(zipped, restored)
        self.assertEqual({p.name: p.read_bytes() for p in restored.iterdir()}, self.original)
        manifest = importer.build_manifest(restored / (self.prefix + "index.csv"))
        self.assertEqual(importer.digest(importer.canonical(manifest).encode()), archive.verify_zip(zipped)["source_hash"])

    def test_changed_source_prevents_pack(self):
        path = next(self.source.glob("*-points.csv"))
        path.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "source SHA"):
            archive.pack(self.plan)
        self.assertEqual(path.read_bytes(), b"changed")
        self.assertFalse(Path(self.run_info()["archive"]).exists())

    def test_changed_zip_prevents_cleanup(self):
        archive.pack(self.plan)
        with Path(self.run_info()["archive"]).open("ab") as stream:
            stream.write(b"changed")
        with self.assertRaisesRegex(ValueError, "ZIP changed"):
            archive.cleanup(self.plan)
        self.assertEqual(len(list(self.source.iterdir())), len(self.original))

    def test_cleanup_resumes_only_after_verified_state(self):
        with self.assertRaisesRegex(ValueError, "not all ZIPs verified"):
            archive.cleanup(self.plan)
        archive.pack(self.plan)
        state = json.loads(self.plan.read_text())
        state["runs"][0]["status"] = "CLEANING"
        archive.save(self.plan, state)
        next(self.source.iterdir()).unlink()
        archive.cleanup(self.plan)
        self.assertEqual(self.run_info()["status"], "ARCHIVED")

    def test_restore_refuses_existing_directory(self):
        archive.pack(self.plan)
        with self.assertRaisesRegex(ValueError, "must not exist"):
            archive.restore(Path(self.run_info()["archive"]), self.source)

    def test_cleanup_retries_transient_lock_and_rechecks_hash(self):
        path = self.root / "locked.csv"
        path.write_bytes(b"original")
        checksum = archive.digest(path)
        unlink = Path.unlink
        calls = []

        def locked_once(target):
            calls.append(target)
            if len(calls) == 1:
                raise PermissionError("scanner")
            unlink(target)

        with patch.object(Path, "unlink", locked_once), patch.object(archive.time, "sleep"):
            archive.remove_verified(path, checksum)
        self.assertEqual(len(calls), 2)
        self.assertFalse(path.exists())
        path.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "source changed"):
            archive.remove_verified(path, checksum)
        self.assertTrue(path.exists())

    def test_unsafe_zip_member_rejected(self):
        path = self.root / "unsafe.zip"
        with zipfile.ZipFile(path, "w") as stream:
            stream.writestr(archive.MANIFEST, json.dumps(dict(prefix=self.prefix,
                expected={"../escape.csv": "x"}, sizes={"../escape.csv": 1})))
            stream.writestr("../escape.csv", b"x")
        with self.assertRaisesRegex(ValueError, "invalid member"):
            archive.restore(path, self.root / "restore-unsafe")
        self.assertFalse((self.root / "restore-unsafe").exists())


if __name__ == "__main__":
    unittest.main()
