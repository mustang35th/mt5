"""Exercise the production shared Elliott panel with a small MQL API substitute.

The syntax adapter preserves panel state and layout branches. Only MT5's chart
object API and font metrics are substituted; native compilation is checked
separately with MetaEditor.
"""

import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_chart_view_cache import chart_view_fixture
from Common.test_m5_observation_history_reader import gap_methods, wave_snapshot_fixture
from Common.test_m5_observation_history_reader import (
    ROOT, block_end, code_only, resolve_audit_settings, method, run_csharp, table_fixture, extracted_methods,
    table_renderer_source, table_layout_fixture, frame_fixture, strength_fixture, observation_drawer_source, saved_adapter_methods, oscillator_adapter_fixture, parent_fixture,
    registry_fixture, text_fit_cache_fixture, navigation_fixture, saved_panel_cache_fixture,
)


DRAW = ROOT / "Include/Mstng/Draw"


def syntax(source):
    """Adapt MQL scalar/reference/array syntax without changing branches."""
    # Update timing is exercised separately with a deterministic clock.
    source = re.sub(r"ElliotUpdateDetailScope \w+\([^;]+\);", "", source)
    source = re.sub(r"DrawSyncScope syncScope\(sync\w+\);", "", source)
    source = source.replace("DrawSyncTiming::findObject", "ObjectFind")
    source = re.sub(r"\bconst\s+", "", source)
    source = re.sub(r"\b(datetime|color|ENUM_ELLIOT_PANEL_ACTION|ENUM_ELLIOT_PANEL_ANALYSIS_MODE|ENUM_TIMEFRAMES)\b",
                    lambda match: "long" if match[1] == "datetime" else "int", source)
    source = source.replace("::", ".").replace("NULL", "null")
    source = re.sub(r"\bDrawChartObjectRegistry\s*\*", "DrawChartObjectRegistry ", source)
    source = re.sub(r"\bdelete\s+((?:this\.(?:elements\.)?|fromElements\.)\w+)\s*;", r"\1 = null;", source)
    source = re.sub(r"\b(\w+)\s*&\s*(\w+)", r"\1 \2", source)
    source = re.sub(r"\b(\w+)\s+(\w+)\[\]\s*=\s*\{", r"\1[] \2 = new \1[] {", source)
    source = re.sub(r"\b(string|int|double|bool|long|Elliot\w+|M5\w+)\s+(\w+)\[\]", r"\1[] \2", source)
    source = re.sub(r"\b(string|int|bool|long|double)\s+(\w+)\[(\d+|statistics\w+)\]\s*;",
                    r"\1[] \2 = new \1[\3];", source)
    source = re.sub(r"C'(\d+),(\d+),(\d+)'",
                    lambda match: str(int(match[1]) + 256 * int(match[2]) + 65536 * int(match[3])), source)
    source = re.sub(r"\b(Elliot\w+)\s+(\w+)\s*;", r"\1 \2 = new \1();", source)
    source = re.sub(r"TextGetSize\(([^,]+),\s*(\w+),\s*(\w+)\)",
                    r"TextGetSize(\1, out \2, out \3)", source)
    return source


