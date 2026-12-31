"""Exercise parent boundary calculations and the shared panel's optional parent view.

Production MQL method bodies are adapted to C# using the existing panel harness.
Native MQL compilation remains a separate check; chart/font APIs are substitutes.
"""

import unittest
import re
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods

from Common import test_elliot_panel as panel_tests
from Common.timeframe_mapping import frame_entity

from Common.test_elliot_panel import (
    API, PANEL_SETUP, live_fixture, panel_data_fixture,
    run_csharp, run_panel_csharp, table_fixture,
)


def saved_parent_fixture(alert=False):
    """Exercise production capture branching against the same calculator as the chart."""
    name = "ZigZagElliotAlertTimeFrameEntity" if alert else "ZigZagElliotObservationTimeFrameEntity"
    builder = "Mtf3In3AlertSnapshotBuilder" if alert else "ZigZagElliotObservationSnapshotBuilder"
    folder = "Alert" if alert else "Observation"
    entity = (ROOT / f"Include/Mstng/Database/Entity/{folder}/{name}.mqh").read_text(encoding="utf-8-sig")
    fields = re.findall(r"^\s*(string|int|double|datetime) (parent\w+);", frame_entity(entity), re.M)
    result = "public class ZigZagElliotObservationTimeFrameEntity {" + "".join(
        "public " + ("long" if kind == "datetime" else kind) + " " + name + ";" for kind,name in fields) + "}\n"
    source = (ROOT / f"Include/Mstng/ExpertAdvisor/Snapshot/{builder}.mqh").read_text(encoding="utf-8-sig")
    flag = "true" if alert else "fromProfile.isM5()"
    optional = "" if alert else ", fromProfile.isM5()"
    call = f"ElliotTimeFrameSnapshotBuilder::fillWave(fromElliot, fromLatestWave, fromLatestPoint, fromTimeFrameOrder, {flag}, fromEntity{optional});"
    if call not in " ".join(source.split()):
        raise AssertionError(f"Incorrect parent capture mode in {builder}")
    frame = (ROOT / "Include/Mstng/ExpertAdvisor/Snapshot/ElliotTimeFrameSnapshotBuilder.mqh").read_text(encoding="utf-8-sig")
    if "if (fromSaveParent) { ElliotParentWaveSnapshotBuilder::fillParentWave(fromLatestWave, fromLatestPoint, fromEntity, fromAllowAddedEnd);" not in " ".join(frame.split()):
        raise AssertionError(f"Missing shared parent capture in {builder}")
    shared = (ROOT / "Include/Mstng/ExpertAdvisor/Snapshot/ElliotParentWaveSnapshotBuilder.mqh").read_text(encoding="utf-8-sig")
    body = extracted_methods(shared, ("fillParentWave",))
    body = re.sub(r"\bTimeFrameEntity\b", "ZigZagElliotObservationTimeFrameEntity", body)
    body = re.sub(r"\b(Wave|ZigZagPoint)\s*\*", r"\1 ", body)
    body = body.replace("ElliotParentWaveData parent;", "ElliotParentWaveData parent = new ElliotParentWaveData();")
    return result + "public class SavedParent : MqlApi {" + body + "}\n"


