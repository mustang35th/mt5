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
from Common.test_m5_observation_history_reader import method, run_csharp

COMMON = ROOT / "Include/MstngEaCommon/Persistence"
# SHA-256 of the 4 CREATE TABLE and 25 CREATE INDEX statements before sharing (cbaf0f6a).
SCHEMA_HASH = {
    "M5": "6022df677d99766438be1ff49498d6a336488136da1cc4537bd66622a7871b6f",
    "M15": "3ff5e2c02025405da48cb04db6b910b7d1cf6c63a294752a907e5eb640e7502e",
}


def profile_folder(period):
    folder = ROOT / "Include" / f"Mstng{period}Ea" / "Persistence"
    if period == "H1":
        folder = ROOT / "Include/Mstng/Database/Dao/H1Ea"
    return folder


def for_period(period, source):
    """Resolve the fixed string getters in the MQL DB profile for this EA."""
    profile = (profile_folder(period) / f"{period}EaDbProfile.mqh").read_text(encoding="utf-8-sig")

    def resolve(match):
        body = method(profile, match.group(1))
        return re.fullmatch(r'\s*return\s+("[^"]+");\s*', body).group(1)

    return re.sub(r"Profile::(\w+)\(\)", resolve, source)


def configured(period, name):
    folder = profile_folder(period)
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

    return for_period(period, source)


def literal_sql(expression):
    if not re.fullmatch(r'\s*"[^"]*"(?:\s*\+\s*"[^"]*")*\s*', expression):
        raise AssertionError(f"Expected SQL string literals: {expression}")
    return "".join(map(json.loads, re.findall(r'"[^"]*"', expression)))


def table_sql(source):
    body = method(source, "createSql")
    if "EaDecisionSchema::" in body:
        schema = (COMMON / "EaDecisionSchema.mqh").read_text(encoding="utf-8-sig")

        def expand(match):
            fragment = method(schema, match[1]).split("return sql;")[0]
            return fragment.replace("fromBarColumn", match[2] or "")

        body = re.sub(r'sql \+= EaDecisionSchema::(columns|constraints)\(("[^"]+")?\);', expand, body)
    parts = re.findall(r'^\s*(?:string )?sql \+?= (.*);$', body, re.M)
    return "".join(map(literal_sql, parts))