def draw_scope_source():
    return (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotDrawScope.mqh").read_text(encoding="utf-8-sig")


def scoped_class_fixture(source, name):
    """Keep scope batching logic; map MQL automatic destruction to IDisposable."""
    opening = re.search(r"\bclass " + name + r"\s*\{", source).end() - 1
    body = source[opening + 1:block_end(code_only(source), opening)]
    body = re.sub(r"\b(?:public|protected|private)\s*:", "", body)
    body = re.sub(r"~" + name + r"\s*\(\)", "void Dispose()", body)
    body = re.sub(r"\bDrawElliotPanel\s*\*", "DrawElliotPanel ", body)
    body = re.sub(r"\bDrawChartRedrawBatch\s+(\w+)\s*;",
                  r"DrawChartRedrawBatch \1 = new DrawChartRedrawBatch();", body)
    if name == "ZigZagElliotDrawBatch":
        body = body.replace("ZigZagElliotEventTiming *", "TimerTrace ") + """
    const string timerPanel="panel",timerViewCache="view",timerChartRedraw="redraw";
    public class TimerTrace {
        public string phases="";
        public void markTimer(string phase){phases+=phase+" ";}
    }
"""
    body = body.replace("DrawChartViewCache viewCache;", "DrawChartViewCache viewCache=new DrawChartViewCache();")
    body = syntax(body)
    body = re.sub(r"^(\s{4})(?=(?:static\s+)?(?:bool|void|string|int|long|" + name + r")\b[^\n;=]*\()",
                  r"\1public ", body, flags=re.M)
    for kind, field, value in re.findall(r"\b(long|int|bool)\s+" + name + r"::(\w+)\s*=\s*([^;]+);", source):
        body = re.sub(r"\bstatic " + kind + " " + field + ";",
                      "static " + kind + " " + field + "=" + value + ";", body)
    return "public class " + name + " : MqlApi, IDisposable {\n" + body + "\n}\n"


def saved_display_fixture(*signatures):
    """Run the saved-display entry points against each controller fixture's dependencies."""
    saved = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotSavedDisplays.mqh").read_text(encoding="utf-8-sig")
    result = ""
    for signature in signatures:
        name = signature.split("(")[0].split()[-1]
        result += signature + "{" + syntax(method(saved, name)) + "}\n"
    return result


def chart_change_layers_fixture(band_type, strength_type, panel_type):
    """Exercise the production layer order with the caller's chart doubles."""
    source = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotLayerController.mqh").read_text(encoding="utf-8-sig")
    return (f"void prepareChartChange({band_type} fromBand,bool fromPending,{strength_type} fromStrength){{"
            + syntax(method(source, "prepareChartChange")) + "}\n"
            + f"bool restoreAfterChartChange(bool fromNeedsRedraw,{strength_type} fromAlerts,{strength_type} fromStrength,{panel_type} fromPanel,bool fromKeptView=false){{"
            + syntax(method(source, "restoreAfterChartChange")) + "}\n"
            + saved_display_fixture(f"bool restoreFixedLayers(bool fromNeedsRedraw,{strength_type} fromStrength,{panel_type} fromPanel)")
            .replace("ZigZagElliotLayerController.", "this."))


def chart_event_fixture(owner, chart, strength, panel, band=None, clicks=False, recovery=False):
    """Exercise the chart event methods with the caller's existing MT5 doubles."""
    path = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Chart/ZigZagElliotChartEventController.mqh"
    source = path.read_text(encoding="utf-8-sig")
    names = ["completeRedraw"]
    if recovery:
        names.append("redrawRecoveredWaves")
    if band:
        names.append("processChartChange")
    if clicks:
        names.extend(("requestChartChange", "processObjectDelete", "processObjectClick"))
    result = ""
    for name in names:
        signature = re.search(r"static ((?:bool|void) " + name + r"\([^)]*\))", source)[1]
        signature = syntax(signature).replace("*", "")
        for kind, replacement in (("ElliotChartController", chart), ("ElliotAnalysisController", chart),
                                  ("CurrencyStrengthPairRankController", strength), ("DrawElliotPanel", panel),
                                  ("ZigZagElliotRankDeltaBandController", band or "object"),
                                  ("ZigZagElliotSavedDisplays", owner), ("ZigZagElliotObjectCleanup", "object"),
                                  ("ZigZagElliotEventTiming", "TimerTrace")):
            signature = signature.replace(kind, replacement)
        body = syntax(method(source, name)).replace("ElliotAll *", "ElliotAll ")
        body = body.replace("ZigZagElliotLayerController.", "this.")
        body = re.sub(r"(?:ulong phaseStarted = )?DrawSyncTiming\.(?:startPhase|markPhase)\([^;]*\);", "", body)
        if name in ("completeRedraw", "processChartChange"):
            body = strength_batch_scope(body, "fromStrength, fromChart")
        result += signature + "{" + body + "}\n"
    return result


def strength_batch_scope(body, arguments="this.currencyStrengthController, this.chartController"):
    """Map the local MQL batch lifetime to a C# using block, including early returns."""
    declaration = f"ZigZagElliotStrengthBatch strengthBatch({arguments});"
    if declaration not in body:
        raise AssertionError("Missing currency strength redraw scope")
    return body.replace(declaration, "using(var strengthBatch=new ZigZagElliotStrengthBatch("
                        + arguments + ")){") + "}"


def redraw_batch_fixture():
    source = (DRAW / "Chart/DrawChartRedrawBatch.mqh").read_text(encoding="utf-8-sig")
    return scoped_class_fixture(source, "DrawChartRedrawBatch")


def panel_data_fixture():
    source = (DRAW.parent / "Strength/Rank/CurrencyStrengthPeriodData.mqh").read_text(encoding="utf-8-sig")
    source += (DRAW / "Panel/ElliotPanelData.mqh").read_text(encoding="utf-8-sig")
    result = []
    for found in re.finditer(r"\bstruct (\w+)\s*\{", source):
        name = found[1]
        body = source[found.end():block_end(code_only(source), found.end() - 1)]
        fields = re.findall(r"^    (\w+)\s+(\w+)(?:\[(\d+)\])?;", body, re.M)
        declaration = f"public class {name} : MqlApi {{\n"
        initialize = ""
        for kind, field, count in fields:
            adapted = "long" if kind == "datetime" else "int" if kind == "color" else kind
            complex_value = kind.startswith("Elliot") or kind == "CurrencyStrengthPeriodData"
            if count:
                declaration += f"public {adapted}[] {field}=new {adapted}[{count}];\n"
                if complex_value:
                    initialize += f"for(int i=0;i<{count};i++) {field}[i]=new {adapted}();\n"
            else:
                default = '=""' if kind == "string" else f"=new {adapted}()" if complex_value else ""
                declaration += f"public {adapted} {field}{default};\n"
        declaration += f"public {name}() {{ {initialize} clear(); }}\n"
        if name == "CurrencyStrengthPeriodData":
            # MQL assigns these scalar-only structs by value, while the fixture uses classes.
            declaration += "public CurrencyStrengthPeriodData Copy(){return (CurrencyStrengthPeriodData)MemberwiseClone();}\n"
        if name == "ElliotPanelData":
            declaration += "public bool limitToH1() {" + syntax(method(body, "limitToH1")) + "}\n"
            declaration += "public int findFrameIndex(int fromTimeFrame) {" + syntax(method(body, "findFrameIndex")) + "}\n"
        if name == "ElliotPanelComparisonData":
            declaration += "public bool isDoubleCorrection() {" + syntax(method(body, "isDoubleCorrection")) + "}\n"
            declaration += "public bool isCorrectionTarget(int fromTimeFrame) {" + syntax(method(body, "isCorrectionTarget")) + "}\n"
        declaration += "public void clear() {" + syntax(method(body, "clear")) + "}\n}\n"
        result.append(declaration)
    return "\n".join(result)


def panel_layout_fixture():
    """Execute the production layout math independently of chart objects."""
    source = (DRAW / "Panel/ElliotPanelLayout.mqh").read_text(encoding="utf-8-sig")
    opening = re.search(r"\bclass ElliotPanelLayout\s*\{", source).end() - 1
    body = source[opening + 1:block_end(code_only(source), opening)]
    body = re.sub(r"\b(?:public|protected|private)\s*:", "", body)
    body = syntax(body)
    body = re.sub(r"^(\s{4})(?=(?:static\s+)?(?:bool|void|int|ElliotPanelLayout)\b[^\n;=]*\()",
                  r"\1public ", body, flags=re.M)
    body = re.sub(r"^(\s{4})((?:int|bool)(?:\[\])?\s+\w+(?:\s*=\s*[^;\n]+)?;)",
                  r"\1public \2", body, flags=re.M)
    body = body.replace("calculatePanel(ElliotPanelLayout fromLayout,", "calculatePanel(ref ElliotPanelLayout fromLayout,")
    body = body.replace("preparePanel(ElliotPanelLayout fromLayout,", "preparePanel(ref ElliotPanelLayout fromLayout,")
    body = body.replace("calculatePanel(fromLayout,", "calculatePanel(ref fromLayout,")
    body = body.replace("int fromSelectedIndex) {", "ref int fromSelectedIndex) {")
    body = body.replace("ElliotPanelControls fromControls", "DrawElliotPanel.ElliotPanelControls fromControls")
    body = body.replace("ElliotPanelRowSelection.", "DrawElliotPanel.ElliotPanelRowSelection.")
    return drawing_fixture("ElliotPanelColumnLayout") + "public class ElliotPanelLayout : MqlApi {\n" + body + "\n}\n"


API = r'''
public class MqlApi {
    static System.Collections.Generic.Dictionary<string,double> widths=new System.Collections.Generic.Dictionary<string,double>();
    public static bool GlobalVariableCheck(string key){return widths.ContainsKey(key);}
    public static double GlobalVariableGet(string key){return widths[key];}
    public static bool GlobalVariableTemp(string key){widths.Add(key,0);return true;}
    public static void GlobalVariableSet(string key,double value){widths[key]=value;}
    public const int PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,
        PERIOD_H4=16388,PERIOD_D1=16408,PERIOD_W1=32769,PERIOD_MN1=49153;
    public const int clrNONE=-1,clrOrange=14,MQL_PROGRAM_NAME=1;
    public static string programName="ZigZagElliot";
    public static string MQLInfoString(int key){return programName;}
    public const int clrSilver=1,clrWhite=2,clrAqua=3,clrHotPink=4,clrDodgerBlue=5,clrMagenta=6,
        clrDeepSkyBlue=7,clrPlum=8,clrSlateGray=9,clrWhiteSmoke=10,clrGray=11,clrGold=12,clrYellow=13;
    public const int OBJ_LABEL=1,OBJ_RECTANGLE_LABEL=2,OBJ_BUTTON=3,CORNER_LEFT_UPPER=0,
        ANCHOR_LEFT_UPPER=0,ANCHOR_UPPER=1,ANCHOR_RIGHT_UPPER=2,BORDER_FLAT=0;
    public const int OBJPROP_CORNER=1,OBJPROP_ANCHOR=2,OBJPROP_XDISTANCE=3,OBJPROP_YDISTANCE=4,
        OBJPROP_COLOR=5,OBJPROP_FONTSIZE=6,OBJPROP_BACK=7,OBJPROP_SELECTABLE=8,OBJPROP_HIDDEN=9,
        OBJPROP_ZORDER=10,OBJPROP_FONT=11,OBJPROP_TEXT=12,OBJPROP_TOOLTIP=13,OBJPROP_XSIZE=14,
        OBJPROP_YSIZE=15,OBJPROP_BGCOLOR=16,OBJPROP_BORDER_TYPE=17,OBJPROP_SELECTED=18,
        OBJPROP_STATE=19,OBJPROP_BORDER_COLOR=20,OBJPROP_TIMEFRAMES=21;
    public const long OBJ_NO_PERIODS=0,OBJ_ALL_PERIODS=-1;
    public const int CHART_WIDTH_IN_PIXELS=1,CHART_HEIGHT_IN_PIXELS=2;
    public static int Width=1400,Height=800;
    public const int panelHiddenCleanup=1,panelDirty=2,panelResized=3,panelAuditDue=4,panelRowRetained=5,panelLiveChanged=6,panelComparisonChanged=7,panelClockChanged=8,panelLiveRetained=9,panelReplaceFront=10,panelReplaceMissing=11;
    public static class DrawChartActivity {
        public static bool background;
        public static bool deferPanel(){return background;}
        public static bool complete;
        public static void panelDrawn(bool success){complete=success;}
        public static void noticeInteraction(){background=false;}
    }
    public class DrawWorkload {
        public static int builds,skips,buttons,cleanups;
        public static int retained,liveRetained;
        public static void recordCheck(int detail){if(detail==panelHiddenCleanup) cleanups++;if(detail==panelRowRetained)retained++;if(detail==panelLiveRetained)liveRetained++;}
        public static void recordPanelBuild(ulong started){builds++;}
        public static void recordPanelFront(){}
        public static void recordPanelReplace(){}
        public static void recordPanelDeleted(){}
        public static void recordPanelFail(){}
        public static void recordPanelSkip(){skips++;}
        public static void recordButtonWrites(){buttons++;}
    }
    public static long ChartID() { return 42; }
    public class ChartObject {
        public int kind;
        public long paintOrder;
        public bool visible=true;
        public Dictionary<int,long> numbers=new Dictionary<int,long>();
        public Dictionary<int,string> texts=new Dictionary<int,string>();
    }
    public static Dictionary<string,ChartObject> Objects=new Dictionary<string,ChartObject>();
    public static string FailName="",FailSuffix="";
    public static string FailSetName="";
    public static int FailSetProperty=-1;
    public static int CreateCalls,CreatedCount,DeleteCalls,DeletedCount,BulkDeleteCalls,SetIntegerCalls,SetStringCalls,RedrawCalls,DrawPasses,DrawPassesAtRedraw;
    public static List<string> Events=new List<string>();
    static long nextPaintOrder;
    public static void ResetCounts() {
        CreateCalls=CreatedCount=DeleteCalls=DeletedCount=BulkDeleteCalls=SetIntegerCalls=SetStringCalls=RedrawCalls=0;
        DrawPasses=DrawPassesAtRedraw=0;Events.Clear();
    }
    public static long ChartGetInteger(long chart,int property,int subwindow=0) {
        return property==CHART_WIDTH_IN_PIXELS ? Width : Height;
    }
    public static int statisticsChecks,backgroundChecks;
    public static int ObjectFind(long chart,string name) {
        if(name.Contains("Statistics"))statisticsChecks++;
        else if(name.EndsWith("Background"))backgroundChecks++;
        return Objects.ContainsKey(name) ? 0 : -1;
    }
    public static bool ObjectCreate(long chart,string name,int kind,int subwindow,long time,double price) {
        CreateCalls++;
        if(name==FailName || (FailSuffix.Length>0 && name.EndsWith(FailSuffix,StringComparison.Ordinal))) return false;
        if(!Objects.ContainsKey(name)) { Objects.Add(name,new ChartObject { kind=kind,paintOrder=++nextPaintOrder });CreatedCount++;Events.Add("create:"+name); }
        return true;
    }
    public static bool ObjectSetInteger(long chart,string name,int property,long value) {
        SetIntegerCalls++;
        if(name==FailSetName && property==FailSetProperty) return false;
        if(property==OBJPROP_TIMEFRAMES) Events.Add((value==OBJ_NO_PERIODS ? "hide:" : "show:")+name);
        if(!Objects.ContainsKey(name)) return false;
        ChartObject item=Objects[name];
        if(property==OBJPROP_TIMEFRAMES) {
            bool visible=value!=OBJ_NO_PERIODS;
            // MT5 reintroduces a hidden object into the paint order when it
            // becomes visible; click priority (ZORDER) does not prevent cover.
            if(visible && !item.visible) item.paintOrder=++nextPaintOrder;
            item.visible=visible;
        }
        item.numbers[property]=value;return true;
    }
    public static bool ObjectSetInteger(long chart,string name,int property,bool value) {
        return ObjectSetInteger(chart,name,property,value ? 1L : 0L);
    }
    public static bool ObjectSetString(long chart,string name,int property,string value) {
        SetStringCalls++;
        if(name==FailSetName && property==FailSetProperty) return false;
        if(!Objects.ContainsKey(name)) return false;Objects[name].texts[property]=value;return true;
    }
    public static int BulkDeleteError,LastError;
    public static bool FailBulkDelete;
    public static void ResetLastError(){LastError=0;}
    public static int GetLastError(){return LastError;}
    public static int ObjectsDeleteAll(long chart,string prefix,int subwindow=0,int type=-1) {
        BulkDeleteCalls++;
        if(FailBulkDelete) return -1;
        if(BulkDeleteError!=0){LastError=BulkDeleteError;return 0;}
        string[] names=Objects.Keys.Where(value=>value.StartsWith(prefix,StringComparison.Ordinal)).ToArray();
        foreach(string name in names) Objects.Remove(name);DeletedCount+=names.Length;return names.Length;
    }
    public static bool ObjectDelete(long chart,string name) {
        DeleteCalls++;bool removed=Objects.Remove(name);if(removed) { DeletedCount++;Events.Add("delete:"+name); }return removed;
    }
    public static void ChartRedraw(long chart=0) { RedrawCalls++;DrawPassesAtRedraw=DrawPasses;Events.Add("redraw"); }
    public static string[] CoveredTextNames(string prefix) {
        List<string> covered=new List<string>();
        foreach(KeyValuePair<string,ChartObject> pair in Objects) {
            ChartObject item=pair.Value;
            if(!pair.Key.StartsWith(prefix,StringComparison.Ordinal) || !item.visible || (item.kind!=OBJ_LABEL && item.kind!=OBJ_BUTTON)) continue;
            long x=item.numbers[OBJPROP_XDISTANCE],y=item.numbers[OBJPROP_YDISTANCE];
            if(item.kind==OBJ_BUTTON) { x+=item.numbers[OBJPROP_XSIZE]/2;y+=item.numbers[OBJPROP_YSIZE]/2; }
            else {
                if(item.numbers[OBJPROP_ANCHOR]==ANCHOR_RIGHT_UPPER) x-=StringLen(item.texts[OBJPROP_TEXT])*4;
                else if(item.numbers[OBJPROP_ANCHOR]!=ANCHOR_UPPER) x+=StringLen(item.texts[OBJPROP_TEXT])*4;
                y+=6;
            }
            foreach(ChartObject rectangle in Objects.Values) {
                if(!rectangle.visible || rectangle.kind!=OBJ_RECTANGLE_LABEL || rectangle.paintOrder<=item.paintOrder) continue;
                long left=rectangle.numbers[OBJPROP_XDISTANCE],top=rectangle.numbers[OBJPROP_YDISTANCE];
                long width=rectangle.numbers[OBJPROP_XSIZE],height=rectangle.numbers[OBJPROP_YSIZE];
                if(width>2 && height>2 && x>=left && x<left+width && y>=top && y<top+height) { covered.Add(pair.Key);break; }
            }
        }
        return covered.ToArray();
    }
    public static int MathMin(int first,int second) { return Math.Min(first,second); }
    public static int MathMax(int first,int second) { return Math.Max(first,second); }
    public static double MathMax(double first,double second) { return Math.Max(first,second); }
    public static int ArraySize<T>(T[] values) { return values.Length; }
    public static int ArrayResize<T>(ref T[] values,int length,int reserve=0) { Array.Resize(ref values,length);return length; }
    public static void ArrayFree<T>(ref T[] values) { values=new T[0]; }
    public static void ArrayRemove<T>(ref T[] values,int start,int count) {
        values=values.Take(start).Concat(values.Skip(start+count)).ToArray();
    }
    public static int StringLen(string value) { return value==null ? 0 : value.Length; }
    public static int StringFind(string value,string needle) { return value.IndexOf(needle,StringComparison.Ordinal); }
    public static string StringSubstr(string value,int start,int count) { return value.Substring(start,count); }
    public static string StringSubstr(string value,int start) { return value.Substring(start); }
    public static long StringToInteger(string value) { return long.Parse(value,CultureInfo.InvariantCulture); }
    public static string IntegerToString(long value) { return value.ToString(CultureInfo.InvariantCulture); }
    public static string DoubleToString(double value,int digits) { return value.ToString("F"+digits,CultureInfo.InvariantCulture); }
    public static string StringFormat(string format,int value) {
        return format.Replace("%+d",value.ToString("+0;-0;+0",CultureInfo.InvariantCulture))
            .Replace("%d",IntegerToString(value));
    }
    public static string StringFormat(string format,double value) {
        return format.Replace("%.1f",DoubleToString(value,1)).Replace("%.2f",DoubleToString(value,2));
    }
    public const int TERMINAL_SCREEN_DPI=99;
    public static long TerminalInfoInteger(int property) { return 96; }
    public static int StringCompare(string left,string right) { return String.CompareOrdinal(left,right); }
    public static int MeasureCalls;
    public static bool TextSetFont(string face,int size) { return true; }
    public static bool TextGetSize(string text,out uint width,out uint height) {
        MeasureCalls++;
        width=(uint)StringLen(text)*8;height=12;return true;
    }
    public static T Clone<T>(T value) { return (T)CloneValue(value); }
    static object CloneValue(object value) {
        if(value==null) return null;
        Type type=value.GetType();
        if(type.IsValueType || type==typeof(string)) return value;
        Array array=value as Array;
        if(array!=null) {
            Array result=(Array)array.Clone();
            for(int i=0;i<array.Length;i++) result.SetValue(CloneValue(array.GetValue(i)),i);
            return result;
        }
        object copy=Activator.CreateInstance(type);
        foreach(System.Reflection.FieldInfo field in type.GetFields(System.Reflection.BindingFlags.Public|System.Reflection.BindingFlags.Instance))
            field.SetValue(copy,CloneValue(field.GetValue(value)));
        return copy;
    }
}
public class TimeUtil {
    public static string formatRecordedTime(long fromTime) {
        return fromTime <= 0 ? "未記録" : formatYyyymmddhhmiss(fromTime);
    }
    public static string formatYyyymmddhhmiss(long value) {
        return new DateTime(1970,1,1).AddSeconds(value).ToString("yyyy/MM/dd HH:mm:ss",CultureInfo.InvariantCulture);
    }
}
'''

PANEL_API = API.replace("public class TimeUtil {", """public class TimeUtil {
    public static string convertTimeFrameToString(int frame){
        return frame==16408 ? "D1" : frame>=16385 ? "H"+(frame-16384) : "M"+frame;
    }""")



def statistics_fixture():
    """Run the embedded catalog and cache with only symbol/string API substitutions."""
    result = ""
    for name in ("ElliotWaveStatisticsData", "ElliotH4WaveStatisticsData", "ElliotWaveStatistics"):
        source = (ROOT / "Include/Mstng/Analysis" / (name + ".mqh")).read_text(encoding="utf-8-sig")
        opening = re.search(r"\bclass " + name + r"\s*\{", source).end() - 1
        body = source[opening + 1:block_end(code_only(source), opening)]
        body = re.sub(r"\b(?:public|protected|private)\s*:", "", body)
        body = body.replace("string values[23][5];", "string[,] values = new string[23,5];")
        body = re.sub(r"this.values\[([^]]+)\]\[([^]]+)\]", r"this.values[\1,\2]", body)
        body = syntax(body)
        body = body.replace("StringToUpper(this.symbol)", "StringToUpper(ref this.symbol)")
        body = re.sub(r"StringSplit\(([^,]+), ([^,]+), (\w+)\)", r"StringSplit(\1, \2, out \3)", body)
        body = re.sub(r"^(\s{4})(?=(?:static\s+)?(?:void|string|int|" + name + r")\b[^\n;=]*\()",
                      r"\1public ", body, flags=re.M)
        if name == "ElliotWaveStatistics":
            body += r'''
    const int SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2;
    static void StringToUpper(ref string value) { value=value.ToUpperInvariant(); }
    static int StringSplit(string value,char delimiter,out string[] parts) { parts=value.Split(delimiter);return parts.Length; }
    static string SymbolInfoString(string symbol,int field) {
        if(symbol=="USDJPY.test") return field==SYMBOL_CURRENCY_BASE ? "USD" : "JPY";
        return "";
    }
'''
        result += "public class " + name + " : MqlApi {\n" + body + "\n}\n"
    return result


def h4_reference_fixture():
    """Exercise the production reference formatter; substitute scalar/array APIs only."""
    source = (DRAW / "Panel/ElliotPanelRangeReference.mqh").read_text(encoding="utf-8-sig")
    body = syntax(method(source.replace("static color fill", "static int fill"), "fill"))
    body = body.replace("ArrayResize(fromLabels, 4)", "ArrayResize(ref fromLabels, 4)")
    h4 = (DRAW / "Panel/ElliotPanelH4RangeReference.mqh").read_text(encoding="utf-8-sig")
    delegate = syntax(method(h4, "fill")).replace("fromLabels, fromTooltip)", "ref fromLabels, ref fromTooltip)")
    return r'''
public class ElliotPanelRangeReference : MqlApi {
    const double EMPTY_VALUE=2147483647;
    static bool MathIsValidNumber(double value) { return !Double.IsNaN(value) && !Double.IsInfinity(value); }
    static double StringToDouble(string value) { return double.Parse(value,CultureInfo.InvariantCulture); }
    static double MathAbs(double value) { return Math.Abs(value); }
    public static int fill(ElliotTableRowData fromRow,ElliotWaveStatistics fromStatistics,
        int fromTimeFrame,string fromSource,ref string[] fromLabels,ref string fromTooltip) {
''' + body + r'''
    }
}
public class ElliotPanelH4RangeReference : MqlApi {
    const double EMPTY_VALUE=2147483647;
    static bool MathIsValidNumber(double value) { return !Double.IsNaN(value) && !Double.IsInfinity(value); }
    static double StringToDouble(string value) { return double.Parse(value,CultureInfo.InvariantCulture); }
    public static string warningText(ElliotTableRowData fromRow,ElliotWaveStatistics fromStatistics) {
''' + syntax(method(h4, "warningText")) + r'''
    }
    public static void fill(ElliotTableRowData fromRow,ElliotWaveStatistics fromStatistics,
        string fromSource,ref string[] fromLabels,ref string fromTooltip) {
''' + delegate + "}\n}\n"


def correction_filter_fixture():
    source = (DRAW / "Panel/ElliotPanelCorrectionFilter.mqh").read_text(encoding="utf-8-sig")
    values = re.search(r"ELLIOT_PANEL_CORRECTION_FILTERS\[\] = (\{[^}]+\})", source)[1]
    methods = extracted_methods(source, ("count", "valueAt", "isCompact", "label", "orderText"))
    return ("public class ElliotPanelCorrectionFilter : MqlApi {"
            "static int[] ELLIOT_PANEL_CORRECTION_FILTERS=" + values + ";"
            "enum Period {PERIOD_D1=16408,PERIOD_H4=16388,PERIOD_H1=16385,PERIOD_M15=15}"
            "static string EnumToString(int frame){return ((Period)frame).ToString();}"
            + methods.replace("ENUM_TIMEFRAMES", "int") + "}\n")


def controls_fixture(source):
    opening = source.index("{", source.index("class ElliotPanelControls"))
    body = syntax(source[opening + 1:block_end(code_only(source), opening)])
    body = body.replace("public:", "").replace("private:", "")
    body = body.replace("bool fromRedraw)", "ref bool fromRedraw)").replace(", fromRedraw);", ", ref fromRedraw);")
    body = re.sub(r"^    (?=(?:bool|int|void|ElliotPanelControls)\b)", "    public ", body, flags=re.M)
    return "public class ElliotPanelControls : MqlApi {\n" + body + "}\n"


def drawing_fixture(name):
    folder = DRAW / "Panel"
    if name.endswith("View") or name in ("ElliotPanelHeaderLayout", "ElliotPanelComparisonButtons", "ElliotPanelRowAppearance"):
        folder /= "View"
    elif name in ("ElliotPanelColumnLayout", "ElliotStatisticsTableLayout"):
        folder /= "Table"
    source = (folder / (name + ".mqh")).read_text(encoding="utf-8-sig")
    if name == "ElliotPanelDrawState":
        for key, value in re.findall(r"^const ulong (elliotPanel\w+) = (\d+);", source, re.M):
            source = source.replace(key, value)
    opening = source.index("{", source.index("class " + name))
    body = syntax(source[opening + 1:block_end(code_only(source), opening)])
    body = body.replace("public:", "").replace("private:", "")
    body = re.sub(r"^    (?=(?:bool|void|string|DrawChartObjectRegistry)\b)", "    public ", body, flags=re.M)
    body = re.sub(r"^    (?=(?:static (?:void|int)|int) \w+\()", "    public ", body, flags=re.M)
    if name in ("ElliotPanelBackgroundCheck", "ElliotStatisticsBackgroundCheck", "ElliotPanelDeletions"):
        body = body.replace("GetTickCount64()", "DrawChartObjectRegistry.registryTick")
        body = re.sub(r"DrawAuditBudget (\w+);", r"DrawAuditBudget \1=new DrawAuditBudget();", body)
        body = body.replace("DrawAuditBudget", "DrawChartObjectRegistry.DrawAuditBudget")
        body = body.replace("DrawObjectAuditSchedule.", "DrawChartObjectRegistry.DrawObjectAuditSchedule.")
    if name == "ElliotPanelTableView":
        body = body.replace("DrawObjectAuditSchedule.", "DrawChartObjectRegistry.DrawObjectAuditSchedule.")
        body = body.replace("ElliotPanelFrame lastFrames[8];", "ElliotPanelFrame[] lastFrames=new ElliotPanelFrame[8];")
    if name == "ElliotPanelDeletions":
        body = resolve_audit_settings(body).replace("GetMicrosecondCount()", "DrawChartObjectRegistry.registryMicros")
        body = body.replace("string[] names;", "string[] names=new string[0];")
        body = re.sub(r"Array(Resize|Free|Remove)\(this.names", r"Array\1(ref this.names", body)
    body = body.replace("string[] labels;", "string[] labels=null;")
    body = body.replace("ArrayResize(labels, 4)", "ArrayResize(ref labels, 4)")
    body = body.replace('source, labels, tooltip)', 'source, ref labels, ref tooltip)')
    if name in ("ElliotStatisticsTableLayout", "ElliotStatisticsTableView", "ElliotStatisticsBackgroundCheck"):
        layout = (DRAW / "Panel/Table/ElliotStatisticsTableLayout.mqh").read_text(encoding="utf-8-sig")
        sizes = re.search(r"enum ENUM_ELLIOT_STATISTICS_SIZE\s*\{([^}]+)\}", layout)[1]
        body = "    const int " + sizes.strip() + ";\n" + body
    return "public class " + name + " : MqlApi {\n" + body + "}\n"


def subwave_warning_fixture():
    source = (DRAW.parent / "Common/H1SubwaveWarning.mqh").read_text(encoding="utf-8-sig")
    util = (DRAW.parent / "Util/StringUtil.mqh").read_text(encoding="utf-8-sig")
    limit = re.search(r"H1SubwaveWarning::limit = (\d+);", source)[1]
    body = syntax(extracted_methods(source, ["isTarget", "warningIndex", "thresholdText"]))
    body = body.replace("StringUtil.toRoman(", "toRoman(")
    return ("public class H1SubwaveWarning : MqlApi {\nconst int limit=" + limit + ";\n"
            + "static string toRoman(int value) {" + syntax(method(util, "toRoman")) + "}\n" + body + "}\n")


def panel_fixture():
    source = (DRAW / "Panel/DrawElliotPanel.mqh").read_text(encoding="utf-8-sig")
    opening = re.search(r"\bclass DrawElliotPanel\s*\{", source).end() - 1
    body = source[opening + 1:block_end(code_only(source), opening)]
    body = body.replace("~DrawElliotPanel()", "void Dispose()")
    body = re.sub(r"\b(?:public|protected|private)\s*:", "", body)
    body = syntax(body)
    body = re.sub(r"^(\s{4})(?=(?:static\s+)?(?:bool|void|string|int|long|DrawElliotPanel)\b[^\n;=]*\()",
                  r"\1public ", body, flags=re.M)
    body = body.replace("GetMicrosecondCount()", "DrawChartObjectRegistry.registryMicros")
    body = body.replace("ElliotPanelLayout.preparePanel(fromLayout,", "ElliotPanelLayout.preparePanel(ref fromLayout,")
    body = body.replace("            fromSelectedIndex);", "            ref fromSelectedIndex);")
    # Side-by-side fallback replaces the layout as well as returning a selected row.
    body = body.replace("prepareLayout(ElliotPanelData fromData, ElliotPanelLayout fromLayout, int fromSelectedIndex,",
                        "prepareLayout(ElliotPanelData fromData, ref ElliotPanelLayout fromLayout, ref int fromSelectedIndex,")
    body = body.replace("this.prepareLayout(data, layout, selectedIndex,", "this.prepareLayout(data, ref layout, ref selectedIndex,")
    state = drawing_fixture("ElliotPanelDataState")
    state = re.sub(r"^    (?=ElliotPanel(?:Comparison)?Data )", "    public ", state, flags=re.M)
    body += state
    body += drawing_fixture("ElliotPanelContent").replace("    static bool ", "    public static bool ")
    # MQL DTO assignments copy values, including fixed arrays. C# fixture DTOs
    # are reference types, so clone only these assignment boundaries.
    body = re.sub(r"(this\.(?:dataState\.)?(?:liveData|savedData|liveComparison|savedComparison)\s*=\s*)(fromData)(\s*;)", r"\1Clone(\2)\3", body)
    body = body.replace("prepareDisplayData(ElliotPanelData fromData)", "prepareDisplayData(out ElliotPanelData fromData)")
    body = body.replace("this.prepareDisplayData(data);", "this.prepareDisplayData(out data);")
    body = body.replace("this.dataState.getDisplayData(this.controls);", "Clone(this.dataState.getDisplayData(this.controls));")
    body += drawing_fixture("ElliotPanelRowSelection")
    body += drawing_fixture("ElliotPanelDeletions")
    body += drawing_fixture("ElliotPanelDrawState").replace("DrawObjectAuditSchedule.", "DrawChartObjectRegistry.DrawObjectAuditSchedule.").replace("GetTickCount64()", "DrawChartObjectRegistry.registryTick").replace("restoreSize(int fromWidth, int fromHeight)",
                                                            "restoreSize(ref int fromWidth, ref int fromHeight)")
    body = body.replace("this.prepareLayout(data, layout, selected,", "this.prepareLayout(data, ref layout, ref selected,")
    body = body.replace("updateOffset(int fromOffset,", "updateOffset(ref int fromOffset,")
    body = body.replace("updateOffset(this.", "updateOffset(ref this.")
    body = body.replace("restoreSize(this.panelWidth, this.panelHeight)", "restoreSize(ref this.panelWidth, ref this.panelHeight)")
    body += drawing_fixture("ElliotPanelWarningBuilder") + drawing_fixture("ElliotPanelWidthPreference")
    body += drawing_fixture("ElliotStatisticsTableLayout") + drawing_fixture("ElliotStatisticsTableView")
    resolver = drawing_fixture("ElliotPanelDisplayDataResolver").replace("    static bool ", "    public static bool ")
    resolver = resolver.replace("    static ElliotPanelData ", "    public static ElliotPanelData ")
    resolver = re.sub(r"(\bdata\s*=\s*)(fromSaved|fromComparison\.(?:original|corrected))(\s*;)",
                      r"\1Clone(\2)\3", resolver)
    # Ownership prefix creation and validation are exercised by the cleanup fixture.
    names = (DRAW / "Panel/ElliotPanelObjectName.mqh").read_text(encoding="utf-8-sig")
    body += ("public class ElliotPanelObjectName : MqlApi { public static string rowPrefix(string fromPrefix,int fromTimeFrame){"
             + syntax(method(names, "rowPrefix")) + "}}")
    # Count only the header view, not the panel method that delegates to it.
    body += re.sub(r"^    int ", "    public int ", drawing_fixture("ElliotPanelHeaderLayout"), flags=re.M)
    body += drawing_fixture("ElliotPanelComparisonButtons")
    header = drawing_fixture("ElliotPanelHeaderView")
    header = re.sub(r"(void drawHeader\([^)]*\)\s*\{)", r"\1 DrawPasses++;", header)
    body += drawing_fixture("ElliotPanelRowAppearance")
    body += resolver + header + drawing_fixture("ElliotPanelTableView")
    body += drawing_fixture("ElliotPanelMessage").replace("    static string ", "    public static string ")
    controls = (DRAW / "Panel/ElliotPanelControls.mqh").read_text(encoding="utf-8-sig")
    body += drawing_fixture("ElliotPanelClickHandler").replace("fromLiveAvailable, this.redraw)", "fromLiveAvailable, ref this.redraw)")
    body += correction_filter_fixture() + controls_fixture(controls)
    body += drawing_fixture("ElliotStatisticsTableState")
    body += drawing_fixture("ElliotStatisticsBackgroundCheck")
    body += drawing_fixture("ElliotPanelBackgroundCheck")
    body += drawing_fixture("ElliotPanelCheckSchedule").replace("GetTickCount64()", "DrawChartObjectRegistry.registryTick")
    body += resolve_audit_settings(drawing_fixture("ElliotPanelAuditPolicy"))
    body += drawing_fixture("ElliotPanelElements") + drawing_fixture("ElliotPanelStatistics").replace(
        "    ElliotPanelStatistics()", "    public ElliotPanelStatistics()")
    body += drawing_fixture("ElliotPanelGeneration").replace("    ElliotPanelGeneration()", "    public ElliotPanelGeneration()")
    # The C# table fixture nests the shared value formatter inside ElliotTableFormatter.
    body += drawing_fixture("ElliotPanelDetailView").replace(
        "ElliotTableValueFormatter.", "ElliotTableFormatter.ElliotTableValueFormatter.")
    body += drawing_fixture("ElliotPanelStrengthView")
    enum_source = (DRAW / "Panel/ElliotPanelData.mqh").read_text(encoding="utf-8-sig") + controls
    constants = []
    for enum in re.finditer(r"\benum ENUM_ELLIOT_PANEL_(?:ACTION|ANALYSIS_MODE)\s*\{([^}]+)\}", code_only(enum_source)):
        next_value = 0
        for item in enum[1].split(","):
            item = item.strip()
            if not item:
                continue
            parts = item.split("=")
            if len(parts) == 2:
                next_value = int(parts[1].strip())
            constants.append(f"public const int {parts[0].strip()}={next_value};")
            next_value += 1
    return subwave_warning_fixture() + chart_view_fixture() + statistics_fixture() + h4_reference_fixture() + "public class DrawElliotPanel : MqlApi {\n" + "\n".join(constants) + body + "\n}\n"


def table_renderer_fixture():
    source = table_renderer_source()
    names = re.findall(r"\bstatic\s+(?:string|bool|int)\s+(\w+)\s*\(", source)
    methods = syntax(extracted_methods(source, names))
    overload = "public static bool setInteger(DrawChartObjectRegistry objects,long chart,string name,int property,bool value) { return setInteger(objects,chart,name,property,value ? 1L : 0L); }\n"
    return text_fit_cache_fixture() + table_layout_fixture(source) + "public class DrawElliotTable : MqlApi {\n" + methods + overload + "}\n"


PANEL_SETUP = r'''
public class PanelFixture : MqlApi {
    static DrawElliotPanel ActivePanel=null;
    static string PanelName(string suffix) { return ActivePanel.getObjectPrefix()+suffix; }
    static int checks;
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    static string Text(string name) { return Objects[name].texts[OBJPROP_TEXT]; }
    static long Number(string name,int property) { return Objects[name].numbers[property]; }
    static ElliotPanelData Data(string symbol,bool saved=false) {
        ElliotPanelData data=new ElliotPanelData { symbolName=symbol,digits=3,headerTime="JST 2026/11/25 12:00:00",
            savedTime=saved ? 1795500000L : 0L,rowCount=saved ? 7 : 8,canPrevious=saved,canNext=saved };
        int[] periods={PERIOD_MN1,PERIOD_W1,PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5,PERIOD_M1};
        string[] labels={"MN1","W1","D1","H4","H1","M15","M5","M1"};
        for(int i=0;i<data.rowCount;i++) {
            ElliotPanelFrame frame=data.frames[i];frame.timeFrame=periods[i];
            frame.row.timeFrameLabel=labels[i];frame.row.hasData=true;frame.row.mainWave="3";
            frame.row.isBuy=1;frame.row.isUptrend=0;frame.row.isConfirmed=1;frame.row.isAdded=0;
            frame.row.originalWaveIndex=1;frame.row.hasPointRate=true;frame.row.pointRate=159.234;
            frame.row.hasPointPipsDiff=true;frame.row.pointPipsDiff=0;
            frame.pointTime=1795499700;frame.pointJstTime=1795524900;
            if(!saved) { frame.extraCount=1;frame.extraLabels[0]="SMO";frame.extraValues[0]="+2"; }
        }
        data.strength.enabled=true;data.strength.status="";data.strength.title=saved ? "同M5の通貨強弱履歴" : "現在の通貨強弱";
        data.strength.baseCurrency="USD";data.strength.quoteCurrency="JPY";
        data.strength.longMedium.valid=true;data.strength.longMedium.baseRank=2;data.strength.longMedium.quoteRank=7;
        data.strength.longMedium.gap=5;data.strength.longMedium.comparable=true;data.strength.longMedium.delta=-2;
        return data;
    }
'''


def run_panel_csharp(source, script):
    """Resolve fixture labels against the production panel's active generation."""
    start = source.index("public class PanelFixture : MqlApi")
    body = source[start:]
    body = body.replace('DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");',
                        'DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");ActivePanel=panel;')
    body = re.sub(r'"Panel-([^"\r\n]+)"', r'PanelName("\1")', body)
    return run_csharp(source[:start] + body, script)


class ElliotPanelViewTests(unittest.TestCase):
    def test_h1_subwave_warning_tracks_displayed_analysis(self):
        source = self.panel_source() + PANEL_SETUP + r"""
    public static string Run() {
        Width=1600;Height=1100;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        var live=Data("USDJPY");
        live.status="H1値幅注意";
        var row=live.frames[4].row;
        row.subWave="v";row.subWaveIndex=5;
        live.frames[3].row.subWave="vii";live.frames[3].row.subWaveIndex=7;
        live.sourceTimeFrame=PERIOD_M1;panel.updateLive(live);
        Check(Text("Panel-Metadata").StartsWith("H1値幅注意"),"v passes");
        Check(Number("Panel-Row16388-ElliotSubWave",OBJPROP_COLOR)!=clrOrange,"H4 unchanged");
        row.subWave="vi";row.subWaveIndex=6;
        foreach(int tf in new[]{PERIOD_M1,PERIOD_M5,PERIOD_M15}){
            live.sourceTimeFrame=tf;panel.updateLive(live);panel.draw();
            Check(Number("Panel-Row16385-ElliotSubWave",OBJPROP_COLOR)==clrOrange,"vi warning");
            Check(Number("Panel-Row16385-ElliotMainWave",OBJPROP_COLOR)!=clrOrange,"only subwave");
            Check(Text("Panel-Metadata").StartsWith("H1副次波注意：3.vi / H1値幅注意"),"both warnings once");
            string tip=Objects["Panel-Row16385-ElliotSubWave"].texts[OBJPROP_TOOLTIP];
            Check(tip.Contains("vi（第6波）") && tip.Contains("v超") && tip.Contains("ENTRY制限なし"),"tooltip");
        }
        live.sourceTimeFrame=PERIOD_H1;panel.updateLive(live);
        Check(!Text("Panel-Metadata").Contains("H1副次波注意"),"H1 entry excludes H1 warning");
        var h4=live.frames[3].row;
        Check(Text("Panel-Metadata").StartsWith("H4副次波注意：3.vii"),"H1 entry monitors H4");
        h4.hasParentWave=true;h4.parentWaveIndex=3;h4.parentPipsDiff=329.9;panel.updateLive(live);
        Check(Text("Panel-Metadata").StartsWith("H4副次波注意：3.vii / H4値幅注意"),"both H4 warnings at P50");
        h4.parentPipsDiff=329.89;h4.subWave="v";h4.subWaveIndex=5;panel.updateLive(live);
        Check(!Text("Panel-Metadata").Contains("H4"),"below both H4 thresholds");
        h4.parentPipsDiff=340;h4.subWave="";panel.updateLive(live);
        Check(Text("Panel-Metadata").StartsWith("H4値幅注意"),"parent without subwave");
        h4.hasParentWave=false;panel.updateLive(live);
        Check(!Text("Panel-Metadata").Contains("H4"),"no fabricated range");
        h4.hasParentWave=true;h4.subWave="vii";h4.subWaveIndex=7;
        live.sourceTimeFrame=PERIOD_M5;row.hasData=false;panel.updateLive(live);
        Check(!Text("Panel-Metadata").Contains("副次波注意"),"no data");
        row.hasData=true;row.subWave="";row.subWaveIndex=0;panel.updateLive(live);
        Check(Number("Panel-Row16385-ElliotSubWave",OBJPROP_COLOR)!=clrOrange,"no subwave");
        var saved=Data("USDJPY",true);
        saved.frames[4].row.subWave="vii";saved.frames[4].row.mainWave="A";
        var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",barTime=saved.savedTime,correctionTimeFrame=PERIOD_H1};
        pair.original=Clone(saved);pair.corrected=Clone(saved);pair.corrected.frames[4].row.subWave="iii";
        saved.limitToH1();panel.showSaved(saved);panel.updateSavedComparison(pair);panel.draw();
        Check(Number("Panel-Row16385-ElliotSubWave",OBJPROP_COLOR)!=clrOrange,"corrected clears warning");
        Check(!Objects["Panel-Row16385-ElliotSubWave"].texts[OBJPROP_TOOLTIP].Contains("副次波注意"),"corrected tooltip reset");
        panel.onObjectClick("Panel-SavedOriginal");
        Check(Text("Panel-Metadata").StartsWith("H1副次波注意：A.vii"),"saved M5 displayed on H1");
        Check(Number("Panel-Row16385-ElliotSubWave",OBJPROP_COLOR)==clrOrange,"original restored");
        Width=1067;panel.draw();
        Check(Number("Panel-Row16385-Elliot",OBJPROP_COLOR)==clrOrange &&
            Objects["Panel-Row16385-Elliot"].texts[OBJPROP_TOOLTIP].Contains("第7波"),"combined cell");
        Width=1600;saved.savedAlertId=16;saved.sourceTimeFrame=PERIOD_M15;panel.showSaved(saved);
        Check(Number("Panel-Row16385-ElliotSubWave",OBJPROP_COLOR)==clrOrange,"saved alert");
        saved.sourceTimeFrame=PERIOD_H1;panel.showSaved(saved);
        Check(Number("Panel-Row16385-ElliotSubWave",OBJPROP_COLOR)!=clrOrange,"H1 alert excluded");
        Check(H1SubwaveWarning.warningIndex(-1,"ix")==9 && H1SubwaveWarning.warningIndex(-1,"?")==0
            && H1SubwaveWarning.warningIndex(7,"iii")==0,"label validation");
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_saved_h1_parent_reference_navigation_correction_and_frozen_alert(self):
        source = self.panel_source() + PANEL_SETUP + r"""
    public static string Run() {
        Width=1600;Height=1100;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        var live=Data("USDJPY");
        live.h1RangeThresholdText="P75 238.2p";live.h1RangeRemainingText="あと20.0p";
        panel.updateLive(live);
        var saved=Data("USDJPY",true);
        var h1=saved.frames[4].row;
        h1.hasParentWave=true;h1.parentWaveIndex=1;h1.parentPipsDiff=100;
        panel.showSaved(saved);
        Check(Text("Panel-StatisticsRemaining0")=="保存 H1親1","saved H1 parent");
        Check(Text("Panel-StatisticsRemaining1")=="値幅 100.0p","parent distance not latest leg");
        Check(Text("Panel-StatisticsRemaining2")=="参考P50 165.2p","parent 1 median");
        Check(Text("Panel-StatisticsRemaining3")=="あと65.2p","below reference");
        Check(Objects["Panel-StatisticsRemaining3"].texts[OBJPROP_TOOLTIP].Contains("保存当時までの統計ではありません"),"reference disclosure");
        saved.savedTime+=300;h1.parentWaveIndex=3;h1.parentPipsDiff=196;
        panel.updateSaved(saved);
        Check(Text("Panel-StatisticsRemaining3")=="到達 0.0p","next reaches parent 3 median");
        Check(Number("Panel-StatisticsRemaining3",OBJPROP_COLOR)==clrYellow,"reached color");
        var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",barTime=saved.savedTime,correctionTimeFrame=PERIOD_H1};
        pair.original=Clone(saved);pair.corrected=Clone(saved);
        pair.corrected.frames[4].row.parentWaveIndex=5;pair.corrected.frames[4].row.parentPipsDiff=152.6;
        saved.limitToH1();panel.showSaved(saved);panel.updateSavedComparison(pair);panel.draw();
        panel.onObjectClick("Panel-SavedComparison");
        Check(Text("Panel-StatisticsRemaining2")=="参考P50 142.6p","H1 chart corrected parent 5");
        Check(Text("Panel-StatisticsRemaining3")=="超過10.0p","corrected distance");
        panel.onObjectClick("Panel-SavedOriginal");
        Check(Text("Panel-StatisticsRemaining3")=="到達 0.0p","restored original");
        saved.savedTime-=300;h1.hasParentWave=false;panel.updateSaved(saved);
        Check(Text("Panel-StatisticsRemaining1")=="値幅 —" && Text("Panel-StatisticsRemaining2")=="参考P50 —","missing previous record clears values");
        h1.hasParentWave=true;h1.parentWaveIndex=4;panel.updateSaved(saved);
        Check(Text("Panel-StatisticsRemaining3")=="比較対象外","retracement not compared");
        h1.parentWaveIndex=3;h1.parentPipsDiff=195.99;panel.updateSaved(saved);
        Check(Text("Panel-StatisticsRemaining3")=="あと0.1p未満","sub-tenth gap");
        saved.savedAlertId=77;saved.h1RangeThresholdText="P90 382.7p";saved.h1RangeRemainingText="あと186.7p";
        panel.showSaved(saved);
        Check(Text("Panel-StatisticsRemaining2")=="閾値 P90 382.7p" && Text("Panel-StatisticsRemaining3")=="あと186.7p","alert keeps saved threshold");
        panel.showLive();
        Check(Text("Panel-StatisticsRemaining2")=="閾値 P75 238.2p","live keeps own threshold");
        panel.clear();
        return "PASS saved H1";
    }
}
"""
        self.assertIn("PASS saved H1", run_panel_csharp(source, "[PanelFixture]::Run()\n"))

    def test_h4_switch_reference_saved_missing_and_h1_restoration(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1000;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");
        live.frames[3].row.hasParentWave=true;live.frames[3].row.parentWaveIndex=1;live.frames[3].row.parentPipsDiff=100;
        panel.updateLive(live);
        Check(Text("Panel-StatisticsMainRow0Cell2")=="165.2","H1 default preserved");
        panel.onObjectClick("Panel-StatisticsFrameH4");
        Check(Text("Panel-StatisticsMainRow0Cell2")=="306.3","H4 native parent median");
        Check(Text("Panel-StatisticsRemaining1")=="値幅 100.0p","current parent range");
        Check(Text("Panel-StatisticsRemaining3")=="P50差 +206.3p","reference gap not forecast");
        Check(Text("Panel-StatisticsSubRow0Cell1")=="48","EXCLUDE shape count");
        Check(Text("Panel-StatisticsPeriod").Contains("EXCLUDE"),"filter visible");
        Check(Objects["Panel-StatisticsRemaining3"].texts[OBJPROP_TOOLTIP].Contains("売買閾値ではありません"),"reference meaning");
        panel.onObjectClick("Panel-StatisticsParent2");
        ElliotWaveStatistics expected=new ElliotWaveStatistics();expected.selectSymbol("USDJPY",PERIOD_H4);
        Check(Text("Panel-StatisticsSubRow0Cell2")==expected.getCell(false,3,"i",1),"H4 parent subset");
        panel.showSaved(Data("USDJPY",true));
        Check(Text("Panel-StatisticsRemaining1")=="値幅 —","old saved missing parent not filled from live");
        Check(Text("Panel-StatisticsMainRow0Cell2")=="306.3","saved keeps H4 selection");
        panel.showLive();panel.onObjectClick("Panel-StatisticsFrameH1");
        Check(Text("Panel-StatisticsMainRow0Cell2")=="165.2","H1 restored after H4");
        panel.onObjectClick("Panel-StatisticsFrameH4");
        live.frames[3].row.parentPipsDiff=400;panel.updateLive(live);
        Check(Text("Panel-StatisticsRemaining3")=="P50差 -93.7p","negative reference gap");
        live.frames[3].row.parentWaveIndex=2;panel.updateLive(live);
        Check(Text("Panel-StatisticsRemaining3")=="比較対象外","retracement not compared");
        panel.updateLive(Data("XAUUSD"));
        Check(Text("Panel-StatisticsStatus").Contains("集計なし"),"unsupported symbol not aliased");
        panel.updateLive(Data("USDJPY.test"));
        Check(Text("Panel-StatisticsMainRow0Cell2")=="306.3","H4 suffix resolution");
        panel.clear();Check(Objects.Count==0,"H4 buttons and tables cleaned");
        return "PASS H4 panel";
    }
}
'''
        self.assertIn("PASS H4 panel", run_panel_csharp(source, "[PanelFixture]::Run()\n"))

    def test_distributed_background_recovery(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1000;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.setDistributedChecks(true);panel.updateLive(Data("USDJPY"));
        statisticsChecks=backgroundChecks=0;panel.draw();
        Check(statisticsChecks==56 && backgroundChecks==10,"full layout check");
        DrawWorkload.buttons=0;
        statisticsChecks=backgroundChecks=0;DrawChartObjectRegistry.registryTick+=2000;panel.draw();
        Check(backgroundChecks==3,"one fixed background and two rows");
        Check(DrawWorkload.buttons==0,"stable redraw skips button writes");
        Check(statisticsChecks==11,"one column on both tables");
        statisticsChecks=backgroundChecks=0;
        DrawWorkload.skips=DrawWorkload.builds=0;
        for(int i=0;i<4;i++){DrawChartObjectRegistry.registryTick+=100;panel.draw();}
        Check(DrawWorkload.skips==4 && DrawWorkload.builds==0,"skip complete idle panel build");
        Check(backgroundChecks==0 && statisticsChecks==0,"no background queries during short bursts");
        ObjectDelete(0,"Panel-StatisticsSubRow1Cell0Background");
        DrawChartObjectRegistry.registryTick+=10000;
        for(int i=0;i<5;i++){DrawChartObjectRegistry.registryTick+=2000;panel.draw();}
        Check(!Objects.ContainsKey("Panel-StatisticsSubRow1Cell0Background"),"no independent background over text");
        DrawChartObjectRegistry.registryTick+=2000;panel.draw();
        Check(Objects.ContainsKey("Panel-StatisticsSubRow1Cell0Background") && CoveredTextNames(panel.getObjectPrefix()).Length==0,"full cycle restores layer order");
        ObjectDelete(0,"Panel-Row1-Background");
        DrawChartObjectRegistry.registryTick+=10000;
        for(int i=0;i<4;i++){DrawChartObjectRegistry.registryTick+=2000;panel.draw();}
        Check(Objects.ContainsKey("Panel-Row1-Background") && CoveredTextNames(panel.getObjectPrefix()).Length==0,"row recovery within four draws");
        foreach(string key in new[]{"Background","HeaderBackground"}){
            DrawChartObjectRegistry.registryTick+=2000;panel.draw();
            string before=panel.getObjectPrefix();
            ObjectDelete(0,before+key);
            DrawChartObjectRegistry.registryTick+=2000;panel.draw();DrawChartObjectRegistry.registryTick+=2000;panel.draw();
            Check(panel.getObjectPrefix()!=before && Objects.ContainsKey(panel.getObjectPrefix()+key)
                && CoveredTextNames(panel.getObjectPrefix()).Length==0,"alternating audit repairs "+key);
        }
        DrawChartObjectRegistry.registryTick+=2000;panel.draw();Width++;statisticsChecks=backgroundChecks=0;DrawChartObjectRegistry.registryTick+=2000;panel.draw();
        Check(backgroundChecks==10,"chart resize checks both backgrounds and all rows");
        DrawChartObjectRegistry.registryTick+=2000;panel.draw();statisticsChecks=backgroundChecks=0;panel.showLive();
        Check(backgroundChecks==10,"view switch forces full audit");
        string current=panel.getObjectPrefix();
        ObjectDelete(0,current+"HeaderBackground");
        panel.noticePanelDeletion(current+"HeaderBackground");
        panel.draw();
        Check(panel.getObjectPrefix()!=current,"current-generation notice bypasses throttle");
        current=panel.getObjectPrefix();
        ObjectDelete(0,current+"Title");
        DrawChartObjectRegistry.registryTick+=7000;panel.draw();
        Check(!Objects.ContainsKey(current+"Title"),"stable panel skips early audit");
        ObjectDelete(0,current+"Close");
        panel.noticePanelDeletion(current+"Close");panel.draw();
        Check(Objects.ContainsKey(current+"Close")&&!Objects.ContainsKey(current+"Title"),"targeted button recovery");
        DrawChartObjectRegistry.registryTick+=10000;panel.draw();
        Check(Objects.ContainsKey(current+"Title"),"title repaired without notification");
        Objects[current+"Expand"].numbers[OBJPROP_STATE]=1;
        panel.onObjectClick(current+"Expand");
        Check(Number(panel.getObjectPrefix()+"Expand",OBJPROP_STATE)==0,"clicked button reset");
        DrawWorkload.builds=0;
        Width++;panel.draw();panel.updateLive(Data("GBPUSD"));panel.setTopOffset(36);panel.draw();
        Check(DrawWorkload.builds==3,"resize, changed data and offset bypass skip");
        return "PASS";
    }
}'''
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_live_refresh_reuses_only_identical_panel_content(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1000;
        DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(true);
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        var live=Data("USDJPY");live.metadata="SRV 12:00";
        var comparison=new ElliotPanelComparisonData();
        panel.setDistributedChecks(true);panel.updateLiveComparison(comparison);panel.updateLive(live);
        DrawChartObjectRegistry.registryTick+=1000;panel.updateLive(live);
        DrawWorkload.builds=DrawWorkload.skips=0;
        DrawChartObjectRegistry.registryTick+=15000;panel.updateLiveComparison(comparison);panel.updateLive(live);
        DrawChartObjectRegistry.registryTick+=15000;live.headerTime="12:01";live.metadata="SRV 12:01";
        Check(panel.updateLive(live) && Text("Panel-Time")=="12:01" && Text("Panel-Metadata")==live.metadata,"clock only");
        Check(DrawWorkload.skips==2 && DrawWorkload.builds==0,"reuse body");
        DrawChartObjectRegistry.registryTick+=15000;panel.updateLive(live);
        Check(DrawWorkload.builds==1,"periodic recovery");
        DrawWorkload.liveRetained=0;
        DrawChartViewCache.invalidatePriceRange();
        live.frames[4].row.parentPipsDiff++;panel.updateLive(live);
        Check(DrawWorkload.liveRetained==7,"only changed live row drawn "+DrawWorkload.liveRetained);
        live.frames[4].jpyPipsText="45";panel.updateLive(live);
        live.strength.longMedium.delta++;panel.updateLive(live);
        comparison.reason="changed";panel.updateLiveComparison(comparison);panel.updateLive(live);
        Check(DrawWorkload.builds==5,"parent, conversion, strength and comparison invalidate reuse");
        comparison.available=true;comparison.symbolName="USDJPY";comparison.correctionTimeFrame=PERIOD_H1;
        comparison.original=Clone(live);comparison.corrected=Clone(live);
        comparison.corrected.frames[5].row.mainWave="5";
        panel.updateLiveComparison(comparison);panel.updateLive(live);
        DrawChartObjectRegistry.registryTick+=45000;panel.updateLive(live);
        DrawWorkload.retained=0;panel.onObjectClick("Panel-ComparisonOriginal");
        Check(DrawWorkload.retained==6 && Text("Panel-Row15-ElliotMainWave").Contains("3"),"retain only matching unaffected rows "+DrawWorkload.retained);
        DrawWorkload.retained=0;panel.onObjectClick("Panel-ComparisonCorrected");
        Check(DrawWorkload.retained==6 && Text("Panel-Row15-ElliotMainWave").Contains("5"),"restore corrected row");
        return "PASS";
    }
}'''
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_quiet_background_intervals_and_immediate_recovery(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1000;
        DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(true);
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        var live=Data("USDJPY");
        panel.setDistributedChecks(true);panel.updateLive(live);panel.draw();
        statisticsChecks=backgroundChecks=0;
        for(int i=1;i<=14;i++){
            DrawChartObjectRegistry.registryTick+=1000;
            live.headerTime="time "+i;
            Check(panel.updateLive(live) && Text("Panel-Time")==live.headerTime,"refresh data during quiet interval");
        }
        Check(backgroundChecks==0 && statisticsChecks==0,"no background audits in first fourteen seconds");
        DrawChartObjectRegistry.registryTick+=1000;panel.draw();
        Check(backgroundChecks==1,"fixed background at fifteen seconds");
        DrawChartObjectRegistry.registryTick+=5000;panel.draw();
        Check(backgroundChecks==3 && statisticsChecks==0,"two rows at twenty seconds");
        DrawChartObjectRegistry.registryTick+=10000;panel.draw();
        Check(backgroundChecks==4 && statisticsChecks>0,"next fixed and statistics at thirty seconds");
        DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(false);
        statisticsChecks=backgroundChecks=0;DrawChartObjectRegistry.registryTick+=2000;panel.draw();
        Check(backgroundChecks==3 && statisticsChecks>0,"ordinary rotation without notifications");
        DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(true);
        string prefix=panel.getObjectPrefix();
        ObjectDelete(0,prefix+"HeaderBackground");panel.noticePanelDeletion(prefix+"HeaderBackground");
        panel.draw();Check(panel.getObjectPrefix()!=prefix && Objects.ContainsKey(panel.getObjectPrefix()+"HeaderBackground"),
            "restore immediately on notification");
        return "PASS quiet backgrounds";
    }
}
'''
        self.assertIn("PASS quiet backgrounds", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_quiet_panel_uses_longer_checks_only_with_delete_events(self):
        source = self.panel_source().replace(
            "return Objects.ContainsKey(name) ? 0 : -1;",
            'Events.Add("find:"+name);return Objects.ContainsKey(name) ? 0 : -1;')
        source += PANEL_SETUP + r'''
    static bool Checked(string key) {return Events.Contains("find:"+PanelName(key));}
    public static string Run() {
        Width=1400;Height=1000;
        DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(true);
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        var live=Data("USDJPY");
        panel.setDistributedChecks(true);panel.updateLive(live);panel.draw();
        DrawChartObjectRegistry.registryTick+=17000;ResetCounts();
        live.headerTime="JST 2026/11/25 12:01:00";
        Check(panel.updateLive(live) && Text("Panel-Time")==live.headerTime,"live data changes still reach the panel");
        Check(!Checked("Close") && !Checked("Title") && !Checked("Time"),"quiet controls and header");
        DrawChartObjectRegistry.registryTick+=5000;ResetCounts();panel.draw();
        Check(Checked("Close") && !Checked("Title"),"button due after base plus fifteen seconds");
        DrawChartObjectRegistry.registryTick+=11000;ResetCounts();panel.draw();
        Check(!Checked("Title") && !Checked("Row15-ElliotMainWave"),"quiet title and table");
        DrawChartObjectRegistry.registryTick+=4000;ResetCounts();panel.draw();
        Check(Checked("Title") && !Checked("Row15-ElliotMainWave"),"title due after base plus thirty seconds");
        DrawChartObjectRegistry.registryTick+=26000;ResetCounts();panel.draw();
        Check(!Checked("Row15-ElliotMainWave"),"table not yet due");
        DrawChartObjectRegistry.registryTick+=4000;ResetCounts();panel.draw();
        Check(!Checked("Row15-ElliotMainWave"),"quiet table skips previous deadline");
        DrawChartObjectRegistry.registryTick+=30000;ResetCounts();panel.draw();
        Check(Checked("Row15-ElliotMainWave"),"table due after base plus ninety seconds");
        DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(false);
        DrawChartObjectRegistry.registryTick+=17000;ResetCounts();panel.draw();
        Check(Checked("Close") && Checked("Title"),"unsubscribed controls and title return to normal");
        DrawChartObjectRegistry.registryTick+=16000;ResetCounts();panel.draw();
        Check(Checked("Row15-ElliotMainWave"),"unsubscribed table returns to normal");
        return "PASS quiet panel";
    }
}
'''
        self.assertIn("PASS quiet panel", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_quiet_panel_resets_on_view_change_deletion_and_failed_drawing(self):
        source = self.panel_source().replace(
            "return Objects.ContainsKey(name) ? 0 : -1;",
            'Events.Add("find:"+name);return Objects.ContainsKey(name) ? 0 : -1;')
        source += PANEL_SETUP + r'''
    public static string Run() {
        DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(true);
        foreach(string cause in new[]{"scroll","fit","resize","delete","failure"}){
            DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
            var live=Data("USDJPY");
            panel.setDistributedChecks(true);panel.updateLive(live);panel.draw();
            if(cause=="scroll") DrawChartViewCache.invalidate();
            if(cause=="fit") DrawChartViewCache.invalidatePriceRange();
            if(cause=="resize") Width++;
            if(cause=="delete"){
                ObjectDelete(0,"Panel-Close");panel.noticePanelDeletion("Panel-Close");
                Check(panel.isDrawPending(),"notice requests recovery");
            }
            if(cause=="failure"){
                FailSetName="Panel-Time";FailSetProperty=OBJPROP_TEXT;live.headerTime="updated";
                Check(!panel.updateLive(live) && panel.isDrawPending(),"failed update requests recovery");
                FailSetName="";
            }
            DrawChartObjectRegistry.registryTick+=17000;ResetCounts();
            Check(panel.draw() && Events.Contains("find:"+PanelName("Title")),"ordinary title check after "+cause);
            Check(Objects.ContainsKey("Panel-Close") && Text("Panel-Time")==live.headerTime,"restored after "+cause);
            DrawChartObjectRegistry.registryTick+=1000;panel.draw();
            DrawChartObjectRegistry.registryTick+=16000;ResetCounts();panel.draw();
            Check(!Events.Contains("find:"+PanelName("Title")),"quiet again after "+cause);
            panel.Dispose();
        }
        return "PASS quiet recovery";
    }
}
'''
        self.assertIn("PASS quiet recovery", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_statistics_budget_resumes_at_unchecked_background(self):
        source = self.panel_source().replace('if(name.Contains("Statistics"))statisticsChecks++;',
            'if(name.Contains("Statistics")){statisticsChecks++;DrawChartObjectRegistry.registryMicros+=5000;}')
        source += PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1000;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.setDistributedChecks(true);panel.updateLive(Data("USDJPY"));panel.draw();
        ObjectDelete(0,"Panel-StatisticsSubRow3Cell0Background");
        for(int i=0;i<11;i++){
            DrawChartObjectRegistry.registryTick+=2000;
            DrawChartObjectRegistry.DrawAuditBudget.setActive(true);
            statisticsChecks=0;panel.draw();
            DrawChartObjectRegistry.DrawAuditBudget.setActive(false);
            if(i<10)Check(statisticsChecks==1,"single synchronous probe per slice");
        }
        Check(Objects.ContainsKey(panel.getObjectPrefix()+"StatisticsSubRow3Cell0Background"),"resumed final cell");
        return "PASS";
    }
}'''
        self.assertIn("PASS",run_panel_csharp(source,"[PanelFixture]::Run()"))

    def test_saved_rows_toggle_keeps_observations_and_restricts_details(self):
        source = self.panel_source() + PANEL_SETUP + r"""
    public static string Run() {
        Width=1400;Height=1400;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.enableWidthSwitch("rowTest");
        panel.updateLive(Data("USDJPY"));
        Check(!Objects.ContainsKey("Panel-SavedRows"),"no live toggle");
        var saved=Data("USDJPY",true);
        saved.frames[4].row.hasParentWave=true;
        saved.frames[4].row.parentWaveIndex=1;
        saved.frames[4].row.parentPipsDiff=100;
        panel.showSaved(saved);
        Check(!Objects.ContainsKey("Panel-SavedRows") && Objects.ContainsKey("Panel-Row5-TimeFrame"),"M1/M5 unchanged");
        foreach(int period in new[]{PERIOD_M15,PERIOD_H1,PERIOD_H4,PERIOD_D1}){
            panel.showLive();
            saved.observationPeriod=period;
            panel.showSaved(saved);
            Check(Text("Panel-SavedRows")=="M5まで" && !Objects.ContainsKey("Panel-Row5-TimeFrame"),"collapsed "+period);
            Check(Number("Panel-SavedRows",OBJPROP_XDISTANCE)+80<Number("Panel-Width",OBJPROP_XDISTANCE),"button order");
            foreach(var frame in saved.frames.Take(7)){
                Check(Objects.ContainsKey(PanelName("Row"+frame.timeFrame+"-TimeFrame"))==(frame.timeFrame>=period),"row cutoff");
            }
            Check(Text("Panel-StatisticsRemaining1")=="値幅 100.0p","hidden H1 still used");
            long height=Number("Panel-Background",OBJPROP_YSIZE);
            panel.onObjectClick("Panel-SavedRows");
            string label=saved.frames.First(frame=>frame.timeFrame==period).row.timeFrameLabel;
            Check(Text("Panel-SavedRows")==label+"まで" && Objects.ContainsKey("Panel-Row5-TimeFrame"),"expand");
            Check(Number("Panel-Background",OBJPROP_YSIZE)>height,"height tracks visible rows");
            panel.onObjectClick("Panel-Row5-TimeFrame");
            saved.savedTime+=86400;panel.showSaved(saved);
            Check(panel.getSelectedTimeFrame()==PERIOD_M5 && Text("Panel-SavedRows")==label+"まで","navigate expanded");
            var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",barTime=saved.savedTime,correctionTimeFrame=PERIOD_H1};
            pair.original=Clone(saved);pair.corrected=Clone(saved);
            pair.original.observationPeriod=pair.corrected.observationPeriod=PERIOD_CURRENT;
            panel.updateSavedComparison(pair);panel.draw();
            panel.onObjectClick("Panel-SavedComparison");
            Check(Text("Panel-SavedRows")==label+"まで" && Objects.ContainsKey("Panel-Row5-TimeFrame"),"corrected stays expanded");
            panel.onObjectClick("Panel-SavedRows");
            Check(panel.getSelectedTimeFrame()==period && Text("Panel-DetailTitle")=="波動詳細パネル｜"+label,"hidden selection falls back");
            panel.onObjectClick("Panel-SavedOriginal");
            panel.onObjectClick("Panel-Width");
            Check(Text("Panel-SavedRows")=="M5まで" && !Objects.ContainsKey("Panel-Row5-TimeFrame"),"width and original retain limit");
            panel.onObjectClick("Panel-Row49153-TimeFrame");
            panel.onObjectClick("Panel-SavedRows");
            panel.onObjectClick("Panel-SavedRows");
            Check(panel.getSelectedTimeFrame()==PERIOD_MN1,"upper selection retained");
        }
        saved.savedAlertId=45;panel.showSaved(saved);
        Check(!Objects.ContainsKey("Panel-SavedRows") && Objects.ContainsKey("Panel-Row5-TimeFrame"),"alert unaffected");
        saved.savedAlertId=0;saved.rowCount=0;panel.showSaved(saved);
        Check(!Objects.ContainsKey("Panel-SavedRows"),"empty observation");
        panel.clear();
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_compact_toggle_preserves_selection_and_chart_preference(self):
        source = self.panel_source() + PANEL_SETUP + r"""
    public static string Run() {
        Width=1400;Height=1200;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.enableWidthSwitch("chart1");
        var live=Data("USDJPY");
        live.frames[4].row.subWave="iii";live.frames[4].row.isAdded=1;
        live.frames[4].row.isConfirmed=0;live.frames[4].jpyPipsText="42.2p";
        live.h1RangeRemainingText="残り23.0p";
        var gmma=live.frames[4].row;
        gmma.hasGmmaTrendCount=true;gmma.gmmaTrendCount=1000;
        gmma.hasGmmaCrossCount=true;gmma.gmmaCrossCount=-1000;
        panel.updateLive(live);
        string trend="Panel-Row16385-GmmaTrend",cross="Panel-Row16385-GmmaCross";
        Check(Text("Panel-HeaderGmmaTrend")=="傾き" && Text("Panel-HeaderGmmaCross")=="交差","compact headings");
        Check(Text(trend)=="+1K" && Text(cross)=="-1K","compact limits");
        Check(Objects[trend].texts[OBJPROP_TOOLTIP].Contains("+1000")
            && Objects[cross].texts[OBJPROP_TOOLTIP].Contains("-1000"),"unabridged GMMA tooltips");
        Check(Number(trend,OBJPROP_COLOR)==clrAqua && Number(cross,OBJPROP_COLOR)==clrHotPink,"compact GMMA colors");
        Check(Number("Panel-Background",OBJPROP_XSIZE)==648 && Text("Panel-Width")=="通常幅","initial width");
        string wave="Panel-Row16385-ElliotMainWave";
        Check(Text(wave)=="▼3.iii" && Text(wave+"Pending")=="未" && Text(wave+"Added")=="★","flags and subwave");
        Check(Number(wave+"Pending",OBJPROP_COLOR)==clrYellow && Number(wave,OBJPROP_COLOR)!=clrYellow
            && Number(wave+"Added",OBJPROP_COLOR)==Number(wave,OBJPROP_COLOR),"only pending mark is yellow");
        Check(Number(wave+"Pending",OBJPROP_XDISTANCE)==Number(wave,OBJPROP_XDISTANCE)+Text(wave).Length*8
            && Number(wave+"Added",OBJPROP_XDISTANCE)==Number(wave+"Pending",OBJPROP_XDISTANCE)+8,"inline marks");
        string tip=Objects[wave].texts[OBJPROP_TOOLTIP];
        Check(tip.Contains("未確定") && tip.Contains("補完") && Objects[wave+"Pending"].texts[OBJPROP_TOOLTIP]==tip
            && Objects[wave+"Added"].texts[OBJPROP_TOOLTIP]==tip,"shared tooltip");
        Check(Text("Panel-Row15-ElliotMainWave")=="▼3" && Objects["Panel-Row15-ElliotMainWave"].texts[OBJPROP_TOOLTIP].Contains("確定状態：確定"),"confirmed without mark");
        Check(Objects["Panel-Row16385-ElliotMainWave"].texts[OBJPROP_TOOLTIP].Contains("159.234"),"point price");
        Check(Objects["Panel-Row16385-ElliotPips"].texts[OBJPROP_TOOLTIP].Contains("42.2"),"JPY tooltip");
        Check(!Objects.ContainsKey("Panel-Row16385-ElliotPrice") && !Objects.ContainsKey("Panel-Row16385-ParentFibonacci"),"no stale columns");
        Check(Objects.ContainsKey("Panel-Row16385-ParentPips") && Objects.ContainsKey("Panel-Row16385-ParentWave"),"parent");
        Check(!Objects.ContainsKey("Panel-StatisticsMainHeader1") && !Objects.ContainsKey("Panel-StatisticsSubHeader3"),"compact statistics");
        Check(Objects["Panel-StatisticsMainRow0Cell5"].texts[OBJPROP_TOOLTIP].Contains("平均"),"average tooltip");
        Check(Text("Panel-StatisticsMainRow0Cell2")=="165.2" && Text("Panel-StatisticsMainRow0Cell5")=="368.1","percentiles");
        panel.onObjectClick("Panel-StatisticsToggle");
        Check(Text("Panel-StatisticsRemaining3").Contains("残り23.0p"),"remaining visible while collapsed");
        panel.onObjectClick("Panel-StatisticsToggle");
        panel.onObjectClick(wave+"Pending");
        panel.onObjectClick("Panel-Width");
        Check(!Objects.ContainsKey("Panel-Row16385-ElliotMainWavePending") && !Objects.ContainsKey("Panel-Row16385-ElliotMainWaveAdded"),"no marks in full layout");
        Check(Number("Panel-Background",OBJPROP_XSIZE)==1044 && Text("Panel-Width")=="コンパクト","wide");
        Check(Objects.ContainsKey("Panel-Row16385-ParentFibonacci") && Objects.ContainsKey("Panel-StatisticsMainHeader1"),"restore columns");
        Check(panel.getSelectedTimeFrame()==PERIOD_H1 && Text("Panel-Expand").Contains("一覧"),"keep detail");
        Check(Text("Panel-HeaderGmmaCross")=="交差後" && Text(trend)=="+1000" && Text(cross)=="-1000","full GMMA restored");
        var history=Data("USDJPY",true);
        history.frames[4].row.hasGmmaTrendCount=true;history.frames[4].row.gmmaTrendCount=-999;
        history.frames[4].row.hasGmmaCrossCount=true;history.frames[4].row.gmmaCrossCount=1000;
        panel.showSaved(history);
        panel.onObjectClick("Panel-StatisticsFrameH4");
        panel.onObjectClick("Panel-Width");
        Check(Text("Panel-StatisticsFrameH4")=="[H4]" && Objects.ContainsKey("Panel-Previous") && Objects.ContainsKey("Panel-Next"),"saved controls");
        Check(Number("Panel-Background",OBJPROP_XSIZE)==648 && !Objects.ContainsKey("Panel-StatisticsSubHeader1"),"saved compact");
        Check(Text(trend)=="-999" && Text(cross)=="+1K" && Text("Panel-HeaderGmmaCross")=="交差","saved compact GMMA");
        Check(!Objects.ContainsKey("Panel-Row16385-ElliotPrice"),"removed expanded column");
        panel.onObjectClick("Panel-Width");
        panel.clear();
        panel=new DrawElliotPanel(0,"Panel-");ActivePanel=panel;
        panel.enableWidthSwitch("chart1");panel.updateLive(live);
        Check(Number("Panel-Background",OBJPROP_XSIZE)==1044,"restore same chart");
        panel.enableWidthSwitch("chart2");panel.updateLive(live);
        Check(Number("Panel-Background",OBJPROP_XSIZE)==648,"independent chart");
        Width=664;panel.draw();
        Check(Number("Panel-Background",OBJPROP_XSIZE)==640 && Objects.ContainsKey("Panel-HeaderElliotMainWave"),"minimum width");
        live.frames[4].row.subWave=new string('i',30);panel.updateLive(live);
        Check(Text("Panel-Row16385-ElliotMainWave").EndsWith("…") && Number("Panel-Row16385-ElliotMainWaveAdded",OBJPROP_XDISTANCE)+8
            <=Number("Panel-Row16385-ElliotFibonacci",OBJPROP_XDISTANCE),"keep marks inside narrow cell");
        live.frames[4].row.subWave="";live.frames[4].row.isConfirmed=1;panel.updateLive(live);
        Check(Text("Panel-Row16385-ElliotMainWave")=="▼3★" && !Objects.ContainsKey("Panel-Row16385-ElliotMainWavePending")
            && !Objects.ContainsKey("Panel-Row16385-ElliotMainWaveAdded"),"no stale marks after confirmation");
        var saved=Data("USDJPY",true);
        saved.frames[4].row.isConfirmed=-1;panel.showSaved(saved);
        Check(Text("Panel-Row16385-ElliotMainWave")=="▼3?","unknown confirmation");
        var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",barTime=saved.savedTime,correctionTimeFrame=PERIOD_H1};
        pair.original=Clone(saved);pair.corrected=Clone(saved);
        pair.corrected.frames[4].row.isConfirmed=0;pair.corrected.frames[4].row.isUptrend=1;
        panel.updateSavedComparison(pair);panel.draw();
        Check(Text("Panel-Row16385-ElliotMainWave")=="▲3" && Text("Panel-Row16385-ElliotMainWavePending")=="未"
            && !Objects.ContainsKey("Panel-Row16385-ElliotMainWaveAdded"),"corrected pending wave");
        panel.onObjectClick("Panel-SavedOriginal");
        Check(Text("Panel-Row16385-ElliotMainWave")=="▼3?" && !Objects.ContainsKey("Panel-Row16385-ElliotMainWavePending"),"restore saved original");
        panel.clear();
        return "PASS";
    }
}
"""
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_statistics_switch_symbol_parent_and_collapse_without_stale_objects(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1000;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.updateLive(Data("USDJPY"));
        Check(Objects.ContainsKey("Panel-StatisticsToggle"),"statistics toggle exists");
        Check(Objects.ContainsKey("Panel-StatisticsMainRow0Cell2"),"initially expanded");
        Check(Text("Panel-StatisticsMainRow0Cell2")=="165.2","USDJPY parent median");
        Check(Text("Panel-StatisticsMainHeader2")=="中央値" && Text("Panel-StatisticsMainMedianPercentile")=="（P50）","parent median two-line label");
        Check(Text("Panel-StatisticsSubMedianPercentile")=="（P50）","subwave median label");
        Check(Number("Panel-StatisticsMainRow0Cell2",OBJPROP_YDISTANCE)>Number("Panel-StatisticsMainMedianPercentile",OBJPROP_YDISTANCE)+16,"median label does not overlap values");
        Check(Objects["Panel-StatisticsMainHeader2"].texts[OBJPROP_TOOLTIP].Contains("50％"),"P50 explanation");
        Check(Objects["Panel-StatisticsSubHeader4"].texts[OBJPROP_TOOLTIP].Contains("75％"),"P75 explanation");
        Check(Text("Panel-StatisticsMainHeader5")=="P90" && Text("Panel-StatisticsSubHeader5")=="P90","P90 headers");
        Check(Objects["Panel-StatisticsSubHeader5"].texts[OBJPROP_TOOLTIP].Contains("90％"),"P90 explanation");
        Check(Text("Panel-StatisticsMainRow0Cell5")=="368.1" && Text("Panel-StatisticsSubRow0Cell5")=="227.1","parent and subwave P90 values");
        Check(Text("Panel-StatisticsSubRow0Cell2")=="114.9","USDJPY subwave median");
        Check(Objects.Keys.Count(x=>x.Contains("Statistics") && x.EndsWith("Background"))==54,"all header and data cells have backgrounds");
        Check(Number("Panel-StatisticsMainHeader2",OBJPROP_ANCHOR)==ANCHOR_UPPER,"header centered");
        Check(Number("Panel-StatisticsMainRow0Cell2",OBJPROP_ANCHOR)==ANCHOR_RIGHT_UPPER,"numeric value right aligned");
        Check(Number("Panel-StatisticsSubRow0Cell0",OBJPROP_ANCHOR)==ANCHOR_LEFT_UPPER,"wave name left aligned");
        Check(Number("Panel-StatisticsSubRow0Cell2Background",OBJPROP_BGCOLOR)!=Number("Panel-StatisticsSubRow1Cell2Background",OBJPROP_BGCOLOR),"alternating row colors");
        Check(Number("Panel-StatisticsMainRow0Cell2",OBJPROP_XDISTANCE)==Number("Panel-StatisticsMainRow0Cell2Background",OBJPROP_XDISTANCE)+Number("Panel-StatisticsMainRow0Cell2Background",OBJPROP_XSIZE)-5,"numeric right padding");
        Check(Objects["Panel-StatisticsSubRow0Cell2Background"].texts[OBJPROP_TOOLTIP]==Objects["Panel-StatisticsSubRow0Cell2"].texts[OBJPROP_TOOLTIP],"tooltip covers full cell");
        Check(CoveredTextNames(panel.getObjectPrefix()).Length==0,"table text is above cell backgrounds");
        ObjectDelete(0,"Panel-StatisticsSubRow1Cell5Background");panel.draw();
        Check(Objects.ContainsKey("Panel-StatisticsSubRow1Cell5Background") && CoveredTextNames(panel.getObjectPrefix()).Length==0,"missing P90 cell background restored behind text");
        panel.onObjectClick("Panel-StatisticsParent2");
        Check(Text("Panel-StatisticsParent2")=="[親3]","parent group selected");
        ElliotWaveStatistics expected=new ElliotWaveStatistics();expected.selectSymbol("USDJPY");
        Check(Text("Panel-StatisticsSubRow0Cell2")==expected.getCell(false,3,"i",1),"parent 3 subset");
        Check(Text("Panel-StatisticsSubRow0Cell5")==expected.getCell(false,3,"i",4),"parent 3 P90 subset");
        panel.showSaved(Data("EURUSD",true));
        Check(Text("Panel-StatisticsMainRow0Cell2")=="97.7","saved symbol used, not chart symbol");
        Check(Text("Panel-StatisticsParent2")=="[親3]","selection retained");
        Check(Objects["Panel-StatisticsMainRow0Cell2"].texts[OBJPROP_TOOLTIP].Contains("保存当時"),"historical scope explained");
        panel.showLive();
        Check(Text("Panel-StatisticsMainRow0Cell2")=="165.2","live symbol restored");
        panel.onObjectClick("Panel-StatisticsToggle");
        Check(!Objects.ContainsKey("Panel-StatisticsMainRow0Cell2") && !Objects.ContainsKey("Panel-StatisticsParent2"),"collapsed objects removed");
        Check(!Objects.ContainsKey("Panel-StatisticsMainMedianPercentile"),"second header line removed on collapse");
        Check(!Objects.Keys.Any(x=>x.Contains("Statistics") && x.EndsWith("Background")),"collapsed cell backgrounds removed");
        panel.onObjectClick("Panel-StatisticsToggle");
        panel.updateLive(Data("XAUUSD"));
        Check(Text("Panel-StatisticsStatus").Contains("集計なし"),"unsupported symbol explicit");
        Check(!Objects.ContainsKey("Panel-StatisticsMainRow0Cell2"),"previous symbol values removed");
        panel.updateLive(Data("USDJPY.test"));
        Check(Text("Panel-StatisticsMainRow0Cell2")=="165.2","broker suffix resolves by currency metadata");
        Height=400;panel.draw();
        Check(!Objects.ContainsKey("Panel-StatisticsMainRow0Cell2"),"short chart cannot draw overflowing statistics");
        Height=1000;panel.draw();
        Check(Objects.ContainsKey("Panel-StatisticsMainRow0Cell2"),"resize restores requested statistics");
        ResetCounts();panel.draw();
        Check(CreatedCount==0 && DeletedCount==0,"unchanged display reuses objects");
        panel.clear();
        Check(!Objects.Keys.Any(x=>x.StartsWith("Panel-")),"statistics cleaned with owner");
        return "PASS "+checks+" statistics assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ statistics assertions")

    def test_clear_sweeps_untracked_generations_and_preserves_other_owners(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"ZzePanel-12-");
        panel.updateLive(Data("USDJPY"));
        ObjectCreate(0,"ZzePanel-12-L0-StaleHeader",OBJ_LABEL,0,0,0);
        ObjectCreate(0,"ZzePanel-12-L1-StalePrevious",OBJ_BUTTON,0,0,0);
        ObjectCreate(0,"ZzePanel-123-Background",OBJ_RECTANGLE_LABEL,0,0,0);
        ObjectCreate(0,"User-Label",OBJ_LABEL,0,0,0);
        Check(panel.getOwnerPrefix()=="ZzePanel-12-","owner prefix is independent of generation");
        panel.clear();
        Check(Objects.Count==2 && Objects.ContainsKey("ZzePanel-123-Background") && Objects.ContainsKey("User-Label"),"only own tracked and untracked generations removed");
        panel.clear();
        DrawElliotPanel empty=new DrawElliotPanel(0,"");empty.clear();
        Check(Objects.Count==2,"repeated and empty-prefix cleanup preserves other objects");
        return "PASS ownership cleanup";
    }
}
'''
        self.assertIn("PASS ownership cleanup", run_csharp(source, "[PanelFixture]::Run()"))

    def test_hidden_panel_skips_repeated_cleanup_until_reopened(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.setDistributedChecks(true);
        LastError=1234;
        panel.setVisible(false);
        panel.draw();panel.requestBringToFront();
        Check(BulkDeleteCalls==1 && panel.canKeepFront(),"first empty sweep succeeds despite a stale error");
        panel.updateLive(Data("LIVE-A"));panel.setVisible(true);
        panel.onObjectClick("Panel-Row15-ElliotMainWave");
        panel.onObjectClick("Panel-Close");
        Check(!panel.isVisible() && Objects.Count==0 && BulkDeleteCalls==2,"close clears the reopened view");
        panel.beginDrawBatch();
        panel.updateLive(Data("LIVE-B"));panel.requestBringToFront();panel.draw();
        Check(!panel.isDrawPending() && panel.endDrawBatch() && BulkDeleteCalls==2,"hidden live refresh skips cleanup");
        panel.setVisible(true);
        Check(Text("Panel-Title").Contains("LIVE-B") && panel.getSelectedTimeFrame()==PERIOD_M15,"live selection survives close");

        var saved=Data("SAVED-A",true);saved.savedAlertId=42;
        panel.showSaved(saved);panel.onObjectClick("Panel-Row15-ElliotMainWave");
        panel.setVisible(false);
        saved.symbolName="SAVED-B";panel.updateSaved(saved);panel.updateLive(Data("LIVE-C"));
        panel.requestBringToFront();panel.setVisible(false);panel.draw();
        Check(BulkDeleteCalls==3 && DrawWorkload.cleanups==3 && Objects.Count==0,"hidden saved refresh skips cleanup");
        panel.setVisible(true);
        Check(panel.getSavedAlertId()==42 && panel.getSavedTime()==saved.savedTime && Text("Panel-Title").Contains("SAVED-B")
            && panel.getSelectedTimeFrame()==PERIOD_M15,"saved data and selection survive close");
        return "PASS hidden panel";
    }
}
'''
        self.assertIn("PASS hidden panel", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_hidden_panel_retries_failed_cleanup_and_always_clears_on_disposal(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.updateLive(Data("USDJPY"));
        ObjectCreate(0,"Panel-L0-Stale",OBJ_LABEL,0,0,0);
        FailBulkDelete=true;panel.setVisible(false);
        Check(panel.isDrawPending() && !panel.canKeepFront() && Objects.Count==1,"failed delete leaves stale generation pending");
        FailBulkDelete=false;BulkDeleteError=4001;panel.requestBringToFront();
        Check(BulkDeleteCalls==2 && panel.isDrawPending() && !panel.canKeepFront(),"zero with an error still needs retry");
        BulkDeleteError=0;panel.beginDrawBatch();panel.requestBringToFront();panel.requestBringToFront();
        Check(BulkDeleteCalls==2 && panel.endDrawBatch() && Objects.Count==0,"one retry at the end of the batch");
        panel.requestBringToFront();
        Check(BulkDeleteCalls==3 && !panel.isDrawPending() && panel.canKeepFront(),"successful retry ends cleanup");
        ObjectCreate(0,"Panel-L1-Stale",OBJ_LABEL,0,0,0);panel.clear();
        Check(BulkDeleteCalls==4 && Objects.Count==0,"explicit clear always sweeps");
        ObjectCreate(0,"Panel-L0-Stale",OBJ_LABEL,0,0,0);panel.Dispose();
        Check(BulkDeleteCalls==5 && DrawWorkload.cleanups==5 && Objects.Count==0,"shutdown always sweeps");
        return "PASS hidden retry";
    }
}
'''
        self.assertIn("PASS hidden retry", run_csharp(source, "[PanelFixture]::Run()"))

    def test_saved_details_can_use_space_beside_controls(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        Width=1920;Height=890;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData saved=Data("USDJPY",true);
        saved.frames[6].extraCount=8;
        for(int i=0;i<8;i++) { saved.frames[6].extraLabels[i]="Count"+i;saved.frames[6].extraValues[i]="+1"; }
        panel.setBottomReservedHeight(454);
        panel.showSaved(saved);
        Check(!Objects.ContainsKey("Panel-DetailTitle") && Number("Panel-Background",OBJPROP_XDISTANCE)==12,"default shared placement stays above reserved controls");
        panel.setDetailFallbackLeft(392);panel.draw();
        Check(Objects.ContainsKey("Panel-DetailTitle") && Objects.ContainsKey("Panel-ExtraValue7"),"fallback displays details, strength and all extras");
        Check(Number("Panel-Background",OBJPROP_XDISTANCE)==392 && Number("Panel-Background",OBJPROP_XSIZE)==1044,"right placement keeps ten pixel control gap and full panel width");
        Check(panel.containsPoint(400,20) && !panel.containsPoint(20,20),"hit bounds follow right placement");
        Check(Number("Panel-ExtraValue7",OBJPROP_YDISTANCE)<Number("Panel-Hint",OBJPROP_YDISTANCE),"last extra remains above hint");
        panel.setExpanded(false);
        Check(Number("Panel-Background",OBJPROP_XDISTANCE)==12 && !Objects.ContainsKey("Panel-DetailTitle"),"fold returns table to upper left");
        panel.setExpanded(true);panel.setBottomReservedHeight(82);panel.draw();
        Check(Number("Panel-Background",OBJPROP_XDISTANCE)==12 && Objects.ContainsKey("Panel-DetailTitle"),"collapsed controls allow details at upper left");
        panel.setBottomReservedHeight(454);Width=1000;panel.draw();
        Check(Number("Panel-Background",OBJPROP_XDISTANCE)==12 && !Objects.ContainsKey("Panel-DetailTitle"),"insufficient side width retains original layout");
        Width=1920;panel.draw();
        Check(Number("Panel-Background",OBJPROP_XDISTANCE)==392 && Objects.ContainsKey("Panel-DetailTitle"),"resize restores right details");
        panel.setDetailFallbackLeft(0);panel.draw();
        Check(Number("Panel-Background",OBJPROP_XDISTANCE)==12,"disabling fallback restores legacy placement");
        return "PASS "+checks+" side detail assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ side detail assertions")

    def test_message_priority_and_idle_return(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        var controls=new DrawElliotPanel.ElliotPanelControls();
        var layout=new ElliotPanelLayout();
        Check(DrawElliotPanel.ElliotPanelMessage.getMessage("",0)=="分析結果を待っています。","empty");
        Check(DrawElliotPanel.ElliotPanelMessage.getMessage("準備中",0)=="準備中","status");
        Check(DrawElliotPanel.ElliotPanelMessage.getMessage("準備中",1).Contains("一覧"),"small");
        controls.statisticsExpanded=true;controls.expanded=true;controls.savedMode=true;
        string hint=DrawElliotPanel.ElliotPanelMessage.getHint("移動",layout,controls,60);
        Check(hint.StartsWith("値幅統計") && hint.EndsWith("60秒無操作で現在へ戻ります"),"statistics first");
        layout.showStatistics=true;
        Check(DrawElliotPanel.ElliotPanelMessage.getHint("移動",layout,controls,0).StartsWith("詳細"),"details second");
        layout.showDetails=true;
        Check(DrawElliotPanel.ElliotPanelMessage.getHint("移動",layout,controls,0)=="移動","disabled return");
        controls.savedMode=false;
        Check(DrawElliotPanel.ElliotPanelMessage.getHint("移動",layout,controls,60)=="移動","live");
        Check(DrawElliotPanel.ElliotPanelMessage.getHint("",layout,controls,60).StartsWith("行をクリック"),"default");
        return "PASS";
    }
}
'''
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def panel_source(self):
        return ("using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
                + PANEL_API + registry_fixture() + table_fixture() + panel_data_fixture() + table_renderer_fixture()
                + panel_layout_fixture() + panel_fixture() + redraw_batch_fixture())

    def test_layout_size_and_column_boundaries_without_chart_objects(self):
        source = self.panel_source() + r'''
public class LayoutFixture : MqlApi {
    static int checks;
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    public static string Run() {
        ElliotPanelLayout layout=new ElliotPanelLayout();ResetCounts();
        Check(!layout.setChartSize(183,800),"chart width 183 leaves less than the minimum panel width");
        Check(!layout.setChartSize(184,103),"chart height 103 leaves less than the minimum available height");
        Check(layout.setChartSize(184,104),"minimum chart dimensions accept a 160 by 80 available panel");
        layout.calculate(8,true,0,false);
        Check(layout.panelLeft==12 && layout.panelTop==12 && layout.panelWidth==160 && layout.panelHeight==80 && !layout.showTable,"minimum panel bounds and hidden table");
        foreach(int width in new int[]{259,260,759,760}) {
            layout.setChartSize(width+24,1000);
            layout.calculate(8,true,0,false);
            int title=layout.titleWidth,nav=layout.navigationLeft;
            layout.reserveWidthButton(false);
            Check(layout.widthButtonLeft==0 && layout.titleWidth==title,"disabled width button");
            layout.reserveWidthButton(true);
            layout.reserveWidthButton(true);
            Check(layout.widthButtonLeft==(width<260?0:layout.getExpandLeft()-100),"width button threshold");
            Check(layout.titleWidth==title-(width<260?0:100),"reserve width once");
            Check(layout.navigationLeft==nav-(width<760?0:100),"stacked header keeps navigation");
        }
        foreach(int width in new int[]{639,640,759,760,827,828}) {
            Check(layout.setChartSize(width+24,1000),"valid chart width "+width);
            layout.calculate(8,true,0,true);
            Check(layout.panelWidth==width && layout.showTable==(width>=640) && layout.showDetails==(width>=640),"640-pixel list and details threshold: "+width);
            Check(layout.headerHeight==(width<760 ? 104 : 80),"760-pixel header threshold: "+width);
            Check(layout.detailColumns==(width<828 ? 2 : 3),"828-pixel detail column threshold: "+width);
            Check(layout.contentLeft==24 && layout.contentWidth==width-24,"content retains inner margins: "+width);
            int[] positions={0,32,80,124,236};int[] widths={32,48,44,0,width-476};
            for(int i=0;i<5;i++) Check(layout.columnXs[i]==positions[i] && layout.columnWidths[i]==widths[i],"stable column boundary "+width+"/"+i);
            Check(layout.gmmaColumnXs[0]==124 && layout.gmmaColumnXs[1]==180 && layout.gmmaColumnWidths[0]==56 && layout.gmmaColumnWidths[1]==56,"GMMA columns follow EMA with no movement gap");
        }
        foreach(int width in new int[]{639,640,647,648,649,680,1044}) {
            Check(layout.setChartSize(width+24,1000,12,12,true),"compact chart width "+width);
            layout.calculate(8,true,0,true);
            int actual=Math.Min(width,648);
            Check(layout.panelWidth==actual && layout.showTable==(width>=640),"compact availability and cap");
            Check(layout.gmmaColumnXs[0]==124 && layout.gmmaColumnXs[1]==164
                && layout.gmmaColumnWidths[0]==40 && layout.gmmaColumnWidths[1]==40,"compact GMMA columns");
            Check(layout.columnXs[4]==204 && layout.columnWidths[4]==actual-366,"compact wave width");
            Check(layout.parentColumnWidths[0]==56 && layout.parentColumnWidths[1]==0 && layout.parentColumnWidths[2]==82,
                "compact parent widths");
            Check(layout.parentColumnXs[0]==layout.columnXs[4]+layout.columnWidths[4]
                && layout.parentColumnXs[1]==layout.parentColumnXs[2]
                && layout.parentColumnXs[2]+82==layout.contentWidth,"compact columns meet both boundaries");
        }
        layout.setChartSize(1400,1000);layout.calculate(8,true,0,false);
        Check(layout.panelWidth==1044 && layout.panelHeight==342 && layout.tableTop==92 && layout.hintTop==334,"maximum width and eight-row collapsed panel geometry");
        Check(CreateCalls==0 && DeleteCalls==0 && BulkDeleteCalls==0 && SetIntegerCalls==0 && SetStringCalls==0 && RedrawCalls==0,"layout calculations have no chart-object side effects");
        return "PASS "+checks+" layout size assertions";
    }
}
'''
        self.assertRegex(run_csharp(source, "[LayoutFixture]::Run()\n"), r"PASS \d+ layout size assertions")

    def test_layout_height_boundaries_and_reused_result_clear_details(self):
        source = self.panel_source() + r'''
public class LayoutFixture : MqlApi {
    static int checks;
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    public static string Run() {
        ElliotPanelLayout layout=new ElliotPanelLayout();
        layout.setChartSize(984,564);layout.calculate(8,true,0,true);
        Check(layout.showDetails && layout.rowHeight==24 && layout.detailRowHeight==22 && layout.panelHeight==540,"full-height details fit exactly");
        Check(layout.detailTop==336 && layout.strengthTop==448 && layout.extrasTop==524,"details and strength retain their full-height positions");
        layout.setChartSize(984,563);layout.calculate(8,true,0,true);
        Check(layout.showDetails && layout.rowHeight==20 && layout.detailRowHeight==18 && layout.panelHeight==480,"one pixel less switches to compressed rows");
        Check(layout.detailTop==300 && layout.strengthTop==396 && layout.extrasTop==472,"compressed details and strength positions");
        layout.setChartSize(984,504);layout.calculate(8,true,0,true);
        Check(layout.showDetails && layout.panelHeight==480,"compressed details fit exactly");
        layout.setChartSize(984,503);layout.calculate(8,true,0,true);
        Check(!layout.showDetails && layout.showTable && layout.panelHeight==306,"below compressed-detail threshold returns to list only");
        layout.setChartSize(984,364);layout.calculate(8,true,0,false);
        Check(layout.showTable && layout.panelHeight==340,"table may fit two pixels below desired list height");
        layout.setChartSize(984,363);layout.calculate(8,true,0,false);
        Check(!layout.showTable,"one pixel below required list height hides table");
        layout.setChartSize(984,650);layout.calculate(8,true,8,true);
        Check(layout.showDetails && layout.rowHeight==24 && layout.panelHeight==626 && layout.extraCount==8,"eight extras reserve three detail rows at full width");
        layout.setChartSize(851,716);layout.calculate(8,true,8,true);
        Check(layout.showDetails && layout.rowHeight==24 && layout.panelHeight==692 && layout.detailColumns==2,"eight extras reserve four rows below full width");
        layout.setChartSize(984,540);layout.calculate(7,true,0,true);
        Check(layout.showDetails && layout.rowHeight==24 && layout.panelHeight==516,"seven saved rows fit at their own boundary");
        layout.setChartSize(984,180);layout.calculate(0,false,0,true);
        Check(layout.rowCount==0 && !layout.showTable && !layout.showDetails && layout.rowHeight==20 && layout.extraCount==0 && layout.panelHeight==146,"empty expanded data still uses legacy compression and clears prior detail state");
        layout.setChartSize(984,1000);layout.calculate(-1,false,0,false);
        Check(layout.rowCount==0 && !layout.showTable && !layout.showDetails,"negative row count clamps to zero");
        layout.calculate(99,true,99,true);
        Check(layout.rowCount==8 && layout.extraCount==8 && layout.showTable && layout.showDetails && layout.rowHeight==24,"reusing layout restores full geometry and clamps capacities");
        return "PASS "+checks+" layout height assertions";
    }
}
'''
        self.assertRegex(run_csharp(source, "[LayoutFixture]::Run()\n"), r"PASS \d+ layout height assertions")

    def test_tiny_chart_keeps_selection_until_layout_can_be_drawn(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");panel.updateLive(live);
        panel.onObjectClick("Panel-Row1-TimeFrame");
        Check(panel.getSelectedTimeFrame()==PERIOD_M1,"current M1 row can be selected");
        Width=183;ElliotPanelData saved=Data("USDJPY",true);
        Check(!panel.showSaved(saved) && panel.getSelectedTimeFrame()==PERIOD_M1,"too narrow chart defers saved-row fallback");
        Check(Objects.Count==0 && !panel.containsPoint(20,20),"too narrow chart clears its frame and click bounds");
        Width=1400;Height=103;
        Check(!panel.draw() && panel.getSelectedTimeFrame()==PERIOD_M1,"too short chart also preserves selection");
        Height=800;Check(panel.draw(),"restoring chart dimensions renders saved data");
        Check(panel.getSelectedTimeFrame()==PERIOD_M5 && Objects.ContainsKey("Panel-Row5-TimeFrame"),"saved M5 fallback occurs only once layout is drawable");
        return "PASS "+checks+" tiny-chart selection assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ tiny-chart selection assertions")

    def test_delayed_deletions_from_reused_generation_and_actual_panel_damage(self):
        source = self.panel_source().replace(
            "return Objects.ContainsKey(name) ? 0 : -1;",
            'Events.Add("find:"+name);return Objects.ContainsKey(name) ? 0 : -1;')
        source += (scoped_class_fixture(draw_scope_source(), "ZigZagElliotDrawBatch")
                   + PANEL_SETUP + r'''
    class Presenter : MqlApi {
        public DrawElliotPanel panel;
        public Presenter savedPanelCache { get { return this; } }
        public ElliotPanelData data;
        public class M5ObservationSummary {}
        bool prepareSavedPanelData(M5ObservationSummary row,int digits){return false;}
        bool updatePanelNavigation(M5ObservationSummary[] records,bool outside){return false;}
        public bool sync(){return syncSavedPanel(new[]{new M5ObservationSummary()},0,false);}
''' + extracted_methods(observation_drawer_source(), ("requiresUpdate", "syncSavedPanel")) + r'''
    }
    static void Notice(DrawElliotPanel panel,string name) {
        using(var batch=new ZigZagElliotDrawBatch(panel)){panel.noticePanelDeletion(name);}
    }
    static void Timer(DrawElliotPanel panel) {
        using(var batch=new ZigZagElliotDrawBatch(panel)){batch.finish(new ZigZagElliotDrawBatch.TimerTrace());}
    }
    public static string Run() {
        Width=1400;Height=1100;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        var live=Data("GBPUSD");
        panel.setDistributedChecks(true);panel.updateLive(live);panel.requestBringToFront();
        string prefix=panel.getObjectPrefix();
        string[] retired=Objects.Keys.ToArray();
        panel.requestBringToFront();string previous=panel.getObjectPrefix();panel.requestBringToFront();
        Check(panel.getObjectPrefix()==prefix && previous!=prefix,"reproduce generation name reuse");
        ResetCounts();
        Notice(panel,previous+"Close");Notice(panel,prefix+"NotOwned");Notice(panel,"Other-Title");
        Check(!panel.isDrawPending(),"ignore retired and unowned names");
        var presenter=new Presenter{panel=panel,data=Data("GBPUSD",true)};
        for(int i=0;i<572;i++){Notice(panel,retired[i%retired.Length]);}
        Check(panel.isDrawPending() && !presenter.requiresUpdate() && !presenter.sync(),
              "pending probes alone allow status reuse and do not report an overlay change");
        Check(DrawPasses==0 && Events.Count==0,"no synchronous work per delete event");
        DrawChartObjectRegistry.registryTick+=2000;Timer(panel);
        Check(!panel.isDrawPending() && DrawPasses==0 && RedrawCalls==0 && SetIntegerCalls==0 && SetStringCalls==0,
              "existing objects never trigger a repair even when the reuse interval has expired");
        Check(Events.Count==Math.Min(572,retired.Length) && Events.Distinct().Count()==Events.Count,
              "only one probe per notified name");
        foreach(string key in new[]{"Close","Title","StatisticsMainHeader0"}){
            ObjectDelete(0,prefix+key);Notice(panel,prefix+key);Notice(panel,prefix+key);
        }
        Notice(panel,prefix+"Background");ResetCounts();Timer(panel);
        Check(!panel.isDrawPending() && CreatedCount==3 && DrawPasses==1 && Objects.Count==retired.Length
              && panel.getObjectPrefix()==prefix && RedrawCalls==1 && DrawPassesAtRedraw==1,
              "timer repairs buttons and text and redraws once even when the status is reused");
        ObjectDelete(0,prefix+"Close");Notice(panel,prefix+"Close");ResetCounts();
        using(var batch=new ZigZagElliotDrawBatch(panel)){live.headerTime="updated";panel.updateLive(live);}
        Timer(panel);
        Check(DrawPasses==1 && CreatedCount==1 && RedrawCalls==1 && Text("Panel-Time")=="updated","merge with already scheduled draw");
        foreach(string key in new[]{"StatisticsMainHeader0","StatisticsMainRow0Cell0Background","HeaderBackground"}){
            ObjectDelete(0,prefix+key);Notice(panel,prefix+key);
        }
        ResetCounts();Timer(panel);Timer(panel);
        Check(panel.getObjectPrefix()!=prefix && Objects.Count==retired.Length && DrawPasses==1 && RedrawCalls==1
              && CoveredTextNames(panel.getObjectPrefix()).Length==0,"rebuild missing backgrounds in paint order");
        panel.showSaved(presenter.data);prefix=panel.getObjectPrefix();ResetCounts();
        for(int i=0;i<572;i++){Notice(panel,prefix+"Title");}
        using(var batch=new ZigZagElliotDrawBatch(panel)){
            Check(presenter.requiresUpdate() && !presenter.sync(),"unchanged saved selection requests no chart redraw");
            batch.finish(new ZigZagElliotDrawBatch.TimerTrace());
        }
        Check(!panel.isDrawPending() && DrawPasses==0 && RedrawCalls==0 && Events.Count==1,"saved panel only probes once");
        ObjectDelete(0,prefix+"Title");Notice(panel,prefix+"Title");ResetCounts();
        using(var batch=new ZigZagElliotDrawBatch(panel)){
            Check(!presenter.sync(),"defer deletion checks to the outer timer");
            batch.finish(new ZigZagElliotDrawBatch.TimerTrace());
        }
        Check(panel.isSavedObservationMode() && Objects.ContainsKey(prefix+"Title") && CreatedCount==1
              && RedrawCalls==1 && DrawPassesAtRedraw==1,"restore selected panel in the same timer");
        return "PASS";
    }
}
''')
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_panel_deletion_budget_failure_cleanup_and_legacy_batches(self):
        source = self.panel_source().replace(
            "return Objects.ContainsKey(name) ? 0 : -1;",
            'Events.Add("find:"+name);DrawChartObjectRegistry.registryMicros+=5000;return Objects.ContainsKey(name) ? 0 : -1;')
        source += PANEL_SETUP + r'''
    static bool Timer(DrawElliotPanel panel) {
        DrawChartObjectRegistry.DrawAuditBudget.setActive(true);panel.beginDrawBatch();
        bool success=panel.endDrawBatch(true);DrawChartObjectRegistry.DrawAuditBudget.setActive(false);
        return success;
    }
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.setDistributedChecks(true);panel.updateLive(Data("USDJPY"));panel.draw();
        ObjectDelete(0,"Panel-Close");ResetCounts();
        foreach(string key in new[]{"Background","Title","Close"}){
            panel.beginDrawBatch();panel.noticePanelDeletion(PanelName(key));panel.endDrawBatch();
        }
        for(int i=1;i<=2;i++){
            Check(Timer(panel) && panel.isDrawPending() && !panel.hasDrawRequest() && DrawPasses==0 && Events.Count==i,"resume one slow probe per timer");
        }
        FailName="Panel-Close";
        Check(!Timer(panel) && !DrawChartActivity.complete && panel.hasDrawRequest() && RedrawCalls==0,"failed repair remains pending");
        FailName="";
        Check(Timer(panel) && DrawChartActivity.complete && !panel.isDrawPending() && Objects.ContainsKey("Panel-Close") && RedrawCalls==1,"retry restores button");
        panel.noticePanelDeletion("Panel-Title");panel.setVisible(false);ResetCounts();
        Check(Timer(panel) && !panel.isDrawPending() && Events.Count==0 && Objects.Count==0,"hide cancels queued work");
        panel.setDistributedChecks(false);panel.setVisible(true);
        ObjectDelete(0,"Panel-Close");ResetCounts();
        panel.beginDrawBatch();panel.noticePanelDeletion("Panel-Close");
        Check(panel.endDrawBatch() && CreatedCount==1 && !panel.isDrawPending(),"non-timer path repairs at batch end");
        return "PASS";
    }
}
'''
        self.assertIn("PASS", run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_nested_batches_flush_latest_panel_once_before_one_chart_redraw(self):
        source = (self.panel_source()
                  + scoped_class_fixture(draw_scope_source(), "ZigZagElliotDrawBatch") + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");ElliotPanelData data=Data("USDJPY");
        panel.updateLive(data);ResetCounts();
        ChartViewApi.integerCalls=0;
        using(ZigZagElliotDrawBatch outer=new ZigZagElliotDrawBatch(panel)) {
            DrawChartViewCache.getInteger(0,CHART_WIDTH_IN_PIXELS);
            DrawChartViewCache.getInteger(0,CHART_HEIGHT_IN_PIXELS);
            data.frames[6].row.mainWave="4";panel.updateLive(data);panel.draw();DrawChartRedrawBatch.request();
            using(ZigZagElliotDrawBatch inner=new ZigZagElliotDrawBatch(panel)) {
                data.frames[6].row.mainWave="5";panel.updateLive(data);panel.draw();DrawChartRedrawBatch.request(42);
                Check(DrawPasses==0 && RedrawCalls==0 && Text("Panel-Row5-ElliotMainWave")=="3","nested requests defer object updates and chart redraw");
            }
            Check(DrawPasses==0 && RedrawCalls==0,"inner scope cannot flush the outer event");
            var timing=new ZigZagElliotDrawBatch.TimerTrace();
            outer.finish(timing);
            Check(timing.phases=="panel view redraw " && !outer.finishRedraw(),"only outer flush issues redraw once");
            Check(DrawPasses==1 && RedrawCalls==1 && DrawPassesAtRedraw==1,"outer event renders once before one chart redraw");
            Check(Text("Panel-Row5-ElliotMainWave")=="5" && CreatedCount==0 && DeletedCount==0,"one flush applies the latest queued values without recreating objects");
            outer.finish();
            Check(DrawPasses==1 && RedrawCalls==1,"explicit finish is idempotent");
        }
        Check(DrawPasses==1 && RedrawCalls==1,"destruction after explicit finish does not redraw again");
        ResetCounts();EarlyReturn(panel);
        Check(DrawPasses==1 && RedrawCalls==1 && DrawPassesAtRedraw==1,"early return flushes pending panel and redraw requests in order");
        Check(ChartViewApi.integerCalls==4,"outer and early return each fetch sizes once including deferred panel draw");
        ResetCounts();using(ZigZagElliotDrawBatch empty=new ZigZagElliotDrawBatch(panel)) {
            var timing=new ZigZagElliotDrawBatch.TimerTrace();
            empty.finish(timing);
            Check(timing.phases=="panel view ","empty batch has no redraw duration");
        }
        Check(DrawPasses==0 && RedrawCalls==0,"an event without changes performs no rendering");
        DrawChartActivity.background=true;
        panel.beginDrawBatch();data.frames[6].row.mainWave="6";panel.updateLive(data);panel.draw();panel.endDrawBatch(true);
        panel.beginDrawBatch();data.frames[6].row.mainWave="7";panel.updateLive(data);panel.draw();panel.endDrawBatch(true);
        Check(DrawPasses==0 && panel.hasDrawRequest(),"background holds latest panel");
        DrawChartActivity.background=false;
        panel.beginDrawBatch();panel.endDrawBatch(true);
        Check(DrawPasses==1 && Text("Panel-Row5-ElliotMainWave")=="7","foreground flushes latest panel once");
        ResetCounts();
        DrawChartRedrawBatch.request(0);
        Check(RedrawCalls==1,"standalone request draws immediately");
        ResetCounts();
        ResetCounts();using(DrawChartRedrawBatch batch=new DrawChartRedrawBatch()) {
            DrawChartRedrawBatch.request(99);Check(RedrawCalls==1,"other chart redraw is independent of this chart batch");
            DrawChartRedrawBatch.request();DrawChartRedrawBatch.request(42);
        }
        Check(RedrawCalls==2,"same chart alias zero and concrete id share one redraw");
        return "PASS "+checks+" draw batching assertions";
    }
    static void EarlyReturn(DrawElliotPanel panel) {
        using(ZigZagElliotDrawBatch batch=new ZigZagElliotDrawBatch(panel)) {
            panel.draw();panel.draw();DrawChartRedrawBatch.request();return;
        }
    }
}
''')
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ draw batching assertions")

    def test_controller_event_routes_coalesce_duplicate_panel_and_redraw_requests(self):
        from Timing.test_elliot_chart_redraw_schedule import schedule_fixture

        controller = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/ZigZagElliotController.mqh").read_text(encoding="utf-8-sig")
        body = syntax(method(controller, "onChartEvent")).replace("ZigZagElliotChartEventController.", "this.")
        body = body.replace("this.timerManager.isBatchingEnabled()", "this.chartChangeBatchingEnabled")
        handlers = chart_change_layers_fixture("EventDependency", "EventDependency", "DrawElliotPanel")
        handlers += "void syncPanelOptions(){" + syntax(method(controller, "syncPanelOptions")).replace(
            "(int)this.config.databaseAlertDisplayEntryOnly", "Convert.ToInt32(this.config.databaseAlertDisplayEntryOnly)") + "}"
        handlers += "void toggleInfoWidth(){" + syntax(method(controller, "toggleInfoWidth")).replace("ElliotAll *", "ElliotAll ") + "}"
        handlers += "void suppressBarClick(int fromX,int fromY){" + syntax(method(controller, "suppressBarClick")) + "}"
        handlers += "bool consumeCloseClick(int fromX,int fromY){" + syntax(method(controller, "consumeCloseClick")) + "}"
        handlers += saved_display_fixture(
            "bool hasObservations()",
            "bool handleBarClick(int fromX,int fromY,EventDependency fromChart)",
            "bool handlePanelClick(string fromObjectName,DrawElliotPanel fromPanel,EventDependency fromChart)")
        handlers += chart_event_fixture("EventFixture", "EventDependency", "EventDependency",
                                        "DrawElliotPanel", "EventDependency", clicks=True)
        handlers += "void updateSavedDisplays(bool fromViewChanged=false){" + syntax(method(controller, "updateSavedDisplays")) + "}\n"
        change = syntax(method(controller, "processChartChange")).replace("ZigZagElliotChartEventController.", "this.")
        handlers += "bool processChartChange(bool fromDeferWaves=false){" + change + "}\n"
        body = body.replace("ZigZagElliotDrawBatch drawBatch(this.elliotPanel);",
                            "using(ZigZagElliotDrawBatch drawBatch=new ZigZagElliotDrawBatch(this.elliotPanel)) {") + "}"
        interaction = (ROOT / "Include/Mstng/Indicator/ZigZagElliot/Panel/ZigZagElliotPanelInteraction.mqh").read_text(encoding="utf-8-sig")
        interaction_fixture = "public class ZigZagElliotPanelInteraction : MqlApi {"
        for name, signature in (
            ("onObjectClick", "bool onObjectClick(string fromObjectName,DrawElliotPanel fromPanel,EventDependency fromDatabaseAlerts,EventDependency fromObservations,EventDependency fromChart)"),
            ("returnToLive", "void returnToLive(DrawElliotPanel fromPanel,EventDependency fromObservations,EventDependency fromChart)"),
            ("syncAndRedraw", "void syncAndRedraw(EventDependency fromChart,DrawElliotPanel fromPanelToDraw)"),
            ("completePanelAction", "void completePanelAction(int fromAction,DrawElliotPanel fromPanel,EventDependency fromDatabaseAlerts,EventDependency fromObservations,EventDependency fromChart)"),
        ):
            action = syntax(method(interaction, name))
            action = re.sub(r"\bELLIOT_PANEL_ACTION_(\w+)\b", r"DrawElliotPanel.ELLIOT_PANEL_ACTION_\1", action)
            interaction_fixture += "public static " + signature + "{" + action + "}\n"
        interaction_fixture += "}\n"
        source = (self.panel_source() + schedule_fixture()
                  + scoped_class_fixture(draw_scope_source(), "ZigZagElliotDrawBatch") + r'''