class ElliotParentPanelTests(unittest.TestCase):
    def test_parent_boundaries_use_entire_groups_and_correct_reference_waves(self):
        source = ("using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n"
                  + API + table_fixture() + panel_data_fixture() + live_fixture() + saved_parent_fixture() + r'''
public class ParentFixture {
    static int checks;
    static void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    static bool Near(double left,double right) { return Math.Abs(left-right)<0.000001; }
    static Wave Make(int[] indices,double[] prices) {
        Wave wave=new Wave();wave.zigZagPointList.values=new ZigZagPoint[indices.Length];
        for(int i=0;i<indices.Length;i++) wave.zigZagPointList.values[i]=new ZigZagPoint {
            elliotIndex=indices[i],elliotLabel=indices[i].ToString(),barTime=1000+i*3600,rate=prices[i],
            orgElliotIndex=i,pipsDiff=7.7,fibonacciExpansionPercent=123.4
        };
        wave.point=wave.zigZagPointList.values.Last();return wave;
    }
    public static string Run() {
        ElliotTableRowData row=new ElliotTableRowData();
        Wave wave=Make(new int[]{0,1,1,1,2,3,3,3},new double[]{100,100.4,100.2,101,100.5,101,100.8,102});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.hasParentWave && row.parentWaveIndex==3 && row.parentIsUptrend==1,"parent 3 identity and direction");
        Check(Near(row.parentPipsDiff,150) && Near(row.parentRatio,150) && row.hasParentRatio,"whole parent 3 versus whole parent 1");
        Check(row.parentStartTime==15400 && row.parentEndTime==26200,"parent boundaries skip internal turns");
        Check(ElliotTableFormatter.parentRatioText(row)=="FE150.0%","parent FE display");
        Check(wave.point.pipsDiff==7.7 && wave.point.fibonacciExpansionPercent==123.4,"original point metrics untouched");
        Elliot elliot=new Elliot();elliot.wave=wave;
        Check(ElliotPanelLiveAdapter.fillTableRow(elliot,wave,row) && row.hasParentWave && row.parentRatio==150,"live row actually receives parent data");
        Check(row.pointPipsDiff==7.7 && row.pointFibonacciExpansionPercent==123.4,"existing latest-point values retained");
        wave=Make(new int[]{0,1,1,1,2,3,3,3,4},new double[]{100,100.4,100.2,101,100.5,101,100.8,102,101.4});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.parentIsUptrend==0 && Near(row.parentPipsDiff,60) && Near(row.parentRatio,40),"parent 4 F uses preceding parent 3");
        Check(ElliotTableFormatter.parentRatioText(row)=="F40.0%","retracement prefix");
        wave=Make(new int[]{0,1,2,3,4,5,5,5},new double[]{100,101,100.5,102,101.4,102.1,101.7,103.8});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(Near(row.parentPipsDiff,240) && Near(row.parentRatio,160),"parent 5 FE uses parent 3, not parent 1 or internal iii");
        foreach(ZigZagPoint point in wave.zigZagPointList.values) point.rate=300-point.rate;
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.parentIsUptrend==0 && Near(row.parentRatio,160),"descending parent uses absolute span");
        wave=Make(new int[]{0,1,2,3},new double[]{1.1,1.11,1.105,1.12});wave.marketContext.digits=5;wave.marketContext.pointSize=0.00001;
        ElliotPanelParentAdapter.fill(wave,row);
        Check(Near(row.parentPipsDiff,150) && Near(row.parentRatio,150),"non-JPY pip conversion");
        wave=Make(new int[]{0,1,2,3},new double[]{100,101,100.5,102});wave.point.elliotLabel="C";
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.parentWaveLabel=="C" && row.hasParentRatio,"alphabetic parent label preserved");
        wave=Make(new int[]{0,1,1},new double[]{100,100.4,101});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.hasParentWave && !row.hasParentRatio && Near(row.parentPipsDiff,100) && ElliotTableFormatter.parentRatioText(row)=="—","parent 1 has no comparison ratio");
        wave=Make(new int[]{0,1,2},new double[]{100,101,101});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.hasParentRatio && row.parentRatio==0 && row.parentPipsDiff==0 && row.parentIsUptrend==-1,"recorded zero is not unknown");
        wave=Make(new int[]{0,1,2,3},new double[]{100,100,99,101});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.hasParentWave && !row.hasParentRatio && ElliotTableFormatter.parentRatioText(row)=="?","zero denominator does not invent FE");
        wave=Make(new int[]{0,2,3},new double[]{100,101,102});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(row.hasParentWave && !row.hasParentRatio,"missing earlier reference retains known parent span");
        wave=Make(new int[]{0,1,2,-1,3},new double[]{100,101,100.5,101,102});
        ElliotPanelParentAdapter.fill(wave,row);
        Check(!row.hasParentWave && !row.hasParentRatio,"unknown main label prevents bridging");
        wave=Make(new int[]{0,1,2,3},new double[]{100,101,100.5,102});wave.point.barTime=wave.zigZagPointList.At(2).barTime;
        ElliotPanelParentAdapter.fill(wave,row);Check(!row.hasParentWave,"duplicate timestamp rejected");
        wave.point.barTime=1;ElliotPanelParentAdapter.fill(wave,row);Check(!row.hasParentWave,"reverse timestamp rejected");
        // EURJPY H1 10:05/10:10 JST. Only the final high and lows are observed, earlier turns are synthetic.
        wave=Make(new int[]{0,1,2,3,3,3,3,3},new double[]{174,173,173.5,173,173.2,172.347,172.869,172.780});
        ZigZagPoint previous=wave.zigZagPointList.At(6);
        previous.isPeak=true;wave.point.isAddedPoint=true;wave.point.subElliotLabel="v";
        wave.point.barTime=previous.barTime;
        ElliotPanelParentAdapter.fill(wave,row);Check(!row.hasParentWave,"ordinary calculation remains strict");
        ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(row.hasParentWave && row.parentWaveIndex==3 && row.parentIsUptrend==0 && row.parentInfoStatus=="AVAILABLE","same-bar added low");
        Check(Near(row.parentPipsDiff,72) && row.hasParentRatio && Near(row.parentRatio,72),"use full parent and FE reference");
        var observed=new ZigZagElliotObservationTimeFrameEntity();
        SavedParent.fillParentWave(wave,wave.point,observed);
        Check(observed.parentInfoStatus=="UNAVAILABLE","default capture stays strict");
        SavedParent.fillParentWave(wave,wave.point,observed,true);
        Check(observed.parentInfoStatus=="AVAILABLE" && Near(observed.parentPipsDiff,72),"M5 observation recovers added low");
        wave.point.rate=172.765;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(Near(row.parentPipsDiff,73.5) && Near(row.parentEndRate,172.765) && row.parentEndTime==previous.barTime,"new low replaces endpoint only");
        wave.point.isAddedPoint=false;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(!row.hasParentWave,"ordinary duplicate rejected even with opt-in");
        wave.point.isAddedPoint=true;previous.isAddedPoint=true;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(!row.hasParentWave,"two added points rejected");
        previous.isAddedPoint=false;previous.isPeak=false;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(!row.hasParentWave,"same polarity rejected");
        wave.point.isPeak=true;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(!row.hasParentWave,"high below low rejected");
        wave.point.rate=173.8;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(row.hasParentWave && Near(row.parentPipsDiff,30),"same-bar added high");
        previous.elliotIndex=2;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(!row.hasParentWave,"same-bar parent boundary rejected");
        previous.elliotIndex=3;wave.point.barTime--;ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(!row.hasParentWave,"added endpoint with reversed time rejected");
        wave.point.barTime++;wave.zigZagPointList.At(1).barTime=wave.zigZagPointList.At(0).barTime;
        ElliotPanelParentAdapter.fillAt(wave,7,row,true);
        Check(row.hasParentWave && !row.hasParentRatio,"FE reference remains strict");
        wave=Make(new int[]{0,1,2,3},new double[]{100,101,100.5,Double.NaN});
        ElliotPanelParentAdapter.fill(wave,row);Check(!row.hasParentWave,"nonfinite price rejected");
        wave.point.rate=102;wave.marketContext.pointSize=0;
        ElliotPanelParentAdapter.fill(wave,row);Check(!row.hasParentWave,"missing pip metadata rejected");
        wave.marketContext.pointSize=0.001;wave.zigZagPointList.values[2]=null;
        ElliotPanelParentAdapter.fill(wave,row);Check(!row.hasParentWave,"null boundary rejected");
        row.hasParentWave=true;row.hasParentRatio=true;ElliotPanelParentAdapter.fill(null,row);
        Check(!row.hasParentWave && !row.hasParentRatio && row.parentWaveIndex==-1,"failed refresh invalidates previous parent");
        row.clear();Check(row.parentStartTime==0 && row.parentWaveLabel=="" && !row.hasParentWave,"row reset clears parent snapshot");
        wave=Make(new int[]{0,1,1,1,2,3,3,3},new double[]{100,100.4,100.2,101,100.5,101,100.8,102});
        wave.point.subElliotLabel="iii";
        var saved=new ZigZagElliotObservationTimeFrameEntity();
        SavedParent.fillParentWave(wave,wave.point,saved);
        ElliotPanelParentAdapter.fill(wave,row);
        Check(saved.parentInfoStatus=="AVAILABLE" && saved.parentRatioStatus=="AVAILABLE" && saved.parentRatioType=="FE","saved parent states");
        Check(saved.parentPipsDiff==row.parentPipsDiff && saved.parentRatio==row.parentRatio && saved.parentStartTime==row.parentStartTime,"chart and saved values match");
        wave.point.subElliotLabel="";saved=new ZigZagElliotObservationTimeFrameEntity();
        SavedParent.fillParentWave(wave,wave.point,saved);Check(saved.parentInfoStatus=="NOT_APPLICABLE","no subwave is not missing data");
        wave=Make(new int[]{0,1,1},new double[]{100,100.4,101});wave.point.subElliotLabel="i";
        saved=new ZigZagElliotObservationTimeFrameEntity();SavedParent.fillParentWave(wave,wave.point,saved);
        Check(saved.parentInfoStatus=="AVAILABLE" && saved.parentRatioStatus=="NOT_APPLICABLE" && saved.parentPipsDiff==100,"wave one retains span without ratio");
        wave=Make(new int[]{0,1,2,3},new double[]{100,100,99,101});wave.point.subElliotLabel="iii";
        saved=new ZigZagElliotObservationTimeFrameEntity();SavedParent.fillParentWave(wave,wave.point,saved);
        Check(saved.parentInfoStatus=="AVAILABLE" && saved.parentRatioStatus=="UNAVAILABLE","missing denominator retains parent span");
        wave=Make(new int[]{0,1,2,-1,3},new double[]{100,101,100.5,101,102});wave.point.subElliotLabel="iii";
        saved=new ZigZagElliotObservationTimeFrameEntity();SavedParent.fillParentWave(wave,wave.point,saved);
        Check(saved.parentInfoStatus=="UNAVAILABLE","missing parent boundary distinguished");
        return "PASS "+checks+" parent boundary assertions";
    }
}
''')
        for alert in (False, True):
            with self.subTest(alert=alert):
                fixture = source.replace(saved_parent_fixture(), saved_parent_fixture(alert))
                self.assertRegex(run_csharp(fixture, "[ParentFixture]::Run()\n"), r"PASS \d+ parent boundary assertions")

    def test_parent_column_details_resize_and_saved_transition(self):
        source = panel_tests.ElliotPanelViewTests().panel_source() + PANEL_SETUP.replace(
            'return Objects[name].texts[OBJPROP_TEXT];',
            'if(!Objects.ContainsKey(name)) throw new Exception("Missing text: "+name);return Objects[name].texts[OBJPROP_TEXT];',
        ) + r'''
    public static string Run() {
        Width=1400;Height=1000;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        ElliotPanelData live=Data("USDJPY");live.showParentWave=true;
        foreach(ElliotPanelFrame frame in live.frames) {
            frame.row.hasParentWave=true;frame.row.parentInfoStatus="AVAILABLE";frame.row.parentWaveIndex=3;frame.row.parentWaveLabel="3";
            frame.row.hasParentRatio=true;frame.row.parentRatio=150;frame.row.parentPipsDiff=120;
            frame.row.parentIsUptrend=1;frame.row.parentStartTime=1000;frame.row.parentEndTime=4600;
            frame.row.parentStartRate=150;frame.row.parentEndRate=151.2;
            frame.row.subWave="iii";frame.row.originalWaveIndex=3;frame.row.hasPointFibonacciExpansionPercent=true;
            frame.row.pointFibonacciExpansionPercent=130;
        }
        panel.updateLive(live);
        panel.onObjectClick("Panel-Row5-ParentFibonacci");
        Check(Objects.ContainsKey("Panel-Row5-ParentFibonacci"),"parent column exists in live view");
        Check(Objects["Panel-Row5-ParentFibonacci"].texts[OBJPROP_TOOLTIP].Contains("FE150.0%"),"full value survives clipping");
        Check(Number("Panel-Row5-ElliotPrice",OBJPROP_XDISTANCE)<Number("Panel-Row5-ParentWave",OBJPROP_XDISTANCE)
            && Number("Panel-Row5-ParentWave",OBJPROP_XDISTANCE)<Number("Panel-Row5-ParentFibonacci",OBJPROP_XDISTANCE)
            && Number("Panel-Row5-ParentFibonacci",OBJPROP_XDISTANCE)<Number("Panel-Row5-ParentPips",OBJPROP_XDISTANCE),"parent group follows complete Elliott region");
        Check(Text("Panel-HeaderGroupParent")=="親波" && Text("Panel-Row5-ParentWave")=="▲3" && Text("Panel-Row5-ParentPips")=="120.0p","separate parent group includes direction, wave and pips");
        Check(!Objects.ContainsKey("Panel-Row5-ElliotParentFibonacci"),"old embedded parent column removed");
        Check(Text("Panel-ParentComparison").Contains("120.0 pips") && Text("Panel-LatestComparison").Contains("3.iii"),"parent and latest point are separate rows");
        Check(Objects["Panel-ParentComparison"].texts[OBJPROP_TOOLTIP].Contains("起点 SRV"),"parent boundaries carry server-time provenance");
        Check(Number("Panel-LatestComparison",OBJPROP_YDISTANCE)+18<Number("Panel-DetailLabel0",OBJPROP_YDISTANCE),"comparison does not overlap detail grid");
        ResetCounts();panel.updateLive(live);
        Check(CreatedCount==0 && DeletedCount==0 && SetStringCalls==0,"unchanged parent display reuses objects and text");
        Width=800;panel.draw();
        Check(Objects.ContainsKey("Panel-Row5-ParentFibonacci") && !Text("Panel-Row5-Elliot").StartsWith("親 "),"narrow view retains separate parent group");
        Check(Objects["Panel-Row5-ParentFibonacci"].texts[OBJPROP_TOOLTIP].Contains("起点 150.000"),"parent tooltip retains origin");
        Width=1400;panel.draw();
        ElliotPanelData saved=Data("USDJPY",true);saved.frames[6].row.subWave="iii";panel.showSaved(saved);
        Check(!Objects.ContainsKey("Panel-ParentComparison") && Text("Panel-Row5-ParentFibonacci")=="未記録","saved view never borrows current parent values");
        panel.showLive();
        Check(Objects.ContainsKey("Panel-ParentComparison") && Objects.ContainsKey("Panel-Row5-ParentFibonacci"),"return to live restores parent view");
        foreach(ElliotPanelFrame frame in live.frames) { frame.row.hasParentWave=false;frame.row.hasParentRatio=false; }
        panel.updateLive(live);
        Check(Objects["Panel-Row5-ParentFibonacci"].texts[OBJPROP_TOOLTIP].Contains("取得不可") && !Text("Panel-ParentComparison").Contains("120.0"),"failed analysis clears previous visible numbers");
        foreach(ElliotPanelFrame frame in live.frames) {
            if(frame.timeFrame==PERIOD_M5) frame.row.subWave="";
        }
        panel.updateLive(live);
        Check(!Objects.ContainsKey("Panel-ParentComparison") && !Objects.ContainsKey("Panel-LatestComparison")
            && Text("Panel-Row5-ParentFibonacci")=="—","subwave disappears: parent detail removed and cells empty");
        Check(Objects.ContainsKey("Panel-Row15-ParentFibonacci"),"other timeframe with subwave retains its parent value");
        Width=800;panel.draw();
        Check(!Text("Panel-Row5-Elliot").StartsWith("親 "),"narrow combined row also omits parent when no subwave");
        foreach(ElliotPanelFrame frame in live.frames) { frame.row.subWave=""; }
        Width=1400;panel.updateLive(live);
        Check(Text("Panel-HeaderGroupParent")=="親波" && Text("Panel-Row5-ParentFibonacci")=="—","no subwaves: keep stable parent group with dash values");
        foreach(ElliotPanelFrame frame in live.frames) { frame.row.subWave="iii"; }
        panel.updateLive(live);
        Check(Objects.ContainsKey("Panel-ParentComparison") && Objects.ContainsKey("Panel-Row5-ParentFibonacci"),"subwaves return: parent view recovers");
        Height=450;panel.draw();Check(!Objects.ContainsKey("Panel-ParentComparison"),"short chart hides details without overlap");
        return "PASS "+checks+" parent panel assertions";
    }
}
'''
        self.assertRegex(run_panel_csharp(source, "[PanelFixture]::Run()\n"), r"PASS \d+ parent panel assertions")


if __name__ == "__main__":
    unittest.main(verbosity=2)
