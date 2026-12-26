"""Run production M5-history queries, validation and text formatting on fixtures.

MQL methods run through a small C# syntax adapter; SQL queries then execute
against the writer's actual table definitions in disposable SQLite databases.
This does not execute MT5's database API, object drawing, or live data.
"""

import json
from functools import lru_cache
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "Scripts/Mstng/ExpertAdvisor/Tests"))
from Shared.test_h1_ea_tester_warmup_contract import block_end, code_only, method
from Observation.Persistence.test_m5_observation_guard_contract import schema_statements
from Observation.Persistence.test_m5_observation_price_movement_storage import migrate


READER = ROOT / "Include/Mstng/Database/Query/ZigZagElliotM5ObservationHistoryReader.mqh"
RUNS = "zigzag_elliot_alert_runs"
OBS = "zigzag_elliot_observations"
FRAMES = "zigzag_elliot_observation_timeframes"
METRICS = "zigzag_elliot_observation_capture_metrics"
FRAME_IDS = (49153, 32769, 16408, 16388, 16385, 15, 5)
BASE_TIME = 1_795_500_000
DETAIL_COLUMNS = (
    "is_ema200_buy", "is_ema200_sell", "is_price_movement_valid",
    "price_movement_level", "price_movement_activity_ratio",
    "latest_point_org_elliot_index", "previous_motive_sub_elliot_index",
    "latest_point_pips_diff", "latest_point_fibonacci_percent",
    "latest_point_fibonacci_expansion_percent", "latest_point_jst_time",
)
GMMA_COLUMNS = ("gmma_trend_count", "gmma_cross_count")


def create_database():
    connection = sqlite3.connect(":memory:")
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys=ON")
    for statement in schema_statements():
        connection.execute(statement)
    return connection


def insert(connection, table, **changes):
    values = {
        row[1]: ("" if row[2] == "TEXT" else 0)
        for row in connection.execute(f"PRAGMA table_info({table})")
        if row[3] and row[4] is None and not row[5]
    }
    values.update(changes)
    cursor = connection.execute(
        f"INSERT INTO {table} ({','.join(values)}) VALUES ({','.join('?' for _ in values)})",
        tuple(values.values()),
    )
    return cursor.lastrowid


def add_run(connection, identifier=1, **changes):
    values = dict(
        id=identifier, run_uid=f"history-{identifier}", schema_version=1,
        source_mode="LIVE", source_server="Fixture-Server",
        strategy="M5_OBSERVATION_ALL", strategy_version="M5_OBSERVATION_ALL_V1",
        analysis_version="ELLIOT_MN1_V6", analysis_input_hash=f"hash-{identifier}",
        analysis_input_text="M5_OBSERVATION_PROFILE_V1|fixture",
    )
    values.update(changes)
    return insert(connection, RUNS, **values)


def add_observation(connection, run=1, bar=BASE_TIME, symbol="EURUSD", capture=None, **changes):
    source = connection.execute(f"SELECT * FROM {RUNS} WHERE id=?", (run,)).fetchone()
    values = dict(
        run_id=run, source_mode=source["source_mode"], source_server=source["source_server"],
        symbol_name=symbol, anchor_time_frame=5, anchor_time_frame_text="M5",
        anchor_bar_time=bar, anchor_jst_time=bar + 7 * 3600,
        capture_phase="BAR_OPEN_FIRST_SUCCESS", time_frame_count=7,
        analysis_version=source["analysis_version"], analysis_input_hash=source["analysis_input_hash"],
        snapshot_hash=f"snapshot-{run}-{bar}-{symbol}",
    )
    values.update(changes)
    identifier = insert(connection, OBS, **values)
    for index, frame in enumerate(FRAME_IDS):
        insert(
            connection, FRAMES, observation_id=identifier, time_frame=frame,
            time_frame_text=("MN1", "W1", "D1", "H4", "H1", "M15", "M5")[index],
            time_frame_order=index, is_anchor_time_frame=int(frame == 5),
            is_buy=1, is_wave_uptrend=0, is_wave_confirmed=1, point_count=1,
            latest_elliot_index=3, latest_elliot_label="3", latest_sub_elliot_index=1,
            latest_sub_elliot_label="i", latest_point_time=bar - 300,
            latest_point_jst_time=bar - 300 + 7 * 3600, latest_point_rate=1.23456,
            latest_point_is_added=0, latest_point_org_elliot_label="1",
        )
    if capture is not None:
        insert(connection, METRICS, observation_id=identifier, capture_market_time=capture)
    return identifier


def column_names(connection, table):
    return "," + "".join(row[1] + "," for row in connection.execute(f"PRAGMA table_info({table})"))


def table_column_source():
    return (ROOT / "Include/Mstng/Draw/Panel/Table/ElliotTableColumnDefinition.mqh").read_text(encoding="utf-8-sig")


def extracted_methods(source, names):
    """Keep builder/formatter branches; adapt only MQL parameter/array syntax."""
    result = []
    for name in names:
        signature = re.search(r"\b(static\s+)?(string|bool|color|int|void|datetime|ulong)\s+" + name + r"\s*\(([^)]*)\)\s*\{", source)
        if signature is None:
            raise AssertionError(f"Missing method: {name}")
        parameters = re.sub(r"\bconst\s+|&", "", signature[3])
        if name in ("columnTooltipText", "waveTooltipText"):
            parameters = parameters.replace("string text, color textColor", "ref string text, ref color textColor")
        if name == "findAdjacentRecordIndexes":
            parameters = parameters.replace("int fromPreviousIndex", "ref int fromPreviousIndex")
            parameters = parameters.replace("int fromNextIndex", "ref int fromNextIndex")
        parameters = parameters.replace("DrawChartObjectRegistry *", "DrawChartObjectRegistry ").replace("NULL", "null")
        parameters = re.sub(r"\bdatetime\b", "long", parameters)
        parameters = re.sub(r"\bcolor\b", "int", parameters)
        parameters = re.sub(r"\b(?:ENUM_OBJECT_PROPERTY_INTEGER|ENUM_OBJECT_PROPERTY_STRING|ENUM_ANCHOR_POINT)\b", "int", parameters)
        parameters = re.sub(r"\b(\w+)\s+(\w+)\[\]", r"\1[] \2", parameters)
        opening = signature.end() - 1
        body = source[opening + 1:block_end(code_only(source), opening)]
        if name in ("drawCells", "drawElliotCells"):
            body = body.replace(", text, textColor);", ", ref text, ref textColor);")
        if "ELLIOT_COL_" in body:
            constants = dict(re.findall(r"\b(ELLIOT_COL_\w+)\s*=\s*(\d+)", table_column_source()))
            body = re.sub(r"\bELLIOT_COL_\w+\b", lambda match: constants[match[0]], body)
        if "static DrawTextFitCache cache;" in body:
            result.append("static DrawTextFitCache cache = new DrawTextFitCache();")
            body = body.replace("static DrawTextFitCache cache;", "")
        # MQL permits the branch-local name to recur later in the enclosing
        # block; C# forbids it even when the branch exits with continue.
        body = re.sub(r"if \(i == 4 && fromLayout\.splitElliot\) \{[^}]+\}",
                      lambda match: re.sub(r"\bdrawn\b", "splitDrawn", match[0]), body)
        body = re.sub(r"\b(string|int|double|bool|long)\s+(\w+)\[\]\s*=\s*\{", r"\1[] \2 = new \1[] {", body)
        body = re.sub(r"\bstring\s+(\w+)\[\]\s*;", r"string[] \1;", body)
        body = re.sub(r"\b(int|double|bool|long|string)\s+(\w+)\[(\d+)\]\s*;",
                      r"\1[] \2 = new \1[\3];", body)
        body = re.sub(r"StringSplit\(([^,]+),\s*('[^']'),\s*(\w+)\)", r"StringSplit(\1, \2, out \3)", body)
        body = re.sub(r"\bdatetime\b", "long", body)
        body = re.sub(r"\bcolor\b", "int", body)
        body = re.sub(r"\bENUM_ANCHOR_POINT\b", "int", body)
        body = body.replace("::", ".")
        body = body.replace("this.hourRepresentatives, fromPreviousIndex, fromNextIndex", "this.hourRepresentatives, ref fromPreviousIndex, ref fromNextIndex")
        body = re.sub(r"findAdjacentRecordIndexes\(([^,]+),([^,]+),([^,]+),([^)]*)\)",
                      r"findAdjacentRecordIndexes(\1,\2,ref \3,ref \4)", body)
        body = re.sub(r"\b(CurrencyStrengthPairRankPoint|M5ObservationNavigationResult)\s+(\w+)\s*;", r"\1 \2 = new \1();", body)
        body = re.sub(r"\b(ElliotTableRowData|ElliotTablePalette)\s+(\w+)\s*;", r"\1 \2 = new \1();", body)
        result_type = {"color": "int", "datetime": "long"}.get(signature[2], signature[2])
        result.append("public " + (signature[1] or "") + result_type + " " + name + "(" + parameters + ") {" + body.replace("NULL", "null") + "}")
    return "\n".join(result)


def m5_bar_time_fixture():
    path = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/M5BarTime.mqh"
    source = path.read_text(encoding="utf-8-sig")
    body = source[source.index("public:") + len("public:"):source.rindex("};")]
    body = body.replace("static ", "public static ").replace("const ", "").replace("datetime", "long")
    return "public class M5BarTime {" + body.replace("::", ".") + "}\n"


def resolve_refresh_intervals(code):
    """Use production M5 intervals in the C# fixture, leaving test expectations independent."""
    path = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Update/M5ObservationRefreshInterval.mqh"
    source = path.read_text(encoding="utf-8-sig")
    values = dict(re.findall(r"^const ulong (M5_OBSERVATION_\w+_MS) = (\d+);", source, re.M))
    return re.sub(r"\bM5_OBSERVATION_\w+_MS\b", lambda match: values[match[0]], code)


def observation_limit_fixture():
    source = READER.with_name("ZigZagElliotM5ObservationHistoryData.mqh").read_text(encoding="utf-8-sig")
    return "\n".join(re.findall(r"^const int M5_OBSERVATION_\w+ = [^;]+;", source, re.M)) + "\n"


def marker_name_fixture(click=False):
    source = DRAWER.with_name("M5ObservationObjectName.mqh").read_text(encoding="utf-8-sig")
    prefix = re.search(r'const string M5ObservationObjectName::(MARKER_PREFIX = "[^"]+";)', source)
    methods = ("markerKey", "parseMarkerTime") if click else ("markerKey",)
    return ("public static class M5ObservationObjectName {const string " + prefix[1]
            + extracted_methods(source, methods) + "}\n")


def marker_symbol_fixture():
    source = DRAWER.with_name("M5ObservationMarkerSymbol.mqh").read_text(encoding="utf-8-sig")
    constants = re.findall(r'const string M5ObservationMarkerSymbol::(\w+ = "[^"]+";)', source)
    return ("public static class M5ObservationMarkerSymbol {"
            + "".join("const string " + item for item in constants)
            + extracted_methods(source, ("resolve", "legend")) + "}")


def record_search_fixture():
    source = READER.with_name("M5ObservationRecordSearch.mqh").read_text(encoding="utf-8-sig")
    return ("public static class M5ObservationRecordSearch {"
            "static int ArraySize<T>(T[] rows){return rows.Length;}"
            + extracted_methods(source, ("findRecordIndex",)) + "}\n")


def observation_drawer_source():
    """Combine presenter and chart callbacks for the shared panel fixture."""
    presenter = DRAWER.with_name("M5ObservationPanelPresenter.mqh").read_text(encoding="utf-8-sig")
    drawer = DRAWER.read_text(encoding="utf-8-sig").replace("this.presenter.", "this.")
    return presenter.replace("hasPanel() const", "hasPanel()") + "\n" + drawer


def saved_panel_cache_fixture(data_type="ElliotPanelData"):
    forwarding = extracted_methods(observation_drawer_source(), (
        "prepareSavedPanelData", "invalidateSavedPanel",
    )).replace("ENUM_TIMEFRAMES", "int")
    source = DRAWER.with_name("M5ObservationPanelCache.mqh").read_text(encoding="utf-8-sig")
    methods = extracted_methods(source, ("prepare", "invalidate", "isDetailPending", "setDetailSource", "updateNavigation")).replace("ENUM_TIMEFRAMES", "int")
    methods = methods.replace("M5ObservationDetailSource *", "M5ObservationDetailSource ").replace(
        "M5ObservationHistoryRecord detail;", "var detail = new M5ObservationHistoryRecord();")
    return ('M5ObservationPanelCache savedPanelCache=new M5ObservationPanelCache();\n'
            'public class M5ObservationDetailSource { public int calls; public bool fail;\n'
            'public bool loadDetail(M5ObservationHistoryRecord marker,M5ObservationHistoryRecord detail){\n'
            ' calls++;detail.barTime=marker.barTime;detail.id=marker.id+10;return !fail;} }\n'
            'public class M5ObservationPanelCache {\n'
            'M5ObservationDetailSource detailSource;bool detailPending;\n'
            f'public {data_type} data=new {data_type}();\n'
            'bool savedPanelReady=false;string savedPanelSymbol="";int savedPanelPeriod=0,savedPanelDigits=0;\n'
            + methods + '}\n' + forwarding)


def cached_label_fixture():
    source = (DRAWER.parents[1] / "Cache/DrawCachedLabel.mqh").read_text(encoding="utf-8-sig")
    return 'public class DrawCachedLabel : MqlApi {\n' + extracted_methods(source, ("draw",)) + '}\n'


def marker_hit_fixture():
    source = DRAWER.with_name("MarkerHitIndex.mqh").read_text(encoding="utf-8-sig")
    methods = extracted_methods(source, ("reset", "clear", "reserve", "add", "getCount", "getRecordIndex",
                                         "getX", "getY", "prepareMarkerSearch", "findNearestMarker"))
    methods = re.sub(r"Array(Resize|Free)\((this\.\w+)", r"Array\1(ref \2", methods)
    methods = methods.replace("int distanceX =", "candidateChecks++;int distanceX =")
    methods = methods.replace("int middleIndex =", "searchChecks++;int middleIndex =")
    aliases = ''.join(f'int[] {name} {{get{{return markerHits.{name};}}set{{markerHits.{name}=value;}}}}\n'
                      for name in ('markerXs', 'markerYs', 'markerIndexes'))
    aliases += ''.join(f'{kind} {name} {{get{{return markerHits.{name};}}set{{markerHits.{name}=value;}}}}\n'
                       for kind, name in (('int', 'markerCount'), ('bool', 'markerXsSorted'), ('int', 'candidateChecks'), ('int', 'searchChecks')))
    return r'''
 MarkerHitIndex markerHits=new MarkerHitIndex();
 public class MarkerHitIndex {
  public int[] markerXs=new int[0],markerYs=new int[0],markerIndexes=new int[0];
  public int markerCount,candidateChecks,searchChecks;public bool markerXsSorted,failAllocation;
  static int ArraySize<T>(T[] values){return values.Length;}
  static int MathMin(int first,int second){return Math.Min(first,second);}
  static int MathAbs(int value){return Math.Abs(value);}
  int ArrayResize(ref int[] values,int count){if(failAllocation)return -1;Array.Resize(ref values,count);return count;}
  static void ArrayFree(ref int[] values){values=new int[0];}
''' + methods + '}\n' + aliases


OBSERVATION_PERIOD_API = r"""
 const int PERIOD_M5=5;
 static int PeriodSeconds(int frame){return frame>=16385 ? (frame-16384)*3600 : frame*60;}
 class TimeUtil {
  public static string convertTimeFrameToString(int frame){
   return frame==16408 ? "D1" : frame>=16385 ? "H"+(frame-16384) : "M"+frame;
  }
 }
"""


def navigation_fixture():
    source = DRAWER.with_name("M5ObservationNavigation.mqh").read_text(encoding="utf-8-sig")
    target = DRAWER.with_name("M5ObservationMarkerTarget.mqh").read_text(encoding="utf-8-sig")
    target_time = extracted_methods(target, ("targetTime",)).replace("ENUM_TIMEFRAMES", "int")
    methods = extracted_methods(source, ("findAdjacent", "gapText", "preparePanel")).replace("ENUM_TIMEFRAMES", "int")
    methods = methods.replace("int fromPreviousIndex", "ref int fromPreviousIndex").replace("int fromNextIndex", "ref int fromNextIndex")
    filters = (DRAWER.parents[1] / "Panel/ElliotPanelCorrectionFilter.mqh").read_text(encoding="utf-8-sig")
    methods = methods.replace("fromResult.previousIndex, fromResult.nextIndex",
                              "ref fromResult.previousIndex, ref fromResult.nextIndex")
    return ('public class M5ObservationNavigationResult {public int previousIndex,nextIndex;'
            'public bool canPrevious,canNext; public string hint;}\n'
            'public class M5ObservationNavigation {\n' + OBSERVATION_PERIOD_API +
            'class M5ObservationMarkerTarget {' + target_time + '}\n'
            'class ElliotPanelCorrectionFilter {' + extracted_methods(filters, ("matches",)) + '}\n'
            'const int PERIOD_H1=16385;\n'
            'static int ArraySize<T>(T[] values){return values.Length;}\n'
            'static int MathMin(int first,int second){return Math.Min(first,second);}\n'
            'static string IntegerToString(long value){return value.ToString();}\n'
            + methods + '}\n')


def hour_cache_fixture(with_layout=False):
    source = DRAWER.with_name("H1ObservationRepresentativeCache.mqh").read_text(encoding="utf-8-sig")
    source = source.replace("H1ObservationRepresentative::", "")
    source += READER.with_name("H1ObservationRepresentative.mqh").read_text(encoding="utf-8-sig")
    methods = extracted_methods(source, (
        "prepare", "invalidate", "clear", "getCount", "getRecordIndex", "hourRepresentativeIndex",
    ))
    methods = methods.replace('ArrayResize(this.hourRepresentativeIndexes, recordCount)',
                              'resizeHourIndexes(ref this.hourRepresentativeIndexes, recordCount)')
    methods = methods.replace('ArrayFree(this.hourRepresentativeIndexes)',
                              'Array.Resize(ref this.hourRepresentativeIndexes, 0)')
    forwarding = extracted_methods(DRAWER.read_text(encoding="utf-8-sig"), ("invalidateHourRepresentatives",))
    forwarding = forwarding.replace("this.layout.cancelPartialLayout();", "this.cancelPartialLayout();" if with_layout else "")
    return r'''
 H1ObservationRepresentativeCache hourRepresentatives=new H1ObservationRepresentativeCache();
 int hourBuilds {get{return hourRepresentatives.hourBuilds;}}
 bool hourAllocationFails {get{return hourRepresentatives.hourAllocationFails;}set{hourRepresentatives.hourAllocationFails=value;}}
 public class H1ObservationRepresentativeCache {
 public H1ObservationRepresentativeCache(){clear();}
 public int[] hourRepresentativeIndexes=new int[0];
 public int hourRepresentativeCount,hourRecordCount,hourBuilds,barSeconds;
 public bool hourRepresentativesReady,hourAllocationFails=false;
 int resizeHourIndexes(ref int[] values,int count){
  hourBuilds++;if(hourAllocationFails)return -1;
  Array.Resize(ref values,count);return count;
 }
''' + methods + "}\n" + forwarding + navigation_fixture() + marker_hit_fixture()


def resolve_result_codes(source):
    """Use the production MQL string constants in translated method bodies."""
    for name, folder in (("ElliotEntryReason", "ExpertAdvisor/Entry"),
                         ("ElliotCorrectionReason", "Common"), ("ElliotCorrectionState", "Common")):
        if name not in source:
            continue
        path = ROOT / "Include/Mstng" / folder / (name + ".mqh")
        definitions = path.read_text(encoding="utf-8-sig")
        codes = dict(re.findall(r'const string ' + name + r'::(\w+) = "([^"]+)";', definitions))
        source = re.sub(r'\b' + name + r'(?:::|\.)(\w+)', lambda match: '"' + codes[match[1]] + '"', source)
    return source


