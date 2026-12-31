"""Exercise round-line rotation, repair and rebuild using the production draw method."""
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, resolve_audit_settings, run_csharp


class RoundLineAuditTests(unittest.TestCase):
    def test_rotation_slow_check_and_price_change(self):
        src = (ROOT / 'Include/Mstng/Draw/Chart/DrawRoundLines.mqh').read_text(encoding='utf-8-sig')
        def adapt(name):
            body = resolve_audit_settings(method(src, name)).replace('RateUtil::', '').replace('DrawSyncTiming::', '')
            body = body.replace("DrawObjectAuditSchedule::hasDeleteEvents()", "notified")
            body = body.replace("DrawChartActivity::behind()", "behind").replace("DrawChartActivity::minimized()", "minimized")
            body = body.replace("DrawWorkload::recordCheck(roundAuditSkip)", "skips++")
            body = body.replace(", auditOtherDeferred)", ")")
            body = body.replace("DrawAuditBudget::find", "findObject").replace("this.auditBudget.allow", "allow")
            body = body.replace("DrawRoundLineSettings settings = {};", "var settings = new DrawRoundLineSettings();")
            return body.replace('getLineSteps(fromSettings.minorStepPips, fromSettings.majorStepPips)',
                                'getLineSteps(ref fromSettings.minorStepPips, ref fromSettings.majorStepPips)')

        body = "void draw(){" + adapt("draw") + "}"
        for signature in ("bool prepareLineSettings(DrawRoundLineSettings fromSettings)",
                          "bool needsRebuild(DrawRoundLineSettings fromSettings)",
                          "void auditExistingLines(DrawRoundLineSettings fromSettings,int fromCount,ulong fromStarted)",
                          "bool drawLine(DrawRoundLineSettings fromSettings,int fromIndex)",
                          "void acceptLineSettings(DrawRoundLineSettings fromSettings,ulong fromStarted,bool fromSucceeded)"):
            body += signature + "{" + adapt(signature.split("(")[0].split()[1]) + "}"
        fixture = r'''
using System;
public class Fixture {
 class DrawRoundLineSettings {public int minorStepPips,majorStepPips;public double point,minorStepPrice,majorStepPrice,anchorPrice;}
 class Context {public string symbolName="USDJPY";public double getPoint(){return 1;}}
 Context marketContext=new Context();
 ulong now,cost,lastAuditUs;
 bool auditReady,limited,fail,notified=false,behind=false,minimized=false;
 bool allow(ulong tick){return !limited;}
 int linesEachSide=5,nextLine,pendingLineMask,chartId=0,lastDigits,lastMinorStepPips,lastMajorStepPips,checks,draws;
 double lastPoint,lastAnchorPrice,anchor=100;
 string[] lineObjectNames=new string[11];
 string lastSymbolName,missing;
 int skips;
 bool linesReady;
 ulong GetMicrosecondCount(){return now;}
 bool getLineSteps(ref int minor,ref int major){minor=1;major=5;return true;}
 double getBasePrice(){return anchor;}
 double pipsToPrice(int pips,Context market){return pips;}
 bool MathIsValidNumber(double value){return true;}
 double getAnchorPrice(double price,double step,double point){return anchor;}
 int getDigits(){return 0;}
 bool clear(){linesReady=false;return true;}
 int findObject(int chart,string name,bool periodic){checks++;now+=cost;return name==missing?-1:0;}
 double NormalizeDouble(double price,int digits){return price;}
 bool isMajorLine(double price,double step){return false;}
 string createObjectName(double price,bool major){return price.ToString();}
 bool drawHorizontalLine(double price,bool major,string name){draws++;return !fail;}
 void noticeDeletion(string fromName){''' + method(src, 'noticeDeletion').replace('ArraySize(this.lineObjectNames)', '11') + r'''}
 ''' + body + r'''
 public string Run(){
  draw();
  if(draws!=11||checks!=0)throw new Exception("initial");
  missing="105";
  for(int i=0;i<6;i++){now+=999999;draw();if(checks!=2*i)throw new Exception("early");now++;draw();}
  if(checks!=12||draws!=12)throw new Exception("repair");
  cost=6000;now+=1000000;draw();
  if(checks!=13)throw new Exception("budget");
  anchor=101;draw();
  if(draws!=23||checks!=13||lineObjectNames[10]!="106")throw new Exception("rebuild");
  missing="101";noticeDeletion("other");draw();
  if(checks!=13)throw new Exception("foreign delete");
  limited=true;now+=1000000;draw();
 if(checks!=13)throw new Exception("shared budget");
 noticeDeletion(missing);draw();limited=false;
  if(checks!=14||draws!=24)throw new Exception("priority repair");
  now=1;draw();if(checks!=15)throw new Exception("clock reset");
  fail=true;noticeDeletion(missing);draw();
 if(linesReady)throw new Exception("failed repair must invalidate the range");
 fail=false;int previous=draws;draw();
 if(!linesReady || draws!=previous+11)throw new Exception("full retry");
 cost=0;behind=notified=true;int prior=checks;
 now+=29999999;draw();if(checks!=prior)throw new Exception("background early");
 now+=300000000;draw();if(checks!=prior||skips!=2)throw new Exception("background periodic deferred");
 behind=false;draw();if(checks!=prior+2)throw new Exception("foreground catches up");
 prior=checks;minimized=true;
 noticeDeletion(missing);draw();if(checks!=prior+1)throw new Exception("background repair");
 noticeDeletion("105");noticeDeletion("105");noticeDeletion("99");draw();draw();draw();
 if(checks!=prior+3||pendingLineMask!=0)throw new Exception("all deleted lines checked once");
 notified=false;now+=1000000;draw();if(checks!=prior+5)throw new Exception("notification disabled");
 return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))
