"""Exercise production correction DDL/SQL and extracted MQL direction checks.

SQLite fixtures are in memory only. This verifies the migration SQL and failure
boundaries under a Python transaction harness; the MQL history smoke script
additionally exercises the actual DAO/service/reader inside MT5.
"""

import ast
import re
import sqlite3
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/ExpertAdvisor/Tests"))
from Shared.test_h1_ea_tester_warmup_contract import code_only, method


def source(relative):
    return (ROOT / "Include/Mstng" / relative).read_text(encoding="utf-8-sig")


DAO = source("Database/Dao/Alert/ZigZagElliotAlertCorrectionDao.mqh")
MIGRATION = source("Database/Dao/Migration/Alert/ZigZagElliotAlertCorrectionTimeFrameMigration.mqh")
SERVICE = source("Database/Service/ZigZagElliotAlertPersistenceService.mqh")
READER = source("Database/Query/ZigZagElliotAlertHistoryReader.mqh")
CORRECTION = source("Database/Query/AlertCorrectionValidator.mqh")
BUILDER = source("ExpertAdvisor/Snapshot/Mtf3In3AlertSnapshotBuilder.mqh")
TABLE = "zigzag_elliot_alert_corrections"
CONSTANTS = dict(PERIOD_MN1=49153, PERIOD_W1=32769, PERIOD_D1=16408,
                 PERIOD_H4=16388, PERIOD_H1=16385, PERIOD_M15=15, PERIOD_M5=5, PERIOD_M1=1)
FRAMES = list(CONSTANTS.values())


def correction_ddl():
    statements = re.findall(r'\bsql\s*(?:\+=|=)\s*("(?:[^"\\]|\\.)*")\s*;', method(DAO, "createTable"))
    return "".join(ast.literal_eval(item) for item in statements)


def replacement_pairs():
    return [(ast.literal_eval(old), ast.literal_eval(new)) for old, new in re.findall(
        r'StringReplace\(tableSql,\s*("[^"]*"),\s*("[^"]*")\)', method(MIGRATION, "execute"))]


def legacy_ddl(version=7):
    ddl = correction_ddl()
    pairs = replacement_pairs()
    if len(pairs) != 4 or version not in (7, 8):
        raise AssertionError("Legacy constraint versions changed; update harness")
    for old, new in pairs[:2] if version == 7 else pairs[2:]:
        ddl = ddl.replace(new, old)
    return ddl


def migrate(connection, fail_after_drop=False):
    """Run the SQL extracted from production, retaining its transaction order."""
    ddl = connection.execute(f"SELECT sql FROM sqlite_master WHERE name='{TABLE}'").fetchone()[0]
    updated = ddl
    for old, new in replacement_pairs():
        updated = updated.replace(old, new)
    if updated == ddl:
        return
    foreign_keys = connection.execute("PRAGMA foreign_keys").fetchone()[0]
    connection.execute("PRAGMA foreign_keys=OFF")
    try:
        connection.execute("BEGIN")
        connection.execute(f"UPDATE {TABLE} SET alert_id=alert_id WHERE 0")
        objects = connection.execute("SELECT sql FROM sqlite_master WHERE tbl_name=? "
                                     "AND type IN ('index','trigger') AND sql IS NOT NULL ORDER BY type,name", (TABLE,)).fetchall()
        connection.execute(updated.replace(TABLE, TABLE + "_v9", 1))
        statements = re.findall(r'executeSql\(fromDatabaseHandle,\s*("[^"]*"), fromLogger\)', method(MIGRATION, "rebuildTable"))
        if len(statements) != 3:
            raise AssertionError("Migration SQL sequence changed; update harness")
        for literal in statements:
            sql = ast.literal_eval(literal)
            connection.execute(sql)
            if fail_after_drop and sql.startswith("DROP TABLE"):
                raise sqlite3.OperationalError("injected failure after old table drop")
        for (sql,) in objects:
            connection.execute(sql)
        if connection.execute("PRAGMA foreign_key_check").fetchall():
            raise sqlite3.IntegrityError("foreign key check failed")
        connection.commit()
    except Exception:
        connection.rollback()
        raise
    finally:
        connection.execute(f"PRAGMA foreign_keys={foreign_keys}")


