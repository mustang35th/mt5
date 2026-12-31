"""Run the shared text hash and Run writer on compatibility vectors.

Production MQL method bodies run through the existing C# adapter. Only the
string APIs and unchecked 64-bit arithmetic are supplied; this does not run MT5.
"""

import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, code_only, method, run_csharp


DIRECTORY = ROOT / "Include/Mstng/Indicator/ZigZagElliot"
UTILITY = ROOT / "Include/Mstng/Util/TextHashUtil.mqh"
VECTORS = (
    ("", "14695981039346656037"),
    ("a", "12638187200555641996"),
    ("hello", "11831194018420276491"),
    ("foobar", "9625390261332436968"),
    ("値動き|M5|上昇", "12437138375244625796"),
    ("😀", "16565464328977483992"),
    ("EURUSD|M5|第3波|😀" * 2048, "6859211992857715493"),
)


def hash_class(source, class_name, method_name, static=False):
    """Keep the production loop, constants and decimal format unchanged."""
    body = method(source, method_name).replace("::", ".")
    modifier = "static " if static else ""
    return (
        f"public class {class_name} : MqlApi {{\n"
        f"public {modifier}string {method_name}(string fromText) {{\n"
        "unchecked {\n" + body + "\n}\n}\n}\n"
    )


def fixture(utility, builder):
    source = r'''
using System;
using System.Globalization;
public class MqlApi {
    public static int StringLen(string value) { return value.Length; }
    public static ushort StringGetCharacter(string value, int index) { return value[index]; }
    public static string StringFormat(string format, ulong value) {
        if (format != "%I64u") { throw new ArgumentException("Unexpected hash format"); }
        return value.ToString(CultureInfo.InvariantCulture);
    }
}
'''
    source += hash_class(utility, "TextHashUtil", "createFnv1a64", static=True)
    source += '''
public class HashFixture {
    string inputText,inputHash;
    void applyInputSettings(string fromInputText, HashFixture fromRun) {
''' + method(builder, 'applyInputSettings').replace('::', '.') + '''
    }
    public static string Run(string text) {
        var run=new HashFixture();
        run.applyInputSettings(text, run);
        if (run.inputText!=text) throw new Exception("Input changed");
        return TextHashUtil.createFnv1a64(text) + "|" + run.inputHash;
    }
}
'''
    return source


class TextHashUtilTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.builder = (DIRECTORY / "Alert/Save/ZigZagElliotRunBuilder.mqh").read_text(encoding="utf-8-sig")
        utility = UTILITY.read_text(encoding="utf-8-sig")
        script = r'''
$inputs = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'input.json') -Raw | ConvertFrom-Json
foreach ($inputText in $inputs) { [HashFixture]::Run([string]$inputText) }
'''
        output = run_csharp(fixture(utility, cls.builder), script,
                            [text for text, expected in VECTORS])
        cls.results = [line.split("|") for line in output.splitlines() if line.strip()]
        if len(cls.results) != len(VECTORS):
            raise AssertionError("Unexpected hash adapter output: " + output)

    def test_empty_and_known_ascii_vectors(self):
        for index in range(4):
            with self.subTest(text=VECTORS[index][0]):
                self.assertEqual(self.results[index][0], VECTORS[index][1])

    def test_japanese_and_surrogate_pair_use_utf16_units(self):
        for index in (4, 5):
            with self.subTest(text=VECTORS[index][0]):
                self.assertEqual(self.results[index][0], VECTORS[index][1])

    def test_long_input_wraps_and_returns_unsigned_decimal(self):
        self.assertEqual(self.results[6][0], VECTORS[6][1])
        self.assertGreater(int(self.results[0][0]), (1 << 63) - 1)
        for result in self.results:
            self.assertRegex(result[0], r"^[0-9]+$")
            self.assertLess(int(result[0]), 1 << 64)

    def test_run_builder_and_list_preserve_database_hash(self):
        for index, (text, expected) in enumerate(VECTORS):
            with self.subTest(vector=index):
                self.assertEqual(self.results[index], [expected] * 2)
        self.assertIn("applyInputSettings(fromInputText, fromRun);", method(self.builder, "initialize"))
        for path, name in [("Alert/Save/Mtf3In3AlertRunBuilder.mqh", "build"),
                           ("Alert/Save/Mtf3In3AlertAllRun.mqh", "setDatabaseRun"),
                           ("Observation/H1/ObservationRunBuilder.mqh", "setDatabaseRun")]:
            with self.subTest(path=path):
                source = (DIRECTORY / path).read_text(encoding="utf-8-sig")
                run = re.sub(r"\s+", "", code_only(method(source, name)))
                self.assertRegex(run, r"ZigZagElliotRunBuilder::initialize\([^;]+,inputText\);")
                self.assertNotIn(".inputHash=", run)


if __name__ == "__main__":
    unittest.main()
