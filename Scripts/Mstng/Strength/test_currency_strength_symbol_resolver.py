"""Exercise the MQL symbol lookup with a simulated Market Watch."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Database/Tests"))
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


def body(path, name):
    code = (ROOT / "Include/Mstng/Strength" / path).read_text(encoding="utf-8-sig")
    result = method(code, name).replace("CurrencyStrengthSymbolResolver::", "")
    return result.replace(", isCustom)", ", ref isCustom)").replace(", wasSelected)", ", ref wasSelected)")


class SymbolTests(unittest.TestCase):
    def test_preference_metadata_ties_and_selection_cleanup(self):
        resolver = "CurrencyStrengthSymbolResolver.mqh"
        program = """
using System;
using System.Collections.Generic;
public class Lookup {
 const int SYMBOL_SELECT=0,SYMBOL_CURRENCY_BASE=1,SYMBOL_CURRENCY_PROFIT=2;
 string symbolPrefix="fx.",symbolSuffix=".s";
 string[] names={"EURUSD","USDJPY.bad","fx.USDJPY.s","USDJPY.a","USDJPY.b","USDJPYx","USDJPYy"};
 HashSet<string> selected=new HashSet<string>();
 bool SymbolExist(string s,ref bool custom){return Array.IndexOf(names,s)>=0;}
 bool SymbolInfoInteger(string s,int prop){return selected.Contains(s);}
 bool SymbolSelect(string s,bool on){
  if(s=="USDJPYx")return false;
  if(on)selected.Add(s);else selected.Remove(s);
  return true;
 }
 string SymbolInfoString(string s,int prop){
  if(prop==SYMBOL_CURRENCY_BASE)return "USD";
  return s.EndsWith(".bad")?"EUR":"JPY";
 }
 int SymbolsTotal(bool visible){return names.Length;}
 string SymbolName(int index,bool visible){return names[index];}
 int StringLen(string s){return s.Length;}
 int StringFind(string s,string part){return s.IndexOf(part);}
 string StringSubstr(string s,int index,int count){return s.Substring(index,count);}
 bool selectMatchingSymbol(string fromSymbolName,string fromCanonicalSymbol,ref bool wasSelected){
""" + body(resolver, "selectMatchingSymbol") + """
 }
 string findShortest(string fromCanonicalSymbol){
""" + body(resolver, "findShortest") + """
 }
 string calc(string fromCanonicalSymbolName){
""" + body("CurrencyStrengthCalculator.mqh", "resolveSymbolName") + """
 }
 string daily(string fromCanonicalSymbol){
""" + body("Range/CurrencyStrengthDailyRangeList.mqh", "resolveSymbolName") + """
 }
 public void Run(){
  if(daily("USDJPY")!="fx.USDJPY.s")throw new Exception("chart affixes");
  if(calc("USDJPY")!="USDJPYy" || !selected.SetEquals(new[]{"fx.USDJPY.s","USDJPYy"}))
   throw new Exception("preserve preselected and release rejected candidates");
  selected.Clear();
  names=new[]{"USDJPY.bad","USDJPY.a","USDJPY.b"};
  if(daily("USDJPY")!="USDJPY.a" || !selected.SetEquals(new[]{"USDJPY.a"}))
   throw new Exception("first shortest match");
  names=new[]{"USDJPY","fx.USDJPY.s"};
  if(calc("USDJPY")!="USDJPY" || daily("USDJPY")!="fx.USDJPY.s")
   throw new Exception("consumer preference");
  names=new[]{"USDJPY.bad"};
  if(calc("USDJPY")!="" || selected.Contains("USDJPY.bad"))throw new Exception("metadata mismatch");
 }
}
"""
        run_csharp(program, "(New-Object Lookup).Run()")


if __name__ == "__main__":
    unittest.main()
