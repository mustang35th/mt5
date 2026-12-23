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
    if period == "H1":
        folder = ROOT / "Include/Mstng/Database/Dao/H1Ea"
    profile = (folder / f"{period}EaDbProfile.mqh").read_text(encoding="utf-8-sig")
    wrapper = (folder / f"{period}Ea{name}.mqh").read_text(encoding="utf-8-sig")
    parent = "Ea" + name
    if period == "H1" and name in ("TradeDao", "TradeEventDao"):
        parent += "Base"
        entity = "H1EaTradeEntity" if name == "TradeDao" else "H1EaTradeEventEntity"
        if f"<H1EaDbProfile, {entity}, H1EaTradeBarFields>" not in wrapper:
            raise AssertionError(f"Wrong bar mapping for {name}")
    if f"public {parent}<{period}EaDbProfile" not in wrapper:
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
        self.assertLess(audit.index("::beginOwned(fromHandle, fromRuns,"), audit.index("TradeDao::load"))
        self.assertIn("fromTrade.contextKey != fromRun.contextKey", audit)
        self.assertIn('fromTrade.status != "CLOSED"', audit)
        for period in SCHEMA_HASH:
            service = configured(period, "PersistenceService")
            for action in ("beginOwned", "beginClosedDealAudit"):
                self.assertIn("EaRunOwnershipGuard<RunEntity, EaRunDao<Profile, RunEntity>, EaTradeState, EaTradeDao<Profile> >::" + action, method(service, action))
            self.assertIn("this.beginOwned(fromRunId, true,", method(service, "saveEntry"))
            self.assertIn("this.beginOwned(fromRunId, fromRequireLease,", method(service, "saveTradeEvent"))

    def test_restore_and_lease_mapping_across_periods(self):
        reader = (COMMON / "EaRecoveryReader.mqh").read_text(encoding="utf-8-sig")
        pending = method(reader, "loadPendingRaw")
        self.assertIn('"pending_stop_loss_kind", fromBarColumn, "pending_stop_loss"', pending)
        self.assertIn("IntegerToString(size - 1)", pending)
        self.assertIn("CP_UTF8", pending)
        counts = method(reader, "loadSignalCounts")
        self.assertIn("GROUP BY signal_reference_time,signal_side", counts)
        self.assertIn("signalCount < 1 || signalCount > INT_MAX", counts)
        for period in ("M5", "M15", "H1"):
            if period == "H1":
                service = (ROOT / "Include/Mstng/Database/Service/H1EaPersistenceService.mqh").read_text(encoding="utf-8-sig")
                bar = "pending_stop_loss_h1_bar_time"
                self.assertIn("H1EaRunEntity, H1EaRunDao, H1EaTradeEntity, H1EaTradeDao", service)
            else:
                service = configured(period, "PersistenceService")
                bar = "pending_stop_loss_bar_time"
            prefix = period.lower() + "_ea_"
            for name, table in (("loadSignalCounts", "decisions"), ("loadPendingRaw", "trades"),
                                ("hasLease", "runs"), ("beginOwned", "runs"), ("beginClosedDealAudit", "runs")):
                self.assertIn('"' + prefix + table + '"', method(service, name))
            self.assertIn('"' + bar + '"', method(service, "loadPendingRaw"))
            self.assertIn("EaTransactionManager::begin(", method(service, "begin"))
            self.assertIn("EaTransactionManager::complete(", method(service, "complete"))

    def test_event_write_guards_and_publication_order(self):
        writer = (COMMON / "EaTradeEventWriter.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('fromReplayQueuedRequest && fromType != "ENTRY_REQUEST"', method(writer, "permits"))
        prepare = method(writer, "prepare")
        for token in ('existingEvent.tradeId != fromTrade.id', 'fromTrade.contextKey != fromContext',
                      'fromTrade.origin != "RECOVERED"', 'previous.contextKey != fromTrade.contextKey',
                      'previous.status == "CLOSED" && fromTrade.status != "CLOSED"'):
            self.assertIn(token, prepare)
        self.assertLess(prepare.index("fromEvent = existingEvent;"), prepare.index("TradeDao::update("))
        for path in (COMMON / "EaPersistenceService.mqh", ROOT / "Include/Mstng/Database/Service/H1EaPersistenceService.mqh"):
            save = method(path.read_text(encoding="utf-8-sig"), "saveTradeEvent")
            steps = ["::permits(", "this.beginOwned(", "this.resolveRecoveryUid(", "::prepare(",
                     "if (success && insert)", "this.insertEvent(event)", "this.complete(success,",
                     "fromTrade = trade;", "fromEvent = event;"]
            offsets = [save.index(step) for step in steps]
            self.assertEqual(offsets, sorted(offsets))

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

    def test_decision_column_order_and_null_defaults(self):
        shared = (COMMON / "EaDecisionFields.mqh").read_text(encoding="utf-8-sig")
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        for period in ("M5", "M15", "H1"):
            with self.subTest(period=period):
                if period == "H1":
                    path = ROOT / "Include/Mstng/Database/Dao/H1Ea/H1EaDecisionDao.mqh"
                    dao = path.read_text(encoding="utf-8-sig")
                    bar, field, size = "h1_bar_time", "h1BarTime", 42
                else:
                    dao = configured(period, "DecisionDao")
                    bar, field, size = "bar_time", "barTime", 24

                def projection(name):
                    expression = method(shared, name).strip().removeprefix("return ").removesuffix(";")
                    prefix = literal_sql(expression.replace("fromBarColumn", json.dumps(bar)))
                    wrapper = method(dao, name)
                    self.assertIn(f'::{name}("{bar}")', wrapper)
                    suffix = wrapper.split(")", 1)[1].strip().removeprefix("+").strip().removesuffix(";")
                    return prefix + literal_sql(suffix)

                columns, select = projection("columns"), projection("selectColumns")
                names = columns.split(",")
                self.assertEqual(len(names), size)
                self.assertEqual(names[5], bar)
                if period == "H1":
                    self.assertEqual(names[23], "mn1_direction")
                    self.assertEqual(names[40:], ["analysis_snapshot_text", "d1_ema200_direction"])
                else:
                    self.assertEqual(names[23:], ["analysis_snapshot_text"])
                values = method(dao, "values")
                self.assertIn(f"::values(fromEntity, fromEntity.{field})", values)
                self.assertEqual((method(shared, "values") + values).count("values +="), size)
                read = method(dao, "read")
                self.assertIn(f"::read(fromRequest, fromEntity, fromEntity.{field})", read)
                indices = re.findall(r"DatabaseColumn\w+\(fromRequest, (\d+),", method(shared, "read") + read)
                self.assertEqual(list(map(int, indices)), list(range(size)))

                sql = f"WITH sample({columns}) AS (VALUES ({','.join('?' for _ in names)})) SELECT {select} FROM sample"
                self.assertEqual(db.execute(sql, range(size)).fetchone(), tuple(range(size)))
                empty = db.execute(sql, [None] * size).fetchone()
                self.assertEqual((empty[3], empty[8], empty[11]), ("", 0, ""))
                self.assertEqual(empty[18:22], (sys.float_info.max, sys.float_info.max, 0.0, 0.0))
                if period == "H1":
                    self.assertEqual(empty[33:35], (-2147483648, -2147483648))
                    self.assertEqual(empty[41], "")

    def test_bar_fields_preserve_read_indices_and_write_targets(self):
        mappings = (
            ("TradeDao", "LastTrailEvaluatedBarTime", 21, "lastTrailEvaluatedBarTime", "lastTrailEvaluatedH1BarTime"),
            ("TradeDao", "PendingStopLossBarTime", 23, "pendingStopLossBarTime", "pendingStopLossH1BarTime"),
            ("TradeDao", "LastAppliedTrailBarTime", 29, "lastAppliedTrailBarTime", "lastAppliedTrailH1BarTime"),
            ("TradeEventDao", "BarTime", 20, "barTime", "h1BarTime"),
        )
        for period in ("M5", "M15", "H1"):
            path = COMMON / "EaTradeBarFields.mqh"
            if period == "H1":
                path = ROOT / "Include/Mstng/Database/Dao/H1Ea/H1EaTradeBarFields.mqh"
            fields = path.read_text(encoding="utf-8-sig")
            for name, key, index, intraday, hourly in mappings:
                with self.subTest(period=period, field=key):
                    source = configured(period, name)
                    member = hourly if period == "H1" else intraday
                    self.assertIn(f"return fromEntity.{member};", method(fields, "get" + key))
                    self.assertIn(f"DatabaseColumnLong(fromRequest, fromColumn, fromEntity.{member})",
                                  method(fields, "read" + key))
                    self.assertIn(f"BarFields::read{key}(fromRequest, {index}, fromEntity)", method(source, "read"))
                    getter = f"EaSql::optionalLong(BarFields::get{key}(fromEntity), 0)"
                    self.assertIn(getter, method(source, "values"))
                    if name == "TradeDao":
                        self.assertIn(getter, method(source, "update"))

    def test_recovery_uses_own_markers_and_bar_boundaries(self):
        writer = (COMMON / "EaTradeEventWriter.mqh").read_text(encoding="utf-8-sig")
        reader = (COMMON / "EaRecoveryReader.mqh").read_text(encoding="utf-8-sig")
        for period, seconds in (("M5", 300), ("M15", 900), ("H1", 3600)):
            with self.subTest(period=period):
                prefix = period.lower() + "_ea_"
                if period == "H1":
                    service = (ROOT / "Include/Mstng/Database/Service/H1EaPersistenceService.mqh").read_text(encoding="utf-8-sig")
                    self.assertIn('"H1_EA_PENDING_RAW_V1"', method(service, "loadPendingRaw"))
                else:
                    service = configured(period, "PersistenceService")
                    self.assertIn(f'"{period}" + "_EA_PENDING_RAW_V1"', method(service, "loadPendingRaw"))
                self.assertIn(f'"{period}", fromTrade, fromEvent', method(service, "resolveRecoveryUid"))
                for suffix in ("_EA_RECOVERY_SNAPSHOT_V1", "_EA_RECOVERY_V1|"):
                    self.assertIn(f'fromLabel + "{suffix}"', method(writer, "resolveRecoveryUid"))
                args = method(service, "loadCrossBlockedBar")
                self.assertIn(f'"{prefix}trade_events", "{prefix}trades",', args)
                self.assertIn(f'"{seconds}", fromContext, fromBar', args)
                body = method(reader, "loadCrossBlockedBar").replace("fromSeconds", f'"{seconds}"')
                body = body.replace("fromEvents", f'"{prefix}trade_events"').replace("fromTrades", f'"{prefix}trades"')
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
                for tick in (599, 600, 899, 900, 901, 3599, 3600, 3601):
                    db.execute(f"INSERT INTO {prefix}trade_events VALUES(1,?,'EXIT_REQUEST','cross')", (tick,))
                    self.assertEqual(db.execute(sql, ("test",)).fetchone(), (tick // seconds * seconds,))

    def test_run_lease_boundary_event_sequence_and_closed_marker(self):
        guard = (COMMON / "EaRunOwnershipGuard.mqh").read_text(encoding="utf-8-sig")
        writer = (COMMON / "EaTradeEventWriter.mqh").read_text(encoding="utf-8-sig")
        def extract(source, name, start, end):
            sql = method(source, name).split(start, 1)[1].split(end, 1)[0]
            for key, value in (("fromRuns", "runs"), ("fromEvents", "events"), ("fromTrades", "trades"),
                               ("EaSql::text(fromContext)", "?"), ("IntegerToString(fromNow)", "?"),
                               ("EaSql::text(fromRun.contextKey)", "?"), ("IntegerToString(fromEvent.tradeId)", "?"),
                               ("IntegerToString(fromTradeId)", "?")):
                sql = sql.replace(key, f'"{value}"')
            return literal_sql(sql)
        count = extract(guard, "countActive", "EaSql::scalar(fromHandle,", ", fromCount)")
        expire = extract(guard, "insertRun", "string sql =", ";")
        sequence = extract(writer, "insertEvent", "EaSql::scalar(fromHandle,", ", sequence)")
        clear = extract(writer, "clearAuditMarker", "string sql =", ";")
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.executescript("""
            CREATE TABLE runs(context_key, status, lease_expires_at, ended_at, error_text);
            INSERT INTO runs VALUES ('a','RUNNING',99,0,''),('a','RUNNING',100,0,''),
                                    ('a','RUNNING',101,0,''),('b','RUNNING',99,0,'');
            CREATE TABLE events(trade_id, sequence);
            INSERT INTO events VALUES (1,1),(1,3),(2,9);
            CREATE TABLE trades(id,last_error);
            INSERT INTO trades VALUES (1,'DEAL_EVENTS_PENDING'),(2,'OTHER'),(3,'DEAL_EVENTS_PENDING');
        """)
        self.assertEqual(db.execute(count, ("a", 100)).fetchone(), (1,))
        self.assertEqual(db.execute(expire, (100, "a", 100)).rowcount, 2)
        self.assertEqual(db.execute(sequence, (1,)).fetchone(), (4,))
        self.assertEqual(db.execute(sequence, (4,)).fetchone(), (1,))
        self.assertEqual(db.execute(clear, (1,)).rowcount, 1)
        self.assertEqual(db.execute(clear, (2,)).rowcount, 0)
        self.assertEqual(db.execute("SELECT last_error FROM trades ORDER BY id").fetchall(),
                         [("",), ("OTHER",), ("DEAL_EVENTS_PENDING",)])
