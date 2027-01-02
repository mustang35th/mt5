"""Static wiring checks for the H1 EA warmup gate and fixed H1 entry configuration.

These tests inspect the real MQL sources. They do not execute MQL, MT5,
analysis, strategy decisions, database writes, or broker operations.
Boundary/state behavior is covered separately by the MQL SmokeTest sources;
compiling those sources is not a substitute for running them in MT5.

Run with: python -B -m unittest discover -s Scripts/Mstng/ExpertAdvisor
          -p test_h1_ea_tester_warmup_contract.py -v
"""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[5]
CONFIG = ROOT / "Include/MstngH1Ea/Config/H1EaConfig.mqh"
INITIALIZER = ROOT / "Include/MstngEaCommon/Config/EaConfigInitializer.mqh"
CONTROLLER = ROOT / "Include/MstngH1Ea/H1EaController.mqh"
EXPERT = ROOT / "Experts/MstngH1Ea.mq5"
STRATEGY = ROOT / "Include/MstngH1Ea/Strategy/H1EaStrategy.mqh"
ANALYZER = ROOT / "Include/MstngEaCommon/Strategy/EaWaveAnalyzer.mqh"
PREPARATION = ROOT / "Include/MstngEaCommon/Strategy/EaAnalysisPreparation.mqh"
EXECUTOR = ROOT / "Include/MstngEaCommon/Runtime/EaTradeExecutor.mqh"
EVENT_TIMER = ROOT / "Include/MstngEaCommon/Runtime/EaEventTimer.mqh"
PERSISTENCE = ROOT / "Include/Mstng/Database/Service/H1EaPersistenceService.mqh"


def code_only(source: str) -> str:
    """Mask comments/literals without changing character offsets."""
    tokens = re.compile(
        r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'',
        re.DOTALL,
    )
    return tokens.sub(lambda match: re.sub(r"[^\n]", " ", match.group()), source)


def block_end(masked: str, opening: int) -> int:
    depth = 0
    for offset in range(opening, len(masked)):
        if masked[offset] == "{":
            depth += 1
        elif masked[offset] == "}":
            depth -= 1
            if depth == 0:
                return offset
    raise AssertionError("Unterminated MQL block")


def h1_multi_symbol_source() -> str:
    """Follow the actual H1 parent and inherited multi-symbol event methods."""
    parent = (CONTROLLER.parent / "H1EaMultiSymbolController.mqh").read_text(encoding="utf-8-sig")
    base = (ROOT / "Include/MstngEaCommon/Runtime/EaMultiSymbolController.mqh").read_text(encoding="utf-8-sig")
    types = "EaMultiSymbolController<H1EaController, H1EaEventTimer, H1EaOperationLogger, H1EaMonitorState>"
    if "class H1EaMultiSymbolController : public " + types not in parent or types + '(PERIOD_H1, "H1")' not in parent:
        raise AssertionError("Missing H1 multi-symbol specialization")
    if "class EaMultiSymbolController : public EaMultiSymbolMetrics<LoggerType, MonitorState>" not in base:
        raise AssertionError("Missing multi-symbol metrics")
    return parent + "\n" + base


def with_h1_entry(controller: str) -> str:
    """Expand the actual call sites so ordering tests follow the H1 controller hierarchy."""
    if "class H1EaController : public H1EaEntryController" not in controller:
        raise AssertionError("Missing H1 entry controller")
    source = (CONTROLLER.parent / "Runtime/H1EaEntryController.mqh").read_text(encoding="utf-8-sig")
    if "class H1EaEntryController : public H1EaPersistenceLifecycle" not in source:
        raise AssertionError("Missing H1 persistence lifecycle")
    for call, name, args in (
        ("this.submitDecision(decision);", "submitDecision", {"fromDecision": "decision"}),
        ("this.finalizeEntry(barTime, snapshot);", "finalizeEntry", {"fromBarTime": "barTime", "fromSnapshot": "snapshot"}),
    ):
        if source.count(call) != 1:
            raise AssertionError(call)
        body = method(source, name)
        for param, actual in args.items():
            body = re.sub(r"\b" + param + r"\b", actual, body)
        source = source.replace(call, body)
    return controller + "\n" + source


def method(source: str, name: str) -> str:
    masked = code_only(source)
    signature = re.search(
        r"(?m)^[ \t]*(?:(?:static|virtual)\s+)*"
        r"(?:(?:bool|void|int|long|ulong|double|datetime|string|color|ENUM_TIMEFRAMES|H1\w+Mode)\s+)?"
        + re.escape(name) + r"\s*\([^;{}]*?\)\s*(?:const\s*)?(?:override\s*)?\{",
        masked,
    )
    if signature is None:
        raise AssertionError(f"Missing MQL method: {name}")
    opening = signature.end() - 1
    return source[opening + 1:block_end(masked, opening)]


def normal_run_input_body():
    """Keep existing policy assertions while normalizing only the moved input names."""
    source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunInputBuilder.mqh").read_text(encoding="utf-8-sig")
    body = method(source, "createInputText")
    for name in ("Common", "M1", "M5", "H1", "M15", "Strength", "StrengthSource"):
        helper = "append" + name + "Settings"
        args = "inputText, fromConfig" + (", fromTimeFrame" if name == "Strength" else "")
        body = body.replace(f"{helper}({args});", method(source, helper))
    # Expand shared string fragments, keeping the original key and ordering assertions.
    for helper, params in (("Wave", ("fromPrefix", "fromHigher", "fromCurrent")),
                           ("Ema200", ("fromPrefix", "fromPolicy")),
                           ("DirectionalStrength", ("fromPrefix",))):
        name = f"append{helper}Settings"
        for call in re.finditer(rf"{name}\(inputText, ([^)]*)\);", body):
            fragment = method(source, name)
            for param, arg in zip(params, call[1].split(", "), strict=True):
                fragment = fragment.replace(param, arg)
            body = body.replace(call[0], re.sub(r'"\s*\+\s*"', "", fragment))
    return body.replace("fromConfig.", "this.config.").replace(
        "fromTimeFrame", "this.marketContext.timeFrame")