def schema_sql(period, name):
    source = configured(period, name)
    indexes = re.findall(r'^\s*fromSql\[\d+\] = (.*);$', method(source, "indexSql"), re.M)
    return [table_sql(source), *map(literal_sql, indexes)]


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
        decision = (COMMON / "EaDecisionPersistence.mqh").read_text(encoding="utf-8-sig")
        trade = (COMMON / "EaTradePersistence.mqh").read_text(encoding="utf-8-sig")
        for period in ("M5", "M15", "H1"):
            for source, action, lease, context in (
                    (decision, "saveDecision", "true", "fromDecision"),
                    (trade, "saveEntry", "true", "fromDecision"),
                    (trade, "saveTradeEvent", "fromRequireLease", "fromTrade")):
                call = " ".join(method(for_period(period, source), action).split())
                self.assertIn(f'OwnershipGuard::beginOwned(fromHandle, "{period.lower()}_ea_runs", '
                              f'fromRunId, {lease}, {context}.contextKey, fromFailure)', call)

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
            session = for_period(period, (COMMON / "EaPersistenceSession.mqh").read_text(encoding="utf-8-sig"))
            for name, table in (("loadSignalCounts", "decisions"), ("loadSignalCount", "decisions"),
                                ("hasAuditGap", "runs"), ("hasLease", "runs")):
                self.assertIn(f"this.session.{name}(", method(service, name))
                self.assertIn('"' + prefix + table + '"', method(session, name))
            self.assertIn(f'"{prefix}trades"', method(service, "loadPendingRaw"))
            self.assertIn('"' + bar + '"', method(service, "loadPendingRaw"))
            if period == "H1":
                self.assertIn("EaTransactionManager::begin(", method(service, "begin"))
                self.assertIn("EaPersistenceSession<H1EaDatabaseContext,", service)
                self.assertIn("H1EaDbProfile, H1EaRunEntity,", service)
            else:
                self.assertIn("EaPersistenceSession<EaDatabaseContext<Profile, RunEntity, DecisionEntity>,", service)
            self.assertIn("EaRunPersistence<Profile, RunEntity, OwnershipGuard> runPersistence;", session)
            guard = ("EaRunOwnershipGuard<H1EaRunEntity, H1EaRunDao, H1EaTradeEntity, H1EaTradeDao>"
                     if period == "H1" else
                     "EaRunOwnershipGuard<RunEntity, EaRunDao<Profile, RunEntity>, EaTradeState, EaTradeDao<Profile> >")
            closed = for_period(period, (COMMON / "EaClosedDealPersistence.mqh").read_text(encoding="utf-8-sig"))
            self.assertIn(f"{guard} > closedDealPersistence;", service)
            for action in ("appendClosedDealEvent", "completeClosedDealAudit"):
                self.assertIn(f"this.closedDealPersistence.{action}(this.getHandle(),", method(service, action))
                self.assertIn(f'OwnershipGuard::beginClosedDealAudit(fromHandle, "{prefix}runs"', method(closed, action))
                self.assertIn("EaTransactionManager::complete(", method(closed, action))
            self.assertIn(f"{guard} > session;", service)
            for action in ("acquireRun", "heartbeat", "finishRun"):
                self.assertIn(f"this.session.{action}(", method(service, action))
                self.assertIn(f"this.runPersistence.{action}(this.getHandle(),", method(session, action))
            for member, action in (("decision", "saveDecision"), ("trade", "saveEntry"), ("trade", "saveTradeEvent")):
                self.assertIn(f"{guard} > {member}Persistence;", service)
                self.assertIn(f"this.{member}Persistence.{action}(this.getHandle(),", method(service, action))
            for action in ("open", "hasLease", "heartbeat", "finishRun", "saveDecision", "saveEntry",
                           "saveTradeEvent", "appendClosedDealEvent", "completeClosedDealAudit",
                           "loadPendingRaw", "loadClosedTradeForDealAudit"):
                self.assertIn("return this.applyResult(success, failure);", method(service, action))
            acquisition = method(service, "acquireRun")
            self.assertIn("this.session.acquireRun(fromRun, failure, beginFailure)", acquisition)
            self.assertIn("this.applyResult(success, failure, beginFailure)", acquisition)
            result = method(service, "applyResult")
            self.assertIn("if (fromSuccess)", result)
            self.assertIn("return this.session.clearError();", result)
            self.assertIn('this.lastError = ""', method(session, "clearError"))
            self.assertLess(result.index("this.fail(fromBeginFailure)"), result.index("this.fail(fromFailure)"))
            if period == "H1":
                self.assertIn("EaTransactionManager::complete(", method(service, "complete"))

    def test_trade_query_filters_and_latest_sequence(self):
        source = (COMMON / "EaTradeQuery.mqh").read_text(encoding="utf-8-sig")
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.execute("CREATE TABLE trades(context_key, status, position_identifier)")
        db.execute("CREATE TABLE events(trade_id, sequence, action_uid, event_type)")
        active = ["OPEN_PENDING", "OPEN_PARTIAL", "OPEN", "CLOSE_PENDING", "CLOSE_PARTIAL", "RECOVERY_REQUIRED"]
        db.executemany("INSERT INTO trades VALUES(?,?,?)",
                       [(ctx, status, pos) for ctx in ("ctx", "other") for status in active + ["CLOSED"]
                        for pos in ("A", "B")])
        db.executemany("INSERT INTO events VALUES(?,?,?,?)",
                       [(1, 5, "late", "DEAL_ADD"), (1, 2, "first", "DEAL_ADD"),
                        (1, 7, "first", "EXIT_REQUEST"), (2, 8, "other", "DEAL_ADD")])

        def select(columns, name, *args):
            expr = method(source, name).split("return ", 1)[1].split(";")[0]
            expr = re.sub(r"(?:EaSql::text|IntegerToString)\(from\w+\)", '"?"', expr)
            return db.execute("SELECT " + columns + " WHERE " + literal_sql(expr), args).fetchall()

        self.assertCountEqual(select("status FROM trades", "active", "ctx"), [(x,) for x in active * 2])
        self.assertEqual(select("* FROM trades", "closedByPosition", "ctx", "B"), [("ctx", "CLOSED", "B")])
        self.assertEqual(select("sequence FROM events", "eventByAction", "first", "DEAL_ADD"), [(2,)])
        self.assertEqual(select("sequence FROM events", "latestEvent", 1, "DEAL_ADD"), [(5,), (2,)])

    def test_closed_deal_scope_and_transaction_outcomes(self):
        key = (COMMON.parent / "Runtime/EaDealScopeKey.mqh").read_text(encoding="utf-8-sig")
        closed = (COMMON / "EaClosedDealPersistence.mqh").read_text(encoding="utf-8-sig")

        def audit_method(name):
            code = re.sub(r"(EaDealScopeKey|EaTransactionManager|OwnershipGuard|Profile|EaTradeEventWriter<[^>]+>)::",
                          "", method(closed, name))
            code = re.sub(r"\bevent\b", "evt", code)
            code = re.sub(r"(\s)run, trade, fromFailure", r"\1out run, out trade, fromFailure", code)
            return code.replace(", fromFailure)", ", ref fromFailure)").replace("trade, evt);", "trade, ref evt);")

        fixture = r"""
using System;
public class Fixture {
    struct RunEntity {public string sourceMode,accountServer,runUid; public long accountLogin;}
    struct TradeEntity {public string positionIdentifier;}
    struct EventEntity {public long tradeId; public string eventType,dealTicket,dealScopeKey,eventUid,positionIdentifier;}
    string mode,trace;
    int StringLen(string text){return text.Length;}
    string IntegerToString(long value){return value.ToString();}
    string runs(){return "runs";}
    string trades(){return "trades";}
    string tradeEvents(){return "events";}
    string build(bool fromTester,string fromServer,long fromLogin,string fromRunUid,string fromTicket){
""" + method(key, "build") + r"""
    }
    bool beginClosedDealAudit(int handle,string table,long runId,long id,out RunEntity run,
                              out TradeEntity trade,ref string failure){
        trace+="B";
        run=new RunEntity {sourceMode=mode=="tester"?"TESTER":"LIVE",accountServer="srv",accountLogin=42,runUid="run"};
        trade=new TradeEntity {positionIdentifier="pos"};
        if(mode=="owner"){failure="OWNER";return false;}
        return handle==7 && table=="runs" && runId==5 && id==9;
    }
    bool appendClosedDeal(int handle,string table,long runId,long id,string scope,TradeEntity trade,ref EventEntity evt){
        trace+="A";evt.tradeId=id;
        return mode!="insert" && table=="events" && scope==evt.eventUid;
    }
    bool clearAuditMarker(int handle,string table,long id){
        trace+="M";return table=="trades" && id==9 && mode!="marker";
    }
    bool complete(int handle,bool success,string reason,ref string failure){
        if(success && mode!="commit"){trace+="C";return true;}
        trace+="R";failure=reason;return false;
    }
    bool append(int fromHandle,long fromRunId,long fromTradeId,ref EventEntity fromEvent,ref string fromFailure){
""" + audit_method("appendClosedDealEvent") + r"""
    }
    bool clear(int fromHandle,long fromRunId,long fromTradeId,ref string fromFailure){
""" + audit_method("completeClosedDealAudit") + r"""
    }
    void check(string scenario,string steps,string reason){
        mode=scenario;trace="";
        string failure="",scope=mode=="tester"?"TESTER|run|1":"LIVE|srv|42|1";
        EventEntity evt=new EventEntity {eventType="DEAL_ADD",dealTicket="1",tradeId=0,
            eventUid=scope,dealScopeKey=mode=="scope"?"LIVE|srv|43|1":scope,
            positionIdentifier=mode=="position"?"other":"pos"};
        if(mode=="invalid")evt.eventType="ENTRY_REQUEST";
        bool ok=append(7,5,9,ref evt,ref failure);
        if(ok!=(reason=="") || evt.tradeId!=(ok?9:0) || trace!=steps || failure!=reason)
            throw new Exception(mode+" "+trace+" "+failure);
    }
    public string Run(){
        check("invalid","","CLOSED_DEAL_EVENT_INVALID");
        check("owner","B","OWNER");
        check("scope","BR","CLOSED_DEAL_EVENT_SCOPE_INVALID");
        check("position","BR","CLOSED_DEAL_EVENT_SCOPE_INVALID");
        check("insert","BAR","CLOSED_DEAL_EVENT_APPEND_FAILED");
        check("commit","BAR","CLOSED_DEAL_EVENT_APPEND_FAILED");
        check("live","BAC","");
        check("tester","BAC","");
        string reason="";
        mode="marker";trace="";
        if(clear(7,5,9,ref reason) || trace!="BMR" || reason!="CLOSED_DEAL_AUDIT_COMPLETE_FAILED")
            throw new Exception(trace+" "+reason);
        mode="success";trace="";
        if(!clear(7,5,9,ref reason) || trace!="BMC")throw new Exception(trace);
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))

    def test_acquisition_publishes_run_only_after_commit(self):
        source = (COMMON / "EaRunPersistence.mqh").read_text(encoding="utf-8-sig")
        code = re.sub(r"(EaSql|Profile|OwnershipGuard|EaTransactionManager)::", "", method(source, "acquireRun"))
        code = re.sub(r", (fromFailure|fromBeginFailure|activeCount|candidate)(?=[,)])", r", ref \1", code)
        fixture = r"""
