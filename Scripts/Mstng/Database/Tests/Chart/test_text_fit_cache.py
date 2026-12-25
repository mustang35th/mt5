"""Check fitted-text parity, reuse across fonts/widths, and failure recovery."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import run_csharp, text_fit_cache_fixture


API = r'''
using System;
public class MqlApi {
 public const int TERMINAL_SCREEN_DPI=1;
 public static int screenDpi=96,calls,fontCalls,size;
 public static string font="",failText=null;
 public static bool failFont,failResize,failPrefixes,zeroWidth;
 public static long TerminalInfoInteger(int property){return screenDpi;}
 public static bool TextSetFont(string fromFont,int fromSize){
  fontCalls++;if(failFont)return false;font=fromFont;size=fromSize;return true;
 }
 public static int ExpectedWidth(string text){
  if(zeroWidth)return 0;
  int width=0;foreach(char letter in text)width+=letter=='i'?3:letter=='W'?12:letter>127?14:7;
  return width*Math.Max(1,Math.Abs(size)/10)*Math.Max(1,screenDpi)*(font=="Arial"?2:1)/960;
 }
 public static bool TextGetSize(string text,out uint width,out uint height){
  calls++;width=(uint)ExpectedWidth(text);height=(uint)Math.Abs(size);
  return text!=failText && !(failPrefixes && text.EndsWith("…"));
 }
 public static int StringLen(string text){return text.Length;}
 public static string StringSubstr(string text,int start,int length){return text.Substring(start,length);}
 public static string IntegerToString(int value){return value.ToString();}
 public static int StringCompare(string left,string right){return String.CompareOrdinal(left,right);}
 public static int MathMax(int left,int right){return Math.Max(left,right);}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count,int reserve){
  if(failResize)return -1;Array.Resize(ref values,count);return count;
 }
 public static void ArrayFree<T>(ref T[] values){values=new T[0];}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
 public static string Legacy(string text,int available,string face,int fontSize){
  if(available<=0)return "";
  uint width,height;
  if(!TextSetFont(face,-10*fontSize) || !TextGetSize(text,out width,out height)){
   int limit=Math.Max(1,available/Math.Max(1,fontSize));
   return text.Length<=limit?text:text.Substring(0,limit-1)+"…";
  }
  if((int)width<=available)return text;
  for(int i=text.Length-1;i>=0;i--){
   string candidate=text.Substring(0,i)+"…";
   if(TextGetSize(candidate,out width,out height) && (int)width<=available)return candidate;
  }
  return "";
 }
}
'''


class TextFitCacheTests(unittest.TestCase):
    def test_parity_reuse_multiple_contexts_and_capacity(self):
        source = API + text_fit_cache_fixture() + r'''
public class Fixture : MqlApi {
 public static string Run(){
  var cache=new DrawTextFitCache();var random=new Random(246);
  string[] samples={"","i","WWWW","M5 第3波 確定","USDJPY 159.234","長中期 強弱 順位差 -7","…","iWiWiWiW",new string('W',80)};
  string[] fonts={"MS Gothic","Arial","Font:12:96"};
  for(int i=0;i<600;i++){
   string text=samples[random.Next(samples.Length)],face=fonts[random.Next(fonts.Length)];
   int width=random.Next(-2,220),fontSize=random.Next(7,15);
   string expected=Legacy(text,width,face,fontSize);
   Check(cache.fitText(text,width,face,fontSize)==expected,"same clipping as legacy");
   int measured=calls;
   Check(cache.fitText(text,width,face,fontSize)==expected && calls==measured,"same condition avoids all measurements");
   Check(cache.entries.Length<=512,"bounded capacity");
  }
  cache.clear();cache.fitText("M5 3",200,"MS Gothic",9);cache.fitText("M5 3",200,"Arial",12);
  int previous=calls;
  for(int i=0;i<10;i++){cache.fitText("M5 3",200,"MS Gothic",9);cache.fitText("M5 3",200,"Arial",12);}
  Check(calls==previous,"interleaved font contexts retained");
  cache.clear();Check(cache.fitText("WWWW",100,"MS Gothic",10)=="WWWW","full text");
  previous=calls;Check(cache.fitText("WWWW",90,"MS Gothic",10)=="WWWW" && calls==previous,"new available width reuses original measured width");
  cache.clear();cache.fitText("WWWW",40,"MS Gothic",10);
  previous=calls;cache.fitText("WWWW",39,"MS Gothic",10);Check(calls==previous,"new clipping width reuses candidate widths");
  TextSetFont("Arial",-300);previous=calls;
  int selections=fontCalls;
  for(int i=0;i<100;i++)Check(cache.fitText("WWWW",40,"MS Gothic",10,true)=="WW…","cached panel clip");
  Check(calls==previous && fontCalls==selections && font=="Arial" && size==-300,"panel hits avoid font changes");
  cache.fitText("WWWW",40,"MS Gothic",10);Check(calls==previous && font=="MS Gothic" && size==-100,"cache hit still restores font selection");
  screenDpi=144;string changed=Legacy("WWWW",40,"MS Gothic",10);previous=calls;
  Check(cache.fitText("WWWW",40,"MS Gothic",10)==changed && calls>previous,"DPI invalidates prior results");
  screenDpi=96;previous=calls;cache.fitText("WWWW",40,"MS Gothic",10);Check(calls>previous,"DPI rollback remeasures");
  cache.clear();for(int i=0;i<400;i++){
   cache.fitText("item"+i,300,"MS Gothic",9);Check(cache.entries.Length<=512,"capacity across price-like changes");
  }
  previous=calls;cache.fitText("item399",300,"MS Gothic",9);Check(calls==previous,"latest values cached after capacity rollover");
  for(int i=1;i<cache.entries.Length;i++)Check(StringCompare(cache.entries[i-1].key,cache.entries[i].key)<0,"unique sorted entries");
  cache.clear();previous=calls;cache.fitText("item399",300,"MS Gothic",9);Check(calls>previous,"clear releases prior measurement");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))

    def test_failed_font_measurement_and_allocation_are_not_cached(self):
        source = API + text_fit_cache_fixture() + r'''
public class Fixture : MqlApi {
 public static string Run(){
  var cache=new DrawTextFitCache();cache.fitText("WWWW",40,"MS Gothic",10);
  failFont=true;Check(cache.fitText("WWWW",40,"MS Gothic",10)==Legacy("WWWW",40,"MS Gothic",10),"font failure bypasses cached fit");
  Check(cache.fitText("WWWW",41,"MS Gothic",10,true)==Legacy("WWWW",41,"MS Gothic",10),"panel miss fallback");
  failFont=false;Check(cache.fitText("WWWW",40,"MS Gothic",10)=="WW…","font recovery");
  Check(cache.fitText("WWWW",41,"MS Gothic",10,true)=="WW…","retry panel miss");
  cache.clear();failText="WWWW";
  Check(cache.fitText("WWWW",40,"MS Gothic",10)==Legacy("WWWW",40,"MS Gothic",10) && cache.entries.Length==0,"failed original measurement not cached");
  failText=null;Check(cache.fitText("WWWW",40,"MS Gothic",10)=="WW…","original measurement retried");
  cache.clear();failText="WW…";
  Check(cache.fitText("WWWW",40,"MS Gothic",10)=="W…","failed candidate falls through like legacy");
  failText=null;Check(cache.fitText("WWWW",40,"MS Gothic",10)=="WW…","shorter failure result not cached");
  cache.clear();failPrefixes=true;Check(cache.fitText("WWWW",40,"MS Gothic",10)=="","all candidates fail");
  failPrefixes=false;Check(cache.fitText("WWWW",40,"MS Gothic",10)=="WW…","empty failed result retried");
  cache.clear();failResize=true;int previous=calls;
  Check(cache.fitText("WWWW",40,"MS Gothic",10)=="WW…" && cache.entries.Length==0,"allocation failure preserves fit");
  cache.fitText("WWWW",40,"MS Gothic",10);Check(calls>previous,"uncached values remeasure");
  failResize=false;cache.fitText("WWWW",40,"MS Gothic",10);previous=calls;
  cache.fitText("WWWW",40,"MS Gothic",10);Check(calls==previous,"allocation retry can cache");
  cache.clear();zeroWidth=true;
  Check(cache.fitText("WWWW",1,"MS Gothic",10)==Legacy("WWWW",1,"MS Gothic",10),"successful zero width keeps legacy behavior");
  zeroWidth=false;cache.clear();screenDpi=0;previous=calls;
  cache.fitText("WWWW",40,"MS Gothic",10);cache.fitText("WWWW",40,"MS Gothic",10);
  Check(cache.entries.Length==0 && calls>previous,"unavailable DPI does not preserve results");
  screenDpi=96;cache.fitText("WWWW",40,"MS Gothic",10);Check(cache.entries.Length>0,"DPI recovery enables cache");
  previous=fontCalls;Check(cache.fitText("WWWW",0,"MS Gothic",10)=="" && fontCalls==previous,"zero width skips font work");
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(source, "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()
