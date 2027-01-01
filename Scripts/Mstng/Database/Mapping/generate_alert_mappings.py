"""Generate the ZigZagElliot alert entities and mappers. No database access."""
import argparse
import csv
import re
import sys
from dataclasses import dataclass
from itertools import groupby
from pathlib import Path

HERE = Path(__file__).resolve().parent
DB = HERE.parents[3] / "Include/Mstng/Database"
SPECS = HERE / "Alert"
# Short prefixes keep the generated MQL identifiers within 63 characters.
TABLES = {
    "Alert": ("MAIN", "アラート本体", "付随するH1値幅注意は別テーブルへ保存する。"),
    "AlertRun": ("RUN", "アラート実行情報", "アラート記録を生成した1回の実行を表す。"),
    "AlertTimeFrame": ("TF", "通常・補正後のアラート時間足情報", "分析時点の時間足別スナップショット。"),
    "AlertPoint": ("POINT", "通常・補正後のアラートポイント", "timeFrameは親時間足IDの割り当てに使い、DBへ保存しない。"),
    "AlertCorrection": ("CORRECTION", "アラート補正情報", "行がない過去アラートは未記録であり、NONEとして補完しない。"),
}
READERS = {"long": "LongValue", "int": "IntValue", "datetime": "TimeValue",
           "string": "TextValue", "double": "DoubleValue"}
CONDITIONS = {"parent": 'fromEntity.parentInfoStatus == "AVAILABLE"',
              "ratioType": 'fromEntity.parentRatioType != ""',
              "ratio": 'fromEntity.parentRatioStatus == "AVAILABLE"'}


@dataclass(frozen=True)
class Field:
    field: str
    type: str
    column: str
    bind: str
    selectOrder: str
    reader: str
    comment: str


def load_fields(key, directory=SPECS):
    path = directory / (key + ".csv")
    with path.open(encoding="utf-8-sig", newline="") as file:
        rows = csv.reader(file, strict=True)
        if next(rows, []) != list(Field.__annotations__):
            raise ValueError(f"{path.name}: invalid CSV header")
        fields = []
        for row in rows:
            if len(row) != len(Field.__annotations__):
                raise ValueError(f"{path.name}:{rows.line_num}: invalid field count")
            fields.append(Field(*row))
    names, columns, positions = set(), set(), set()
    for line, f in enumerate(fields, 2):
        def require(valid, message):
            if not valid:
                raise ValueError(f"{path.name}:{line}: {f.field}: {message}")

        require(re.fullmatch(r"[a-z][a-zA-Z0-9]{1,62}", f.field) and f.field not in names, "invalid or duplicate field")
        names.add(f.field)
        require(f.comment and not any(s in f.comment for s in ("*/", "/*", "\n", "\r")), "invalid comment")
        require(f.type in READERS or (key == "Alert" and f.type == "H1RangeWarning" and not f.column), "invalid type")
        require(bool(f.column) == (f.bind != "skip" or bool(f.reader)), "column use mismatch")
        if f.column:
            require(re.fullmatch(r"[a-z][a-z0-9_]*", f.column) and f.column not in columns, "invalid or duplicate column")
            columns.add(f.column)
        require(f.bind in ("skip", "value") or (f.bind == "epoch" and f.type == "datetime")
                or (key == "AlertTimeFrame" and f.bind in CONDITIONS), "invalid bind")
        if f.bind in CONDITIONS:
            require(f.reader == "parent", "conditional bind outside parent wave")
        require(bool(f.reader) == bool(f.selectOrder), "reader/order mismatch")
        if f.reader:
            require(f.reader == "value" or (f.reader == "flag" and f.type == "int")
                    or (key == "AlertTimeFrame" and f.reader in ("movement", "parent")), "invalid reader")
            require(re.fullmatch(r"0|[1-9][0-9]*", f.selectOrder) and int(f.selectOrder) not in positions,
                    "invalid or duplicate read position")
            positions.add(int(f.selectOrder))
            require(len(symbol(key, f)) <= 63, "column constant too long")
    if not positions or positions != set(range(len(positions))) or not any(f.bind != "skip" for f in fields):
        raise ValueError(f"{path.name}: missing INSERT columns or non-contiguous SELECT positions")
    return fields