public class ElliotAll {}
public class EventDependency : MqlApi {
    public static int widthChanges,rankRedraws;
    public void restoreInfoWidthButton(string name){}
    public bool isInfoWidthButton(string name){return name=="Width";}
    public void toggleInfoWidth(ElliotAll data){if(data!=null)widthChanges++;}
    public void redrawOnTop(){rankRedraws++;}
    public static string invalidatedName="";
    public int clicks,navigations;public bool canNavigate=true;
    public static string axisDeletion,timingDeletion,rankDeletion;
    public void noticeRankDeletion(string name){rankDeletion=name;}
    public void noticeAxisDeletion(string name){axisDeletion=name;}
    public void noticeTimingDeletion(string name){timingDeletion=name;}
    public void noticeWaveDeletion(string name) { deletedName=name; }
    public static string deletedName;
    public void invalidateWaveObject(string name) { invalidatedName=name; }
    public DrawElliotPanel panel;public ElliotPanelData saved;
    public int panelActions;
    public void redrawAfterPanelAction() { panelActions++; }
    public void syncSelectionLine() {}
    public void syncSelection(long bar=0) {}
    public long clickedBar(int x,int y){return x==120 && y==80 ? 100 : 0;}
    public bool showBar(long bar=0){return onBarClick(120,80);}
    public bool onBarClick(int x,int y) { if(x!=120 || y!=80)return false;panel.showSaved(saved);redraw();return true; }
    public void redraw() { panel.draw();panel.draw();DrawChartRedrawBatch.request(); }
    public void onMouseMove(int x,int y) { DrawChartRedrawBatch.request(); }
    public void draw(bool pending) { DrawChartRedrawBatch.request(); }
    public void syncElliotPanelState() { panel.draw(); }
    public void navigatePanel(int direction) { navigations++;if(!canNavigate)return;saved.savedTime+=direction*300;panel.showSaved(saved);redraw(); }
    public bool onObjectClick(string name) { clicks++;if(name!="Marker") return false;panel.showSaved(saved);redraw();return true; }
    public static int buttonClicks;
    public static bool originalWaves;
    public static int switches;
    public long correctionBarTime(){return 600;}
    public bool selectOriginalWaves(bool original,ElliotAll live){
        if(original==originalWaves)return false;
        originalWaves=original;switches++;return true;
    }
    public bool onObjectClick(string name,ElliotAll data) { buttonClicks++;redraw();return true; }
    public bool onChartChange(ElliotAll data,bool defer) { if(!defer)redraw();return true; }
    public bool keptChartView(){return false;}
    public void redraw(long now){redraw();}
    public bool hasCreatedMarkers(){return true;}
    public void update(bool changed) { redraw(); }
    public void reposition() { DrawChartRedrawBatch.request(); }
    public ulong startSlowOperation() { return 1; }
    public void completeSlowOperation(string name,ulong started) {}
    public ElliotAll getElliotAll() { return new ElliotAll(); }
}
''' + interaction_fixture + r'''
public class EventFixture : MqlApi {
    public class VersionLabel {
        public string deletion;
        public void restoreIfDeleted(string name,object log){deletion=name;}
    }
    public VersionLabel versionLabel=new VersionLabel();
    object logger=new object();
    const int timerSavedDisplay=0;
    class TimerTrace { public void markTimer(int phase){} }
    TimerTrace eventTiming=new TimerTrace();
    public static ulong now;
    int closeClickX,closeClickY;ulong closeClickDeadline;
    EventDependency getObservations(){return m5ObservationDisplayController;}
    public int savedInteractionCalls;
    void recordSavedPanelInteraction() { savedInteractionCalls++; }
    void syncComparisonWaves() {''' + syntax(method(controller, "syncComparisonWaves")) + r'''}
    void completeRedraw(){DrawChartRedrawBatch.request();}
    public static ulong GetTickCount64() { return now; }
    public bool chartChangeBatchingEnabled;
    public ElliotChartRedrawSchedule chartRedrawSchedule=new ElliotChartRedrawSchedule();
    public void flushChartChange() {
        using(var batch=new ZigZagElliotDrawBatch(elliotPanel)) {
            if(chartRedrawSchedule.takeChartChange(now)) processChartChange();
        }
    }
    public const int CHARTEVENT_MOUSE_MOVE=1,CHARTEVENT_OBJECT_CLICK=2,CHARTEVENT_CHART_CHANGE=3,
        CHARTEVENT_OBJECT_DRAG=4,CHARTEVENT_OBJECT_CHANGE=5,CHARTEVENT_OBJECT_DELETE=6,CHARTEVENT_CLICK=7;
    const string stageChartEvent="event";
    DrawElliotPanel elliotPanel;
    EventDependency rankDeltaBand,m5ObservationDisplayController,chartController,analysisController,currencyStrengthController;
    EventDependency databaseAlertDisplayController=null;
    EventFixture savedDisplays {get{return this;}}
    public int savedPanelAutoReturnSeconds=-1, reads=0, timeFrame=5;
    public bool databaseAlertDisplayEntryOnly,databaseAlertDisplayEnabled,filtered,enabled;
    class ZigZagElliotConfig {
        public static bool supportsDatabaseAlertDisplay(int frame){return frame==1 || frame==5 || frame==15 || frame==16385;}
    }
    public bool changeAlertDisplay(EventFixture context,EventFixture options,DrawElliotPanel panel){
        enabled=options.databaseAlertDisplayEnabled;
        filtered=options.databaseAlertDisplayEntryOnly;
        databaseAlertDisplayController=enabled ? m5ObservationDisplayController : null;
        return true;
    }
    string symbolName="USDJPY";
    EventFixture config {get{return this;}}
    EventFixture marketContext {get{return this;}}
    bool hasAlerts(){return enabled;}
    EventDependency getAlerts(){return databaseAlertDisplayController;}
    long iTime(string symbol,int frame,int shift){return 100;}
    void updateAlerts(long bar,object chart){reads++;}
    void restoreAnalysisLayers(object strength,object panel){}
    class ElliotChartDisplaySettings {
        public static void savePanelOption(string key,int value,object logger){}
    }
    public string observationDeletion;
    void noticeObservationDeletion(string name) { observationDeletion=name; }
    public EventFixture(DrawElliotPanel panel,ElliotPanelData saved) {
        elliotPanel=panel;EventDependency dependency=new EventDependency { panel=panel,saved=saved };
        rankDeltaBand=m5ObservationDisplayController=chartController=analysisController=currencyStrengthController=dependency;
    }
    void cleanupSavedDisplaysIfPending() {}
    void updateM5ObservationDisplay(bool fromViewChanged=false) { m5ObservationDisplayController.update(fromViewChanged); }
    class ZigZagElliotStrengthBatch : IDisposable {
        public ZigZagElliotStrengthBatch(EventDependency strength,EventDependency chart){}
        public void finish(bool force=false){}
        public void Dispose(){}
    }
    long TimeCurrent(){return 1;}
    void restorePanelOrder(object strength,object observations,DrawElliotPanel panel){panel.draw();}
    void redrawFixedLayers(object alerts,object strength,DrawElliotPanel panel) { panel.draw();DrawChartRedrawBatch.request(); }
    object savedObjectCleanup=new object();
    void cleanupIfPending(object cleanup,DrawElliotPanel panel){cleanupSavedDisplaysIfPending();}
    public void onChartEvent(int fromId,string fromObjectName,int fromMouseX=0,int fromMouseY=0) {
''' + body + "}\n" + handlers + "}\n" + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");panel.updateLive(Data("USDJPY"));
        EventFixture controller=new EventFixture(panel,Data("SAVED",true));
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Width",120,80);
        Check(EventDependency.widthChanges==1 && EventDependency.rankRedraws==1 && RedrawCalls==1,"width updates cached views once");
        controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(panel.isLiveMode() && controller.savedInteractionCalls==0,"width click cannot select a saved candle");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,81);
        Check(controller.savedInteractionCalls==0 && RedrawCalls==0 && panel.isLiveMode(),"unmatched chart click leaves live panel untouched");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-Row15-GmmaTrend");
        Check(DrawPasses==1 && RedrawCalls==1 && DrawPassesAtRedraw==1,"panel click merges panel, history and sync redraw requests before early return");
        Check(panel.getSelectedTimeFrame()==PERIOD_M15 && panel.isExpanded(),"coalesced click preserves selected timeframe and expansion");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(DrawPasses==1 && RedrawCalls==1 && panel.isSavedObservationMode() && !panel.isSavedAlertMode() && !panel.isLiveMode(),"candle click flushes once despite multiple lower-level requests");
        long savedTime=panel.getSavedTime();
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-Previous");
        Check(DrawPasses==1 && RedrawCalls==1 && panel.getSavedTime()==savedTime-300,"previous navigation updates saved snapshot in one drawing pass");
        Check(controller.savedInteractionCalls==3,"handled panel and candle clicks record interaction");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_CHART_CHANGE,"");
        Check(DrawPasses==1 && RedrawCalls==1 && DrawPassesAtRedraw==1,"chart resize coalesces history, strength and complete redraw into one final pass");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_MOUSE_MOVE,"",20,30);
        Check(DrawPasses==0 && RedrawCalls==1,"rank band hover redraws without drawing the unchanged panel");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_DRAG,"WaveFE");
        Check(EventDependency.invalidatedName=="WaveFE" && DrawPasses==0 && RedrawCalls==0,"drag defers restoration to the next wave drawing");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CHANGE,"WaveText");
        Check(EventDependency.invalidatedName=="WaveText" && DrawPasses==0 && RedrawCalls==0,"property edit invalidates only the named object");
        Check(controller.observationDeletion==null,"drag and change never signal observation deletion");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_DELETE,"WaveRemoved");
        if(controller.versionLabel.deletion!="WaveRemoved")throw new System.Exception("version label delete routing");
        Check(controller.observationDeletion=="WaveRemoved","forward original deleted name to observation registry");
        Check(EventDependency.rankDeletion=="WaveRemoved","forward original deleted name to rank panel");
        Check(EventDependency.axisDeletion=="WaveRemoved" && EventDependency.timingDeletion=="WaveRemoved",
            "axis and timing labels receive the original name");
        Check(EventDependency.deletedName=="WaveRemoved" && EventDependency.invalidatedName=="WaveText"
            && DrawPasses==0 && RedrawCalls==0,"deletion forwarded for next audit without immediate redraw");
        ResetCounts();controller.onChartEvent(99,"");
        Check(DrawPasses==0 && RedrawCalls==0,"unhandled event does not flush nonexistent work");
        Check(controller.savedInteractionCalls==3,"resize, hover and unrelated events do not extend idle time");
        Check(EventDependency.buttonClicks==0,"panel and candle clicks never trigger ordinary buttons");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"ChartButton");
        Check(EventDependency.buttonClicks==1 && controller.savedInteractionCalls==3 && DrawPasses==1 && RedrawCalls==1,
            "ordinary button redraws once without extending saved timeout");
        controller.chartChangeBatchingEnabled=true;EventFixture.now=10;
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_CHART_CHANGE,"");
        EventFixture.now=50;controller.onChartEvent(EventFixture.CHARTEVENT_CHART_CHANGE,"");
        EventFixture.now=100;controller.flushChartChange();
        Check(DrawPasses==0 && RedrawCalls==0,"live chart changes wait for first request deadline");
        EventFixture.now=110;controller.flushChartChange();
        Check(DrawPasses==1 && RedrawCalls==1 && DrawPassesAtRedraw==1,"queued changes flush one panel and redraw batch");
        EventFixture.now=200;controller.onChartEvent(EventFixture.CHARTEVENT_CHART_CHANGE,"");
        ResetCounts();savedTime=panel.getSavedTime();controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-Previous");
        Check(DrawPasses==1 && RedrawCalls==1 && panel.getSavedTime()==savedTime-300 && controller.chartRedrawSchedule.isPending(),"click navigation stays immediate while scroll waits");
        EventFixture.now=300;ResetCounts();controller.flushChartChange();
        Check(DrawPasses==1 && RedrawCalls==1 && !controller.chartRedrawSchedule.isPending(),"last scroll request still completes after click");
        int interactions=controller.savedInteractionCalls;
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(controller.savedInteractionCalls==interactions+1 && panel.isSavedObservationMode() && DrawPasses==1 && RedrawCalls==1,
            "bar click updates the saved panel and resets the idle timer once");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-Close",120,80);
        Check(!panel.isVisible(),"close hides the saved panel");
        interactions=controller.savedInteractionCalls;
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_DELETE,"Panel-Close");
        ResetCounts();controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(!panel.isVisible() && controller.savedInteractionCalls==interactions && RedrawCalls==0,
            "close click must not reopen the saved panel on the underlying candle");
        controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(panel.isVisible() && panel.isSavedObservationMode(),"only one duplicate click is ignored");
        panel.showLive();
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-Close",110,80);
        controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(panel.isVisible(),"another candle can be selected immediately after closing live mode");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-Close",120,80);
        EventFixture.now+=1000;
        controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(panel.isVisible(),"an unmatched close cannot suppress a later click at the same position");
        var alertData=Data("ALERT",true);alertData.savedAlertId=123;
        var alerts=new EventDependency{panel=panel,saved=alertData};
        var observations=new EventDependency{panel=panel,saved=Data("OBS",true)};
        ResetCounts();savedTime=panel.getSavedTime();
        using(var batch=new ZigZagElliotDrawBatch(panel)) {
            Check(ZigZagElliotPanelInteraction.onObjectClick("Panel-Expand",panel,alerts,observations,null),"saved details toggle");
        }
        Check(observations.panelActions==1 && panel.getSavedTime()==savedTime && DrawPasses==1 && RedrawCalls==1,
            "unchanged selection uses panel action synchronization");
        using(var batch=new ZigZagElliotDrawBatch(panel)) {
            Check(ZigZagElliotPanelInteraction.onObjectClick("Marker",panel,alerts,observations,null),"alert marker handled without chart controller");
        }
        Check(alerts.clicks==1 && observations.clicks==0 && panel.getSavedAlertId()==123,"alert markers take priority over observations");
        ResetCounts();savedTime=panel.getSavedTime();
        using(var batch=new ZigZagElliotDrawBatch(panel)) {
            Check(ZigZagElliotPanelInteraction.onObjectClick("Panel-Next",panel,alerts,observations,null),"alert next handled");
        }
        Check(alerts.navigations==1 && observations.navigations==0 && observations.panelActions==1 && panel.getSavedTime()==savedTime+300 && DrawPasses==1 && RedrawCalls==1,"alert navigation stays in its source and draws once");
        alerts.canNavigate=false;savedTime=panel.getSavedTime();
        using(var batch=new ZigZagElliotDrawBatch(panel)) {
            Check(ZigZagElliotPanelInteraction.onObjectClick("Panel-Previous",panel,alerts,observations,null),"failed alert navigation consumes click");
        }
        Check(panel.getSavedTime()==savedTime && observations.navigations==0,"failed navigation keeps selection without observation fallback");
        ResetCounts();
        alertData.allowLive=true;panel.showSaved(alertData);panel.setAlertSource(-1);
        Check(Text("Panel-SavedSource")=="保存波動" && Text("Panel-Title").Contains("保存アラート"),"alert header");
        ZigZagElliotPanelInteraction.onObjectClick("Panel-SavedSource",panel,alerts,observations,null);
        Check(panel.isSavedObservationMode(),"switch to observation");
        panel.setAlertSource(2);
        Check(Text("Panel-SavedSource")=="アラート 2件","count on observation");
        ZigZagElliotPanelInteraction.onObjectClick("Panel-SavedSource",panel,alerts,observations,null);
        Check(panel.getSavedAlertId()==123,"switch back to alert");
        panel.setAlertSource(0);ResetCounts();
        using(var batch=new ZigZagElliotDrawBatch(panel)) {
            ZigZagElliotPanelInteraction.returnToLive(panel,observations,alerts);
        }
        Check(!panel.isSavedMode() && DrawPasses==1 && RedrawCalls==1,"idle return synchronizes in one drawing pass");
        panel.showSaved(alertData);ResetCounts();
        using(var batch=new ZigZagElliotDrawBatch(panel)) {
            ZigZagElliotPanelInteraction.onObjectClick("Panel-Live",panel,alerts,observations,alerts);
        }
        Check(!panel.isSavedMode() && DrawPasses==1 && RedrawCalls==1,"manual return also synchronizes once");
        ResetCounts();
        Check(!ZigZagElliotPanelInteraction.onObjectClick("Other",panel,alerts,observations,null),"unhandled click falls through");
        Check(!ZigZagElliotPanelInteraction.onObjectClick("Other",null,null,null,null),"missing dependencies are safe");
        Check(DrawPasses==0 && RedrawCalls==0,"unhandled clicks do not redraw");
        var pair=new ElliotPanelComparisonData{available=true,barTime=600,original=Data("USDJPY"),corrected=Data("USDJPY")};
        panel.updateLiveComparison(pair);panel.showLive();ResetCounts();
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-ComparisonOriginal");
        Check(EventDependency.originalWaves && EventDependency.switches==1 && RedrawCalls==1,"original click synchronizes once");
        ResetCounts();interactions=controller.savedInteractionCalls;
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-ComparisonOriginal");
        Check(EventDependency.switches==1 && DrawPasses==0 && RedrawCalls==0,"same choice preserves panel and chart");
        Check(controller.savedInteractionCalls==interactions+1,"same choice still extends idle deadline");
        using(var batch=new ZigZagElliotDrawBatch(panel)){
            panel.updateLive(Data("USDJPY"));
            ZigZagElliotPanelInteraction.onObjectClick("Panel-ComparisonOriginal",panel,alerts,observations,alerts);
        }
        Check(DrawPasses==1 && RedrawCalls==1,"same choice does not drop pending work");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-ComparisonLatest");
        Check(!EventDependency.originalWaves && EventDependency.switches==2,"latest restores corrected");
        Check(!Objects.ContainsKey("Panel-AlertFilter") && !Objects.ContainsKey("Panel-AutoReturn"),"optional controls hidden");
        panel.setSavedAutoReturnSeconds(60);panel.enableAlertFilter(true);controller.databaseAlertDisplayEntryOnly=controller.databaseAlertDisplayEnabled=true;
        controller.changeAlertDisplay(controller,controller,panel);
        panel.showSaved(Data("OBS",true));savedTime=panel.getSavedTime();
        Check(Text("Panel-AutoReturn")=="自動:60秒" && Text("Panel-AlertFilter")=="アラート:ENTRY","initial panel buttons");
        Check(Number("Panel-AutoReturn",OBJPROP_XDISTANCE)+100<Number("Panel-AlertFilter",OBJPROP_XDISTANCE),"separate buttons");
        foreach(int seconds in new int[]{120,300,0,60}){
            controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-AutoReturn");
            Check(controller.savedPanelAutoReturnSeconds==seconds && panel.getSavedTime()==savedTime,"cycle and keep selection");
            Check(Text("Panel-AutoReturn")==(seconds==0?"自動:OFF":"自動:"+seconds+"秒"),"cycle label");
        }
        Check(controller.reads==0,"timer change never reloads alerts");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-AlertFilter");
        Check(!controller.filtered && controller.reads==1 && Text("Panel-AlertFilter")=="アラート:全件","all");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-AlertFilter");
        Check(!controller.enabled && controller.reads==1 && Text("Panel-AlertFilter")=="アラート:OFF","off skips read");
        panel.showLive();
        Check(!Objects.ContainsKey("Panel-AutoReturn") && Text("Panel-AlertFilter")=="アラート:OFF","live keeps filter");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-AlertFilter");
        Check(controller.filtered && controller.reads==2 && Text("Panel-AlertFilter")=="アラート:ENTRY","entry");
        controller.timeFrame=1;panel.enableAlertFilter(true,true,true);
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-AlertFilter");
        Check(!controller.enabled && controller.reads==2 && Text("Panel-AlertFilter")=="アラート:OFF","M1 skips all");
        controller.onChartEvent(EventFixture.CHARTEVENT_OBJECT_CLICK,"Panel-ComparisonOriginal");
        controller.onChartEvent(EventFixture.CHARTEVENT_CLICK,"",120,80);
        Check(panel.isSavedMode() && !EventDependency.originalWaves && EventDependency.switches==4,"saved view isolates current chart");
        return "PASS "+checks+" event batching assertions";
    }
}
''')
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ event batching assertions")

