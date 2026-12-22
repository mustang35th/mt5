"""Check EA-specific wiring and exercise shared MQL method bodies with simulated APIs."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_h1_ea_tester_warmup_contract import ROOT, method
from Shared.test_mtf3in3_factory_config import run_csharp


def runtime(name, period=""):
    folder = ROOT / "Include" / ("Mstng" + period + ("Ea" if period else "EaCommon"))
    return (folder / "Runtime" / (period + "Ea" + name + ".mqh")).read_text(encoding="utf-8-sig")


class EaRuntimeTest(unittest.TestCase):
    def test_ea_specific_paths_and_delegation(self):
        for period in ("M5", "M15", "H1"):
            with self.subTest(period=period):
                ea = period + "Ea"
                lock = method(runtime("InstanceLock", period), "acquire")
                self.assertIn(f'this.acquireFor("Mstng{ea}", fromScope)', lock)
                logger = method(runtime("OperationLogger", period), "initialize")
                self.assertIn(f'this.initializeFor("{ea}", PERIOD_{period}, fromSymbol, fromMagic, fromRunUid)', logger)
                controller = (ROOT / "Include" / ("Mstng" + ea) / (ea + "Controller.mqh")).read_text(encoding="utf-8-sig")
                safety = runtime("EntrySafety")
                self.assertIn("EaVolumeNormalizer::normalize(fromConfig.symbolName, fromConfig.lotSize, volume)",
                              method(safety, "prepareOrder"))
                if period == "H1":
                    entry = method(runtime("EntryController", "H1"), "applyEntrySafety")
                    self.assertIn("&& this.executorInitialized;", entry)
                    checks = ["EaEntrySafety::checkStorage(", "iTime(this.config.symbolName, PERIOD_H1, 0)",
                              'fromDecision.reasonCode = "ANALYSIS_BAR_CHANGED"', "EaEntrySafety::prepareOrder(",
                              "initialStopLossDecision.evaluate(fromSnapshot.isBuy, fromSnapshot.signalReferencePrice,",
                              "fromSnapshot.signalReferenceIsHigh, marketTick.bid, marketTick.ask,",
                              "EaEntrySafety::applyResult("]
                    offsets = [entry.index(step) for step in checks]
                    self.assertEqual(offsets, sorted(offsets))
                else:
                    self.assertIn("EaEntrySafety::apply(this.config, this.executor, snapshot, decision,", method(runtime("IntradayEntry"), "evaluateBar"))
                if period == "M15":
                    self.assertIn("this.eventTimer.startNormal()", method(controller, "startTimer"))
                    self.assertIn("!this.eventTimer.isNormalReady()", method(controller, "evaluateEntry"))
                    self.assertIn("this.eventTimer.reset()", method(controller, "shutdown"))
                else:
                    update = method(runtime("EventTimer", period), "update")
                    self.assertIn("this.updatePeriod(fromFastWarmup, fromLogger, fromResetMaintenance,", update)
                    self.assertIn(f'"{ea}Controller.updateEventTimer"', update)

    def test_exclusive_lock_and_append_only_log(self):
        lock = method(runtime("InstanceLock"), "acquireFor")
        self.assertIn('EaTextUtil::hash(fromScope)', lock)
        self.assertIn(r'fromDirectory + "\\Locks\\" + scopeHash + ".lock"', lock)
        self.assertIn("FILE_BIN | FILE_READ | FILE_WRITE | FILE_COMMON", lock)
        self.assertNotIn("FILE_SHARE", lock)
        logger = runtime("OperationLogger")
        init = method(logger, "initializeFor")
        self.assertIn('directory = "Mstng" + fromEaName', init)
        self.assertIn(r'directory + "\\Logs\\" + fromRunUid + ".log"', init)
        append = method(logger, "append")
        self.assertLess(append.index("FileSeek(fileHandle, 0, SEEK_END)"), append.index("FileWriteString"))
        self.assertLess(append.index("FileFlush"), append.index("FileClose"))

    def test_volume_boundaries(self):
        body = method(runtime("VolumeNormalizer"), "normalize")
        source = r'''
using System;
public class Volume {
    const int SYMBOL_VOLUME_MIN=0, SYMBOL_VOLUME_MAX=1, SYMBOL_VOLUME_STEP=2;
    static double[] specs;
    static double SymbolInfoDouble(string symbol, int key) { return specs[key]; }
    static bool MathIsValidNumber(double n) { return !Double.IsNaN(n) && !Double.IsInfinity(n); }
    static bool normalize(string fromSymbol, double fromLotSize, ref double fromVolume) {
''' + body.replace("MathMax", "Math.Max").replace("MathMin", "Math.Min").replace(
            "MathFloor", "Math.Floor").replace("NormalizeDouble", "Math.Round") + r'''
    }
    static void check(double min, double max, double step, double lot, double expected) {
        specs = new double[]{min,max,step};
        double actual = -1;
        if (normalize("TEST", lot, ref actual) != (expected > 0) || actual != expected)
            throw new Exception("Unexpected volume: " + actual + " for " + lot);
    }
    public static void Run() {
        check(.01, 2, .01, .001, .01);
        check(.01, 2, .01, 3, 2);
        check(.01, 2, .01, .29, .29);
        check(.25, 2, .25, .74, .50);
        check(0, 2, .01, 1, -1);
        check(1, .5, .01, 1, -1);
        check(.01, 2, 0, 1, -1);
        check(.01, 2, double.NaN, 1, -1);
    }
}'''
        run_csharp(source, "[Volume]::Run()")

    def test_timer_retries_and_entry_readiness(self):
        timer = runtime("EventTimer")
        source = r'''
using System;
public class TimerFixture {
    int timerSeconds, calls, seconds;
    ulong nextTimerRetryTick, now;
    bool success;
    bool EventSetTimer(int value) { calls++; seconds = value; return success; }
    void ResetLastError() {}
    int GetLastError() { return 1; }
    string IntegerToString(int value) { return value.ToString(); }
    void error(string method, string message) {}
    void info(string method, string message) {}
    void reset() {''' + method(timer, "reset") + r'''}
    bool isNormalReady() {''' + method(timer, "isNormalReady") + r'''}
    bool startNormal() {''' + method(timer, "startNormal") + r'''}
    bool update(bool fromFastWarmup, ref bool fromResetMaintenance) {
        TimerFixture fromLogger = this;
        string fromMethod = "test";
''' + method(timer, "updatePeriod").replace("EaClock::milliseconds()", "now") + r'''
    }
    void check(bool ok) { if (!ok) throw new Exception("Timer calls=" + calls + ", time=" + now); }
    public void Run() {
        bool clear = false;
        check(!startNormal() && !isNormalReady());
        success = true;
        check(startNormal() && startNormal() && calls == 2 && seconds == 1 && isNormalReady());
        reset();
        check(!isNormalReady() && update(true, ref clear) && !clear && seconds == 30);
        check(!isNormalReady() && update(true, ref clear) && calls == 3);
        success = false;
        now = 10;
        check(!update(false, ref clear) && clear && !isNormalReady() && calls == 4);
        success = true;
        now = 5009;
        check(!update(false, ref clear) && !clear && calls == 4);
        now = 5010;
        check(update(false, ref clear) && clear && calls == 5 && seconds == 1 && isNormalReady());
    }
}'''
        run_csharp(source, "(New-Object TimerFixture).Run()")