def symbol(key, field):
    return f"ZZE_ALERT_{TABLES[key][0]}_COL_{field.column.upper()}"


FRAME_GROUPS = (
    ("TimeFrame", "timeFrame", "timeFrameOrder", 3, "時間足"),
    ("Wave", "isBuy", "latestSubElliotLabel", 14, "波動"),
    ("Prices", "previousOpen", "currentClose", 8, "前足と現在足の四本値"),
    ("Expansion", "isFiboExpansionAvailable", "distanceToFe2000Pips", 7, "フィボナッチ拡張"),
    ("Oscillators", "oscillatorCount", "stochasticLongSignal", 14, "オシレーター"),
    ("Trend", "gmmaTrendCount", "atr14Pips", 6, "GMMA・EMA・ATR"),
    ("PriceMovement", "isPriceMovementValid", "priceMovementReferenceBarTime", 8, "値動き"),
    ("Ema200", "ema200Close1", "isEma200Sell", 12, "EMA200"),
    ("CreatedAt", "createdAt", "createdAtText", 2, "作成日時"),
)

INDICATOR_GROUPS = ("Prices", "Expansion", "Oscillators", "Trend")


def check_block(fields, block, size, label):
    if len(block) != size or fields[fields.index(block[0]):][:size] != block:
        raise ValueError(f"AlertTimeFrame: expected {size} consecutive {label} columns")


def frame_groups(fields):
    names = [f.field for f in fields]
    for name, first, last, count, label in FRAME_GROUPS:
        block = fields[names.index(first):names.index(last) + 1]
        if len(block) != count or any(f.bind != "value" for f in block):
            raise ValueError(f"AlertTimeFrame: check observation binding order for {name}")
        yield name, block, label


def header(key, kind):
    name = f"ZigZagElliot{key}{kind}.mqh"
    guard_key = re.sub(r"([a-z])([A-Z])", r"\1_\2", key).upper()
    guard = f"MSTNG_DATABASE_{kind.upper()}_ZIGZAG_ELLIOT_{guard_key}_{kind.upper()}_MQH"
    if key == "AlertTimeFrame" and kind == "Entity":
        guard = "MSTNG_DATABASE_ENTITY_ZZ_ELLIOT_ALERT_TF_ENTITY_MQH"
    lines = ["//+" + "-" * 66 + "+"]
    for text in (name, "Copyright 2026, MetaQuotes Ltd.", "https://www.mql5.com"):
        lines.append(f"//|{text:>65} |")
    spec = "AlertTimeFrame" if key == "TimeFrame" or kind == "Columns" else key
    lines += [lines[0], "", f"// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/{spec}.csv",
              "// generate_alert_mappings.py で再生成する。", ""]
    if kind == "Entity" and key != "AlertCorrection":
        lines += ['#property copyright "Copyright 2026, MetaQuotes Ltd."', '#property link      "https://www.mql5.com"', ""]
    lines += [f"#ifndef {guard}", f"#define {guard}", ""]
    return lines, guard


def shared_frame_fields(fields):
    names = {f.field for _, block, _ in frame_groups(fields) for f in block}
    names.update(f.field for f in fields if f.reader == "parent")
    return names | {"id"}


