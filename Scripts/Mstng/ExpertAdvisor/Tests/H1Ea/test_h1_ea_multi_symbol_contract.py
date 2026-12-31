"""Source contracts and extracted scheduler/routing checks without MT5 or broker operations."""

from pathlib import Path
import unittest
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import run_csharp
from Shared.test_h1_ea_tester_warmup_contract import with_h1_entry
from Shared.test_h1_ea_tester_warmup_contract import code_only, h1_multi_symbol_source, method


ROOT = Path(__file__).resolve().parents[5]


def scheduled_timer(source):
    body = code_only(method(source, "onTimer"))
    for name in ("selectScheduledCandidate", "processScheduledCandidate"):
        args = "candidate" if name == "selectScheduledCandidate" else "candidate, this.logSource(__FUNCTION__)"
        call = f"this.{name}({args});"
        if body.count(call) != 1:
            raise AssertionError(call)
        body = body.replace(call, code_only(method(source, name)))
    return body


class MultiSymbolPreparationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.scheduler = (ROOT / "Include/MstngEaCommon/Runtime/EaSymbolScheduler.mqh").read_text(encoding="utf-8-sig")
        cls.parent = h1_multi_symbol_source()
        cls.lifecycle = (ROOT / "Include/MstngH1Ea/Runtime/H1EaPersistenceLifecycle.mqh").read_text(encoding="utf-8-sig")
        cls.child = with_h1_entry((ROOT / "Include/MstngH1Ea/H1EaController.mqh").read_text(encoding="utf-8-sig"))
        cls.expert = (ROOT / "Experts/MstngH1EaAll.mq5").read_text(encoding="utf-8-sig")

    def test_shared_fixed_list_is_validated_before_allocating_children(self):
        body = code_only(method(self.parent, "initialize"))
        runtime = ROOT / "Include/MstngEaCommon/Runtime"
        registry = method((runtime / "EaSymbolRegistry.mqh").read_text(encoding="utf-8-sig"), "prepare")
        self.assertIn("fromSymbols.setAll();", registry)
        self.assertIn("fromSymbols.size() != fromCount", registry)
        self.assertIn("previousSymbol.symbolName == symbol.symbolName", registry)
        self.assertIn("CurrencyPairResolver::resolve(symbol.symbolName, CURRENCY_PAIR_EXACT_ONLY)", registry)
        self.assertLess(body.index("!this.prepareSymbols(symbols, sourceMode)"),
                        body.index("!this.registerSymbol(i, symbol)"))
        check = method(self.parent, "prepareSymbols")
        self.assertLess(check.index("fromSymbols.ensure(ArraySize(this.controllers))"),
                        check.index("return this.fail(registryError);"))
        self.assertIn("ControllerType *controllers[MSTNG_EA_SYMBOL_COUNT];", self.parent)
        register = method(self.parent, "registerSymbol")
        self.assertLess(register.index("new ControllerType()"), register.index("initializePreparation(fromSymbol)"))
        self.assertNotIn("strategy.initialize", register)
        self.assertNotIn("strategy.initialize", body)

    def test_session_preserves_h1_key_and_notification_lookup_order(self):
        runtime = ROOT / "Include/MstngEaCommon/Runtime"
        session = method((runtime / "EaMultiSymbolSession.mqh").read_text(encoding="utf-8-sig"), "create")
        init = method(self.parent, "initialize")
        prepare = method(self.parent, "prepareSymbols")
        self.assertLess(prepare.index("EaMultiSymbolSession::create(this.timeFrameLabel, fromSourceMode)"),
                        prepare.index("isHash(this.sessionUid)"))
        self.assertLess(init.index("this.prepareSymbols(symbols, sourceMode)"), init.index(".initializePersistencePreparation("))
        parts = ['fromTimeFrameLabel + "_EA_SESSION_V1|" + fromSourceMode', "ACCOUNT_SERVER", "ACCOUNT_LOGIN",
                 "ChartID()", "TimeLocal()", "GetTickCount64()", "GetMicrosecondCount()"]
        self.assertEqual([session.index(x) for x in parts], sorted(session.index(x) for x in parts))
        router = (runtime / "EaTradeTransactionRouter.mqh").read_text(encoding="utf-8-sig")
        explicit = method(router, "explicitSymbol")
        self.assertIn("fromTransaction.type == TRADE_TRANSACTION_REQUEST", explicit)
        self.assertLess(explicit.index("return fromRequest.symbol"), explicit.index("return fromTransaction.symbol"))
        route = method(self.parent, "onTradeTransaction")
        steps = ["EaTradeTransactionRouter::explicitSymbol", ".matchesTradeTransaction(",
                 "EaTradeTransactionRouter::resolveSymbol"]
        self.assertEqual([route.index(x) for x in steps], sorted(route.index(x) for x in steps))

    def test_preparation_registration_never_activates_trading_or_resources(self):
        body = code_only(method(self.child, "initializePreparation"))
        self.assertIn("this.started || this.preparationState.registered", body)
        self.assertIn("this.preparationState.symbolName = fromSymbol;", body)
        for forbidden in ("config.initialize", "strategy.", "persistence.", "executor.",
                          "instanceLock.", "this.started = true", "entryState."):
            self.assertNotIn(forbidden, body)
        self.assertIn("this.preparationState.registered", method(self.child, "initialize"))
        self.assertIn("if (!this.started || this.persistencePreparation)", method(self.child, "startTimer"))

    def test_only_parent_starts_timer_and_uses_scheduled_entry(self):
        body = scheduled_timer(self.parent)
        self.assertIn("!this.started || !this.timerStarted", body)
        self.assertEqual(body.count(".processPreparation();"), 1)
        for forbidden in ("processEntry(", "processTrail(",
                          ".onTick(", ".onTimer(", ".startTimer(", "OrderSend("):
            self.assertNotIn(forbidden, code_only(self.parent))
        self.assertIn("controller.onTick();", method(self.expert, "OnTick"))
        self.assertIn("controller.onTradeTransaction(", method(self.expert, "OnTradeTransaction"))
        self.assertIn("controller.onTimer();", method(self.expert, "OnTimer"))
        self.assertNotIn("EventSetTimer(", code_only(self.parent))
        self.assertIn("this.eventTimer.update(", method(self.parent, "updateEventTimer"))

    def test_waiting_or_failed_child_does_not_block_round_robin(self):
        body = scheduled_timer(self.parent)
        self.assertLess(body.index("this.scheduler.selectSymbol("), body.index(".processPreparation();"))
        choose = method(self.scheduler, "selectSymbol")
        self.assertIn("this.nextSymbolIndex = (symbolIndex + 1) % this.symbolCount", choose)
        self.assertIn("this.nextSymbolIndex = 0;", method(self.scheduler, "reset"))
        self.assertNotIn("while (", body)
        self.assertNotIn("Sleep(", body)

    def test_same_h1_trade_start_boundary_does_not_reuse_warmup_history(self):
        body = code_only(method(self.child, "processPreparation"))
        self.assertIn("bool beforeTradeStart = this.config.isBeforeTesterTradeStart(TimeCurrent())", body)
        self.assertIn("beforeTradeStart == this.preparationBeforeTradeStart", body)
        self.assertLess(body.index("this.preparationBeforeTradeStart = beforeTradeStart"),
                        body.index("this.strategy.prepareHistory(this.config.testerTradeStartTime)"))

    def test_history_retry_and_current_bar_validation_do_not_consume_signal(self):
        body = code_only(method(self.child, "processPreparation"))
        self.assertIn("this.preparationState.historyReady && this.strategy.isHistoryPrepared() && barTime > 0", body)
        self.assertIn("barTime == this.preparationState.h1BarTime", body)
        self.assertIn("if (!this.preparationState.resourcesInitialized)", body)
        self.assertIn("this.strategy.initialize(this.preparationState.symbolName)", body)
        self.assertIn("this.strategy.prepareHistory(this.config.testerTradeStartTime)", body)
        self.assertLess(body.index("barTime <= 0 || barTime != iTime("),
                        body.index("this.preparationState.historyReady = true;"))
        for forbidden in ("strategy.analyze", "strategy.evaluate", "entryState.",
                          "persistence.", "executor.", "EventSetTimer", "OrderSend"):
            self.assertNotIn(forbidden, body)

    def test_failure_and_shutdown_release_only_owned_timer_and_every_child(self):
        failure = code_only(method(self.parent, "fail"))
        self.assertIn("this.lastError = fromReason;", failure)
        self.assertIn("this.shutdown(REASON_INITFAILED);", failure)
        shutdown = code_only(method(self.parent, "shutdown"))
        self.assertRegex(shutdown, r"if\s*\(this.timerStarted\)\s*\{\s*EventKillTimer\(\);")
        self.assertIn("this.timerStarted = false;", shutdown)
        self.assertIn("i < ArraySize(this.controllers)", shutdown)
        self.assertLess(shutdown.index(".shutdown(fromReason);"), shutdown.index("delete this.controllers[i];"))
        self.assertIn("this.controllers[i] = NULL;", shutdown)
        child = code_only(method(self.child, "shutdown"))
        self.assertRegex(child, r"if\s*\(this.preparationState.registered && !this.protectionEnabled\)\s*\{\s*"
                         r"this.preparationBeforeTradeStart = false;\s*this.strategy.destroy\(\);\s*this.preparationState.reset\(\);\s*return;")

    def test_status_is_copied_and_invalid_index_clears_output(self):
        self.assertIn("fromState = this.preparationState;", method(self.child, "getPreparationState"))
        parent = code_only(method(self.parent, "getPreparationState"))
        self.assertLess(parent.index("fromState.reset();"), parent.index("if (!this.started"))
        self.assertIn("fromIndex < 0 || fromIndex >= ArraySize(this.controllers)", parent)

    def test_ea_cleans_up_on_init_failure_and_records_common_settings(self):
        init = code_only(method(self.expert, "OnInit"))
        self.assertIn("!controller.initialize(InpLotSize, InpMaxInitialStopLossPips, InpTesterTradeStartTime)", init)
        self.assertIn("|| !controller.startTimer()", init)
        self.assertLess(init.index("controller.shutdown(REASON_INITFAILED);"),
                        init.index("delete controller;"))
        self.assertIn("controller = NULL;", init)
        self.assertIn("controller.shutdown(fromReason);", method(self.expert, "OnDeinit"))
        self.assertIn("input double InpLotSize = 0.01;", code_only(self.expert))
        self.assertIn("input double InpMaxInitialStopLossPips = 100.0;", code_only(self.expert))
        self.assertIn("28通貨のH1エントリー・保護管理", self.expert)

    def test_all_locks_precede_parent_schema_and_all_runs(self):
        body = code_only(method(self.parent, "initialize"))
        self.assertLess(body.index(".initializePersistencePreparation("), body.index("database.open(databaseFileName, true)"))
        self.assertLess(body.index("database.close();"), body.index(".startPersistencePreparation()"))
        self.assertIn(".processPersistencePreparation();", body)
        self.assertIn('state.status == "LEASE_LOST"', method(self.parent, "initialize"))
        child = code_only(method(self.child, "initializePersistencePreparation"))
        self.assertIn("this.instanceLock.acquire(this.config.lockScope)", child)
        for forbidden in ("persistence.open", "strategy.initialize", "executor.", "EventSetTimer"):
            self.assertNotIn(forbidden, child)
        connect = method(self.lifecycle, "connectAndRestore")
        self.assertIn("this.openRun(this.config.databaseFileName, this.lockAcquiredAt,", connect)
        self.assertIn('this.persistencePreparation, "H1EaController.connectAndRestore"', connect)
        session = (ROOT / "Include/MstngEaCommon/Runtime/EaRunSession.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.run.id == 0 && !fromPreparation", method(session, "openRun"))

    def test_every_timer_maintains_all_leases_before_one_history_check(self):
        body = scheduled_timer(self.parent)
        self.assertLess(body.index(".processPersistencePreparation();"), body.index(".processPreparation();"))
        self.assertIn("i < ArraySize(this.controllers)", body)
        self.assertIn("this.maintainPersistence();", method(self.child, "processPersistencePreparation"))
        body = method(self.lifecycle, "maintainPersistence")
        self.assertIn("this.maintainLease(heartbeatSeconds, this.persistencePreparation,", body)
        self.assertLess(body.index("this.maintainLease("), body.index("this.beginMaintenance("))
        session = (ROOT / "Include/MstngEaCommon/Runtime/EaRunSession.mqh").read_text(encoding="utf-8-sig")
        body = method(session, "maintainLease")
        self.assertIn("fromPreparation && this.run.id > 0", body)
        self.assertIn("this.run.leaseExpiresAt <= now", body)
        self.assertIn("!this.leaseLost", body)

    def test_db_preparation_never_grants_or_dispatches_trading(self):
        for name in ("startTimer", "onTick", "onTimer", "processMaintenance",
                     "processProtection", "processTrail", "processEntry", "processTradeReconciliation",
                     "processWarmup", "canUseFastTesterWarmup", "onTradeTransaction"):
            self.assertIn("this.persistencePreparation", method(self.child, name), name)
        authority = code_only(method(self.lifecycle, "updateManagementAuthority"))
        self.assertIn("this.leaseLost || this.scheduledTickWarmup", authority)
        self.assertIn("(this.persistencePreparation && !this.protectionEnabled)", authority)
        body = code_only(method(self.lifecycle, "connectAndRestore"))
        branch = body.split("if (this.persistencePreparation) {", 1)[1].split("}", 1)[0]
        self.assertIn("this.executor.restoreFromDatabase()", branch)
        self.assertIn("return this.databaseReady;", branch)
        self.assertNotIn("reconcile", branch)
        executor = (ROOT / "Include/MstngEaCommon/Runtime/EaTradeExecutor.mqh").read_text(encoding="utf-8-sig")
        body = code_only(method(executor, "restoreFromDatabase"))
        for forbidden in ("OrderSend", "reconcile", "processPending", "saveTrade", "setManagementAuthority"):
            self.assertNotIn(forbidden, body)
        self.assertIn("loadActiveTrade(this.contextKey, this.trade, this.active)", body)

    def test_h1_unavailable_does_not_block_db_restore_but_decision_is_retried(self):
        body = code_only(method(self.lifecycle, "connectAndRestore"))
        self.assertIn("if (!this.persistencePreparation) {", body)
        self.assertLess(body.index("if (!this.persistencePreparation) {"), body.index("datetime currentBar = iTime"))
        decision = code_only(method(self.child, "restorePreparedDecision"))
        self.assertIn("barTime <= 0 || barTime == this.restoredDecisionBar", decision)
        self.assertLess(decision.index(".loadDecision("), decision.index("this.restoredDecisionBar = barTime"))
        self.assertIn("barTime != iTime(this.config.symbolName, PERIOD_H1, 0)", decision)
        self.assertIn("if (found)", decision)
        self.assertIn("this.entryState.finalize(barTime)", decision)

    def test_common_session_changes_run_identity_only_before_tester_context(self):
        config = (ROOT / "Include/MstngH1Ea/Config/H1EaConfig.mqh").read_text(encoding="utf-8-sig")
        body = method(config, "initialize")
        self.assertIn("this.initializeMarket(PERIOD_H1, 12, this.sessionUid)", body)
        initializer = (ROOT / "Include/MstngEaCommon/Config/EaConfigInitializer.mqh").read_text(encoding="utf-8-sig")
        market = method(initializer, "initializeMarket")
        self.assertIn("this.initializeIdentity(context.timeFrameLabel, fromSessionUid)", market)
        identity = method(initializer, "initializeIdentity")
        self.assertIn('string target = this.symbolName + "|" + fromTimeFrameLabel', identity)
        self.assertLess(identity.index('fromSessionUid + "|" + target'), identity.index('this.contextKey += this.runUid'))
        scope = identity.split('this.lockScope = ', 1)[1].split(';', 1)[0]
        self.assertNotIn("fromSessionUid", scope)
        self.assertNotIn("this.runUid", scope)
        canonical = method(config, "createCanonicalText")
        self.assertIn("ENTRY_ENABLED=1", canonical)
        self.assertNotIn("+ this.sessionUid", canonical)
        self.assertIn("this.run.sessionUid = this.config.sessionUid", method(self.child, "initializeRun"))

    def test_preparation_shutdown_finishes_own_run_without_trade_audit(self):
        body = code_only(method(self.child, "shutdown"))
        branch = body.split("if (this.persistencePreparation && !this.protectionEnabled) {", 1)[1].split("if (this.preparationState.registered", 1)[0]
        self.assertIn("this.persistence.finishRun(this.run.id, status, errorText)", branch)
        self.assertIn("this.instanceLock.release()", branch)
        self.assertIn("this.persistence.close()", branch)
        self.assertNotIn("executor.", branch)
        self.assertIn('status = "FAILED"', method(self.child, "shutdown"))
        self.assertIn("return;", branch)


    def test_protection_is_enabled_only_after_all_readiness_checks_and_timer_success(self):
        body = code_only(method(self.parent, "startTimer"))
        self.assertLess(body.index(".canEnableProtection()"), body.index("this.updateEventTimer(false)"))
        self.assertLess(body.index("this.timerStarted = true"), body.index(".enableProtection()"))
        for forbidden in ("reconcile", "processPending", "OrderSend"):
            self.assertNotIn(forbidden, method(self.child, "enableProtection"))
        self.assertIn("this.run.leaseExpiresAt > TimeLocal()", method(self.child, "canEnableProtection"))
        for name in ("onTick", "onTimer", "startTimer", "processEntry"):
            self.assertIn("!this.started || this.persistencePreparation", method(self.child, name))

    def test_all_protection_precedes_single_scheduled_analysis(self):
        body = scheduled_timer(self.parent)
        self.assertLess(body.index(".processPersistencePreparation()"), body.index(".processProtection(barTime)"))
        self.assertLess(body.index(".processProtection(barTime)"), body.index(".getPendingTrailBar()"))
        self.assertLess(body.index(".getPendingTrailBar()"), body.index(".processPreparation()"))
        self.assertEqual(body.count(".processScheduledTrail(trailBarTime)"), 1)
        self.assertIn("this.scheduler.selectSymbol(trailSymbolIndex, entrySymbolIndex)", body)
        choose = method(self.scheduler, "selectSymbol")
        self.assertIn("this.nextTrailSymbolIndex = (fromTrail + 1) % this.symbolCount", choose)
        self.assertLess(choose.index("return fromTrail;"), choose.index("if (fromEntry >= 0)"))

    def test_tick_never_analyzes_and_resumes_all_protection_after_fast_warmup(self):
        body = code_only(method(self.parent, "onTick"))
        self.assertIn("this.controllers[this.chartSymbolIndex]", body)
        self.assertIn("this.chartSymbolIndex < 0", body)
        self.assertIn("wasFastWarmup || !this.eventTimer.isNormalReady()", body)
        for forbidden in ("processEntry", "processTrail", "processPreparation", "EventSetTimer"):
            self.assertNotIn(forbidden, body)

    def test_trail_history_retry_and_bar_transition_are_checked(self):
        pending = code_only(method(self.child, "getPendingTrailBar"))
        self.assertIn("this.run.leaseExpiresAt <= TimeLocal()", pending)
        self.assertIn("barTime == this.lastTrailObservedBar", pending)
        scheduled = code_only(method(self.child, "processScheduledTrail"))
        self.assertIn("fromBarTime != this.getPendingTrailBar()", scheduled)
        self.assertIn("H1EaClock::milliseconds() + 30000", scheduled)
        self.assertLess(scheduled.index("!this.preparationState.historyReady"), scheduled.index("this.processTrail(fromBarTime)"))
        trail = code_only(method(self.child, "processTrail"))
        self.assertIn("trailSnapshot.h1BarTime != fromBarTime", trail)
        self.assertIn("iTime(this.config.symbolName, PERIOD_H1, 0) != fromBarTime", trail)

    def test_routing_has_no_magic_filter_or_inline_broker_reconciliation(self):
        body = code_only(method(self.parent, "onTradeTransaction"))
        self.assertIn(".queueTradeTransaction(", body)
        self.assertIn(".matchesTradeTransaction(", body)
        self.assertIn("this.requestAllReconciliation();", body)
        for forbidden in (".magic", ".reconcile(", ".processProtection(", ".processTrail(", "OrderSend"):
            self.assertNotIn(forbidden, body)
        queue = method(self.child, "queueTradeTransaction")
        self.assertIn('transaction.type != TRADE_TRANSACTION_REQUEST && transaction.symbol == ""', queue)
        self.assertIn("transaction.symbol = this.config.symbolName", queue)
        self.assertIn("this.executor.observeTradeTransaction", queue)

    def test_unknown_notification_schedules_full_deal_reconciliation(self):
        executor = (ROOT / "Include/MstngEaCommon/Runtime/EaTradeExecutor.mqh").read_text(encoding="utf-8-sig")
        body = code_only(method(executor, "requestReconciliation"))
        self.assertIn("this.closedDealAuditChecked || !this.closedDealAuditFull", body)
        self.assertIn("this.closedDealAuditFull = true", body)
        self.assertIn("this.nextPendingDealAuditTick = 0", body)
        self.assertNotIn("this.reconcile()", body)
        self.assertNotIn("History", body)

    def test_multi_quote_validation_is_opt_in_and_uses_own_symbol(self):
        executor = (ROOT / "Include/MstngEaCommon/Runtime/EaTradeExecutor.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.broker.readTick(this.requireCurrentQuote, this.profile.timeFrame, fromTick)",
                      method(executor, "readTick"))
        reader = (ROOT / "Include/MstngEaCommon/Runtime/EaBrokerStateReader.mqh").read_text(encoding="utf-8-sig")
        body = code_only(method(reader, "readTick"))
        self.assertIn("if (fromRequireQuote)", body)
        self.assertIn("iTime(this.symbolName, fromPeriod, 0)", body)
        self.assertIn("fromTick.time_msc > (long)TimeCurrent() * 1000 + 999", body)
        self.assertIn("fromTick.time_msc < (long)barTime * 1000", body)
        self.assertIn("this.executor.setRequireCurrentQuote(true)", method(self.child, "enableProtection"))


    def test_entry_activation_requires_protection_and_follows_timer_success(self):
        body = code_only(method(self.parent, "startTimer"))
        self.assertLess(body.index("this.updateEventTimer(false)"), body.index(".enableEntry()"))
        self.assertLess(body.index(".enableProtection()"), body.index(".enableEntry()"))
        body = code_only(method(self.child, "enableEntry"))
        self.assertIn("if (!this.protectionEnabled)", body)
        self.assertIn("H1EaClock::milliseconds() + 1000", body)
        self.assertNotIn("evaluateEntry", body)
        self.assertIn("this.entryEnabled = false", method(self.child, "shutdown"))

    def test_entry_waits_for_own_bar_restoration_history_and_quote(self):
        body = code_only(method(self.child, "processScheduledEntry"))
        for guard in ("!fromNormalTimerReady", "fromBarTime != this.getPendingEntryBar()",
                      "!this.preparationState.historyReady", "this.restoredDecisionBar != fromBarTime",
                      "this.preparationState.h1BarTime != fromBarTime", "!this.executor.hasCurrentEntryQuote(fromBarTime)"):
            self.assertLess(body.index(guard), body.index("this.evaluateEntry("))
        pending = code_only(method(self.child, "getPendingEntryBar"))
        self.assertIn("this.entryState.isFinalized(barTime)", pending)
        self.assertIn("this.config.isBeforeTesterTradeStart(TimeCurrent())", pending)
        self.assertIn("this.run.leaseExpiresAt <= TimeLocal()", pending)
        for forbidden in ("canEnter", "Spread", "hasPosition", "strategy.evaluate", "recordCount"):
            self.assertNotIn(forbidden, pending + body)

    def test_entry_and_trail_cannot_both_analyze_in_one_event(self):
        body = scheduled_timer(self.parent)
        self.assertIn("else if (entrySymbolIndex == symbolIndex && entryBarTime > 0)", body)
        self.assertEqual(body.count(".processScheduledEntry("), 1)
        self.assertLess(body.index(".processProtection(barTime)"), body.index(".getPendingEntryBar()"))
        self.assertLess(body.index(".restorePreparedDecision()"), body.index(".processScheduledEntry("))

    def test_trail_cannot_starve_entry_and_hour_rotation_is_deterministic(self):
        body = scheduled_timer(self.parent)
        self.assertIn("this.scheduler.beginCycle(TimeCurrent(), ArraySize(this.controllers), this.timeFrame)", body)
        self.assertIn("if (this.scheduler.canRunTrail())", body)
        self.assertIn("this.consecutiveTrailTasks < 2", method(self.scheduler, "canRunTrail"))
        choose = method(self.scheduler, "selectSymbol")
        self.assertIn("this.consecutiveTrailTasks++", choose)
        self.assertIn("this.nextEntrySymbolIndex = (fromEntry + 1) % this.symbolCount", choose)
        self.assertLess(choose.index("this.consecutiveTrailTasks = 0;"), choose.index("if (fromEntry >= 0)"))
        cycle = method(self.scheduler, "beginCycle")
        self.assertIn("(long)fromTime / PeriodSeconds(fromTimeFrame)", cycle)
        self.assertIn("(long)scheduleBar % this.symbolCount", cycle)
        body += code_only(self.scheduler)
        self.assertNotIn("GetTickCount", body)
        self.assertNotIn("MathRand", body)
        self.assertIn("bool preparationPending = this.isPreparationPending(candidateIndex);", body)
        self.assertIn("candidateBar > 0 || preparationPending", body)
        pending = method(self.parent, "isPreparationPending")
        self.assertIn("this.controllers[fromIndex].getPreparationState(state);", pending)
        self.assertIn("!state.resourcesInitialized || state.h1BarTime <= 0", pending)

    def test_scheduler_rotates_once_per_bar_and_yields_after_two_trails(self):
        def extract(name):
            return method(self.scheduler, name).replace("datetime", "long")

        fixture = r"""
using System;
public class Schedule {
    int symbolCount,nextSymbolIndex,nextTrailSymbolIndex,nextEntrySymbolIndex,consecutiveTrailTasks;
    long entryScheduleBar;
    int PeriodSeconds(int frame){return frame==16385?3600:frame*60;}
    void reset(){""" + extract("reset") + r"""}
    void beginCycle(long fromTime,int fromCount,int fromTimeFrame){""" + extract("beginCycle") + r"""}
    int entryIndex(int fromOffset){""" + extract("entryIndex") + r"""}
    int trailIndex(int fromOffset){""" + extract("trailIndex") + r"""}
    bool canRunTrail(){""" + extract("canRunTrail") + r"""}
    int selectSymbol(int fromTrail,int fromEntry){""" + extract("selectSymbol") + r"""}
    public string Run(){
        foreach(int frame in new int[]{16385,15,5}){
            reset();
            long period=PeriodSeconds(frame);
            beginCycle(27*period,28,frame);
            if(entryIndex(0)!=27 || entryIndex(1)!=0)throw new Exception("wrap");
            if(!canRunTrail() || selectSymbol(26,27)!=26 || trailIndex(0)!=27)throw new Exception("first trail");
            if(!canRunTrail() || selectSymbol(27,27)!=27 || trailIndex(0)!=0)throw new Exception("second trail");
            if(canRunTrail() || selectSymbol(-1,27)!=27 || !canRunTrail())throw new Exception("entry turn");
            for(int i=0;i<28;i++){
                beginCycle(28*period-1,28,frame);
                if(entryIndex(0)!=i || selectSymbol(-1,i)!=i)throw new Exception("same bar");
            }
            selectSymbol(-1,4);
            beginCycle(28*period,28,frame);
            if(entryIndex(0)!=0 || selectSymbol(-1,-1)!=0 || selectSymbol(-1,-1)!=1)
                throw new Exception("new bar or fallback");
        }
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Schedule).Run()"))

    def test_trade_notification_goes_to_one_child_or_schedules_reconciliation(self):
        def extract(name):
            return method(self.parent, name).replace("EaTradeTransactionRouter::", "")

        fixture = r"""