def run_csharp(source, script, payload=None):
    source = resolve_result_codes(source)
    powershell = shutil.which("powershell.exe")
    if powershell is None:
        raise unittest.SkipTest("C# source adapter requires Windows PowerShell Add-Type")
    with tempfile.TemporaryDirectory(prefix="m5-history-test-") as directory:
        path = Path(directory)
        # The C# fixtures use the MQL reason name as the counter key.
        source = re.sub(r'DrawLayerOrder\.invalidate\((front\w+)\)', r'DrawLayerOrder.invalidate("\1")', source)
        source = re.sub(r'DrawWorkload\.recordFront\((front\w+)\);', r'', source)
        (path / "fixture.cs").write_text(source, encoding="utf-8-sig")
        (path / "input.json").write_text(json.dumps(payload), encoding="utf-8-sig")
        (path / "run.ps1").write_text(
            "$ErrorActionPreference = 'Stop'\n"
            "[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)\n"
            "Add-Type -Path (Join-Path $PSScriptRoot 'fixture.cs')\n" + script,
            encoding="utf-8-sig",
        )
        completed = subprocess.run(
            [powershell, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", str(path / "run.ps1")],
            capture_output=True, encoding="utf-8", errors="replace", timeout=30,
        )
    if completed.returncode:
        raise AssertionError(completed.stdout + completed.stderr)
    return completed.stdout


def struct_fixture(source, name, reset="clear", extra_methods=()):
    """Keep production scalar/nested DTO fields and unknown-value defaults."""
    opening = re.search(r"\bstruct " + name + r"\s*\{", source).end() - 1
    body = source[opening + 1:block_end(code_only(source), opening)]
    fields = re.findall(r"^\s*(\w+)\s+(\w+);", body, re.M)
    result = "public class " + name + " { const int PERIOD_CURRENT=0;\n"
    for kind, field in fields:
        adapted = "long" if kind == "datetime" else kind
        initial = ""
        if kind == "string":
            initial = '=""'
        elif kind not in ("int", "long", "bool", "datetime", "double"):
            initial = "=new " + kind + "()"
        result += f"public {adapted} {field}{initial};\n"
    result += extracted_methods(body, extra_methods)
    result += f"public {name}() {{ {reset}(); }}\npublic void {reset}() {{"
    result += method(body, reset) + "\n} }\n"
    return result


def frame_fixture():
    source = READER.with_name("ZigZagElliotM5ObservationHistoryData.mqh").read_text(encoding="utf-8-sig")
    return struct_fixture(source, "M5ObservationHistoryFrame", extra_methods=("clearParentWave",))


def parent_fixture():
    """Execute the shared production calculator and its display adapter."""
    data = (ROOT / "Include/Mstng/Elliot/Parent/ElliotParentWaveData.mqh").read_text(encoding="utf-8-sig")
    fields = re.findall(r"^\s*(bool|int|string|datetime|double)\s+(\w+);", data, re.M)
    result = "public class ElliotParentWaveData {\n" + "".join(
        "public " + ("long" if kind == "datetime" else kind) + " " + name + ";\n" for kind, name in fields) + "}\n"
    source = (ROOT / "Include/Mstng/Elliot/Parent/ElliotParentWaveCalculator.mqh").read_text(encoding="utf-8-sig")
    body = extracted_methods(source, ("fill", "fillAt", "validPoint", "previousBoundary"))
    body = re.sub(r"\b(Wave|ZigZagPoint)\s*\*", r"\1 ", body)
    reset = "".join("fromRow." + name + "=" + ("false" if kind == "bool" else '""' if kind == "string" else "0") + ";" for kind, name in fields)
    body = body.replace("ZeroMemory(fromRow);", reset)
    result += ("public class ElliotParentWaveCalculator {\n"
        "static bool MathIsValidNumber(double value) { return !Double.IsNaN(value) && !Double.IsInfinity(value); }\n" + body + "}\n")
    source = (ROOT / "Include/Mstng/Draw/Panel/Adapter/ElliotPanelParentAdapter.mqh").read_text(encoding="utf-8-sig")
    body = extracted_methods(source, ("fill", "fillAt", "fillValues")).replace("ParentSource", "ElliotParentWaveData")
    body = re.sub(r"\bWave\s*\*", "Wave ", body)
    body = body.replace("ElliotParentWaveData parent;", "ElliotParentWaveData parent = new ElliotParentWaveData();")
    return result + "public class ElliotPanelParentAdapter {\n" + body + "}\n"


def table_fixture():
    """Execute the neutral row defaults, palette and production shared formatter."""
    directory = ROOT / "Include/Mstng/Draw"
    source = (directory / "Panel/Table/ElliotTableRowData.mqh").read_text(encoding="utf-8-sig")
    result = struct_fixture(source, "ElliotTableRowData")
    palette_body = source[source.index("struct ElliotTablePalette"):]
    fields = re.findall(r"^\s*color\s+(\w+);", palette_body, re.M)
    result += "public class ElliotTablePalette {\n"
    result += "".join(f"public int {field};\n" for field in fields)
    constructor = method(source, "ElliotTablePalette")
    colors = ("clrSilver", "clrWhite", "clrAqua", "clrHotPink", "clrDodgerBlue",
              "clrMagenta", "clrDeepSkyBlue", "clrPlum")
    for value, name in enumerate(colors, 1):
        constructor = re.sub(r"\b" + name + r"\b", str(value), constructor)
    result += "public ElliotTablePalette() {" + constructor + "}\n}\n"
    result += r'''
public class ElliotTableFormatter {
    static int ArraySize<T>(T[] values) { return values.Length; }
    static int StringLen(string value) { return value==null ? 0 : value.Length; }
    static int StringFind(string value,string part) { return value.IndexOf(part,StringComparison.Ordinal); }
    static string StringSubstr(string value,int start,int count) { return value.Substring(start,count); }
    static string DoubleToString(double value,int digits) { return value.ToString("F"+digits,CultureInfo.InvariantCulture); }
    static string IntegerToString(long value) { return value.ToString(CultureInfo.InvariantCulture); }
    static string StringFormat(string format,int value) {
        return format.Replace("%+d",value.ToString("+0;-0;+0",CultureInfo.InvariantCulture));
    }
    static int MathMax(int first,int second) { return Math.Max(first,second); }
    static int MathMin(int first,int second) { return Math.Min(first,second); }
'''
    definitions = extracted_methods(table_column_source(), (
        "prepare", "elliotColumnName", "elliotColumnTooltip", "elliotColumnKey", "cellName",
    ))
    columns = ("public class ElliotTableColumnDefinition {\n"
               "    static int ArraySize<T>(T[] values) { return values.Length; }\n" + definitions + "}\n")
    def formatter_methods(name):
        formatter = (directory / "Panel/Table" / (name + ".mqh")).read_text(encoding="utf-8-sig")
        names = re.findall(r"\bstatic\s+(?:string|color|int|bool)\s+(\w+)\s*\(", formatter)
        return extracted_methods(formatter, names)

    methods = formatter_methods("ElliotTableFormatter")
    for name in ("ElliotParentWaveFormatter", "ElliotGmmaFormatter", "ElliotTableValueFormatter",
                 "ElliotWaveCellFormatter"):
        methods += "\npublic class " + name + " {\n" + formatter_methods(name) + "\n}\n"

    # Preserve the scalar output parameter in the production GMMA reader.
    methods = re.sub(r"\breadGmmaCount\(([^)]*)\)",
                     lambda match: "readGmmaCount(" + ",".join(
                         ("ref " if index == 2 else "") + value.strip()
                         for index, value in enumerate(match[1].split(","))) + ")", methods)
    return columns + result + methods + "\n}\n"


def text_fit_cache_fixture(base="MqlApi"):
    """Execute production fit/measurement cache with value-copy entry arrays."""
    source = (ROOT / "Include/Mstng/Draw/Cache/DrawTextFitCache.mqh").read_text(encoding="utf-8-sig")
    result = "public struct DrawTextFitEntry { public string key,text; public uint width; }\n"
    result += "public class DrawTextFitCache : " + base + " {\n"
    result += "public DrawTextFitEntry[] entries=new DrawTextFitEntry[0];protected int dpi;\n"
    for name, signature in (
        ("fitText", "string fitText(string fromText,int fromWidth,string fromFontFace,int fromSize,bool fromSkipFontOnHit=false)"),
        ("clear", "void clear()"), ("find", "int find(string fromKey)"),
        ("measure", "bool measure(string fromContext,string fromText,ref uint toWidth)"),
        ("store", "void store(string fromKey,string fromText,uint fromWidth)"),
        ("fallback", "string fallback(string fromText,int fromWidth,int fromSize)"),
    ):
        body = method(source, name)
        body = re.sub(r"Array(Resize|Free)\((this\.\w+)", r"Array\1(ref \2", body)
        body = re.sub(r"this\.measure\(([^,]+), ([^,]+), width\)", r"this.measure(\1, \2, ref width)", body)
        body = body.replace("TextGetSize(fromText, toWidth, height)", "TextGetSize(fromText, out toWidth, out height)")
        result += "public " + signature + " {" + body + "}\n"
    return result + "}\n"


def draw_sync_policy_fixture():
    """Use the production time thresholds and per-chart slots in every fixture."""
    policy = (ROOT / "Include/Mstng/Common/DrawSyncPolicy.mqh").read_text(encoding="utf-8-sig")
    methods = extracted_methods(policy, ("isSlow", "setAnalysisSlot", "setDisplayShift", "getDisplayShift", "idleFitDue", "isAnalysisOffset", "isLiveAnalysisSlot", "isAxisSlot", "skipMarkerSlot", "isAxisDue"))
    methods = methods.replace("StringLen(fromPath)", "fromPath.Length").replace("StringGetCharacter(fromPath, i)", "fromPath[i]")
    return "public class DrawSyncPolicy {static int analysisSlot=-1;static ulong slotSeconds,displayShift;\n" + methods + "}\n"


def resolve_audit_settings(source):
    """Use the production intervals in isolated chart fixtures."""
    settings = (ROOT / "Include/Mstng/Draw/Cache/DrawObjectAuditSettings.mqh").read_text(encoding="utf-8-sig")
    values = dict(re.findall(r"^const (?:int|ulong) (drawAudit\w+) = (\d+);", settings, re.M))
    return re.sub(r"\bdrawAudit\w+\b", lambda item: values[item[0]], source)


def layer_order_fixture():
    """Run the production layer invalidation and consumption in the drawing fixtures."""
    order = (ROOT / "Include/Mstng/Draw/Cache/DrawLayerOrder.mqh").read_text(encoding="utf-8-sig")
    pending = re.search(r"bool DrawLayerOrder::pending = (true|false);", order)[1]
    return ("public static class DrawLayerOrder {static bool pending=" + pending + ";"
            + "public static string reason;public static void invalidate(string fromReason){"
            + method(order, "invalidate").replace("DrawWorkload::recordFront(fromReason);", "reason=fromReason;") + "}"
            + "public static bool take(){" + method(order, "take") + "}}")


def registry_fixture(base="MqlApi"):
    """Keep ownership/generation branches and adapt only dynamic MQL arrays."""
    source = (ROOT / "Include/Mstng/Draw/Cache/DrawChartObjectRegistry.mqh").read_text(encoding="utf-8-sig")
    source = source.replace("DrawSyncTiming::command", "").replace("DrawSyncTiming::findObject", "ObjectFind")
    source = source.replace(", workloadRepairFind)", ")")
    source = source.replace("DrawWorkload::recordCheck(auditPanelSkipped);", "totals.checkDetails[auditPanelSkipped]++;")
    source = source.replace("DrawWorkload::recordMarkerFindSkip();", "")
    source = re.sub(r'DrawWorkload::recordCheck\((marker\w+)\);', r'\1++;', source)
    source = source.replace("(ObjectDelete(this.chartId, this.names[i]));", "ObjectDelete(this.chartId, this.names[i]);")
    opening = source.index("class DrawChartObjectRegistry {") + len("class DrawChartObjectRegistry {")
    body = source[opening:block_end(code_only(source), opening - 1)]
    index = (ROOT / "Include/Mstng/Draw/Cache/DrawChartObjectNameIndex.mqh").read_text(encoding="utf-8-sig")
    index = index[index.index("class DrawChartObjectNameIndex"):index.rindex("};") + 1]
    index = index.replace("DrawWorkload::recordIndexWork", "recordIndexWork")
    index = index.replace("const string &fromNames[]", "string[] fromNames")
    index = index.replace("int &fromPosition", "ref int fromPosition").replace("fromName, position);", "fromName, ref position);")
    body = body.replace("int &fromPosition", "ref int fromPosition").replace("fromName, fromPosition);", "fromName, ref fromPosition);")
    body = body.replace("findDrawIndex(fromName, insertPosition)", "findDrawIndex(fromName, ref insertPosition)")
    panel = (ROOT / "Include/Mstng/Draw/Cache/DrawPanelAuditState.mqh").read_text(encoding="utf-8-sig")
    panel = panel[panel.index("class DrawPanelAuditState"):panel.rindex("};") + 1]
    body = panel + "\n" + body.replace("DrawPanelAuditState panelAudit;", "DrawPanelAuditState panelAudit=new DrawPanelAuditState();")
    body = index + "\n" + body.replace("DrawChartObjectNameIndex nameIndex;", "DrawChartObjectNameIndex nameIndex=new DrawChartObjectNameIndex();")
    body = body.replace("const int &fromNewIndexes[]", "int[] fromNewIndexes")
    body = body.replace("ArrayResize(newIndexes,", "ArrayResize(ref newIndexes,")
    body = re.sub(r"\b(?:public|protected|private)\s*:", "", body)
    body = re.sub(r"\bconst\s+", "", body)
    body = re.sub(r"\b(?:ENUM_OBJECT|ENUM_OBJECT_PROPERTY_INTEGER|ENUM_OBJECT_PROPERTY_STRING)\b", "int", body)
    body = re.sub(r"\b(string|bool|int|DrawChartObjectProperties)\s+(\w+)\[\]\s*;", r"\1[] \2 = new \1[0];", body)
    body = re.sub(r"Array(Resize|Free)\((this\.\w+)", r"Array\1(ref \2", body)
    body = re.sub(r"^(\s{4})(?=(?:bool|void|int|DrawChartObjectRegistry)\b[^\n;=]*\()",
                  r"\1public ", body, flags=re.M)
    schedule = (ROOT / "Include/Mstng/Draw/Cache/DrawObjectAuditSchedule.mqh").read_text(encoding="utf-8-sig")
    schedule = schedule[schedule.index("class DrawObjectAuditSchedule"):schedule.rindex("};") + 1]
    schedule = schedule.replace("public:", "").replace("private:", "").replace("const ", "")
    schedule = re.sub(r"^    (?=(?:void|bool|int) \w+\()", "    public ", schedule, flags=re.M)
    schedule = schedule.replace("static void setDeleteEvents", "public static void setDeleteEvents")
    schedule = schedule.replace("static bool hasDeleteEvents", "public static bool hasDeleteEvents")
    schedule = schedule.replace("drawAudit", "AuditSettings.drawAudit").replace("::", ".")
    body = "public " + schedule + body.replace("DrawObjectAuditSchedule audit;", "DrawObjectAuditSchedule audit=new DrawObjectAuditSchedule();")
    # MQL structs copy their fixed arrays by value and initialize array elements.
    budget = (ROOT / "Include/Mstng/Draw/Cache/DrawAuditBudget.mqh").read_text(encoding="utf-8-sig")
    budget = budget[budget.index("class DrawAuditBudget"):budget.rindex("};") + 1]
    budget = budget.replace("public:", "").replace("private:", "").replace("const ", "").replace(") const {", ") {")
    budget = re.sub(r"^    (?=(?:static )?(?:(?:void|bool|int) \w+|DrawAuditBudget)\()", "    public ", budget, flags=re.M)
    budget = resolve_audit_settings(budget)
    budget = budget.replace("DrawWorkload::", "").replace("ENUM_DRAW_CHECK_DETAIL", "int")
    body = body.replace("ENUM_DRAW_CHECK_DETAIL", "int")
    workload = (ROOT / "Include/Mstng/Common/DrawWorkload.mqh").read_text(encoding="utf-8-sig")
    counters = (ROOT / "Include/Mstng/Common/DrawWorkloadCounters.mqh").read_text(encoding="utf-8-sig")
    details = re.findall(r"^    ((?:audit|nameIndex)\w+),", counters, re.M)
    body += "".join(f"public const int {name}={i};" for i, name in enumerate(details))
    body += """
    public class AuditTotals {
        public ulong[] checkDetails=new ulong[32];
        public ulong auditDeferred;
    }
    public static bool active=true;
    public static AuditTotals totals=new AuditTotals();
    static void recordCheck(int part){totals.checkDetails[part]++;}
    static void recordIndexWork(ulong fromRebuilds,ulong fromMoves){
    """ + method(workload, "recordIndexWork") + """
    }
    static void recordAuditDeferred(int fromPart,bool fromFirst,ulong fromWaitMs){
    """ + method(workload, "recordAuditDeferred") + """
    }
    static void recordAuditResume(ulong fromWaitMs){
    """ + method(workload, "recordAuditResume") + "}\n"
    budget = budget.replace(", workloadAuditFind)", ")")
    budget = budget.replace("DrawSyncTiming::findObject", "ObjectFind").replace("DrawSyncTiming::recordSyncDeferral();", "")
    body = "public " + budget + body.replace("DrawAuditBudget auditBudget;", "DrawAuditBudget auditBudget=new DrawAuditBudget();")
    body = body.replace("DrawAuditBudget::", "DrawAuditBudget.")
    state_body = (ROOT / "Include/Mstng/Draw/Cache/DrawChartObjectProperties.mqh").read_text(encoding="utf-8-sig")
    state = "public class DrawChartObjectProperties {\n"
    for kind, name, count in re.findall(r"^\s*(bool|ulong|int|long|string|ENUM_OBJECT_PROPERTY_INTEGER|ENUM_OBJECT_PROPERTY_STRING)\s+(\w+)(?:\[(\d+)\])?;", state_body, re.M):
        kind = "int" if kind.startswith("ENUM_") else kind
        state += f"public {kind}[] {name}=new {kind}[{count}];\n" if count else f"public {kind} {name};\n"
    operations = state_body[state_body.index("    int integerSlot("):state_body.rindex("};")]
    operations = re.sub(r"^    (?=(?:int|void) \w+\()", "    public ", operations, flags=re.M)
    operations = re.sub(r"ENUM_OBJECT_PROPERTY_(?:INTEGER|STRING)", "int", operations.replace("const ", ""))
    operations = re.sub(r"ArraySize\((this\.\w+)\)", r"\1.Length", operations)
    state += operations.replace("MathMax(", "System.Math.Max(")
    state += "public DrawChartObjectProperties Copy() { var copy=(DrawChartObjectProperties)MemberwiseClone();"
    for kind, name, count in re.findall(r"^\s*(int|long|string|ENUM_OBJECT_PROPERTY_INTEGER|ENUM_OBJECT_PROPERTY_STRING)\s+(\w+)\[(\d+)\];", state_body, re.M):
        kind = "int" if kind.startswith("ENUM_") else kind
        state += f"copy.{name}=({kind}[]){name}.Clone();"
    state += "return copy;}\n}\n"
    body = body.replace("this.properties[fromTarget] = this.properties[fromSource];",
                        "this.properties[fromTarget] = this.properties[fromSource].Copy();")
    helpers = """
    public static int markerRecentChecks,markerHistoryChecks,markerMissing,markerRestored;
    public static ulong registryTick=1000;
    public static ulong registryMicros;
    static ulong GetMicrosecondCount() { return registryMicros; }
    static ulong GetTickCount64() { return registryTick; }
    static int ArrayResize(ref DrawChartObjectProperties[] values,int length,int reserve=0) {
        int old=values.Length;Array.Resize(ref values,length);
        for(int i=old;i<length;i++) values[i]=new DrawChartObjectProperties();
        return length;
    }
    public bool setInteger(string name,int property,bool value) { return setInteger(name,property,value ? 1L : 0L); }
"""
    settings = (ROOT / "Include/Mstng/Draw/Cache/DrawObjectAuditSettings.mqh").read_text(encoding="utf-8-sig")
    constants = re.findall(r"^const (?:int|ulong) drawAudit\w+ = \d+;", settings, re.M)
    return draw_sync_policy_fixture() + state + "public class AuditSettings {" + "".join("public " + item for item in constants) + "}\npublic class DrawChartObjectRegistry : " + base + " {\n" + body + helpers + "\n}\n"


def table_renderer_source():
    """Combine renderer methods for the chart stub while retaining the real placement logic."""
    panel = ROOT / "Include/Mstng/Draw/Panel"
    table = (panel / "DrawElliotTable.mqh").read_text(encoding="utf-8-sig")
    layout = (panel / "Table/ElliotTableLayout.mqh").read_text(encoding="utf-8-sig")
    renderer = (panel / "Table/ElliotTableCellRenderer.mqh").read_text(encoding="utf-8-sig")
    table = re.sub(r"    static string fitText\([^}]+\}", "", table)
    helpers = ("ElliotTableCellRenderer", "ElliotTableTooltipFormatter", "ElliotWaveCellRenderer",
               "ElliotGmmaCellRenderer", "ElliotParentCellRenderer")
    source = layout + renderer + table
    for helper in helpers[1:]:
        source += (panel / "Table" / (helper + ".mqh")).read_text(encoding="utf-8-sig")
    for helper in helpers:
        source = source.replace(helper + "::", "")
    source += (panel / "ElliotPanelAuditPolicy.mqh").read_text(encoding="utf-8-sig")
    return resolve_audit_settings(source.replace("ElliotPanelAuditPolicy::", ""))


def table_layout_fixture(source):
    """Keep renderer layout defaults; adapt only fixed arrays and MQL color literals."""
    opening = re.search(r"\bstruct ElliotTableLayout\s*\{", source).end() - 1
    body = source[opening + 1:block_end(code_only(source), opening)]
    fields = re.findall(r"^\s*(int|long|bool|string|color|DrawChartObjectRegistry)\s+\*?(\w+)(?:\[(\d+)\])?;", body, re.M)
    result = "public class ElliotTableLayout { const int clrWhite=2;\n"
    for kind, name, count in fields:
        kind = "int" if kind == "color" else kind
        if count:
            result += f"public {kind}[] {name}=new {kind}[{count}];\n"
        else:
            initial = '= ""' if kind == "string" else ""
            result += f"public {kind} {name}{initial};\n"
    constructor = method(source, "ElliotTableLayout")
    constructor = re.sub(r"C'(\d+),(\d+),(\d+)'",
                         lambda match: str(int(match[1]) + 256 * int(match[2]) + 65536 * int(match[3])), constructor)
    return result + "public ElliotTableLayout() {" + constructor.replace("NULL", "null") + "}\n}\n"


def strength_fixture():
    source = READER.with_name("ZigZagElliotM5ObservationHistoryData.mqh").read_text(encoding="utf-8-sig")
    return "".join(struct_fixture(source, name) for name in (
        "M5ObservationHistoryStrengthPeriod", "M5ObservationHistoryStrength",
    ))


def detail_context_fixture():
    source = READER.with_name("M5ObservationReadData.mqh").read_text(encoding="utf-8-sig")
    body = re.search(r"struct M5ObservationDetailContext \{([^}]+)\};", source)[1]
    fields = re.sub(r"^    (?=(?:long|string) )", "    public ", body.replace("datetime", "long"), flags=re.M)
    return "struct M5ObservationDetailContext {" + fields + "}\n"


def projection_fixture():
    source = READER.read_text(encoding="utf-8-sig")
    return "public " + re.search(r"enum M5ObservationReadMode \{[^}]+\}", source)[0] + "\n"


def qualify_projection(source):
    return re.sub(r"\b(observation(?:Detail|Marker|Hourly)Rows)\b", r"M5ObservationReadMode.\1", source)


def record_types_fixture():
    plan = READER.with_name("M5ObservationReadPlan.mqh").read_text(encoding="utf-8-sig")
    interval = re.search(r"struct M5ObservationReadInterval \{[^}]+\}", plan)[0]
    return projection_fixture() + "public " + detail_context_fixture() + "public " + interval.replace("datetime ", "public long ") + "\n"


def observation_columns():
    source = READER.with_name("M5ObservationColumn.mqh").read_text(encoding="utf-8-sig")
    return {name: int(value) for name, value in re.findall(r"(M5_OBS_COL_\w+)\s*=\s*(\d+)", source)}


def resolve_observation_columns(source):
    columns = observation_columns()
    return re.sub(r"\bM5_OBS_COL_\w+\b", lambda match: str(columns[match[0]]), source)


def reader_value_methods(extra_names=()):
    """Keep validation branches; adapt references and stub only the MT5 column API."""
    source = READER.with_name("M5ObservationFrameReader.mqh").read_text(encoding="utf-8-sig")
    columns = READER.with_name("M5ObservationColumnReader.mqh").read_text(encoding="utf-8-sig")
    columns += (READER.parents[1] / "Core/SqliteColumnReader.mqh").read_text(encoding="utf-8-sig")
    source = resolve_observation_columns(source).replace("M5ObservationColumnReader::", "") + columns
    names = ("readFrameDetails", "readOptionalFlag", "readOptionalInteger", "readOptionalSignedInteger", "readOptionalDouble",
             "readFlag", "readLongValue", "readIntValue", "readDoubleValue", "readOptionalTime", "readTimeValue") + extra_names
    references = {"DatabaseColumnLong": [2], "DatabaseColumnDouble": [2], "DatabaseColumnText": [2]}
    signatures = {}
    for name in names:
        parameters = re.search(r"bool " + name + r"\(([^)]*)\)", source)[1].split(",")
        references[name] = [index for index, value in enumerate(parameters)
                            if re.search(r"\b(int|bool|string|datetime|double|long)\s*&", value)]
        signatures[name] = re.sub(r"\bconst\s+", "", ",".join(parameters))
        signatures[name] = re.sub(r"\b(int|bool|string|datetime|double|long)\s*&\s*(\w+)",
                                  r"ref \1 \2", signatures[name]).replace("&", "")
    result = []
    for name in names:
        body = method(source, name)
        for called, indexes in references.items():
            def add_refs(match):
                args = match[1].split(",")
                return called + "(" + ",".join(("ref " if index in indexes else "") + value.strip()
                                                 for index, value in enumerate(args)) + ")"
            body = re.sub(r"\b" + called + r"\(([^()]*)\)", add_refs, body)
        adapted = "public bool " + name + "(" + signatures[name] + ") {" + body + "}"
        adapted = re.sub(r"\bdatetime\b", "long", adapted)
        result.append(adapted.replace("ENUM_DATABASE_FIELD_TYPE", "int"))
    return "\n".join(result)


@lru_cache(maxsize=8)
def production_queries(observation_columns, frame_columns, metrics_columns):
    from Panel.test_jpy_pip_conversion import projection_fixture
    source = READER.with_name("M5ObservationSqlBuilder.mqh").read_text(encoding="utf-8-sig")
    adapted = "using System; public class M5ObservationSqlBuilder {\n"
    adapted += "public static string IntegerToString(int value){return value.ToString();}\n"
    adapted += "public static int StringFind(string value,string part) { return value.IndexOf(part,StringComparison.Ordinal); }\n"
    adapted += "public static int StringSplit(string value,char separator,out string[] result) { result=value.Split(separator);return result.Length; }\n"
    adapted += extracted_methods(source, ("hasColumns", "captureExpression", "metricsCountExpression", "indexedMarkerSource", "buildRunSql", "buildRecordRows", "orderRecords", "buildRecordsSql", "buildSymbolSql"))
    adapted += "\n}" + projection_fixture()
    for name, methods in (("M5ObservationProjection", ("selectColumns", "optionalColumn", "detailColumns")),
                          ("M5ObservationHourlySql", ("ranked", "joinFrames")),
                          ("M5ObservationSymbolSql", ("buildSymbolSql",))):
        unit = READER.with_name(name + ".mqh").read_text(encoding="utf-8-sig")
        adapted += "public class " + name + "{\n"
        adapted += extracted_methods(unit, methods).replace("StringFind(", "M5ObservationSqlBuilder.StringFind(")
        adapted += "}\n"
    script = (
        "$inputData = Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot 'input.json') | ConvertFrom-Json\n"
        "$navigation = @{}; foreach ($seconds in 300,900,3600,14400,86400) { "
        "  $rows = [M5ObservationSqlBuilder]::buildRecordRows(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $true, $false, $true, $seconds); "
        "  $navigation[$seconds.ToString()] = [M5ObservationSqlBuilder]::orderRecords($rows) }; "
        "@{ run = [M5ObservationSqlBuilder]::buildRunSql($inputData.metrics, $false); "
        "indexedRun = [M5ObservationSqlBuilder]::buildRunSql($inputData.metrics, $true); "
        "records = [M5ObservationSqlBuilder]::buildRecordsSql(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $false); "
        "hourly = [M5ObservationSqlBuilder]::buildRecordsSql(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $true, $true); "
        "symbolRows = [M5ObservationSqlBuilder]::buildSymbolSql([M5ObservationSqlBuilder]::buildRecordRows(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $true, $true)); "
        "markers = [M5ObservationSqlBuilder]::buildRecordsSql(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $true); "
        "indexedMarkers = [M5ObservationSqlBuilder]::buildRecordsSql(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $true, $false, $true); "
        "indexedDetail = [M5ObservationSqlBuilder]::buildRecordsSql(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $false, $false, $true); "
        "navigation = $navigation; "
        "indexedHourly = [M5ObservationSqlBuilder]::buildRecordsSql(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $true, $true, $true); "
        "indexedSymbolRows = [M5ObservationSqlBuilder]::buildSymbolSql([M5ObservationSqlBuilder]::buildRecordRows(',run_uid,', $inputData.observations, $inputData.frames, $inputData.metrics, $true, $true, $true)) } | ConvertTo-Json -Compress\n"
    )
    return json.loads(run_csharp(adapted, script, dict(observations=observation_columns, frames=frame_columns, metrics=metrics_columns)))


class M5ObservationHistorySqlTests(unittest.TestCase):
    def setUp(self):
        self.database = create_database()
        self.addCleanup(self.database.close)
        add_run(self.database)

    def queries(self):
        return production_queries(*(column_names(self.database, table) for table in (OBS, FRAMES, METRICS)))

    def resolve_run(self, requested=0, symbol="EURUSD", mode="LIVE", server="Fixture-Server", known=BASE_TIME + 10000):
        params = (symbol, mode, server, requested, known)
        queries = self.queries()
        row = self.database.execute(queries["run"], params).fetchone()
        if self.has_run_index():
            self.assertEqual(self.database.execute(queries["indexedRun"], params).fetchone(), row)
        return row[0] if row else None

    def has_run_index(self):
        source = method(READER.read_text(encoding="utf-8-sig"), "hasRunIndex")
        sql = "".join(re.findall(r'"([^"]+)"', source))
        return self.database.execute(sql).fetchone() is not None

    def test_navigation_keeps_openings_identity_and_single_detail(self):
        db = self.database
        db.execute(f"CREATE INDEX IF NOT EXISTS idx_zigzag_elliot_observations_mode_symbol_bar "
                   f"ON {OBS}(source_mode,symbol_name,anchor_time_frame,anchor_bar_time)")
        start = BASE_TIME // 86400 * 86400
        add_run(db, 2, analysis_input_hash="hash-1")
        for offset in (0, 300, 900, 14700, 86400):
            add_observation(db, bar=start + offset, capture=start + offset + 10)
        add_observation(db, run=2, bar=start + 14400, capture=start + 90000)
        add_observation(db, run=2, bar=start + 3600, capture=start + 3610)
        params = (2, "EURUSD", "LIVE", "Fixture-Server", start, start + 172800, start + 87000)
        queries = self.queries()
        old = [tuple(row) for row in db.execute(queries["markers"], params)]
        for seconds in (300, 900, 3600, 14400, 86400):
            sql = queries["navigation"][str(seconds)]
            self.assertNotIn(FRAMES, sql)
            rows = [tuple(row) for row in db.execute(sql, params)]
            expected = [r for r in old[::7] if r[2] % seconds == 0]
            self.assertEqual([r[:6] + r[19:24] + r[25:] for r in rows],
                             [r[:6] + r[19:24] + r[25:] for r in expected])
            self.assertTrue(all(len(r) == 27 and r[6:19] == (None,) * 13 and r[24] is None for r in rows))
            self.assertEqual(rows[0][1], 1)
            self.assertNotIn(start + 14400, [r[2] for r in rows])
        selected = params[:4] + (start + 3600, start + 3601, params[-1])
        detail = [tuple(r) for r in db.execute(queries["indexedDetail"], selected)]
        self.assertEqual(detail, [tuple(r) for r in db.execute(queries["records"], selected)])
        self.assertEqual(len(detail), 7)
        self.assertEqual({r[1] for r in detail}, {2})

    def test_marker_index_preserves_rows_including_invalid_frames_and_falls_back(self):
        source = method(READER.read_text(encoding="utf-8-sig"), "hasSymbolBarIndex")
        check = "".join(re.findall(r'"([^"]+)"', source))
        index = "idx_zigzag_elliot_observations_mode_symbol_bar"
        columns = "source_mode,symbol_name,anchor_time_frame,anchor_bar_time"
        db = self.database
        db.execute(f"CREATE INDEX IF NOT EXISTS {index} ON {OBS}({columns})")
        self.assertIsNotNone(db.execute(check).fetchone())
        start = BASE_TIME // 3600 * 3600
        for slot in range(36):
            bar = start + slot * 300
            add_observation(db, symbol="USDJPY", bar=bar)
            identifier = add_observation(db, bar=bar)
            if slot in (2, 14, 16):
                db.execute(f"UPDATE {OBS} SET anchor_time_frame=? WHERE id=?", (1 if slot == 2 else 15, identifier))
        params = (1, "EURUSD", "LIVE", "Fixture-Server", start, start + 10800, start + 9000)
        queries = self.queries()
        for base, indexed in (("markers", "indexedMarkers"), ("hourly", "indexedHourly"),
                              ("symbolRows", "indexedSymbolRows")):
            expected = [tuple(r) for r in db.execute(queries[base], params)]
            actual = [tuple(r) for r in db.execute(queries[indexed], params)]
            self.assertEqual(expected, actual)
            self.assertTrue({1, 5, 15}.issubset({r[19] for r in actual}))
            plan = list(db.execute("EXPLAIN QUERY PLAN " + queries[indexed], params))
            self.assertTrue(any(index in r[3] and "anchor_bar_time>?" in r[3] for r in plan))
        db.execute(f"DROP INDEX {index}")
        self.assertIsNone(db.execute(check).fetchone())
        for layout in ("(source_mode,symbol_name,anchor_bar_time,anchor_time_frame)",
                       f"({columns}) WHERE anchor_time_frame=5"):
            db.execute(f"CREATE INDEX {index} ON {OBS}{layout}")
            self.assertIsNone(db.execute(check).fetchone())
            db.execute(f"DROP INDEX {index}")
        self.assertEqual(expected, [tuple(r) for r in db.execute(queries["symbolRows"], params)])

    def test_hourly_projection_keeps_m5_parents_and_opening_frames(self):
        self.allow_legacy_overlaps()
        start = BASE_TIME // 3600 * 3600
        for slot in range(48):
            if slot in (10, 22, 23):
                continue
            bar = start + slot * 300
            capture = None
            if slot in (1, 2):
                capture = start + 3550
            if slot == 3:
                capture = start + 30000
            add_observation(self.database, bar=bar, capture=capture)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        add_observation(self.database, run=2, bar=start+12*300, capture=start+7100)
        params = (2, "EURUSD", "LIVE", "Fixture-Server", start, start + 14400, start + 14399)
        queries = self.queries()
        original = list(self.database.execute(queries["markers"], params))
        compact = list(self.database.execute(queries["hourly"], params))
        combined = list(self.database.execute(queries["symbolRows"], params))
        self.assertTrue(combined[0][-1])
        self.assertEqual(sorted(tuple(row) for row in compact), sorted(tuple(row[:-1]) for row in combined[1:]))
        def parents(rows):
            return {row[0]: tuple(row[:6])+tuple(row[19:24])+tuple(row[25:]) for row in rows}
        self.assertEqual(parents(original), parents(compact))
        self.assertEqual(len(parents(compact)), 44)
        selected = {start, start+3600}
        def kept(row):
            return row[2] in selected or row[2] >= start+7200
        expected = sorted(tuple(row) for row in original if kept(row))
        actual = sorted(tuple(row) for row in compact if row[6] is not None)
        self.assertEqual(expected, actual)
        self.assertLess(len(compact), len(original))

    def test_hourly_stamp_and_parent_order_match_before_and_after_skipping_inner_sort(self):
        start = BASE_TIME // 3600 * 3600
        for slot in reversed(range(48)):
            # A displaced slot preserves its entire hour; tied captures cannot move the opening slot.
            bar = start + slot * 300 + int(slot == 13)
            add_observation(self.database, bar=bar, capture=start + 3500 if slot < 12 else None)
        params = (1, "EURUSD", "LIVE", "Fixture-Server", start, start + 14400, start + 14399)
        queries = self.queries()
        order = "ORDER BY s.anchor_bar_time,s.id"
        self.assertTrue(queries["hourly"].endswith(order))
        rows = queries["hourly"][:-len(order)]
        self.assertIn(rows, queries["symbolRows"])
        self.assertNotIn(order, queries["symbolRows"])
        ordered = queries["symbolRows"].replace(rows, queries["hourly"])
        before = self.database.execute(ordered, params).fetchall()
        after = self.database.execute(queries["symbolRows"], params).fetchall()
        self.assertTrue(after[0][-1])
        self.assertEqual(before[0], after[0])
        self.assertEqual(sorted(map(tuple, before[1:])), sorted(map(tuple, after[1:])))
        keys = [(row[2], row[0]) for row in after[1:]]
        self.assertEqual(keys, sorted(keys))
        detailed = {row[2] for row in after[1:] if row[6] is not None}
        bars = {start + slot * 300 + int(slot == 13) for slot in range(12, 48)}
        self.assertEqual(detailed, bars | {start})

    def test_symbol_comparison_includes_frames_metrics_and_deletes(self):
        add_observation(self.database, capture=BASE_TIME+2)
        statement = self.queries()["symbolRows"]
        params = (1, "EURUSD", "LIVE", "Fixture-Server", BASE_TIME, BASE_TIME + 900, BASE_TIME + 900)
        def stamp():
            rows = self.database.execute(statement, params).fetchall()
            self.assertIsNone(rows[0][2])
            expected = self.database.execute(self.queries()["hourly"], params)
            self.assertEqual(sorted(tuple(row) for row in expected), sorted(tuple(row[:-1]) for row in rows[1:]))
            return rows[0][-1]
        before = stamp()
        self.assertTrue(before)
        add_observation(self.database, symbol="USDJPY")
        self.assertEqual(before, stamp())
        self.database.execute(f"UPDATE {FRAMES} SET latest_point_rate=latest_point_rate+0.001 WHERE observation_id=1")
        self.assertNotEqual(before, stamp())
        changed = stamp()
        self.database.execute(f"UPDATE {METRICS} SET capture_market_time=capture_market_time+1 WHERE observation_id=1")
        self.assertNotEqual(changed, stamp())
        changed = stamp()
        self.database.execute(f"DELETE FROM {FRAMES} WHERE observation_id=1")
        self.assertNotEqual(changed, stamp())

    def test_run_index_plan_and_legacy_fallback(self):
        index = "idx_zigzag_elliot_observations_run_id"
        add_observation(self.database)
        self.assertTrue(self.has_run_index())
        queries = self.queries()
        self.assertEqual(queries["indexedRun"].replace(f"INDEXED BY {index} ", ""), queries["run"])
        plan = self.database.execute("EXPLAIN QUERY PLAN " + queries["indexedRun"],
                                     ("EURUSD", "LIVE", "Fixture-Server", 0, BASE_TIME)).fetchall()
        self.assertTrue(any(index in row[3] and "SEARCH" in row[3] for row in plan))
        for definition in (None, "(symbol_name,run_id)", "(run_id) WHERE run_id>0"):
            self.database.execute(f"DROP INDEX IF EXISTS {index}")
            if definition:
                self.database.execute(f"CREATE INDEX {index} ON {OBS}{definition}")
            self.assertFalse(self.has_run_index())
            self.assertEqual(self.resolve_run(), 1)
        self.database.execute(f"DROP INDEX {index}")
        self.database.execute(f"CREATE INDEX {index} ON {OBS}(run_id)")
        self.assertTrue(self.has_run_index())
        self.assertEqual(self.resolve_run(), 1)

    def rows(self, run=1, start=BASE_TIME, end=BASE_TIME + 300, known=BASE_TIME + 10000,
             symbol="EURUSD", mode="LIVE", server="Fixture-Server"):
        return self.database.execute(self.queries()["records"], (run, symbol, mode, server, start, end, known)).fetchall()

    def test_projection_columns_match_saved_identity_and_detail_offsets(self):
        columns = observation_columns()
        queries = self.queries()
        for query, prefix, size in (("markers", "MARKER", 27), ("records", "DETAIL", 58)):
            cursor = self.database.execute(queries[query], (1, "EURUSD", "LIVE", "Fixture-Server",
                                                            BASE_TIME, BASE_TIME + 300, BASE_TIME + 10000))
            self.assertEqual(len(cursor.description), size)
            self.assertEqual(columns[f"M5_OBS_COL_{prefix}_HASH"], size - 2)
            self.assertEqual(columns[f"M5_OBS_COL_{prefix}_RUN_UID"], size - 1)
            self.assertEqual(cursor.description[-1][0], "original_run_uid")
        self.assertEqual(columns["M5_OBS_COL_JPY_START"], 38)
        self.assertEqual(columns["M5_OBS_COL_PARENT_STATUS"], 44)
        self.assertEqual(columns["M5_OBS_COL_PARENT_END_RATE"], 55)

    def test_markers_and_one_bar_details_share_run_cutoff_and_identity(self):
        self.allow_legacy_overlaps()
        add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        add_observation(self.database, run=2, capture=BASE_TIME + 10)
        add_observation(self.database, run=2, bar=BASE_TIME + 300)
        queries = self.queries()
        for known, preferred in ((BASE_TIME + 9, 1), (BASE_TIME + 10, 2), (BASE_TIME + 600, 2)):
            params = (2, "EURUSD", "LIVE", "Fixture-Server", BASE_TIME, BASE_TIME + 600, known)
            markers = self.database.execute(queries["markers"], params).fetchall()
            full = self.database.execute(queries["records"], params).fetchall()
            self.assertEqual(markers[0][1], preferred)
            self.assertEqual(len(markers[0]), 27)
            self.assertEqual(sorted(map(tuple, markers)), sorted(row[:25] + row[56:] for row in full))
            for bar in {row[2] for row in markers}:
                detail = self.database.execute(queries["records"], params[:4] + (bar, bar + 1, known)).fetchall()
                self.assertEqual(sorted(map(tuple, detail)), sorted(tuple(row) for row in full if row[2] == bar))

    def test_parent_order_and_duplicate_checks_survive_unordered_children(self):
        self.allow_legacy_overlaps()
        later = add_observation(self.database, bar=BASE_TIME + 300)
        add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        first = add_observation(self.database, run=2)
        second = add_observation(self.database, run=2)
        self.database.execute(f"CREATE INDEX reverse_frames ON {FRAMES}(observation_id, time_frame_order DESC)")
        rows = self.rows(run=2, end=BASE_TIME + 600)
        self.assertEqual([row[0] for row in rows], [first] * 7 + [second] * 7 + [later] * 7)
        for start in range(0, 21, 7):
            self.assertEqual({row[8]: row[7] for row in rows[start:start + 7]}, dict(enumerate(FRAME_IDS)))

    def test_seven_saved_frames_keep_wave_direction_separate_from_analysis(self):
        identifier = add_observation(self.database, capture=BASE_TIME + 2)
        # As in readFrame, the stored order determines the slot within an observation.
        rows = sorted(self.rows(), key=lambda row: row[8])
        self.assertEqual(len(rows), 7)
        self.assertEqual({row[0] for row in rows}, {identifier})
        self.assertEqual([row[7] for row in rows], list(FRAME_IDS))
        self.assertEqual([row[8] for row in rows], list(range(7)))
        self.assertEqual(tuple(rows[-1][9:19]), ("3", 1, "i", "1", 0, 1, 1, 0, BASE_TIME - 300, 1.23456))
        self.assertEqual(rows[0][2:5], (BASE_TIME, BASE_TIME + 7 * 3600, BASE_TIME + 2))
        self.assertEqual(rows[0][56], f"snapshot-1-{BASE_TIME}-EURUSD")
        self.assertEqual(rows[0][57], "history-1")

    def test_jpy_conversion_is_shared_by_all_frames_and_legacy_rows_stay_missing(self):
        from Panel.test_jpy_pip_conversion import migration_columns
        add_observation(self.database, capture=BASE_TIME + 2)
        self.assertTrue(all(tuple(row[38:44]) == (None,) * 6 for row in self.rows()))
        for name, kind in migration_columns():
            self.database.execute(f"ALTER TABLE {OBS} ADD COLUMN {name} {kind}")
        self.assertTrue(all(tuple(row[38:44]) == (None,) * 6 for row in self.rows()))
        self.database.execute(f"UPDATE {OBS} SET jpy_conversion_status='DIRECT_BID',jpy_conversion_rate=150,"
                              "jpy_conversion_pip_size=0.0001,jpy_conversion_rate_time=?,"
                              "jpy_conversion_captured_time=?,jpy_conversion_symbol='USDJPY'",
                              (BASE_TIME + 1, BASE_TIME + 2))
        expected = ("DIRECT_BID", 150.0, 0.0001, BASE_TIME + 1, BASE_TIME + 2, "USDJPY")
        self.assertEqual(len(self.rows()), 7)
        self.assertTrue(all(tuple(row[38:44]) == expected for row in self.rows()))

    def test_latest_run_is_not_selected_from_visible_period(self):
        add_observation(self.database)
        add_run(self.database, 2)
        add_observation(self.database, run=2, bar=BASE_TIME + 300)
        self.assertEqual(self.resolve_run(), 2)
        self.assertEqual(self.rows(run=2), [])
        self.assertEqual(self.resolve_run(requested=1), 1)
        self.assertEqual(len(self.rows(run=1)), 7)

    def allow_legacy_overlaps(self):
        # Current writer schemas deduplicate the same profile/M5 across Runs.
        # Relax only this disposable fixture to exercise defensive selection
        # when imported/legacy databases contain overlapping Run observations.
        self.database.commit()
        self.database.execute("PRAGMA foreign_keys=OFF")
        schema = self.database.execute("SELECT sql FROM sqlite_master WHERE name=?", (OBS,)).fetchone()[0]
        schema, removed = re.subn(r",\s*UNIQUE\([^)]*\)", "", schema, flags=re.I)
        self.assertEqual(removed, 1)
        self.database.execute(schema.replace(OBS, "legacy_observations", 1))
        self.database.execute(f"INSERT INTO legacy_observations SELECT * FROM {OBS}")
        self.database.execute(f"DROP TABLE {OBS}")
        self.database.execute(f"ALTER TABLE legacy_observations RENAME TO {OBS}")
        self.database.commit()
        self.database.execute("PRAGMA foreign_keys=ON")

    def test_current_schema_deduplicates_across_runs_and_history_fills_gap(self):
        previous = add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        with self.assertRaises(sqlite3.IntegrityError):
            add_observation(self.database, run=2)
        target = add_observation(self.database, run=2, bar=BASE_TIME + 300)
        rows = self.rows(run=2, end=BASE_TIME + 600)
        self.assertEqual({(row[0], row[1]) for row in rows}, {(previous, 1), (target, 2)})
        self.assertEqual(len(rows), 14)

    def test_matching_previous_runs_fill_only_exact_missing_times(self):
        self.allow_legacy_overlaps()
        oldest = add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        newer = add_observation(self.database, run=2)
        add_run(self.database, 3, analysis_input_hash="hash-1")
        current = add_observation(self.database, run=3, bar=BASE_TIME + 300)
        self.assertEqual(self.resolve_run(), 3)
        rows = self.rows(run=3, end=BASE_TIME + 900)
        self.assertEqual({row[0] for row in rows}, {newer, current})
        self.assertNotIn(oldest, {row[0] for row in rows})
        self.assertEqual({(row[1], row[2]) for row in rows}, {(2, BASE_TIME), (3, BASE_TIME + 300)})
        self.assertEqual(len(rows), 14)
        self.assertEqual(self.rows(run=3, start=BASE_TIME + 600, end=BASE_TIME + 900), [])
        # A later capture in the target Run replaces the supplemented record.
        replacement = add_observation(self.database, run=3)
        self.assertEqual({row[0] for row in self.rows(run=3)}, {replacement})

    def test_explicit_run_can_fill_from_older_runs_but_never_newer_runs(self):
        self.allow_legacy_overlaps()
        previous = add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        add_observation(self.database, run=2, bar=BASE_TIME + 300)
        add_run(self.database, 3, analysis_input_hash="hash-1")
        add_observation(self.database, run=3)
        add_observation(self.database, run=3, bar=BASE_TIME + 600)
        self.assertEqual(self.resolve_run(requested=2), 2)
        self.assertEqual({row[0] for row in self.rows(run=2)}, {previous})
        self.assertEqual(self.rows(run=2, start=BASE_TIME + 600, end=BASE_TIME + 900), [])

    def test_fallback_excludes_incompatible_run_metadata_even_with_same_hash(self):
        self.allow_legacy_overlaps()
        previous = add_observation(self.database)
        incompatible = (
            dict(analysis_input_hash="different"), dict(analysis_version="OTHER"),
            dict(analysis_input_text="M5_OBSERVATION_PROFILE_V1|different"),
            dict(source_mode="TESTER"), dict(source_server="Other-Server"),
            dict(schema_version=2), dict(strategy="OTHER"), dict(strategy_version="OTHER"),
        )
        for identifier, changes in enumerate(incompatible, 2):
            add_run(self.database, identifier, **(dict(analysis_input_hash="hash-1") | changes))
            add_observation(self.database, run=identifier)
        add_run(self.database, 20, analysis_input_hash="hash-1")
        add_observation(self.database, run=20, bar=BASE_TIME + 300)
        self.assertEqual({row[0] for row in self.rows(run=20)}, {previous})
        self.assertEqual({row[1] for row in self.rows(run=20)}, {1})

    def test_fallback_excludes_other_symbols_and_observation_sources(self):
        previous = add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        add_observation(self.database, run=2, symbol="USDJPY")
        add_run(self.database, 3, analysis_input_hash="hash-1")
        add_observation(self.database, run=3, source_mode="TESTER")
        add_run(self.database, 4, analysis_input_hash="hash-1")
        add_observation(self.database, run=4, source_server="Other-Server")
        add_run(self.database, 5, analysis_input_hash="hash-1")
        add_observation(self.database, run=5, bar=BASE_TIME + 300)
        self.assertEqual({row[0] for row in self.rows(run=5)}, {previous})

    def test_fallback_obeys_known_capture_time_before_choosing_latest_run(self):
        self.allow_legacy_overlaps()
        previous = add_observation(self.database, capture=BASE_TIME + 1)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        later = add_observation(self.database, run=2, capture=BASE_TIME + 20)
        add_run(self.database, 3, analysis_input_hash="hash-1")
        add_observation(self.database, run=3, bar=BASE_TIME - 300)
        self.assertEqual(self.rows(run=3, known=BASE_TIME), [])
        self.assertEqual({row[0] for row in self.rows(run=3, known=BASE_TIME + 19)}, {previous})
        self.assertEqual({row[0] for row in self.rows(run=3, known=BASE_TIME + 20)}, {later})

    def test_target_partial_observation_is_not_mixed_with_older_frames(self):
        self.allow_legacy_overlaps()
        add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        target = add_observation(self.database, run=2)
        self.database.execute(f"DELETE FROM {FRAMES} WHERE observation_id=? AND time_frame=15", (target,))
        rows = self.rows(run=2)
        self.assertEqual(len(rows), 6)
        self.assertEqual({row[0] for row in rows}, {target})
        self.assertNotIn(15, {row[7] for row in rows})

    def test_duplicate_records_in_winning_run_remain_visible_for_validation(self):
        self.allow_legacy_overlaps()
        first = add_observation(self.database)
        second = add_observation(self.database)
        add_run(self.database, 2, analysis_input_hash="hash-1")
        add_observation(self.database, run=2, bar=BASE_TIME + 300)
        rows = self.rows(run=2)
        self.assertEqual({row[0] for row in rows}, {first, second})
        self.assertEqual(len(rows), 14)

    def test_display_refresh_follows_restarted_collector_only_for_automatic_run(self):
        # Bind the actual controller call argument, so querying Run0 directly
        # cannot hide a regression that passes the previously resolved Run.
        source = DISPLAY.read_text(encoding="utf-8-sig")
        self.assertIn("this.loadObservations(true, false, bar)", code_only(method(source, "onBarClick")))
        self.assertIn("this.loadObservations(fromViewChanged, fromRestoreMarkers, 0)", code_only(method(source, "update")))
        self.assertIn("this.readObservations(", code_only(method(source, "loadObservations")))
        self.assertNotIn("this.loadObservations(", code_only(method(source, "maintainSelection")))
        loader = (DISPLAY.parents[1] / "Read/M5ObservationDataLoader.mqh").read_text(encoding="utf-8-sig")
        display_read = DISPLAY.with_name("M5ObservationDisplayRead.mqh").read_text(encoding="utf-8-sig")
        request = method(display_read, "readObservations")
        self.assertIn("M5ObservationDataLoader::read(fromSource,", request)
        body = method(loader, "read")
        self.assertIn("prepareReadRequest(fromSource, fromState, fromRefresh, request);", body)
        prepare = method(loader, "prepareReadRequest")
        self.assertIn("fromRequest.requestedRunId = fromSource.runId;", prepare)
        self.assertIn("fromRequest.cachedRunId = fromState.getResolvedRunId();", prepare)
        self.assertIn("readRecords(fromReader, fromTiming, request, result, fromSaved, fromError)", body)
        self.assertIn("fromReader.readRecords(fromRequest, fromResult, fromSaved, fromError)", method(loader, "readRecords"))
        self.assertLess(body.index("fromReader.getDataVersion()"), body.index("checkCacheReuse("))
        self.assertLess(body.index("checkCacheReuse("), body.index("prepareReadRequest("))
        read_source = (DISPLAY.parents[1] / "Read/M5ObservationReadSource.mqh").read_text(encoding="utf-8-sig")
        for name in ("loadObservations", "updateSavedCorrection"):
            self.assertIn("this.prepareReadSource(source);", code_only(method(source, name)))
        self.assertIn("fromSource.prepare(this.config, this.marketContext.symbolName, this.sourceMode, this.sourceServer);",
                      code_only(method(display_read, "prepareReadSource")))
        assignment = re.search(r"this\.runId\s*=\s*([^;]+);", code_only(method(read_source, "prepare")))
        self.assertIsNotNone(assignment)
        requested_path = assignment[1].strip().split(".")
        self.assertEqual(requested_path[0], "fromConfig")

        def refresh(configured, resolved):
            requested = {"m5ObservationDisplayRunId": configured, "resolvedRunId": resolved}
            for field in requested_path[1:]:
                requested = requested[field]
            return self.resolve_run(requested=requested)

        add_observation(self.database)
        selected = {configured: refresh(configured, configured) for configured in (0, 1)}
        self.assertEqual(selected, {0: 1, 1: 1})

        # A restarted collector may not have saved its first observation yet;
        # another strategy's newer Run must not displace a compatible Run.
        add_run(self.database, 2)
        add_run(self.database, 3, strategy="MTF_3in3")
        add_observation(self.database, run=3, bar=BASE_TIME + 300)
        selected = {configured: refresh(configured, resolved)
                    for configured, resolved in selected.items()}
        self.assertEqual(selected, {0: 1, 1: 1})

        identifier = add_observation(self.database, run=2, bar=BASE_TIME + 300)
        selected = {configured: refresh(configured, resolved)
                    for configured, resolved in selected.items()}
        self.assertEqual(selected, {0: 2, 1: 1})
        automatic_rows = self.rows(run=selected[0], start=BASE_TIME + 300, end=BASE_TIME + 600)
        self.assertEqual(len(automatic_rows), 7)
        self.assertEqual({row[0] for row in automatic_rows}, {identifier})
        self.assertEqual(self.rows(run=selected[1], start=BASE_TIME + 300, end=BASE_TIME + 600), [])
        self.assertEqual(len(self.rows(run=selected[1])), 7)

    def test_chart_detail_columns_preserve_saved_values(self):
        migrate(self.database)
        add_observation(self.database)
        values = (0, 1, 1, 3, 1.375, 2, 3, -12.5, 61.8, 161.8, BASE_TIME + 24900)
        self.database.execute(
            f"UPDATE {FRAMES} SET " + ",".join(name + "=?" for name in DETAIL_COLUMNS), values,
        )
        rows = self.rows()
        self.assertEqual(len(rows), 7)
        for row in rows:
            self.assertEqual(tuple(row[25:36]), values)
            self.assertEqual(tuple(row[13:15]), (0, 1))

    def test_chart_detail_zero_values_are_distinct_from_missing_values(self):
        migrate(self.database)
        add_observation(self.database)
        # Zero means NONE/no preceding subwave/a measured zero, not NULL.
        self.database.execute(
            f"UPDATE {FRAMES} SET latest_point_org_elliot_index=0,previous_motive_sub_elliot_index=0,"
            "latest_point_pips_diff=0,latest_point_fibonacci_percent=0,"
            "latest_point_fibonacci_expansion_percent=0",
        )
        row = self.rows()[0]
        self.assertEqual(tuple(row[25:35]), (0,) * 10)
        self.database.execute(
            f"UPDATE {FRAMES} SET latest_point_org_elliot_index=NULL,"
            "latest_point_pips_diff=NULL,latest_point_fibonacci_percent=NULL,"
            "latest_point_fibonacci_expansion_percent=NULL",
        )
        row = self.rows()[0]
        self.assertIsNone(row[30])
        self.assertEqual(tuple(row[32:35]), (None,) * 3)

    def test_gmma_query_preserves_negative_counts_zero_and_nullable_legacy_values(self):
        add_observation(self.database)
        self.database.execute(f"UPDATE {FRAMES} SET gmma_trend_count=-1,gmma_cross_count=0")
        rows = self.rows()
        self.assertEqual(len(rows), 7)
        for row in rows:
            self.assertEqual(tuple(row[36:38]), (-1, 0))
        self.database.execute(f"UPDATE {FRAMES} SET gmma_trend_count=12,gmma_cross_count=-5")
        self.assertEqual(tuple(self.rows()[0][36:38]), (12, -5))
        # Older imports may contain nullable GMMA columns even though current
        # writers require integers. Exercise the SELECT against that schema.
        self.database.commit()
        self.database.execute("PRAGMA foreign_keys=OFF")
        self.database.execute(f"CREATE TABLE nullable_copy AS SELECT * FROM {FRAMES}")
        self.database.execute(f"DROP TABLE {FRAMES}")
        self.database.execute(f"ALTER TABLE nullable_copy RENAME TO {FRAMES}")
        self.database.execute(f"UPDATE {FRAMES} SET gmma_trend_count=NULL,gmma_cross_count=NULL")
        self.assertEqual(tuple(self.rows()[0][36:38]), (None, None))

    def test_explicit_missing_run_never_falls_back(self):
        add_observation(self.database)
        self.assertIsNone(self.resolve_run(requested=999))
        self.assertEqual(self.rows(run=999), [])

    def test_run_selection_ignores_empty_future_or_incompatible_runs(self):
        add_observation(self.database)
        add_run(self.database, 2)
        add_run(self.database, 3)
        add_observation(self.database, run=3, bar=BASE_TIME + 300)
        add_run(self.database, 4, strategy="MTF_3in3")
        add_observation(self.database, run=4)
        add_run(self.database, 5, strategy_version="M5_OBSERVATION_ALL_V999")
        add_observation(self.database, run=5)
        add_run(self.database, 6, analysis_input_text="M5_OBSERVATION_PROFILE_V9|fixture")
        add_observation(self.database, run=6)
        add_run(self.database, 7, schema_version=2)
        add_observation(self.database, run=7)
        self.assertEqual(self.resolve_run(known=BASE_TIME), 1)
        self.assertEqual(self.resolve_run(known=BASE_TIME + 300), 3)

    def test_symbol_mode_and_server_are_exact_bound_parameters(self):
        symbol = "EUR'USD.m"
        add_observation(self.database, symbol=symbol)
        self.assertEqual(self.resolve_run(symbol=symbol), 1)
        self.assertEqual(len(self.rows(symbol=symbol)), 7)
        for overrides in (dict(symbol="EURUSD"), dict(symbol="EUR'USD"), dict(mode="TESTER"), dict(server="Other-Server")):
            with self.subTest(overrides=overrides):
                filters = dict(symbol=symbol) | overrides
                self.assertIsNone(self.resolve_run(**filters))
                self.assertEqual(self.rows(**filters), [])

    def test_capture_time_is_distinct_and_future_values_are_not_visible(self):
        add_observation(self.database, capture=BASE_TIME + 12)
        self.assertIsNone(self.resolve_run(known=BASE_TIME + 11))
        self.assertEqual(self.rows(known=BASE_TIME + 11), [])
        self.assertEqual(self.resolve_run(known=BASE_TIME + 12), 1)
        self.assertEqual(len(self.rows(known=BASE_TIME + 12)), 7)

    def test_half_open_range_and_known_bar_boundary(self):
        ids = [add_observation(self.database, bar=BASE_TIME + offset) for offset in (0, 300, 600)]
        self.assertEqual({row[0] for row in self.rows(end=BASE_TIME + 600)}, set(ids[:2]))
        self.assertEqual({row[0] for row in self.rows(start=BASE_TIME + 300, end=BASE_TIME + 900, known=BASE_TIME + 599)}, {ids[1]})

    def test_missing_metrics_or_metric_row_remains_unknown(self):
        add_observation(self.database)
        self.assertEqual(self.resolve_run(known=BASE_TIME), 1)
        self.assertIsNone(self.rows()[0][4])
        self.database.execute(f"DROP TABLE {METRICS}")
        self.assertEqual(self.resolve_run(known=BASE_TIME), 1)
        self.assertIsNone(self.rows()[0][4])

    def test_old_optional_columns_are_projected_as_null(self):
        add_observation(self.database)
        # Rebuild only these disposable fixtures to mimic old compatible readers.
        self.database.commit()
        self.database.execute("PRAGMA foreign_keys=OFF")
        self.database.execute(f"DROP INDEX IF EXISTS idx_zigzag_elliot_observations_anchor_jst_time")
        for table, omitted in ((OBS, {"anchor_jst_time", "anchor_jst_time_text"}),
                               (FRAMES, {"latest_point_org_elliot_label", "latest_point_is_added"}
                                | set(DETAIL_COLUMNS) | set(GMMA_COLUMNS))):
            names = [row[1] for row in self.database.execute(f"PRAGMA table_info({table})") if row[1] not in omitted]
            self.database.execute(f"CREATE TABLE old_copy AS SELECT {','.join(names)} FROM {table}")
            self.database.execute(f"DROP TABLE {table}")
            self.database.execute(f"ALTER TABLE old_copy RENAME TO {table}")
        rows = self.rows()
        self.assertEqual(len(rows), 7)
        self.assertIsNone(rows[0][3])
        self.assertIsNone(rows[0][12])
        self.assertIsNone(rows[0][16])
        self.assertEqual(tuple(rows[0][25:36]), (None,) * 11)
        self.assertEqual(tuple(rows[0][36:38]), (None, None))

    def test_missing_child_rows_preserve_parent_for_explicit_unrecorded_display(self):
        identifier = add_observation(self.database)
        self.database.execute(f"DELETE FROM {FRAMES} WHERE observation_id=? AND time_frame=15", (identifier,))
        rows = self.rows()
        self.assertEqual(len(rows), 6)
        self.assertEqual({row[0] for row in rows}, {identifier})
        self.database.execute(f"DELETE FROM {FRAMES}")
        rows = self.rows()
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0][0], identifier)
        self.assertIsNone(rows[0][6])

    def test_direct_restore_reserves_capacity_and_keeps_record_boundaries(self):
        source = READER.read_text(encoding="utf-8-sig")
        buffer_source = READER.with_name("M5ObservationRecordBuffer.mqh").read_text(encoding="utf-8-sig")
        buffer_methods = extracted_methods(buffer_source, (
            "begin", "getCount", "reserveNext", "accept", "needsTrim", "trim", "resizeRecords"))
        buffer_methods = re.sub(r"\b(ArraySize|ArrayResize|MathMin|IntegerToString)\(", r"owner.\1(", buffer_methods)
        frames = READER.with_name("M5ObservationFrameReader.mqh").read_text(encoding="utf-8-sig")
        query = READER.with_name("M5ObservationQuery.mqh").read_text(encoding="utf-8-sig")
        query_methods = extracted_methods(query.replace("getHandle() const", "getHandle()"), ("attach", "bindRange", "close", "getHandle"))
        query_methods = query_methods.replace("DatabaseBind(", "owner.DatabaseBind(").replace("DatabaseFinalize(", "owner.DatabaseFinalize(")
        records = READER.with_name("M5ObservationRecordReader.mqh").read_text(encoding="utf-8-sig")
        methods = extracted_methods(resolve_observation_columns(source + records + frames), ("loadRecords", "appendRow", "readFrame"))
        methods = qualify_projection(methods)
        methods = methods.replace("M5ObservationRecordReader.", "").replace("static bool appendRow(", "bool appendRow(")
        methods = methods.replace("M5ObservationFrameReader.", "").replace("static bool readFrame(", "bool readFrame(")
        methods = methods.replace("M5ObservationColumnReader.", "")
        methods = methods.replace("M5ObservationRecordBuffer buffer;", "var buffer=new M5ObservationRecordBuffer(this);")
        methods = methods.replace("readNext(request, hasRow,", "readNext(request, ref hasRow,")
        methods = methods.replace("DATABASE_FIELD_TYPE_null", "DATABASE_FIELD_TYPE_NULL")
        methods = re.sub(r"readLongValue\(fromRequest, (\d+), (\w+)\)", r"readLongValue(fromRequest, \1, ref \2)", methods)
        fixture = r'''
using System;
public class M5ObservationHistoryRecord {
    public long id,barTime;
    public Frame[] frames=new Frame[7];
    public class Frame { public bool hasData; public int timeFrame; }
    public void clear(){for(int i=0;i<7;i++)frames[i]=new Frame{timeFrame=10+i};}
}
''' + record_types_fixture() + r'''
public class AppendFixture {
    int sqlRows;
    public class M5ObservationQuery {
        public AppendFixture owner;
        int request=INVALID_HANDLE;
        QUERY_METHODS
    }
    bool failBind;
    int finalizations,bindings;
''' + observation_limit_fixture() + r'''
    const int DATABASE_FIELD_TYPE_NULL=0;
    public class M5ObservationRecordBuffer {
        AppendFixture owner;
        int count;
        public M5ObservationRecordBuffer(AppendFixture fixture){owner=fixture;}
''' + buffer_methods + r'''
    }
    M5ObservationRecordBuffer batch;
    int capacity,resizes,order=6;
    bool failAllocation,failTrim;
    const int INVALID_HANDLE=-1;
    class Cache {public string markerSql="markers",hourlySql="hourly",recordsSql="records";}
    Cache queryCache=new Cache();
    M5ObservationDetailContext context=new M5ObservationDetailContext{
        runId=1,symbol="USDJPY",mode="LIVE",server="server",knownTime=9999,analysisVersion="v",analysisHash="h"
    };
    M5ObservationReadInterval interval=new M5ObservationReadInterval{startTime=0,endTime=9000};
    int currentId,remaining;
    string lastSql;
    int prepare(string sql,string error){lastSql=sql;return 0;}
    bool DatabaseBind(int request,int column,object value){
        if(value.ToString()!=new[]{"1","USDJPY","LIVE","server","0","9000","9999"}[column])
            throw new Exception("range bind values");
        if(column!=bindings%7)throw new Exception("range bind order");
        bindings++;return !failBind;
    }
    void databaseError(string operation,string error){}
    void DatabaseFinalize(int request){finalizations++;}
    ulong GetMicrosecondCount(){return 0;}
    bool readNext(int request,ref bool hasRow,string error){
        hasRow=remaining>0;
        if(hasRow){currentId++;remaining--;}
        return true;
    }
    bool load(int size,bool markers=true){
        remaining=size;
        var query=new M5ObservationQuery{owner=this};
        int before=finalizations;
        var projection=M5ObservationReadMode.observationMarkerRows;
        if(!markers){projection=M5ObservationReadMode.observationDetailRows;}
        bool ok=loadRecords(query,context,interval,projection,rows,"",0);
        if(lastSql!=(markers?"markers":"records"))throw new Exception("projection");
        query.close();
        if(finalizations!=before+1||query.getHandle()!=INVALID_HANDLE)throw new Exception("statement lifetime");
        return ok;
    }
    M5ObservationHistoryRecord[] rows=new M5ObservationHistoryRecord[M5_OBSERVATION_MAX_SLOTS];
    int ArraySize(M5ObservationHistoryRecord[] values){return capacity;}
    int MathMin(int a,int b){return Math.Min(a,b);}
    string IntegerToString(int value){return value.ToString();}
    int ArrayResize(M5ObservationHistoryRecord[] values,int size){
        resizes++;
        if(failAllocation || (failTrim && size<capacity))return -1;
        for(int i=capacity;i<size;i++)values[i]=new M5ObservationHistoryRecord();
        return capacity=size;
    }
    int DatabaseColumnType(int id,int col){return order<0?0:1;}
    bool readLongValue(int id,int col,ref long value){
        value=col==0?(id==0?currentId:id):col==7?10+order:col==8?order:col==24 && order!=6?0:1;
        return true;
    }
    bool readParent(int id,long run,long known,string version,string hash,M5ObservationHistoryRecord row,string error,bool markersOnly){
        if(id==0)id=currentId;
        if(row.id!=id)throw new Exception("verified ID not carried over");
        row.barTime=id==3001?1:id;return id!=3000;
    }
    bool restoreFrame(int id,M5ObservationHistoryRecord.Frame frame,string error,bool markersOnly){frame.hasData=true;return true;}
    bool add(int id){return appendRow(id,1,9999,"v","h",rows,batch,"",true);}
    public string Run(){
        batch = new M5ObservationRecordBuffer(this);
        if(!add(1)||!add(2)||capacity!=2||add(2))throw new Exception("tail or duplicate frame");
        order=1;
        if(!add(2)||batch.getCount()!=2||!rows[1].frames[1].hasData||rows[0].frames[1].hasData)throw new Exception("frame ownership");
        foreach(int slot in new[]{5,0,4,3,2}){
            order=slot;
            if(!add(2)||batch.getCount()!=2)throw new Exception("unordered frame rejected");
        }
        foreach(var frame in rows[1].frames)if(!frame.hasData)throw new Exception("missing slot");
        order=-1;
        for(int i=3;i<=2000;i++){
            if(!add(i)||rows[i-1].id!=i||rows[i-1].frames[1].hasData)throw new Exception("missing child");
            if(i==1440 && resizes!=7)throw new Exception("reserve growth");
        }
        if(capacity!=2000||add(2001))throw new Exception("slot cap");
        failAllocation=true;capacity=0;batch.begin(rows);
        if(add(1))throw new Exception("allocation failure");
        failAllocation=false;
        if(!add(1)||add(3001))throw new Exception("duplicate bar");
        batch=new M5ObservationRecordBuffer(this);
        if(add(3000))throw new Exception("invalid parent");
        capacity=resizes=currentId=0;
        if(!load(0)||capacity!=0||resizes!=0)throw new Exception("empty range");
        if(!load(1440)||capacity!=1440||resizes!=8)throw new Exception("batch resize and trim");
        if(!load(3)||capacity!=1443||rows[1439].id!=1440||rows[1440].id!=1441||rows[1442].id!=1443)
            throw new Exception("append second range after trim");
        if(!load(0)||capacity!=1443)throw new Exception("empty second range");
        capacity=0;
        if(!load(1,false)||capacity!=1||rows[0].id!=1444)throw new Exception("one detail");
        failTrim=true;capacity=0;
        if(load(3))throw new Exception("trim failure");
        var hourly=new M5ObservationQuery{owner=this};remaining=0;
        if(!loadRecords(hourly,context,interval,M5ObservationReadMode.observationHourlyRows,rows,"",0) || lastSql!="hourly")
            throw new Exception("hourly projection");
        failBind=true;
        if(load(0))throw new Exception("bind failure");
        var query=new M5ObservationQuery{owner=this};
        query.attach(0);int before=finalizations;capacity=0;
        if(!loadRecords(query,context,interval,M5ObservationReadMode.observationHourlyRows,rows,"",0))
            throw new Exception("reuse already bound statement");
        query.close();
        if(finalizations!=before+1)throw new Exception("shared statement lifetime");
        return "PASS";
    }
''' + methods + "\n}"
        fixture = fixture.replace("QUERY_METHODS", query_methods)
        self.assertIn("PASS", run_csharp(fixture, "(New-Object AppendFixture).Run()"))

    def test_detail_rejects_replaced_observation_and_keeps_marker_context(self):
        source = READER.read_text(encoding="utf-8-sig")
        identity = READER.with_name("M5ObservationIdentity.mqh").read_text(encoding="utf-8-sig")
        methods = extracted_methods(source, ("loadDetail",)).replace(
            "M5ObservationHistoryRecord records[];", "M5ObservationHistoryRecord[] records;").replace(
            "records, error, elapsed)", "out records, error, elapsed)").replace(
            "fromDetail = records[0];", "fromDetail = records[0].copy();").replace(
            "M5ObservationHistoryRecord fromDetail", "ref M5ObservationHistoryRecord fromDetail")
        methods = qualify_projection(methods.replace("M5ObservationQuery query;", "var query=new object();"))
        fixture = r"""
using System;
public class M5ObservationHistoryRecord {
    public long id=9,runId=1,barTime=300,jstTime=25500,captureTime=302;
    public string runUid="original",snapshotHash="hash",correctionState="";
    public int correctionTimeFrame,strength;
    public M5ObservationHistoryRecord copy(){return (M5ObservationHistoryRecord)MemberwiseClone();}
}
public class M5ObservationIdentity {
""" + extracted_methods(identity, ("matches",)) + r"""
}
public class DetailFixture {
    object database=new object();
""" + record_types_fixture() + r"""
    M5ObservationDetailContext detailContext=new M5ObservationDetailContext {
        runId=2,knownTime=305,symbol="USDJPY",mode="LIVE",server="server",analysisVersion="v",analysisHash="h"
    };
    M5ObservationHistoryRecord[] rows={new M5ObservationHistoryRecord()};
    int ArraySize(M5ObservationHistoryRecord[] values){return values.Length;}
    bool loadRecords(object query,M5ObservationDetailContext ctx,M5ObservationReadInterval interval,
            M5ObservationReadMode projection,out M5ObservationHistoryRecord[] result,string error,ulong elapsed){
        result=rows;
        return projection==M5ObservationReadMode.observationDetailRows && interval.startTime==300 && interval.endTime==301
            && ctx.knownTime==305 && ctx.runId==2 && ctx.symbol=="USDJPY" && ctx.mode=="LIVE" && ctx.server=="server"
            && ctx.analysisVersion=="v" && ctx.analysisHash=="h";
    }
    public string Run(){
        var marker=new M5ObservationHistoryRecord{strength=7,correctionState="ok",correctionTimeFrame=15};
        var result=new M5ObservationHistoryRecord();
        if(!loadDetail(marker,ref result)||result.strength!=7||result.correctionState!="ok"||result.correctionTimeFrame!=15)
            throw new Exception("previous Run or marker context");
        foreach(var field in new[]{"id","runId","runUid","snapshotHash","barTime","jstTime","captureTime"}){
            rows[0]=new M5ObservationHistoryRecord();
            var member=rows[0].GetType().GetField(field);
            member.SetValue(rows[0],member.FieldType==typeof(string)?(object)"changed":0L);
            if(loadDetail(marker,ref result))throw new Exception("accepted changed "+field);
        }
        rows=new M5ObservationHistoryRecord[0];
        if(loadDetail(marker,ref result))throw new Exception("deleted marker");
        return "PASS";
    }
""" + methods + "\n}"
        self.assertIn("PASS", run_csharp(fixture, "(New-Object DetailFixture).Run()"))

    def test_query_cache_reuses_only_validated_schema_on_same_connection(self):
        source = READER.read_text(encoding="utf-8-sig")
        methods = extracted_methods(source, ("prepareQueries", "clearQueryCache", "close", "setNavigationSeconds"))
        cache = READER.with_name("M5ObservationQueryCache.mqh").read_text(encoding="utf-8-sig")
        operations = extracted_methods(cache.replace("fromVersion) const", "fromVersion)"), ("clear", "matches", "build"))
        operations = operations.replace("M5ObservationSqlBuilder.", "owner.")
        methods = methods.replace("ZeroMemory(this.detailContext);", "this.detailContext=new M5ObservationDetailContext();")
        methods = methods.replace("ZeroMemory(this.lastResult);", "this.lastResult=new M5ObservationReadResult();")
        methods = methods.replace("delete this.database;", "").replace(
            "inspectColumns(runColumns, observationColumns, frameColumns, metricsColumns,",
            "inspectColumns(ref runColumns, ref observationColumns, ref frameColumns, ref metricsColumns,")
        fixture = r'''
using System;
public class QueryCache {
    int navigationSeconds;
    long schema=1;
    struct M5ObservationReadResult { public bool reusedRange; }
    M5ObservationReadResult lastResult;
    object database=new object();
''' + detail_context_fixture() + r'''
    M5ObservationDetailContext detailContext;
    class Snapshot {
        public string symbolRows="old";
        public bool symbolCheckDisabled=true;
        public void clear(){SNAPSHOT_CLEAR}
    }
    Snapshot snapshot=new Snapshot();
    string lastReadSignature;
    class Cache {
        public QueryCache owner;
        public long querySchemaVersion;
        public string columnSignature,runSql,recordsSql,markerSql,hourlySql,symbolSql,insertedRangeSql;
        CACHE_OPERATIONS
    }
    Cache queryCache;
    public QueryCache(){queryCache=new Cache{owner=this};}
    int inspections,builds,symbolBuilds;
    bool valid=true;
    long readVersion(string sql){return schema;}
    bool inspectColumns(ref string runColumns,ref string parent,ref string frame,ref string metrics,string error){
        inspections++;runColumns="runs";parent="parent";frame="frame"+schema;metrics="metrics";
        return valid;
    }
    int indexChecks;
    bool hasRunIndex(){indexChecks++;return schema==2;}
    bool hasSymbolBarIndex(){return schema==2;}
    string buildRunSql(string metrics,bool indexed){builds++;return indexed?"indexed":metrics;}
    string buildRecordsSql(string runs,string parent,string frame,string metrics,bool markers,bool hourly=false,bool indexed=false){if(markers && indexed!=(schema==2))throw new Exception("marker index");builds++;return markers?"marker"+frame:frame;}
    string buildRecordRows(string runs,string parent,string frame,string metrics,bool markers,bool hourly,bool indexed,int seconds=0){
        if(seconds>0 && markers && !hourly)return "navigation"+seconds;
        if(!markers||!hourly||indexed!=(schema==2))throw new Exception("not hourly");
        return frame;
    }
    string orderRecords(string rows){return "hourly"+rows;}
    string buildSymbolSql(string rows){symbolBuilds++;return "stamp"+rows;}
    string buildInsertedRangeSql(){builds++;return "range";}
    public string Run(){
        if(!prepareQueries("")||!prepareQueries("")||inspections!=1||builds!=4||indexChecks!=1||queryCache.runSql!="metrics")throw new Exception("cache hit");
        if(symbolBuilds!=1||queryCache.symbolSql!="stampframe1")throw new Exception("repeated symbol SQL");
        schema=2;
        if(!prepareQueries("")||queryCache.recordsSql!="frame2"||queryCache.markerSql!="markerframe2"||queryCache.hourlySql!="hourlyframe2"||builds!=8||indexChecks!=2||queryCache.runSql!="indexed"||queryCache.columnSignature!="runs|parent|frame2|metrics")
            throw new Exception("schema changed");
        if(symbolBuilds!=2||queryCache.symbolSql!="stampframe2")throw new Exception("stale symbol SQL");
        detailContext.runId=17;detailContext.symbol="EURUSD";detailContext.server="test";detailContext.mode="LIVE";
        detailContext.knownTime=300;detailContext.analysisVersion="v";detailContext.analysisHash="hash";
        lastResult.reusedRange=true;close();
        if(queryCache.symbolSql!="")throw new Exception("retained symbol SQL");
        if(detailContext.server!=null||detailContext.mode!=null||detailContext.knownTime!=0
            ||detailContext.analysisVersion!=null||detailContext.analysisHash!=null)throw new Exception("stale detail context");
        if(snapshot.symbolRows!=""||snapshot.symbolCheckDisabled||lastResult.reusedRange||detailContext.runId!=0||detailContext.symbol!=null||!prepareQueries("")||inspections!=3||builds!=12)throw new Exception("same version after reopen");
        if(symbolBuilds!=3||queryCache.symbolSql!="stampframe2")throw new Exception("reopened symbol SQL");
        schema=3;valid=false;
        if(prepareQueries("")||queryCache.symbolSql!=""||queryCache.recordsSql!=""||queryCache.markerSql!=""||queryCache.runSql!=""||queryCache.insertedRangeSql!=""||lastReadSignature!="")
            throw new Exception("invalid schema");
        valid=true;
        if(!prepareQueries("")||builds!=16)throw new Exception("retry");
        schema=0;
        if(!prepareQueries("")||!prepareQueries("")||builds!=24)throw new Exception("unavailable schema");
        schema=2;setNavigationSeconds(14400);
        if(!prepareQueries("")||queryCache.markerSql!="hourlynavigation14400"||queryCache.hourlySql!=""||queryCache.symbolSql!="")throw new Exception("navigation only");
        close();
        if(!prepareQueries("")||queryCache.markerSql!="hourlynavigation14400")throw new Exception("navigation after reopen");
        setNavigationSeconds(0);
        if(!prepareQueries("")||queryCache.markerSql!="markerframe2")throw new Exception("marker restored");
        return "PASS";
    }
''' + methods + "\n}"
        snapshot = READER.with_name("M5ObservationSymbolSnapshot.mqh").read_text(encoding="utf-8-sig")
        fixture = fixture.replace("SNAPSHOT_CLEAR", method(snapshot, "clear")).replace("CACHE_OPERATIONS", operations)
        self.assertIn("PASS", run_csharp(fixture, "(New-Object QueryCache).Run()"))

    def test_reader_receives_extra_parent_for_explicit_limit_detection(self):
        for index in range(2002):
            add_observation(self.database, bar=BASE_TIME + index * 300)
        rows = self.rows(end=BASE_TIME + 2002 * 300, known=BASE_TIME + 2002 * 300)
        self.assertEqual(len({row[0] for row in rows}), 2001)
        self.assertEqual(len(rows), 2001 * 7)


