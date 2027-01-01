"""Use the actual shared rank policies and cache in the simulated MQL providers."""
from Common.test_m5_observation_history_reader import ROOT, extracted_methods, method


RANK = ROOT / "Include/Mstng/Strength/Rank"


def gap_search(point):
    """Instantiate the production MQL template for a single history row type."""
    search = (RANK / "CurrencyStrengthGapChangeSearch.mqh").read_text(encoding="utf-8-sig")
    cache = (RANK / "CurrencyStrengthHistoryCache.mqh").read_text(encoding="utf-8-sig")
    if point == "CurrencyStrengthAllRankPoint":
        search = search.replace("static bool readGap(", "static bool readPairGap(", 1)
    methods = extracted_methods(search, ("resolve", "readGap"))
    methods = methods.replace("int fromGap,", "ref int fromGap,")
    methods = methods.replace("fromQuoteCurrency, olderGap,", "fromQuoteCurrency, ref olderGap,")
    methods = methods.replace("fromPoint.m5BarTime, fromLongMedium, fromGap)", "fromPoint.m5BarTime, fromLongMedium, ref fromGap)")
    bound = extracted_methods(cache, ("lowerBound",))
    return ("static class CurrencyStrengthHistoryCache {" + bound.replace("Point[]", point + "[]") + "}\n"
            + "static class CurrencyStrengthGapChangeSearch {" + methods.replace("Point[]", point + "[]") + "}\n")


def rank_time():
    interval = (ROOT / "Include/Mstng/Common/M5BarInterval.mqh").read_text(encoding="utf-8-sig")
    time = (RANK / "CurrencyStrengthHistoryTime.mqh").read_text(encoding="utf-8-sig")
    return ("static class M5BarInterval {" + extracted_methods(interval, ("getBarTime",)) + "}\n"
            + "static class CurrencyStrengthHistoryTime {"
            + extracted_methods(time, ("floorToM5", "displayStart", "gapHistoryStart", "isM5Start")) + "}\n")


def rank_policy(*names):
    source = (RANK / "CurrencyStrengthHistoryRefreshPolicy.mqh").read_text(encoding="utf-8-sig")
    return extracted_methods(source, names).replace("public static", "public").replace("MathMin", "Math.Min")


def adapt_delta_cache(methods):
    source = (RANK / "CurrencyStrengthHistoryCache.mqh").read_text(encoding="utf-8-sig")
    if "CurrencyStrengthHistoryCache.resizeTail" in methods:
        resize = method(source, "resizeTail").replace("fromCache", "this.points")
        methods = methods.replace("CurrencyStrengthHistoryCache.resizeTail(this.points, ", "resizeTail(")
        methods += "bool resizeTail(int fromRequired, int fromReserve){" + resize + "}"
    for name in ("lowerBound", "compact"):
        if "CurrencyStrengthHistoryCache." + name not in methods:
            continue
        body = method(source, name).replace("fromPoints", "this.points").replace("fromStart", "this.startIndex")
        if name == "lowerBound":
            methods = methods.replace("return CurrencyStrengthHistoryCache.lowerBound(this.points, this.startIndex, fromTime);", body)
        else:
            methods = methods.replace("CurrencyStrengthHistoryCache.compact(this.points, this.startIndex);", body)
    return methods