class TesterWarmupWiringTests(unittest.TestCase):
    """Source contracts only: no simulated claim of running the Controller."""

    @classmethod
    def setUpClass(cls):
        cls.config = CONFIG.read_text(encoding="utf-8-sig")
        cls.retry = (CONTROLLER.parent / "Runtime/H1EaAnalysisRetryState.mqh").read_text(encoding="utf-8-sig")
        cls.lifecycle = (ROOT / "Include/MstngH1Ea/Runtime/H1EaPersistenceLifecycle.mqh").read_text(encoding="utf-8-sig")
        cls.controller = with_h1_entry(CONTROLLER.read_text(encoding="utf-8-sig"))
        cls.event_timer = EVENT_TIMER.read_text(encoding="utf-8-sig")
        cls.expert = EXPERT.read_text(encoding="utf-8-sig")
        cls.strategy = STRATEGY.read_text(encoding="utf-8-sig")
        cls.analyzer = ANALYZER.read_text(encoding="utf-8-sig")
        cls.preparation = PREPARATION.read_text(encoding="utf-8-sig")
        cls.executor = EXECUTOR.read_text(encoding="utf-8-sig")
        cls.persistence = PERSISTENCE.read_text(encoding="utf-8-sig")

    def test_program_version_changes_without_new_inputs(self):
        self.assertRegex(self.expert, r'#property\s+version\s+"1\.14"')
        self.assertIn('return "1.14";', method(self.config, "getProgramVersion"))
        self.assertEqual(
            re.findall(r"(?m)^input\s+(?:double|datetime|int|bool|string)\s+(\w+)\s*=", self.expert),
            ["InpLotSize", "InpMaxInitialStopLossPips", "InpTesterTradeStartTime"],
        )

    def test_input_is_forwarded_through_controller_to_config(self):
        self.assertRegex(
            self.expert,
            r"input\s+datetime\s+InpTesterTradeStartTime\s*=\s*D'2026\.01\.01 00:00'\s*;",
        )
        self.assertRegex(
            code_only(method(self.expert, "OnInit")),
            r"controller\.initialize\([^;]*\bInpTesterTradeStartTime\b",
        )
        self.assertRegex(
            code_only(method(self.controller, "initialize")),
            r"this\.config\.initialize\([^;]*\bfromTesterTradeStartTime\b",
        )

    def test_live_initialization_keeps_effective_start_zero(self):
        self.assertIn('this.initializeRuntime(PERIOD_H1, "mstng-h1-ea", fromTesterTradeStartTime)',
                      method(self.config, "initialize"))
        body = code_only(method(INITIALIZER.read_text(encoding="utf-8-sig"), "initializeRuntime"))
        zero_assignment = body.index("this.testerTradeStartTime = 0;")
        tester_branch = re.search(r"if\s*\(this\.isTester\)\s*\{", body)
        self.assertIsNotNone(tester_branch)
        self.assertLess(zero_assignment, tester_branch.start())
        branch_end = block_end(body, tester_branch.end() - 1)
        branch = body[tester_branch.end():branch_end]
        self.assertIn("this.testerTradeStartTime = fromTesterTradeStartTime;", branch)
        self.assertEqual(body.count("this.testerTradeStartTime = fromTesterTradeStartTime;"), 1)

    def test_gate_uses_current_time_strict_before_with_zero_disabled(self):
        body = re.sub(r"\s+", "", code_only(method(INITIALIZER.read_text(encoding="utf-8-sig"), "isBeforeTesterTradeStart")))
        self.assertEqual(
            body,
            "returnthis.isTester&&this.testerTradeStartTime>0&&fromTime<this.testerTradeStartTime;",
        )

    def test_entry_gate_returns_before_any_entry_state_or_decision_work(self):
        body = code_only(method(self.controller, "evaluateEntry"))
        gate = re.search(
            r"\A\s*if\s*\(this\.config\.protectionOnly\)\s*\{\s*return;\s*\}\s*"
            r"if\s*\(this\.scheduledTickWarmup\)\s*\{\s*return;\s*\}\s*"
            r"if\s*\(this\.config\.isBeforeTesterTradeStart\(TimeCurrent\(\)\)\)\s*\{",
            body,
        )
        self.assertIsNotNone(gate)
        end = block_end(body, gate.end() - 1)
        warmup_branch = body[gate.end():end]
        self.assertRegex(warmup_branch, r"this\.processTesterWarmup\(\);\s*return;")
        self.assertNotIn("entryState", warmup_branch)
        for operation in (
            "this.entryState.observe(", "this.entryState.recordCount(",
            "this.entryState.finalize(", "this.strategy.evaluate(",
            "this.buildDecision(", "this.enqueueDecision(", "this.executor.prepareEntry(",
            "EaEntrySubmission::savePrepared(",
        ):
            self.assertGreater(body.index(operation), end, operation)

    def test_warmup_prepares_history_once_per_h1_without_analysis_or_judge(self):
        body = code_only(method(self.controller, "processTesterWarmup"))
        self.assertIn("PERIOD_H1", body)
        self.assertRegex(body, r"barTime\s*==\s*this\.lastWarmupBar")
        assignment = body.index("this.lastWarmupBar = barTime;")
        self.assertLess(assignment, body.index("this.strategy.prepareHistory(this.config.testerTradeStartTime)"))
        self.assertEqual(body.count("this.strategy.prepareHistory("), 1)
        for forbidden in (
            "entryState", "strategy.evaluate", "persistence.", "executor.",
            "buildDecision", "initializeDecision", "enqueueDecision", "flushDecisions", "strategy.analyze",
            "EaEntrySubmission::", "EaEntrySafety::",
        ):
            self.assertNotIn(forbidden, body)

    def test_history_preparation_never_authorizes_stale_strategy_evaluation(self):
        prepare = code_only(method(self.preparation, "prepareHistory"))
        self.assertIn("this.isPrepared = false;", prepare)
        self.assertIn("this.handlePool == NULL || !this.historyPreparation.prepare(fromWarmupEndTime)", prepare)
        for forbidden in ("isPrepared = true", "new ElliotAll", "elliotAll.analyze", ".evaluate("):
            self.assertNotIn(forbidden, prepare)
        self.assertIn("this.analyzeSnapshot(fromSnapshot, decision,", method(self.strategy, "analyze"))
        analyze = code_only(method(self.analyzer, "analyzeSnapshot"))
        begin = code_only(method(self.analyzer, "beginAnalysis"))
        guard = re.search(r"if\s*\(!this\.prepareHistory\(\)\)\s*\{\s*return false;", begin)
        self.assertIsNotNone(guard)
        self.assertLess(guard.end(), begin.index("iTime("))
        self.assertIn("new ElliotAll", method(self.analyzer, "createAnalysis"))
        self.assertIn("this.elliotAll.analyze();", method(self.analyzer, "runAnalysis"))
        calls = ["!this.beginAnalysis(barTime)", "!this.createAnalysis(", "!this.runAnalysis(barTime)",
                 "fromDecision.prepare(", "this.finishPreparation(prepared, fromSnapshot.reasonCode, fromForEntry)"]
        positions = [analyze.index(call) for call in calls]
        self.assertEqual(positions, sorted(positions))

    def test_fast_gate_rejects_unrestored_unsafe_or_expired_state(self):
        body = code_only(method(self.controller, "canUseFastTesterWarmup"))
        self.assertIn("!this.hasWarmupResources()", body)
        self.assertRegex(body, r"!this\.hasWarmupResources\(\)\s*\|\| ArraySize\(this\.decisionQueue\) > 0\) \{\s*return false;")
        self.assertIn("returnthis.executor.isIdleForTesterWarmup()&&PositionsTotal()==0&&OrdersTotal()==0;",
                      re.sub(r"\s+", "", body))
        body = code_only(method(self.controller, "hasWarmupResources"))
        compact = re.sub(r"\s+", "", body)
        for guard in (
            "!this.config.isBeforeTesterTradeStart(TimeCurrent())",
            "!this.databaseReady", "!this.countsRestored", "!this.executorInitialized",
            "this.auditStateLost", "this.leaseLost", "!this.instanceLock.isHeld()",
            "this.run.id<=0", "this.run.leaseExpiresAt<=TimeLocal()",
        ):
            self.assertIn(guard, compact)
            self.assertLess(compact.index(guard), compact.index("returnfalse;"))
        self.assertIn("returntrue;", compact)

    def test_executor_fast_gate_requires_confirmed_idle_with_no_pending_work(self):
        body = code_only(method(self.executor, "isIdleForTesterWarmup"))
        compact = re.sub(r"\s+", "", body)
        for guard in (
            "!this.initialized", "!this.loaded", "!this.idleReconciled", "this.persistence==NULL",
            "this.runId<=0", "!this.lockHeld", "!authorityKnown", "this.active",
            "this.ownershipLost", "this.saveQueue.hasOverflow()", "this.saveQueue.hasPending()",
            "this.recoveryCommitPending", "this.orderReadFailed", "this.stopLossRequest.pendingStored",
            "this.trade.id!=0", "this.stopLossRequest.pendingModifyRequestId!=0",
        ):
            self.assertIn(guard, compact)
        self.assertIn("isIdleForTesterWarmup(const bool fromAllowSuspendedAuthority = false)", self.executor)
        self.assertIn("boolauthorityKnown=this.knownLeaseExpires>0;", compact)
        self.assertIn("if(fromAllowSuspendedAuthority&&Util::isStrategyTester()"
                      "&&this.knownLeaseExpires==0){authorityKnown=true;}", compact)
        self.assertLess(compact.index("authorityKnown=true;"), compact.index("!authorityKnown"))
        for forbidden in ("OrderSend(", "Database", "this.reconcile(", "this.readPosition("):
            self.assertNotIn(forbidden, body)

    def test_sl_response_is_reset_without_erasing_external_or_stored_state(self):
        state = EXECUTOR.with_name("EaStopLossRequestState.mqh").read_text(encoding="utf-8-sig")
        reset = method(state, "resetResponse")
        self.assertIn('this.confirmedModifyActionUid = "";', reset)
        self.assertIn('this.confirmedModifyRetcode = -1;', reset)
        self.assertIn('this.pendingModifyRequestId = 0;', reset)
        self.assertNotIn("pendingStored", reset)
        self.assertNotIn("externalStopLoss", reset)
        self.assertIn("this.resetResponse();", method(state, "EaStopLossRequestState"))
        self.assertIn("this.stopLossRequest.resetResponse();", method(self.executor, "resolveModifyResult"))
        callback = method(state, "observe")
        self.assertIn("fromResult.request_id == this.pendingModifyRequestId", callback)
        self.assertIn("fromResult.retcode != TRADE_RETCODE_PLACED", callback)
        self.assertIn("!EaProtectionPolicy::isUnknownRetcode(fromResult.retcode)", callback)

    def test_executor_empty_action_guards_have_explicit_empty_initializers(self):
        # In MQL5 an uninitialized string is NULL, which is not equal to "".
        gate = method(self.executor, "isIdleForTesterWarmup")
        guarded_names = set(re.findall(r'this\.(\w+)\s*!=\s*""', gate))
        self.assertIn("entryActionUid", guarded_names)
        constructor = method(self.executor, "EaTradeExecutor")
        masked = code_only(constructor)
        initialized_names = {
            match.group(1)
            for match in re.finditer(r'this\.(\w+)\s*=\s*""\s*;', constructor)
            if masked[match.start():match.start() + 4] == "this"
        }
        for name in sorted(guarded_names):
            with self.subTest(field=name):
                self.assertIn(name, initialized_names,
                              f"{name} must be initialized to an empty string, not NULL")

    def test_fast_tick_and_timer_recheck_safety_before_skipping_normal_work(self):
        shared = code_only(method(self.controller, "continueFastWarmup"))
        self.assertRegex(shared,
            r"if\s*\(!this\.updateEventTimer\(fastWarmup\)\)\s*\{\s*fastWarmup\s*=\s*false;")
        branch = re.search(r"if\s*\(fastWarmup\)\s*\{", shared)
        self.assertIsNotNone(branch)
        end = block_end(shared, branch.end() - 1)
        fast = shared[branch.end():end]
        self.assertRegex(fast, r"this\.processMaintenance\(true\);\s*if \(this\.canUseFastTesterWarmup\(\)\) "
                               r"\{\s*return true;\s*\}\s*this\.updateEventTimer\(false\);")
        self.assertIn("return false;", shared[end:])
        for name in ("onTick", "onTimer"):
            with self.subTest(name=name):
                body = code_only(method(self.controller, name))
                branch = re.search(r"if \(this\.continueFastWarmup\(\)\) \{", body)
                self.assertIsNotNone(branch)
                end = block_end(body, branch.end() - 1)
                fast = body[branch.end():end]
                self.assertLess(end, body.index("this.processMaintenance();"))
                if name == "onTick":
                    self.assertRegex(fast, r"this\.processWarmup\(\);\s*return;")
                    self.assertLess(end, body.index("this.processProtection(barTime);"))
                else:
                    self.assertEqual(fast.strip(), "return;")
                    self.assertLess(end, body.index("this.processTradeReconciliation();"))

    def test_timer_switches_30_to_1_and_failed_restore_blocks_entry_only(self):
        timer = code_only(method(self.event_timer, "updatePeriod"))
        compact = re.sub(r"\s+", "", timer)
        self.assertIn("intrequiredSeconds=1;", compact)
        self.assertIn("if(fromFastWarmup){requiredSeconds=30;}", compact)
        self.assertIn("if(this.timerSeconds==requiredSeconds){returntrue;}", compact)
        self.assertIn("if(!EventSetTimer(requiredSeconds))", compact)
        self.assertIn("this.timerSeconds=0;", compact)
        entry = code_only(method(self.controller, "evaluateEntry"))
        guard = re.search(r"if\s*\(!fromNormalTimerReady\)\s*\{\s*return;", entry)
        self.assertIsNotNone(guard)
        self.assertLess(guard.end(), entry.index("this.entryState.observe("))
        self.assertIn("this.processProtection(barTime);", method(self.controller, "onTick"))
        self.assertIn("this.executor.processPending(fromBarTime);", method(self.controller, "processProtection"))
        self.assertIn("return this.timerSeconds == 1;", method(self.event_timer, "isNormalReady"))
        self.assertIn("controller.startTimer()", method(self.expert, "OnInit"))
        self.assertNotIn("EventSetTimer(", code_only(method(self.expert, "OnInit")))

    def test_normal_restore_drops_fast_maintenance_wait_even_if_timer_fails(self):
        timer = code_only(method(self.event_timer, "updatePeriod"))
        reset = re.search(
            r"if\s*\(requiredSeconds\s*==\s*1\)\s*\{\s*fromResetMaintenance\s*=\s*true;\s*\}",
            timer,
        )
        self.assertIsNotNone(reset)
        self.assertLess(reset.end(), timer.index("EventSetTimer(requiredSeconds)"))
        wrapper = code_only(method(self.controller, "updateEventTimer"))
        self.assertRegex(wrapper, r"if\s*\(resetMaintenance\)\s*\{\s*this\.nextMaintenanceTick\s*=\s*0;")
        self.assertLess(wrapper.index("this.nextMaintenanceTick = 0;"), wrapper.index("return updated;"))
        self.assertIn("this.updateEventTimer(this.canUseFastTesterWarmup())",
                      code_only(method(self.controller, "startTimer")))

    def test_currency_phases_never_own_or_change_event_timer(self):
        for name in ("processMaintenance", "processTradeReconciliation", "processProtection",
                     "processTrail", "processEntry", "processWarmup"):
            with self.subTest(phase=name):
                body = code_only(method(self.controller, name))
                self.assertIn("!this.started", body)
                for forbidden in ("EventSetTimer", "EventKillTimer", "updateEventTimer", "this.eventTimer"):
                    self.assertNotIn(forbidden, body)
        self.assertNotIn("EventSetTimer(", code_only(self.controller))
        self.assertNotIn("EventKillTimer(", code_only(self.controller))
        self.assertIn("this.evaluateEntry(fromNormalTimerReady);", method(self.controller, "processEntry"))
        self.assertIn("this.eventTimer.isNormalReady()", method(self.controller, "onTick"))
        self.assertIn("this.eventTimer.isNormalReady()", method(self.controller, "onTimer"))

    def test_protection_and_trail_keep_independent_responsibilities(self):
        protection = code_only(method(self.controller, "processProtection"))
        self.assertLess(protection.index("this.processTradeReconciliation();"),
                        protection.index("this.executor.processPending(fromBarTime);"))
        self.assertNotIn("strategy.analyze", protection)
        reconciliation = code_only(method(self.controller, "processTradeReconciliation"))
        self.assertLess(reconciliation.index("this.updateManagementAuthority();"),
                        reconciliation.index("this.executor.reconcile();"))
        trail = code_only(method(self.controller, "processTrail"))
        self.assertIn("fromBarTime > 0 && fromBarTime != this.lastTrailObservedBar", trail)
        self.assertLess(trail.index("this.lastTrailObservedBar = fromBarTime;"),
                        trail.index("this.executor.isTrailEligible(fromBarTime)"))
        self.assertIn("this.executor.evaluateTrail(fromBarTime, NULL, this.strategy.getLastError());", trail)
        self.assertLess(trail.index("this.executor.evaluateTrail("),
                        trail.index("this.executor.processPending(fromBarTime);"))
        self.assertNotIn("entryState", trail)
        maintenance = code_only(method(self.controller, "processMaintenance"))
        self.assertIn("fromFastWarmup && this.canUseFastTesterWarmup()", maintenance)
        self.assertRegex(maintenance, r"this\.maintainFastTesterWarmup\(\);\s*return;")
        self.assertIn("this.maintainPersistence();", maintenance)

    def test_history_ready_message_does_not_claim_full_analysis_completed(self):
        body = method(self.retry, "clearAnalysisWait")
        self.assertRegex(body, r'if\s*\(fromHistoryOnly\)\s*\{\s*readyCode\s*=\s*"HISTORY_READY";')
        self.assertIn('string readyCode = "ANALYSIS_READY";', body)
        self.assertIn("this.analysisRetry.clearAnalysisWait(this.strategy, this.logger, true);", method(self.controller, "processTesterWarmup"))
        self.assertIn("this.analysisRetry.clearAnalysisWait(this.strategy, this.logger);", method(self.controller, "evaluateEntry"))

    def test_fast_heartbeat_30_seconds_does_not_extend_60_second_lease(self):
        fast = re.sub(r"\s+", "", code_only(method(self.controller, "maintainFastTesterWarmup")))
        self.assertEqual(fast, "if(TimeLocal()>=this.run.heartbeatAt+30){this.maintainPersistence(true);}")
        normal = re.sub(r"\s+", "", code_only(method(self.lifecycle, "maintainPersistence")))
        self.assertIn("intheartbeatSeconds=10;", normal)
        self.assertIn("ulongmaintenanceMilliseconds=5000;", normal)
        self.assertIn("if(fromFastWarmup){heartbeatSeconds=30;maintenanceMilliseconds=30000;}", normal)
        self.assertIn("this.maintainLease(heartbeatSeconds,this.persistencePreparation,", normal)
        self.assertIn("this.beginMaintenance(maintenanceMilliseconds)", normal)
        session = (ROOT / "Include/MstngEaCommon/Runtime/EaRunSession.mqh").read_text(encoding="utf-8-sig")
        normal = re.sub(r"\s+", "", code_only(method(session, "maintainLease")))
        self.assertIn("this.run.leaseExpiresAt<=now", normal)
        self.assertIn("this.leaseLost=true;", normal)
        self.assertIn("this.persistence.heartbeat(this.run,now)", normal)
        delegate = re.sub(r"\s+", "", code_only(method(self.persistence, "heartbeat")))
        self.assertIn("this.session.heartbeat(fromRun,fromNow,failure)", delegate)
        session = (ROOT / "Include/MstngEaCommon/Persistence/EaPersistenceSession.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.runPersistence.heartbeat(this.getHandle(), fromRun, fromNow, fromFailure)",
                      method(session, "heartbeat"))
        shared = (ROOT / "Include/MstngEaCommon/Persistence/EaRunPersistence.mqh").read_text(encoding="utf-8-sig")
        heartbeat = re.sub(r"\s+", "", code_only(method(shared, "heartbeat")))
        self.assertIn("fromRun.leaseExpiresAt=(long)fromNow+60;", heartbeat)

    def test_warmup_bookkeeping_is_not_entry_bar_bookkeeping(self):
        constructor = code_only(method(self.controller, "H1EaController"))
        self.assertIn("this.lastWarmupBar = 0;", constructor)
        self.assertNotIn("lastWarmupBar", code_only(method(self.controller, "evaluateEntry")))
        self.assertNotIn("entryState", code_only(method(self.controller, "processTesterWarmup")))

    def test_canonical_suffix_flows_into_run_hash(self):
        body = method(self.config, "createCanonicalText")
        self.assertRegex(
            body,
            r'"\|TESTER_TRADE_START_TIME="\s*\+\s*IntegerToString\(this\.testerTradeStartTime\)\s*\+\s*operatingText\s*;',
        )
        self.assertLess(body.index("TESTER_EVALUATION_TRIGGER="), body.index("TESTER_TRADE_START_TIME="))
        run = code_only(method(self.controller, "initializeRun"))
        self.assertIn("EaRunMapper::initialize(this.run, this.config,", run)
        self.assertIn("H1EaConfig::getProgramVersion(), H1EaConfig::getStrategyVersion()", run)
        mapper = (ROOT / "Include/MstngEaCommon/Runtime/EaRunMapper.mqh").read_text(encoding="utf-8-sig")
        shared = code_only(method(mapper, "initialize"))
        self.assertIn("fromRun.configText = fromConfig.createCanonicalText();", shared)
        self.assertIn("fromRun.configHash = EaTextUtil::hash(fromRun.configText);", shared)

    def test_history_wait_uses_info_and_hourly_daily_suppression(self):
        source = method(self.retry, "logAnalysisWait")
        masked = code_only(source)
        branch = re.search(r'if\s*\(reason\s*==\s*"ANALYSIS_HISTORY_UNAVAILABLE"\)\s*\{', source)
        self.assertIsNotNone(branch)
        end = block_end(masked, branch.end() - 1)
        body = masked[branch.end():end]
        compact = re.sub(r"\s+", "", body)
        self.assertIn("fromStrategy.getHistoryStatusText()", body)
        self.assertIn("elapsedSeconds<86400", compact)
        self.assertIn("message==this.lastAnalysisLogText||elapsedSeconds<3600", compact)
        self.assertIn("fromLogger.info(", body)
        self.assertNotIn("fromLogger.error(", body)
        self.assertLess(body.index("return;"), body.index("fromLogger.info("))
        self.assertGreater(masked.index("this.lastAnalysisLogTime = now;"), end)

    def test_other_analysis_errors_are_deduplicated_and_success_resets_wait(self):
        body = code_only(method(self.retry, "logAnalysisWait"))
        self.assertRegex(
            body,
            r"if\s*\(message\s*==\s*this\.lastAnalysisLogText\s*&&\s*fromBar\s*==\s*this\.lastAnalysisErrorBar\)\s*\{\s*return;",
        )
        clear = method(self.retry, "clearAnalysisWait")
        self.assertIn('this.lastAnalysisLogText = "";', clear)
        self.assertIn("this.lastAnalysisLogTime = 0;", clear)
        self.assertIn("this.lastAnalysisErrorBar = 0;", clear)
        self.assertIn("this.analysisRetry.clearAnalysisWait(this.strategy, this.logger, true);", method(self.controller, "processTesterWarmup"))
        self.assertIn("this.analysisRetry.clearAnalysisWait(this.strategy, this.logger);", method(self.controller, "evaluateEntry"))

    def test_history_requirements_delegate_to_shared_preparation_with_live_compatibility(self):
        body = code_only(method(self.preparation, "prepareHistory"))
        self.assertIn("this.historyPreparation.prepare(fromWarmupEndTime)", body)
        self.assertIn("this.historyPreparation.getStatusText()", method(self.preparation, "getHistoryStatusText"))
        for forbidden in ("CopyRates", "Bars(", "SERIES_SYNCHRONIZED", "206", "61"):
            self.assertNotIn(forbidden, body)
        initialize = code_only(method(self.preparation, "initializeHistory"))
        self.assertIn("this.historyPreparation.initialize(fromSymbol, fromTimeFrame, Util::isStrategyTester())", initialize)
        self.assertIn("this.historyPreparation.reset()", method(self.preparation, "resetHistory"))
        for period in ("M5", "M15", "H1"):
            with self.subTest(period=period):
                path = ROOT / f"Include/Mstng{period}Ea/Strategy/{period}EaStrategy.mqh"
                source = code_only(path.read_text(encoding="utf-8-sig"))
                parent = "EaWaveAnalyzer"
                if period in ("M15", "H1"):
                    parent = "EaIndicatorWaveAnalyzer"
                    shared = ROOT / "Include/MstngEaCommon/Strategy/EaIndicatorWaveAnalyzer.mqh"
                    self.assertIn("class EaIndicatorWaveAnalyzer : public EaWaveAnalyzer",
                                  code_only(shared.read_text(encoding="utf-8-sig")))
                self.assertIn(f"class {period}EaStrategy : public {parent}", source)
                init = method(source, "initialize")
                if period == "M5":
                    self.assertLess(init.index("this.initializeHistory(fromConfig.symbolName, PERIOD_M5)"),
                                    init.index("this.strengthLoader.initialize("))
                else:
                    self.assertIn(f"this.initializeAnalysis(fromSymbol, PERIOD_{period})", init)
                    init = method(self.preparation, "initializeAnalysis")
                    self.assertIn("this.initializeHistory(fromSymbol, fromTimeFrame)", init)
                self.assertLess(init.index("this.initializeHistory("), init.index("return this.initializeHandles();"))
                self.assertIn("this.destroyAnalysis()", method(source, "destroy"))
        self.assertIn("class EaWaveAnalyzer : public EaAnalysisPreparation", self.analyzer)
        destroy = method(self.analyzer, "destroyAnalysis")
        self.assertIn("this.resetHistory()", destroy)
        self.assertLess(destroy.index("this.releaseAnalysis()"), destroy.index("this.releaseHandles()"))
        self.assertIn("delete this.elliotAll", method(self.analyzer, "releaseAnalysis"))
        history = (ROOT / "Include/Mstng/Util/ElliotHistoryPreparation.mqh").read_text(encoding="utf-8-sig")
        prepare = code_only(method(history, "prepare"))
        self.assertIn("if (this.requireMinimumBars)", prepare)
        self.assertIn("now >= this.nextRequestTick", prepare)
        self.assertIn("this.nextRequestTick = now + 60000", prepare)
        self.assertIn("SERIES_FIRSTDATE", code_only(method(history, "createStatusText")))