def entity(key, fields):
    lines, guard = header(key, "Entity")
    if key == "Alert":
        lines += [r"#include <Mstng\Common\H1RangeWarning.mqh>", ""]
    base = ""
    if key == "AlertTimeFrame":
        lines += [r"#include <Mstng\Database\Entity\ZigZagElliotTimeFrameEntity.mqh>", ""]
        base = " : public ZigZagElliotTimeFrameEntity"
        common = shared_frame_fields(fields)
        fields = [f for f in fields if f.field not in common]
    if key == "TimeFrame":
        label, note = "アラート・観測共通の時間足", "保存列の順序は各Mapper・DAOで指定する。"
        common = shared_frame_fields(fields)
        fields = [f for f in fields if f.field in common]
    else:
        _, label, note = TABLES[key]
    lines += ["/**", f" * {label}のデータベースレコード。", " * " + note, " */", f"struct ZigZagElliot{key}Entity{base} {{"]
    for f in fields:
        lines += [f"    /** {f.comment} */", f"    {f.type} {f.field};", ""]
    return "\n".join(lines[:-1] + ["};", "", "#endif // " + guard, ""])


def strings(fields, separator):
    """Split only at column boundaries. Preserve the existing SQL including spaces."""
    chunks = [""]
    for i, f in enumerate(fields):
        token = (separator if i else "") + f.column
        if len(chunks[-1]) + len(token) > 90:
            chunks.append("")
        chunks[-1] += token
    return chunks


def binding_slot(entity_name, modes):
    # バインドを省く列が異なる行は同じリクエストを共有しない。
    lines = ["    /**", "     * NULLのまま残す列の組み合わせからINSERTの再利用先を決める。", "     */",
             f"    static int bindingSlot(const {entity_name} &fromEntity) {{", "        int slot = 0;"]
    for i, mode in enumerate(modes):
        lines += [f"        if ({CONDITIONS[mode]}) {{", f"            slot += {1 << i};", "        }"]
    return lines + ["", "        return slot;", "    }", ""]


def frame_mapper(fields):
    lines, guard = header("TimeFrame", "Mapper")
    lines += [r"#include <Mstng\Database\Entity\ZigZagElliotTimeFrameEntity.mqh>", "",
              "/**", " * 保存先の列順に合わせ、共通の時間足項目をグループ単位でバインドする。",
              " */", "class ZigZagElliotTimeFrameMapper {", "public:"]
    groups = {}
    for name, block, label in frame_groups(fields):
        groups[name] = block
        lines += ["    /**", f"     * {label}を保存し、次の列へ進める。", "     */",
                  f"    static bool bind{name}(const int fromRequestHandle, int &index,",
                  "            const ZigZagElliotTimeFrameEntity &fromEntity) {"]
        calls = [f"DatabaseBind(fromRequestHandle, index++, fromEntity.{f.field})" for f in block]
        lines += ["        return " + "\n            && ".join(calls) + ";", "    }", ""]
    indicators = [f for name in INDICATOR_GROUPS for f in groups[name]]
    check_block(fields, indicators, 35, "indicator")
    calls = [f"bind{name}(fromRequestHandle, index, fromEntity)" for name in INDICATOR_GROUPS]
    lines += ["    /**", "     * 四本値からATRまでの連続した共通列を保存する。", "     */",
              "    static bool bindIndicators(const int fromRequestHandle, int &index,",
              "            const ZigZagElliotTimeFrameEntity &fromEntity) {",
              "        return " + "\n            && ".join(calls) + ";", "    }", ""]
    parents = [f for f in fields if f.reader == "parent"]
    check_block(fields, parents, 12, "parent wave")
    base_count = sum(len(block) for name, block in groups.items() if name != "PriceMovement")
    for name, count, label in (("Base", base_count, "値動き・親波を除く共通項目"),
                               ("PriceMovement", len(groups["PriceMovement"]), "値動き"),
                               ("ParentWave", len(parents), "親波")):
        lines += ["    /**", f"     * {label}のバインド枠数を返す。NULLの枠も含む。", "     */",
                  f"    static int get{name}ParameterCount() {{", f"        return {count};", "    }", ""]
    # 観測のINSERTはアラートと列群の配置が異なる。各群の列順は同じCSVから生成する。
    for name, block in (("Indicator", indicators), ("Ema200", groups["Ema200"]),
                        ("PriceMovement", groups["PriceMovement"]), ("ParentWave", parents)):
        text = '"\n            + "'.join(strings(block, ", "))
        lines += ["    /**", f"     * {name}のINSERT列をバインド順に返す。", "     */",
                  f"    static string get{name}InsertColumns() {{", f'        return "{text}";', "    }", ""]
    lines += select_method("getParentWaveColumns", "旧DBの列検査と詳細読込用に空白なしで親波列を返す。", parents)
    lines += ["    /**", "     * 親波12列を保存する。観測では親情報がないときに比率種別・比率もNULLにする。",
              "     */", "    static bool bindParentWave(const int fromRequestHandle, int &index,",
              "            const ZigZagElliotTimeFrameEntity &fromEntity, const bool fromRequireParent) {",
              "        bool isBound = true;"]
    lines += bind_fields(parents, {})
    lines += ["", "        return isBound;", "    }", ""]
    return "\n".join(lines[:-1] + ["};", "", "#endif // " + guard, ""])


