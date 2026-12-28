"""Check real panel retention, including chart-object audits and generation changes."""
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common import test_elliot_panel as panel


class ElliotStatisticsReuseTests(unittest.TestCase):
    def test_background_sweep_reuses_only_verified_headers(self):
        source = panel.ElliotPanelViewTests().panel_source() + panel.PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1200;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        panel.setDistributedChecks(true);
        Check(panel.updateLive(Data("USDJPY")),"draw statistics");
        var audit=new DrawElliotPanel.ElliotStatisticsBackgroundCheck();
        var layout=new DrawElliotPanel.ElliotStatisticsTableLayout();
        foreach(bool compact in new[]{false,true}){
            if(compact){panel.enableWidthSwitch("chart1");Check(panel.draw(),"compact statistics");}
            layout.prepare(compact,400);
            foreach(bool subscribed in new[]{false,true}){
                DrawChartObjectRegistry.DrawObjectAuditSchedule.setDeleteEvents(subscribed);
                audit.initialize();
                statisticsChecks=0;
                Check(!audit.backgroundsMissing(0,panel.getObjectPrefix(),layout,false),"all visible backgrounds");
                Check((compact && statisticsChecks==38) || (!compact && statisticsChecks==56),
                      "full audit includes each header and row once");
                for(int pass=0;pass<2;pass++){
                    statisticsChecks=0;
                    for(int i=0;i<6;i++){
                        Check(!audit.backgroundsMissing(0,panel.getObjectPrefix(),layout,true),"complete backgrounds");
                    }
                    int expected=compact?(subscribed?38:44):(subscribed?56:66);
                    Check(statisticsChecks==expected,"sweep calls "+statisticsChecks+" expected "+expected);
                }
            }
        }
        panel.onObjectClick("Panel-Width");
        layout.prepare(false,400);
        string prefix=panel.getObjectPrefix();
        audit.initialize();
        ObjectDelete(0,prefix+"StatisticsMainHeader0");
        statisticsChecks=0;
        Check(!audit.backgroundsMissing(0,prefix,layout,true) && statisticsChecks==7,"missing main header");
        panel.noticePanelDeletion(prefix+"StatisticsMainHeader0");
        Check(panel.draw() && Objects.ContainsKey(prefix+"StatisticsMainHeader0"),"repair deleted header");
        statisticsChecks=0;
        Check(!audit.backgroundsMissing(0,prefix,layout,true) && statisticsChecks==10,"never cache missing header");
        audit.invalidateHeaders();
        statisticsChecks=0;
        Check(!audit.backgroundsMissing(0,prefix,layout,true) && statisticsChecks==11,"layout invalidation");
        ObjectDelete(0,prefix+"StatisticsSubRow3Cell3Background");
        Check(audit.backgroundsMissing(0,prefix,layout,true),"cached headers never hide missing background");
        Check(audit.backgroundsMissing(0,prefix,layout,false),"full audit detects the same missing row");
        ObjectDelete(0,prefix+"StatisticsMainHeader1Background");
        statisticsChecks=0;
        Check(audit.backgroundsMissing(0,prefix,layout,false) && statisticsChecks==6,"header checked before rows");
        panel.clear();
        return "PASS";
    }
}
'''
        self.assertIn("PASS", panel.run_panel_csharp(source, "[PanelFixture]::Run()"))

    def test_fixed_table_reuse_and_repair(self):
        source = panel.ElliotPanelViewTests().panel_source()
        source = source.replace('public static long TerminalInfoInteger(int property) { return 96; }',
                                'public static int screenDpi=96, tables; public static long TerminalInfoInteger(int property) { return screenDpi; }')
        source = source.replace('string group = fromColumns.groupName(fromParent);', 'tables++;string group = fromColumns.groupName(fromParent);')
        source += panel.PANEL_SETUP + r'''
    public static string Run() {
        Width=1400;Height=1200;
        DrawElliotPanel panel=new DrawElliotPanel(0,"Panel-");
        var data=Data("USDJPY");
        panel.setDistributedChecks(true);
        Check(panel.updateLive(data) && tables==2,"first draw creates both tables");
        int total=Objects.Count;
        data.h1RangeRemainingText="残り10p";
        tables=0;
        Check(panel.updateLive(data) && tables==0,"fixed tables bypassed");
        Check(Text("Panel-StatisticsRemaining3")=="残り10p" && Objects.Count==total,"live range changes, cells remain");
        DrawChartObjectRegistry.registryTick+=40000;
        Check(panel.updateLive(data) && tables==0,"ordinary label expiry audits without rebuilding tables");

        ObjectDelete(0,"Panel-StatisticsSubRow3Cell5");
        DrawChartObjectRegistry.registryTick+=40000;
        Check(panel.updateLive(data) && tables==2 && Objects.Count==total,"expired missing label repaired");
        ObjectDelete(0,"Panel-StatisticsMainMedianPercentile");
        panel.noticePanelDeletion("Panel-StatisticsMainMedianPercentile");
        Check(panel.draw() && tables==4 && Objects.Count==total,"notified deletion repaired immediately");
        string previous=panel.getObjectPrefix();
        Check(panel.requestBringToFront() && panel.getObjectPrefix()!=previous && tables==6,"generation change");
        Check(panel.updateLive(data) && tables==6 && Objects.Count==total,"new generation reusable");

        screenDpi=144;
        DrawChartObjectRegistry.registryTick+=499;
        Check(panel.updateLive(data) && tables==6,"DPI check waits for the panel audit");
        DrawChartObjectRegistry.registryTick++;
        Check(panel.updateLive(data) && tables==8,"DPI change");
        panel.setTopOffset(36);
        Check(panel.draw() && tables==10,"position change");
        panel.onObjectClick("Panel-StatisticsFrameH4");
        Check(tables==12 && Text("Panel-StatisticsMainRow0Cell2")=="306.3","new statistics frame");
        panel.onObjectClick("Panel-StatisticsParent2");
        Check(tables==14 && Text("Panel-StatisticsParent2")=="[親3]","new parent");
        panel.onObjectClick("Panel-StatisticsToggle");
        Check(!Objects.ContainsKey("Panel-StatisticsSubRow3Cell5"),"hidden table released");
        panel.onObjectClick("Panel-StatisticsToggle");
        Check(tables==16 && Objects.ContainsKey("Panel-StatisticsSubRow3Cell5"),"expanded table rebuilt");

        FailSetName="Panel-StatisticsMainRow0Cell2";FailSetProperty=OBJPROP_TEXT;
        data=Data("EURUSD");
        Check(!panel.updateLive(data),"injected failure");
        FailSetName="";
        tables=0;
        Check(panel.draw() && tables==2 && Text("Panel-StatisticsMainRow0Cell2")!="306.3","retry after failure");
        panel.enableWidthSwitch("chart1");
        Check(panel.draw() && tables==4 && !Objects.ContainsKey("Panel-StatisticsMainHeader1"),"compact columns");
        Check(panel.updateLive(data) && tables==4 && Objects.ContainsKey("Panel-StatisticsSubRow3Cell5"),"compact table reuse");
        panel.onObjectClick("Panel-Width");
        Check(tables==6 && Objects.ContainsKey("Panel-StatisticsMainHeader1"),"wide columns restored");
        panel.setDistributedChecks(false);
        Check(panel.updateLive(data) && tables==8,"legacy redraw path");
        panel.clear();
        Check(Objects.Count==0,"no remaining cells");
        return "PASS";
    }
}
'''
        self.assertIn("PASS", panel.run_panel_csharp(source, "[PanelFixture]::Run()"))
