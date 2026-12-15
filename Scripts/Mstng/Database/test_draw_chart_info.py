"""Regression checks for the ZigZagElliot chart information labels."""
import re
import unittest

from test_m5_observation_history_reader import ROOT


DRAW = ROOT / "Include/Mstng/Draw"


class ChartInfoTests(unittest.TestCase):
    def test_label_slots(self):
        source = (DRAW / "Draw.mqh").read_text(encoding="utf-8-sig")
        names = re.search(r"enum ElliotInfoLabelIndex\s*\{([^}]+)\}", source)[1]
        self.assertEqual([x.strip() for x in names.split(",")], [
            "infoJst", "infoServer", "infoExecTime", "infoSymbolPrefix",
            "infoHigh", "infoLow", "infoDiff", "infoDiffJpy", "infoTimeFrame",
            "infoHighTitle", "infoLowTitle", "infoDiffTitle", "infoDiffJpyTitle",
            "infoJstTitle", "infoServerTitle", "infoServerOffset", "infoSymbolBase",
            "infoSymbolQuote", "infoSymbolSuffix", "infoLabelCount",
        ])
        for field in ("infoLabelReady", "infoLabelTexts", "infoLabelTooltips"):
            self.assertIn(field + "[infoLabelCount]", source)
        self.assertNotRegex(source, r"updateInfoLabel\(\d+")
        self.assertIn("{infoSymbolPrefix, infoSymbolBase, infoSymbolQuote, infoSymbolSuffix}", source)


if __name__ == "__main__":
    unittest.main()
