"""Verify M5/M15 data types, reset coverage and persistence defaults."""

from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import ROOT, code_only, method


def entity(name, period=""):
    if period == "H1":
        path = ROOT / "Include/Mstng/Database/Entity/H1Ea" / f"H1Ea{name}.mqh"
        return path.read_text(encoding="utf-8-sig")
    package = f"Mstng{period}Ea" if period else "MstngEaCommon"
    folder = "Strategy" if name == "StrategySnapshot" else "Persistence"
    return (ROOT / "Include" / package / folder / f"{period}Ea{name}.mqh").read_text(encoding="utf-8-sig")


def decision_reset(period=""):
    reset = method(entity("DecisionEntity", period), "reset")
    call = f"EaDecisionFields<{period}EaDecisionEntity>::reset(this);"
    if reset.count(call) != 1:
        raise AssertionError(f"Missing common decision defaults for {period}")
    shared = method(entity("DecisionFields"), "reset").replace("fromEntity.", "this.")
    return reset.replace(call, shared)


class EaSnapshotDefaultsTest(unittest.TestCase):
    def test_all_shared_fields_reset_once(self):
        for name in ("RunEntity", "DecisionEntity", "StrategySnapshot"):
            with self.subTest(name=name):
                base = entity(name)
                fields = re.findall(r"^\s*\w+\s+(\w+);", code_only(base), re.M)
                reset = decision_reset() if name == "DecisionEntity" else method(
                    base, "resetFor" if name == "RunEntity" else "reset")
                self.assertCountEqual(fields, re.findall(r"this\.(\w+)(?:\s*=|\.reset\()", reset))
                periods = ("M5", "M15", "H1") if name == "RunEntity" else ("M5", "M15")
                for period in periods:
                    subtype = code_only(entity(name, period))
                    self.assertIn(f"struct {period}Ea{name} : Ea{name}", subtype)
                    if name == "RunEntity":
                        self.assertIn("this.reset();", method(subtype, f"{period}EaRunEntity"))
                        self.assertEqual(method(subtype, "reset").strip(), f"this.resetFor(PERIOD_{period});")
                    else:
                        self.assertNotIn("void reset(", subtype)

    def test_h1_reset_includes_common_fields_and_own_diagnostics(self):
        fields = re.findall(r"^\s*\w+\s+(\w+);", code_only(entity("DecisionEntity", "H1")), re.M)
        reset = decision_reset("H1")
        self.assertCountEqual(fields, re.findall(r"this\.(\w+)\s*=", reset))
        self.assertIn("this.h1BarTime = 0;", reset)
        self.assertIn("this.h1GmmaCrossCount = INT_MIN;", reset)
        self.assertIn("this.hasEma200ConfirmationDiagnostics = false;", reset)

    def test_missing_values_and_signal_defaults(self):
        run = method(entity("RunEntity"), "resetFor")
        self.assertIn("this.timeFrame = fromTimeFrame;", run)
        self.assertIn("this.schemaVersion = 1;", run)
        decision = entity("DecisionEntity")
        self.assertIn("this.reset();", method(decision, "EaDecisionEntity"))
        reset = decision_reset()
        for field in ("spreadPips", "requestedVolume"):
            self.assertIn(f"this.{field} = EMPTY_VALUE;", reset)
        self.assertIn('this.decision = "SKIP";', reset)
        self.assertIn("this.entryCount = 1;", reset)
        snapshot = method(entity("StrategySnapshot"), "reset")
        self.assertIn('this.reasonCode = "NOT_EVALUATED";', snapshot)
        self.assertIn("this.correctionTimeFrame = PERIOD_CURRENT;", snapshot)
        self.assertIn("this.alertResult.reset();", snapshot)


if __name__ == "__main__":
    unittest.main()
