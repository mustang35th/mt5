"""M5収集の計測・再利用範囲を検証するソース契約。"""
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[3]
MST = ROOT / "Include/Mstng"
IND = MST / "Indicator/ZigZagElliot"


def read(path):
    return path.read_text(encoding="utf-8-sig")


class ObservationPerformanceTest(unittest.TestCase):
    def test_cycle_includes_display_and_separates_writes(self):
        control = read(IND / "H1ElliotObservationAllController.mqh")
        timing = read(IND / "M5ObservationCycleTiming.mqh")
        indicator = read(ROOT / "Indicators/ZigZagElliotM5ObservationAll.mq5")
        self.assertLess(indicator.index("gObservationStatusView.draw("), indicator.index("finishM5Cycle("))
        for name in ("history", "analysis", "snapshot", "correction", "save", "verify", "correctionSave"):
            self.assertIn(f"this.cycleTiming.{name}Us += GetMicrosecondCount() - {name}Start;", control)
            self.assertIn(f"this.{name}Us = 0;", timing)
            self.assertIn(name + "Ms=", timing)
        self.assertIn("elapsed < 500000", timing)
        self.assertIn("now - this.lastLog < 60000000", timing)
        self.assertIn("if (!this.active)", timing)