DRAWER = ROOT / "Include/Mstng/Draw/Observation/DrawZigZagElliotM5Observations.mqh"
SAVED_ADAPTER = ROOT / "Include/Mstng/Draw/Panel/Adapter/ElliotPanelSavedAdapter.mqh"


def oscillator_adapter_fixture():
    source = SAVED_ADAPTER.with_name("ElliotPanelOscillatorAdapter.mqh").read_text(encoding="utf-8-sig")
    methods = extracted_methods(source, ("fillEma200", "fillGmma", "fillMovement"))
    return "\nstatic class ElliotPanelOscillatorAdapter {\n" + methods + "\n}\n"


def saved_adapter_methods(names):
    """Specialize the shared MQL template for the saved observation fixture."""
    body = extracted_methods(SAVED_ADAPTER.read_text(encoding="utf-8-sig"), names)
    if "fillTableRow" in names:
        body += oscillator_adapter_fixture()
        parent = SAVED_ADAPTER.with_name("ElliotPanelParentAdapter.mqh").read_text(encoding="utf-8-sig")
        values = extracted_methods(parent, ("fillValues",)).replace("ParentSource", "M5ObservationHistoryFrame")
        body += "\nstatic class ElliotPanelParentAdapter {\n" + values + "\n}\n"
    return body
