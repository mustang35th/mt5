"""時間足の共通EntityとMapperを既存の列順・SQLite・C#検証に展開する。"""
import re
from pathlib import Path

DB = Path(__file__).resolve().parents[5] / "Include/Mstng/Database"


def frame_ddl(body):
    """共通の列追加メソッドを呼び出し位置で展開し、実際の列順と制約を検証する。"""
    columns = (DB / "Dao/ZigZagElliotTimeFrameColumns.mqh").read_text(encoding="utf-8-sig")

    def expand(match):
        part = columns.split("static void " + match[1] + "(string &fromSql) {", 1)[1].split("\n    }", 1)[0]
        return part.strip().replace("fromSql +=", "sql +=")

    def expand_group(match):
        owner = match[1]
        source = (DB / f"Dao/Migration/{owner}.mqh").read_text(encoding="utf-8-sig")

        def values(name):
            entries = re.search(r"string " + name + r"\[\]\s*=\s*\{([^}]+)\}", source)[1]
            return re.findall(r'"([^"]+)"', entries)

        return "\n".join(f'sql += "{name} {definition},";' for name, definition in
                         zip(values("columnNames"), values("columnDefinitions"), strict=True))

    body = re.sub(r"if \(!(ZigZagElliot(?:PointDetail|PriceMovement)Columns)::load\(columnNames, columnDefinitions\)\)"
                  r" \{[^}]*\}\s*ZigZagElliotColumnMigration::appendDefinitions\(sql, columnNames, columnDefinitions\);",
                  expand_group, body)
    return re.sub(r"ZigZagElliotTimeFrameColumns::(\w+)\(sql\);", expand, body)


def frame_entity(source):
    if ": public ZigZagElliotTimeFrameEntity" not in source:
        raise AssertionError("missing common timeframe entity")
    return (DB / "Entity/ZigZagElliotTimeFrameEntity.mqh").read_text(encoding="utf-8-sig") + source


def frame_columns(name):
    mapper = (DB / "Mapper/ZigZagElliotTimeFrameMapper.mqh").read_text(encoding="utf-8-sig")
    body = mapper.split(f"static string {name}() {{", 1)[1].split("\n    }", 1)[0]
    return "".join(re.findall(r'"([^"]+)"', body))


def frame_bindings(body):
    if "ZigZagElliotTimeFrameMapper::" not in body:
        return body
    mapper = (DB / "Mapper/ZigZagElliotTimeFrameMapper.mqh").read_text(encoding="utf-8-sig")

    def expand_parent(match):
        block = mapper.split("static bool bindParentWave(", 1)[1].split("{", 1)[1].split("\n    }", 1)[0]
        block = block.split("bool isBound = true;", 1)[1].split("return isBound;", 1)[0]
        return f"bool fromRequireParent = {match[1]};" + block.replace("\n", "\n    ").rstrip()

    body = re.sub(r"isBound = ZigZagElliotTimeFrameMapper::bindParentWave\(fromRequestHandle, index, fromEntity, (true|false)\);",
                  expand_parent, body)

    def expand(match):
        name = match[1]
        expression = re.search(rf"static bool {name}\([^{{]+\{{\s*return ([^;]+);\s*\}}", mapper)
        if not expression:
            raise AssertionError(f"unrecognized timeframe binding: {name}")
        return re.sub(r"\b(bind\w+)\(fromRequestHandle, index, fromEntity\)", expand, expression[1])

    return re.sub(r"ZigZagElliotTimeFrameMapper::(\w+)\(fromRequestHandle, index, fromEntity\)", expand, body)
