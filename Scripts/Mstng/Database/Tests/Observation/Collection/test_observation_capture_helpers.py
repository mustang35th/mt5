"""M5観測の気配・足境界・取得品質を実装から抽出し、固定の時刻で検証する。"""
from pathlib import Path
import sys
import unittest

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

OBS = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/H1"


def body(header, name):
    source = (OBS / (header + ".mqh")).read_text(encoding="utf-8-sig")
    return method(source, name).replace("datetime ", "long ")


class ObservationCaptureHelpersTest(unittest.TestCase):
    def test_quote_and_bar_boundary(self):
        source = """
public class Fixture {
    const int PERIOD_M5 = 5;
    class Tick { public double bid = 1, ask = 2; public long time = 1100, time_msc = 0; }
    long bar = 1000;
    int reads = 0;
    bool ready = true;
    bool SymbolInfoTick(string symbol, Tick tick) { reads++; return ready; }
    bool MathIsValidNumber(double n) { return !double.IsInfinity(n) && !double.IsNaN(n); }
    int PeriodSeconds(int frame) { return frame * 60; }
    long iTime(string symbol, int frame, int shift) { return bar; }
    bool Read(string fromSymbol, long fromTargetBar, Tick quoteTick,
              ref bool boundaryChanged, ref long currentBarTime) {
""" + body("M5ObservationQuoteGuard", "readQuote") + """
    }
    bool Changed(string fromSymbol, int fromFrame, long fromTargetBar, ref long currentBarTime) {
""" + body("ObservationBarBoundary", "hasChanged") + """
    }
    void Check(Tick tick, bool ok, bool changed, long expectedBar) {
        bool boundary = false;
        long actual = 0;
        reads = 0;
        if (Read("USDJPY", 1000, tick, ref boundary, ref actual) != ok ||
                boundary != changed || actual != expectedBar || reads != 1)
            throw new System.Exception("Unexpected quote result");
    }
    public void Run() {
        ready = false;
        Check(new Tick(), false, false, 0);
        ready = true;
        Check(new Tick { bid = 0 }, false, false, 0);
        Check(new Tick { ask = 0.5 }, false, false, 0);
        Check(new Tick { bid = double.NaN }, false, false, 0);
        Check(new Tick { ask = double.PositiveInfinity }, false, false, 0);
        Check(new Tick { time = 1300, time_msc = 1299999 }, true, false, 0);
        Check(new Tick { time_msc = 1300000 }, false, true, 1000);
        Check(new Tick { time = 1300 }, false, true, 1000);
        long actual = 0;
        if (Changed("USDJPY", 5, 1000, ref actual) || actual != 0)
            throw new System.Exception("Same bar");
        foreach (long next in new long[] { 1300, 0 }) {
            bar = next;
            Check(new Tick(), false, true, next);
            if (!Changed("USDJPY", 5, 1000, ref actual) || actual != next)
                throw new System.Exception("Changed bar");
        }
    }
}"""
        run_csharp(source, "(New-Object Fixture).Run()")

    def test_elapsed_and_missing_values(self):
        header = "M5ObservationCaptureMetricsBuilder"
        source = """
public class Fixture {
    class Metrics {
        public bool hasAnalysisElapsedMs, hasAnalysisAttemptCount, hasCaptureMarketTime, hasCaptureElapsedMs;
        public long analysisElapsedMs, analysisAttemptCount, captureMarketTime, captureElapsedMs;
        public long quoteTickTimeMsc;
    }
    long market = 1100;
    long TimeCurrent() { return market; }
    ulong GetTickCount64() { return 500; }
    void Prepare(ulong fromAnalysisElapsed, long fromAttemptCount, ref Metrics fromMetrics) {
""" + body(header, "prepare").replace("ZeroMemory(fromMetrics);", "fromMetrics = new Metrics();") + """
    }
    void Complete(long fromTargetBar, long fromDetectedBar, ulong fromDetectedTick, Metrics fromMetrics) {
""" + body(header, "complete") + """
    }
    public void Run() {
        Metrics m = null;
        Prepare(0, 2, ref m);
        m.quoteTickTimeMsc = 1099999;
        Complete(1000, 1000, 500, m);
        if (!m.hasAnalysisElapsedMs || m.analysisElapsedMs != 0 ||
                !m.hasAnalysisAttemptCount || m.analysisAttemptCount != 2 ||
                !m.hasCaptureMarketTime || m.captureMarketTime != market ||
                !m.hasCaptureElapsedMs || m.captureElapsedMs != 0 || m.quoteTickTimeMsc != 1099999)
            throw new System.Exception("Zero elapsed or lost quote");
        market = 0;
        Complete(1000, 1000, 482, m);
        if (m.hasCaptureMarketTime || !m.hasCaptureElapsedMs || m.captureElapsedMs != 18)
            throw new System.Exception("Missing market time");
        Complete(1000, 700, 482, m);
        if (m.hasCaptureElapsedMs)
            throw new System.Exception("Different detection bar");
    }
}"""
        run_csharp(source, "(New-Object Fixture).Run()")