using System;
public class Dispatch {
    class Child {
        public string name;
        public bool matches;
        public int queued,rechecks;
        public string getSymbolName(){return name;}
        public bool matchesTradeTransaction(string tx,int req,string result){return matches;}
        public void queueTradeTransaction(string tx,int req,string result){queued++;}
        public void requestTradeReconciliation(){rechecks++;}
    }
    Child[] controllers={new Child{name="A"},new Child{name="B"}};
    bool started=true,timerStarted=true,fastWarmupActive=true;
    long lastWarmupPreparationTime=1;
    int restarts;
    int ArraySize(Child[] children){return children.Length;}
    string explicitSymbol(string tx,int req){return tx;}
    string resolveSymbol(string tx,int req,string result){return result;}
    void updateEventTimer(bool fast){if(!fast)restarts++;}
    int findSymbolIndex(string fromSymbol){""" + extract("findSymbolIndex") + r"""}
    void requestAllReconciliation(){""" + extract("requestAllReconciliation") + r"""}
    void dispatch(string fromTransaction,int fromRequest,string fromResult){""" + extract("onTradeTransaction") + r"""}
    void check(string symbol,string fallback,bool a,bool b,int first,int second,int all){
        controllers[0].matches=a;controllers[1].matches=b;
        foreach(Child child in controllers){child.queued=0;child.rechecks=0;}
        dispatch(symbol,0,fallback);
        if(controllers[0].queued!=first || controllers[1].queued!=second ||
            controllers[0].rechecks!=all || controllers[1].rechecks!=all)throw new Exception("routing");
    }
    public string Run(){
        check("B","A",true,false,0,1,0);
        if(restarts!=1 || fastWarmupActive || lastWarmupPreparationTime!=0)throw new Exception("resume");
        check("other","A",true,false,0,0,0);
        check("","B",true,false,1,0,0);
        check("","B",true,true,0,0,1);
        check("","A",false,false,1,0,0);
        check("","",false,false,0,0,1);
        timerStarted=false;
        check("A","",false,false,0,0,0);
        if(restarts!=1)throw new Exception("repeated resume");
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_csharp(fixture, "(New-Object Dispatch).Run()"))