using System;
public class Fixture {
    struct RunEntity {
        public long id;
        public string sessionUid,runUid,configHash,configText,analysisInputHash,analysisInputText,contextKey;
    }
    string mode,steps;
    bool isHash(string value){return value=="ok";}
    string hash(string value){return value;}
    string runs(){return "runs";}
    long TimeLocal(){return 100;}
    bool begin(int handle,ref string reason){
        steps+="B";
        if(mode!="begin")return true;
        reason="TRANSACTION_BEGIN_FAILED";return false;
    }
    bool countActive(int handle,string table,string key,long now,ref long count){
        steps+="Q";count=mode=="busy"?1:0;
        return mode!="read" && handle==7 && table=="runs" && key=="ctx" && now==100;
    }
    bool insertRun(int handle,string table,ref RunEntity row,long now){
        steps+="I";row.id=42;return mode!="insert";
    }
    void rollback(int handle){steps+="R";}
    bool complete(int handle,bool ok,string reason,ref string failure){
        if(ok && mode!="commit"){steps+="C";return true;}
        rollback(handle);failure=reason;return false;
    }
    bool acquire(int fromHandle,ref RunEntity fromRun,ref string fromFailure,ref string fromBeginFailure){
""" + code + r"""
    }
    void check(string scenario,string trace,string expected){
        mode=scenario;steps="";
        RunEntity row=new RunEntity {id=mode=="owned"?1:0,sessionUid="",runUid="ok",contextKey="ctx",
            configHash="ok",configText=mode=="hash"?"changed":"ok",analysisInputHash="ok",analysisInputText="ok"};
        long original=row.id;
        string failure="",detail="stale";
        bool ok=acquire(7,ref row,ref failure,ref detail);
        if(ok!=(mode=="success") || row.id!=(ok?42:original) || steps!=trace || failure!=expected ||
           detail!=(mode=="begin"?"TRANSACTION_BEGIN_FAILED":""))throw new Exception(mode+" "+steps+" "+failure);
    }
    public string Run(){
        check("hash","","RUN_HASH_INVALID");
        check("owned","","RUN_ALREADY_ACQUIRED_OR_BEGIN_FAILED");
        check("begin","B","RUN_ALREADY_ACQUIRED_OR_BEGIN_FAILED");
        check("read","BQR","RUN_CONTEXT_READ_FAILED");
        check("busy","BQR","RUN_CONTEXT_ALREADY_ACTIVE");
        check("insert","BQIR","RUN_LEASE_ACQUIRE_FAILED");
        check("commit","BQIR","RUN_LEASE_ACQUIRE_FAILED");
        check("success","BQIC","");
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))

    def test_run_heartbeat_and_finish_use_only_the_current_running_row(self):
        source = (COMMON / "EaRunPersistence.mqh").read_text(encoding="utf-8-sig")
        heartbeat = method(source, "heartbeat")
        self.assertIn('"SELECT changes()", changed) && changed == 1', heartbeat)
        self.assertLess(heartbeat.index("EaTransactionManager::complete("), heartbeat.index("fromRun.heartbeatAt ="))
        self.assertIn('fromStatus != "STOPPED" && fromStatus != "FAILED"', method(source, "finishRun"))

        def query(action, table):
            sql = method(source, action).split("string sql =", 1)[1].split(";", 1)[0]
            for token, value in (("Profile::runs()", table), ("IntegerToString((long)fromNow)", ":now"),
                                 ("IntegerToString((long)fromNow + 60)", "(:now + 60)"),
                                 ("IntegerToString(fromRun.id)", ":id"), ("IntegerToString(fromRunId)", ":id"),
                                 ("EaSql::text(fromStatus)", ":status"), ("IntegerToString(now)", ":now"),
                                 ("EaSql::text(fromError)", ":error")):
                sql = sql.replace(token, json.dumps(value))
            return literal_sql(sql)

        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        for period in ("M5", "M15", "H1"):
            table = literal_sql(for_period(period, "Profile::runs()"))
            self.assertEqual(table, period.lower() + "_ea_runs")
            update = query("heartbeat", table)
            finish = query("finishRun", table)
            db.executescript(f"""
                CREATE TABLE {table}(id, status, heartbeat_at, lease_expires_at, ended_at, error_text);
                INSERT INTO {table} VALUES (1,'RUNNING',40,100,0,''),(2,'RUNNING',41,101,0,'');
            """)
            self.assertEqual(db.execute(update, dict(id=1, now=100)).rowcount, 0)
            self.assertEqual(db.execute(update, dict(id=2, now=100)).rowcount, 1)
            self.assertEqual(db.execute(finish, dict(id=2, status="FAILED", now=102, error="init")).rowcount, 1)
            self.assertEqual(db.execute(update, dict(id=2, now=103)).rowcount, 0)
            self.assertEqual(db.execute(finish, dict(id=2, status="STOPPED", now=103, error="")).rowcount, 0)
            self.assertEqual(db.execute(f"SELECT * FROM {table} ORDER BY id").fetchall(),
                             [(1, "RUNNING", 40, 100, 0, ""), (2, "FAILED", 100, 160, 102, "init")])

    def test_decision_reuse_and_rollback(self):
        source = (COMMON / "EaDecisionPersistence.mqh").read_text(encoding="utf-8-sig")
        code = method(source, "saveDecision")
        code = re.sub(r"(EaSql|Profile|OwnershipGuard|DecisionDao|EaTransactionManager)::", "", code)
        code = code.replace("DecisionEntity existing;", "DecisionEntity existing = new DecisionEntity();")
        code = re.sub(r", (fromFailure|existing|found|candidate)(?=[,)])", r", ref \1", code)
        code = code.replace("matchesSnapshot(existing, ref candidate)", "matchesSnapshot(existing, candidate)")
        self.assertIn('Profile::barTimeColumn()', method(source, "loadDecision"))
        for period in ("M5", "M15", "H1"):
            if period == "H1":
                service = (ROOT / "Include/Mstng/Database/Service/H1EaPersistenceService.mqh").read_text(encoding="utf-8-sig")
                dao = (ROOT / "Include/Mstng/Database/Dao/H1Ea/H1EaDecisionDao.mqh").read_text(encoding="utf-8-sig")
                bar = "h1BarTime"
            else:
                service = configured(period, "PersistenceService")
                dao = configured(period, "DecisionDao")
                bar = "barTime"
            self.assertIn(f"fromRunId, fromDecision.{bar}, fromDecision, failure", method(service, "saveDecision"))
            self.assertIn("this.decisionPersistence.loadDecision(", method(service, "loadDecision"))
            if period == "M15":  # Same DAO and entity fields as M5.
                continue
            fixture = r"""
using System;
public class Fixture {
    struct DecisionEntity {
        public long id,runId;
        public string decision,contextKey,snapshotHash,analysisSnapshotText,d1Ema200Direction;
    }
    string mode,trace;
    string runs(){return "runs";}
    bool isHash(string hash){return hash=="valid";}
    bool beginOwned(int handle,string table,long run,bool lease,string key,ref string failure){
        trace+="B";
        if(mode=="lease"){failure="lost";return false;}
        return handle==7 && table=="runs" && run==2 && lease && key=="ctx";
    }
    bool loadDecision(int handle,string key,long bar,ref DecisionEntity row,ref bool found){
        trace+="L";
        found=mode=="reuse" || mode=="hash" || mode=="text" || mode=="d1";
        row=new DecisionEntity {id=1,runId=1,snapshotHash=mode=="hash"?"other":"valid",
            analysisSnapshotText=mode=="text"?"other":"snapshot",d1Ema200Direction=mode=="d1"?"SELL":"BUY"};
        return mode!="read" && key=="ctx" && bar==300;
    }
    bool matchesSnapshot(DecisionEntity fromExisting,DecisionEntity fromCandidate){
""" + method(dao, "matchesSnapshot") + r"""
    }
    bool insert(int handle,ref DecisionEntity row){trace+="I";row.id=3;return mode!="insert";}
    bool complete(int handle,bool ok,string reason,ref string failure){
        if(ok && mode!="commit"){trace+="C";return true;}
        trace+="R";failure=reason;return false;
    }
    bool save(int fromHandle,long fromRunId,long fromBar,ref DecisionEntity fromDecision,ref string fromFailure){
""" + code + r"""
    }
    void check(string scenario,string expected,long id,long run,string reason){
        mode=scenario;trace="";
        DecisionEntity row=new DecisionEntity {decision=mode=="entry"?"BUY":"SKIP",contextKey="ctx",
            snapshotHash=mode=="invalid"?"":"valid",analysisSnapshotText="snapshot",d1Ema200Direction="BUY"};
        string error="";
        bool ok=save(7,2,300,ref row,ref error);
        if(ok!=(id>0) || row.id!=id || row.runId!=run || error!=reason || trace!=expected)
            throw new Exception(mode+" "+trace+" "+error);
    }
    public string Run(bool h1){
        const string failed="DECISION_SAVE_FAILED";
        check("invalid","",0,0,"DECISION_HASH_INVALID");
        check("entry","",0,0,"ENTRY_REQUIRES_ATOMIC_TRADE");
        check("lease","B",0,0,"lost");
        foreach(string test in new[]{"read","hash","text"})check(test,"BLR",0,0,failed);
        foreach(string test in new[]{"insert","commit"})check(test,"BLIR",0,0,failed);
        check("new","BLIC",3,2,"");
        check("reuse","BLC",1,1,"");
        if(h1)check("d1","BLR",0,0,failed);
        return "PASS";
    }
}
"""
            flag = "$true" if period == "H1" else "$false"
            self.assertIn("PASS", run_csharp(fixture, f"(New-Object Fixture).Run({flag})"))

    def test_event_write_guards_and_publication_order(self):
        writer = (COMMON / "EaTradeEventWriter.mqh").read_text(encoding="utf-8-sig")
        self.assertIn('fromReplayQueuedRequest && fromType != "ENTRY_REQUEST"', method(writer, "permits"))
        prepare = method(writer, "prepare")
        for token in ('existingEvent.tradeId != fromTrade.id', 'fromTrade.contextKey != fromContext',
                      'fromTrade.origin != "RECOVERED"', 'previous.contextKey != fromTrade.contextKey',
                      'previous.status == "CLOSED" && fromTrade.status != "CLOSED"'):
            self.assertIn(token, prepare)
        self.assertLess(prepare.index("fromEvent = existingEvent;"), prepare.index("TradeDao::update("))
        shared = (COMMON / "EaTradePersistence.mqh").read_text(encoding="utf-8-sig")
        save = method(shared, "saveTradeEvent")
        steps = ["::permits(", "OwnershipGuard::beginOwned(", "this.resolveRecoveryUid(", "::prepare(",
                 "if (success && insert)", "this.insertEvent(fromHandle, event)", "::complete(fromHandle, success,",
                 "fromTrade = trade;", "fromEvent = event;"]
        offsets = [save.index(step) for step in steps]
        self.assertEqual(offsets, sorted(offsets))

    def test_trade_transactions_publish_only_committed_copies(self):
        shared = (COMMON / "EaTradePersistence.mqh").read_text(encoding="utf-8-sig")
        writer = (COMMON / "EaTradeEventWriter.mqh").read_text(encoding="utf-8-sig")

        def adapt(name):
            code = re.sub(r"(EaEntryWriter|EaTradeEventWriter)<[^>]+>::", "", method(shared, name))
            code = re.sub(r"(EaSql|Profile|OwnershipGuard|EaTransactionManager)::", "", code)
            code = re.sub(r"\bevent\b", "evt", code)
            code = code.replace("this.resolveRecoveryUid(trade,", "this.resolveRecoveryUid(ref trade,")
            return re.sub(r", (fromFailure|decision|trade|evt|insert)(?=[,)])", r", ref \1", code)

        fixture = r"""
using System;
public class Fixture {
    struct DecisionEntity { public long id; public string snapshotHash,contextKey,decision; }
    struct TradeEntity { public long id; public string status,contextKey,side; }
    struct EventEntity { public long id; public string eventType,eventUid; }
    string mode,trace;
    bool isHash(string hash){return hash=="ok";}
    string runs(){return "runs";}
    bool beginOwned(int handle,string table,long run,bool lease,string key,ref string failure){
        trace+=lease?"B":"A";
        if(mode=="lost"){failure="lost";return false;}
        return handle==7 && table=="runs" && key=="ctx" && run==2;
    }
    bool permits(string fromType,bool fromRequireLease,bool fromReplayQueuedRequest){
""" + method(writer, "permits") + r"""
    }
    bool prepare(int handle,long run,ref DecisionEntity row,ref TradeEntity trade,ref EventEntity evt){
        trace+="P";row.id=1;trade.id=2;evt.eventUid="request";return mode!="prepare";
    }
    bool prepare(int handle,long run,string key,ref TradeEntity trade,ref EventEntity evt,ref bool insert){
        trace+="P";trade.id=2;insert=mode!="duplicate";
        if(!insert)evt.id=4;
        return mode!="prepare";
    }
    bool resolveRecoveryUid(ref TradeEntity trade,ref EventEntity evt){
        trace+="U";evt.eventUid="uid"+trade.id;return mode!="uid";
    }
    bool insertEvent(int handle,ref EventEntity evt){trace+="I";evt.id=3;return mode!="insert";}
    bool complete(int handle,bool ok,string reason,ref string failure){
        if(ok && mode!="commit"){trace+="C";return true;}
        trace+="R";failure=reason;return false;
    }
    bool entry(int fromHandle,long fromRunId,ref DecisionEntity fromDecision,ref TradeEntity fromTrade,
               ref EventEntity fromEvent,ref string fromFailure){
""" + adapt("saveEntry") + r"""
    }
    bool save(int fromHandle,long fromRunId,ref TradeEntity fromTrade,ref EventEntity fromEvent,
              bool fromRequireLease,bool fromReplayQueuedRequest,ref string fromFailure){
""" + adapt("saveTradeEvent") + r"""
    }
    void check(string scenario,string type,string expected,string reason,bool lease=true,bool replay=false){
        mode=scenario;trace="";
        bool opening=type=="";
        DecisionEntity row=new DecisionEntity {snapshotHash=mode=="hash"?"":"ok",contextKey="ctx",decision="BUY"};
        long original=opening || mode=="new"?0:2;
        TradeEntity trade=new TradeEntity {id=original,status="OPEN_PENDING",contextKey="ctx",side=mode=="side"?"SELL":"BUY"};
        EventEntity evt=new EventEntity {eventType=opening?"ENTRY_REQUEST":type,eventUid="old"};
        string error="";
        bool ok=opening?entry(7,2,ref row,ref trade,ref evt,ref error):save(7,2,ref trade,ref evt,lease,replay,ref error);
        if(ok!=(reason=="") || reason!=error || trace!=expected || row.id!=(ok && opening?1:0)
           || trade.id!=(ok?2:original) || evt.id!=(ok?(mode=="duplicate"?4:3):0)
           || evt.eventUid!=(ok?(opening?"request":"uid2"):"old"))throw new Exception(mode+" "+trace+" "+error);
    }
    public string Run(){
        const string entryFailed="ENTRY_ATOMIC_SAVE_FAILED",eventFailed="TRADE_EVENT_ATOMIC_SAVE_FAILED";
        check("hash","","","DECISION_HASH_INVALID");
        check("side","","","ENTRY_SNAPSHOT_INVALID");
        check("lost","","B","lost");
        check("prepare","","BPR",entryFailed);
        check("insert","","BPIR",entryFailed);
        check("commit","","BPIR",entryFailed);
        check("success","","BPIC","");
        check("denied","ENTRY_REQUEST","","REQUEST_REQUIRES_LEASE",false,true);
        check("denied","EXIT_REQUEST","","REQUEST_REQUIRES_LEASE",false);
        check("replay","EXIT_REQUEST","AUPUIC","",false,true);
        check("lost","RECOVERY","B","lost");
        check("uid","RECOVERY","BUR","RECOVERY_UID_RESOLUTION_FAILED");
        check("new","RECOVERY","BPUIC","");
        check("prepare","RECOVERY","BUPR",eventFailed);
        check("insert","RECOVERY","BUPUIR",eventFailed);
        check("commit","RECOVERY","BUPUIR",eventFailed);
        check("duplicate","RECOVERY","BUPC","");
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Fixture).Run()"))

    def test_connection_settings_preserve_schema_gate_and_verify_readback(self):
        for period in ("M5", "M15"):
            code = method(configured(period, "DatabaseContext"), "open")
            settings = code.index("EaDatabaseSettings::apply(this.getHandle(), 5000)")
            self.assertLess(code.index("this.validateSchema()"), settings)
            self.assertLess(settings, code.index("this.createSchema()"))
        shared = (COMMON / "EaDatabaseSettings.mqh").read_text(encoding="utf-8-sig")
        code = method(shared, "apply").replace("EaSql::", "")
        for name in ("foreignKeys", "timeout", "journalMode"):
            code = code.replace(", " + name + ")", ", ref " + name + ")")
        source = r"""
