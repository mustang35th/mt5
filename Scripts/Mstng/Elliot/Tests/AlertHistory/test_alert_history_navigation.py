"""Exercise production navigation with C# adapters; native MT5 UI is not simulated."""
import unittest
import re
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, class_fixture, method, run_csharp, syntax

DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliotAlertHistory'


def fixture():
    source = class_fixture(
        (DIRECTORY / 'ZigZagElliotAlertHistoryNavigation.mqh').read_text(encoding='utf-8-sig'),
        'ZigZagElliotAlertHistoryNavigation')
    source = source.replace('StringTrimLeft(fromText);', 'fromText=fromText.TrimStart();')
    source = source.replace('StringTrimRight(fromText);', 'fromText=fromText.TrimEnd();')
    source = source.replace('StringTrimLeft(fromRunText);', 'fromRunText=fromRunText.TrimStart();')
    source = source.replace('StringTrimRight(fromRunText);', 'fromRunText=fromRunText.TrimEnd();')
    source = source.replace('long fromRunId, long fromStartDate, long fromEndDate, string fromError)',
                            'ref long fromRunId, ref long fromStartDate, ref long fromEndDate, ref string fromError)')
    jump = syntax(method(
        (DIRECTORY / 'ZigZagElliotAlertHistoryController.mqh').read_text(encoding='utf-8-sig'),
        'jumpToAlert'))
    return r'''
using System;
using System.Globalization;
public class MqlApi {
 public const long LONG_MAX=long.MaxValue;
 public const int TIME_DATE=1,TIME_SECONDS=4;
 public static int StringLen(string value){return value.Length;}
 public static int StringGetCharacter(string value,int index){return value[index];}
 public static int ArraySize<T>(T[] value){return value.Length;}
 public static long StringToTime(string value){
  DateTime result;
  if(!DateTime.TryParseExact(value,"yyyy.MM.dd HH:mm:ss",CultureInfo.InvariantCulture,
    DateTimeStyles.None,out result))return 0;
  return (long)(result-new DateTime(1970,1,1)).TotalSeconds;
 }
 public static string TimeToString(long value,int flags){
  return new DateTime(1970,1,1).AddSeconds(value).ToString("yyyy.MM.dd HH:mm:ss",CultureInfo.InvariantCulture);
 }
}
public class ZigZagElliotAlertHistoryMarker {
 public long alertId,barTime;
 public ZigZagElliotAlertHistoryMarker(long id,long time){alertId=id;barTime=time;}
}
''' + source + r'''
public class Controller : MqlApi {
 public string jumpDateText="",jumpIdText="",navigationMessage="";
 public int selectedIndex=7,renderCount;
 public ZigZagElliotAlertHistoryMarker[] markers=new ZigZagElliotAlertHistoryMarker[0];
 public ZigZagElliotAlertHistoryMarker[] allMarkers=new ZigZagElliotAlertHistoryMarker[0];
 public void captureJumpInputs(){}
 public void select(int index){selectedIndex=index;}
 public void render(){renderCount++;}
 public void jumpToAlert(bool fromDate){
''' + jump + '\n}\n}\n'


