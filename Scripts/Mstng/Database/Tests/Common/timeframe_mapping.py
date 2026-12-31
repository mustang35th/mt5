"""時間足の共通EntityとMapperを既存の列順・SQLite・C#検証に展開する。"""
import re
from pathlib import Path

DB = Path(__file__).resolve().parents[5] / "Include/Mstng/Database"


def frame_entity(source):
    if ": public ZigZagElliotTimeFrameEntity" not in source:
        raise AssertionError("missing common timeframe entity")
    return (DB / "Entity/ZigZagElliotTimeFrameEntity.mqh").read_text(encoding="utf-8-sig") + source


def frame_bindings(body):
    if "ZigZagElliotTimeFrameMapper::" not in body:
        return body
    mapper = (DB / "Mapper/ZigZagElliotTimeFrameMapper.mqh").read_text(encoding="utf-8-sig")

    def expand(match):
        name = match[1]
        expression = re.search(rf"static bool {name}\([^{{]+\{{\s*return ([^;]+);\s*\}}", mapper)
        if not expression:
            raise AssertionError(f"unrecognized timeframe binding: {name}")
        return expression[1]

    return re.sub(r"ZigZagElliotTimeFrameMapper::(\w+)\(fromRequestHandle, index, fromEntity\)", expand, body)
