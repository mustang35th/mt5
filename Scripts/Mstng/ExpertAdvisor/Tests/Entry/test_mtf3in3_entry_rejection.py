"""Verify rejection precedence and the registration/mail boundary in the MTF strategy."""
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Shared.test_mtf3in3_factory_config import DIRECTORY, method, run_csharp, syntax


class EntryRejectionTests(unittest.TestCase):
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