def binding(entity_name, fields):
    lines = ["    /**", "     * 保存列と同じ順にバインドする。", "     */",
             "    static bool bindEntity(", "        const int fromRequestHandle,",
             f"        {entity_name} &fromEntity", "    ) {", "        int index = 0;", "        bool isBound = true;"]
    if any(f.bind in CONDITIONS for f in fields):
        lines += ["", "        // 同じバインド列の組み合わせで再利用し、未設定の列はSQL NULLのまま残す。"]
    shared = {}
    if entity_name == "ZigZagElliotAlertTimeFrameEntity":
        shared = {f.field: name for name, block, _ in frame_groups(fields) for f in block}
        shared.update({f.field: "ParentWave" for f in fields if f.reader == "parent"})
        shared = {field: "Indicators" if group in INDICATOR_GROUPS else group for field, group in shared.items()}
    lines += bind_fields(fields, shared)
    return lines + ["", f"        return isBound && index == {len(fields)};", "    }", ""]


def bind_fields(fields, shared):
    lines = []
    for mode, group in groupby(fields, key=lambda f: shared.get(f.field, f.bind)):
        if mode in shared.values():
            option = ", false" if mode == "ParentWave" else ""
            lines += ["        if (isBound) {",
                      f"            isBound = ZigZagElliotTimeFrameMapper::bind{mode}(fromRequestHandle, index, fromEntity{option});",
                      "        }"]
            continue
        batch = list(group)
        condition = CONDITIONS.get(mode)
        if mode in ("ratioType", "ratio"):
            condition = f"(!fromRequireParent || {CONDITIONS['parent']}) && {condition}"
        for start in range(0, len(batch), 6):
            block = batch[start:start + 6]
            guard = "isBound" + (" && " + condition if condition else "")
            lines.append(f"        if ({guard}) {{")
            cast = "(long)" if mode == "epoch" else ""
            calls = [f"DatabaseBind(fromRequestHandle, index++, {cast}fromEntity.{f.field})" for f in block]
            lines.append("            isBound = " + "\n                && ".join(calls) + ";")
            if condition:
                lines += ["        } else {", f"            index += {len(block)};"]
            lines.append("        }")
    return lines


def select_method(name, label, fields):
    parts = []
    for movement, group in groupby(fields, lambda f: name == "getSelectColumns" and f.reader == "movement"):
        if movement:
            parts.append("getPriceMovementColumns()")
        else:
            parts.append('"' + '"\n            + "'.join(strings(group, ",")) + '"')
    text = '\n            + "," + '.join(parts)
    return ["    /**", "     * " + label, "     */", f"    static string {name}() {{",
            f'        return {text};', "    }", ""]