class AlertHistoryNavigationTests(unittest.TestCase):
    def test_scope_application_is_atomic_and_end_date_is_inclusive(self):
        config = class_fixture((DIRECTORY / 'ZigZagElliotAlertHistoryConfig.mqh').read_text(encoding='utf-8-sig'),
                               'ZigZagElliotAlertHistoryConfig')
        defaults = (ROOT / 'Include/Mstng/Database/ZigZagElliotDatabaseDefaults.mqh').read_text(encoding='utf-8-sig')
        alert_db = re.search(r'^#define ZZE_DATABASE_ALERT\s+("[^"]+")', defaults, re.M)
        config = config.replace('ZZE_DATABASE_ALERT', alert_db[1])
        config = re.sub(r'^(    )(string|long|bool|int) (\w+);', r'\1public \2 \3;', config, flags=re.M)
        config = config.replace('long fromStartTime, long fromEndTime, string fromError)',
                                'ref long fromStartTime, ref long fromEndTime, ref string fromError)')
        config = config.replace('long fromDayStart)', 'ref long fromDayStart)')
        config = config.replace('this.startDate, fromStartTime)', 'this.startDate, ref fromStartTime)')
        config = config.replace('this.endDate, fromEndTime)', 'this.endDate, ref fromEndTime)')
        config = config.replace('MqlDateTime dateParts;', 'MqlDateTime dateParts = new MqlDateTime();')
        body = syntax(method((DIRECTORY / 'ZigZagElliotAlertHistoryController.mqh').read_text(encoding='utf-8-sig'),
                             'applyScope'))
        body = body.replace('nextConfig = this.config;',
                            'nextConfig = (ZigZagElliotAlertHistoryConfig)this.config.Copy();')
        body = body.replace('nextConfig.runId, nextConfig.startDate, nextConfig.endDate, this.navigationMessage)',
                            'ref nextConfig.runId, ref nextConfig.startDate, ref nextConfig.endDate, ref this.navigationMessage)')
        body = body.replace('nextStartTime, nextEndTime, this.navigationMessage)',
                            'ref nextStartTime, ref nextEndTime, ref this.navigationMessage)')
        api = r'''
 public const int PERIOD_H1=16385, PERIOD_M15=15, PERIOD_M5=5;
 public object Copy(){return MemberwiseClone();}
 public static bool TimeToStruct(long value,MqlDateTime parts){
  parts.date=new DateTime(1970,1,1).AddSeconds(value);return true;
 }
 public static long StructToTime(MqlDateTime parts){
  return (long)(parts.date.Date.AddHours(parts.hour).AddMinutes(parts.min).AddSeconds(parts.sec)-new DateTime(1970,1,1)).TotalSeconds;
 }
'''
        controller = r'''
public class MqlDateTime { public DateTime date; public int hour,min,sec; }
public class ListStub { public int closed; public void close(){closed++;} }
public class ScopeController : MqlApi {
 public ZigZagElliotAlertHistoryConfig config=new ZigZagElliotAlertHistoryConfig();
 public ListStub alertList=new ListStub();
 public string scopeRunText="0",scopeStartText="",scopeEndText="",navigationMessage="";
 public long startTime=12,endTime=34;
 public int reloadCount,renderCount,selectedIndex=19;
 public void captureScopeInputs(){}
 public void closeFilterOptions(){}
 public void reload(){reloadCount++;}
 public void render(){renderCount++;}
 public void applyScope(){
''' + body + r'''
 }
}
public class CheckScope : MqlApi {
 static void Check(bool value,string message){if(!value)throw new Exception(message);}
 public static string Run(){
  var controller=new ScopeController();controller.config.runId=7;
  foreach(string value in new[]{"","-1","1x","9223372036854775808"}){
   controller.scopeRunText=value;controller.applyScope();
   Check(controller.config.runId==7 && controller.startTime==12 && controller.endTime==34,"invalid Run preserves scope");
  }
  controller.scopeRunText="3";
  foreach(string value in new[]{"2026.02.30","2026.9.7","2026.09.07 12:00"}){
   controller.scopeStartText=value;controller.applyScope();
   Check(controller.config.runId==7 && controller.selectedIndex==19,"invalid date preserves selection and Run");
  }
  controller.scopeStartText="2026.09.08";controller.scopeEndText="2026.09.07";controller.applyScope();
  Check(controller.reloadCount==0 && controller.alertList.closed==0,"invalid order must not reload or close list");
  controller.scopeRunText=" 3 ";controller.scopeStartText=" 2026.09.07 ";controller.scopeEndText="2026.09.07";
  controller.applyScope();
  Check(controller.config.runId==3 && controller.reloadCount==1,"apply specified Run once");
  Check(controller.startTime==StringToTime("2026.09.07 00:00:00"),"inclusive start midnight");
  Check(controller.endTime==StringToTime("2026.09.08 00:00:00"),"exclusive next midnight includes end day");
  Check(controller.navigationMessage=="" && controller.alertList.closed==1,"clear old failure and close stale list");
  controller.scopeRunText="0";controller.scopeStartText="";controller.scopeEndText="0";controller.applyScope();
  Check(controller.config.runId==0 && controller.startTime==0 && controller.endTime==0,"latest Run and unlimited period");
  controller.scopeStartText="2024.02.29";controller.scopeEndText="";controller.applyScope();
  Check(controller.startTime>0 && controller.endTime==0,"leap day with no upper bound");
  controller.scopeStartText="";controller.scopeEndText="2026.12.31";controller.applyScope();
  Check(controller.startTime==0 && controller.endTime==StringToTime("2027.01.01 00:00:00"),"year boundary and no lower bound");
  return "OK";
 }
}
'''
        source = fixture().replace('public class MqlApi {', 'public class MqlApi {' + api)
        self.assertIn('OK', run_csharp(source + config + controller, '[CheckScope]::Run()'))

    def test_input_validation_and_search_boundaries(self):
        checks = r'''
public class CheckNavigation : MqlApi {
 static void Check(bool value,string message){if(!value)throw new Exception(message);}
 public static string Run(){
  foreach(string value in new[]{"","0","-1","+1","1.0","12x","9223372036854775808","99999999999999999999"})
   Check(ZigZagElliotAlertHistoryNavigation.parseId(value)==0,"invalid ID "+value);
  Check(ZigZagElliotAlertHistoryNavigation.parseId(" 0012 ")==12,"trimmed ID");
  Check(ZigZagElliotAlertHistoryNavigation.parseId("9223372036854775807")==long.MaxValue,"max ID");
  foreach(string value in new[]{"","09:00","2026.02.30","2026.09.07 24:00","2026/09/07","2026.9.7","2026.09.07 garbage"})
   Check(ZigZagElliotAlertHistoryNavigation.parseTime(value)==0,"invalid date "+value);
  long time=StringToTime("2026.09.07 00:00:00");
  Check(ZigZagElliotAlertHistoryNavigation.parseTime(" 2026.09.07 ")==time,"date midnight");
  Check(ZigZagElliotAlertHistoryNavigation.parseTime("2026.09.07 09:30")==time+34200,"minutes");
  Check(ZigZagElliotAlertHistoryNavigation.parseTime("2026.09.07 09:30:01")==time+34201,"seconds");
  Check(ZigZagElliotAlertHistoryNavigation.parseTime("2024.02.29")>0,"leap date");
  var rows=new[]{new ZigZagElliotAlertHistoryMarker(20,time+300),
    new ZigZagElliotAlertHistoryMarker(12,time),new ZigZagElliotAlertHistoryMarker(10,time)};
  Check(ZigZagElliotAlertHistoryNavigation.findTime(rows,time-1)==2,"before first / ID tie");
  Check(ZigZagElliotAlertHistoryNavigation.findTime(rows,time)==2,"exact inclusive");
  Check(ZigZagElliotAlertHistoryNavigation.findTime(rows,time+1)==0,"between alerts");
  Check(ZigZagElliotAlertHistoryNavigation.findTime(rows,time+301)==-1,"after last");
  Check(ZigZagElliotAlertHistoryNavigation.findId(rows,12)==1,"exact ID");
  Check(ZigZagElliotAlertHistoryNavigation.findId(rows,13)==-1,"missing ID");
  Check(ZigZagElliotAlertHistoryNavigation.findTime(new ZigZagElliotAlertHistoryMarker[0],time)==-1,"empty");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture() + checks, '[CheckNavigation]::Run()'))

    def test_controller_preserves_selection_on_failure_and_filtered_scope(self):
        checks = r'''
