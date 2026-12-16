"""Bind MQL controller delegates to the existing C# event fixtures."""

import re
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method


def delegate(owner, component, name, *, keep_params=0):
    """Resolve the real call arguments, keeping the production method body and branches."""
    folders = {
        "ElliotAnalysisCompletion": "Analysis",
        "ElliotAnalysisDrawController": "Chart",
        "ElliotNewBarExecutor": "Alert",
        "ElliotUpdateDiagnostics": "Timing",
        "ZigZagElliotTimerUpdateController": "Schedule",
    }
    source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot" / folders[component] / (component + ".mqh")).read_text(encoding="utf-8-sig")
    target = component + "::" + name
    call = re.search(re.escape(target) + r"\(((?:[^()]|\(\))+)\)", owner)
    signature = re.search(r"\bstatic\s+\w+\s+" + name + r"\(([^)]+)\)", source)
    if not call or not signature:
        raise AssertionError(f"Missing delegate or declaration: {target}")
    params = re.findall(r"\bfrom\w+\b", signature[1])
    args = [arg.strip() for arg in call[1].split(",")]
    bindings = dict(zip(params[keep_params:], args[keep_params:], strict=True))
    body = method(source.replace("static ElliotUpdateResult ", "static int "), name)
    return re.sub(r"\bfrom\w+\b", lambda match: bindings.get(match[0], match[0]), body)


def new_bar_methods(controller):
    """Specialize the two new-bar calls with the dependencies passed by the controller."""
    bar = delegate(method(controller.replace("ElliotUpdateResult process", "int process"), "processNewBar"),
                   "ElliotNewBarExecutor", "processNewBar")
    alert = delegate(bar.replace("executeNewBarAlert(", "ElliotNewBarExecutor::executeNewBarAlert("),
                     "ElliotNewBarExecutor", "executeNewBarAlert")
    bar = re.sub(r"executeNewBarAlert\(([^,]+),[^;]+\);", r"this.executeNewBarAlert(\1);", bar)
    return {"processNewBar": bar, "executeNewBarAlert": alert}