def mapper(key, fields, directory=SPECS):
    prefix = "ZigZagElliot" + key
    written = [f for f in fields if f.bind != "skip"]
    selected = sorted((f for f in fields if f.reader), key=lambda f: int(f.selectOrder))
    lines, guard = header(key, "Mapper")
    lines += [r"#include <Mstng\Database\Core\SqliteColumnReader.mqh>",
              rf"#include <Mstng\Database\Entity\Alert\{prefix}Entity.mqh>"]
    if key == "AlertTimeFrame":
        lines.append(r"#include <Mstng\Database\Mapper\ZigZagElliotTimeFrameMapper.mqh>")
        lines.append(r"#include <Mstng\Elliot\Parent\ElliotParentWavePolicy.mqh>")
        lines.append(r"#include <Mstng\Oscillator\PriceMovementInfo.mqh>")
        modes = list(dict.fromkeys(f.bind for f in written if f.bind in CONDITIONS))
        lines += ["", "/** 時間足INSERTで区別するバインド列の組み合わせ数。 */",
                  f"#define ZZE_ALERT_TF_BINDING_COUNT {1 << len(modes)}"]
    lines += ["", "/**", " * 履歴復元用SELECTの列番号。", " */", f"enum {prefix}ReadColumn {{"]
    lines.append(",\n".join(f"    {symbol(key, f)} = {f.selectOrder}" for f in selected))
    lines += ["};", "", "/**", f" * {TABLES[key][1]}の保存列・バインドと履歴表示用の読込列・復元を管理する。",
              " * 読込時は履歴に必要な項目のみを復元し、未取得の項目は初期値のままにする。",
              " */", f"class {prefix}Mapper {{", "public:", "    /**", "     * INSERTのバインド順に保存列を返す。",
              "     */", "    static string getInsertColumns() {"]
    chunks = strings(written, "," if key == "AlertCorrection" else ", ")
    lines.append(f'        string columns = "{chunks[0]}";')
    lines.extend(f'        columns += "{chunk}";' for chunk in chunks[1:])
    lines += ["", "        return columns;", "    }", ""]
    if key == "AlertTimeFrame":
        lines += binding_slot(prefix + "Entity", modes)
    lines += binding(prefix + "Entity", written)
    if key == "AlertTimeFrame":
        movement = [f for f in selected if f.reader == "movement"]
        lines += select_method("getPriceMovementColumns", "旧DBで一括確認する値動き列を返す。", movement)
    lines += select_method("getSelectColumns", "履歴の読取列を固定順で取得する。", selected)
    lines += ["    /**", "     * 必須列の型と値を確認して履歴を復元する。", "     */",
              f"    static bool readEntity(const int fromRequest, {prefix}Entity &fromEntity) {{",
              "        ZeroMemory(fromEntity);", ""]
    reads = []
    for f in selected:
        if f.reader in ("value", "flag"):
            reader = "Flag" if f.reader == "flag" else READERS[f.type]
            reads.append(f"SqliteColumnReader::read{reader}(fromRequest, {symbol(key, f)}, fromEntity.{f.field})")
    expr = "\n            && ".join(reads)
    if not expr:
        raise ValueError(f"{key}: missing required columns")
    if key == "AlertTimeFrame":
        special = (directory / "TimeFrameReaders.mqh.in").read_text(encoding="utf-8").rstrip()
        for group, function in (("movement", "readPriceMovement"), ("parent", "readParentWave")):
            expected = sorted(symbol(key, f) for f in selected if f.reader == group)
            body = special.split("static void " + function + "(", 1)
            if len(body) != 2 or not expected or sorted(re.findall(
                    r"\bZZE_ALERT_TF_COL_\w+", body[1].split("\n    }", 1)[0])) != expected:
                raise ValueError(f"AlertTimeFrame: {group} fields differ from TimeFrameReaders.mqh.in")
        check_block(selected, movement, 8, "price movement")
        lines += ["        bool isTimeFrameValid = " + expr + ";", "        if (!isTimeFrameValid) {",
                  "            return false;", "        }", "", "        readPriceMovement(fromRequest, fromEntity);",
                  "        readParentWave(fromRequest, fromEntity);", "", "        return true;", "    }", "",
                  "private:", special]
    else:
        lines += ["        return " + expr + ";", "    }"]
    return "\n".join(lines + ["};", "", "#endif // " + guard, ""])


