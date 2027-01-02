"""Regression checks for the normal ZigZagElliot tester Alert DB save boundary.

Pure production MQL helpers are extracted and translated to Python for boundary
execution. Separate source-wiring checks protect analysis/count ordering, CSV,
and the six-argument snapshot transaction. This does not execute MQL or MT5.

Run: python -B -m unittest discover -s Scripts/Mstng/Database
     -p test_zigzag_elliot_alert_save_start.py -v
"""

import ast
import re
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/ExpertAdvisor/Tests"))
from Shared.test_h1_ea_tester_warmup_contract import block_end, code_only, method

FIELD = "mtf3In3AlertTesterSaveStartTime"


def compact(source):
    return re.sub(r"\s+", "", code_only(source))


def translate_predicate(source, name):
    """Translate only if/return boolean helpers; reject any added side effects."""
    body = code_only(method(source, name))
    body = body.replace("MQLInfoInteger(MQL_TESTER)", "is_tester")
    body = body.replace("Util::isStrategyTester()", "is_tester")
    body = body.replace("this.saveStartTime", "config." + FIELD)
    body = body.replace("this.config.", "config.")
    body = re.sub(r"\btrue\b", "True", body)
    body = re.sub(r"\bfalse\b", "False", body)
    body = re.sub(r"!(?!=)", " not ", body)
    body = body.replace("&&", " and ").replace("||", " or ")
    lines = ["def extracted(config, is_tester, fromCurrentBarTime=0):"]
    indentation = 1
    statement = ""
    for token in re.split(r"([{};])", body):
        if token == "{":
            match = re.fullmatch(r"if\s*\((.*)\)", statement, re.DOTALL)
            if match is None:
                raise AssertionError("Unsupported MQL block: " + statement)
            lines.append("    " * indentation + "if " + " ".join(match[1].split()) + ":")
            indentation += 1
            statement = ""
        elif token == "}":
            if statement.strip():
                raise AssertionError("Unexpected statement before block close")
            indentation -= 1
        elif token == ";":
            if not statement.startswith("return "):
                raise AssertionError("Expected side-effect-free return: " + statement)
            lines.append("    " * indentation + " ".join(statement.split()))
            statement = ""
        else:
            statement += token.strip()
    if statement or indentation != 1:
        raise AssertionError("Unexpected incomplete helper")
    tree = ast.parse("\n".join(lines))
    allowed = (ast.Module, ast.FunctionDef, ast.arguments, ast.arg, ast.If,
               ast.Return, ast.BoolOp, ast.And, ast.Or, ast.UnaryOp, ast.Not,
               ast.Compare, ast.Eq, ast.NotEq, ast.Gt, ast.GtE, ast.Lt, ast.LtE,
               ast.Name, ast.Load, ast.Attribute, ast.Constant)
    for node in ast.walk(tree):
        if not isinstance(node, allowed):
            raise AssertionError("Unexpected translated syntax: " + ast.dump(node))
    namespace = {"__builtins__": {}}
    exec(compile(tree, "<extracted " + name + ">", "exec"), namespace)
    return namespace["extracted"]


def enclosing_blocks(source, offset):
    """Return block bodies containing a call without matching its literal text."""
    masked = code_only(source)
    bodies = []
    for opening in range(offset):
        if masked[opening] != "{":
            continue
        end = block_end(masked, opening)
        if end > offset:
            bodies.append((opening, end, source[opening + 1:end]))
    return bodies


class ZigZagElliotAlertSaveStartTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        paths = {
            "indicator": "Indicators/ZigZagElliot.mq5",
            "config": "Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotConfig.mqh",
            "session": "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertDatabaseSession.mqh",
            "controller": "Include/Mstng/Indicator/ZigZagElliot/Alert/Mtf3In3AlertController.mqh",
            "period": "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertSavePeriod.mqh",
            "writer": "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertSnapshotWriter.mqh",
            "run_input": "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunInputBuilder.mqh",
            "common_run": "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/ZigZagElliotRunBuilder.mqh",
            "run_builder": "Include/Mstng/Indicator/ZigZagElliot/Alert/Save/Mtf3In3AlertRunBuilder.mqh",
            "main": "Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotController.mqh",
            "lifecycle": "Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotChartLifecycle.mqh",
            "strategy": "Include/Mstng/ExpertAdvisor/AbstractExpertAdvisor.mqh",
            "builder": "Include/Mstng/ExpertAdvisor/Snapshot/Mtf3In3AlertSnapshotBuilder.mqh",
        }
        for name, path in paths.items():
            setattr(cls, name, (ROOT / path).read_text(encoding="utf-8-sig"))
        cls.controller = cls.controller.replace("ZigZagElliotAlertExecutionResult executeWithResult(", "bool executeWithResult(")
        cls.gate = staticmethod(translate_predicate(cls.period, "isDatabaseSaveTimeReached"))
        cls.effective_start = staticmethod(translate_predicate(cls.period, "getEffectiveDatabaseSaveStartTime"))

    def allowed(self, configured, bar, tester=True):
        return self.gate(SimpleNamespace(**{FIELD: configured}), tester, bar)

    def test_actual_helper_before_exact_after_and_missing_bar(self):
        start = 1785542400
        for label, bar, expected in (
            ("previous M5", start - 300, False), ("one second before", start - 1, False),
            ("inclusive start", start, True), ("one second after", start + 1, True),
            ("next M5", start + 300, True), ("missing bar", 0, False),
            ("invalid bar", -1, False),
        ):
            with self.subTest(label=label):
                self.assertIs(self.allowed(start, bar), expected)

    def test_actual_helper_does_not_round_nonaligned_start_or_latch_open(self):
        start = 1785542400
        for bar, expected in ((start, False), (start + 300, True), (start, False)):
            with self.subTest(bar=bar, expected=expected):
                self.assertIs(self.allowed(start + 120, bar), expected)

    def test_actual_helpers_keep_default_and_live_compatible(self):
        for tester in (False, True):
            for bar in (-1, 0, 1785542100, 1785542400, 1785542700):
                with self.subTest(tester=tester, bar=bar):
                    self.assertIs(self.allowed(0, bar, tester), True)
                    self.assertIs(self.allowed(1785542400, bar, False), True)
        for configured in (0, 1785542520):
            config = SimpleNamespace(**{FIELD: configured})
            self.assertEqual(0, self.effective_start(config, False))
            self.assertEqual(configured, self.effective_start(config, True))

    def test_default_is_zero_and_indicator_forwards_input(self):
        self.assertRegex(self.indicator, r"datetime\s+" + FIELD + r"\s*=\s*0\s*;")
        self.assertIn("this.initializeDatabaseDefaults();", compact(method(self.config, "ZigZagElliotConfig")))
        self.assertIn("this." + FIELD + "=0;", compact(method(self.config, "initializeDatabaseDefaults")))
        self.assertIn("applyInputSettings(config);", compact(method(self.indicator, "OnInit")))
        self.assertIn("applyDatabaseSettings(fromConfig);", compact(method(self.indicator, "applyInputSettings")))
        self.assertIn("fromConfig." + FIELD + "=" + FIELD + ";", compact(method(self.indicator, "applyDatabaseSettings")))
        self.assertIn("this.config=fromConfig;", compact(method(self.controller, "initialize")))
        initialize = compact(method(self.controller, "initialize"))
        self.assertIn("this.databaseSession.initialize(this.marketContext,this.config." + FIELD + ");", initialize)
        self.assertLess(initialize.index("this.databaseSession.initialize("), initialize.index("this.initializeDatabase()"))
        self.assertIn("this.snapshotWriter.reset();", method(self.session, "releaseDatabase"))

    def test_decision_trace_is_limited_to_first_completed_live_m1_judgment(self):
        evaluate = compact(method(self.controller, "evaluateSignal"))
        self.assertLess(evaluate.index("fromJudgment.analyzeAndCapture("), evaluate.index("this.recordM1Decision("))
        trace = compact(method(self.controller, "recordM1Decision"))
        for guard in ("this.marketContext.timeFrame!=PERIOD_M1", "fromBar<=0", "fromBar==this.lastDecisionBar",
                      "fromJudgment.pending", "Util::isStrategyTester()"):
            self.assertLess(trace.index(guard), trace.index("return;"))
        self.assertLess(trace.index("return;"), trace.index("this.lastDecisionBar=fromBar;"))
        self.assertLess(trace.index("this.lastDecisionBar=fromBar;"), trace.index("this.logger.info("))
        self.assertIn("M1_DECISION", method(self.controller, "recordM1Decision"))
        self.assertIn("this.lastDecisionBar=0;", compact(method(self.controller, "initialize")))

    def test_gate_only_wraps_database_after_analysis_and_leaves_csv_outside(self):
        execute = method(self.controller, "executeWithResult")
        normalized = compact(execute)
        evaluate = compact(method(self.controller, "evaluateSignal"))
        self.assertEqual(evaluate.count("fromJudgment.analyzeAndCapture(this.expertAdvisorMtf3In3,fromElliotAll,this.signalCount);"), 1)
        gate = normalized.index("this.databaseSession.isSaveAllowed(")
        writer = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/Mtf3In3AlertOutput.mqh").read_text(encoding="utf-8-sig")
        output = method(writer, "processAlert")
        saved = output.index("fromDatabaseSession.save(")
        self.assertEqual(normalized.count("Mtf3In3AlertOutput::processAlert("), 1)
        self.assertIn("Mtf3In3AlertOutput::processAlert(this.marketContext,this.config,fromElliotAll,judgment,"
                      "isDatabaseSaveAllowed,this.databaseSession,this.testerProgress,this.logger,__FUNCTION__);", normalized)
        self.assertLess(normalized.index("if(!judgment.result.isAlert)"), normalized.index("Mtf3In3AlertOutput::processAlert("))
        self.assertNotIn("this.databaseSession.save(", execute)
        self.assertNotIn(".analyze(", output)
        judgment = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Alert/ZigZagElliotJudgmentResult.mqh").read_text(encoding="utf-8-sig")
        self.assertEqual(method(judgment, "capture").count("fromStrategy.getAlertResult()"), 1)
        analyze = compact(method(judgment, "analyzeAndCapture"))
        self.assertEqual(analyze, "fromStrategy.analyze(fromOriginal,fromCount,ZZE_ENTRY_SIGNAL_COUNT,EA_CSV_DISABLED);this.capture(fromStrategy);")
        self.assertNotIn(".getAlertResult()", output)
        self.assertIn("if(isDatabaseSaveAllowed){judgment.captureAlertText(", normalized)
        background = compact(method(self.controller, "applyEntryBackground"))
        self.assertIn("if(fromJudgment.result.isAlert){this.lastExecution.background.applyAlert(fromJudgment.result);}", background)
        self.assertIn("else{fromJudgment.capturePreparation(this.expertAdvisorMtf3In3);"
                      "this.lastExecution.background.applyPreparation(fromJudgment.preparationDirection);}", background)
        apply = normalized.index("if(fromShowEntryBackground){this.applyEntryBackground(judgment);}")
        self.assertLess(gate, apply)
        self.assertLess(apply, normalized.index("if(!judgment.result.isAlert)"))
        self.assertLess(normalized.index("this.evaluateSignal(fromElliotAll,judgment);"), gate)
        self.assertEqual(normalized.count("this.databaseSession.isSaveAllowed("), 1)
        blocks = enclosing_blocks(output, saved)
        database_blocks = [item for item in blocks
                           if "fromDatabaseSession.save(" in item[2]]
        self.assertEqual(1, len(database_blocks))
        opening, end, block = database_blocks[0]
        condition = output[output.rfind("if", 0, opening):opening]
        self.assertEqual("if(fromDatabaseSaveAllowed)", compact(condition))
        gate_body = method(self.writer, "isSaveAllowed")
        gate_offset = gate_body.index("this.savePeriod.isDatabaseSaveTimeReached(")
        eligibility_blocks = enclosing_blocks(gate_body, gate_offset)
        self.assertEqual(1, len(eligibility_blocks))
        eligibility_opening = eligibility_blocks[0][0]
        eligibility = gate_body[gate_body.rfind("if", 0, eligibility_opening):eligibility_opening]
        for required in ("fromEnabled", "fromReady", "isAnalysisSucceeded"):
            self.assertIn(required, eligibility)
        self.assertIn("fromElliotAll.elliotCurrent!=NULL", compact(eligibility))
        self.assertIn("this.databaseSession.isSaveAllowed(fromElliotAll,this.config.mtf3In3AlertDatabaseEnabled)", normalized)
        self.assertIn("this.snapshotWriter.isSaveAllowed(fromElliotAll,fromEnabled,this.isReady())",
                      compact(method(self.session, "isSaveAllowed")))
        self.assertIn("this.snapshotWriter.initialize(fromMarketContext,fromSaveStartTime);",
                      compact(method(self.session, "initialize")))
        self.assertIn("isDatabaseSaveAllowed=this.savePeriod.isDatabaseSaveTimeReached(currentBarTime);", compact(gate_body))
        self.assertLess(gate, normalized.index("if(!judgment.result.isAlert)"))
        self.assertNotIn("return;", compact(block))
        self.assertNotIn("Mtf3In3AlertCsvWriter", block)
        self.assertGreater(output.index("writeAlertCsv("), end)
        self.assertIn("Mtf3In3AlertCsvWriter::write(", method(writer, "writeAlertCsv"))
        self.assertLess(output.index("Mtf3In3AlertDisplay::draw("), saved)
        prepare = method(self.controller, "prepareSignal")
        self.assertLess(prepare.index("this.canAnalyze("), prepare.index("this.restoreAlertSignalCount("))
        self.assertNotIn(FIELD, code_only(method(self.strategy, "analyze")))
        strategy = compact(method(self.strategy, "analyze"))
        self.assertIn("fromSignalCount.addCount(sourceSignalTime,sourceIsBuy)", strategy)
        self.assertIn("if(count==entryCount)", strategy)

    def test_gate_uses_snapshot_bar_and_keeps_complete_snapshot_transaction(self):
        execute = compact(method(self.writer, "isSaveAllowed") + method(self.writer, "save")
                          + method(self.writer, "persistSnapshot"))
        self.assertIn("currentOhlcBarTime", execute)
        self.assertNotIn("TimeCurrent()", execute)
        self.assertNotIn("TimeLocal()", execute)
        self.assertIn("persistenceService.saveSnapshot(fromSnapshot.alert,fromSnapshot.timeFrames,"
                      "fromSnapshot.points,fromSnapshot.correction,fromSnapshot.correctedTimeFrames,"
                      "fromSnapshot.correctedPoints)", execute)
        self.assertRegex(self.builder, r"datetime\s+currentBarTime\s*=\s*"
                         r"fromElliotAll\.elliotCurrent\.currentOhlcBarTime;")
        self.assertIn("fromEntity.currentBarTime = fromCurrentBarTime;", self.builder)

    def test_run_records_configured_effective_start_in_existing_input_hash(self):
        wrapper = compact(method(self.session, "setDatabaseRun"))
        self.assertEqual(wrapper, "Mtf3In3AlertRunBuilder::build(fromConfig,"
                         "fromTimeFrame,this.snapshotWriter.getEffectiveDatabaseSaveStartTime(),this.databaseRun);")
        input_text = method(self.run_input, "createInputText")
        self.assertIn(FIELD + "=", input_text)
        self.assertIn("mtf3In3AlertEffectiveSaveStartTime=", input_text)
        self.assertIn("fromConfig." + FIELD, input_text)
        self.assertIn("fromEffectiveSaveStartTime", input_text)
        self.assertGreaterEqual(input_text.count("formatDatabaseSaveStartTime("), 2)
        run = compact(method(self.run_builder, "build"))
        self.assertIn("stringinputText=Mtf3In3AlertRunInputBuilder::createInputText(fromConfig,fromTimeFrame,fromEffectiveSaveStartTime);", run)
        self.assertIn("ZigZagElliotRunBuilder::initialize(fromRun,localTime,marketTime,Util::isStrategyTester(),inputText);", run)
        common = compact(method(self.common_run, "initialize"))
        self.assertIn("applyInputSettings(fromInputText,fromRun);", common)
        inputs = compact(method(self.common_run, "applyInputSettings"))
        self.assertIn("fromRun.inputText=fromInputText;", inputs)
        self.assertIn("fromRun.inputHash=TextHashUtil::createFnv1a64(fromInputText);", inputs)
        self.assertIn("applyEnvironment(fromRun);", common)
        self.assertIn("fromRun.testerFrom=0;", compact(method(self.common_run, "applyEnvironment")))
        self.assertIn("ZigZagElliotRunBuilder::applyAlertProfile(fromRun);", run)
        self.assertIn("fromRun.analysisInputHash=ZigZagElliotAnalysisProfile::createHash();",
                      compact(method(self.common_run, "applyAlertProfile")))
        formatter = method(self.writer, "formatDatabaseSaveStartTime")
        self.assertIn('return "0";', formatter)
        self.assertIn("TIME_DATE | TIME_SECONDS", formatter)

    def test_negative_start_rejected_only_for_enabled_tester_database(self):
        main = method(self.main, "initialize")
        self.assertRegex(compact(main), r"if\(!this\.prepareInitialization\(__FUNCTION__\)\)\{returnINIT_PARAMETERS_INCORRECT;\}")
        prepare = compact(method(self.lifecycle, "prepareInitialization"))
        self.assertTrue(prepare.startswith("if(!this.validateInitializationSettings(fromMethod)){returnfalse;}"))
        check = method(self.lifecycle, "validateInitializationSettings")
        self.assertIn("ZigZagElliotConfigValidator::validateSettings(this.config,!this.timerMode,", compact(check))
        self.assertRegex(check, r'if \(error != ""\)\s*\{\s*this\.logger\.error\(fromMethod, error\);\s*return false;')
        self.assertTrue(check.strip().endswith("return true;"))
        validator = ROOT / "Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotConfigValidator.mqh"
        source = validator.read_text(encoding="utf-8-sig")
        self.assertIn("return validateDatabaseSettings(fromConfig, fromTester, fromOptimization);",
                      method(source, "validateSettings"))
        initialize = method(source, "validateDatabaseSettings")
        masked = code_only(initialize)
        occurrence = re.search(r"fromConfig\." + FIELD + r"\s*<\s*0", masked).start()
        matching = []
        for match in re.finditer(r"if\s*\(", masked):
            opening = masked.index("{", match.end())
            if match.start() < occurrence < opening:
                end = block_end(masked, opening)
                matching.append((initialize[match.start():opening], initialize[opening + 1:end]))
        self.assertEqual(1, len(matching))
        condition, block = matching[0]
        self.assertIn("mtf3In3AlertDatabaseEnabled", condition)
        self.assertRegex(condition, FIELD + r"\s*<\s*0")
        self.assertIn("fromTester", condition)
        self.assertIn('return "ZigZagElliot tester database save start time is invalid.";', block)


if __name__ == "__main__":
    unittest.main(verbosity=2)