DISPLAY = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Display/M5ObservationDisplayController.mqh"


class M5ObservationDetailValueTests(unittest.TestCase):
    def test_strength_history_joins_exact_m5_and_compares_only_valid_previous_source(self):
        point_source = (ROOT / "Include/Mstng/Strength/Rank/CurrencyStrengthPairRankPoint.mqh").read_text(encoding="utf-8-sig")
        evaluator_source = (ROOT / "Include/Mstng/Strength/Rank/CurrencyStrengthRankDeltaEvaluator.mqh").read_text(encoding="utf-8-sig")
        adapted = "using System;\n" + strength_fixture()
        adapted += struct_fixture(point_source, "CurrencyStrengthPairRankPoint", "reset")
        adapted += "public class CurrencyStrengthRankDeltaEvaluator {\n"
        adapted += "static int ArraySize<T>(T[] values) { return values.Length; }\n"
        evaluator = extracted_methods(evaluator_source, ("findIndex", "evaluatePointGap", "getGap", "calculateDelta"))
        evaluator = re.sub(r"\bint (fromBaseRank|fromQuoteRank|fromGap)\b", r"ref int \1", evaluator)
        evaluator = evaluator.replace("baseRank, quoteRank, fromGap)", "ref baseRank, ref quoteRank, ref fromGap)")
        evaluator = re.sub(r"fromPoints\[(\w+)\]\.m5BarTime", r"timeAt(fromPoints,\1)", evaluator)
        adapted += "public static int timeReads; static long timeAt(CurrencyStrengthPairRankPoint[] points,int i){timeReads++;return points[i].m5BarTime;}\n"
        adapted += evaluator + "}\n"
        adapted += r'''
public class StrengthJoinFixture {
    const long Bar=1795500000;
    static int checks;
    static void Check(bool condition,string message) { checks++;if(!condition) throw new Exception(message); }
    static CurrencyStrengthPairRankPoint Point(long time,long run,int baseLong,int quoteLong,int baseShort,int quoteShort) {
        return new CurrencyStrengthPairRankPoint {
            m5BarTime=time,runId=run,updatedAt=123456,sourceMode="LIVE",
            baseLongMediumTermAverageRank=baseLong,quoteLongMediumTermAverageRank=quoteLong,
            baseMediumShortTermAverageRank=baseShort,quoteMediumShortTermAverageRank=quoteShort
        };
    }
    public static string Run() {
        CurrencyStrengthPairRankPoint[] points={Point(Bar-600,10,7,2,6,3),Point(Bar-300,11,3,7,1,6),Point(Bar,12,2,7,3,6),Point(Bar+300,13,1,8,1,8)};
        M5ObservationHistoryStrength strength=new M5ObservationHistoryStrength();
        strength.enabled=true;strength.baseCurrency="USD";strength.quoteCurrency="JPY";strength.weightLabel="加重";
        applyStrengthPoint(points,0,Bar,strength);
        Check(strength.status=="取得済み" && strength.runId==12 && strength.barTime==Bar,"exact M5 and independent strength Run selected");
        Check(strength.updatedAt==123456 && strength.sourceMode=="LIVE","source metadata preserved");
        Check(strength.longMedium.valid && strength.longMedium.baseRank==2 && strength.longMedium.quoteRank==7,"saved long-medium ranks retained");
        Check(strength.longMedium.gap==5 && strength.longMedium.comparable && strength.longMedium.delta==1,"long-medium uses exact previous M5");
        Check(strength.mediumShort.gap==3 && strength.mediumShort.comparable && strength.mediumShort.delta==-2,"medium-short has independent ranks and delta");
        applyStrengthPoint(points,0,Bar+600,strength);
        Check(strength.status=="未記録" && !strength.longMedium.valid && !strength.mediumShort.valid,"missing M5 never filled with neighboring ranks");
        Check(strength.runId==0 && strength.sourceMode=="" && strength.barTime==0 && strength.updatedAt==0,"failed join clears previous source metadata");
        Check(strength.enabled && strength.baseCurrency=="USD" && strength.quoteCurrency=="JPY" && strength.weightLabel=="加重","display configuration survives join reset");
        applyStrengthPoint(points,0,Bar+1,strength);
        Check(!strength.longMedium.valid,"non-M5 timestamp not rounded into data");
        applyStrengthPoint(points,2,Bar,strength);
        Check(strength.longMedium.valid && !strength.longMedium.comparable,"pruned previous M5 not reused");
        CurrencyStrengthPairRankPoint[] missingPrevious={points[0],points[2],points[3]};
        applyStrengthPoint(missingPrevious,0,Bar,strength);
        Check(strength.longMedium.valid && !strength.longMedium.comparable && strength.longMedium.delta==0,"600-second gap not treated as previous M5");
        points[1].sourceMode="TESTER";
        applyStrengthPoint(points,0,Bar,strength);
        Check(strength.sourceMode=="LIVE" && !strength.longMedium.comparable && !strength.mediumShort.comparable,"LIVE and TESTER never compared across boundary");
        Check(applyStrengthPoint(points,0,Bar,strength,3)==1 && !strength.longMedium.comparable,
              "previous index stays usable for lookup across source boundary only");
        points[2].sourceMode="TESTER";
        applyStrengthPoint(points,0,Bar,strength);
        Check(strength.sourceMode=="TESTER" && strength.longMedium.comparable,"matching TESTER history allowed");
        points[2].baseLongMediumTermAverageRank=0;
        applyStrengthPoint(points,0,Bar,strength);
        Check(!strength.longMedium.valid && strength.mediumShort.valid && strength.status=="取得済み","one missing period does not hide the other");
        points[2].baseLongMediumTermAverageRank=9;
        applyStrengthPoint(points,0,Bar,strength);
        Check(!strength.longMedium.valid && strength.longMedium.baseRank==0 && !strength.longMedium.comparable,"out-of-range rank not displayed as strength");
        points[2].baseLongMediumTermAverageRank=4;points[2].quoteLongMediumTermAverageRank=4;
        points[1].baseLongMediumTermAverageRank=4;points[1].quoteLongMediumTermAverageRank=4;
        applyStrengthPoint(points,0,Bar,strength);
        Check(strength.longMedium.valid && strength.longMedium.gap==0 && strength.longMedium.comparable && strength.longMedium.delta==0,"recorded zero gap and zero delta distinct from missing");
        points[1].quoteLongMediumTermAverageRank=9;
        applyStrengthPoint(points,0,Bar,strength);
        Check(strength.longMedium.valid && !strength.longMedium.comparable && strength.mediumShort.comparable,"invalid previous rank disables only its period comparison");
        points[2].runId=0;
        applyStrengthPoint(points,0,Bar,strength);
        Check(!strength.longMedium.valid && !strength.mediumShort.valid && strength.status=="未記録","unrecorded strength Run rejected");
        points[2].runId=12;points[2].sourceMode="UNKNOWN";
        applyStrengthPoint(points,0,Bar,strength);
        Check(!strength.longMedium.valid && strength.sourceMode=="","unknown source mode rejected");
        applyStrengthPoint(new CurrencyStrengthPairRankPoint[0],0,Bar,strength);
        Check(strength.status=="未記録" && !strength.longMedium.valid,"empty history remains explicit");
        var invalidPrevious=new[]{Point(Bar-300,0,1,8,1,8), Point(Bar,1,2,7,2,7)};
        applyStrengthPoint(invalidPrevious,0,Bar,strength);
        Check(strength.longMedium.valid && strength.mediumShort.valid && !strength.longMedium.comparable
          && !strength.mediumShort.comparable,"invalid previous Run leaves current ranks valid");
        var bulk=new CurrencyStrengthPairRankPoint[2001];
        for(int i=0;i<bulk.Length;i++) bulk[i]=Point(Bar+300L*i,i+1,1,4,2,7);
        CurrencyStrengthRankDeltaEvaluator.timeReads=0;
        for(int i=2000;i>0;i--) {
            CurrencyStrengthRankDeltaEvaluator.findIndex(bulk,0,Bar+300L*i);
            CurrencyStrengthRankDeltaEvaluator.findIndex(bulk,0,Bar+300L*(i-1));
        }
        int before=CurrencyStrengthRankDeltaEvaluator.timeReads;
        CurrencyStrengthRankDeltaEvaluator.timeReads=0;
        int hint=-1;
        for(int i=2000;i>0;i--) {
            hint=applyStrengthPoint(bulk,0,Bar+300L*i,strength,hint);
            Check(hint==i-1 && strength.runId==i+1 && strength.longMedium.comparable,"exact reverse join");
        }
        int after=CurrencyStrengthRankDeltaEvaluator.timeReads;
        Check(after<before/4,"reuse preceding point for next observation");
        Check(applyStrengthPoint(bulk,100,Bar+30000,strength,2000)==-1 && !strength.longMedium.comparable,
              "stale hint cannot cross active history boundary");
        Check(applyStrengthPoint(missingPrevious,0,Bar,strength,2)==-1 && !strength.longMedium.comparable,
              "no hint across missing M5");
        return "PASS "+checks+" strength join assertions "+before+" -> "+after;
    }
'''
        adapted += extracted_methods((ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/Read/M5ObservationStrengthMapper.mqh").read_text(encoding="utf-8-sig"), (
            "applyStrengthPoint", "fillStrengthPeriod",
        )) + "\n}"
        adapted = adapted.replace("fromPeriod.baseRank, fromPeriod.quoteRank, fromPeriod.gap)",
                                  "ref fromPeriod.baseRank, ref fromPeriod.quoteRank, ref fromPeriod.gap)")
        adapted = adapted.replace("fromLongMedium, previousGap)", "fromLongMedium, ref previousGap)")
        output = run_csharp(adapted + m5_bar_time_fixture(), "[StrengthJoinFixture]::Run()\n")
        self.assertRegex(output, r"PASS \d+ strength join assertions")

    def test_production_reader_distinguishes_missing_zero_and_invalid_fields(self):
        adapted = "using System;\n" + frame_fixture() + r'''
public class DetailReaderFixture {
    const int DATABASE_FIELD_TYPE_NULL=0,DATABASE_FIELD_TYPE_INTEGER=1,DATABASE_FIELD_TYPE_FLOAT=2,DATABASE_FIELD_TYPE_TEXT=3;
    const int INT_MAX=int.MaxValue,INT_MIN=int.MinValue;
    object[] columns=new object[38];
    int checks;
    int DatabaseColumnType(int request,int column) {
        object value=columns[column];
        if(value==null) return DATABASE_FIELD_TYPE_NULL;
        if(value is long || value is int) return DATABASE_FIELD_TYPE_INTEGER;
        if(value is double) return DATABASE_FIELD_TYPE_FLOAT;
        return DATABASE_FIELD_TYPE_TEXT;
    }
    bool DatabaseColumnLong(int request,int column,ref long value) { value=Convert.ToInt64(columns[column]);return true; }
    bool DatabaseColumnDouble(int request,int column,ref double value) { value=Convert.ToDouble(columns[column]);return true; }
    bool MathIsValidNumber(double value) { return !Double.IsNaN(value) && !Double.IsInfinity(value); }
    void Check(bool condition,string message) { checks++;if(!condition) throw new Exception(message); }
    void ZeroColumns() { for(int i=25;i<38;i++) columns[i]=0L; }
    public string Run() {
        string error="";
        M5ObservationHistoryFrame frame=new M5ObservationHistoryFrame();
        Check(readFrameDetails(0,frame,ref error),"missing columns accepted");
        Check(frame.isEma200Buy==-1 && frame.isEma200Sell==-1,"missing EMA flags");
        Check(frame.isPriceMovementValid==-1 && frame.priceMovementLevel==-1,"missing movement flags");
        Check(frame.originalWaveIndex==-1 && frame.previousMotiveSubElliotIndex==-1,"missing wave indexes");
        Check(!frame.hasPriceMovementActivityRatio && !frame.hasPointPipsDiff && !frame.hasPointFibonacciPercent && !frame.hasPointFibonacciExpansionPercent,"missing numbers");
        Check(frame.pointJstTime==0,"missing JST remains unknown");
        Check(!frame.hasGmmaTrendCount && !frame.hasGmmaCrossCount && frame.gmmaTrendCount==0 && frame.gmmaCrossCount==0,"NULL GMMA is unknown despite its zero storage default");
        ZeroColumns();frame=new M5ObservationHistoryFrame();
        Check(readFrameDetails(0,frame,ref error),"recorded zero accepted");
        Check(frame.isEma200Buy==0 && frame.isEma200Sell==0 && frame.originalWaveIndex==0 && frame.previousMotiveSubElliotIndex==0,"zero flags are not missing");
        Check(frame.hasPriceMovementActivityRatio && frame.hasPointPipsDiff && frame.hasPointFibonacciPercent && frame.hasPointFibonacciExpansionPercent,"zero numbers have values");
        Check(frame.hasGmmaTrendCount && frame.hasGmmaCrossCount && frame.gmmaTrendCount==0 && frame.gmmaCrossCount==0,"recorded zero GMMA remains valid");
        columns[31]=3L;columns[32]=-12.5;columns[33]=-2.5;columns[34]=161.8;columns[35]=1795524900L;
        Check(readFrameDetails(0,frame,ref error),"signed recorded values accepted");
        Check(frame.pointPipsDiff==-12.5 && frame.pointFibonacciPercent==-2.5 && frame.pointJstTime==1795524900L,"recorded values preserved");
        columns[36]=-1L;columns[37]=-5L;
        Check(readFrameDetails(0,frame,ref error) && frame.hasGmmaTrendCount && frame.gmmaTrendCount==-1 && frame.hasGmmaCrossCount && frame.gmmaCrossCount==-5,"negative one is a recorded GMMA count, not a missing sentinel");
        columns[36]=-2147483648L;columns[37]=2147483647L;
        Check(readFrameDetails(0,frame,ref error) && frame.gmmaTrendCount==int.MinValue && frame.gmmaCrossCount==int.MaxValue,"full signed MQL integer range is accepted");
        columns[36]=null;columns[37]=null;
        Check(readFrameDetails(0,frame,ref error) && !frame.hasGmmaTrendCount && !frame.hasGmmaCrossCount && frame.gmmaTrendCount==0 && frame.gmmaCrossCount==0,"later NULL clears previous signed values");
        int[] invalidColumns={25,26,27,28,29,29,29,30,30,31,32,33,34,35,35,36,36,36,37,37,37};
        object[] invalidValues={2L,"1",1.0,4L,-0.1,Double.NaN,Double.PositiveInfinity,2147483648L,-1L,2L,"12.5",Double.NaN,Double.NegativeInfinity,-1L,"123","-1",1.0,2147483648L,"0",-1.0,-2147483649L};
        for(int i=0;i<invalidColumns.Length;i++) {
            ZeroColumns();columns[invalidColumns[i]]=invalidValues[i];frame=new M5ObservationHistoryFrame();error="";
            Check(!readFrameDetails(0,frame,ref error),"reject invalid column "+invalidColumns[i]+" case "+i);
            Check(error!="","invalid value has error");
        }
        return "PASS "+checks+" detail value assertions";
    }
'''
        adapted += reader_value_methods() + "\n}"
        output = run_csharp(adapted, "(New-Object DetailReaderFixture).Run()\n")
        self.assertRegex(output, r"PASS \d+ detail value assertions")