def migration_columns(key, block):
    """CSVの保存順と型から、値動き・親波列を既存DBへ追加する定義を生成する。"""
    lines, guard = header(key, "Columns")
    types = {"int": "INTEGER", "long": "INTEGER", "datetime": "INTEGER", "double": "REAL", "string": "TEXT"}
    movement = key == "PriceMovement"
    status = "'NOT_APPLICABLE', 'UNAVAILABLE', 'AVAILABLE'"
    checks = {
        "isPriceMovementValid": "0, 1",
        "priceMovementLevel": "0, 1, 2, 3",
        "isPriceMovementSpreadValid": "0, 1",
    } if movement else {
        "parentInfoStatus": status, "parentIsUptrend": "-1, 0, 1", "parentRatioStatus": status,
    }
    if not checks.keys() <= {f.field for f in block}:
        raise ValueError(f"AlertTimeFrame: missing {key} CHECK field")

    def definition(f):
        value = types[f.type]
        if movement:
            value += " NOT NULL DEFAULT 0"
        if f.field in checks:
            nullable = "" if movement else f"{f.column} IS NULL OR "
            value += f" CHECK({nullable}{f.column} IN ({checks[f.field]}))"
        return value

    label = "値動き" if movement else "親波"
    lines += ["/**", f" * {label}の列名と型・制約を時間足の保存順で提供する。", " */",
              f"class ZigZagElliot{key}Columns {{", "public:", "    /**",
              "     * 列名と定義の両方を準備できた場合だけ成功とする。", "     */",
              "    static bool load(string &fromNames[], string &fromDefinitions[]) {"]
    for name, values in (("columnNames", [f.column for f in block]),
                         ("columnDefinitions", [definition(f) for f in block])):
        lines += [f"        string {name}[] = {{", ",\n".join(f'            "{v}"' for v in values), "        };"]
    lines += ["", "        int count = ArraySize(columnNames);", "",
              "        return count == ArraySize(columnDefinitions)",
              "            && ArrayCopy(fromNames, columnNames) == count",
              "            && ArrayCopy(fromDefinitions, columnDefinitions) == count;",
              "    }", "};", "", "#endif // " + guard, ""]
    return "\n".join(lines)


def render(directory=SPECS):
    outputs = {}
    for key in TABLES:
        fields = load_fields(key, directory)
        for kind, text in (("Entity", entity(key, fields)), ("Mapper", mapper(key, fields, directory))):
            path = Path(kind) / "Alert" / f"ZigZagElliot{key}{kind}.mqh"
            outputs[path] = text.replace("\n", "\r\n").encode("utf-8-sig")
    frames = load_fields("AlertTimeFrame", directory)
    for kind, text in (("Entity", entity("TimeFrame", frames)), ("Mapper", frame_mapper(frames))):
        outputs[Path(kind) / f"ZigZagElliotTimeFrame{kind}.mqh"] = text.replace("\n", "\r\n").encode("utf-8-sig")
    for key, reader in (("PriceMovement", "movement"), ("ParentWave", "parent")):
        text = migration_columns(key, [f for f in frames if f.reader == reader])
        path = Path("Dao/Migration") / f"ZigZagElliot{key}Columns.mqh"
        outputs[path] = text.replace("\n", "\r\n").encode("utf-8-sig")
    return outputs


def generate(check, directory=SPECS, destination=DB):
    # Validate all inputs before touching any output.
    outputs = render(directory)
    changed = []
    for relative, data in outputs.items():
        path = destination / relative
        if path.exists() and path.read_bytes().replace(b"\r\n", b"\n") == data.replace(b"\r\n", b"\n"):
            continue
        changed.append(relative)
        if not check:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
    return changed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="report stale files without writing")
    args = parser.parse_args()
    try:
        changed = generate(args.check)
    except (ValueError, OSError, csv.Error) as error:
        parser.error(str(error))
    for file in changed:
        print("stale" if args.check else "generated", file)
    if not changed:
        print("Alert mappings up to date.")
    return int(args.check and bool(changed))


if __name__ == "__main__":
    sys.exit(main())