using System;
public class Fixture {
    int step,fail,timeoutMs;
    string IntegerToString(int value){return value.ToString();}
    bool check(string sql){
        string[] expected={"PRAGMA foreign_keys=ON","PRAGMA busy_timeout="+timeoutMs,"PRAGMA journal_mode=WAL",
                           "PRAGMA foreign_keys","PRAGMA busy_timeout","PRAGMA journal_mode"};
        if(sql!=expected[step])throw new Exception(sql);
        return ++step!=fail;
    }
    bool execute(int handle,string sql){return check(sql);}
    bool scalar(int handle,string sql,ref long value){
        value=step==3?1:timeoutMs;
        if(step==3 && fail==7 || step==4 && fail==8)value++;
        return check(sql);
    }
    bool readText(int handle,string sql,ref string value){value=fail==9?"delete":"wal";return check(sql);}
    bool apply(int fromHandle,int fromBusyTimeoutMilliseconds){
""" + code + r"""
    }
    public string Run(){
        foreach(int timeout in new[]{0,250,5000}){
            timeoutMs=timeout;
            for(fail=0;fail<=9;fail++){
                step=0;
                if(apply(7,timeout)!=(fail==0)||step!=(fail>0&&fail<=6?fail:6))throw new Exception("settings "+fail);
            }
        }
        step=0;
        if(apply(7,-1)||step!=0)throw new Exception("negative timeout");
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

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

    def test_decision_reader_releases_request_and_distinguishes_absence_from_failure(self):
        reader = (COMMON / "EaDecisionReader.mqh").read_text(encoding="utf-8-sig")
        code = method(reader, "load").replace("DecisionDao::", "").replace("Profile::", "")
        source = r"""
using System;
public class Fixture {
    const int INVALID_HANDLE=-1,ERR_DATABASE_NO_MORE_DATA=42;
    int mode,finalized;
    string selectColumns(){return "id,decision";}
    string decisions(){return "decisions";}
    int DatabasePrepare(int handle,string sql){
        if(handle!=7 || sql!="SELECT id,decision FROM decisions WHERE id=1 LIMIT 1")throw new Exception(sql);
        return mode==0?INVALID_HANDLE:8;
    }
    void ResetLastError(){}
    int GetLastError(){return mode==1?ERR_DATABASE_NO_MORE_DATA:99;}
    bool DatabaseRead(int request){return mode>=3;}
    bool read(int request,object row){return mode==4;}
    void DatabaseFinalize(int request){if(request!=8)throw new Exception("handle");finalized++;}
    bool load(int fromHandle,string fromWhere,object fromEntity,ref bool fromFound){
""" + code + r"""
    }
    public string Run(){
        for(mode=0;mode<=4;mode++){
            bool found=true;finalized=0;
            bool ok=load(7,"id=1",new object(),ref found);
            if(ok!=(mode==1||mode==4)||found!=(mode==4)||finalized!=(mode==0?0:1))
                throw new Exception("query path "+mode);
        }
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(source, "(New-Object Fixture).Run()"))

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
                shared = for_period(period, (COMMON / "EaTradePersistence.mqh").read_text(encoding="utf-8-sig"))
                self.assertIn(f'"{period}", fromTrade, fromEvent', method(shared, "resolveRecoveryUid"))
                self.assertIn(f'"{prefix}trade_events", fromEvent', method(shared, "insertEvent"))
                for suffix in ("_EA_RECOVERY_SNAPSHOT_V1", "_EA_RECOVERY_V1|"):
                    self.assertIn(f'fromLabel + "{suffix}"', method(writer, "resolveRecoveryUid"))
                self.assertIn("this.session.loadCrossBlockedBar(fromContext, fromBar)", method(service, "loadCrossBlockedBar"))
                session = for_period(period, (COMMON / "EaPersistenceSession.mqh").read_text(encoding="utf-8-sig"))
                args = method(session, "loadCrossBlockedBar")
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