class M5ObservationNavigationTests(unittest.TestCase):
    def test_exact_time_lookup_limits_reads_and_preserves_missing_slots(self):
        source = r'''
using System;
public class M5ObservationHistoryRecord {
 public static int reads;long time;
 public long barTime {get{reads++;return time;}set{time=value;}}
 public long id;
}
public class SearchFixture {
 static int ArraySize<T>(T[] rows){return rows.Length;}
 static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public string Run(){
  var rows=new M5ObservationHistoryRecord[2000];
  for(int i=0;i<rows.Length;i++)rows[i]=new M5ObservationHistoryRecord{barTime=3600+i*300,id=i};
  foreach(int index in new[]{0,1,999,1998,1999}){
   M5ObservationHistoryRecord.reads=0;
   Check(M5ObservationRecordSearch.findRecordIndex(rows,3600+index*300)==index,"exact time including ID-zero slot");
   Check(M5ObservationHistoryRecord.reads<=11,"2000 records require at most 11 timestamp reads");
  }
  foreach(long time in new long[]{300,3601,603600}){
   M5ObservationHistoryRecord.reads=0;
   Check(M5ObservationRecordSearch.findRecordIndex(rows,time)==-1 && M5ObservationHistoryRecord.reads<=11,"missing time never chooses nearby record");
  }
  Check(M5ObservationRecordSearch.findRecordIndex(rows,0)==-1 && M5ObservationRecordSearch.findRecordIndex(rows,-1)==-1,"unselected and invalid time");
  Check(M5ObservationRecordSearch.findRecordIndex(new M5ObservationHistoryRecord[0],3600)==-1,"empty range");
  var duplicate=new[]{rows[0],rows[1],rows[1],rows[1],rows[2]};
  Check(M5ObservationRecordSearch.findRecordIndex(duplicate,3900)==1,"first matching record");
  var shifted=new[]{rows[999],rows[1999]};
  Check(M5ObservationRecordSearch.findRecordIndex(shifted,603300)==1,"changed range resolves new index by timestamp");
  return "PASS";
 }
'''
        source += record_search_fixture() + "}"
        self.assertIn("PASS", run_csharp(source, "(New-Object SearchFixture).Run()"))

    def test_navigation_uses_loaded_records_without_markers_and_keeps_selected_frame(self):
        adapted = r'''
using System;
using System.Globalization;
public class M5ObservationHistoryRecord {
    public long id,barTime,captureTime;
    public string correctionState="";public int correctionTimeFrame;
}
public class PanelNavigationStub {
    public int filter;public int getSavedCorrectionFilter(){return filter;}
    public long savedTime,savedAlertId;public bool savedMode=true;public int selectedTimeFrame=15;
    public bool isSavedMode() { return savedMode; }
    public long getSavedTime() { return savedTime; }
    public bool isSavedObservationMode() { return savedMode && savedAlertId==0; }
}
public class NavigationFixture {
    const int PERIOD_H1=16385;
    long chartId=0;
    static int ChartPeriod(long chart) { return 5; }
    const long Bar=1795500000;
    string prefix="Fixture-";
    int checks,showCalls,shownDigits;
    bool projectionPending;
    bool hasPendingProjection(){return projectionPending;}
    PanelNavigationStub panel=new PanelNavigationStub();
    M5ObservationHistoryRecord[] shownRecords;
    static int ArraySize<T>(T[] values) { return values.Length; }
    static int MathMin(int first,int second) { return Math.Min(first,second); }
    static int StringFind(string text,string value) { return text.IndexOf(value,StringComparison.Ordinal); }
    static string IntegerToString(long value) { return value.ToString(CultureInfo.InvariantCulture); }
    static int StringLen(string value) { return value.Length; }
    static string StringSubstr(string value,int start) { return value.Substring(start); }
    static long StringToInteger(string value) {
        var match=System.Text.RegularExpressions.Regex.Match(value,@"^\s*[+-]?\d+");
        long parsed;return long.TryParse(match.Value,out parsed)?parsed:0;
    }
    void Check(bool condition,string message) { checks++;if(!condition) throw new Exception(message); }
    void showRecord(M5ObservationHistoryRecord[] records,int index,int digits) {
        showCalls++;shownRecords=records;shownDigits=digits;panel.savedTime=records[index].barTime;
    }
    M5ObservationHistoryRecord Record(long time,long id) {
        return new M5ObservationHistoryRecord { barTime=time,id=id };
    }
    public string Run() {
        M5ObservationHistoryRecord[] records={
            Record(Bar+1800,6),Record(Bar,1),Record(Bar+300,0),Record(Bar+900,3),
            Record(Bar+600,2),Record(Bar+1200,4),Record(0,7),Record(Bar+1500,0)
        };
        markerIndexes=new int[]{5,1,-1,3,7,0,6,2,99};markerCount=markerIndexes.Length;
        int previousIndex=99,nextIndex=99;
        findAdjacentRecordIndexes(records,Bar+900,ref previousIndex,ref nextIndex);
        Check(previousIndex==4 && nextIndex==5,"one search includes a saved neighbor without a marker");
        findAdjacentRecordIndexes(records,0,ref previousIndex,ref nextIndex);
        Check(previousIndex==-1 && nextIndex==-1,"invalid time clears both previous outputs");
        findAdjacentRecordIndexes(records,Bar,ref previousIndex,ref nextIndex);
        Check(previousIndex==-1 && nextIndex==4,"one search handles first record and missing neighbors");
        Check(findAdjacentRecordIndex(records,Bar+900,-1)==4,"previous uses nearest loaded saved time, independent of array order");
        Check(findAdjacentRecordIndex(records,Bar+900,1)==5,"next uses nearest loaded saved time");
        records[0].correctionState="APPLIED";records[0].correctionTimeFrame=16385;
        records[1].correctionState="APPLIED";records[1].correctionTimeFrame=15;
        records[4].correctionState="APPLIED";records[4].correctionTimeFrame=16385;
        records[5].correctionState="ANALYSIS_FAILED";records[5].correctionTimeFrame=16385;
        panel.filter=-1;
        findAdjacentRecordIndexes(records,Bar+900,ref previousIndex,ref nextIndex);
        Check(previousIndex==4 && nextIndex==0,"only applied observations, including one without a marker");
        panel.filter=16385;
        findAdjacentRecordIndexes(records,Bar+900,ref previousIndex,ref nextIndex);
        Check(previousIndex==4 && nextIndex==0,"specific correction timeframe");
        panel.filter=16408;
        findAdjacentRecordIndexes(records,Bar+900,ref previousIndex,ref nextIndex);
        Check(previousIndex==-1 && nextIndex==-1,"no match does not fall back to unfiltered observations");
        panel.filter=0;
        Check(findAdjacentRecordIndex(records,Bar,1)==4,"only missing records skipped");
        Check(findAdjacentRecordIndex(records,Bar+1200,1)==0,"missing later slot skipped");
        Check(findAdjacentRecordIndex(records,Bar,-1)==-1,"oldest has no previous record");
        Check(findAdjacentRecordIndex(records,Bar+1800,1)==-1,"newest has no next record");
        Check(findAdjacentRecordIndex(records,Bar+300,-1)==1 && findAdjacentRecordIndex(records,Bar+300,1)==4,"missing observation can navigate to either saved neighbor");
        Check(findAdjacentRecordIndex(records,0,1)==-1 && findAdjacentRecordIndex(records,Bar,0)==-1 && findAdjacentRecordIndex(records,Bar,2)==-1,"invalid selection and direction rejected");
        Check(findAdjacentRecordIndex(new M5ObservationHistoryRecord[0],Bar,1)==-1,"stale marker indexes do not access empty records");
        markerIndexes=new int[]{1,3,5,0};markerCount=2;
        Check(findAdjacentRecordIndex(records,Bar+900,1)==5,"stale marker list cannot limit navigation");
        markerCount=0;
        Check(findAdjacentRecordIndex(records,Bar,1)==4,"navigation works before marker placement");
        markerIndexes=new int[]{5,1,3,7,0,6,2};markerCount=markerIndexes.Length;
        panel.savedTime=Bar+900;
        panel.savedAlertId=99;
        Check(!navigatePanel(records,-1,3) && showCalls==0,"M1 alert at the same time cannot navigate M5 observations");
        panel.savedAlertId=0;
        Check(navigatePanel(records,-1,3),"previous navigation handled");
        Check(panel.savedTime==Bar+600 && panel.selectedTimeFrame==15,"previous selects an undrawn record without changing selected timeframe");
        Check(showCalls==1 && shownRecords==records && shownDigits==3,"neutral-panel conversion receives the cached record and symbol precision");
        Check(navigatePanel(records,-1,3) && panel.savedTime==Bar,"skip missing");
        int previousCalls=showCalls;
        Check(!navigatePanel(records,-1,3) && panel.savedTime==Bar && showCalls==previousCalls,"oldest edge does not redraw or change selection");
        Check(navigatePanel(records,1,3) && panel.savedTime==Bar+600,"next without marker");
        Check(navigatePanel(records,1,3) && panel.savedTime==Bar+900,"next returns to same observation");
        Check(navigatePanel(records,1,3) && panel.savedTime==Bar+1200,"next visits nearest newer observation");
        Check(navigatePanel(records,1,3) && panel.savedTime==Bar+1800,"next skips missing slot");
        previousCalls=showCalls;
        Check(!navigatePanel(records,1,3) && panel.savedTime==Bar+1800 && showCalls==previousCalls,"newest edge leaves existing panel untouched");
        panel.savedTime=Bar+300;
        Check(navigatePanel(records,1,3) && panel.savedTime==Bar+600,"missing observation can navigate to saved neighbor");
        panel.filter=16385;
        Check(navigatePanel(records,1,3) && panel.savedTime==Bar+1800,"button uses filtered destination");
        panel.filter=15;
        Check(navigatePanel(records,-1,3) && panel.savedTime==Bar,"target filter changes previous destination");
        panel.filter=0;
        panel.savedTime=Bar+900;
        M5ObservationHistoryRecord[] refreshed={records[3],records[0],records[1]};
        markerIndexes=new int[]{0,1,2};markerCount=3;
        Check(navigatePanel(refreshed,-1,3) && panel.savedTime==Bar && shownRecords==refreshed,"refresh resolves observation by time despite different array indexes");
        panel.savedMode=false;
        Check(!navigatePanel(refreshed,1,3) && panel.savedTime==Bar,"current mode cannot be moved through saved observations");
        Array.Sort(refreshed,(left,right)=>left.barTime.CompareTo(right.barTime));
        Check(!onObjectClick("Other-Marker-"+Bar,refreshed,"ready",3),"other indicator markers ignored");
        Check(M5ObservationObjectName.parseMarkerTime("","Marker-"+Bar)==0,"empty owner rejected");
        Check(M5ObservationObjectName.parseMarkerTime("ZzeM5Obs-18-","ZzeM5Obs-181-Marker-"+Bar)==0,"old generation rejected");
        Check(!onObjectClick(prefix+"PanelNext",refreshed,"ready",3),"panel actions belong to the shared view, not the marker drawer");
        projectionPending=true;
        Check(!onObjectClick(prefix+M5ObservationObjectName.markerKey(Bar+900),refreshed,"ready",3),"ignore stale object during placement");
        projectionPending=false;
        Check(onObjectClick(prefix+M5ObservationObjectName.markerKey(Bar+900),refreshed,"ready",3) && panel.savedTime==Bar+900,"marker selection routes its saved record to shared panel");
        Check(!onObjectClick(prefix+M5ObservationObjectName.markerKey(Bar+999),refreshed,"ready",3),"unknown marker cannot create an observation");
        previousCalls=showCalls;
        foreach(string suffix in new[]{"","abc","0","-1","+"+Bar,"0"+Bar," "+Bar,Bar+"tail","999999999999999999999999"}) {
            Check(!onObjectClick(prefix+"Marker-"+suffix,refreshed,"ready",3),"noncanonical marker name rejected");
        }
        Check(showCalls==previousCalls,"malformed names never change selection");
        var missing=new[]{Record(Bar,0)};
        Check(onObjectClick(prefix+M5ObservationObjectName.markerKey(Bar),missing,"ready",3),"unrecorded marker can still open missing-data panel");
        panel=null;
        Check(!navigatePanel(refreshed,1,3) && !onObjectClick(prefix+M5ObservationObjectName.markerKey(Bar),refreshed,"ready",3),"unbound panel is safe");
        Check(M5ObservationNavigation.gapText(Bar,0,Bar+300)=="","normal five-minute interval has no gap warning");
        Check(M5ObservationNavigation.gapText(Bar+600,Bar,0)=="前まで 10分","previous gap remains visible");
        Check(M5ObservationNavigation.gapText(Bar,0,Bar+600)=="次まで 10分","next gap remains visible");
        Check(M5ObservationNavigation.gapText(Bar+900,Bar,Bar+1500)=="前まで 15分 / 次まで 10分","both gaps shown independently");
        Check(M5ObservationNavigation.gapText(Bar+300,Bar,Bar+600)=="" && M5ObservationNavigation.gapText(Bar,0,0)=="","normal intervals and absent neighbors are not gaps");
        return "PASS "+checks+" navigation assertions";
    }
'''
        methods = extracted_methods(observation_drawer_source(), (
            "hasPanel", "navigationTarget", "findAdjacentRecordIndex", "findAdjacentRecordIndexes", "navigatePanel", "onObjectClick",
        ))
        adapted += record_search_fixture() + marker_name_fixture(click=True) + methods.replace("NULL", "null") + hour_cache_fixture() + "\n}"
        output = run_csharp(adapted, "(New-Object NavigationFixture).Run()\n")
        self.assertRegex(output, r"PASS \d+ navigation assertions")