class EmaConfigurationWiringTests(unittest.TestCase):
    """Source wiring only; this does not execute entry or exit decisions."""

    @classmethod
    def setUpClass(cls):
        cls.config = CONFIG.read_text(encoding="utf-8-sig")
        cls.decision = (ROOT / "Include/MstngH1Ea/Strategy/H1EaStrategyDecision.mqh").read_text(encoding="utf-8-sig")
        cls.factory = (ROOT / "Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3Factory.mqh").read_text(encoding="utf-8-sig")
        cls.executor = EXECUTOR.read_text(encoding="utf-8-sig")
        cls.initial_stop = (ROOT / "Include/MstngH1Ea/Strategy/H1EaInitialStopLossDecision.mqh").read_text(encoding="utf-8-sig")

    def test_fixed_ea_canonical_and_both_decision_paths_use_same_three_timeframe_mode(self):
        self.assertIn(
            'return "H1_MTF3IN3_EMA3_SPREAD5_ZIGZAG10_V2";',
            method(self.config, "getStrategyVersion"),
        )
        canonical = re.sub(r"\s+", "", method(self.config, "createCanonicalText"))
        for field, prefix, getter in (
            ("DIRECTION_ALIGNMENT", "H1_DIRECTION_ALIGNMENT_", "DirectionAlignment"),
            ("W1_CONFIRMATION", "H1_W1_CONFIRMATION_", "W1Confirmation"),
            ("EMA200_CONFIRMATION", "H1_EMA200_CONFIRMATION_", "Ema200Confirmation"),
        ):
            self.assertIn(
                f'"|H1_{field}_MODE={prefix}"+'
                f"getH1{getter}ModeText(Mtf3In3H1Policy::get{getter}Mode())", canonical,
            )
        self.assertIn("EnumToString(Mtf3In3H1Policy::getAnalysisStartTimeFrame())", canonical)
        self.assertIn('StringReplace(analysisStartTimeFrame,"PERIOD_","");', canonical)
        prepare = re.sub(r"\s+", "", code_only(method(self.decision, "prepare")))
        self.assertIn(
            "fromSnapshot.isEma200ConfirmationPassed=ema200Decision.evaluate("
            "Mtf3In3H1Policy::getEma200ConfirmationMode(),fromSnapshot.isBuy,elliotH1,elliotH4,elliotD1);",
            prepare,
        )
        self.assertIn("alignmentDecision.evaluate(Mtf3In3H1Policy::getDirectionAlignmentMode(),", prepare)
        self.assertIn("EaStrategyDecisionPolicy policy(PERIOD_H1, this.useIndicator, this.directionCorrectionEnabled)",
                      method(self.decision, "evaluate"))
        routes = (ROOT / "Include/MstngEaCommon/Strategy/EaStrategyDecisionPolicy.mqh").read_text(encoding="utf-8-sig")
        evaluate = re.sub(r"\s+", "", code_only(routes[routes.index("if (this.period == PERIOD_H1)"):]))
        self.assertIn(
            "ExpertAdvisorMtf3In3Factory::create(fromContext,false,Mtf3In3H1Policy::getW1ConfirmationMode(),"
            "Mtf3In3H1Policy::getDirectionAlignmentMode(),Mtf3In3H1Policy::getEma200ConfirmationMode())",
            evaluate,
        )
        strategy = STRATEGY.read_text(encoding="utf-8-sig")
        self.assertIn(
            "this.analyzeSnapshot(fromSnapshot,decision,Mtf3In3H1Policy::getAnalysisStartTimeFrame())",
            re.sub(r"\s+", "", code_only(method(strategy, "analyze"))),
        )
        self.assertIn("|D1_EMA200=%s|", method(self.decision, "prepare"))
        self.assertIn("|EMA200_MATCHED=%d", method(self.decision, "prepare"))
        self.assertRegex(
            method(self.decision, "getJudgeRejectReason"),
            r'if\s*\(!fromSnapshot\.isEma200ConfirmationPassed\)\s*\{\s*return "EMA200_DIRECTION_REJECTED";',
        )

    def test_m5_and_m15_factory_paths_do_not_receive_h1_ema_mode(self):
        # Branch contracts preserve the separate lower-timeframe strategies;
        # they are not a claim that every historical output was replayed.
        compact = re.sub(r"\s+", "", code_only(self.factory))
        self.assertIn(
            "H1Ema200ConfirmationModefromH1Ema200ConfirmationMode=H1_EMA200_CONFIRMATION_H1_ONLY",
            compact,
        )
        branches = (
            ("M5", "ExpertAdvisorMtf3In3M5",
             "fromMarketContext,fromConfig.isDrawArrow,fromConfig.m5Mn1AndW1Ema200Required,"
             "fromConfig.m5D1ToM5EntryPolicyEnabled,fromConfig.m5CurrencyStrengthMinimumRankDifference"),
            ("M15", "ExpertAdvisorMtf3In3M15",
             "fromMarketContext,fromConfig.isDrawArrow,fromConfig.h1DirectionCorrectionEnabled,"
             "fromConfig.m15H4MaxFibonacciExpansionPercent,fromConfig.m15H1MaxFibonacciExpansionPercent,"
             "fromConfig.h1Mn1AndW1Ema200Required,fromConfig.h1H4WaveRestrictionEnabled,"
             "fromConfig.m15CurrencyEma200DistanceEnabled,fromConfig.m15LongMediumCurrencyStrengthEnabled"),
        )
        for timeframe, class_name, arguments in branches:
            with self.subTest(timeframe=timeframe):
                self.assertIn(
                    f"if(fromMarketContext.timeFrame==PERIOD_{timeframe}){{"
                    f"returnnew{class_name}({arguments});}}",
                    compact,
                )

    def test_initial_stop_and_zigzag_trail_still_use_ten_pips_without_ema_gate(self):
        initial = re.sub(r"\s+", "", code_only(method(self.initial_stop, "evaluate")))
        self.assertIn("EaInitialStopLossDecisiondecision;", initial)
        self.assertIn("fromMaxRiskPips,10.0,fromResult);", initial)
        common_source = (ROOT / "Include/MstngEaCommon/Runtime/EaInitialStopLossDecision.mqh").read_text(encoding="utf-8-sig")
        common_initial = re.sub(r"\s+", "", code_only(method(common_source, "evaluate")))
        self.assertIn("rawStopLoss=fromPivotPrice+fromBufferPips*fromPipSize;", common_initial)
        self.assertIn("rawStopLoss=fromPivotPrice-fromBufferPips*fromPipSize;", common_initial)
        trail = re.sub(r"\s+", "", code_only(method(self.executor, "evaluateTrail")))
        self.assertIn("this.policy.evaluateTrail(position,fromWave,this.pipSize,this.tickSize,result)", trail)
        trails = []
        shared = (ROOT / "Include/MstngEaCommon/Runtime/EaZigZagTradePolicy.mqh").read_text(encoding="utf-8-sig")
        defaults = method(shared, "EaZigZagTradePolicy")
        self.assertIn("this.timeFrame = fromTimeFrame;", defaults)
        self.assertIn("this.trailStopLossBufferPips = 10.0;", defaults)
        body = re.sub(r"\s+", "", code_only(method(shared, "evaluateTrail")))
        self.assertIn("EaZigZagTrailDecisiondecision;", body)
        self.assertIn("returndecision.evaluate(fromPosition,fromWave,this.timeFrame,"
                      "this.trailStopLossBufferPips,fromPipSize,fromTickSize,fromResult);", body)
        trails.append(body)
        for period in ("M5", "M15", "H1"):
            path = ROOT / f"Include/Mstng{period}Ea/Trade/{period}EaTradePolicy.mqh"
            adapter = code_only(path.read_text(encoding="utf-8-sig"))
            self.assertIn(f"EaZigZagTradePolicy<{period}EaOperationLogger>(PERIOD_{period})", adapter)
            if period == "M5":
                self.assertIn("this.trailStopLossBufferPips = fromBufferPips;", method(adapter, "setTrailStopLossBufferPips"))
            else:
                self.assertNotIn("trailStopLossBufferPips", adapter)
            self.assertNotIn("evaluateTrail(", adapter)
        for body in (initial, common_initial, trail, *trails):
            self.assertNotIn("H1Ema200Confirmation", body)
            self.assertNotIn("isEma200ConfirmationPassed", body)