public class CheckJump : MqlApi {
 static void Check(bool value,string message){if(!value)throw new Exception(message);}
 public static string Run(){
  long time=StringToTime("2026.09.07 00:00:00");
  var controller=new Controller();
  var first=new ZigZagElliotAlertHistoryMarker(10,time);
  var last=new ZigZagElliotAlertHistoryMarker(20,time+300);
  controller.allMarkers=new[]{first,last};controller.markers=new[]{first};
  controller.jumpIdText="20";controller.jumpToAlert(false);
  Check(controller.selectedIndex==7 && controller.navigationMessage.Contains("絞り込み対象外"),"excluded ID preserves selection");
  controller.jumpIdText="99";controller.jumpToAlert(false);
  Check(controller.selectedIndex==7 && controller.navigationMessage.Contains("通貨・Run・期間"),"missing scoped ID");
  controller.jumpDateText="2026.09.07 00:01";controller.jumpToAlert(true);
  Check(controller.selectedIndex==7 && controller.navigationMessage.Contains("絞り込み対象外"),"later rows excluded");
  controller.jumpDateText="2026.09.08";controller.jumpToAlert(true);
  Check(controller.selectedIndex==7 && controller.navigationMessage.Contains("ありません"),"no later rows");
  controller.jumpDateText="2026.02.30";controller.jumpToAlert(true);
  Check(controller.selectedIndex==7 && controller.navigationMessage.Contains("入力"),"bad date preserves selection");
  controller.jumpIdText="-1";controller.jumpToAlert(false);
  Check(controller.selectedIndex==7 && controller.navigationMessage.Contains("正の整数"),"bad ID preserves selection");
  controller.jumpIdText="10";controller.jumpToAlert(false);
  Check(controller.selectedIndex==0 && controller.navigationMessage=="","successful ID clears message");
  controller.markers=new[]{last};controller.jumpDateText="2026.09.07";controller.jumpToAlert(true);
  Check(controller.selectedIndex==0 && controller.navigationMessage=="","date finds first filtered alert");
  Check(controller.markers.Length==1 && controller.allMarkers.Length==2,"scope unchanged");
  return "OK";
 }
}
'''
        self.assertIn('OK', run_csharp(fixture() + checks, '[CheckJump]::Run()'))


if __name__ == '__main__':
    unittest.main()
