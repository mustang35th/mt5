"""Execute parent migration/INSERT SQL from production sources in isolated SQLite.

No trading DB is opened. Native MQL compilation is checked separately.
"""
import hashlib
import json
import re
import sqlite3
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.timeframe_mapping import frame_columns
from Observation.Persistence import test_m5_observation_guard_contract as guard
from Observation.Persistence import test_m5_observation_price_movement_storage as movement
from Panel.test_jpy_pip_conversion import migration_columns

TABLE = movement.TABLE
SOURCE = guard.source(guard.DAO / "Migration/Observation/ZigZagElliotObservationParentWaveMigration.mqh")


def definitions():
    assert "ZigZagElliotParentWaveColumns::load(columnNames, columnDefinitions)" in SOURCE
    source = guard.source(guard.DAO / "Migration/ZigZagElliotParentWaveColumns.mqh")

    def array(name):
        body = re.search(r"string " + name + r"\[\]\s*=\s*\{([^}]+)\}", source)[1]
        return json.loads("[" + body + "]")

    names = array("columnNames")
    assert names == frame_columns("getParentWaveColumns").split(",")
    return list(zip(names, array("columnDefinitions"), strict=True))


def migrate(db, fail_after=None):
    for index, (name, kind) in enumerate(definitions()):
        if name not in movement.columns(db):
            db.execute(f"ALTER TABLE {TABLE} ADD COLUMN {name} {kind}")
        if index + 1 == fail_after:
            raise sqlite3.OperationalError("injected migration failure")


class ParentWaveStorageTests(unittest.TestCase):
    def setUp(self):
        self.fixture = guard.M5ObservationGuardContractTest()
        self.fixture.setUp()
        self.db = self.fixture.db
        self.addCleanup(self.db.close)
        movement.migrate(self.db)
        for name, kind in migration_columns():
            self.db.execute(f"ALTER TABLE {guard.OBS} ADD COLUMN {name} {kind}")
        observation = self.fixture.add_observation()
        self.fixture.insert(TABLE, observation_id=observation, time_frame=5, time_frame_order=0)
        self.db.commit()

    def test_nullable_old_rows_idempotence_and_exact_guard(self):
        before = list(self.db.execute(f"SELECT * FROM {TABLE}"))
        with self.db:
            migrate(self.db)
        names = [name for name, _ in definitions()]
        self.assertEqual((None,) * 12, self.db.execute(f"SELECT {','.join(names)} FROM {TABLE}").fetchone())
        self.assertEqual(before[0], self.db.execute(f"SELECT * FROM {TABLE}").fetchone()[:-12])
        self.assertTrue(guard.is_allowed(self.db))
        self.assertEqual(hashlib.sha256(guard.schema_text(self.db).encode()).hexdigest(), guard.expected_schema_hash("getParentWaveSchemaHash"))
        schema = guard.schema_text(self.db)
        with self.db:
            migrate(self.db)
        self.assertEqual(schema, guard.schema_text(self.db))
        self.db.execute(f"ALTER TABLE {TABLE} ADD COLUMN foreign_column INTEGER")
        self.assertFalse(guard.is_allowed(self.db))

    def test_transaction_failure_keeps_old_schema_and_rows(self):
        before = list(self.db.iterdump())
        with self.assertRaises(sqlite3.OperationalError):
            with self.db:
                self.db.execute("BEGIN")
                migrate(self.db, fail_after=4)
        self.assertEqual(before, list(self.db.iterdump()))
        self.assertTrue(guard.is_allowed(self.db))

    def test_actual_insert_order_preserves_zero_and_nullable_parent_values(self):
        migrate(self.db)
        sql, names, fields = movement.insert_contract(True, include_parent=True)
        self.assertEqual(len(fields), 108)
        self.assertEqual(names[-12:], [name for name, _ in definitions()])
        kinds = movement.columns(self.db)
        values = {field: ("text" if kinds[name] == "TEXT" else 1) for name, field in zip(names, fields, strict=True)}
        values.update(observationId=1, timeFrame=16385, timeFrameOrder=1, isAnchorTimeFrame=0,
                      parentInfoStatus="AVAILABLE", parentWaveIndex=3, parentWaveLabel="3", parentIsUptrend=-1,
                      parentPipsDiff=0, parentRatioStatus="AVAILABLE", parentRatioType="FE", parentRatio=0,
                      parentStartTime=100, parentEndTime=200, parentStartRate=150, parentEndRate=150)
        self.db.execute(sql, [values[field] for field in fields])
        self.assertEqual((0, 0), self.db.execute(f"SELECT parent_pips_diff,parent_ratio FROM {TABLE} ORDER BY id DESC LIMIT 1").fetchone())
        values.update(timeFrame=15, timeFrameOrder=2)
        for field in fields[-12:]:
            values[field] = None
        values.update(parentInfoStatus="NOT_APPLICABLE", parentRatioStatus="NOT_APPLICABLE")
        self.db.execute(sql, [values[field] for field in fields])
        self.assertEqual(("NOT_APPLICABLE", None, None), self.db.execute(f"SELECT parent_info_status,parent_ratio,parent_pips_diff FROM {TABLE} ORDER BY id DESC LIMIT 1").fetchone())
        self.assertFalse(self.db.execute("PRAGMA foreign_key_check").fetchall())


if __name__ == "__main__":
    unittest.main()
