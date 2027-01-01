"""Check column order and entity fields on both sides of the alert mapping."""
from pathlib import Path
import re
import unittest
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.timeframe_mapping import frame_bindings

DB = Path(__file__).resolve().parents[5] / "Include/Mstng/Database"
SHAPES = {"Run": (33, 13), "": (79, 29), "TimeFrame": (89, 65),
          "Point": (33, 29), "Correction": (32, 32)}
FRAME_LOCALS = {
    "status": "parent_info_status",
    "ratioStatus": "parent_ratio_status",
    "isValid": "is_price_movement_valid",
    "isSpreadValid": "is_price_movement_spread_valid",
    "level": "price_movement_level",
    "activityRatio": "price_movement_activity_ratio",
    "averageRangePips": "price_movement_average_range_pips",
    "referenceAtrPips": "price_movement_reference_atr_pips",
    "rangeSpreadRatio": "price_movement_range_spread_ratio",
    "referenceBarTime": "price_movement_reference_bar_time",
}


def method(source, name):
    return re.search(rf"(?ms)^    static \w+ {name}\(.*?^    }}", source)[0]


def columns(body):
    return [field.strip() for field in "".join(re.findall(r'"([^"]+)"', body)).split(",")]


def field_name(name):
    return name.replace("_", "").lower()


def resolve_columns(source):
    """Resolve the generated enum with its actual values, independently of the CSV."""
    positions = dict(re.findall(r"^    (ZZE_ALERT_\w+_COL_\w+) = (\d+),?$", source, re.M))
    return re.sub(r"\bZZE_ALERT_\w+_COL_\w+\b", lambda match: positions[match[0]], source)


class AlertMapperTests(unittest.TestCase):
    def test_insert_fields_and_bind_positions(self):
        for suffix, (count, _) in SHAPES.items():
            with self.subTest(entity=suffix or "Alert"):
                name = f"ZigZagElliotAlert{suffix}Mapper"
                source = (DB / "Mapper/Alert" / f"{name}.mqh").read_text(encoding="utf-8-sig")
                names = columns(method(source, "getInsertColumns"))
                args = re.findall(
                    r"DatabaseBind\(\s*fromRequestHandle,\s*(index\+\+|\d+),\s*(?:\(long\))?fromEntity\.(\w+)\s*\)",
                    frame_bindings(method(source, "bindEntity")),
                )
                self.assertEqual(len(names), count)
                self.assertEqual([field_name(n) for n in names], [field_name(n) for _, n in args])
                for i, (position, _) in enumerate(args):
                    self.assertIn(position, ("index++", str(i)))
                dao = (DB / "Dao/Alert" / f"ZigZagElliotAlert{suffix}Dao.mqh").read_text(encoding="utf-8-sig")
                self.assertIn(f"{name}::getInsertColumns()", dao)
                self.assertIn(f"{name}::bindEntity(requestHandle, fromEntity)", dao)

    def test_history_projection_and_restore_positions(self):
        reader = (DB / "Query/ZigZagElliotAlertHistoryReader.mqh").read_text(encoding="utf-8-sig")
        for suffix, (_, count) in SHAPES.items():
            with self.subTest(entity=suffix or "Alert"):
                name = f"ZigZagElliotAlert{suffix}Mapper"
                source = (DB / "Mapper/Alert" / f"{name}.mqh").read_text(encoding="utf-8-sig")
                select = method(source, "getSelectColumns")
                source = resolve_columns(source)
                body = method(source, "readEntity")
                if suffix == "TimeFrame":
                    movement = columns(method(source, "getPriceMovementColumns"))
                    self.assertEqual(select.count("getPriceMovementColumns()"), 1)
                    select = select.replace("getPriceMovementColumns()", '"' + ",".join(movement) + '"')
                    self.assertEqual(movement, columns(select)[45:53])
                    body += method(source, "readParentWave") + method(source, "readPriceMovement")
                names = columns(select)
                self.assertEqual(len(names), count)
                reads = re.findall(r"SqliteColumnReader::read\w+\(fromRequest, (\d+), ([\w.]+)\)", body)
                self.assertEqual(sorted(int(i) for i, _ in reads), list(range(count)))
                for i, target in reads:
                    if target.startswith("fromEntity."):
                        self.assertEqual(field_name(names[int(i)]), field_name(target.split(".")[1]))
                    else:
                        self.assertEqual(suffix, "TimeFrame")
                        self.assertEqual(names[int(i)], FRAME_LOCALS[target])
                self.assertIn("ZeroMemory(fromEntity);", body)
                self.assertIn(f"{name}::getSelectColumns()", reader)
                self.assertIn(f"{name}::readEntity(request,", reader)
