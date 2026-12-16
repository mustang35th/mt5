"""Execute Monitor's production fit cache and compare its original binary clipping."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp, text_fit_cache_fixture
from Chart.test_text_fit_cache import API

DRAW = ROOT / "Include/Mstng/Draw"


def fixture():
    api = API.replace("return text.Substring(start,length);", "return text.Substring(start,Math.Min(length,text.Length-start));")
    result = api + text_fit_cache_fixture() + "public class DrawMonitorTextFitCache : DrawTextFitCache {bool measurementFailed;\n"
    source = (DRAW / "Monitor/DrawMonitorTextFitCache.mqh").read_text(encoding="utf-8-sig")
    for name, signature in (
        ("measureTextWidth", "int measureTextWidth(string fromText,int fromFontSize)"),
        ("fitMonitorText", "string fitMonitorText(string fromText,int fromWidth,int fromFontSize)"),
        ("wasMeasurementFailed", "bool wasMeasurementFailed()"),
        ("prepare", "bool prepare(int fromFontSize)"),
        ("getContext", "string getContext(int fromFontSize)"),
        ("monitorFallback", "string monitorFallback(string fromText,int fromWidth,int fromFontSize)"),
    ):
        body = method(source, name)
        body = re.sub(r"this\.measure\(([^,]+), ([^,]+), width\)", r"this.measure(\1, \2, ref width)", body)
        result += "public " + signature + " {" + body + "}\n"
    result += "}\npublic class View {public bool rowDrawFailed;public DrawMonitorTextFitCache textFitCache=new DrawMonitorTextFitCache();\n"
    source = (DRAW / "Monitor/DrawMonitorObjectRegistry.mqh").read_text(encoding="utf-8-sig")
    for name, signature in (
        ("measureTextWidth", "int measureTextWidth(string fromText,int fromFontSize)"),
        ("fitText", "string fitText(string fromText,int fromWidth,int fromFontSize)"),
    ):
        result += "public " + signature + " {" + method(source, name) + "}\n"
    return result + "}\n" + r'''
public class Fixture : MqlApi {
 static string MonitorLegacy(string text,int width,int fontSize){
  if(text=="" || width<=0)return "";
  uint full,height;
  if(!TextSetFont("Meiryo",-fontSize*10) || !TextGetSize(text,out full,out height))
   return StringSubstr(text,0,width/(fontSize*2));
  if((int)full<=width)return text;
  uint measured;
  if(!TextGetSize("…",out measured,out height) || (int)measured>width)return "";
  int left=0,right=text.Length;
  while(left<right){
   int middle=left+(right-left+1)/2;string candidate=text.Substring(0,middle)+"…";
   if(TextGetSize(candidate,out measured,out height) && (int)measured<=width)left=middle;
   else right=middle-1;
  }
  return text.Substring(0,left)+"…";
 }
'''


class MonitorTextFitCacheTests(unittest.TestCase):
    def test_binary_clipping_parity_reuse_and_dpi(self):
        source = fixture() + r'''
 public static string Run(){
  var cache=new DrawMonitorTextFitCache();var random=new Random(138);
  string[] texts={"","ENTRY","データ待ち","長中期 +7","M5 3 | M1 5","WWiWWiWi","CHFJPY.a",new string('W',130)};
  for(int i=0;i<600;i++){
   string text=texts[random.Next(texts.Length)];int width=random.Next(-2,300),fontSize=random.Next(8,17);
   string expected=MonitorLegacy(text,width,fontSize);
   Check(cache.fitMonitorText(text,width,fontSize)==expected,"same Monitor binary clipping");
   int measured=calls;Check(cache.fitMonitorText(text,width,fontSize)==expected && calls==measured,"fit result reused");
   Check(cache.entries.Length<=512,"bounded entries");
  }
  cache.clear();int first=cache.measureTextWidth("USDJPY",10);int before=calls;
  Check(cache.measureTextWidth("USDJPY",10)==first && calls==before,"raw width reused");
  cache.fitMonitorText("USDJPY",300,10);Check(calls==before,"fitting reuses measured full width");
  cache.fitMonitorText("USDJPY",290,10);Check(calls==before,"new column width shares full measurement");
  cache.fitMonitorText("USDJPY",300,14);before=calls;
  for(int i=0;i<10;i++){cache.fitMonitorText("USDJPY",300,10);cache.fitMonitorText("USDJPY",300,14);}
  Check(calls==before,"font sizes survive alternating rows");
  TextSetFont("Arial",-300);before=calls;cache.fitMonitorText("USDJPY",300,10);
  Check(font=="Meiryo" && size==-100 && calls==before,"foreign font selection repaired");
  screenDpi=144;before=calls;int enlarged=cache.measureTextWidth("USDJPY",10);
  Check(enlarged>first && calls==before+1,"DPI change remeasures");
  screenDpi=96;before=calls;Check(cache.measureTextWidth("USDJPY",10)==first && calls==before+1,"DPI rollback invalidates");
  cache.clear();for(int i=0;i<400;i++){cache.fitMonitorText("Price "+i,400,10);Check(cache.entries.Length<=512,"capacity rollover");}
  before=calls;cache.fitMonitorText("Price 399",400,10);Check(calls==before,"latest values retained after capacity rollover");
  cache.clear();before=calls;cache.fitMonitorText("Price 399",400,10);Check(calls>before,"clear releases cached strings");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_failure_fallback_and_row_retry(self):
        source = fixture() + r'''
 public static string Run(){
  var cache=new DrawMonitorTextFitCache();cache.fitMonitorText("WWWW",40,10);
  failFont=true;Check(cache.fitMonitorText("WWWW",40,10)==MonitorLegacy("WWWW",40,10) && cache.wasMeasurementFailed(),"font failure bypasses cached fit");
  Check(cache.measureTextWidth("WWWW",10)==-1,"failed raw width");
  failFont=false;Check(cache.fitMonitorText("WWWW",40,10)=="WW…" && !cache.wasMeasurementFailed(),"font retry");
  cache.clear();failText="WWWW";
  Check(cache.fitMonitorText("WWWW",40,10)==MonitorLegacy("WWWW",40,10) && cache.entries.Length==0,"failed full width not cached");
  failText=null;Check(cache.fitMonitorText("WWWW",40,10)=="WW…","full width retry");
  cache.clear();failText="…";Check(cache.fitMonitorText("WWWW",40,10)=="" && cache.wasMeasurementFailed(),"ellipsis failure");
  failText=null;Check(cache.fitMonitorText("WWWW",40,10)=="WW…","ellipsis retry");
  cache.clear();failText="WW…";
  Check(cache.fitMonitorText("WWWW",40,10)==MonitorLegacy("WWWW",40,10) && cache.wasMeasurementFailed(),"candidate failure keeps old binary rule");
  failText=null;Check(cache.fitMonitorText("WWWW",40,10)=="WW…","failed shorter result is not cached");
  cache.clear();failResize=true;Check(cache.fitMonitorText("WWWW",40,10)=="WW…" && cache.entries.Length==0,"allocation failure keeps result");
  failResize=false;cache.fitMonitorText("WWWW",40,10);int before=calls;cache.fitMonitorText("WWWW",40,10);Check(calls==before,"allocation recovery");
  cache.clear();zeroWidth=true;Check(cache.fitMonitorText("WWWW",1,10)==MonitorLegacy("WWWW",1,10),"successful zero measurement preserved");
  zeroWidth=false;cache.clear();screenDpi=0;cache.fitMonitorText("WWWW",40,10);Check(cache.entries.Length==0,"unknown DPI not cached");screenDpi=96;
  var view=new View();failText="WWWW";view.fitText("WWWW",40,10);Check(view.rowDrawFailed,"fallback marks row for retry");
  failText=null;view.rowDrawFailed=false;Check(view.fitText("WWWW",40,10)=="WW…" && !view.rowDrawFailed,"retry restores fitted text");
  failFont=true;view.rowDrawFailed=false;Check(view.measureTextWidth("WWWW",10)==-1 && view.rowDrawFailed,"failed layout measurement also retries row");
  failFont=false;return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