class SharedElliotTableTests(unittest.TestCase):
    def test_shared_renderer_preserves_layout_names_clipping_and_custom_tooltips(self):
        renderer = table_renderer_source()
        adapted = "using System;using System.Globalization;using System.Collections.Generic;\n"
        adapted += table_fixture() + table_layout_fixture(renderer) + r'''
public class DrawElliotTable {
    public const int clrYellow=10,clrOrange=14;
    public static int StringFind(string value,string part) { return value.IndexOf(part,StringComparison.Ordinal); }
    public const int TERMINAL_SCREEN_DPI=99;
    public static long TerminalInfoInteger(int property) { return 96; }
    public static int StringCompare(string left,string right) { return String.CompareOrdinal(left,right); }
    public const int OBJ_LABEL=1,OBJ_RECTANGLE_LABEL=2,CORNER_LEFT_UPPER=0,ANCHOR_LEFT_UPPER=0,ANCHOR_UPPER=1,BORDER_FLAT=0,clrSlateGray=9;
    public const long OBJ_NO_PERIODS=0,OBJ_ALL_PERIODS=-1;
    public const int OBJPROP_TIMEFRAMES=21;
    public const int OBJPROP_CORNER=1,OBJPROP_ANCHOR=2,OBJPROP_XDISTANCE=3,OBJPROP_YDISTANCE=4,OBJPROP_COLOR=5,
        OBJPROP_FONTSIZE=6,OBJPROP_BACK=7,OBJPROP_SELECTABLE=8,OBJPROP_HIDDEN=9,OBJPROP_ZORDER=10,
        OBJPROP_FONT=11,OBJPROP_TEXT=12,OBJPROP_TOOLTIP=13,OBJPROP_XSIZE=14,OBJPROP_YSIZE=15,
        OBJPROP_BGCOLOR=16,OBJPROP_BORDER_TYPE=17;
    class ChartObject {
        public int kind;
        public Dictionary<int,long> numbers=new Dictionary<int,long>();
        public Dictionary<int,string> texts=new Dictionary<int,string>();
    }
    static Dictionary<string,ChartObject> objects=new Dictionary<string,ChartObject>();
    static string failName="";
    static bool failMeasure;
    static int checks;
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    static int ObjectFind(long chart,string name) { return objects.ContainsKey(name) ? 0 : -1; }
    static bool ObjectDelete(long chart,string name) { return objects.Remove(name); }
    static bool ObjectCreate(long chart,string name,int kind,int subwindow,long time,double price) {
        if(name==failName) return false;
        objects.Add(name,new ChartObject { kind=kind });return true;
    }
    static bool ObjectSetInteger(long chart,string name,int property,long value) { objects[name].numbers[property]=value;return true; }
    static bool ObjectSetInteger(long chart,string name,int property,bool value) { return ObjectSetInteger(chart,name,property,value ? 1L : 0L); }
    static bool ObjectSetString(long chart,string name,int property,string value) { objects[name].texts[property]=value;return true; }
    static bool TextSetFont(string face,int size) { return !failMeasure; }
    static bool TextGetSize(string text,out uint width,out uint height) { width=(uint)text.Length*10;height=10;return true; }
    static int ArraySize<T>(T[] values) { return values.Length; }
    public static int ArrayResize<T>(ref T[] values,int length,int reserve=0) { Array.Resize(ref values,length);return length; }
    public static void ArrayFree<T>(ref T[] values) { values=new T[0]; }
    static int MathMax(int first,int second) { return Math.Max(first,second); }
    static int MathMin(int first,int second) { return Math.Min(first,second); }
    static int StringLen(string value) { return value.Length; }
    static string StringSubstr(string value,int start,int count) { return value.Substring(start,count); }
    static string IntegerToString(long value) { return value.ToString(CultureInfo.InvariantCulture); }
    public static string Run() {
        ElliotTableRowData row=new ElliotTableRowData { hasData=true,timeFrameLabel="M15",isBuy=1,isUptrend=0,
            isAdded=0,isConfirmed=1,mainWave=new string('3',180),subWave="i",originalWaveIndex=1,
            hasPointRate=true,pointRate=1.23456,hasPointPipsDiff=true,pointPipsDiff=12.5,
            isEma200Buy=0,isEma200Sell=1,isPriceMovementValid=1,priceMovementLevel=3,
            hasPriceMovementActivityRatio=true,priceMovementActivityRatio=1.375 };
        ElliotTablePalette palette=new ElliotTablePalette();ElliotTableLayout panel=new ElliotTableLayout();
        panel.originX=10;panel.originY=20;panel.paddingX=8;panel.paddingY=5;panel.rowHeight=26;
        panel.showBackground=true;panel.showSeparators=true;panel.clipText=true;panel.textZOrder=22;
        int position=0;for(int i=0;i<5;i++) { panel.columnXs[i]=position;panel.columnWidths[i]=50+i*10;position+=panel.columnWidths[i]; }
        Check(drawHeader(0,"Header-",panel),"header draws successfully");
        Check(objects.Count==10 && objects["Header-Background"].kind==OBJ_RECTANGLE_LABEL,"header uses shared background and four separators");
        Check(objects["Header-Background"].numbers[OBJPROP_XSIZE]==350,"background spans all five columns");
        Check(objects["Header-TimeFrame"].numbers[OBJPROP_XDISTANCE]==35 && objects["Header-TimeFrame"].numbers[OBJPROP_YDISTANCE]==25 && objects["Header-TimeFrame"].numbers[OBJPROP_ANCHOR]==ANCHOR_UPPER,"header is centered within its column with configured vertical padding");
        Check(objects["Header-PriceMovement"].texts[OBJPROP_TEXT]=="値動き","shared Japanese column title");
        Check(drawRow(0,"PanelRow5",row,5,palette,panel),"saved panel row draws successfully");
        ChartObject cell=objects["PanelRow5Elliot"];
        Check(cell.texts[OBJPROP_TEXT].EndsWith("…") && cell.texts[OBJPROP_TEXT].Length*10<=74,"measured cell text stays within its column");
        Check(cell.texts[OBJPROP_TOOLTIP].StartsWith("▼333") && cell.texts[OBJPROP_TOOLTIP].Length<=159,"full-value tooltip remains bounded and keeps wave direction");
        Check(cell.numbers[OBJPROP_COLOR]==3 && cell.numbers[OBJPROP_ZORDER]==22,"table analysis color and click priority preserved");
        int objectCount=objects.Count;row.mainWave="5";drawRow(0,"PanelRow5",row,5,palette,panel);
        Check(objects.Count==objectCount && objects["PanelRow5Elliot"].texts[OBJPROP_TOOLTIP].Contains("▼5.i"),"redraw updates its objects without duplicates");
        ElliotTableLayout live=new ElliotTableLayout();live.originY=70;live.fontFace="Custom Font";
        for(int i=0;i<5;i++) { live.columnXs[i]=i*110;live.columnWidths[i]=110;live.columnFontSizes[i]=35; }
        live.columnXs[4]=900;live.columnFontSizes[3]=17;live.columnYOffsets[3]=10;live.tooltips[3]="ATR and spread details";
        Check(drawRow(0,"Live-ElliotM15",row,5,palette,live),"live row uses same renderer");
        Check(!objects.ContainsKey("Live-ElliotM15Background") && !objects.ContainsKey("Live-ElliotM15Line0"),"live style leaves chart background visible");
        Check(objects["Live-ElliotM15Elliot"].numbers[OBJPROP_XDISTANCE]==900,"space for chart-only oscillator columns is retained");
        cell=objects["Live-ElliotM15PriceMovement"];
        Check(cell.numbers[OBJPROP_FONTSIZE]==17 && cell.numbers[OBJPROP_YDISTANCE]==80 && cell.texts[OBJPROP_FONT]=="Custom Font","chart font settings and movement vertical offset retained");
        Check(cell.texts[OBJPROP_TOOLTIP]=="ATR and spread details","chart-only movement tooltip survives shared drawing");
        live.columnVisible[2]=false;drawRow(0,"Hidden-",row,5,palette,live);
        Check(!objects.ContainsKey("Hidden-EMA200") && objects.ContainsKey("Hidden-Elliot"),"hidden column does not affect other cells");
        row.parentRangeWarningText="parent";row.subWaveWarningText="sub";
        panel.showParentWave=true;panel.showJpyPips=true;panel.jpyPipsText="14.0 pips";panel.jpyPipsTooltip="conversion";
        Check(drawRow(0,"Warnings-",row,5,palette,panel),"combined warnings draw");
        cell=objects["Warnings-Elliot"];
        Check(cell.numbers[OBJPROP_COLOR]==clrOrange && cell.texts[OBJPROP_TOOLTIP].StartsWith("sub\nparent\n")
            && cell.texts[OBJPROP_TOOLTIP].EndsWith(" JPY:14.0p\nconversion"),"combined warning order, color and JPY explanation");
        failName="Failed-BuySell";
        Check(!drawRow(0,"Failed-",row,5,palette,live),"object creation failure is reported");
        Check(objects.ContainsKey("Failed-Elliot"),"one failed cell does not suppress later cells");
        failMeasure=true;
        Check(fitText("abcdef",20,"Custom Font",10)=="a…","font measurement failure uses bounded fallback");
        Check(fitText("abcdef",0,"Custom Font",10)=="","zero width never overflows");
        return "PASS "+checks+" shared renderer assertions";
    }
'''
        names = re.findall(r"\bstatic\s+(?:string|bool|int)\s+(\w+)\s*\(", renderer)
        methods = extracted_methods(renderer, names)
        methods = re.sub(r"TextGetSize\(([^,]+),\s*(\w+),\s*(\w+)\)", r"TextGetSize(\1, out \2, out \3)", methods)
        adapted = re.sub(r"^    static (int|bool|string) (Object\w+|Text\w+|StringLen|StringSubstr|IntegerToString|ArraySize|MathMax)", r"    public static \1 \2", adapted, flags=re.M)
        adapted += "public const int OBJPROP_STATE=100;\n"
        adapted += "public static bool setInteger(DrawChartObjectRegistry objects,long chart,string name,int property,bool value) { return setInteger(objects,chart,name,property,value ? 1L : 0L); }\n"
        adapted += methods + "\n}" + registry_fixture("DrawElliotTable") + text_fit_cache_fixture("DrawElliotTable")
        output = run_csharp(adapted, "[DrawElliotTable]::Run()\n")
        self.assertRegex(output, r"PASS \d+ shared renderer assertions")
        live = code_only((ROOT / "Include/Mstng/Draw/Summary/DrawElliotSummary.mqh").read_text(encoding="utf-8-sig"))
        panel = code_only((ROOT / "Include/Mstng/Draw/Panel/DrawElliotPanel.mqh").read_text(encoding="utf-8-sig"))
        self.assertIn("this.tableView.drawTable(", panel)
        table = code_only((ROOT / "Include/Mstng/Draw/Panel/View/ElliotPanelTableView.mqh").read_text(encoding="utf-8-sig"))
        for source in (live, table):
            self.assertIn("DrawElliotTable::drawRow(", source)
            self.assertIn("DrawElliotTable::drawHeader(", source)

    def test_live_and_saved_adapters_produce_the_same_five_columns(self):
        adapted = "using System;using System.Globalization;\n" + frame_fixture() + table_fixture() + r'''
public class MarketContext { public string timeFrameLabel="M15";public double pointSize=0.001; }
public class PointList {
    public int Total() { return 0; }
    public ZigZagPoint At(int index) { throw new InvalidOperationException("Legacy five-column fixture has no parent points"); }
}
public class RateUtil {
    public static double getPoint(MarketContext context) { return context.pointSize; }
    public static double getDiffPips(double start,double end,MarketContext context) {
        return Math.Abs(Math.Round((end-start)/(10*context.pointSize),1));
    }
}
public class PriceMovementInfo { public bool isValid=true;public int level=3;public double activityRatio=1.375; }
public class Ema { public bool isBuy=false,isSell=true; }
public class Oscillator { public Ema ema200=new Ema();public PriceMovementInfo priceMovement=new PriceMovementInfo();public int gmmaTrendCount=4,gmmaCrossCount=-1; }
public class Elliot { public bool isBuy=true;public MarketContext marketContext=new MarketContext();public Oscillator oscillator=new Oscillator(); }
public class ZigZagPoint {
    public string elliotLabel="3",subElliotLabel="i",orgElliotLabel="2";
    public int orgElliotIndex=2,elliotIndex=3,subElliotIndex=1;public long barTime=1000;public bool isAddedPoint=true,isPeak;
    public double pipsDiff=-12.5,fibonacciPercent=61.8,fibonacciExpansionPercent=161.8,rate=1.23456;
}
public class Wave {
    public PointList zigZagPointList=new PointList();public MarketContext marketContext=new MarketContext();
    public bool isUptrend=false,isConfirmed=false;public int previous=3;public ZigZagPoint point=new ZigZagPoint();
    public ZigZagPoint getLatestPoint() { return point; }
    public int getPreviousMotiveSubElliotIndex() { return previous; }
}
public class LiveAdapter {
'''
        live_source = (ROOT / "Include/Mstng/Draw/Panel/Adapter/ElliotPanelLiveAdapter.mqh").read_text(encoding="utf-8-sig")
        live = extracted_methods(live_source, ("fillTableRow", "fillPriceMovementRow"))
        live = re.sub(r"\b(Wave|ZigZagPoint)\s*\*", r"\1 ", live).replace("NULL", "null")
        live = re.sub(r"\(int\)((?:fromElliot|fromWave|point|fromPriceMovement)\.[\w.]+)",
                      r"Convert.ToInt32(\1)", live)
        adapted += oscillator_adapter_fixture()
        adapted += live.replace("public static ", "public ") + "\n}\npublic class SavedAdapter {\n"
        adapted += saved_adapter_methods(("fillTableRow",))
        adapted += r'''
}
public class SharedAdapterFixture {
    static int checks;
    static void Check(bool condition,string message) { checks++;if(!condition) throw new Exception(message); }
    public static string Run() {
        Elliot elliot=new Elliot();Wave wave=new Wave();LiveAdapter adapter=new LiveAdapter();
        ElliotTableRowData live=new ElliotTableRowData(),saved=new ElliotTableRowData();
        ElliotTablePalette palette=new ElliotTablePalette();
        M5ObservationHistoryFrame frame=new M5ObservationHistoryFrame {
            hasData=true,mainWave="3",subWave="i",originalWave="2",isBuy=1,isUptrend=0,isConfirmed=0,isAdded=1,
            isEma200Buy=0,isEma200Sell=1,isPriceMovementValid=1,priceMovementLevel=3,
            priceMovementActivityRatio=1.375,hasPriceMovementActivityRatio=true,originalWaveIndex=2,
            previousMotiveSubElliotIndex=3,pointPipsDiff=-12.5,hasPointPipsDiff=true,
            pointFibonacciPercent=61.8,hasPointFibonacciPercent=true,pointFibonacciExpansionPercent=161.8,
            hasPointFibonacciExpansionPercent=true,pointRate=1.23456,hasPointRate=true,
            gmmaTrendCount=4,hasGmmaTrendCount=true,gmmaCrossCount=-1,hasGmmaCrossCount=true
        };
        Check(adapter.fillTableRow(elliot,wave,live),"live latest point is available");
        SavedAdapter.fillTableRow(frame,"M15",saved);
        string[] expected={"M15","BUY","SELL","活発 1.38","[3副] 【未】★▼3.i[2][F61.8%]<-12.5p>1.23456"};
        int[] colors={3,3,4,5,2};
        for(int i=0;i<5;i++) {
            Check(ElliotTableFormatter.cellText(live,i,5)==expected[i],"live expected cell "+i);
            Check(ElliotTableFormatter.cellText(saved,i,5)==expected[i],"saved expected cell "+i);
            Check(ElliotTableFormatter.cellColor(live,i,palette)==colors[i] && ElliotTableFormatter.cellColor(saved,i,palette)==colors[i],"same palette and rules for cell "+i);
        }
        Check(ElliotTableFormatter.gmmaCellText(live,0)=="+4" && ElliotTableFormatter.gmmaCellText(saved,0)=="+4","current and saved trend count use the same signed display");
        Check(ElliotTableFormatter.gmmaCellText(live,1)=="-1" && ElliotTableFormatter.gmmaCellText(saved,1)=="-1","negative one remains a valid cross count in both adapters");
        Check(ElliotTableFormatter.gmmaCellColor(live,0,palette)==3 && ElliotTableFormatter.gmmaCellColor(saved,1,palette)==4,"GMMA colors follow each count independently of wave direction");
        frame.hasGmmaCrossCount=false;SavedAdapter.fillTableRow(frame,"M15",saved);
        Check(ElliotTableFormatter.gmmaCellText(saved,1)=="?" && ElliotTableFormatter.gmmaCellText(live,1)=="-1","missing saved GMMA never borrows the current value");
        Check(ElliotTableFormatter.waveText(live,0)=="▼3.i" && ElliotTableFormatter.waveColor(saved,palette)==8,"hover uses downward wave, independent of BUY analysis");
        palette.upColor=101;palette.unconfirmedUpColor=102;wave.point.isAddedPoint=false;frame.isAdded=0;
        adapter.fillTableRow(elliot,wave,live);SavedAdapter.fillTableRow(frame,"M15",saved);
        Check(ElliotTableFormatter.cellColor(live,1,palette)==101 && ElliotTableFormatter.cellColor(saved,4,palette)==102,"custom chart colors shared with saved table");
        elliot.oscillator.priceMovement.isValid=false;frame.isPriceMovementValid=0;frame.hasPriceMovementActivityRatio=false;
        adapter.fillTableRow(elliot,wave,live);SavedAdapter.fillTableRow(frame,"M15",saved);
        Check(ElliotTableFormatter.cellText(live,3,5)=="判定不能" && ElliotTableFormatter.cellText(saved,3,5)=="判定不能","invalid movement is consistent");
        frame.pointRate=0;frame.hasPointRate=true;wave.point.rate=0;
        adapter.fillTableRow(elliot,wave,live);SavedAdapter.fillTableRow(frame,"M15",saved);
        Check(ElliotTableFormatter.cellText(live,4,5).EndsWith("0.00000") && ElliotTableFormatter.cellText(saved,4,5).EndsWith("0.00000"),"recorded zero is preserved by both adapters");
        frame.hasPointRate=false;SavedAdapter.fillTableRow(frame,"M15",saved);
        Check(ElliotTableFormatter.cellText(saved,4,5).EndsWith("未記録"),"saved missing price is never filled with live zero");
        wave.point.subElliotLabel=null;frame.subWave=null;
        adapter.fillTableRow(elliot,wave,live);SavedAdapter.fillTableRow(frame,"M15",saved);
        Check(ElliotTableFormatter.waveText(live,0)=="▼3" && ElliotTableFormatter.waveText(saved,0)=="▼3","null subwave from either source never adds a trailing dot");
        wave.point=null;
        Check(!adapter.fillTableRow(elliot,wave,live) && !live.hasData && !live.hasPointRate,"missing live point clears stale row");
        frame.clear();SavedAdapter.fillTableRow(frame,"M5",saved);
        Check(ElliotTableFormatter.cellText(saved,0,5)=="M5" && ElliotTableFormatter.cellText(saved,1,5)=="未記録","missing saved row retains its timeframe only");
        elliot.marketContext.timeFrameLabel="M1";wave.point=new ZigZagPoint();adapter.fillTableRow(elliot,wave,live);
        Check(ElliotTableFormatter.cellText(live,0,5)=="M1","live M1 remains available without inventing a saved M1 row");
        return "PASS "+checks+" shared adapter assertions";
    }
}
'''
        adapted += parent_fixture()
        output = run_csharp(adapted, "[SharedAdapterFixture]::Run()\n")
        self.assertRegex(output, r"PASS \d+ shared adapter assertions")