def insert_correction(connection, alert_id, frame=0):
    values = {}
    for _, name, field_type, *_ in connection.execute(f"PRAGMA table_info({TABLE})"):
        values[name] = "" if field_type == "TEXT" else 0
    values.update(alert_id=alert_id, correction_status="NONE", selected_analysis="ORIGINAL")
    if frame:
        values.update(correction_status="APPLIED", correction_time_frame=frame,
                      original_direction="SELL", corrected_direction="BUY",
                      selected_analysis="CORRECTED", corrected_reference_point_time=100)
    connection.execute("INSERT INTO zigzag_elliot_alerts VALUES(?)", (alert_id,))
    placeholders = ",".join("?" for _ in values)
    connection.execute(f"INSERT INTO {TABLE}({','.join(values)}) VALUES({placeholders})", tuple(values.values()))


def translate_check(body, arguments):
    """Translate the small pure MQL direction validator, rejecting unknown code."""
    body = code_only(body)
    body = re.sub(r'ENUM_TIMEFRAMES\s+(\w+)\[\]\s*=\s*\{([^}]+)\};', r'\1 = [\2];', body)
    body = re.sub(r'for\s*\(int (\w+) = 0; \1 < ([^;]+); \1\+\+\)', r'for \1 in range(\2)', body)
    body = re.sub(r'\b(?:int|bool|string|ENUM_TIMEFRAMES)\s+(?=\w+\s*=)', '', body)
    body = body.replace("&&", " and ").replace("||", " or ").replace("ArraySize", "len")
    body = re.sub(r'!(?!=)', ' not ', body)
    body = re.sub(r'\btrue\b', 'True', body)
    body = re.sub(r'\bfalse\b', 'False', body)
    lines = [f"def extracted({arguments}):"]
    depth = 1
    statement = ""
    for token in re.split(r'([{};])', body):
        if token == "{":
            statement = " ".join(statement.split())
            if statement.startswith("else if "):
                statement = "elif " + statement[8:]
            if not (statement.startswith(("if ", "elif ", "for ")) or statement == "else"):
                raise AssertionError("Unknown block: " + statement)
            lines.append("    " * depth + statement + ":")
            depth += 1
            statement = ""
        elif token == "}":
            if statement.strip():
                raise AssertionError(statement)
            depth -= 1
        elif token == ";":
            lines.append("    " * depth + " ".join(statement.split()))
            statement = ""
        else:
            statement += token
    namespace = dict(CONSTANTS)
    namespace["PERIOD_CURRENT"] = 0
    if "ElliotTimeFrameRange::" in body:
        frames = source("Elliot/ElliotTimeFrameRange.mqh")
        order = re.search(r"supportedTimeFrames\[\]\s*=\s*\{([^}]+)\}", frames)[1]
        periods = [CONSTANTS[name] for name in re.findall(r"PERIOD_\w+", order)]
        namespace.update(at=periods.__getitem__, indexOf=periods.index)
        if "ElliotTimeFrameRange::countThrough" in body:
            namespace["countThrough"] = translate_check(method(frames, "countThrough"), "fromTimeFrame")
        if "ElliotTimeFrameRange::correctionCount" in body:
            namespace["correctionCount"] = translate_check(method(frames, "correctionCount"), "fromCurrentTimeFrame")
        lines = [line.replace("ElliotTimeFrameRange::", "").replace("(ENUM_TIMEFRAMES)", "") for line in lines]
    if "AlertCorrectionTimeFrame::isAllowed" in body:
        rule = source("Common/AlertCorrectionTimeFrame.mqh")
        namespace["isAllowed"] = translate_check(method(rule, "isAllowed"),
                                                 "fromCurrentTimeFrame, fromCorrectionTimeFrame")
        lines = [line.replace("AlertCorrectionTimeFrame::isAllowed", "isAllowed") for line in lines]
    if "AlertCorrectionTimeFrame::secondFromText" in body:
        rule = source("Common/AlertCorrectionTimeFrame.mqh")
        namespace["isAllowed"] = translate_check(method(rule, "isAllowed"), "fromCurrentTimeFrame, fromCorrectionTimeFrame")
        namespace["secondFromText"] = translate_check(method(rule, "secondFromText"), "fromCurrent, fromFirst, fromText")
        lines = [line.replace("AlertCorrectionTimeFrame::secondFromText", "secondFromText") for line in lines]
    if "pairSuffix(" in body:
        labels = {value: key[7:] for key, value in CONSTANTS.items()}
        namespace.update(isPair=translate_check(method(source("Common/AlertCorrectionTimeFrame.mqh"), "isPair"),
                                               "fromCurrent, fromFirst, fromSecond"),
                         pairSuffix=lambda a, b: f" [{labels[a]}+{labels[b]}補正]",
                         ArraySize=len, StringLen=len, StringSubstr=lambda text, start: text[start:])
    if "isAllowed(fromCurrent," in body:
        namespace["isAllowed"] = translate_check(method(source("Common/AlertCorrectionTimeFrame.mqh"), "isAllowed"),
                                                 "fromCurrentTimeFrame, fromCorrectionTimeFrame")
    exec("\n".join(lines), namespace)
    return namespace["extracted"]


