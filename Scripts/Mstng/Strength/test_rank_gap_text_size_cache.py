"""Run production text-size cache with font/measurement APIs substituted."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Database/Tests'))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


class TextSizeCacheTests(unittest.TestCase):
    def test_measurement_parity_context_changes_and_bounded_storage(self):
        code = (ROOT / 'Include/Mstng/Draw/Cache/DrawTextSizeCache.mqh').read_text(encoding='utf-8-sig')
        source = r'''
using System;
using System.Collections.Generic;
public struct DrawTextSizeEntry {public string text;public uint width,height;}
public class Api {
 public const int TERMINAL_SCREEN_DPI=0;public static int currentDpi=96,calls,fontCalls,size;
 public static bool failFont,failMeasure,zeroWidth,zeroHeight,failResize;public static string font;
 public static long TerminalInfoInteger(int key){return currentDpi;}
 public static bool TextSetFont(string name,int value){fontCalls++;if(failFont)return false;font=name;size=value;return true;}
 public static void Expected(string text,out uint width,out uint height){width=(uint)((text.Length*7+Math.Abs(size)/10+font.Length)*currentDpi/96);height=(uint)((Math.Abs(size)/10+5)*currentDpi/96);}
 public static bool TextGetSize(string text,ref uint width,ref uint height){calls++;Expected(text,out width,out height);if(zeroWidth)width=0;if(zeroHeight)height=0;return !failMeasure;}
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static int ArrayResize<T>(ref T[] values,int count,int reserve){if(failResize)return -1;Array.Resize(ref values,count);return count;}
 public static void ArrayFree<T>(ref T[] values){values=new T[0];}
 public static int StringCompare(string first,string second){return String.CompareOrdinal(first,second);}
 public static string StringFormat(string format,string font,int size,int dpi){return font+":"+size+":"+dpi;}
 public static void Check(bool ok,string message){if(!ok)throw new Exception(message);}
}
public class Cache : Api {
 public DrawTextSizeEntry[] entries=new DrawTextSizeEntry[0];string fontName="";int fontSize,dpi;bool prepared;
'''
        for name, signature in [
            ('prepare', 'bool prepare(string fromFontName,int fromFontSize)'),
            ('getContextKey', 'string getContextKey()'),
            ('getSize', 'bool getSize(string fromText,ref uint toWidth,ref uint toHeight)'),
            ('clear', 'void clear()')]:
            body = method(code, name)
            body = body.replace('ArrayFree(this.entries)', 'ArrayFree(ref this.entries)')
            body = body.replace('ArrayResize(this.entries,', 'ArrayResize(ref this.entries,')
            body = body.replace('TextGetSize(fromText, width, height)', 'TextGetSize(fromText, ref width, ref height)')
            source += 'public ' + signature + '{' + body + '}\n'
        source += r'''}
public class Fixture : Api {
 static void Read(Cache cache,string text){
  uint width=0,height=0,expectedWidth,expectedHeight;Expected(text,out expectedWidth,out expectedHeight);
  Check(cache.getSize(text,ref width,ref height) && width==expectedWidth && height==expectedHeight,"same dimensions as direct measurement");
 }
 public static string Run(){
  var cache=new Cache();uint width=999,height=999;Check(!cache.getSize("1",ref width,ref height) && width==0 && height==0,"requires successful font selection");
  Check(cache.prepare("MS Gothic",-90),"prepare");var texts=new List<string>();
  for(int rank=1;rank<=8;rank++)foreach(string suffix in new[]{"","↑","↓"})texts.Add(rank+suffix);
  for(int gap=-7;gap<=7;gap++)for(int previous=-7;previous<=7;previous++)if(gap!=previous)texts.Add("差 "+gap+"（Δ"+(gap-previous)+"）");
  texts.Add("Rank Gap 長中期  -7  8  8");var random=new Random(527);
  for(int i=texts.Count-1;i>0;i--){int index=random.Next(i+1);string value=texts[i];texts[i]=texts[index];texts[index]=value;}
  foreach(string text in texts)Read(cache,text);Check(calls==235 && cache.entries.Length==235,"all rank, delta and heading forms fit bounded cache");
  for(int repeat=0;repeat<5;repeat++){cache.prepare("MS Gothic",-90);foreach(string text in texts)Read(cache,text);}
  Check(calls==235,"repeated redraws avoid measurement");
  for(int i=1;i<cache.entries.Length;i++)Check(StringCompare(cache.entries[i-1].text,cache.entries[i].text)<0,"sorted exact-string keys");
  string key=cache.getContextKey();currentDpi=144;Check(cache.prepare("MS Gothic",-90) && cache.entries.Length==0 && cache.getContextKey()!=key,"DPI clears dimensions and changes layout key");Read(cache,"1↑");
  key=cache.getContextKey();Check(cache.prepare("MS Gothic",-100) && cache.getContextKey()!=key,"font size invalidation");Read(cache,"1↑");
  key=cache.getContextKey();Check(cache.prepare("Arial",-100) && cache.getContextKey()!=key,"font face invalidation");Read(cache,"1↑");
  failFont=true;Check(!cache.prepare("MS Gothic",-90) && !cache.getSize("1↑",ref width,ref height),"failed font selection prevents stale hit");failFont=false;cache.prepare("MS Gothic",-90);
  foreach(int failure in new[]{0,1,2}){
   failMeasure=failure==0;zeroWidth=failure==1;zeroHeight=failure==2;width=999;height=999;int stored=cache.entries.Length;
   Check(!cache.getSize("retry",ref width,ref height) && width==0 && height==0 && cache.entries.Length==stored,"failed/zero measurement not cached");
  }
  failMeasure=zeroWidth=zeroHeight=false;Read(cache,"retry");int measured=calls;Read(cache,"retry");Check(calls==measured,"successful retry cached");
  cache.clear();Check(cache.entries.Length==0 && !cache.getSize("retry",ref width,ref height),"clear releases and requires prepare");cache.prepare("MS Gothic",-90);
  failResize=true;measured=calls;Read(cache,"allocation failure");Read(cache,"allocation failure");Check(cache.entries.Length==0 && calls==measured+2,"cache allocation failure preserves valid measured dimensions");failResize=false;
  measured=calls;for(int i=0;i<300;i++)Read(cache,"label "+i);Check(cache.entries.Length==256 && calls==measured+300,"bounded at 256; excess still measured");
  measured=calls;Read(cache,"label 0");Read(cache,"label 299");Check(calls==measured+1,"existing cache remains usable at capacity");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(source, '[Fixture]::Run()'))

    def test_labels_measure_through_cache_and_relayout_on_context_change(self):
        code = (ROOT / 'Include/Mstng/Draw/Strength/RankGap/DrawCurrencyStrengthRankGapLabels.mqh').read_text(encoding='utf-8-sig')
        draw = method(code, 'draw')
        self.assertNotIn('TextGetSize(', code)
        self.assertEqual(draw.count('textSizeCache.getSize('), 2)
        self.assertIn('textSizeCache.getSize(', method(code, 'prepareObstacles'))
        self.assertLess(draw.index('textSizeCache.prepare('), draw.index('this.prepareObstacles('))
        self.assertLess(draw.index('textSizeCache.getContextKey()'), draw.index('this.lastViewKey == viewKey'))
        self.assertIn('textSizeCache.clear()', method(code, 'clear'))


if __name__ == '__main__':
    unittest.main()
