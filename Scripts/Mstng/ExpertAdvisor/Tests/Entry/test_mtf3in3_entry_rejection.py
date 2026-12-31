"""Verify rejection precedence and the registration/mail boundary in the MTF strategy."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import DIRECTORY, method, run_csharp, syntax


class EntryRejectionTests(unittest.TestCase):
    def test_normal_m5_m15_and_h1_use_the_same_gmo_targets_as_the_mail_title(self):
        def eligible(frame):
            path = DIRECTORY / "Strategy" / f"ExpertAdvisorMtf3In3{frame}.mqh"
            return syntax(method(path.read_text(encoding="utf-8-sig"), "shouldSendMail"))

        symbols = (DIRECTORY.parent / "Constant/SymbolNameInfoAll.mqh").read_text(encoding="utf-8-sig")
        mail = (DIRECTORY.parent / "Mail/Mail.mqh").read_text(encoding="utf-8-sig")
        setup = re.sub(r'ConstantCurrency::([A-Z]{6})', r'"\1"', method(symbols, "setCurrencyPairs"))
        setup = setup.replace("fromIncludeNonGmo", "false")
        self.assertIn("this.setCurrencyPairs(false)", method(symbols, "setGmo"))
        lookup = syntax(method(symbols, "isUniqueTarget")).replace("SymbolNameInfo *", "SymbolNameInfo ")
        lookup = lookup.replace("StringToUpper(symbolName);", "symbolName=symbolName.ToUpperInvariant();")
        # Preserve the lifetime of the MQL static locals in the C# fixture.
        target = method(mail, "isGmoTarget").replace("static SymbolNameInfoAll symbols;", "")
        target = target.replace("static bool initialized = false;", "")
        decorate = mail[mail.index("title = getGmoTitlePrefix("):mail.index('Print(__FUNCTION__, " isSendMail')]
        fixture = r'''
using System;
using System.Collections.Generic;
public class SymbolNameInfo {public string symbolName;public bool isTarget;public int timeFrame;}
public class ElliotAll {public SymbolNameInfo marketContext;public object elliotCurrent=new object();}
public class SymbolNameInfoAll {
 public List<SymbolNameInfo> list=new List<SymbolNameInfo>();
 void clearSymbolNameInfoList(){list.Clear();}
 void add(string name,int code,bool target){list.Add(new SymbolNameInfo{symbolName=name,isTarget=target});}
 int size(){return list.Count;}
 SymbolNameInfo getSymbolNameInfo(int index){return list[index];}
 int StringFind(string text,string token){return text.IndexOf(token,StringComparison.Ordinal);}
 public void setGmo(){''' + setup + r'''}
 public bool isUniqueTarget(string fromSymbolName){''' + lookup + r'''}
}
public class Mail {
 public static SymbolNameInfoAll symbols=new SymbolNameInfoAll();
 static bool initialized=false;
 public static bool isGmoTarget(string fromSymbolName){''' + target + r'''}
 const int MQL_PROGRAM_NAME=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 public static string program;
 static string MQLInfoString(int key){return program;}
 static string getEma200DistancePrefix(ElliotAll selected){return "EMA ";}
 static string getGmoTitlePrefix(string fromSymbolName){''' + method(mail, "getGmoTitlePrefix") + r'''}
 static string getTitlePrefix(ElliotAll fromSelected){''' + syntax(method(mail, "getTitlePrefix")) + r'''}
 public static string subject(SymbolNameInfo market,int frame){
  market.timeFrame=frame;
  var fromSource=new ElliotAll{marketContext=market};
  var selectedAnalysis=fromSource;
  string title=market.symbolName+":BUY:【ENTRY】";
  ''' + decorate + r'''
  return title;
 }
}
public class Probe {
 const int MQL_PROGRAM_NAME=1;
 string MQLInfoString(int key){return Mail.program;}
 SymbolNameInfo marketContext=new SymbolNameInfo();
 bool m5(){''' + eligible("M5") + r'''}
 bool m15(){''' + eligible("M15") + r'''}
 bool h1(){''' + eligible("H1") + r'''}
 void check(string symbol,bool expected){
  marketContext.symbolName=symbol;Mail.program="ZigZagElliot";
  if(m5()!=expected || m15()!=expected || h1()!=expected)
   throw new Exception("normal eligibility "+symbol);
  string subject=(expected?"[G]":"")+symbol+":BUY:【ENTRY】";
  if(Mail.subject(marketContext,5)!=subject || Mail.subject(marketContext,15)!="[M15] "+subject ||
     Mail.subject(marketContext,16385)!="★【H1】"+subject)throw new Exception("normal title "+symbol);
  Mail.program="ZigZagElliotList";
  if(!m5() || m15() || !h1())throw new Exception("legacy strategy flag "+symbol);
  if(Mail.subject(marketContext,16385)!="EMA "+subject)throw new Exception("legacy title "+symbol);
 }
 public static string Run(){
  var probe=new Probe();probe.check("USDCHF",true);probe.check("USDCAD",false);
  int targets=0;
  foreach(var pair in Mail.symbols.list){
   if(pair.isTarget)targets++;
   probe.check(pair.symbolName,pair.isTarget);
   probe.check("fx."+pair.symbolName.ToLowerInvariant()+".oj1m",pair.isTarget);
  }
  if(Mail.symbols.list.Count!=28 || targets!=18)throw new Exception("GMO targets");
  probe.check("USDJPY_EURUSD",false);probe.check("XAUUSD",false);probe.check("",false);
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(fixture, "[Probe]::Run()"))

    def test_rejection_precedes_scope_registration_and_mail(self):
        source = (DIRECTORY / "ExpertAdvisorMTF_3in3.mqh").read_text(encoding="utf-8-sig")
        resolve = syntax(method(source, "resolveEntryRejectReason"))
        entry = syntax(method(source, "setEntry"))
        decision = entry[entry.index("string rejectReason ="):entry.index("if (this.logger.isDebugOutputEnabled()")]
        self.assertEqual(entry.count("this.tryRegisterEntryScope()"), 1)
        self.assertEqual(entry.count("this.shouldSendMail()"), 1)
        fixture = r'''
using System;
public class StringUtil {public static bool isEmpty(string value){return String.IsNullOrEmpty(value);}}
public class Strategy {
 bool isEntryWaveResult, isEma200DistanceWithinResult, required, registered, mail, isEntry, isSendMail;
 int registrationCalls, mailCalls, distanceCalls;
 string entryResult="NOT_EVALUATED";
 bool isTimeFrameEma200DistanceRequired(){distanceCalls++;return required;}
 bool tryRegisterEntryScope(){
  registrationCalls++;
  if(!registered)entryResult="SCOPE_FAILURE";
  return registered;
 }
 bool shouldSendMail(){mailCalls++;return mail;}
 string resolveEntryRejectReason(bool fromTimeFrameAllowed,string fromTimeFrameReason){
''' + resolve + r'''
 }
 void decide(bool isTimeFrameEntryAllowed,string timeFrameRejectReason){
''' + decision + r'''
 }
 public static string Run(){
  for(int i=0;i<128;i++){
   var item=new Strategy{isEntryWaveResult=(i&1)!=0,required=(i&2)!=0,
    isEma200DistanceWithinResult=(i&4)!=0,registered=(i&8)!=0,mail=(i&16)!=0};
   bool allowed=(i&32)!=0;
   string reason=(i&64)!=0?"H1_RANGE_REJECTED":"";
   item.decide(allowed,reason);
   bool checkDistance=item.isEntryWaveResult && allowed;
   bool register=checkDistance && (!item.required || item.isEma200DistanceWithinResult);
   bool accepted=register && item.registered;
   string expected=!item.isEntryWaveResult?"ELLIOT_LABEL_REJECTED":
    !allowed?(reason==""?"TIME_FRAME_ENTRY_REJECTED":reason):
    !register?"EMA200_DISTANCE_REJECTED":accepted?"ENTRY":"SCOPE_FAILURE";
   if(item.entryResult!=expected || item.isEntry!=accepted || item.isSendMail!=(accepted && item.mail) ||
      item.distanceCalls!=(checkDistance?1:0) || item.registrationCalls!=(register?1:0) || item.mailCalls!=(accepted?1:0))
    throw new Exception("entry case "+i+" result "+item.entryResult);
  }
  return "OK";
 }
}
'''
        self.assertIn("OK", run_csharp(fixture, "[Strategy]::Run()"))