class M5ObservationTooltipTests(unittest.TestCase):
    def test_strength_text_preserves_source_missing_values_and_independent_delta(self):
        adapted = "using System;using System.Globalization;\n" + strength_fixture() + r'''
public class StrengthTextFixture {
    const int clrSilver=1,clrWhite=2,clrAqua=3,clrHotPink=4;
    static string IntegerToString(long value) { return value.ToString(CultureInfo.InvariantCulture); }
    static string StringFormat(string format,int value) {
        return format.Replace("%+d",value.ToString("+0;-0;+0",CultureInfo.InvariantCulture)).Replace("%d",IntegerToString(value));
    }
    static int checks;
    static void Check(bool condition,string message) { checks++;if(!condition) throw new Exception(message); }
    public static string Run() {
        M5ObservationHistoryStrength strength=new M5ObservationHistoryStrength();
        Check(strengthStatusText(strength)=="通貨強弱OFF","disabled setting is explicit");
        strength.enabled=true;strength.status="未記録";
        Check(strengthStatusText(strength)=="未記録","missing history is not zero strength");
        strength.status="DB未検出";
        Check(strengthStatusText(strength)=="DB未検出","missing database distinct from missing observation");
        strength.status="取得失敗";
        Check(strengthStatusText(strength)=="取得失敗","query failure not a successful cached value");
        strength.status="取得済み";strength.weightLabel="加重";strength.sourceMode="TESTER";
        string title=strengthTitle(strength);
        Check(title.Contains("同M5") && title.Contains("履歴"),"history source distinct from saved wave snapshot");
        Check(title.Contains("加重") && title.Contains("TESTER"),"actual weight and data source visible");
        Check(strengthStatusText(strength)=="","successful status leaves room for rank rows");
        M5ObservationHistoryStrengthPeriod period=strength.longMedium;
        Check(strengthRankText(0,false)=="未記録" && strengthGapText(period)=="未記録","missing ranks and gap");
        Check(strengthValueColor(0,false)==clrSilver,"missing zero is gray");
        period.valid=true;period.baseRank=2;period.quoteRank=7;period.gap=5;
        Check(strengthRankText(2,true)=="2位" && strengthGapText(period)=="+5","positive gap retains sign");
        Check(strengthDeltaText(period)=="比較なし","missing previous M5 is not zero delta");
        period.comparable=true;period.delta=-2;
        Check(strengthDeltaText(period)=="↓ -2","positive gap can shrink");
        Check(strengthValueColor(period.gap,true)==clrAqua && strengthValueColor(period.delta,true)==clrHotPink,"gap and delta have independent colors");
        period.gap=-5;period.delta=1;
        Check(strengthGapText(period)=="-5" && strengthDeltaText(period)=="↑ +1","negative gap can rise");
        period.gap=0;period.delta=0;
        Check(strengthGapText(period)=="0" && strengthDeltaText(period)=="→ 0","recorded flat values are explicit");
        Check(strengthValueColor(0,true)==clrWhite,"recorded neutral is white");
        period.clear();
        Check(!period.valid && !period.comparable && period.baseRank==0 && period.quoteRank==0,"clearing restores unknown state");
        return "PASS "+checks+" strength text assertions";
    }
'''
        adapted += saved_adapter_methods((
            "strengthTitle", "strengthStatusText",
        ))
        adapted += extracted_methods(DRAWER.with_name("DrawM5ObservationHover.mqh").read_text(encoding="utf-8-sig"), (
            "strengthRankText", "strengthGapText",
            "strengthDeltaText", "strengthValueColor",
        )) + "\n}"
        output = run_csharp(adapted, "[StrengthTextFixture]::Run()\n")
        self.assertRegex(output, r"PASS \d+ strength text assertions")

    def test_split_column_layout_preserves_all_options(self):
        adapted = "using System;using System.Globalization;\n" + table_fixture() + r'''
public class SplitColumns {
    public static string Run() {
        int[] baseline={36,36,44,36,60,36,52,102,86,88,98,68};
        string[] keys={"Direction","MainWave","SubWave","OriginalWave","Confirmed","Added",
                       "PreviousSub","Fibonacci","Pips","Price","ParentFibonacci","JpyPips"};
        for(int mask=0;mask<8;mask++) {
            bool gmma=(mask&1)!=0,parent=(mask&2)!=0,jpy=(mask&4)!=0;
            int[] columns=new int[12],widths=new int[12];
            int count=ElliotTableColumnDefinition.prepare(gmma,parent,jpy,columns,widths);
            string order="";
            int total=0;
            for(int i=0;i<count;i++) {
                int column=columns[i];
                order+=keys[column]+" ";
                if(keys[column]!=ElliotTableFormatter.elliotColumnKey(column)
                    || widths[column]!=baseline[column]-(gmma && column<10 ? 4 : 0))
                    throw new Exception("column "+column+" mask "+mask);
                total+=widths[column];
            }
            string expected="Direction MainWave SubWave OriginalWave Confirmed Added PreviousSub Fibonacci "
                +(parent ? "ParentFibonacci " : "")+"Pips "+(jpy ? "JpyPips " : "")+"Price ";
            if(order!=expected || total!=(gmma ? 536 : 576)+(parent ? 98 : 0)+(jpy ? 68 : 0))
                throw new Exception("layout "+mask);
        }
        return "PASS";
    }
}
'''
        self.assertEqual("PASS", run_csharp(adapted, "[SplitColumns]::Run()\n").strip())

    def test_chart_table_formatters_match_saved_directions_states_and_numbers(self):
        adapted = "using System;using System.Globalization;\n" + table_fixture() + r'''
public class TableFixture {
    const int clrSilver=1,clrWhite=2,clrAqua=3,clrHotPink=4,clrDodgerBlue=5,clrMagenta=6;
    static int checks;
    static void Check(bool condition,string message) { checks++;if(!condition) throw new Exception(message); }
    public static string Run() {
        ElliotTableRowData frame=new ElliotTableRowData();
        ElliotTablePalette palette=new ElliotTablePalette();
        Check(ElliotTableFormatter.cellText(frame,4,5)=="未記録","missing timeframe");
        Check(ElliotTableFormatter.cellText(frame,2,5)=="未記録" && ElliotTableFormatter.cellText(frame,3,5)=="未記録","missing indicators");
        frame.hasData=true;frame.mainWave="3";frame.subWave="i";frame.originalWave="2";
        frame.isUptrend=0;frame.isBuy=1;frame.isConfirmed=0;frame.isAdded=1;
        frame.originalWaveIndex=2;frame.previousMotiveSubElliotIndex=3;
        frame.pointPipsDiff=-12.5;frame.hasPointPipsDiff=true;
        frame.pointFibonacciPercent=61.8;frame.hasPointFibonacciPercent=true;
        frame.pointFibonacciExpansionPercent=161.8;frame.hasPointFibonacciExpansionPercent=true;
        frame.pointRate=1.23456;frame.hasPointRate=true;
        string text=ElliotTableFormatter.cellText(frame,4,5);
        Check(text.Contains("[3副]") && text.Contains("【未】") && text.Contains("★▼3.i[2]"),"saved wave and states");
        Check(text.Contains("[F61.8%]") && !text.Contains("[FE"),"F uses original even index, not current main wave");
        Check(text.Contains("<-12.5p>") && text.EndsWith("1.23456"),"signed pips and symbol price precision");
        Check(ElliotTableFormatter.cellColor(frame,1,palette)==clrAqua && ElliotTableFormatter.cellColor(frame,4,palette)==clrWhite,"added point white has priority");
        frame.isAdded=0;Check(ElliotTableFormatter.cellColor(frame,4,palette)==clrDodgerBlue,"unconfirmed BUY blue despite downward wave");
        frame.isConfirmed=1;Check(ElliotTableFormatter.cellColor(frame,4,palette)==clrAqua,"confirmed BUY aqua");
        frame.isBuy=0;Check(ElliotTableFormatter.cellColor(frame,4,palette)==clrHotPink,"confirmed SELL pink");
        frame.isConfirmed=0;Check(ElliotTableFormatter.cellColor(frame,4,palette)==clrMagenta,"unconfirmed SELL magenta");
        frame.isAdded=-1;Check(ElliotTableFormatter.cellColor(frame,4,palette)==clrSilver,"unknown point state is not invented");
        frame.originalWaveIndex=3;frame.originalWave="3";frame.previousMotiveSubElliotIndex=0;
        text=ElliotTableFormatter.cellText(frame,4,5);
        Check(text.Contains("[FE161.8%]") && !text.Contains("[F61.8%]"),"FE uses original odd index");
        Check(!text.Contains("副]") && !text.Contains("[3]"),"zero preceding wave and unchanged original omitted");
        frame.originalWaveIndex=1;text=ElliotTableFormatter.cellText(frame,4,5);
        Check(!text.Contains("[F"),"wave one has no F/FE display");
        frame.originalWaveIndex=2;frame.hasPointFibonacciPercent=false;
        Check(ElliotTableFormatter.cellText(frame,4,5).Contains("[F未記録]"),"missing F is not zero percent");
        frame.originalWaveIndex=-1;
        Check(ElliotTableFormatter.cellText(frame,4,5).Contains("[F/FE未記録]"),"unknown original index not inferred from label");
        frame.originalWaveIndex=2;frame.hasPointFibonacciPercent=true;frame.pointFibonacciPercent=0;
        Check(ElliotTableFormatter.cellText(frame,4,5).Contains("[F0.0%]"),"recorded zero percent retained");
        frame.isEma200Buy=0;frame.isEma200Sell=1;
        Check(ElliotTableFormatter.cellText(frame,2,5)=="SELL" && ElliotTableFormatter.cellColor(frame,2,palette)==clrHotPink,"EMA independent SELL");
        frame.isEma200Sell=0;
        Check(ElliotTableFormatter.cellText(frame,2,5)=="NONE" && ElliotTableFormatter.cellColor(frame,2,palette)==clrWhite,"EMA NONE distinct from missing");
        frame.isEma200Buy=-1;
        Check(ElliotTableFormatter.cellText(frame,2,5)=="未記録" && ElliotTableFormatter.cellColor(frame,2,palette)==clrSilver,"EMA missing flag not NONE");
        frame.isEma200Buy=1;frame.isEma200Sell=1;
        Check(ElliotTableFormatter.cellText(frame,2,5)=="判定不能" && ElliotTableFormatter.cellColor(frame,2,palette)==clrSilver,"contradictory EMA flags are not BUY");
        frame.isPriceMovementValid=0;
        Check(ElliotTableFormatter.cellText(frame,3,5)=="判定不能" && ElliotTableFormatter.cellColor(frame,3,palette)==clrSilver,"saved invalid movement");
        frame.isPriceMovementValid=1;frame.priceMovementLevel=3;
        frame.hasPriceMovementActivityRatio=true;frame.priceMovementActivityRatio=1.375;
        Check(ElliotTableFormatter.cellText(frame,3,5)=="活発 1.38" && ElliotTableFormatter.cellColor(frame,3,palette)==clrDodgerBlue,"active movement and two decimals");
        frame.priceMovementLevel=2;frame.priceMovementActivityRatio=0;
        Check(ElliotTableFormatter.cellText(frame,3,5)=="通常 0.00" && ElliotTableFormatter.cellColor(frame,3,palette)==clrWhite,"zero activity is recorded");
        frame.hasPriceMovementActivityRatio=false;
        Check(ElliotTableFormatter.cellText(frame,3,5).Contains("未記録"),"missing activity not zero");
        frame.priceMovementLevel=-1;
        Check(ElliotTableFormatter.cellText(frame,3,5)=="未記録" && ElliotTableFormatter.cellColor(frame,3,palette)==clrSilver,"missing movement level not invalid");
        frame.mainWave="B";frame.subWave=null;frame.originalWave=null;frame.originalWaveIndex=0;
        Check(ElliotTableFormatter.waveText(frame,0)=="▼B","null subwave produces no trailing dot");
        string nullLabels=ElliotTableFormatter.cellText(frame,4,5);
        Check(!nullLabels.Contains("B.") && !nullLabels.Contains("[]"),"null subwave and original wave add no punctuation");
        frame.subWave="";frame.originalWave="";
        Check(ElliotTableFormatter.cellText(frame,4,5)==nullLabels,"empty and null optional labels are equivalent");
        frame.mainWave=null;
        Check(ElliotTableFormatter.waveText(frame,0)=="▼—","null main wave is explicitly unknown");
        frame.mainWave="";
        Check(ElliotTableFormatter.waveText(frame,0)=="▼—","empty main wave uses the same unknown label");
        return "PASS "+checks+" table assertions";
    }
'''
        adapted += "\n}"
        output = run_csharp(adapted, "[TableFixture]::Run()\n")
        self.assertRegex(output, r"PASS \d+ table assertions")

    def test_production_formatter_with_saved_missing_and_long_labels(self):
        source = DRAWER.read_text(encoding="utf-8-sig")
        adapted = "using System;using System.Globalization;\n" + frame_fixture() + table_fixture() + r'''
public class M5ObservationHistoryRecord {
    public long id,barTime,jstTime,captureTime;
    public M5ObservationHistoryFrame[] frames=new M5ObservationHistoryFrame[7];
    public M5ObservationHistoryRecord() { for(int i=0;i<7;i++) frames[i]=new M5ObservationHistoryFrame(); }
}
public class TooltipFixture {
    static int StringLen(string value) { return value.Length; }
    static string StringSubstr(string value,int start,int count) { return value.Substring(start,count); }
    static int ArraySize(string[] value) { return value.Length; }
    static class TimeUtil {
        public static string formatYyyymmddhhmiss(long value) {
            return new DateTime(1970,1,1).AddSeconds(value).ToString("yyyy/MM/dd HH:mm:ss",CultureInfo.InvariantCulture);
        }
    }
    static int checks;
    static void Check(bool condition,string message) { checks++; if(!condition) throw new Exception(message); }
    static void AllFrames(string value) {
        foreach(string frame in new string[]{"MN1","W1","D1","H4","H1","M15","M5"}) Check(value.Contains("\n"+frame+" "),"missing "+frame);
    }
    public static string Run() {
        checks=0;
        long stamp=(long)(new DateTime(2026,11,25,11,35,0)-new DateTime(1970,1,1)).TotalSeconds;
        Check(ElliotPanelSavedAdapter.timeText(stamp)=="2026/11/25 11:35:00","chart date format includes seconds");
        M5ObservationHistoryRecord record=new M5ObservationHistoryRecord { id=1,barTime=1795500000,jstTime=1795525200,captureTime=1795500012 };
        foreach(M5ObservationHistoryFrame frame in record.frames) { frame.hasData=true;frame.mainWave="3";frame.subWave="i";frame.isUptrend=0;frame.isBuy=1; }
        string text=formatTooltip(record);
        Check(text.Length<=159,"tooltip size"); AllFrames(text);
        Check(text.Contains("▼3.i"),"wave direction from saved wave");
        Check(!text.Contains("▲"),"analysis BUY must not replace downward wave");
        Check(text.Contains("JST "),"saved JST preferred");
        Check(text.Contains("取得 SRV "),"capture time separated");
        foreach(M5ObservationHistoryFrame frame in record.frames) { frame.mainWave=new string('3',100);frame.subWave=new string('i',100); }
        text=formatTooltip(record); Check(text.Length<=159,"long label size"); AllFrames(text);
        Check(text.Contains("…"),"long labels visibly shortened");
        foreach(M5ObservationHistoryFrame frame in record.frames) frame.hasData=false;
        record.jstTime=0;record.captureTime=0;text=formatTooltip(record);
        Check(text.Length<=159,"missing fields size");AllFrames(text);
        Check(text.Contains("未記録"),"missing values explicit");Check(!text.Contains("1970"),"unknown timestamp not epoch");
        Check(text.Contains("SRV "),"server fallback labelled");
        record.id=0;text=formatTooltip(record);
        Check(text.Contains("記録なし"),"missing observation");Check(!text.Contains("MN1"),"missing observation not invented");
        return "PASS "+checks+" tooltip assertions";
    }
'''
        adapted += extracted_methods(source, ("formatTooltip",))
        adapted += "\nstatic class M5ObservationWaveFormatter {\n"
        formatter = DRAWER.with_name("M5ObservationWaveFormatter.mqh").read_text(encoding="utf-8-sig")
        adapted += extracted_methods(formatter, ("waveText", "waveColor")).replace(
            "ElliotTablePalette palette;", "ElliotTablePalette palette=new ElliotTablePalette();") + "\n}\n"
        adapted += "\nstatic class ElliotPanelSavedAdapter {\n"
        adapted += saved_adapter_methods((
            "frameName", "fillTableRow", "timeText",
        )) + "\n}\n}"
        output = run_csharp(adapted, "[TooltipFixture]::Run()\n")
        self.assertRegex(output, r"PASS \d+ tooltip assertions")


if __name__ == "__main__":
    unittest.main()
