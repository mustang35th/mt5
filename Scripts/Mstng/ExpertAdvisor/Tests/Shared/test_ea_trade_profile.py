"""Exercise profile construction with the actual MQL time frame labels and policy calls."""

from pathlib import Path
import re
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import ROOT, method
from Shared.test_mtf3in3_factory_config import run_csharp


RUNTIME = ROOT / "Include/MstngEaCommon/Runtime"


def trail_keys():
    policy = (RUNTIME / "EaProtectionPolicy.mqh").read_text(encoding="utf-8-sig")
    return "".join("string " + name + "(string fromLabel){" + method(policy, name) + "}\n"
                   for name in ("trailStopLossSource", "trailCrossedReason"))


class EaTradeProfileTest(unittest.TestCase):
    def test_close_reason_preserves_intent_and_rejects_cross_period_sources(self):
        policy = (RUNTIME / "EaProtectionPolicy.mqh").read_text(encoding="utf-8-sig")
        source = "public class CloseFixture {" + trail_keys()
        source += "string closeReason(string fromLabel,string fromIntent,string fromSource,string fromBrokerReason){"
        shared = (RUNTIME / "EaZigZagTradePolicy.mqh").read_text(encoding="utf-8-sig")
        call = method(shared, "closeReason").replace("EaProtectionPolicy::", "")
        self.assertIn("this.label = TimeUtil::convertTimeFrameToString(fromTimeFrame);", shared)
        source += method(policy, "closeReason") + "} string label;"
        source += "string resolve(string fromIntent,string fromStopLossSource,string fromBrokerReason){"
        source += call + "} public void Run(){"
        for period in ("M5", "M15", "H1"):
            folder = ROOT / f"Include/Mstng{period}Ea/Trade"
            adapter = (folder / f"{period}EaTradePolicy.mqh").read_text(encoding="utf-8-sig")
            self.assertIn(f"EaZigZagTradePolicy<{period}EaOperationLogger>(PERIOD_{period})", adapter)
            source += f'label="{period}";'
            trail = period + "_ZIGZAG_TRAIL"
            foreign = "M5_ZIGZAG_TRAIL" if period == "H1" else "H1_ZIGZAG_TRAIL"
            for intent, origin, broker, expected in (
                ("INITIAL_STOP_LOSS_CROSSED", trail, "SL", "INITIAL_STOP_LOSS_CROSSED"),
                (trail + "_CROSSED", "EXTERNAL", "CLIENT", trail + "_CROSSED"),
                (foreign + "_CROSSED", foreign, "SL", "UNKNOWN_STOP_LOSS"),
                ("", "INITIAL_STOP_LOSS", "SL", "INITIAL_STOP_LOSS"),
                ("", trail, "SL", trail), ("", "EXTERNAL", "SL", "EXTERNAL_STOP_LOSS"),
                ("", "", "CLIENT", "EXTERNAL_CLOSE"), ("", "", "MOBILE", "EXTERNAL_CLOSE"),
                ("", "", "WEB", "EXTERNAL_CLOSE"), ("", "", "SO", "UNKNOWN_CLOSE"),
            ):
                source += (f'if(resolve("{intent}","{origin}","{broker}")!="{expected}")'
                           f'throw new System.Exception("{period} {intent} {origin} {broker}");\n')
        run_csharp(source + "}}", "(New-Object CloseFixture).Run()")

    def test_saved_keys_and_order_comments(self):
        builder = (RUNTIME / "EaTradeProfileBuilder.mqh").read_text(encoding="utf-8-sig")
        profile = (RUNTIME / "EaTradePolicy.mqh").read_text(encoding="utf-8-sig")
        profile = profile.split("struct EaTradeProfile {", 1)[1].split("EaTradeProfile()", 1)[0]
        fields = re.findall(r"\bstring (\w+);", profile)
        labels = (ROOT / "Include/Mstng/Util/TimeUtil.mqh").read_text(encoding="utf-8-sig")
        convert = method(labels, "convertTimeFrameToString")
        constants = re.findall(r"case (PERIOD_\w+):", convert)
        source = "using System;\npublic class Fixture {\n"
        for index, name in enumerate(constants):
            source += f"const int {name}={index};\n"
        source += "class Profile {public int timeFrame; public string " + ",".join(fields) + ";}\n"
        source += "string convertTimeFrameToString(int fromTimeFrame){" + convert + "}\n"
        source += trail_keys()
        build = method(builder, "build").replace("TimeUtil::", "").replace("EaProtectionPolicy::", "")
        source += "void build(Profile fromProfile,int fromTimeFrame){" + build + "}\n"
        source += "public void Run(){var fromProfile=new Profile();\n"
        periods = ("M5", "M15", "H1")
        for period in periods:
            path = ROOT / f"Include/Mstng{period}Ea/Trade/{period}EaTradePolicy.mqh"
            call = method(path.read_text(encoding="utf-8-sig"), "profile")
            source += call.replace("EaTradeProfileBuilder::", "")
            source += f'if(fromProfile.timeFrame!=PERIOD_{period})throw new Exception("timeFrame");\n'
            for field in fields:
                source += f'Console.WriteLine("{period}.{field}="+fromProfile.{field});\n'
        result = run_csharp(source + "}}", "(New-Object Fixture).Run()")
        actual = dict(line.split("=", 1) for line in result.splitlines())
        for period in periods:
            with self.subTest(period=period):
                bar = "h1_bar_time" if period == "H1" else "bar_time"
                expected = {
                    "actionUidPrefix": f"{period}_EA_ACTION_V1|",
                    "trailEvaluationUidPrefix": f"{period}_EA_TRAIL_EVALUATION_V1|",
                    "cancelUidPrefix": f"{period}_EA_CANCEL_V1|",
                    "dealAuditUidPrefix": f"{period}_EA_DEAL_AUDIT_PENDING_V1|",
                    "recoveryUidPrefix": f"{period}_EA_RECOVERY_V1|",
                    "recoverySnapshotPrefix": f"{period}_EA_RECOVERY_SNAPSHOT_V1",
                    "pendingMemoryPrefix": f"{period}_EA_PENDING_MEMORY_V1|db_raw_unavailable=1|",
                    "entryCommentPrefix": f"Mstng{period}EaV1:",
                    "closeCommentPrefix": f"Mstng{period}C:",
                    "trailStopLossSource": f"{period}_ZIGZAG_TRAIL",
                    "trailCrossedReason": f"{period}_ZIGZAG_TRAIL_CROSSED",
                    "pendingBarField": "pending_stop_loss_" + bar,
                    "lastAppliedTrailBarField": "last_applied_trail_" + bar,
                    "lastTrailEvaluatedBarField": "last_trail_evaluated_" + bar,
                }
                self.assertEqual({field: actual[f"{period}.{field}"] for field in fields}, expected)


if __name__ == "__main__":
    unittest.main()
