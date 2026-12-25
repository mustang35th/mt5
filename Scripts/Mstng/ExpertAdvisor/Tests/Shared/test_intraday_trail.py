"""Run the shared intraday trail flow against simulated bars, analysis and execution."""

from pathlib import Path
import sys
import unittest

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_ea_runtime import ROOT, method, run_csharp, runtime


class IntradayTrailTest(unittest.TestCase):
    def test_tick_order_and_strategy_selection(self):
        for period in ("M5", "M15"):
            with self.subTest(period=period):
                folder = ROOT / "Include" / f"Mstng{period}Ea"
                controller = (folder / f"{period}EaController.mqh").read_text(encoding="utf-8-sig")
                shared = runtime("IntradayEventProcessor")
                self.assertIn("this.prepareRun()", method(controller, "initialize"))
                self.assertIn(f"this.initializePersistenceState(PERIOD_{period});", method(controller, f"{period}EaController"))
                self.assertIn("this.trailController.initialize(this.config.symbolName, this.timeFrame);",
                              method(shared, "prepareRun"))
                for event, flag in (("Tick", "true"), ("Timer", "false")):
                    entry = method(shared, "on" + event)
                    self.assertLess(entry.index(f"!this.started || !this.prepareEvent({flag})"),
                                    entry.index("this.process" + event + "();"))
                    self.assertNotIn("void on" + event + "(", controller)
                self.assertNotIn("void onTradeTransaction(", controller)
                self.assertIn("this.started && this.executorInitialized", method(shared, "onTradeTransaction"))
                self.assertEqual("bool prepareEvent(" in controller, period == "M5")
                if period == "M5":
                    prepare = method(controller, "prepareEvent")
                    steps = ["this.continueDeferredWarmup()", "if (fromTick)", "this.processTesterWarmup()",
                             "return false;", "this.updateEventTimer(false)", "return true;"]
                    self.assertEqual([prepare.index(step) for step in steps], sorted(prepare.index(step) for step in steps))
                else:
                    self.assertEqual(method(shared, "prepareEvent").strip(), "return true;")
                tick = method(shared, "processTick")
                timer = method(shared, "processTimer")
                self.assertIn("if (this.config.isTester)", tick)
                self.assertIn("!this.config.isTester && GetTickCount64() >= this.nextEntryTick", timer)
                self.assertIn("this.nextEntryTick = GetTickCount64() + 30000;", timer)
                for flow in (tick, timer):
                    self.assertLess(flow.index("this.maintainPersistence()"), flow.index("this.updateManagementAuthority()"))
                self.assertNotIn("processTrail(", timer)
                warmup = method(shared, "processTesterWarmup")
                self.assertLess(warmup.index("barTime == this.lastWarmupBar"), warmup.index("this.strategy.prepareHistory("))
                steps = ["this.executor.reconcile()", "this.executor.processPending(barTime)",
                         "this.trailController.processTrail(barTime, this.strategy, this.executor)", "this.evaluateEntry()"]
                offsets = [tick.index(step) for step in steps]
                self.assertEqual(offsets, sorted(offsets))
                self.assertNotIn("processTrail(", method(shared, "onTimer"))
                strategy = (folder / "Strategy" / f"{period}EaStrategy.mqh").read_text(encoding="utf-8-sig")
                trail = method(strategy, "analyzeForTrail")
                if period == "M5":
                    self.assertEqual(trail.strip(), "return this.analyzeCore(fromSnapshot, false);")
                else:
                    self.assertIn("return this.analyzeSnapshot(", trail)
                    self.assertNotIn("prepareEntryStrength", trail)
                    self.assertIn("prepareEntryStrength", method(strategy, "analyze"))

    def test_bar_changes_and_failed_analysis(self):
        controller = runtime("TrailController")
        process = method(controller, "processTrail").replace("Snapshot snapshot;", "var snapshot=new Snapshot();")
        source = r"""
using System;
public class Fixture {
    class Snapshot {public long barTime;}
    string symbolName,events="";
    int timeFrame;
    long lastTrailObservedBar,current=100,analyzed;
    bool eligible=true,success=true;
    void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
    long iTime(string symbol,int frame,int shift){
        Check(symbol=="USDJPY" && frame==15 && shift==0,"wrong series");
        return current;
    }
    bool isTrailEligible(long bar){events+="check ";return eligible;}
    bool analyzeForTrail(Snapshot snapshot){events+="analyze ";snapshot.barTime=analyzed;return success;}
    string getWave(){return "wave";}
    string getLastError(){return "failed";}
    void evaluateTrail(long bar,string wave,string reason=""){events+=bar+" "+wave+reason+" ";}
    void processPending(long bar){events+="pending "+bar;}
    void initialize(string fromSymbol,int fromPeriod){
""" + method(controller, "initialize") + r"""
    }
    void process(long fromBarTime,Fixture fromStrategy,Fixture fromExecutor){
""" + process.replace("NULL", "null") + r"""
    }
    void bar(long value,string expected){
        events="";process(value,this,this);Check(events==expected,"bar "+value+": "+events);
    }
    public void Run(){
        initialize("USDJPY",15);
        bar(0,"");bar(100,"");
        eligible=false;bar(200,"check ");
        eligible=true;bar(200,"");
        current=analyzed=300;bar(300,"check analyze 300 wave pending 300");bar(300,"");
        current=400;bar(400,"check analyze ");
        analyzed=500;current=600;bar(500,"check analyze ");
        success=false;bar(600,"check analyze 600 failed pending 600");bar(600,"");
        success=true;current=analyzed=700;bar(700,"check analyze 700 wave pending 700");
    }
}
"""
        run_csharp(source, "(New-Object Fixture).Run()")


if __name__ == "__main__":
    unittest.main()