    def test_property_diff_skips_unchanged_cells_and_retries_failed_updates(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");Check(panel.updateLive(live),"initial draw");
        int initialSets=SetIntegerCalls+SetStringCalls;
        int initialMeasures=MeasureCalls;
        int buttons=Objects.Values.Count(item=>item.kind==OBJ_BUTTON);
        ResetCounts();Check(panel.draw(),"unchanged draw");
        Check(SetStringCalls==0 && SetIntegerCalls==buttons && CreatedCount==0 && DeletedCount==0,"only button state is resent");
        Check(initialMeasures>0 && MeasureCalls==initialMeasures,"unchanged panel reuses measured widths and fitted strings");
        int unchangedSets=SetIntegerCalls;
        live.headerTime="JST 2026/11/25 12:01:00";
        ResetCounts();Check(panel.updateLive(live),"one time changed");
        Check(SetStringCalls==2 && SetIntegerCalls==buttons,"only time text and tooltip change");
        Check(Text("Panel-Time")==live.headerTime,"time reflected");
        live.headerTime="JST 2026/11/25 12:02:00";FailSetName="Panel-Time";FailSetProperty=OBJPROP_TEXT;
        Check(!panel.updateLive(live) && Text("Panel-Time")!=live.headerTime,"failed string not cached");
        FailSetName="";ResetCounts();Check(panel.draw() && Text("Panel-Time")==live.headerTime,"string retries");
        Check(SetStringCalls==2,"retry sends text and tooltip");
        int oldColor=(int)Number("Panel-Row5-ElliotMainWave",OBJPROP_COLOR);
        live.frames[6].row.isBuy=0;
        FailSetName="Panel-Row5-ElliotMainWave";FailSetProperty=OBJPROP_COLOR;
        Check(!panel.updateLive(live) && Number(FailSetName,OBJPROP_COLOR)==oldColor,"failed integer not cached");
        FailSetName="";Check(panel.draw() && Number("Panel-Row5-ElliotMainWave",OBJPROP_COLOR)!=oldColor,"color retries");
        ObjectDelete(0,"Panel-Time");DrawChartObjectRegistry.registryTick+=7000;
        ResetCounts();Check(panel.draw(),"deleted label restored");
        Check(CreatedCount==1 && SetStringCalls==3 && Text("Panel-Time")==live.headerTime,"recreation resends font text tooltip");
        Check(Number("Panel-Time",OBJPROP_FONTSIZE)>0,"recreation resends integer properties");
        Objects["Panel-Close"].numbers[OBJPROP_STATE]=1;Check(panel.draw(),"pressed button resets");
        Check(Number("Panel-Close",OBJPROP_STATE)==0,"state bypasses cache");
        panel.setTopOffset(55);Check(panel.draw() && Number("Panel-Background",OBJPROP_YDISTANCE)==55,"position change reflected");
        ResetCounts();Check(panel.draw() && SetStringCalls==0 && SetIntegerCalls==buttons,"new position reused");
        return "PASS "+checks+" property diff assertions; first="+initialSets+" unchanged="+unchangedSets;
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ property diff assertions; first=\d+ unchanged=\d+")

    def test_registry_property_cache_is_optional_and_compaction_keeps_values(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawChartObjectRegistry registry=new DrawChartObjectRegistry(true);registry.begin(0);
        Check(registry.ensure("First",OBJ_LABEL) && registry.setString("First",OBJPROP_TEXT,"first"),"first");
        Check(registry.ensure("Second",OBJ_LABEL) && registry.setString("Second",OBJPROP_TEXT,"second"),"second");
        Check(registry.finish(),"initial finish");registry.begin(0);Check(registry.ensure("Second",OBJ_LABEL),"retain second");
        Check(registry.finish() && !Objects.ContainsKey("First"),"compaction");
        registry.begin(0);Check(registry.ensure("Second",OBJ_LABEL),"compacted item");ResetCounts();
        Check(registry.setString("Second",OBJPROP_TEXT,"second") && SetStringCalls==0,"cache follows name");
        registry.begin(1);Check(registry.ensure("Second",OBJ_LABEL),"chart change");ResetCounts();
        Check(registry.setString("Second",OBJPROP_TEXT,"second") && SetStringCalls==1,"chart invalidates cache");
        registry.clear();registry.begin(1);Check(registry.ensure("Second",OBJ_LABEL),"clear then recreate");ResetCounts();
        Check(registry.setString("Second",OBJPROP_TEXT,"second") && SetStringCalls==1,"clear invalidates cache");
        registry.clear();registry=new DrawChartObjectRegistry();registry.begin(0);Check(registry.ensure("Legacy",OBJ_LABEL),"legacy");ResetCounts();
        Check(registry.setString("Legacy",OBJPROP_TEXT,"same") && registry.setString("Legacy",OBJPROP_TEXT,"same") && SetStringCalls==2,"default keeps legacy writes");
        return "PASS "+checks+" registry cache assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ registry cache assertions")

    def test_repeated_updates_reuse_objects_and_restore_missing_or_failed_cells(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");
        live.frames[6].row.hasGmmaTrendCount=true;live.frames[6].row.gmmaTrendCount=4;
        Check(panel.updateLive(live),"initial current view draws successfully");
        int objectCount=Objects.Count;
        Dictionary<string,ChartObject> initial=new Dictionary<string,ChartObject>(Objects);
        ResetCounts();Check(panel.updateLive(live),"same current snapshot refresh succeeds");
        Check(CreateCalls==0 && CreatedCount==0 && DeleteCalls==0 && DeletedCount==0 && BulkDeleteCalls==0,"same layout refresh issues no creation or deletion calls");
        Check(Objects.Count==objectCount && initial.All(pair=>Object.ReferenceEquals(pair.Value,Objects[pair.Key])),"same layout preserves every object identity");
        int unchangedSetCalls=SetIntegerCalls+SetStringCalls;
        live.frames[6].row.mainWave="5";live.frames[6].row.gmmaTrendCount=-7;live.headerTime="JST 2026/11/25 12:01:00";
        ResetCounts();Check(panel.updateLive(live),"changed current snapshot refresh succeeds");
        Check(CreatedCount==0 && DeletedCount==0 && Objects.Count==objectCount,"value and color updates retain the same objects");
        Check(Text("Panel-Row5-ElliotMainWave")=="5" && Text("Panel-Row5-GmmaTrend")=="-7" && Number("Panel-Row5-GmmaTrend",OBJPROP_COLOR)==clrHotPink,"reused cells update value and sign color");
        Check(Text("Panel-Time")==live.headerTime && Objects["Panel-Row5-GmmaTrend"].texts[OBJPROP_TOOLTIP].Contains("-7"),"reused time and tooltip properties refresh with the snapshot");
        ObjectDelete(0,"Panel-Row5-GmmaTrend");
        DrawChartObjectRegistry.registryTick+=7000;
        ResetCounts();Check(panel.draw(),"externally deleted cell is restored");
        Check(CreatedCount==1 && DeletedCount==0 && Text("Panel-Row5-GmmaTrend")=="-7","external deletion recreates only the missing cell with current value");
        Check(Object.ReferenceEquals(initial["Panel-Background"],Objects["Panel-Background"]),"external cell recovery retains the original frame");
        ObjectDelete(0,"Panel-Row5-ElliotPrice");FailName="Panel-Row5-ElliotPrice";
        DrawChartObjectRegistry.registryTick+=7000;
        ResetCounts();Check(!panel.draw(),"failed replacement is reported");
        Check(!Objects.ContainsKey(FailName) && Objects.ContainsKey("Panel-Row1-ElliotPrice") && DeletedCount==0,"one failed cell does not remove the remaining table");
        FailName="";ResetCounts();Check(panel.draw(),"later refresh recovers failed replacement");
        Check(CreatedCount==1 && DeletedCount==0 && Text("Panel-Row5-ElliotPrice")=="159.234","recovery creates only the missing cell");
        panel.clear();FailName="Panel-Title";ResetCounts();
        Check(!panel.draw() && Objects.ContainsKey("Panel-Close") && !Objects.ContainsKey("Panel-Title"),"partial initial drawing failure leaves usable controls");
        ChartObject partialFrame=Objects["Panel-Background"];
        FailName="";ResetCounts();Check(panel.draw(),"initial failure retries successfully");
        Check(CreatedCount==1 && DeletedCount==0 && Object.ReferenceEquals(partialFrame,Objects["Panel-Background"]),"initial failure recovery preserves objects already created");
        ObjectDelete(0,"Panel-Row1-ElliotPrice");FailName="Panel-Row1-ElliotPrice";
        DrawChartObjectRegistry.registryTick+=7000;
        Check(!panel.draw(),"a cell can fail before its timeframe becomes absent");
        FailName="";live.rowCount=7;
        Check(panel.updateLive(live) && !Objects.ContainsKey("Panel-Row1-ElliotPrice"),"uncreated stale cell is discarded without an endless deletion failure");
        ResetCounts();Check(panel.draw() && CreatedCount==0 && DeletedCount==0,"failed then absent cell does not leave repeated cleanup work");
        return "PASS "+checks+" reuse assertions; objects="+objectCount+"; same-layout create=0 delete=0; unchanged property sets="+unchangedSetCalls;
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ reuse assertions; objects=\d+; same-layout create=0 delete=0")

    def test_front_generation_is_published_before_retiring_old_view_and_failed_generation_recovers(self):
        source = self.panel_source().replace(
            "return Objects.ContainsKey(name) ? 0 : -1;",
            'Events.Add("find:"+name);return Objects.ContainsKey(name) ? 0 : -1;')
        source += PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");panel.updateLive(Data("USDJPY"));
        panel.onObjectClick("Panel-Row15-GmmaTrend");
        Check(CoveredTextNames(panel.getObjectPrefix()).Length==0,"initial labels and controls are visible above their backgrounds");
        string oldPrefix=panel.getObjectPrefix();
        Dictionary<string,ChartObject> original=new Dictionary<string,ChartObject>(Objects);
        int count=Objects.Count;ResetCounts();
        panel.beginDrawBatch();panel.requestBringToFront();panel.requestBringToFront();
        Check(CreatedCount==0 && DeletedCount==0,"front requests wait for the event boundary");
        Check(panel.endDrawBatch(),"completed replacement generation is published");
        string prefix=panel.getObjectPrefix();
        Check(prefix!=oldPrefix && CreatedCount==count && DeletedCount==count && DrawPasses==1,"multiple front requests build and retire one complete generation");
        Check(Objects.Count==count && Objects.Keys.All(name=>name.StartsWith(prefix,StringComparison.Ordinal)),"successful replacement leaves no prior generation objects");
        string[] created=Events.Where(item=>item.StartsWith("create:",StringComparison.Ordinal)).Select(item=>item.Substring(7)).ToArray();
        string[] shown=Events.Where(item=>item.StartsWith("show:",StringComparison.Ordinal)).Select(item=>item.Substring(5)).ToArray();
        Check(created.SequenceEqual(shown),"new objects become visible in creation order with backgrounds before their contents");
        Check(Events.Where(item=>item.StartsWith("find:")).SequenceEqual(new[]{"find:"+created.Last()}),
              "only the final object is checked before publishing the new panel");
        Check(Events.IndexOf("find:"+created.Last())<Events.IndexOf("show:"+shown.First()),"verify before showing");
        Check(CoveredTextNames(prefix).Length==0,"published generation has no labels or controls covered by later-visible opaque rectangles");
        int firstShow=Events.FindIndex(item=>item.StartsWith("show:",StringComparison.Ordinal));
        int lastShow=Events.FindLastIndex(item=>item.StartsWith("show:",StringComparison.Ordinal));
        int firstDelete=Events.FindIndex(item=>item.StartsWith("delete:",StringComparison.Ordinal));
        Check(created.All(name=>Events.IndexOf("hide:"+name)>=0 && Events.IndexOf("hide:"+name)<firstShow),"every replacement object is hidden while the new generation is built");
        Check(firstDelete>lastShow && !original.Keys.Any(name=>Events.Contains("hide:"+name)),"the old generation stays visible until every replacement is published");
        Check(panel.getSelectedTimeFrame()==PERIOD_M15 && panel.isExpanded() && Text("Panel-DetailTitle")=="波動詳細パネル｜M15","front generation preserves selected details");
        original=new Dictionary<string,ChartObject>(Objects);oldPrefix=panel.getObjectPrefix();
        FailSuffix="Row5-ElliotPrice";ResetCounts();
        Check(!panel.requestBringToFront(),"a mid-generation creation failure is reported");
        Check(panel.getObjectPrefix()==oldPrefix && Objects.Count==count && original.All(pair=>Objects.ContainsKey(pair.Key)&&Object.ReferenceEquals(pair.Value,Objects[pair.Key])),"failed replacement leaves the complete original generation intact");
        Check(!Events.Any(item=>item.StartsWith("show:",StringComparison.Ordinal)) && original.Keys.All(name=>!Events.Contains("delete:"+name)),"an incomplete generation is never published and never retires the visible generation");
        FailSuffix="";ResetCounts();Check(panel.draw(),"pending replacement retries after the failure clears");
        Check(panel.getObjectPrefix()!=oldPrefix && Objects.Count==count && CreatedCount==count && DeletedCount==count,"retry replaces the view once without leftover failed objects");
        oldPrefix=panel.getObjectPrefix();ObjectDelete(0,"Panel-Background");ResetCounts();
        Check(panel.draw() && panel.getObjectPrefix()!=oldPrefix,"externally deleted background triggers a complete layer-safe rebuild");
        Check(Objects.Count==count && CreatedCount==count && DeletedCount==count-1,"background recovery rebuilds the complete view and retires every surviving old object");
        Check(CoveredTextNames(panel.getObjectPrefix()).Length==0,"background recovery leaves all contents visible");
        ObjectSetInteger(0,"Panel-Background",OBJPROP_TIMEFRAMES,OBJ_NO_PERIODS);
        ObjectSetInteger(0,"Panel-Background",OBJPROP_TIMEFRAMES,OBJ_ALL_PERIODS);
        Check(CoveredTextNames(panel.getObjectPrefix()).Length>0,"fixture detects the observed regression when an opaque background is made visible last");
        Check(panel.requestBringToFront() && CoveredTextNames(panel.getObjectPrefix()).Length==0,"production generation order restores visible contents after the reproduced layering failure");
        Check(panel.showSaved(Data("USDJPY",true)),"open saved panel");
        oldPrefix=panel.getObjectPrefix();original=new Dictionary<string,ChartObject>(Objects);
        panel.beginDrawBatch();panel.requestBringToFront();ResetCounts();
        Check(panel.endDrawBatch() && panel.isSavedMode() && CreatedCount==original.Count,"saved generation");
        Check(Events.Count(item=>item.StartsWith("find:"))==1 && CoveredTextNames(panel.getObjectPrefix()).Length==0,
              "saved generation uses a single publication check");
        ResetCounts();
        Check(panel.draw() && CreatedCount==0 && DeletedCount==0 && Events.Contains("find:"+panel.getObjectPrefix()+"Background"),
              "ordinary draw still checks the visible background");
        return "PASS "+checks+" generation assertions; live="+count+"; saved="+original.Count;
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ generation assertions")

    def test_structure_changes_delete_only_stale_owned_objects_and_keep_cached_selection(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");ElliotPanelData live=Data("USDJPY");
        panel.updateLive(live);ChartObject frame=Objects["Panel-Background"],close=Objects["Panel-Close"];
        ObjectCreate(0,"Other-Label",OBJ_LABEL,0,0,0);
        panel.onObjectClick("Panel-Row15-GmmaTrend");
        Check(panel.isExpanded() && Text("Panel-DetailTitle")=="波動詳細パネル｜M15","row click expands reusable details");
        ResetCounts();panel.setExpanded(false);
        Check(DeletedCount>0 && !Objects.ContainsKey("Panel-DetailTitle") && !Objects.ContainsKey("Panel-ExtraTitle"),"collapse removes details and extras that are no longer drawn");
        Check(Objects.ContainsKey("Panel-Background") && Objects.ContainsKey("Panel-Close"),"collapse keeps a complete frame and controls");
        ObjectDelete(0,"Panel-Row1-TimeFrame");
        ElliotPanelData saved=Data("HISTORY",true);Check(panel.showSaved(saved),"already removed stale cell does not make mode transition fail");
        Check(panel.isSavedMode() && panel.getSelectedTimeFrame()==PERIOD_M15 && !Objects.ContainsKey("Panel-Row1-TimeFrame"),"saved transition removes only absent M1 while retaining selection");
        Check(!Objects.ContainsKey("Panel-ExtraTitle") && Objects.ContainsKey("Panel-Live") && Objects.ContainsKey("Panel-Previous"),"saved transition replaces current-only extras with history controls");
        ChartObject savedWave=Objects["Panel-Row5-ElliotMainWave"];
        live.frames[6].row.mainWave="5";ResetCounts();panel.updateLive(live);
        Check(CreatedCount==0 && DeletedCount==0 && Text("Panel-Row5-ElliotMainWave")=="3" && Object.ReferenceEquals(savedWave,Objects["Panel-Row5-ElliotMainWave"]),"background current update leaves saved objects untouched");
        panel.showLive();
        Check(!panel.isSavedMode() && panel.getSelectedTimeFrame()==PERIOD_M15 && Text("Panel-Row5-ElliotMainWave")=="5","return uses latest current cache and preserves timeframe");
        Check(Objects.ContainsKey("Panel-Row1-TimeFrame") && !Objects.ContainsKey("Panel-Live") && !Objects.ContainsKey("Panel-Previous") && !Objects.ContainsKey("Panel-Next"),"return creates M1 and removes stale saved controls");
        Width=1067;panel.draw();
        Check(Objects.ContainsKey("Panel-Row5-Elliot") && !Objects.ContainsKey("Panel-Row5-ElliotMainWave") && !Objects.ContainsKey("Panel-HeaderGroupElliot"),"narrow view removes all obsolete split labels and group heading");
        Check(!Objects.Keys.Any(name=>name.StartsWith("Panel-Row5-ElliotLine",StringComparison.Ordinal)),"narrow view removes split separators too");
        Width=1068;panel.draw();
        Check(!Objects.ContainsKey("Panel-Row5-Elliot") && Objects.ContainsKey("Panel-Row5-ElliotMainWave"),"wide view removes obsolete composite cell");
        live.rowCount=0;live.status="準備待ち";panel.updateLive(live);
        Check(Objects.ContainsKey("Panel-Empty") && !Objects.Keys.Any(name=>name.StartsWith("Panel-Row",StringComparison.Ordinal)||name.StartsWith("Panel-Header",StringComparison.Ordinal)),"empty view removes all stale rows and table headers");
        Check(Objects.ContainsKey("Panel-Background") && Objects.ContainsKey("Other-Label"),"every structure change retains a frame and unrelated chart objects");
        panel.onObjectClick("Panel-Close");
        Check(!Objects.Keys.Any(name=>name.StartsWith("Panel-",StringComparison.Ordinal)) && Objects.ContainsKey("Other-Label"),"close removes only panel-owned objects");
        ResetCounts();panel.updateLive(Data("NEW"));
        Check(!panel.isVisible() && CreatedCount==0 && DeletedCount==0,"closed panel stays closed during background updates");
        return "PASS "+checks+" stale object assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ stale object assertions")

    def test_gmma_columns_share_saved_layout_and_group_headers_do_not_overlap_rows(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");
        ElliotTableRowData row=live.frames[6].row;
        row.hasGmmaTrendCount=true;row.gmmaTrendCount=4;row.hasGmmaCrossCount=true;row.gmmaCrossCount=-1;
        row.isBuy=0;row.isUptrend=0;row.isAdded=1;
        live.frames[5].row.hasGmmaTrendCount=true;live.frames[5].row.gmmaTrendCount=0;
        live.frames[4].row.hasData=false;live.frames[4].row.hasGmmaCrossCount=true;live.frames[4].row.gmmaCrossCount=12;
        Check(panel.updateLive(live),"GMMA current table draws");
        Check(Text("Panel-Row5-GmmaTrend")=="+4" && Text("Panel-Row5-GmmaCross")=="-1","separate GMMA columns retain positive and negative-one counts");
        Check(Number("Panel-Row5-GmmaTrend",OBJPROP_COLOR)==clrAqua && Number("Panel-Row5-GmmaCross",OBJPROP_COLOR)==clrHotPink,"GMMA colors use their own signs despite SELL and added wave state");
        Check(Text("Panel-Row15-GmmaTrend")=="0" && Number("Panel-Row15-GmmaTrend",OBJPROP_COLOR)==clrWhite,"recorded zero is visible and neutral");
        Check(Text("Panel-Row15-GmmaCross")=="?" && Number("Panel-Row15-GmmaCross",OBJPROP_COLOR)==live.palette.unknownColor,"missing cross is unknown instead of zero");
        Check(Text("Panel-Row16385-GmmaCross")=="?","missing entire frame cannot expose stale GMMA fields");
        string trendTooltip=Objects["Panel-Row5-GmmaTrend"].texts[OBJPROP_TOOLTIP];
        string crossTooltip=Objects["Panel-Row5-GmmaCross"].texts[OBJPROP_TOOLTIP];
        Check(trendTooltip.Contains("GMMA Trend：+4") && trendTooltip.Contains("傾き"),"trend tooltip names the signed value and its slope meaning");
        Check(crossTooltip.Contains("GMMA Cross：-1") && crossTooltip.Contains("EMA30 < EMA60"),"cross tooltip explains the independently negative relationship");
        Check(Objects["Panel-Row15-GmmaCross"].texts[OBJPROP_TOOLTIP].Contains("未記録"),"missing count tooltip explains the question mark");
        Check(Text("Panel-HeaderGroupGmma")=="GMMA" && Text("Panel-HeaderGroupElliot")=="Elliot","group header titles are displayed once above their columns");
        Check(Text("Panel-HeaderGmmaTrend")=="傾き" && Text("Panel-HeaderGmmaCross")=="交差後","lower GMMA headings identify the two counts");
        long headerTop=Number("Panel-HeaderBackground",OBJPROP_YDISTANCE);
        long rowHeight=Number("Panel-Row49153-Background",OBJPROP_YSIZE);
        long headerBottom=headerTop+Number("Panel-HeaderBackground",OBJPROP_YSIZE);
        Check(Number("Panel-HeaderBackground",OBJPROP_YSIZE)==rowHeight+20,"header background includes both levels");
        Check(Number("Panel-HeaderGroupGmma",OBJPROP_YDISTANCE)==headerTop+1 && Number("Panel-HeaderGroupElliot",OBJPROP_YDISTANCE)==headerTop+1,"both group names share the top header level");
        Check(Number("Panel-HeaderTimeFrame",OBJPROP_YDISTANCE)==headerTop+13 && !Objects.ContainsKey("Panel-HeaderPriceMovement") && !Objects.ContainsKey("Panel-Row5-PriceMovement"),"un-grouped headings are vertically centered across both levels");
        Check(Number("Panel-HeaderGmmaTrend",OBJPROP_YDISTANCE)==headerTop+23 && Number("Panel-HeaderElliotDirection",OBJPROP_YDISTANCE)==headerTop+23,"GMMA and Elliott child headings share the lower header level");
        long trendLeft=Number("Panel-Row5-GmmaTrend",OBJPROP_XDISTANCE)-3;
        long crossLeft=Number("Panel-Row5-GmmaCross",OBJPROP_XDISTANCE)-3;
        long elliotLeft=Number("Panel-Row5-ElliotDirection",OBJPROP_XDISTANCE)-3;
        long tableRight=Number("Panel-Row5-ParentWave",OBJPROP_XDISTANCE)-3;
        Check(crossLeft-trendLeft==56 && elliotLeft-crossLeft==56 && tableRight-elliotLeft==568,"GMMA fits between movement and the complete Elliott region");
        Check(Number("Panel-HeaderGroupGmma",OBJPROP_XDISTANCE)==(trendLeft+elliotLeft)/2 && Number("Panel-HeaderGroupElliot",OBJPROP_XDISTANCE)==(elliotLeft+tableRight)/2,"group labels are centered over their actual child columns");
        Check(Number("Panel-HeaderGroupGmma",OBJPROP_ANCHOR)==ANCHOR_UPPER && Number("Panel-HeaderGroupElliot",OBJPROP_ANCHOR)==ANCHOR_UPPER,"center anchors keep group names centered as text widths differ");
        Check(Number("Panel-HeaderGmmaLine0",OBJPROP_YDISTANCE)==headerTop+20 && Number("Panel-HeaderGmmaLine0",OBJPROP_YSIZE)==rowHeight,"internal GMMA divider starts below its group label");
        Check(Number("Panel-HeaderGmmaLine1",OBJPROP_YDISTANCE)==headerTop && Number("Panel-HeaderGmmaLine1",OBJPROP_YSIZE)==rowHeight+20,"GMMA group boundary spans both header levels");
        Check(Number("Panel-HeaderElliotLine0",OBJPROP_YDISTANCE)==headerTop+20 && Number("Panel-HeaderGroupElliotLine",OBJPROP_YDISTANCE)==headerTop+19,"Elliott group is separated from its child headings without crossing the title");
        Check(Number("Panel-Row49153-Background",OBJPROP_YDISTANCE)==headerBottom && Number("Panel-Row49153-GmmaTrend",OBJPROP_YDISTANCE)==headerBottom+3,"first data row begins immediately below both header levels");
        Check(Number("Panel-Row1-Background",OBJPROP_YDISTANCE)==headerBottom+7*rowHeight,"eight current rows remain evenly spaced after the enlarged header");
        string[] currentNames=Objects.Keys.Where(name=>name.StartsWith("Panel-Row5-",StringComparison.Ordinal)).Select(name=>name.Replace(panel.getObjectPrefix(),"Panel-")).OrderBy(name=>name).ToArray();
        panel.onObjectClick("Panel-Row15-GmmaCross");
        Check(panel.getSelectedTimeFrame()==PERIOD_M15 && panel.isExpanded() && Text("Panel-DetailTitle")=="波動詳細パネル｜M15","GMMA cell click selects and expands its timeframe through the existing row prefix");
        Check(Number("Panel-DetailTitle",OBJPROP_YDISTANCE)>=Number("Panel-Row1-Background",OBJPROP_YDISTANCE)+Number("Panel-Row1-Background",OBJPROP_YSIZE),"expanded details start after every current row");
        ElliotPanelData saved=Data("USDJPY",true);saved.frames[6].row=Clone(row);
        Check(panel.showSaved(saved),"GMMA saved table draws");
        string[] savedNames=Objects.Keys.Where(name=>name.StartsWith("Panel-Row5-",StringComparison.Ordinal)).Select(name=>name.Replace(panel.getObjectPrefix(),"Panel-")).OrderBy(name=>name).ToArray();
        Check(currentNames.SequenceEqual(savedNames),"live and saved rows share GMMA and JPY columns with separators");
        Check(Text("Panel-Row5-GmmaTrend")=="+4" && Text("Panel-Row5-GmmaCross")=="-1" && Number("Panel-Row5-GmmaCross",OBJPROP_COLOR)==clrHotPink,"saved counts use the same value and sign color rules");
        Check(Objects["Panel-Row5-GmmaTrend"].texts[OBJPROP_TOOLTIP]==trendTooltip && Objects["Panel-Row5-GmmaCross"].texts[OBJPROP_TOOLTIP]==crossTooltip,"current and saved GMMA cells have identical explanatory tooltips");
        Check(Number("Panel-DetailTitle",OBJPROP_YDISTANCE)>=Number("Panel-Row5-Background",OBJPROP_YDISTANCE)+Number("Panel-Row5-Background",OBJPROP_YSIZE),"saved details also start after the last of seven rows");
        panel.setExpanded(false);panel.onObjectClick("Panel-Row5-GmmaTrend");
        Check(panel.isExpanded() && panel.getSelectedTimeFrame()==PERIOD_M5,"trend cell retains saved row selection");
        Width=1067;Check(panel.draw(),"narrow saved table redraws");
        Check(Text("Panel-Row5-GmmaTrend")=="+4" && Text("Panel-Row5-GmmaCross")=="-1" && Objects.ContainsKey("Panel-Row5-Elliot"),"narrow fallback retains both GMMA values alongside the composite Elliott cell");
        Check(Objects.ContainsKey("Panel-HeaderGroupGmma") && !Objects.ContainsKey("Panel-HeaderGroupElliot") && !Objects.ContainsKey("Panel-HeaderElliotDirection"),"narrow fallback removes split Elliott group objects while retaining GMMA headings");
        Check(Number("Panel-HeaderBackground",OBJPROP_XDISTANCE)+Number("Panel-HeaderBackground",OBJPROP_XSIZE)<=Number("Panel-Background",OBJPROP_XDISTANCE)+Number("Panel-Background",OBJPROP_XSIZE),"narrow table ends within the shared frame");
        Check(panel.getSelectedTimeFrame()==PERIOD_M5 && panel.isSavedMode(),"header fallback preserves selection and data source");
        return "PASS "+checks+" GMMA grouped header assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ GMMA grouped header assertions")

    def test_split_elliot_cells_keep_values_tooltips_selection_and_narrow_fallback(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        Height=1000;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");
        ElliotTableRowData row=live.frames[6].row;
        row.mainWave="3";row.subWave="iii";row.originalWave="5";row.isConfirmed=0;row.isAdded=1;
        row.previousMotiveSubElliotIndex=3;row.originalWaveIndex=5;
        row.hasPointFibonacciExpansionPercent=true;row.pointFibonacciExpansionPercent=161.8;
        row.pointPipsDiff=-12.5;row.pointRate=159.234;
        live.frames[6].jpyPipsText="-18.8 pips";live.frames[6].jpyPipsTooltip="Current USDJPY Bid 150";
        Check(panel.updateLive(live),"wide live panel draws split wave cells");
        Check(Text("Panel-Row5-ElliotJpyPips")=="-18.8p" && Objects["Panel-Row5-ElliotJpyPips"].texts[OBJPROP_TOOLTIP]=="Current USDJPY Bid 150","live JPY value and current-rate explanation reach list");
        panel.onObjectClick("Panel-Row5-ElliotJpyPips");
        Check(Text("Panel-DetailLabel12")=="JPY換算" && Text("Panel-DetailValue12")=="-18.8 pips","live row selection exposes the same conversion in details");
        int[] order={0,1,2,3,4,5,6,7,8,12,9,10,11};
        for(int i=1;i<order.Length;i++){
            string previous="Panel-DetailLabel"+order[i-1],current="Panel-DetailLabel"+order[i];
            Check(Number(previous,OBJPROP_YDISTANCE)<Number(current,OBJPROP_YDISTANCE)
               || (Number(previous,OBJPROP_YDISTANCE)==Number(current,OBJPROP_YDISTANCE)
                   && Number(previous,OBJPROP_XDISTANCE)<Number(current,OBJPROP_XDISTANCE)),"detail order "+i);
        }
        string[] keys={"Direction","MainWave","SubWave","OriginalWave","Confirmed","Added","PreviousSub","Fibonacci","Pips","Price"};
        string[] values={"▼","3","iii","5","未確定","★","3","FE 161.8%","-12.5p","159.234"};
        string[] headers={"向","主","副","元","確定","補","前副","F／FE","pips","価格"};
        for(int i=0;i<keys.Length;i++) {
            string name="Panel-Row5-Elliot"+keys[i];
            Check(Text(name)==values[i],"independent wave cell value: "+keys[i]);
            Check(Text("Panel-HeaderElliot"+keys[i])==headers[i],"independent wave header: "+keys[i]);
            Check(Number(name,OBJPROP_FONTSIZE)==11,"split cells preserve configured font size: "+keys[i]);
            Check(Objects[name].texts[OBJPROP_TOOLTIP].Contains(values[i]),"cell tooltip preserves complete value: "+keys[i]);
        }
        Check(!Objects.ContainsKey("Panel-Row5-Elliot") && Text("Panel-Row5-BuySell")=="BUY","split wave direction stays separate from unchanged analysis column");
        string[] liveNames=Objects.Keys.Where(name=>name.StartsWith("Panel-Row5-Elliot",StringComparison.Ordinal)).Select(name=>name.Replace(panel.getObjectPrefix(),"Panel-")).OrderBy(name=>name).ToArray();
        ElliotPanelData saved=Data("USDJPY",true);saved.frames[6].row=Clone(row);
        panel.showSaved(saved);
        string[] savedNames=Objects.Keys.Where(name=>name.StartsWith("Panel-Row5-Elliot",StringComparison.Ordinal)).Select(name=>name.Replace(panel.getObjectPrefix(),"Panel-")).OrderBy(name=>name).ToArray();
        Check(liveNames.SequenceEqual(savedNames),"live and saved share JPY column and separator keys");
        Check(Text("Panel-HeaderElliotJpyPips")=="円換算" && Text("Panel-Row5-ElliotJpyPips")=="—","saved list exposes missing JPY conversion");
        Check(Number("Panel-Row5-ElliotPips",OBJPROP_XDISTANCE)<Number("Panel-Row5-ElliotJpyPips",OBJPROP_XDISTANCE)
            && Number("Panel-Row5-ElliotJpyPips",OBJPROP_XDISTANCE)<Number("Panel-Row5-ElliotPrice",OBJPROP_XDISTANCE),"JPY sits between pips and price");
        saved.frames[6].jpyPipsText="30.0 pips";saved.frames[6].jpyPipsTooltip="Saved USDJPY Bid 150";panel.updateSaved(saved);
        Check(Text("Panel-Row5-ElliotJpyPips")=="30.0p" && Objects["Panel-Row5-ElliotJpyPips"].texts[OBJPROP_TOOLTIP]=="Saved USDJPY Bid 150","JPY value and saved-rate explanation reach list");
        for(int i=0;i<keys.Length;i++) Check(Text("Panel-Row5-Elliot"+keys[i])==values[i],"saved adapter data uses same visible cells: "+keys[i]);
        panel.setExpanded(false);
        Check(panel.onObjectClick("Panel-Row15-ElliotPrice")==DrawElliotPanel.ELLIOT_PANEL_ACTION_HANDLED && panel.getSelectedTimeFrame()==PERIOD_M15 && panel.isExpanded(),"split price cell retains row selection and detail expansion");
        Check(Text("Panel-DetailTitle")=="波動詳細パネル｜M15","split selection shows the correct detail timeframe");
        panel.setExpanded(false);panel.onObjectClick("Panel-Row5-ElliotSubWave");
        Check(panel.getSelectedTimeFrame()==PERIOD_M5,"any split cell selects the corresponding timeframe");
        Width=1067;panel.draw();
        Check(Objects.ContainsKey("Panel-Row5-Elliot") && !Objects.ContainsKey("Panel-Row5-ElliotDirection"),"panel width below 1044 restores one wave column and removes split cells");
        Check(Objects["Panel-Row5-Elliot"].texts[OBJPROP_TOOLTIP].Contains("▼3.iii[5][FE161.8%]<-12.5p>159.234"),"narrow fallback keeps the full established wave summary in its tooltip");
        Check(Objects["Panel-Row5-Elliot"].texts[OBJPROP_TOOLTIP].Contains("JPY:30.0p") && !Objects.ContainsKey("Panel-Row5-ElliotJpyPips"),"narrow fallback retains JPY conversion without stale split cell");
        Check(Text("Panel-HeaderElliot")=="Elliot" && panel.getSelectedTimeFrame()==PERIOD_M5,"narrow fallback preserves selected timeframe and original header");
        Width=1068;panel.draw();
        Check(!Objects.ContainsKey("Panel-Row5-Elliot") && Objects.ContainsKey("Panel-Row5-ElliotDirection"),"1044-pixel panel threshold restores split columns");
        Check(panel.getSelectedTimeFrame()==PERIOD_M5 && panel.isSavedMode(),"resize never changes selected data source");
        return "PASS "+checks+" split panel assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ split panel assertions")

    def test_split_elliot_renderer_fits_the_full_536_pixel_region_and_retains_long_tooltips(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        ElliotTableRowData row=new ElliotTableRowData { hasData=true,mainWave="3",subWave=new string('i',24),
            originalWave="5",isUptrend=0,isBuy=1,isConfirmed=0,isAdded=1,previousMotiveSubElliotIndex=3,
            originalWaveIndex=5,hasPointFibonacciExpansionPercent=true,pointFibonacciExpansionPercent=161.8,
            hasPointPipsDiff=true,pointPipsDiff=-12.5,hasPointRate=true,pointRate=159.234 };
        ElliotTablePalette palette=new ElliotTablePalette();ElliotTableLayout layout=new ElliotTableLayout();
        layout.originX=40;layout.originY=70;layout.columnXs[4]=400;layout.columnWidths[4]=536;
        layout.paddingX=3;layout.paddingY=3;layout.clipText=true;layout.showSeparators=true;layout.splitElliot=true;
        layout.showGmma=true;layout.gmmaColumnXs[0]=288;layout.gmmaColumnXs[1]=344;
        layout.gmmaColumnWidths[0]=56;layout.gmmaColumnWidths[1]=56;
        for(int i=0;i<4;i++) layout.columnVisible[i]=false;
        Check(DrawElliotTable.drawHeader(0,"Header-",layout) && DrawElliotTable.drawRow(0,"Row-",row,3,palette,layout),"536-pixel split area draws header and row");
        string[] keys={"Direction","MainWave","SubWave","OriginalWave","Confirmed","Added","PreviousSub","Fibonacci","Pips","Price"};
        int[] widths={32,32,40,32,56,32,48,98,82,84};
        long start=Number("Row-ElliotDirection",OBJPROP_XDISTANCE),position=start;
        for(int i=0;i<keys.Length;i++) {
            string name="Row-Elliot"+keys[i];
            Check(Number(name,OBJPROP_XDISTANCE)==position,"successive cell position matches allocated width: "+keys[i]);
            Check(Number("Header-Elliot"+keys[i],OBJPROP_XDISTANCE)==position-3+widths[i]/2
                && Number("Header-Elliot"+keys[i],OBJPROP_ANCHOR)==ANCHOR_UPPER,"header centers in its data cell: "+keys[i]);
            Check(Text(name).Length*8<=widths[i],"measured text stays inside subcolumn: "+keys[i]);
            Check(Number(name,OBJPROP_YDISTANCE)==73 && Number(name,OBJPROP_FONTSIZE)==11,"split labels retain row position and font");
            position+=widths[i];
        }
        Check(position-start==536 && Number("Row-ElliotPrice",OBJPROP_XDISTANCE)+Text("Row-ElliotPrice").Length*8<=40+400+536,"final price text stays inside the complete 536-pixel region");
        Check(Text("Row-ElliotSubWave").EndsWith("…") && Objects["Row-ElliotSubWave"].texts[OBJPROP_TOOLTIP].Contains(row.subWave),"long subwave is clipped but complete value remains in tooltip");
        Check(!Objects.ContainsKey("Row-Elliot") && !Objects.ContainsKey("Header-Elliot"),"split rendering creates no overlapping composite wave label");
        ElliotTableLayout legacy=new ElliotTableLayout();legacy.columnXs[4]=400;legacy.columnWidths[4]=536;
        for(int i=0;i<4;i++) legacy.columnVisible[i]=false;
        Check(!legacy.splitElliot && !legacy.showGmma && legacy.groupHeaderHeight==0 && DrawElliotTable.drawRow(0,"Legacy-",row,3,palette,legacy),"nonpanel callers keep original default layout");
        Check(Text("Legacy-Elliot").Contains("▼3."+row.subWave) && !Objects.ContainsKey("Legacy-ElliotMainWave"),"legacy chart table retains its composite wave text");
        Check(!Objects.ContainsKey("Legacy-GmmaTrend") && !Objects.ContainsKey("Legacy-GmmaCross"),"legacy five-column drawing does not add duplicate GMMA labels");
        layout.columnWidths[4]=0;
        Check(DrawElliotTable.drawRow(0,"Row-",row,3,palette,layout) && !Objects.ContainsKey("Row-ElliotPrice"),"empty fitted label removes its prior object instead of retaining a stale value or MT5 Label");
        layout.columnWidths[4]=536;
        FailName="Failed-ElliotSubWave";
        Check(!DrawElliotTable.drawRow(0,"Failed-",row,3,palette,layout) && Objects.ContainsKey("Failed-ElliotPrice"),"split-cell creation failure is reported while later cells still draw");
        return "PASS "+checks+" split renderer assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ split renderer assertions")

    def test_split_elliot_formatter_distinguishes_unknown_absent_and_recorded_zero(self):
        source = "using System;using System.Globalization;\n" + table_fixture() + r'''
public class SplitFormatterFixture {
    static int checks;
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    public static string Run() {
        ElliotTableRowData row=new ElliotTableRowData();
        for(int i=0;i<10;i++) Check(ElliotTableFormatter.elliotCellText(row,i,3)=="?","missing entire row remains unknown: "+i);
        row.hasData=true;row.mainWave=null;row.subWave=null;row.originalWave=null;
        Check(ElliotTableFormatter.elliotCellText(row,1,3)=="?" && ElliotTableFormatter.elliotCellText(row,2,3)=="—" && ElliotTableFormatter.elliotCellText(row,3,3)=="?","unknown main/original wave differs from absent optional subwave");
        row.isUptrend=0;row.isConfirmed=0;row.isAdded=0;row.previousMotiveSubElliotIndex=0;row.originalWaveIndex=1;
        Check(ElliotTableFormatter.elliotCellText(row,0,3)=="▼" && ElliotTableFormatter.elliotCellText(row,4,3)=="未確定","false flags have meaningful display values");
        Check(ElliotTableFormatter.elliotCellText(row,5,3)=="—" && ElliotTableFormatter.elliotCellText(row,6,3)=="—" && ElliotTableFormatter.elliotCellText(row,7,3)=="—","normal point, no preceding subwave and wave one use absence marker");
        row.originalWaveIndex=2;row.pointFibonacciPercent=0;row.hasPointFibonacciPercent=true;
        row.hasPointFibonacciExpansionPercent=true;row.pointFibonacciExpansionPercent=161.8;
        Check(ElliotTableFormatter.elliotCellText(row,7,3)=="F 0.0%","even original wave selects recorded zero retracement");
        row.originalWaveIndex=3;
        Check(ElliotTableFormatter.elliotCellText(row,7,3)=="FE 161.8%","odd original wave selects expansion independently of current label");
        row.hasPointFibonacciExpansionPercent=false;
        Check(ElliotTableFormatter.elliotCellText(row,7,3)=="FE ?","missing expansion is explicit without inventing zero");
        row.originalWaveIndex=2;row.hasPointFibonacciPercent=false;
        Check(ElliotTableFormatter.elliotCellText(row,7,3)=="F ?","missing retracement retains known F type");
        row.originalWaveIndex=-1;
        Check(ElliotTableFormatter.elliotCellText(row,7,3)=="?","unknown original wave does not infer F or FE");
        row.hasPointPipsDiff=true;row.pointPipsDiff=0;row.hasPointRate=true;row.pointRate=0;
        Check(ElliotTableFormatter.elliotCellText(row,8,3)=="0.0p" && ElliotTableFormatter.elliotCellText(row,9,3)=="0.000","recorded zeros remain numeric in split cells");
        row.hasPointPipsDiff=false;row.hasPointRate=false;
        Check(ElliotTableFormatter.elliotCellText(row,8,3)=="?" && ElliotTableFormatter.elliotCellText(row,9,3)=="?","missing numeric metrics differ from zero");
        Check(ElliotTableFormatter.elliotCellTooltip(row,8,3).Contains("?") && ElliotTableFormatter.elliotCellTooltip(row,8,3).Contains("未記録"),"unknown marker tooltip explains missing value");
        Check(ElliotTableFormatter.elliotCellTooltip(row,5,3).Contains("該当なし"),"absence tooltip explains normal point");
        row.isAdded=1;
        Check(ElliotTableFormatter.elliotCellText(row,5,3)=="★" && ElliotTableFormatter.elliotCellTooltip(row,5,3).Contains("補完"),"added marker has an explanatory tooltip");
        row.mainWave="3";row.subWave=new string('i',40);
        Check(ElliotTableFormatter.elliotCellTooltip(row,2,3).Contains(row.subWave),"formatter preserves full subwave for renderer tooltip");
        row.pointRate=1.234567891;row.hasPointRate=true;
        Check(ElliotTableFormatter.elliotCellText(row,9,11)=="1.23456789","price precision retains existing eight-digit limit");
        ElliotTablePalette palette=new ElliotTablePalette();
        row.hasGmmaTrendCount=true;row.gmmaTrendCount=int.MinValue;
        row.hasGmmaCrossCount=true;row.gmmaCrossCount=int.MaxValue;
        Check(ElliotTableFormatter.gmmaCellText(row,0)=="-2147483648" && ElliotTableFormatter.gmmaCellText(row,1)=="+2147483647","GMMA formatter preserves the full signed integer range");
        Check(ElliotTableFormatter.gmmaCellColor(row,0,palette)==palette.downColor && ElliotTableFormatter.gmmaCellColor(row,1,palette)==palette.upColor,"GMMA extreme counts retain sign colors without overflow");
        Check(ElliotTableFormatter.gmmaCellTooltip(row,1).Contains("+2147483647"),"GMMA tooltip preserves the full unclipped signed value");
        Check(ElliotTableFormatter.gmmaCellText(row,0,true)=="<-1K" && ElliotTableFormatter.gmmaCellText(row,1,true)==">+1K","out-of-range GMMA");
        Check(ElliotTableFormatter.gmmaCellText(row,-1)=="" && ElliotTableFormatter.gmmaCellTooltip(row,2)=="","invalid GMMA columns are not displayed");
        row.clear();
        Check(!row.hasGmmaTrendCount && !row.hasGmmaCrossCount && row.gmmaTrendCount==0 && row.gmmaCrossCount==0,"row reset clears both previous GMMA values and availability flags");
        Check(ElliotTableFormatter.gmmaCellText(row,0)=="?" && ElliotTableFormatter.gmmaCellColor(row,1,palette)==palette.unknownColor,"reset count defaults cannot be mistaken for recorded zero");
        return "PASS "+checks+" split formatter assertions";
    }
}
'''
        self.assertRegex(run_csharp(source, "[SplitFormatterFixture]::Run()\n"), r"PASS \d+ split formatter assertions")

    def test_saved_selection_survives_live_updates_and_returns_to_latest_cache(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        Check(panel.isVisible() && !panel.isExpanded() && !panel.isSavedMode(),"initial mode is visible current list");
        ElliotPanelData live=Data("LIVE-A"),saved=Data("SAVED-A",true);
        saved.savedAlertId=42;
        Check(panel.isLiveMode() && !panel.isSavedObservationMode() && !panel.isSavedAlertMode() && panel.getSavedAlertId()==0,"live selection has no saved alert owner");
        Check(panel.updateLive(live) && Text("Panel-Title").Contains("現在"),"live data uses current header");
        Check(Objects.ContainsKey("Panel-Row1-TimeFrame") && !Objects.ContainsKey("Panel-DetailTitle"),"live M1 appears in compact list");
        Check(!Objects.ContainsKey("Panel-Previous") && !Objects.ContainsKey("Panel-Live"),"current mode does not show history navigation");
        Check(!Objects.ContainsKey("Panel-Metadata"),"empty text does not create MT5's default Label object");
        panel.onObjectClick("Panel-Row1-ElliotMainWave");
        Check(panel.getSelectedTimeFrame()==PERIOD_M1,"row click stores timeframe rather than array index");
        Check(panel.showSaved(saved) && panel.isSavedMode() && panel.isExpanded(),"marker selection opens saved details");
        Check(Text("Panel-DetailLabel12")=="JPY換算" && Text("Panel-DetailValue12")=="—","saved panel adds missing JPY pips field");
        Check(panel.isSavedAlertMode() && !panel.isLiveMode() && !panel.isSavedObservationMode() && panel.getSavedAlertId()==42,"saved alert identity is retained separately from bar time");
        Check(panel.getSelectedTimeFrame()==PERIOD_M5 && !Objects.ContainsKey("Panel-Row1-TimeFrame"),"saved source without M1 falls back to M5 without inventing a row");
        Check(Text("Panel-Title").Contains("保存") && Text("Panel-DetailTitle")=="波動詳細パネル｜M5","same panel switches title, rows and selected details");
        Check(Objects.ContainsKey("Panel-Previous") && Objects.ContainsKey("Panel-Next") && Objects.ContainsKey("Panel-Live"),"saved navigation and current button appear together");
        Check(Text("Panel-StrengthTitle").Contains("履歴") && Number("Panel-StrengthLongMedium3",OBJPROP_COLOR)==clrAqua && Number("Panel-StrengthLongMedium4",OBJPROP_COLOR)==clrHotPink,"saved strength source and independent gap/delta colors retained");
        saved.strength.mediumShort.valid=true;saved.strength.mediumShort.comparable=false;
        saved.strength.mediumShort.gap=-2;saved.strength.mediumShort.delta=3;
        panel.updateSaved(saved);
        Check(Text("Panel-StrengthMediumShort4")=="比較なし" && Number("Panel-StrengthMediumShort4",OBJPROP_COLOR)==clrSilver
            && Number("Panel-StrengthMediumShort3",OBJPROP_COLOR)==clrHotPink,"missing comparison preserves gap only");
        saved.strength.mediumShort.valid=false;panel.updateSaved(saved);
        Check(Text("Panel-StrengthMediumShort3")=="未記録","missing period clears stale gap");
        saved.strength.enabled=false;panel.updateSaved(saved);
        Check(Text("Panel-StrengthStatus")=="通貨強弱OFF" && !Objects.ContainsKey("Panel-StrengthLongMedium3"),"disabled strength clears rows");
        saved.strength.enabled=true;panel.updateSaved(saved);
        panel.onObjectClick("Panel-Row15-ElliotMainWave");
        int objectCount=Objects.Count;
        live.symbolName="LIVE-B";live.frames[7].row.mainWave="5";
        panel.updateLive(live);
        Check(Objects.Count==objectCount && Text("Panel-Title").Contains("SAVED-A") && panel.getSelectedTimeFrame()==PERIOD_M15,"live refresh does not redraw saved content or reset selected timeframe");
        live.symbolName="CALLER-MUTATED";
        Check(panel.onObjectClick("Panel-Previous")==DrawElliotPanel.ELLIOT_PANEL_ACTION_PREVIOUS && panel.onObjectClick("Panel-Next")==DrawElliotPanel.ELLIOT_PANEL_ACTION_NEXT,"navigation returns actions for the cached history controller");
        long selectedTime=panel.getSavedTime();
        panel.onObjectClick("Panel-Expand");
        Check(!panel.isExpanded() && !Objects.ContainsKey("Panel-DetailTitle"),"collapse removes details using the same frame");
        saved.savedTime+=300;saved.symbolName="SAVED-B";saved.canNext=false;
        panel.showSaved(saved);
        Check(!panel.isExpanded() && panel.getSelectedTimeFrame()==PERIOD_M15 && panel.getSavedTime()==selectedTime+300,"previous/next replacement preserves collapse and timeframe");
        Check(panel.onObjectClick("Panel-Next")==DrawElliotPanel.ELLIOT_PANEL_ACTION_HANDLED && Number("Panel-Next",OBJPROP_STATE)==0,"disabled edge consumes click without navigating");
        Check(panel.onObjectClick("Other-Live")==DrawElliotPanel.ELLIOT_PANEL_ACTION_NONE && panel.isSavedMode(),"other panel controls cannot change this view");
        Check(panel.onObjectClick("Panel-Live")==DrawElliotPanel.ELLIOT_PANEL_ACTION_HANDLED && !panel.isSavedMode(),"current button restores current mode");
        Check(!Objects.ContainsKey("Panel-DetailValue12"),"return to current mode removes saved-only JPY field");
        Check(panel.getSavedAlertId()==0,"current button releases alert navigation ownership");
        Check(Text("Panel-Title").Contains("LIVE-B") && !Text("Panel-Title").Contains("CALLER-MUTATED"),"return displays latest copied live cache");
        Check(panel.getSelectedTimeFrame()==PERIOD_M15 && panel.getSavedTime()==0 && !Objects.ContainsKey("Panel-Next"),"return preserves timeframe and clears saved navigation display");
        Check(Text("Panel-Row1-ElliotDirection")=="▼" && Text("Panel-Row1-ElliotMainWave")=="5","live values updated while history was selected");
        panel.showSaved(saved);
        Check(panel.onObjectClick("Panel-Close")==DrawElliotPanel.ELLIOT_PANEL_ACTION_CLOSED && !panel.isVisible(),"close hides one shared panel");
        Check(Objects.Count==0 && !panel.containsPoint(20,20),"closed panel removes its objects and no longer intercepts chart clicks");
        panel.updateLive(Data("LIVE-C"));saved.canNext=true;panel.updateSaved(saved);
        Check(Objects.Count==0 && !panel.isVisible() && panel.isSavedMode(),"background cache updates cannot reopen a closed panel");
        panel.setVisible(true);
        Check(panel.isSavedMode() && Text("Panel-Title").Contains("SAVED-B"),"reopen preserves selected mode");
        panel.showLive();
        Check(Text("Panel-Title").Contains("LIVE-C"),"current button after close uses the newest cache");
        panel.onObjectClick("Panel-Row1-ElliotMainWave");
        ElliotPanelData shorter=Data("H1");shorter.rowCount=5;
        panel.updateLive(shorter);
        Check(panel.getSelectedTimeFrame()==PERIOD_H1,"missing selected timeframe and M5 fall back to final available row");
        return "PASS "+checks+" shared panel state assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ shared panel state assertions")

    def test_panel_layout_details_missing_values_and_narrow_chart_controls(self):
        source = self.panel_source() + PANEL_SETUP + r'''
    public static string Run() {
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");
        live.frames[6].row.pointRate=0;live.frames[6].row.hasPointRate=true;
        live.frames[6].row.subWave=null;live.frames[6].row.originalWave=null;
        panel.updateLive(live);panel.setExpanded(true);
        Check(Text("Panel-DetailValue1")=="なし" && Text("Panel-DetailValue2")=="未記録","absent subwave and unknown original wave retain different meanings");
        Check(Text("Panel-DetailValue8")=="0.0 pips" && Text("Panel-DetailValue9")=="0.000","recorded zero in details never becomes missing");
        Check(Text("Panel-DetailValue10").StartsWith("JST ") && Text("Panel-DetailValue11")=="下降 ▼","point time and wave direction remain independent of BUY analysis");
        Check(Objects.ContainsKey("Panel-ExtraTitle") && Text("Panel-ExtraValue0")=="+2","expanded current panel includes extra oscillators");
        long panelBottom=Number("Panel-Background",OBJPROP_YDISTANCE)+Number("Panel-Background",OBJPROP_YSIZE);
        Check(Number("Panel-Hint",OBJPROP_YDISTANCE)<panelBottom && Number("Panel-ExtraValue0",OBJPROP_YDISTANCE)<Number("Panel-Hint",OBJPROP_YDISTANCE),"details, strength, extras and hint occupy separate rows");
        Check(panel.containsPoint(20,20) && !panel.containsPoint(0,0) && !panel.containsPoint(1300,790),"click interception matches panel bounds");
        ElliotPanelData saved=Data("USDJPY",true);
        saved.frames[6].row.hasData=false;panel.showSaved(saved);
        Check(Text("Panel-DetailValue9")=="未記録" && Text("Panel-DetailValue10")=="未記録","missing saved row does not inherit live values");
        Check(!Objects.ContainsKey("Panel-ExtraTitle"),"saved data without extra indicators removes live extra objects");
        ObjectCreate(0,"Other-Label",OBJ_LABEL,0,0,0);panel.draw();
        Check(Objects.ContainsKey("Other-Label"),"redraw only removes owned prefix");
        Width=700;Height=430;panel.draw();
        Check(Objects.ContainsKey("Panel-Row5-TimeFrame") && !Objects.ContainsKey("Panel-DetailTitle") && Text("Panel-Hint").Contains("広げる"),"short chart retains list and explains hidden details");
        Check(Number("Panel-Row5-Background",OBJPROP_YSIZE)==20 && Number("Panel-HeaderBackground",OBJPROP_YSIZE)==40,"compressed rows preserve the extra group heading height");
        Check(Number("Panel-Row49153-Background",OBJPROP_YDISTANCE)==Number("Panel-HeaderBackground",OBJPROP_YDISTANCE)+Number("Panel-HeaderBackground",OBJPROP_YSIZE),"compressed first row still starts below the complete two-level header");
        Check(Number("Panel-Background",OBJPROP_XDISTANCE)+Number("Panel-Background",OBJPROP_XSIZE)<=Width && Number("Panel-Background",OBJPROP_YDISTANCE)+Number("Panel-Background",OBJPROP_YSIZE)<=Height,"panel frame fits chart bounds");
        Width=400;Height=220;panel.draw();
        Check(Objects.ContainsKey("Panel-Small") && !Objects.ContainsKey("Panel-Row5-TimeFrame"),"narrow chart shows explicit list size message");
        Check(Objects.ContainsKey("Panel-Live") && Objects.ContainsKey("Panel-Close") && Objects.ContainsKey("Panel-Expand"),"narrow chart keeps return, close and fold controls available");
        foreach(string key in new string[]{"Live","Close","Expand","Previous","Next"}) {
            Check(Number("Panel-"+key,OBJPROP_XDISTANCE)>=0 && Number("Panel-"+key,OBJPROP_XDISTANCE)+Number("Panel-"+key,OBJPROP_XSIZE)<=Width,"narrow button inside chart: "+key);
        }
        Width=1400;Height=800;panel.draw();FailName="Panel-Title";
        ObjectDelete(0,"Panel-Title");
        DrawChartObjectRegistry.registryTick+=7000;
        Check(!panel.draw() && Objects.ContainsKey("Panel-Close"),"drawing failure reported without suppressing remaining controls");
        FailName="";saved.rowCount=0;saved.status="このM5時刻の記録はありません。";
        panel.showSaved(saved);
        Check(Text("Panel-Empty").Contains("記録はありません") && Objects.ContainsKey("Panel-Live") && !Objects.ContainsKey("Panel-Row5-TimeFrame"),"missing observation keeps navigation and explanation without invented rows");
        return "PASS "+checks+" shared panel layout assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ shared panel layout assertions")


LIVE_API = r'''
public class MarketContext {
    public string symbolName="USDJPY",timeFrameLabel="M1";public int timeFrame=1,digits=3;public double pointSize=0.001;
}
public class TradeTimeInfo { public long jstTime=1795525200,serverTime=1795500000; }
public class TimeJapanUtil { public static long getJapanTime(long time) { return time+7*3600; } }
public class StringUtil { public static string addSign(int value) { return value.ToString("+0;-0;0",CultureInfo.InvariantCulture); } }
public class PriceMovementInfo {
    public bool isValid=true,isSpreadValid=true;public int level=3;public double activityRatio=1.25;
    public double averageRangePips=2.5,referenceAtrPips=2,rangeSpreadRatio=5;public long referenceBarTime=1795499700;
}
public class Ema { public bool isBuy=true,isSell=false; }
public class Stochastic { public int count; }
public class Oscillator {
    public Ema ema200=new Ema();public PriceMovementInfo priceMovement=new PriceMovementInfo();
    public Stochastic stochasticShort=new Stochastic { count=2 },stochasticMiddle=new Stochastic { count=-3 },stochasticLong=new Stochastic();
    public int gmmaTrendCount=4,gmmaCrossCount=-5;
    public string getStochasticMainOrderText() { return "SMO fixture"; }
    public int getStochasticMainOrderColor() { return 42; }
}
public class ZigZagPoint {
    public string elliotLabel="3",subElliotLabel="i",orgElliotLabel="2";
    public int orgElliotIndex=2,elliotIndex=3,subElliotIndex=1;public bool isAddedPoint,isPeak;
    public long barTime=1795499700;
    public double pipsDiff=-12.5,fibonacciPercent=61.8,fibonacciExpansionPercent=161.8,rate=159.234;
}
public class PointList {
    public ZigZagPoint[] values=new ZigZagPoint[0];
    public int Total() { return values.Length; }
    public ZigZagPoint At(int index) { return values[index]; }
}
public class RateUtil {
    public static double getPoint(MarketContext context) { return context.pointSize; }
    public static double getDiffPips(double start,double end,MarketContext context) {
        double factor=(context.digits==3 || context.digits==5) ? 10 : 1;
        return Math.Abs(Math.Round((end-start)/(context.pointSize*factor),1,MidpointRounding.AwayFromZero));
    }
}
public class Wave {
    public MarketContext marketContext=new MarketContext();
    public PointList zigZagPointList=new PointList();
    public bool isUptrend=false,isConfirmed=true;public int previous=3;
    public string previousLastElliotLabel="A";public ZigZagPoint point=new ZigZagPoint();
    public ZigZagPoint getLatestPoint() { return point; }
    public int getPreviousMotiveSubElliotIndex() { return previous; }
}
public class Elliot {
    public bool isBuy=true;public MarketContext marketContext=new MarketContext();
    public Oscillator oscillator=new Oscillator();public Wave wave=new Wave();
    public Wave getLatestWave() { return wave; }
}
public class ElliotList {
    public Elliot[] values=new Elliot[0];public int Total() { return values.Length; }
    public Elliot At(int index) { return values[index]; }
}
public class ElliotAll {
    public MarketContext marketContext=new MarketContext();public TradeTimeInfo tradeTimeInfo=new TradeTimeInfo();
    public ElliotList elliotList=new ElliotList();public string symbolNameLeft="USD",symbolNameRight="JPY";
}
public class CurrencyStrengthPairRankInfo {
    public string baseCurrency="USD",quoteCurrency="JPY";
    public long m5BarTime=1795500000,runId=19;
    public int baseLongMediumTermAverageRank=2,quoteLongMediumTermAverageRank=7,
        baseMediumShortTermAverageRank=6,quoteMediumShortTermAverageRank=3;
}
public class CurrencyStrengthRankGapDirectionInfo {
    public bool enabled,waiting,currentAvailable,hasPrevious;
    public long targetM5BarTime;public int currentGap,previousGap;
}
public class CurrencyStrengthExecutionInfo : MqlApi {
    public const int CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR=-1,CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED=0,
        CURRENCY_STRENGTH_EXECUTION_STATUS_DATABASE_NOT_FOUND=1,CURRENCY_STRENGTH_EXECUTION_STATUS_RECORD_NOT_FOUND=2,
        CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND=3;
    public int status=3;public long targetM5BarTime=1795500000;public string sourceMode="LIVE";
    public CurrencyStrengthPairRankInfo pairRankInfo=new CurrencyStrengthPairRankInfo();
    public CurrencyStrengthRankGapDirectionInfo longMediumGapDirection=new CurrencyStrengthRankGapDirectionInfo(),
        mediumShortGapDirection=new CurrencyStrengthRankGapDirectionInfo();
'''


def live_fixture():
    execution = (ROOT / "Include/Mstng/Strength/CurrencyStrengthExecutionInfo.mqh").read_text(encoding="utf-8-sig")
    execution = execution.replace(") const {", ") {")
    api = LIVE_API.replace("public class CurrencyStrengthRankGapDirectionInfo {",
                           "public class CurrencyStrengthRankGapDirectionInfo {" + gap_methods("matchesCurrent", "canComparePrevious"))
    result = api + extracted_methods(execution, ("hasValidRanks", "isAvailable", "isExactM5Bar")) + "}\n"
    source = (DRAW / "Panel/Adapter/ElliotPanelLiveAdapter.mqh").read_text(encoding="utf-8-sig")
    opening = source.index("class ElliotPanelLiveAdapter {") + len("class ElliotPanelLiveAdapter {")
    body = source[opening:block_end(code_only(source), opening - 1)]
    body = re.sub(r"\b(?:public|private)\s*:", "", body)
    body = syntax(body)
    body = re.sub(r"\b(ElliotAll|Elliot|Wave|ZigZagPoint)\s*\*", r"\1 ", body)
    body = re.sub(r"\(int\)((?:fromElliot|snapshot|fromWave|point|fromPriceMovement)\.[\w.]+)",
                  r"Convert.ToInt32(\1)", body)
    body = re.sub(r"^(\s{4})(?=static\s+)", r"\1public ", body, flags=re.M)
    result += parent_fixture() + oscillator_adapter_fixture()
    rank = (DRAW.parent / "Strength/Rank/CurrencyStrengthRankDeltaEvaluator.mqh").read_text(encoding="utf-8-sig")
    result += "public class CurrencyStrengthRankDeltaEvaluator {\n" + extracted_methods(
        rank, ("validRanks", "calculateGap", "calculateDelta")) + "}\n"
    result += wave_snapshot_fixture()
    body = body.replace("ElliotWaveSnapshot snapshot;", "var snapshot = new ElliotWaveSnapshot();")
    result += "public class ElliotPanelLiveAdapter : CurrencyStrengthExecutionInfo {\n" + body + "}\n"
    return result


class ElliotPanelLiveTests(unittest.TestCase):
    def test_live_panel_keeps_analysis_times_rows_extra_indicators_and_strength_sources(self):
        source = "using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
        source += API + table_fixture() + panel_data_fixture() + live_fixture() + r'''
public class LivePanelFixture : MqlApi {
    static int checks;
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    public static string Run() {
        ElliotPanelData data=new ElliotPanelData();CurrencyStrengthExecutionInfo strength=new CurrencyStrengthExecutionInfo();
        Check(!ElliotPanelLiveAdapter.build(null,strength,true,"加重",data) && data.rowCount==0 && data.status.Contains("準備待ち"),"missing analysis has an explicit state");
        ElliotAll all=new ElliotAll();Elliot first=new Elliot(),second=new Elliot();
        second.marketContext.timeFrame=5;second.marketContext.timeFrameLabel="M5";
        all.elliotList.values=new Elliot[]{first,null,second};
        Check(ElliotPanelLiveAdapter.build(all,strength,true,"加重",data),"available analysis builds one neutral panel");
        Check(data.rowCount==2 && data.frames[0].timeFrame==5 && data.frames[1].timeFrame==1,"analysis order reversed, null entries skipped, live M1 preserved");
        Check(data.symbolName=="USDJPY" && data.digits==3 && data.headerTime.StartsWith("分析 JST ") && data.metadata.Contains("チャート M1"),"symbol, precision and analysis timestamp retained");
        Check(data.frames[1].pointTime==first.wave.point.barTime && data.frames[1].pointJstTime==first.wave.point.barTime+7*3600,"point timestamp is separate from analysis timestamp");
        Check(data.frames[1].movementTooltip.Contains("2.5 pips") && data.frames[1].movementTooltip.Contains("ATR14") && data.frames[1].movementTooltip.Contains("5.00倍"),"live movement details remain available through panel cells");
        Check(data.frames[1].extraCount==5 && data.frames[1].extraValues[0]=="SMO fixture" && data.frames[1].extraColors[0]==42,"non-GMMA extra indicators remain in detail view");
        Check(data.frames[1].extraValues[1]=="+2" && data.frames[1].extraValues[2]=="-3" && data.frames[1].extraValues[3]=="0","oscillator counts preserve sign and recorded zero");
        Check(data.frames[1].extraColors[1]==data.palette.upColor && data.frames[1].extraColors[2]==data.palette.downColor && data.frames[1].extraColors[3]==data.palette.neutralColor,"extra indicator colors share the table palette");
        Check(data.frames[1].extraValues[4]=="A" && data.frames[1].extraColors[4]==data.palette.neutralColor,"previous corrective wave preserves its neutral color");
        Check(data.frames[1].row.hasGmmaTrendCount && data.frames[1].row.gmmaTrendCount==4 && data.frames[1].row.hasGmmaCrossCount && data.frames[1].row.gmmaCrossCount==-5,"GMMA counts move to the common table data");
        Check(!data.frames[1].extraLabels.Take(data.frames[1].extraCount).Any(label=>label.Contains("GMMA")),"GMMA is not duplicated in expanded extra indicators");
        Check(data.strength.status=="" && data.strength.longMedium.gap==5 && data.strength.mediumShort.gap==-3,"current rank direction is retained independently by period");
        Check(!data.strength.longMedium.comparable && !data.strength.mediumShort.comparable,"no previous cache is never invented as zero delta");
        Check(data.strength.title.Contains("現在") && data.strength.title.Contains("LIVE") && data.strength.tooltip.Contains("Run 19"),"current source is explicit");
        CurrencyStrengthRankGapDirectionInfo direction=strength.longMediumGapDirection;
        direction.enabled=true;direction.currentAvailable=true;direction.hasPrevious=true;direction.targetM5BarTime=strength.targetM5BarTime;direction.currentGap=5;direction.previousGap=7;
        ElliotPanelLiveAdapter.build(all,strength,true,"加重",data);
        Check(data.strength.longMedium.comparable && data.strength.longMedium.delta==-2,"positive rank gap can shrink");
        direction.waiting=true;ElliotPanelLiveAdapter.build(all,strength,true,"加重",data);
        Check(!data.strength.longMedium.comparable && data.strength.longMedium.delta==0,"waiting invalidates the previous comparison");
        direction.waiting=false;direction.currentGap=4;ElliotPanelLiveAdapter.build(all,strength,true,"加重",data);
        Check(!data.strength.longMedium.comparable,"different current rank cache cannot be compared");
        direction.currentGap=5;direction.targetM5BarTime-=300;ElliotPanelLiveAdapter.build(all,strength,true,"加重",data);
        Check(!data.strength.longMedium.comparable,"different M5 comparison cache rejected");
        strength.pairRankInfo.m5BarTime-=300;ElliotPanelLiveAdapter.build(all,strength,true,"加重",data);
        Check(data.strength.status.Contains("不一致") && !data.strength.longMedium.valid,"stale M5 source is not displayed as current ranks");
        strength.pairRankInfo.m5BarTime=strength.targetM5BarTime;strength.pairRankInfo.baseLongMediumTermAverageRank=0;
        ElliotPanelLiveAdapter.build(all,strength,true,"加重",data);
        Check(data.strength.status.Contains("不正") && !data.strength.longMedium.valid,"invalid ranks are distinguished from neutral ranks");
        strength.status=-1;ElliotPanelLiveAdapter.build(all,strength,true,"加重",data);
        Check(data.strength.status=="読取失敗","read error stays explicit");
        ElliotPanelLiveAdapter.build(all,strength,false,"加重",data);
        Check(!data.strength.enabled && data.strength.status=="通貨強弱OFF","disabled strength clears previously available values");
        first.wave=null;ElliotPanelLiveAdapter.build(all,strength,false,"加重",data);
        Check(data.frames[1].row.timeFrameLabel=="M1" && !data.frames[1].row.hasData && data.frames[1].extraCount==0,"missing wave keeps its timeframe but clears stale details");
        all.tradeTimeInfo.jstTime=0;ElliotPanelLiveAdapter.build(all,strength,false,"加重",data);
        Check(data.headerTime.StartsWith("分析 SRV "),"unknown JST uses labelled server time");
        all.tradeTimeInfo.serverTime=0;ElliotPanelLiveAdapter.build(all,strength,false,"加重",data);
        Check(data.headerTime=="分析時刻 未取得","unknown time is not epoch");
        all.elliotList.values=new Elliot[0];
        Check(!ElliotPanelLiveAdapter.build(all,strength,false,"加重",data) && data.rowCount==0,"empty analysis clears old rows");
        return "PASS "+checks+" live panel assertions";
    }
}
'''
        self.assertRegex(run_csharp(source, "[LivePanelFixture]::Run()\n"), r"PASS \d+ live panel assertions")


class ElliotPanelSavedTests(unittest.TestCase):
    def test_saved_record_adapter_keeps_seven_frames_capture_times_missing_data_and_navigation(self):
        from Panel.test_jpy_pip_conversion import conversion_fixture, panel_jpy_fixture
        api = PANEL_API.replace("public class MqlApi {", """public class MqlApi {
            public static int PeriodSeconds(int frame){return frame>=16385 ? (frame-16384)*3600 : frame*60;}""")
        source = ("using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
                  + api + table_fixture() + panel_data_fixture() + frame_fixture() + strength_fixture(include_period=False)
                  + conversion_fixture() + panel_jpy_fixture())
        source += r'''
public class M5ObservationSummary {
    public string correctionState="";public int correctionTimeFrame;
    public long id=1,runId=17,barTime=1795500000,jstTime=1795525200,captureTime=1795500012;
    public bool isPreviousRun;
 public string snapshotHash="",runUid="";
}
public class M5ObservationHistoryRecord : M5ObservationSummary {
    public M5ObservationHistoryStrength strength=new M5ObservationHistoryStrength();
 public JpyPipConversion jpyConversion=new JpyPipConversion();
 public M5ObservationHistoryFrame[] frames=new M5ObservationHistoryFrame[7];
 public void clear(){id=0;}
 public M5ObservationHistoryRecord() {
        int[] periods={49153,32769,16408,16388,16385,15,5};
        for(int i=0;i<7;i++) frames[i]=new M5ObservationHistoryFrame { timeFrame=periods[i] };
    }
''' + extracted_methods((ROOT / "Include/Mstng/Database/Query/ZigZagElliotM5ObservationHistoryData.mqh").read_text(encoding="utf-8-sig"), ("restoreSummary",)) + r'''
}
public class SavedPanelStub : MqlApi {
    public int filter;
    public int getSavedCorrectionFilter(){return filter;}
    public int shows;public ElliotPanelData shown;
    public bool showSaved(ElliotPanelData data) { shows++;shown=Clone(data);return true; }
}
public class SavedPanelFixture : MqlApi {
    static int currentPeriod=PERIOD_M5;
    static int periodReads;
    static int ChartPeriod(long chart) { periodReads++;return currentPeriod; }
    long chartId=0,selectedTime;
    long preparedNavigationTime;int navigationFilter;
    int checks;
    SavedPanelStub panel=new SavedPanelStub();
    static string ChartSymbol(long chart) { return "USDJPY"; }
    void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    public string Run() {
    var details=new M5ObservationDetailSource();
    savedPanelCache.setDetailSource(details);
    M5ObservationHistoryRecord record=new M5ObservationHistoryRecord();
        foreach(M5ObservationHistoryFrame frame in record.frames) {
            frame.hasData=true;frame.mainWave="3";frame.isUptrend=0;frame.isBuy=1;
            frame.isAdded=0;frame.isConfirmed=1;frame.hasPointRate=true;frame.pointRate=0;
            frame.pointTime=1795499700;frame.pointJstTime=1795524900;
            frame.gmmaTrendCount=-1;frame.hasGmmaTrendCount=true;frame.gmmaCrossCount=0;frame.hasGmmaCrossCount=true;
        }
        record.strength.enabled=true;record.strength.status="取得済み";record.strength.sourceMode="TESTER";
        record.strength.weightLabel="加重";record.strength.baseCurrency="USD";record.strength.quoteCurrency="JPY";
        record.strength.longMedium.valid=true;record.strength.longMedium.baseRank=2;record.strength.longMedium.quoteRank=7;
        record.strength.longMedium.gap=5;record.strength.longMedium.comparable=true;record.strength.longMedium.delta=-2;
        M5ObservationHistoryRecord previous=new M5ObservationHistoryRecord { barTime=record.barTime-900 },
            next=new M5ObservationHistoryRecord { barTime=record.barTime+300 };
        M5ObservationHistoryRecord[] records={previous,record,next};
        ElliotPanelData converted=new ElliotPanelData();
        converted.canPrevious=true;converted.canNext=true;converted.frames[7].extraCount=1;
        ResetCounts();
        ElliotPanelSavedAdapter.build(record,"EURUSD",5,converted);
        Check(converted.symbolName=="EURUSD" && converted.digits==5 && converted.savedTime==record.barTime,"adapter uses supplied symbol and digits without chart lookup");
        Check(converted.rowCount==7 && !converted.canPrevious && !converted.canNext && converted.frames[7].extraCount==0,"adapter clears prior state and leaves navigation to drawer");
        Check(CreateCalls==0 && DeleteCalls==0 && BulkDeleteCalls==0 && RedrawCalls==0,"saved conversion has no drawing side effects");
        showRecord(records,1,3,record.strength);
        ElliotPanelData shown=panel.shown;
        int periodReadsBefore=periodReads;
        updatePanelNavigation(records);
        Check(periodReads==periodReadsBefore,"first sync reuses the selection search");
        updatePanelNavigation(records);
        Check(periodReads-periodReadsBefore==1,"later sync rechecks the current records");
        preparedNavigationTime=record.barTime-300;
        updatePanelNavigation(records);
        Check(periodReads-periodReadsBefore==2,"changed selection cannot consume previous search");
        preparedNavigationTime=record.barTime;
        updatePanelNavigation(records,true);
        Check(periodReads-periodReadsBefore==3 && preparedNavigationTime==0,"out-of-range sync clears prepared search");
        Check(panel.shows==1 && shown.symbolName=="USDJPY" && shown.digits==3 && shown.savedTime==record.barTime,"selected saved record reaches the shared panel");
        Check(shown.rowCount==7 && shown.frames[6].timeFrame==PERIOD_M5 && shown.frames[6].row.timeFrameLabel=="M5","seven saved frames retain timeframe identity without a fabricated M1");
        Check(shown.headerTime.StartsWith("観測 JST ") && shown.metadata.StartsWith("Run 17 / 取得 SRV ") && shown.metadata.Contains("Run 17") && shown.metadata.Contains("ID 1"),"observation and capture timestamps are distinct and source metadata retained");
        Check(shown.frames[6].pointTime==record.frames[6].pointTime && shown.frames[6].pointJstTime==record.frames[6].pointJstTime,"saved point timestamps are copied without conversion or reanalysis");
        Check(shown.frames[6].row.hasPointRate && shown.frames[6].row.pointRate==0,"saved zero price remains recorded");
        Check(shown.frames[6].row.hasGmmaTrendCount && shown.frames[6].row.gmmaTrendCount==-1 && shown.frames[6].row.hasGmmaCrossCount && shown.frames[6].row.gmmaCrossCount==0,"saved adapter preserves negative-one and recorded-zero GMMA values with availability");
        Check(shown.frames[6].extraCount==0 && StringLen(shown.frames[6].movementTooltip)==0,"unsaved extras and live-only movement metrics are not invented");
        Check(shown.strength.title.Contains("同M5") && shown.strength.title.Contains("TESTER") && shown.strength.tooltip.Contains("保存時点の値とは限りません"),"same-M5 historical strength source is explicit");
        Check(shown.strength.longMedium.valid && shown.strength.longMedium.comparable && shown.strength.longMedium.gap==5 && shown.strength.longMedium.delta==-2,"saved ranks preserve independent gap and delta");
        Check(shown.canPrevious && shown.canNext && shown.hint.Contains("前まで 15分"),"visible navigation availability and gaps copied");
        Check(selectedTime==record.barTime,"opening panel updates the saved time");
        record.isPreviousRun=true;record.runId=12;showRecord(records,1,3,record.strength);
        Check(panel.shown.metadata.StartsWith("過去Run補完 / Run 12 / "),"supplemented record displays actual source Run before capture details");
        Check(panel.shown.rowCount==7 && panel.shown.canPrevious && panel.shown.canNext,"previous Run remains fully viewable and navigable");
        Check(ElliotPanelSavedAdapter.sourceText(record)=="過去Run補完 / Run 12","saved details use the previous Run label");
        record.isPreviousRun=false;record.runId=17;showRecord(records,1,3,record.strength);
        Check(!panel.shown.metadata.Contains("補完") && panel.shown.metadata.StartsWith("Run 17 / "),"replacement with target Run removes stale supplement label");
        record.frames[6].hasPointRate=false;record.frames[5].hasData=false;
        record.frames[6].hasGmmaCrossCount=false;
        record.jstTime=0;record.captureTime=0;showRecord(records,1,3,record.strength);
        Check(panel.shown.headerTime.StartsWith("観測 SRV ") && panel.shown.metadata.Contains("取得 SRV 未記録"),"unknown saved JST/capture time uses explicit fallback rather than epoch");
        Check(!panel.shown.frames[6].row.hasPointRate && !panel.shown.frames[5].row.hasData,"missing metrics and whole saved timeframe remain unknown");
        Check(!panel.shown.frames[6].row.hasGmmaCrossCount && ElliotTableFormatter.gmmaCellText(panel.shown.frames[6].row,1)=="?","saved adapter preserves missing GMMA even when its stored numeric field is zero");
        updatePanelNavigation(records);
        Check(savedPanelCache.data.canPrevious && savedPanelCache.data.canNext,"loaded records keep both navigation directions without markers");
        showRecord(records,1,3,record.strength);
        panel.filter=-1;updatePanelNavigation(records);
        Check(savedPanelCache.data.hint.Contains("前後に該当する補正なし"),"empty correction filter result explains disabled navigation");
        panel.filter=0;updatePanelNavigation(records);
        Check(savedPanelCache.data.hint.Contains("前まで 15分"),"unfiltered navigation restores gap even with no markers");
        previous.barTime=record.barTime-300;updatePanelNavigation(records);
        Check(savedPanelCache.data.hint.Contains("読込範囲内"),"adjacent observations show the loaded range hint");
        previous.barTime=record.barTime-900;
        record.id=0;showRecord(records,1,3,record.strength);
        Check(panel.shown.rowCount==0 && panel.shown.status.Contains("記録はありません") && !panel.shown.frames[6].row.hasData,"missing observation clears prior saved table and details");
        currentPeriod=PERIOD_H1;record.id=1;
        record.barTime=record.barTime/3600*3600;previous.barTime=record.barTime-3600;next.barTime=record.barTime+300;
        record.frames[4].pointFibonacciPercent=61.8;record.frames[4].hasPointFibonacciPercent=true;
        record.frames[4].pointFibonacciExpansionPercent=138.2;record.frames[4].hasPointFibonacciExpansionPercent=true;
        record.frames[6].pointFibonacciPercent=22;record.frames[6].pointFibonacciExpansionPercent=33;
        showRecord(records,1,3,record.strength);
        Check(panel.shown.rowCount==7,"H1 chart shows seven stored frames from MN1 through M5");
        int[] expectedFrames={PERIOD_MN1,PERIOD_W1,PERIOD_D1,PERIOD_H4,PERIOD_H1,PERIOD_M15,PERIOD_M5};
        for(int i=0;i<7;i++) {
            Check(panel.shown.frames[i].timeFrame==expectedFrames[i],"saved higher frames retain descending order");
            Check(panel.shown.frames[i].pointTime==record.frames[i].pointTime,"each higher frame retains its own saved point time");
        }
        Check(panel.shown.frames[4].row.pointFibonacciPercent==61.8 && panel.shown.frames[4].row.pointFibonacciExpansionPercent==138.2,"H1 F and FE never use M5 values");
        Check(panel.shown.savedTime==record.barTime && panel.shown.frames[4].pointTime==record.frames[4].pointTime,"M5 observation time and H1 wave point time remain distinct");
        Check(panel.shown.canPrevious && !panel.shown.canNext,"H1 navigation excludes intermediate M5 records in the current hour");
        Check(panel.shown.metadata.StartsWith("H1足 SRV "+ElliotPanelSavedAdapter.timeText(record.barTime/3600*3600))
            && panel.shown.headerTime.StartsWith("観測 SRV "),"H1 bar and original observation timestamps are shown separately");
        Check(panel.shown.hint.Contains("H1足単位") && panel.shown.hint.Contains("前まで 60分"),"navigation hint compares H1 opening times");
        record.frames[4].hasData=false;showRecord(records,1,3,record.strength);
        Check(panel.shown.rowCount==7 && panel.shown.frames[0].row.hasData && !panel.shown.frames[4].row.hasData && panel.shown.status.Contains("H1情報は未記録"),"missing H1 keeps higher frames and never falls back to M5");
        record.id=0;showRecord(records,1,3,record.strength);
        Check(panel.shown.rowCount==0 && panel.shown.status.Contains("H1足の開始時刻"),"empty hour has explicit missing status");
        record.id=1;record.frames[4].hasData=true;
        foreach(int period in new[]{PERIOD_M1,PERIOD_M5,PERIOD_M15,PERIOD_H1,PERIOD_H4,PERIOD_D1}){
            currentPeriod=period;showRecord(records,1,3,record.strength);
            Check(panel.shown.rowCount==7 && panel.shown.frames[6].timeFrame==PERIOD_M5,"all six chart periods keep MN1 through M5");
            Check(panel.shown.observationPeriod==(period>PERIOD_M5 ? period : PERIOD_CURRENT),"only higher charts carry the row limit");
            if(period>PERIOD_M5){
                string name=TimeUtil.convertTimeFrameToString(period);
                long step=PeriodSeconds(period);
                Check(panel.shown.metadata.StartsWith(name+"足 SRV "+ElliotPanelSavedAdapter.timeText(record.barTime/step*step))
                    && panel.shown.hint.Contains(name+"足単位"),"display bar and navigation period agree");
            }
        }
        details.fail=true;
    savedPanelCache.prepare(record,"USDJPY",PERIOD_M5,3,record.strength);
    Check(savedPanelCache.isDetailPending() && savedPanelCache.data.savedTime==record.barTime
          && savedPanelCache.data.strength.longMedium.gap==5 && !savedPanelCache.data.frames[4].row.hasPointRate,"failed detail keeps selected time without stale price");
    details.fail=false;
    savedPanelCache.prepare(record,"USDJPY",PERIOD_M5,3,record.strength);
    Check(!savedPanelCache.isDetailPending() && savedPanelCache.data.frames[4].row.hasPointRate,"same selection retries detail");
    return "PASS "+checks+" saved panel adapter assertions";
    }
'''
        methods = extracted_methods(observation_drawer_source(), (
            "showRecord", "prepareSelection", "showSelection", "updatePanelNavigation",
        ))
        # Direct fixture mutations emulate the controller's observation replacement notifications.
        source = source.replace('showRecord(records,1,3,record.strength);', 'invalidateSavedPanel();showRecord(records,1,3,record.strength);')
        source += methods + navigation_fixture() + saved_panel_cache_fixture() + "}\npublic class ElliotPanelSavedAdapter : MqlApi {\n"
        source += saved_adapter_methods((
            "build", "sourceText", "setDisplayBar",
            "fillPanelStrength", "strengthTitle", "strengthStatusText",
            "fillTableRow", "frameName", "timeText",
        )).replace("ENUM_TIMEFRAMES", "int") + "}\n"
        self.assertRegex(run_csharp(source, "(New-Object SavedPanelFixture).Run()\n"),
                         r"PASS \d+ saved panel adapter assertions")


if __name__ == "__main__":
    unittest.main(verbosity=2)