class CorrectionMigrationTests(unittest.TestCase):
    def setUp(self):
        self.connection = sqlite3.connect(":memory:", isolation_level=None)
        self.connection.execute("PRAGMA foreign_keys=ON")
        self.connection.execute("CREATE TABLE zigzag_elliot_alerts(id INTEGER PRIMARY KEY)")

    def tearDown(self):
        self.connection.close()

    def create_legacy(self, version=7):
        self.connection.execute(legacy_ddl(version))
        self.connection.execute(f"ALTER TABLE {TABLE} ADD COLUMN preserved_note TEXT DEFAULT 'kept'")
        insert_correction(self.connection, 1)
        insert_correction(self.connection, 2, CONSTANTS["PERIOD_H4"])
        if version == 8:
            insert_correction(self.connection, 4, CONSTANTS["PERIOD_D1"])
        self.connection.execute(f"CREATE TABLE child(id INTEGER PRIMARY KEY, alert_id INTEGER REFERENCES {TABLE}(alert_id) ON DELETE CASCADE)")
        self.connection.execute("INSERT INTO child VALUES(91,2)")
        self.connection.execute(f"CREATE INDEX retained_index ON {TABLE}(selected_analysis)")
        self.connection.execute("CREATE TABLE audit(alert_id INTEGER)")
        self.connection.execute(f"CREATE TRIGGER retained_trigger AFTER UPDATE ON {TABLE} BEGIN INSERT INTO audit VALUES(NEW.alert_id); END")

    def test_fresh_schema_accepts_m15_and_preserves_old_choices(self):
        self.connection.execute(correction_ddl())
        for alert_id, frame in enumerate((0, CONSTANTS["PERIOD_M15"], CONSTANTS["PERIOD_H1"],
                                          CONSTANTS["PERIOD_H4"], CONSTANTS["PERIOD_D1"]), 1):
            insert_correction(self.connection, alert_id, frame)
        with self.assertRaises(sqlite3.IntegrityError):
            insert_correction(self.connection, 9, CONSTANTS["PERIOD_M5"])

    def check_migration_preserves_rows_children_objects_and_is_idempotent(self, version):
        self.create_legacy(version)
        before = self.connection.execute(f"SELECT * FROM {TABLE} ORDER BY alert_id").fetchall()
        migrate(self.connection)
        self.assertEqual(before, self.connection.execute(f"SELECT * FROM {TABLE} ORDER BY alert_id").fetchall())
        self.assertEqual([(91, 2)], self.connection.execute("SELECT * FROM child").fetchall())
        self.assertEqual([], self.connection.execute("PRAGMA foreign_key_check").fetchall())
        ddl = self.connection.execute(f"SELECT sql FROM sqlite_master WHERE name='{TABLE}'").fetchone()
        migrate(self.connection)
        self.assertEqual(ddl, self.connection.execute(f"SELECT sql FROM sqlite_master WHERE name='{TABLE}'").fetchone())
        self.assertEqual(1, self.connection.execute("PRAGMA foreign_keys").fetchone()[0])
        self.assertEqual(2, self.connection.execute("SELECT COUNT(*) FROM sqlite_master WHERE name IN ('retained_index','retained_trigger')").fetchone()[0])
        self.connection.execute(f"UPDATE {TABLE} SET selected_alert_text='kept' WHERE alert_id=2")
        self.assertEqual([(2,)], self.connection.execute("SELECT * FROM audit").fetchall())
        insert_correction(self.connection, 3, CONSTANTS["PERIOD_D1"])
        insert_correction(self.connection, 5, CONSTANTS["PERIOD_M15"])

    def test_schema7_migration_preserves_rows_children_objects_and_is_idempotent(self):
        self.check_migration_preserves_rows_children_objects_and_is_idempotent(7)

    def test_schema8_migration_preserves_rows_children_objects_and_is_idempotent(self):
        self.check_migration_preserves_rows_children_objects_and_is_idempotent(8)

    def check_failure_after_drop_rolls_back_everything_and_restores_fk(self, version):
        self.create_legacy(version)
        before = self.connection.execute(f"SELECT * FROM {TABLE} ORDER BY alert_id").fetchall()
        with self.assertRaises(sqlite3.OperationalError):
            migrate(self.connection, fail_after_drop=True)
        self.assertEqual(before, self.connection.execute(f"SELECT * FROM {TABLE} ORDER BY alert_id").fetchall())
        self.assertEqual([(91, 2)], self.connection.execute("SELECT * FROM child").fetchall())
        self.assertEqual(1, self.connection.execute("PRAGMA foreign_keys").fetchone()[0])
        self.assertEqual(0, self.connection.execute(f"SELECT COUNT(*) FROM sqlite_master WHERE name='{TABLE}_v9'").fetchone()[0])
        with self.assertRaises(sqlite3.IntegrityError):
            insert_correction(self.connection, 9, CONSTANTS["PERIOD_M15"])
        if version == 7:
            with self.assertRaises(sqlite3.IntegrityError):
                insert_correction(self.connection, 3, CONSTANTS["PERIOD_D1"])
        else:
            insert_correction(self.connection, 3, CONSTANTS["PERIOD_D1"])

    def test_schema7_failure_after_drop_rolls_back_everything_and_restores_fk(self):
        self.check_failure_after_drop_rolls_back_everything_and_restores_fk(7)

    def test_schema8_failure_after_drop_rolls_back_everything_and_restores_fk(self):
        self.check_failure_after_drop_rolls_back_everything_and_restores_fk(8)

    def test_disabled_fk_setting_is_preserved(self):
        self.create_legacy()
        self.connection.execute("PRAGMA foreign_keys=OFF")
        migrate(self.connection)
        self.assertEqual(0, self.connection.execute("PRAGMA foreign_keys").fetchone()[0])


class DirectionContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.direction = staticmethod(translate_check(method(SERVICE, "isAppliedDirectionValid"),
            "fromOriginal, fromCorrected, fromCorrection, fromCurrentTimeFrame"))
        cls.profile = staticmethod(translate_check(method(CORRECTION, "isCorrectionTimeFrameValid"),
            "fromCurrentTimeFrame, fromCorrectionTimeFrame"))

    def fixture(self, current, correction, buy):
        count = {1: 8, CONSTANTS["PERIOD_H1"]: 5, CONSTANTS["PERIOD_M15"]: 6}.get(current, 7)
        def frame(index, side):
            return SimpleNamespace(timeFrame=FRAMES[index], timeFrameOrder=index, isBuy=int(side),
                                   buySellLabel="BUY" if side else "SELL", latestElliotLabel="3")
        original = [frame(index, buy if timeframe != correction else not buy) for index, timeframe in enumerate(FRAMES[:count])]
        corrected = [frame(index, buy) for index in range(count)]
        metadata = SimpleNamespace(selectedAlertText="", correctionTimeFrame=correction, originalDirection="SELL" if buy else "BUY",
                                   correctedDirection="BUY" if buy else "SELL", selectedCurrentElliotLabel="3")
        return original, corrected, metadata

    def test_m5_m15_and_h1_both_sides_and_allowed_single_corrections(self):
        for current, corrections in ((CONSTANTS["PERIOD_M5"], ("PERIOD_D1", "PERIOD_H4", "PERIOD_H1", "PERIOD_M15")),
                                     (CONSTANTS["PERIOD_M15"], ("PERIOD_D1", "PERIOD_H4", "PERIOD_H1")),
                                     (CONSTANTS["PERIOD_H1"], ("PERIOD_D1", "PERIOD_H4"))):
            for correction in corrections:
                for buy in (False, True):
                    with self.subTest(current=current, correction=correction, buy=buy):
                        self.assertTrue(self.profile(current, CONSTANTS[correction]))
                        self.assertTrue(self.direction(*self.fixture(current, CONSTANTS[correction], buy), current))

    def test_pair_requires_exact_suffix_and_both_direction_changes(self):
        for current in (1, 5, 15, CONSTANTS["PERIOD_H1"]):
            for first in FRAMES[2:6]:
                for second in FRAMES[3:6]:
                    if not first > second > current:
                        continue
                    for buy in (False, True):
                        original, corrected, meta = self.fixture(current, first, buy)
                        names = {value: key[7:] for key, value in CONSTANTS.items()}
                        meta.selectedAlertText = f"signal [{names[first]}+{names[second]}補正]"
                        self.assertFalse(self.direction(original, corrected, meta, current))
                        row = original[FRAMES.index(second)]
                        row.isBuy = int(not buy)
                        row.buySellLabel = meta.originalDirection
                        self.assertTrue(self.direction(original, corrected, meta, current))
                        meta.selectedAlertText += "x"
                        self.assertFalse(self.direction(original, corrected, meta, current))

    def test_reject_two_opposing_legs_and_incorrect_shape(self):
        for current, correction, other in ((5, CONSTANTS["PERIOD_H4"], 4),
                                            (15, CONSTANTS["PERIOD_D1"], 3),
                                            (CONSTANTS["PERIOD_H1"], CONSTANTS["PERIOD_D1"], 3)):
            original, corrected, metadata = self.fixture(current, correction, True)
            original[other].isBuy = 0
            original[other].buySellLabel = "SELL"
            self.assertFalse(self.direction(original, corrected, metadata, current))
            original, corrected, metadata = self.fixture(current, correction, True)
            self.assertFalse(self.direction(original[:-1], corrected, metadata, current))
            corrected[0].isBuy = 0
            self.assertFalse(self.direction(original, corrected, metadata, current))

    def test_cross_profile_corrections_are_rejected(self):
        self.assertFalse(self.profile(CONSTANTS["PERIOD_H1"], CONSTANTS["PERIOD_H1"]))
        self.assertFalse(self.profile(CONSTANTS["PERIOD_M5"], CONSTANTS["PERIOD_W1"]))
        self.assertFalse(self.profile(CONSTANTS["PERIOD_M15"], CONSTANTS["PERIOD_M15"]))

    def test_m5_rejects_second_opposing_leg_for_every_correction(self):
        targets = (CONSTANTS["PERIOD_H4"], CONSTANTS["PERIOD_H1"], CONSTANTS["PERIOD_M15"])
        for target in targets:
            for other in targets:
                if other == target:
                    continue
                for buy in (False, True):
                    with self.subTest(target=target, other=other, buy=buy):
                        original, corrected, metadata = self.fixture(5, target, buy)
                        index = FRAMES.index(other)
                        for rows in (original, corrected):
                            rows[index].isBuy = int(not buy)
                            rows[index].buySellLabel = "SELL" if buy else "BUY"
                        self.assertFalse(self.direction(original, corrected, metadata, 5))

    def test_m5_d1_correction_rejects_another_opposing_lower_leg(self):
        for other in (3, 4, 5):
            for buy in (False, True):
                original, corrected, metadata = self.fixture(5, CONSTANTS["PERIOD_D1"], buy)
                for rows in (original, corrected):
                    rows[other].isBuy = int(not buy)
                    rows[other].buySellLabel = "SELL" if buy else "BUY"
                self.assertFalse(self.direction(original, corrected, metadata, 5))

    def test_m15_rejects_second_opposing_leg_for_every_correction(self):
        targets = (CONSTANTS["PERIOD_D1"], CONSTANTS["PERIOD_H4"], CONSTANTS["PERIOD_H1"])
        for target in targets:
            for other in targets:
                if other == target:
                    continue
                for buy in (False, True):
                    with self.subTest(target=target, other=other, buy=buy):
                        original, corrected, metadata = self.fixture(15, target, buy)
                        index = FRAMES.index(other)
                        for rows in (original, corrected):
                            rows[index].isBuy = int(not buy)
                            rows[index].buySellLabel = "SELL" if buy else "BUY"
                        self.assertFalse(self.direction(original, corrected, metadata, 15))

    def test_m15_h1_correction_preserves_current_direction(self):
        for buy in (False, True):
            original, corrected, metadata = self.fixture(15, CONSTANTS["PERIOD_H1"], buy)
            corrected[-1].isBuy = int(not buy)
            corrected[-1].buySellLabel = "SELL" if buy else "BUY"
            self.assertFalse(self.direction(original, corrected, metadata, 15))

    def test_m15_rejects_h1_direction_changed_or_opposing_entry(self):
        for buy in (False, True):
            original, corrected, metadata = self.fixture(15, CONSTANTS["PERIOD_D1"], buy)
            corrected[4].isBuy = int(not buy)
            corrected[4].buySellLabel = "SELL" if buy else "BUY"
            self.assertFalse(self.direction(original, corrected, metadata, 15))
            original[4].isBuy = corrected[4].isBuy
            original[4].buySellLabel = corrected[4].buySellLabel
            self.assertFalse(self.direction(original, corrected, metadata, 15))

    def test_source_wiring_uses_current_frame_and_selected_history(self):
        valid = method(SERVICE, "isCorrectionSnapshotValid")
        self.assertIn("fromCorrectedPoints, fromAlert.timeFrame", valid)
        self.assertIn("fromCorrection, fromAlert.timeFrame", valid)
        build = method(BUILDER, "isJudgmentSnapshotValid")
        self.assertIn("ElliotCorrectionOutput::matches", build)
        common = method(source("Elliot/Decision/ElliotCorrectionOutput.mqh"), "matches")
        self.assertIn("ElliotTimeFrameRange::correctionCount(current)", common)
        self.assertIn("fromOriginal.getElliot(current)", common)
        markers = method(source("Database/Query/AlertMarkerSqlBuilder.mqh"), "build")
        self.assertIn("CASE WHEN c.correction_status='APPLIED' AND c.selected_analysis='CORRECTED'", markers)
        self.assertNotIn("if (fromTimeFrame == PERIOD_H1)", markers)
        analysis = source("Database/Query/AlertAnalysisValidator.mqh")
        for owner, name in ((analysis, "validateAnalysis"), (CORRECTION, "validateComparison"),
                            (CORRECTION, "validateSelection"), (READER, "loadSnapshotRows")):
            self.assertNotIn("[6]", method(owner, name))


if __name__ == "__main__":
    unittest.main()