    def test_entry_retry_is_throttled_and_tester_uses_simulated_clock(self):
        body = code_only(method(self.child, "processScheduledEntry"))
        self.assertIn("this.nextScheduledEntryTick = startedTick + 30000", body)
        self.assertIn("this.nextScheduledEntryTick = startedTick + 1000", body)
        self.assertLess(body.index("this.nextScheduledEntryTick = startedTick + 30000"),
                        body.index("!this.preparationState.historyReady"))
        pending = method(self.child, "getPendingEntryBar")
        self.assertIn("H1EaClock::milliseconds() < this.nextScheduledEntryTick", pending)
        clock_wrapper = (ROOT / "Include/MstngH1Ea/Runtime/H1EaClock.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("class H1EaClock : public EaClock", code_only(clock_wrapper))
        clock = (ROOT / "Include/MstngEaCommon/Runtime/EaClock.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("TimeCurrent()", method(clock, "milliseconds"))

    def test_changed_or_stale_quote_cannot_consume_judge_after_analysis(self):
        body = code_only(method(self.child, "evaluateEntry"))
        self.assertLess(body.index("this.strategy.analyze(snapshot)"), body.index("!this.executor.hasCurrentEntryQuote(barTime)"))
        self.assertLess(body.index("!this.executor.hasCurrentEntryQuote(barTime)"), body.index("this.strategy.evaluate(previousCount, snapshot)"))
        executor = (ROOT / "Include/MstngEaCommon/Runtime/EaTradeExecutor.mqh").read_text(encoding="utf-8-sig")
        body = code_only(method(executor, "hasCurrentEntryQuote"))
        self.assertIn("fromBarTime > TimeCurrent()", body)
        self.assertIn("TimeCurrent() >= fromBarTime + PeriodSeconds(this.profile.timeFrame)", body)
        self.assertIn("this.readTick(marketTick)", body)
        self.assertIn("iTime(this.symbolName, this.profile.timeFrame, 0) == fromBarTime", body)
        send = code_only(method(executor, "sendEntry"))
        self.assertIn("this.requireCurrentQuote && !this.hasCurrentEntryQuote(this.entryBar)", send)
        self.assertLess(send.index("!this.hasCurrentEntryQuote(this.entryBar)"), send.index("EaEntryOrderExecutor::send(request, result, this.trade)"))

    def test_shared_judge_count_safety_and_save_before_send_order_remains(self):
        body = code_only(method(self.child, "evaluateEntry"))
        chain = ["this.strategy.evaluate(previousCount, snapshot)", "this.entryState.recordCount(",
                 "this.entryState.finalize(barTime)", "this.applyEntrySafety(snapshot, decision)",
                 "this.executor.prepareEntry(decision, trade, event)",
                 "EaEntrySubmission::savePrepared(this.run.id, decision, this.persistence,",
                 "this.executor, trade, event)", "this.logDecision(decision)"]
        submission = (ROOT / "Include/MstngEaCommon/Runtime/EaEntrySubmission.mqh").read_text(encoding="utf-8-sig")
        save = code_only(method(submission, "savePrepared"))
        self.assertRegex(save, r"if\s*\(!fromPersistence\.saveEntry\(fromRunId, fromDecision, fromTrade, fromEvent\)\)"
                               r"\s*\{\s*return false;\s*\}\s*fromExecutor\.sendEntry\(fromTrade, fromEvent\);")
        self.assertEqual(save.count(".sendEntry("), 1)
        self.assertNotIn(".sendEntry(", body)
        self.assertEqual(sorted(body.index(part) for part in chain), [body.index(part) for part in chain])
        self.assertEqual(body.count("this.strategy.evaluate("), 1)
        self.assertIn("if (this.entryState.isFinalized(barTime))", body)

    def test_multi_config_records_timer_entry_and_no_global_cap(self):
        config = (ROOT / "Include/MstngH1Ea/Config/H1EaConfig.mqh").read_text(encoding="utf-8-sig")
        body = method(config, "createCanonicalText")
        for value in ('string testerEvaluationTrigger = "TICK"', 'testerEvaluationTrigger = "TIMER"',
                      "MULTI_SYMBOL_ENTRY", "GLOBAL_POSITION_LIMIT=0", "TRAIL2_ENTRY1_HOUR_ROTATE_V1"):
            self.assertIn(value, body)
        self.assertNotIn("PositionsTotal", method(self.child, "getPendingEntryBar"))


if __name__ == "__main__":
    unittest.main()
