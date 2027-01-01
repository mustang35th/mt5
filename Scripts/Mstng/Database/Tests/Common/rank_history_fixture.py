"""Use the actual shared rank policies and cache in the simulated MQL providers."""
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method


RANK = ROOT / "Include/Mstng/Strength/Rank"


def rank_policy(*names):
    source = (RANK / "CurrencyStrengthHistoryRefreshPolicy.mqh").read_text(encoding="utf-8-sig")
    return extracted_methods(source, names).replace("public static", "public").replace("MathMin", "Math.Min")


def adapt_delta_cache(methods):
    source = (RANK / "CurrencyStrengthHistoryCache.mqh").read_text(encoding="utf-8-sig")
    for name in ("lowerBound", "compact"):
        if "CurrencyStrengthHistoryCache." + name not in methods:
            continue
        body = method(source, name).replace("fromPoints", "this.points").replace("fromStart", "this.startIndex")
        if name == "lowerBound":
            methods = methods.replace("return CurrencyStrengthHistoryCache.lowerBound(this.points, this.startIndex, fromTime);", body)
        else:
            methods = methods.replace("CurrencyStrengthHistoryCache.compact(this.points, this.startIndex);", body)
    return methods
