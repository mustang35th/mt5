"""Verify M5 and M15 SQLite v1 definitions and recovery queries without touching MT5 files."""
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import sys
import unittest

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/Database/Tests"))
from Common.test_m5_observation_history_reader import method

COMMON = ROOT / "Include/MstngEaCommon/Persistence"
# SHA-256 of the 4 CREATE TABLE and 25 CREATE INDEX statements before sharing (cbaf0f6a).
SCHEMA_HASH = {
    "M5": "6022df677d99766438be1ff49498d6a336488136da1cc4537bd66622a7871b6f",
    "M15": "3ff5e2c02025405da48cb04db6b910b7d1cf6c63a294752a907e5eb640e7502e",
}


def configured(period, name):
    """Resolve the fixed string getters in the MQL DB profile for this EA."""
    folder = ROOT / "Include" / f"Mstng{period}Ea" / "Persistence"
    profile = (folder / f"{period}EaDbProfile.mqh").read_text(encoding="utf-8-sig")
    wrapper = (folder / f"{period}Ea{name}.mqh").read_text(encoding="utf-8-sig")
    if f"public Ea{name}<{period}EaDbProfile" not in wrapper:
        raise AssertionError(f"Wrong profile for {period} {name}")
    source = (COMMON / f"Ea{name}.mqh").read_text(encoding="utf-8-sig")

    def resolve(match):
        body = method(profile, match.group(1))
        return re.fullmatch(r'\s*return\s+("[^"]+");\s*', body).group(1)

    return re.sub(r"Profile::(\w+)\(\)", resolve, source)


def literal_sql(expression):
    if not re.fullmatch(r'\s*"[^"]*"(?:\s*\+\s*"[^"]*")*\s*', expression):
        raise AssertionError(f"Expected SQL string literals: {expression}")
    return "".join(map(json.loads, re.findall(r'"[^"]*"', expression)))


def schema_sql(period, name):
    source = configured(period, name)
    parts = re.findall(r'^\s*(?:string )?sql \+?= (.*);$', method(source, "createSql"), re.M)
    indexes = re.findall(r'^\s*fromSql\[\d+\] = (.*);$', method(source, "indexSql"), re.M)
    return ["".join(map(literal_sql, parts)), *map(literal_sql, indexes)]


class IntradayEaPersistenceTest(unittest.TestCase):
    def test_run_ownership_and_transaction_boundaries(self):
        guard = (COMMON / "EaRunOwnershipGuard.mqh").read_text(encoding="utf-8-sig")
        transaction = (COMMON / "EaTransactionManager.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('"BEGIN IMMEDIATE"', method(transaction, "begin"))
        complete = method(transaction, "complete")
        self.assertLess(complete.index('fromSuccess && EaSql::execute(fromHandle, "COMMIT")'),
                        complete.index("GetLastError()"))
        self.assertLess(complete.index("GetLastError()"), complete.index("::rollback("))
        self.assertIn('"ROLLBACK"', method(transaction, "rollback"))
        owned = method(guard, "beginOwned")
        checks = ["EaTransactionManager::begin(", "run.contextKey == fromContext", "successors > 0",
                  "SNAPSHOT_OWNER_SUPERSEDED", "success && fromRequireLease",
                  'run.status == "RUNNING"', "run.leaseExpiresAt > (long)TimeLocal()", "RUN_SCOPE_OR_LEASE_LOST"]
        offsets = [owned.index(token) for token in checks]
        self.assertEqual(offsets, sorted(offsets))
        self.assertEqual(owned.count("EaTransactionManager::rollback("), 2)
        audit = method(guard, "beginClosedDealAudit")
        self.assertLess(audit.index("::beginOwned(fromHandle, fromRunId, false,"), audit.index("EaTradeDao<Profile>::load"))
        self.assertIn("fromTrade.contextKey != fromRun.contextKey", audit)
        self.assertIn('fromTrade.status != "CLOSED"', audit)
        for period in SCHEMA_HASH:
            service = configured(period, "PersistenceService")
            for action in ("beginOwned", "beginClosedDealAudit"):
                self.assertIn("EaRunOwnershipGuard<Profile, RunEntity>::" + action, method(service, action))
            self.assertIn("this.beginOwned(fromRunId, true,", method(service, "saveEntry"))
            self.assertIn("this.beginOwned(fromRunId, fromRequireLease,", method(service, "saveTradeEvent"))

    def test_v1_schema_and_strict_sqlite_comparison(self):
        for period, digest in SCHEMA_HASH.items():
            with self.subTest(period=period):
                configured(period, "DatabaseContext")
                statements = []
                for name in ("RunDao", "DecisionDao", "TradeDao", "TradeEventDao"):
                    statements.extend(schema_sql(period, name))
                self.assertEqual(len(statements), 29)
                self.assertEqual(hashlib.sha256("\n".join(statements).encode()).hexdigest(), digest)
                db = sqlite3.connect(":memory:")
                self.addCleanup(db.close)
                db.execute("PRAGMA foreign_keys=ON")
                for sql in statements:
                    db.execute(sql)
                actual = db.execute("SELECT sql FROM sqlite_schema WHERE name NOT GLOB 'sqlite_*'")
                self.assertEqual({row[0] for row in actual},
                                 {sql.replace("IF NOT EXISTS ", "").replace(";", "") for sql in statements})
                self.assertEqual(db.execute("PRAGMA integrity_check").fetchone(), ("ok",))

    def test_recovery_uses_own_markers_and_bar_boundaries(self):
        for period, seconds in (("M5", 300), ("M15", 900)):
            with self.subTest(period=period):
                service = configured(period, "PersistenceService")
                for name, suffix in (("loadPendingRaw", "_EA_PENDING_RAW_V1"),
                                     ("resolveRecoveryUid", "_EA_RECOVERY_SNAPSHOT_V1"),
                                     ("resolveRecoveryUid", "_EA_RECOVERY_V1|")):
                    self.assertIn(f'"{period}" + "{suffix}"', method(service, name))
                body = method(service, "loadCrossBlockedBar")
                start = body.index('"SELECT ')
                sql = literal_sql(body[start:body.index("EaSql::text(", start)].rstrip().removesuffix("+"))
                sql += "?" + literal_sql(body.split("EaSql::text(fromContext)", 1)[1].split(", bar);")[0].strip()[1:])
                db = sqlite3.connect(":memory:")
                self.addCleanup(db.close)
                prefix = period.lower() + "_ea_"
                db.execute(f"CREATE TABLE {prefix}trades(id INTEGER, context_key TEXT)")
                db.execute(f"CREATE TABLE {prefix}trade_events(trade_id,server_time,event_type,exit_intent_reason)")
                db.execute(f"INSERT INTO {prefix}trades VALUES(1,'test'),(2,'other')")
                db.execute(f"INSERT INTO {prefix}trade_events VALUES(2,9999,'EXIT_REQUEST','other')")
                for tick in (599, 600, 899, 900, 901):
                    db.execute(f"INSERT INTO {prefix}trade_events VALUES(1,?,'EXIT_REQUEST','cross')", (tick,))
                    self.assertEqual(db.execute(sql, ("test",)).fetchone(), (tick // seconds * seconds,))