class SharedTradeRuntimeWiringTests(unittest.TestCase):
    """H1 compatibility at the actual shared-core boundary; no broker execution."""

    @classmethod
    def setUpClass(cls):
        cls.core = EXECUTOR.read_text(encoding="utf-8-sig")
        cls.wrapper = (ROOT / "Include/MstngH1Ea/Trade/H1EaTradeExecutor.mqh").read_text(encoding="utf-8-sig")
        cls.policy = (ROOT / "Include/MstngH1Ea/Trade/H1EaTradePolicy.mqh").read_text(encoding="utf-8-sig")

    def test_h1_wrapper_supplies_own_store_profile_and_policy_to_shared_core(self):
        self.assertIn("class H1EaTradeExecutor : public EaTradeExecutor", code_only(self.wrapper))
        body = code_only(method(self.wrapper, "initialize"))
        initialize = body.index("EaTradeExecutor::initialize(")
        self.assertLess(body.index("this.store.initialize(fromPersistence)"), initialize)
        self.assertLess(body.index("H1EaTradePolicy::profile(runtimeProfile);"), initialize)
        self.assertIn("GetPointer(this.store), runtimeProfile, GetPointer(this.h1Policy)", body[initialize:])
        self.assertNotIn("OrderSend(", code_only(self.wrapper))
        self.assertNotIn("DatabaseOpen(", code_only(self.core))
        self.assertNotIn("MstngH1Ea", code_only(self.core))
        self.assertNotIn("H1Ea", code_only(self.core))
        self.assertNotIn("PERIOD_H1", code_only(self.core))
        self.assertIn("!fromProfile.isValid()", code_only(method(self.core, "initialize")))

    def test_h1_profile_routes_all_broker_and_recovery_fields_to_the_core(self):
        profile = method(self.policy, "profile")
        self.assertIn("EaTradeProfileBuilder::build(fromProfile, PERIOD_H1);", code_only(profile))
        builder = (ROOT / "Include/MstngEaCommon/Runtime/EaTradeProfileBuilder.mqh").read_text(encoding="utf-8-sig")
        assignments = code_only(method(builder, "build"))
        for field in ("actionUidPrefix", "trailEvaluationUidPrefix", "cancelUidPrefix", "dealAuditUidPrefix",
                      "recoveryUidPrefix", "recoverySnapshotPrefix", "pendingMemoryPrefix", "entryCommentPrefix",
                      "closeCommentPrefix", "trailStopLossSource", "trailCrossedReason", "pendingBarField",
                      "lastAppliedTrailBarField", "lastTrailEvaluatedBarField"):
            with self.subTest(field=field):
                self.assertIn(f"fromProfile.{field} =", assignments)
                if field in ("recoverySnapshotPrefix", "pendingBarField", "lastAppliedTrailBarField",
                             "lastTrailEvaluatedBarField"):
                    snapshot = (ROOT / "Include/MstngEaCommon/Runtime/EaRecoverySnapshotBuilder.mqh").read_text(encoding="utf-8-sig")
                    self.assertIn(f"fromProfile.{field}", method(snapshot, "build"))
                else:
                    self.assertIn(f"this.profile.{field}", self.core)

    def test_trade_mapper_covers_shared_fields_and_h1_bar_times(self):
        mapper = (ROOT / "Include/MstngH1Ea/Trade/H1EaTradeStateMapper.mqh").read_text(encoding="utf-8-sig")
        for kind, entity, count, times in (
            ("TradeState", "TradeEntity", 48, {"lastTrailEvaluatedBarTime": "lastTrailEvaluatedH1BarTime",
                                               "pendingStopLossBarTime": "pendingStopLossH1BarTime",
                                               "lastAppliedTrailBarTime": "lastAppliedTrailH1BarTime"}),
            ("TradeEvent", "TradeEventEntity", 37, {"barTime": "h1BarTime"}),
        ):
            common = (ROOT / f"Include/MstngEaCommon/Runtime/Ea{kind}.mqh").read_text(encoding="utf-8-sig")
            stored = (ROOT / f"Include/Mstng/Database/Entity/H1Ea/H1Ea{entity}.mqh").read_text(encoding="utf-8-sig")
            fields = re.findall(r"^    \w+ (\w+);", common.split("};")[0], re.M)
            self.assertEqual(len(fields), count)
            self.assertCountEqual(fields, re.findall(r"this\.(\w+) =", method(common, "resetFields")))
            copy = f"copy{kind}Fields"
            self.assertEqual(method(mapper, copy).strip(), "fromTarget = fromSource;")
            for text, name, bars in ((common, f"Ea{kind}", times),
                                     (stored, f"H1Ea{entity}", dict(zip(times.values(), times)))):
                body = text.split(f"struct {name} : Ea{kind}Fields {{")[1]
                self.assertCountEqual(re.findall(r"^    \w+ (\w+);", body, re.M), bars.keys())
                reset = method(body, "reset")
                self.assertIn("this.resetFields();", reset)
                conversion = mapper.split(f"{name} &fromTarget) {{")[1].split("}")[0]
                self.assertIn(f"{copy}(fromSource, fromTarget);", conversion)
                for dest, src in bars.items():
                    self.assertIn(f"this.{dest} = 0;", reset)
                    self.assertIn(f"fromTarget.{dest} = fromSource.{src};", conversion)

    def test_h1_entry_and_restoration_keep_bidirectional_state_mapping(self):
        prepare = code_only(method(self.wrapper, "prepareEntry"))
        common_call = prepare.index("EaTradeExecutor::prepareEntry(request, commonTrade, event);")
        self.assertLess(prepare.index("EaEntrySubmission::buildRequest(fromDecision, fromDecision.h1BarTime, request);"),
                        common_call)
        submission = (ROOT / "Include/MstngEaCommon/Runtime/EaEntrySubmission.mqh").read_text(encoding="utf-8-sig")
        request = code_only(method(submission, "buildRequest"))
        for field, source in (
            ("side", "decision"), ("requestedVolume", "requestedVolume"),
            ("initialStopLoss", "initialStopLoss"), ("maxInitialRiskPips", "maxInitialRiskPips"),
        ):
            self.assertIn(f"fromRequest.{field} = fromDecision.{source};", request)
        self.assertIn("fromRequest.barTime = fromBar;", request)
        for mapping in ("H1EaTradeStateMapper::toH1(commonTrade, fromTrade);",
                        "H1EaTradeStateMapper::toH1(event, fromEvent);"):
            self.assertGreater(prepare.index(mapping), common_call)
        send = code_only(method(self.wrapper, "sendEntry"))
        call = send.index("EaTradeExecutor::sendEntry(commonTrade, event);")
        self.assertLess(send.index("H1EaTradeStateMapper::toCommon(fromTrade, commonTrade);"), call)
        self.assertLess(send.index("H1EaTradeStateMapper::toCommon(fromEntryRequest, event);"), call)
        self.assertGreater(send.index("H1EaTradeStateMapper::toH1(commonTrade, fromTrade);"), call)
        self.assertGreater(send.index("H1EaTradeStateMapper::toH1(event, fromEntryRequest);"), call)
        restore = code_only(method(self.wrapper, "getRestoredTrade"))
        self.assertLess(restore.index("EaTradeExecutor::getRestoredTrade(commonTrade, fromActive)"),
                        restore.index("H1EaTradeStateMapper::toH1(commonTrade, fromTrade);"))

    def test_order_dispatch_keeps_authority_and_reconciliation_in_the_core(self):
        self.assertNotIn("OrderSend(", code_only(self.core))
        for name, executor, send, after in (
            ("sendEntry", "EaEntryOrderExecutor", "send", 'this.newEvent("ENTRY_RESULT"'),
            ("modifyStopLoss", "EaStopLossExecutor", "send", "this.readPosition(confirmed,"),
            ("sendClose", "EaCloseOrderExecutor", "send", 'this.newEvent("EXIT_RESULT"'),
            ("cancelEntryRemainder", "EaEntryOrderExecutor", "sendCancellation", "this.saveEvent(event, false)"),
        ):
            with self.subTest(operation=name):
                body = method(self.core, name)
                call = executor + "::" + send + "("
                self.assertEqual(body.count(call), 1)
                self.assertLess(body.rindex("!this.hasManagementAuthority()"), body.index(call))
                self.assertLess(body.index(call), body.index(after))
                helper = EXECUTOR.with_name(executor + ".mqh").read_text(encoding="utf-8-sig")
                dispatch = code_only(method(helper, send))
                self.assertEqual(dispatch.count("OrderSend(fromRequest, fromResult)"), 1)
                self.assertNotRegex(dispatch, r"\b(for|while|OrderSendAsync)\s*\(")
                self.assertNotIn("saveEvent(", dispatch)
        entry = method(self.core, "sendEntry")
        checks = ["this.lastDispatchedTradeId == fromTrade.id", "this.lastDispatchedTradeId = fromTrade.id;",
                  "this.buildEntryRequest(", "EaEntryOrderExecutor::checkOrder(", "!this.hasManagementAuthority()",
                  "!= this.entryBar", "!this.hasCurrentEntryQuote(", "EaEntryOrderExecutor::send("]
        offsets = [entry.index(check) for check in checks]
        self.assertEqual(offsets, sorted(offsets))

    def test_stop_loss_preserves_tp_and_close_uses_remaining_position(self):
        sl = EXECUTOR.with_name("EaStopLossExecutor.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("!PositionGetDouble(POSITION_TP, fromRequest.tp)", method(sl, "prepare"))
        send = method(sl, "send")
        self.assertIn("!EaProtectionPolicy::isUnknownRetcode(fromResult.retcode)", send)
        self.assertIn("fromResult.retcode != TRADE_RETCODE_PLACED", send)
        close = EXECUTOR.with_name("EaCloseOrderExecutor.mqh").read_text(encoding="utf-8-sig")
        prepare = method(close, "prepare")
        self.assertIn("fromRequest.volume = fromPosition.volume;", prepare)
        self.assertLess(prepare.index("fromRequest.price = fromTick.ask;"), prepare.index("if (fromPosition.isBuy)"))
        self.assertLess(prepare.index("if (fromPosition.isBuy)"), prepare.index("fromRequest.price = fromTick.bid;"))

    def test_broker_reader_rejects_missing_data_and_tracks_partial_fills(self):
        source = EXECUTOR.with_name("EaBrokerStateReader.mqh").read_text(encoding="utf-8-sig")
        self.assertIn("this.broker.initialize(fromSymbol, fromMagic, this.profile.closeCommentPrefix)", self.core)
        self.assertNotIn("OrderSend(", source)
        self.assertIn("fromTick.time_msc < (long)barTime * 1000", method(source, "readTick"))
        self.assertIn("!PositionGetDouble(POSITION_SL, actualStopLoss)", method(source, "readPosition"))
        entry = method(source, "entryOrderIsActive")
        self.assertRegex(entry, r"if \(ticket == 0\) \{\s+fromReadFailed = true;\s+return true;")
        self.assertIn("fromTrade.remainingEntryVolume = OrderGetDouble(ORDER_VOLUME_CURRENT)", entry)
        self.assertIn("this.closeComment(fromExitUid)", method(source, "hasActiveCloseOrder"))

    def test_pending_stop_loss_fields_are_reset_and_quarantined_together(self):
        source = EXECUTOR.with_name("EaPendingStopLossState.mqh").read_text(encoding="utf-8-sig")
        clear = method(source, "clearPending")
        self.assertIn("fromStored = false;", clear)
        fields = ["Kind", "BarTime", "", "PivotTime", "PivotRate", "LatestTime", "ActionUid"]
        for name in ("clearPending", "pendingText"):
            self.assertEqual(re.findall(r"fromTrade\.pendingStopLoss(\w*)", method(source, name)), fields)
        validate = method(source, "pendingStructureValid")
        for kind in ("INITIAL_RESTORE", "TRAIL_CANDIDATE", "TRAIL_RESTORE"):
            self.assertIn(kind, validate)
        self.assertIn("fromTrade.pendingStopLossLatestTime > fromTrade.pendingStopLossPivotTime", validate)
        self.assertIn("this.profile.pendingBarField", method(self.core, "reconcile"))

    def test_trade_event_queue_preserves_fifo_and_trade_identity(self):
        queue = EXECUTOR.with_name("EaTradeEventQueue.mqh").read_text(encoding="utf-8-sig")
        enqueue = method(queue, "enqueue")
        self.assertLess(enqueue.index("event.eventUid == fromEvent.eventUid"), enqueue.index("this.count >= this.capacity()"))
        flush = method(queue, "flush")
        self.assertLess(flush.index("return false;"), flush.index("this.head = this.slot(1)"))
        for check in ("this.items[this.head].event, false, true", "this.items[index].trade.id == 0",
                      "this.items[index].trade.contextKey == this.items[this.head].trade.contextKey",
                      'this.items[index].trade.positionIdentifier != ""',
                      "this.items[index].trade.positionIdentifier == this.items[this.head].trade.positionIdentifier",
                      "this.items[index].event.tradeId = this.items[this.head].trade.id"):
            self.assertIn(check, flush)
        self.assertNotIn("ArrayResize(", flush)
        self.assertNotIn("this.items[i - 1] =", flush)
        self.assertIn("return 256;", method(queue, "capacity"))
        self.assertIn("this.count--;", flush)
        self.assertNotIn("OrderSend", queue)


class H1PolicyConfigurationWiringTests(unittest.TestCase):
    """Common policy and caller wiring, not executed MQL behavior."""

    @staticmethod
    def read(path):
        return (ROOT / path).read_text(encoding="utf-8-sig")

    def test_policy_preserves_defaults_and_allows_explicit_mn1_and_w1_ema200(self):
        policy = self.read("Include/Mstng/ExpertAdvisor/Entry/Mtf3In3H1Policy.mqh")
        required = {
            "DirectionAlignmentMode": "H1_DIRECTION_ALIGNMENT_MN1_TO_H1_REQUIRED",
            "W1ConfirmationMode": "H1_W1_CONFIRMATION_DIRECTION_AND_EMA200",
        }
        for getter, value in (
            ("DirectionAlignmentMode", "H1_DIRECTION_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED"),
            ("W1ConfirmationMode", "H1_W1_CONFIRMATION_OBSERVE_ONLY"),
            ("Ema200ConfirmationMode", "H1_EMA200_CONFIRMATION_H1_AND_H4_AND_D1_REQUIRED"),
            ("AnalysisStartTimeFrame", "PERIOD_MN1"),
        ):
            with self.subTest(getter=getter):
                body = re.sub(r"\s+", "", code_only(method(policy, "get" + getter)))
                if getter in required:
                    self.assertRegex(
                        code_only(policy),
                        rf"get{getter}\(\s*(?:const\s+)?bool\s+fromRequireMn1AndW1Ema200\s*=\s*false\s*\)",
                    )
                    self.assertEqual(
                        body,
                        "if(fromRequireMn1AndW1Ema200){return" + required[getter]
                        + ";}return" + value + ";",
                    )
                else:
                    self.assertEqual(body, f"return{value};")

    def test_config_defaults_and_normalization_read_the_same_policy(self):
        config = self.read("Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotConfig.mqh")
        self.assertIn("this.initializeEntryDefaults();", method(config, "ZigZagElliotConfig"))
        constructor = re.sub(r"\s+", "", code_only(method(config, "initializeEntryDefaults")))
        self.assertLess(constructor.index("this.h1Mn1AndW1Ema200Required=false;"),
                        constructor.index("this.applyH1EntryPolicy();"))
        self.assertIn("this.h1H4WaveRestrictionEnabled=true;", constructor)
        self.assertIn("this.m5Mn1AndW1Ema200Required=false;", constructor)
        self.assertIn("this.m5D1ToM5EntryPolicyEnabled=false;", constructor)
        normalize = re.sub(r"\s+", "", code_only(method(config, "applyH1EntryPolicy")))
        for suffix in ("DirectionAlignmentMode", "W1ConfirmationMode", "Ema200ConfirmationMode"):
            argument = "this.h1Mn1AndW1Ema200Required" if suffix != "Ema200ConfirmationMode" else ""
            self.assertIn(f"this.h1{suffix}=Mtf3In3H1Policy::get{suffix}({argument});", normalize)

    def test_unanalyzed_decision_metadata_also_records_the_common_policy(self):
        controller = with_h1_entry(CONTROLLER.read_text(encoding="utf-8-sig"))
        initialize = method(controller, "initializeDecision")
        self.assertRegex(
            initialize,
            r'fromDecision\.h1DirectionAlignmentMode\s*=\s*"H1_DIRECTION_ALIGNMENT_"\s*\+\s*'
            r"getH1DirectionAlignmentModeText\(\s*Mtf3In3H1Policy::getDirectionAlignmentMode\(\)\s*\)\s*;",
        )
        self.assertNotIn('"H1_DIRECTION_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED"', initialize)

    def test_indicator_callers_have_no_local_mode_overrides(self):
        for path, config_name in (
            ("Indicators/ZigZagElliot.mq5", "config"),
            ("Indicators/ZigZagElliotList.mq5", "alertConfig"),
        ):
            with self.subTest(path=path):
                source = self.read(path)
                self.assertNotRegex(code_only(source), r"\bH1(?:DirectionAlignment|W1Confirmation|Ema200Confirmation)Mode\s+\w+\s*=")
                initialize = code_only(method(source, "OnInit"))
                self.assertNotRegex(initialize, rf"{config_name}\.h1(?:DirectionAlignment|W1Confirmation|Ema200Confirmation)Mode\s*=")
                compact = re.sub(r"\s+", "", initialize)
                if path == "Indicators/ZigZagElliot.mq5":
                    self.assertIn("applyInputSettings(config);", compact)
                    self.assertIn("applyEntrySettings(fromConfig);", method(source, "applyInputSettings"))
                    entry = code_only(method(source, "applyEntrySettings"))
                    self.assertNotRegex(entry, r"fromConfig\.h1(?:DirectionAlignment|W1Confirmation|Ema200Confirmation)Mode\s*=")
                    compact = re.sub(r"\s+", "", entry)
                    self.assertIn("ZigZagElliotTimeFramePolicy::apply(fromConfig,_Period,m1CurrencyStrengthEntryFilterEnabled,"
                                  "m5CurrencyStrengthEntryFilterEnabled,m15CurrencyStrengthEntryFilterEnabled,"
                                  "m5CurrencyStrengthMinimumRankDifference);", compact)
                    policy = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotTimeFramePolicy.mqh")
                    apply = re.sub(r"\s+", "", code_only(method(policy, "apply")))
                    self.assertLess(apply.index("applyWaveSettings(fromConfig,fromTimeFrame);"),
                                    apply.index("fromConfig.applyH1EntryPolicy();"))
                    self.assertLess(apply.index("fromConfig.applyH1EntryPolicy();"), apply.index("applyStrengthFilter("))
                    wave = re.sub(r"\s+", "", code_only(method(policy, "applyWaveSettings")))
                    for assignment in (
                        "h1D1ToH1EntryPolicyEnabled=fromTimeFrame==PERIOD_H1",
                        "h1Mn1AndW1Ema200Required=false",
                        "m15D1ToM15EntryPolicyEnabled=fromTimeFrame==PERIOD_M15",
                        "h1H4WaveRestrictionEnabled=!fromConfig.h1D1ToH1EntryPolicyEnabled&&!fromConfig.m15D1ToM15EntryPolicyEnabled",
                        "m5Mn1AndW1Ema200Required=false",
                        "m5D1ToM5EntryPolicyEnabled=fromTimeFrame==PERIOD_M5",
                    ):
                        self.assertIn("fromConfig." + assignment + ";", wave)
                    self.assertIn("if(fromConfig.h1D1ToH1EntryPolicyEnabled||fromConfig.m15D1ToM15EntryPolicyEnabled){"
                                  "fromConfig.h1W1ConfirmationMode=H1_W1_CONFIRMATION_OFF;"
                                  "fromConfig.h1DirectionAlignmentMode=H1_DIRECTION_ALIGNMENT_D1_TO_H1;"
                                  "fromConfig.h1Ema200ConfirmationMode=H1_EMA200_CONFIRMATION_H1_AND_H4_REQUIRED;}", apply)
                else:
                    self.assertIn(f"{config_name}.applyH1EntryPolicy();", initialize)
                    self.assertNotIn("h1Mn1AndW1Ema200Required", compact)
                    self.assertNotIn("h1H4WaveRestrictionEnabled", compact)
                    self.assertNotIn("m5Mn1AndW1Ema200Required", compact)
                    self.assertNotIn("m5D1ToM5EntryPolicyEnabled", compact)

    def test_h1_constructor_and_factory_disallow_legacy_override_arguments(self):
        strategy = code_only(self.read("Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3H1.mqh"))
        compact = re.sub(r"\s+", "", strategy)
        self.assertIn(
            "ExpertAdvisorMtf3In3H1(MarketContext&fromMarketContext,boolfromIsDrawArrow=true,boolfromDirectionCorrectionEnabled=false,"
            "boolfromRequireMn1AndW1Ema200=false,boolfromH4WaveRestrictionEnabled=true)"
            ":ExpertAdvisorMTF_3in3(fromMarketContext,fromIsDrawArrow,"
            "Mtf3In3H1Policy::getW1ConfirmationMode(fromRequireMn1AndW1Ema200),"
            "Mtf3In3H1Policy::getDirectionAlignmentMode(fromRequireMn1AndW1Ema200),"
            "Mtf3In3H1Policy::getEma200ConfirmationMode())", compact,
        )
        factory = re.sub(r"\s+", "", code_only(self.read("Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3Factory.mqh")))
        self.assertIn(
            "if(fromMarketContext.timeFrame==PERIOD_H1){"
            "returnnewExpertAdvisorMtf3In3H1(fromMarketContext,fromConfig.isDrawArrow,fromConfig.h1DirectionCorrectionEnabled,"
            "fromConfig.h1Mn1AndW1Ema200Required,fromConfig.h1H4WaveRestrictionEnabled);}", factory,
        )
        self.assertIn("boolfromH1DirectionCorrectionEnabled=false", factory)
        self.assertIn("boolfromH1Mn1AndW1Ema200Required=false", factory)
        self.assertIn("config.h1Mn1AndW1Ema200Required=fromH1Mn1AndW1Ema200Required;", factory)
        self.assertEqual(factory.count("fromConfig.h1Mn1AndW1Ema200Required"), 2)
        self.assertIn("this.isH4WaveRestrictionEnabled=fromH4WaveRestrictionEnabled;", compact)
        self.assertIn("boolfromH1H4WaveRestrictionEnabled=true", factory)
        self.assertIn("config.h1H4WaveRestrictionEnabled=fromH1H4WaveRestrictionEnabled;", factory)
        self.assertEqual(factory.count("fromConfig.h1H4WaveRestrictionEnabled"), 2)
        # The other-timeframe compatibility signature is intentionally retained.
        for argument in ("fromH1W1ConfirmationMode", "fromH1DirectionAlignmentMode", "fromH1Ema200ConfirmationMode"):
            self.assertIn(argument, factory)

    def test_h1_w1_diagnostics_use_primary_analysis_not_a_separate_snapshot(self):
        strategy = self.read("Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3H1.mqh")
        body = code_only(method(strategy, "isTimeFrameHigherConfirmationConditionMatched"))
        self.assertIn("this.elliotAll.getElliot(PERIOD_W1)", body)
        self.assertNotIn("getH1W1ConfirmationElliot", body)
        self.assertIn("elliotW1", body)
        legacy = code_only(self.read("Include/MstngEa/App/EaController.mqh"))
        self.assertNotIn("setH1W1ConfirmationElliot", legacy)

    def test_m15_explicit_policy_keeps_legacy_defaults_and_disables_normal_fe_limits(self):
        strategy = re.sub(r"\s+", "", code_only(self.read("Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3M15.mqh")))
        self.assertIn("boolfromRequireMn1AndW1Ema200=false,boolfromH4WaveRestrictionEnabled=true", strategy)
        for suffix in ("W1ConfirmationMode", "DirectionAlignmentMode"):
            self.assertIn(f"Mtf3In3H1Policy::get{suffix}(fromRequireMn1AndW1Ema200)", strategy)
        self.assertIn("this.isH4WaveRestrictionEnabled=fromH4WaveRestrictionEnabled;", strategy)

        indicator = self.read("Indicators/ZigZagElliot.mq5")
        policy = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotTimeFramePolicy.mqh")
        inputs = re.sub(r"\s+", "", method(policy, "applyEntryInputs"))
        self.assertIn("fromConfig.m15H4MaxFibonacciExpansionPercent=0.0;", inputs)
        self.assertIn("return 0.0;", method(policy, "getM15H1MaxFibonacciExpansionPercent"))
        initialize = re.sub(r"\s+", "", code_only(method(indicator, "OnInit")))
        self.assertIn("applyInputSettings(config);", initialize)
        self.assertIn("applyEntrySettings(fromConfig);", method(indicator, "applyInputSettings"))
        entry = re.sub(r"\s+", "", code_only(method(indicator, "applyEntrySettings")))
        self.assertIn("ZigZagElliotTimeFramePolicy::applyEntryInputs(fromConfig,_Period,", entry)
        self.assertIn("fromConfig.m15H1MaxFibonacciExpansionPercent=getM15H1MaxFibonacciExpansionPercent();", inputs)
        validator = self.read("Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotConfigValidator.mqh")
        self.assertIn("ZigZagElliotConfigValidator::validateInputs(_Period,rangeMode,"
                      "h1RangeWarningJpyPips,m1CurrencyStrengthGapDirectionMode,ZigZagElliotTimeFramePolicy::getM15H1MaxFibonacciExpansionPercent());",
                      initialize)
        self.assertNotIn("m15H4MaxFibonacciExpansionPercent", code_only(validator))
        self.assertIn("MathIsValidNumber(fromH1MaxFe)", method(validator, "validateInputs"))
        session = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertDatabaseSession.mqh")
        self.assertIn("Mtf3In3AlertRunBuilder::build", method(session, "setDatabaseRun"))
        recorded = re.sub(r"\s+", "", normal_run_input_body())
        self.assertIn(
            'inputText+="|m15H4MaxFibonacciExpansionPercent="+DoubleToString(this.config.m15H4MaxFibonacciExpansionPercent,1);',
            recorded,
        )

    def test_m5_explicit_policies_use_own_flags_and_keep_legacy_defaults(self):
        indicator = re.sub(r"\s+", "", code_only(self.read("Indicators/ZigZagElliot.mq5")))
        self.assertIn("boolm5CurrencyStrengthEntryFilterEnabled=ZZE_DEFAULT_M5_STRENGTH_FILTER;", indicator)
        self.assertIn("constintm5CurrencyStrengthMinimumRankDifference=ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE;", indicator)
        policy = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotTimeFramePolicy.mqh")
        self.assertIn("#define ZZE_DEFAULT_M5_STRENGTH_FILTER true", policy)
        self.assertIn("const int ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE = 1;", policy)
        self.assertIn(
            "if(fromTimeFrame==PERIOD_M5){"
            "fromConfig.currencyStrengthEntryFilterEnabled=fromM5Filter;"
            "fromConfig.m5CurrencyStrengthMinimumRankDifference=fromM5MinimumRankDifference;}",
            re.sub(r"\s+", "", code_only(method(policy, "applyStrengthFilter"))),
        )
        strategy = re.sub(r"\s+", "", code_only(self.read("Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3M5.mqh")))
        self.assertIn(
            "ExpertAdvisorMtf3In3M5(MarketContext&fromMarketContext,boolfromIsDrawArrow=true,"
            "boolfromRequireMn1AndW1Ema200=false,boolfromD1ToM5EntryPolicyEnabled=false,"
            "intfromCurrencyStrengthMinimumRankDifference=4)"
            ":ExpertAdvisorMTF_3in3(fromMarketContext,fromIsDrawArrow)",
            strategy,
        )
        self.assertIn("this.isMn1AndW1Ema200Required=fromRequireMn1AndW1Ema200;", strategy)
        self.assertIn("this.isD1ToM5EntryPolicyEnabled=fromD1ToM5EntryPolicyEnabled;", strategy)
        factory = re.sub(r"\s+", "", code_only(self.read("Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3Factory.mqh")))
        self.assertIn("boolfromM5Mn1AndW1Ema200Required=false", factory)
        self.assertIn("config.m5Mn1AndW1Ema200Required=fromM5Mn1AndW1Ema200Required;", factory)
        self.assertEqual(factory.count("fromConfig.m5Mn1AndW1Ema200Required"), 1)
        self.assertIn("boolfromM5D1ToM5EntryPolicyEnabled=false", factory)
        self.assertIn("config.m5D1ToM5EntryPolicyEnabled=fromM5D1ToM5EntryPolicyEnabled;", factory)
        self.assertEqual(factory.count("fromConfig.m5D1ToM5EntryPolicyEnabled"), 1)

    def test_normal_and_list_normalize_before_factory_and_run_record(self):
        for name in ("Mtf3In3AlertController", "Mtf3In3AlertAllController"):
            with self.subTest(controller=name):
                source = self.read(f"Include/Mstng/Indicator/ZigZagElliot/Alert/{name}.mqh")
                source = source[source.index(f"class {name} {{"):]
                initialize = code_only(method(source, "initialize"))
                if name == "Mtf3In3AlertController":
                    indicator = self.read("Indicators/ZigZagElliot.mq5")
                    entry = code_only(method(indicator, "OnInit"))
                    self.assertLess(entry.index("applyInputSettings(config);"), entry.index("gController.initialize("))
                    policy = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotTimeFramePolicy.mqh")
                    self.assertEqual(code_only(method(policy, "apply")).count("fromConfig.applyH1EntryPolicy();"), 1)
                    main = self.read("Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotController.mqh")
                    main += self.read("Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotChartLifecycle.mqh")
                    self.assertNotIn("applyH1EntryPolicy(", code_only(main))
                    self.assertNotIn("applyH1EntryPolicy(", code_only(source))
                    self.assertLess(method(main, "initialize").index("this.config = fromConfig;"),
                                    method(main, "initialize").index("this.initializeControllers("))
                    self.assertIn("this.createControllers()", method(main, "initializeControllers"))
                    builder = self.read("Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotControllerFactory.mqh")
                    self.assertIn("ZigZagElliotControllerFactory::createAlertController(this.marketContext, this.config,", method(main, "createControllers"))
                    self.assertRegex(method(builder, "createAlertController"), r"fromAlert\.initialize\(\s*fromMarketContext,\s*fromConfig\s*\)")
                    call = "ZigZagElliotStrategyFactory::create(this.marketContext, this.config)"
                    self.assertLess(initialize.index("this.config = fromConfig;"), initialize.index(call))
                    self.assertLess(initialize.index(call), initialize.index("this.initializeDatabase();"))
                    factory = code_only(self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/ZigZagElliotStrategyFactory.mqh"))
                    for field in ("h1Mn1AndW1Ema200Required", "h1H4WaveRestrictionEnabled",
                                  "m5Mn1AndW1Ema200Required", "m5D1ToM5EntryPolicyEnabled",
                                  "m5CurrencyStrengthMinimumRankDifference"):
                        assignment = f"strategyConfig.{field} = fromConfig.{field};"
                        self.assertLess(factory.index(assignment), factory.index("ExpertAdvisorMtf3In3Factory::create("))
                    self.assertIn("ExpertAdvisorMtf3In3Factory::create(fromMarketContext,strategyConfig)",
                                  re.sub(r"\s+", "", factory))
                else:
                    self.assertLess(initialize.index("this.config = fromConfig;"),
                                    initialize.index("this.config.applyH1EntryPolicy();"))
                    self.assertLess(initialize.index("this.config.applyH1EntryPolicy();"),
                                    initialize.index("this.initializeSymbolStates(fromSymbolNameInfoAll)"))
                    symbols = code_only(method(source, "initializeSymbolStates"))
                    self.assertLess(symbols.index("state.initialize(info.symbolName, this.config)"),
                                    symbols.index("this.symbolStates.Add(state)"))
                    self.assertNotIn("h1Mn1AndW1Ema200Required", code_only(source))
                    self.assertNotIn("h1H4WaveRestrictionEnabled", code_only(source))
                    self.assertNotIn("m5Mn1AndW1Ema200Required", code_only(source))
                    self.assertNotIn("m5D1ToM5EntryPolicyEnabled", code_only(source))
                if name == "Mtf3In3AlertController":
                    session = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertDatabaseSession.mqh")
                    self.assertIn("this.databaseSession.open(this.config,", method(source, "initializeDatabase"))
                    self.assertIn("Mtf3In3AlertRunBuilder::build", method(session, "setDatabaseRun"))
                    text = normal_run_input_body()
                    self.assertIn(
                        'if(this.marketContext.timeFrame==PERIOD_H1||this.marketContext.timeFrame==PERIOD_M15)'
                        '{inputText+="|h1H4WaveRestrictionEnabled="'
                        '+(string)this.config.h1H4WaveRestrictionEnabled;}',
                        re.sub(r"\s+", "", text),
                    )
                    self.assertIn(
                        'if(this.marketContext.timeFrame==PERIOD_M5){inputText+="|m5Mn1AndW1Ema200Required="'
                        '+(string)this.config.m5Mn1AndW1Ema200Required;'
                        'inputText+="|m5D1ToM5EntryPolicyEnabled="'
                        '+(string)this.config.m5D1ToM5EntryPolicyEnabled;'
                        'if(this.config.m5D1ToM5EntryPolicyEnabled){'
                        'ZigZagElliotEntryPolicypolicy;policy.loadM5();'
                        'if(this.config.useIndicatorDirectionCorrection){'
                        'inputText+="|m5DirectionCorrectionCondition=D1_OR_H4_OR_H1_OR_M15_MAX2_H4_H1_EMA200";'
                        '}else{'
                        'inputText+="|m5DirectionCorrectionCondition=D1_OR_H4_OR_H1_OR_M15_ONE";'
                        '}'
                        'inputText+="|m5Ema200ConfirmationMode="+getEma200Policy(policy.requireH4Ema200);'
                        'inputText+="|m5H4Ema200FilterEnabled="+(string)policy.requireH4Ema200;'
                        'inputText+=getRangeFilterText("m5",policy.limitH1Range,policy.rangeMode);'
                        'inputText+="|m5Wave3FibonacciExpansionLimitEnabled=false";'
                        'inputText+="|m5MainWaveCondition=M15_1_OR_3_OR_5_AND_M5_1_OR_3_OR_5";'
                        'inputText+="|m5D1WaveDirectionCondition=ADOPTED_WAVE_MATCH_ENTRY";'
                        'inputText+="|m5LongMediumStrengthCondition=DIRECTION_ONLY";'
                        'inputText+="|m5MediumShortStrengthCondition=DIRECTION_ONLY";'
                        'inputText+="|m5CurrencyStrengthMinimumRankDifference=1";'
                        'inputText+="|m5StrengthGapDirectionRequired=false";}}',
                        re.sub(r"\s+", "", text),
                    )
                else:
                    self.assertIn("this.run.initializeDatabase()", initialize)
                    source = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertAllRun.mqh")
                    text = method(source, "createInputText")
                    builder = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunInputBuilder.mqh")
                    for helper in ("appendH1Settings", "appendStrengthSourceSettings"):
                        call = f"Mtf3In3AlertRunInputBuilder::{helper}(inputText, this.config);"
                        self.assertIn(call, text)
                        text = text.replace(call, method(builder, helper).replace("fromConfig.", "this.config."))
                    self.assertLess(text.index("|h1Ema200ConfirmationMode="), text.index("|currencyStrengthEnabled="))
                    self.assertLess(text.index("|currencyStrengthVoteWeightMode="), text.index("|executionScope="))
                for suffix in ("DirectionAlignmentMode", "W1ConfirmationMode", "Ema200ConfirmationMode"):
                    self.assertRegex(
                        text, rf'inputText\s*\+=\s*"\|h1{suffix}="\s*\+\s*'
                        rf"getH1{suffix}Text\(\s*this\.config\.h1{suffix}\s*\)\s*;",
                    )
                if name == "Mtf3In3AlertAllController":
                    run_body = method(source, "setDatabaseRun")
                else:
                    run_source = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunBuilder.mqh")
                    run_body = method(run_source, "build")
                    self.assertIn("applyProgramInformation(fromConfig, fromTimeFrame, fromRun);", run_body)
                    run_body += method(run_source, "applyProgramInformation")
                    run_body = run_body.replace("fromRun", "this.databaseRun").replace("fromConfig", "this.config").replace("fromTimeFrame", "this.marketContext.timeFrame")
                    run_body = run_body.replace("Mtf3In3AlertRunInputBuilder::createInputText(this.config, this.marketContext.timeFrame, fromEffectiveSaveStartTime)", "this.createInputText()")
                saved = re.sub(r"\s+", "", code_only(run_body))
                self.assertIn("stringinputText=this.createInputText();", saved)
                self.assertRegex(saved, r"ZigZagElliotRunBuilder::initialize\(this.databaseRun,[^;]+,inputText\);")
                common = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Save/ZigZagElliotRunBuilder.mqh")
                self.assertIn("applyInputSettings(fromInputText, fromRun);", method(common, "initialize"))
                inputs = method(common, "applyInputSettings")
                self.assertIn("fromRun.inputText = fromInputText;", inputs)
                self.assertIn("fromRun.inputHash = TextHashUtil::createFnv1a64(fromInputText);", inputs)
                if name == "Mtf3In3AlertController":
                    self.assertIn("this.databaseRun.strategyVersion=Mtf3In3StrategyVersion::resolve(this.config,this.marketContext.timeFrame);", saved)
                    version = self.read("Include/Mstng/Indicator/ZigZagElliot/Alert/Policy/Mtf3In3StrategyVersion.mqh")
                    self.assertIn("resolveM5Version(fromConfig)", method(version, "resolve"))
                    self.assertIn(
                        'if(fromConfig.m5D1ToM5EntryPolicyEnabled){'
                        'strategyVersion="MTF3IN3_M5_D1_WAVE_EMA_H1_H4_H1_RANGE_NO_FE_WAVES135_V47";}',
                        re.sub(r"\s+", "", method(version, "resolveM5Version")),
                    )

    def test_legacy_ea_uses_policy_and_expands_h1_and_m5_mtf3_history(self):
        expert = self.read("Experts/MstngEa.mq5")
        source = code_only(expert)
        self.assertNotRegex(source, r"\b(?:input|sinput)\b[^;]*\bInpH1(?:W1|Ema200)ConfirmationMode\b")
        initialize = re.sub(r"\s+", "", code_only(method(expert, "OnInit")))
        for suffix in ("W1ConfirmationMode", "Ema200ConfirmationMode"):
            self.assertIn(f"g_eaConfig.h1{suffix}=Mtf3In3H1Policy::get{suffix}();", initialize)
        self.assertIn(
            "if((g_timeFrame==PERIOD_H1||g_timeFrame==PERIOD_M5)&&InpStrategyType==STRATEGY_TYPE_MTF_3IN3){"
            "g_oscillatorHandlePool.setTimeframesFromMn1To();}else{"
            "g_oscillatorHandlePool.setTimeframesFromD1To();}", initialize,
        )
        controller = self.read("Include/MstngEa/App/EaController.mqh")
        analysis = re.sub(r"\s+", "", code_only(method(controller, "initializeElliotAll")))
        self.assertIn(
            "if((this.eaContext.marketContext.timeFrame==PERIOD_H1"
            "||this.eaContext.marketContext.timeFrame==PERIOD_M5)"
            "&&this.eaContext.eaConfig.strategyType==STRATEGY_TYPE_MTF_3IN3){"
            "elliotAllValue.setAnalysisStartTimeFrame(Mtf3In3H1Policy::getAnalysisStartTimeFrame());}", analysis,
        )
        adapter = self.read("Include/MstngEa/Strategy/ExpertAdvisorMtf3In3Adapter.mqh")
        adapter_init = re.sub(r"\s+", "", code_only(method(adapter, "initialize")))
        self.assertIn("H1DirectionAlignmentModedirectionAlignmentMode=H1_DIRECTION_ALIGNMENT_D1_TO_H1;", adapter_init)
        self.assertIn("H1W1ConfirmationModew1ConfirmationMode=fromH1W1ConfirmationMode;", adapter_init)
        self.assertIn("H1Ema200ConfirmationModeema200ConfirmationMode=fromH1Ema200ConfirmationMode;", adapter_init)
        self.assertIn(
            "if(fromMarketContext.timeFrame==PERIOD_H1){"
            "directionAlignmentMode=Mtf3In3H1Policy::getDirectionAlignmentMode();"
            "w1ConfirmationMode=Mtf3In3H1Policy::getW1ConfirmationMode();"
            "ema200ConfirmationMode=Mtf3In3H1Policy::getEma200ConfirmationMode();}", adapter_init,
        )

    def test_shared_observe_mode_keeps_numeric_value_text_and_nonblocking_gate(self):
        mode = (ROOT / "Include/Mstng/ExpertAdvisor/H1/H1W1ConfirmationMode.mqh").read_text(encoding="utf-8-sig")
        self.assertRegex(code_only(mode), r"\bH1_W1_CONFIRMATION_OBSERVE_ONLY\s*=\s*1\b")
        self.assertRegex(
            method(mode, "getH1W1ConfirmationModeText"),
            r'if\s*\(fromMode\s*==\s*H1_W1_CONFIRMATION_OBSERVE_ONLY\)\s*\{\s*return "OBSERVE_ONLY";',
        )
        decision = (ROOT / "Include/Mstng/ExpertAdvisor/H1/H1W1ConfirmationDecision.mqh").read_text(encoding="utf-8-sig")
        evaluate = re.sub(r"\s+", "", code_only(method(decision, "evaluate")))
        self.assertIn(
            "fromResult.isPassed=isOrPassed;if(fromMode==H1_W1_CONFIRMATION_OBSERVE_ONLY){returntrue;}",
            evaluate,
        )


    def test_shared_direction_enum_values_and_canonical_suffix_are_preserved(self):
        mode = (ROOT / "Include/Mstng/ExpertAdvisor/H1/H1DirectionAlignmentMode.mqh").read_text(encoding="utf-8-sig")
        self.assertEqual(
            re.findall(r"\b(H1_DIRECTION_ALIGNMENT_\w+)\s*=\s*(\d+)\b", code_only(mode)),
            [
                ("H1_DIRECTION_ALIGNMENT_D1_TO_H1", "0"),
                ("H1_DIRECTION_ALIGNMENT_MN1_TO_H1_OBSERVE", "1"),
                ("H1_DIRECTION_ALIGNMENT_MN1_TO_H1_REQUIRED", "2"),
                ("H1_DIRECTION_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED", "3"),
            ],
        )
        self.assertRegex(
            method(mode, "getH1DirectionAlignmentModeText"),
            r"if\s*\(fromMode\s*==\s*H1_DIRECTION_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED\)"
            r'\s*\{\s*return "W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED";',
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
