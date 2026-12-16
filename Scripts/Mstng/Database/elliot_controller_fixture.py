"""Bind MQL controller delegates to the existing C# event fixtures."""

import re

from test_m5_observation_history_reader import ROOT, method


def delegate(owner, component, name):
    """Resolve the real call arguments, keeping the production method body and branches."""
    source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot" / (component + ".mqh")).read_text(encoding="utf-8-sig")
    target = component + "::" + name
    call = re.search(re.escape(target) + r"\(([^()]+)\)", owner)
    signature = re.search(r"\bstatic\s+\w+\s+" + name + r"\(([^)]+)\)", source)
    if not call or not signature:
        raise AssertionError(f"Missing delegate or declaration: {target}")
    params = re.findall(r"\bfrom\w+\b", signature[1])
    args = [arg.strip() for arg in call[1].split(",")]
    bindings = dict(zip(params, args, strict=True))
    body = method(source.replace("static ElliotUpdateResult ", "static int "), name)
    return re.sub(r"\bfrom\w+\b", lambda match: bindings.get(match[0], match[0]), body)
