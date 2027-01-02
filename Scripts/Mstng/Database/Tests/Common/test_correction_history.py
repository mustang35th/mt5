"""Run correction codec/capture methods with API substitutes and actual SQL in SQLite.

Native MetaEditor compilation is separate; these tests do not execute MT5 UI.
"""
import json
import re
import sqlite3
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common import test_elliot_panel as panel
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp

BASE = ROOT / 'Include/Mstng'
CODEC = BASE / 'Database/ZigZagElliotCorrectionPanelCodec.mqh'
DATABASE = BASE / 'Database/ZigZagElliotCorrectionDatabase.mqh'
RECORDER = BASE / 'Indicator/ZigZagElliot/Correction/ZigZagElliotCorrectionRecorder.mqh'
VIEWER = BASE / 'Indicator/ZigZagElliotCorrectionHistory/ZigZagElliotCorrectionHistoryController.mqh'


def literal(expression):
    return ''.join(json.loads(value) for value in re.findall(r'"(?:[^"\\]|\\.)*"', expression))


def sql_variable(body, name):
    return literal(re.search(r'\bstring ' + name + r'\s*=\s*(.*?);', body, re.S)[1])


def sql_prepare(body, start):
    found = body.index('"' + start)
    # 操作名など後続の引数をSQL文字列に含めない。
    expression = re.match(r'(?:"(?:[^"\\]|\\.)*"\s*\+?\s*)+', body[found:])
    return literal(expression[0])


def codec_fixture():
    source = CODEC.read_text(encoding='utf-8-sig')
    body = source[source.index('public:'):source.rindex('};')]
    body = re.sub(r'\b(public|private):', '', body)
    body = re.sub(r'\bconst (\w+) &(\w+)', r'\1 \2', body)
    body = re.sub(r'\bconst\s+', '', body)
    body = re.sub(r'\b(\w+) &(\w+)', r'ref \1 \2', body)
    refs = {'put': (0,), 'encode': (1,), 'decode': (1,)}
    refs.update({name: (1, 2) for name in ['readString', 'readLong', 'readInt', 'readBool', 'readTime', 'readColor', 'readDouble']})
    for match in reversed(list(re.finditer(r'\b(' + '|'.join(refs) + r')\(', body))):
        begin = match.end()
        depth = 1
        end = begin
        while depth:
            if body[end] == '(':
                depth += 1
            elif body[end] == ')':
                depth -= 1
            end += 1
        args_text = body[begin:end-1]
        args = []
        depth = 0
        offset = 0
        for pos, char in enumerate(args_text):
            if char == '(':
                depth += 1
            elif char == ')':
                depth -= 1
            elif char == ',' and depth == 0:
                args.append(args_text[offset:pos].strip())
                offset = pos+1
        args.append(args_text[offset:].strip())
        for index in refs[match[1]]:
            if not args[index].startswith('ref '):
                args[index] = 'ref ' + args[index]
        body = body[:begin] + ', '.join(args) + body[end-1:]
    body = re.sub(r'\bdatetime\b', 'long', body)
    body = re.sub(r'\bcolor\b', 'int', body)
    body = re.sub(r'\(long\)(fromData\.[\w.\[\]]+)', r'Convert.ToInt64(\1)', body)
    body = body.replace('(bool)value', '(value != 0)')
    body = body.replace('ElliotPanelData value;', 'ElliotPanelData value = new ElliotPanelData();')
    body = re.sub(r'\b(string|long) (\w+);', r'\1 \2 = default(\1);', body)
    body = re.sub(r'^    static ', '    public static ', body, flags=re.M)
    helpers = r'''
 public static int StringGetCharacter(string text,int index){return text[index];}
 public static int StringFind(string text,string part,int start) {return text.IndexOf(part,start,StringComparison.Ordinal);}
 public new static long StringToInteger(string text) {long value;return long.TryParse(text,NumberStyles.Integer,CultureInfo.InvariantCulture,out value)?value:0;}
 public static double StringToDouble(string text) {double value;return double.TryParse(text,NumberStyles.Float,CultureInfo.InvariantCulture,out value)?value:0;}
 public static bool MathIsValidNumber(double value) {return !double.IsNaN(value)&&!double.IsInfinity(value);}
'''
    return 'public class ZigZagElliotCorrectionPanelCodec:MqlApi {' + body + helpers + '}\n'


def record_fixture():
    source = DATABASE.read_text(encoding='utf-8-sig')
    start = source.index('struct ZigZagElliotCorrectionRecord {')
    body = source[start:source.index('};', start)]
    result = 'public class ZigZagElliotCorrectionRecord {'
    for kind, name in re.findall(r'^    (\w+) (\w+);', body, re.M):
        adapted = 'long' if kind == 'datetime' else kind
        default = '=""' if kind == 'string' else '=new ElliotPanelData()' if kind == 'ElliotPanelData' else ''
        result += f'public {adapted} {name}{default};\n'
    return result + '}\n'


class CorrectionHistoryTests(unittest.TestCase):
    def test_shared_history_navigation_clamps_and_propagates_failures(self):
        path = BASE / "Indicator/ZigZagElliot/Chart/ZigZagElliotHistoryNavigation.mqh"
        move = method(path.read_text(encoding="utf-8-sig"), "move").replace("MathMin(", "Math.Min(")
        source = r"""
using System;
public class Navigation {
    const int CHART_WIDTH_IN_BARS=1, CHART_AUTOSCROLL=2, CHART_BEGIN=3;
    static int total=1000,width=100,position=-1;
    static bool allowScroll=true,allowMove=true;
    static int Bars(string symbol,int tf){return symbol=="USDJPY" && tf==5 ? total : 0;}
    static long ChartGetInteger(long chart,int key){return chart==7 && key==CHART_WIDTH_IN_BARS ? width : 0;}
    static bool ChartSetInteger(long chart,int key,bool value){return chart==7 && key==CHART_AUTOSCROLL && !value && allowScroll;}
    static bool ChartNavigate(long chart,int origin,int offset){
        position=offset;
        return chart==7 && origin==CHART_BEGIN && allowMove;
    }
    static bool Move(long fromChartId,string fromSymbol,int fromTimeFrame,int fromBarIndex){""" + move + r"""}
    public static void Run(){
        if(!Move(7,"USDJPY",5,50) || position!=889)throw new Exception("normal position");
        if(!Move(7,"USDJPY",5,997) || position!=0)throw new Exception("oldest bar");
        position=-1;width=0;
        if(Move(7,"USDJPY",5,50) || position!=-1)throw new Exception("unknown width");
        width=100;allowScroll=false;
        if(Move(7,"USDJPY",5,50) || position!=-1)throw new Exception("autoscroll");
        allowScroll=true;allowMove=false;
        if(Move(7,"USDJPY",5,50) || position!=889)throw new Exception("move failure");
    }
}
"""
        self.assertIn("PASS", run_csharp(source, '[Navigation]::Run(); "PASS"'))

    def test_panel_roundtrip_special_text_numeric_unknowns_and_corruption(self):
        source = ('using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n'
                  + panel.API + panel.table_fixture() + panel.panel_data_fixture() + codec_fixture() + r'''
public class CodecTest:MqlApi {
 static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
 public static string Run(){
  var original=new ElliotPanelData();original.symbolName="USDJPY";original.rowCount=7;original.digits=3;
  original.title="元\n波動:α\t'親'";original.h1RangeRemainingText="あと30.0p";
  original.strength.mediumShort.valid=true;original.strength.mediumShort.baseRank=1;original.strength.mediumShort.quoteRank=8;
  original.showParentWave=true;original.canNext=true;original.savedAlertId=999;
  for(int i=0;i<7;i++){
   var frame=original.frames[i];frame.timeFrame=i+1;frame.extraCount=2;
   frame.row.hasData=true;frame.row.mainWave="3";frame.row.subWave="iii";frame.row.originalWave="1";
   frame.row.hasParentWave=true;frame.row.parentWaveIndex=3;frame.row.parentRatio=161.8;
   frame.row.hasParentRatio=true;frame.row.parentPipsDiff=159.2345678901;
   frame.row.pointRate=0.85445;frame.row.hasPointRate=true;frame.row.isBuy=i%2;
   frame.row.isConfirmed=-1;frame.row.gmmaCrossCount=-25;
   frame.pointTime=1795500000;frame.jpyPipsText="125.0p";frame.jpyPipsTooltip="保存時: USDJPY\n未記録は—";
   frame.extraLabels[0]="親情報";frame.extraValues[0]="3:iii\tFE";frame.extraColors[0]=-1;
  }
  original.frames[0].row.parentStartRate=1.25;
  string payload="";Check(ZigZagElliotCorrectionPanelCodec.encode(original,ref payload),"encode full panel");
  var restored=new ElliotPanelData();Check(ZigZagElliotCorrectionPanelCodec.decode(payload,ref restored),"decode full panel");
  Check(restored.title==original.title&&restored.frames[6].extraValues[0]=="3:iii\tFE","Japanese and delimiters retained");
  Check(restored.frames[4].row.parentWaveIndex==3&&restored.frames[4].row.parentRatio==161.8,"parent values retained");
  Check(Math.Abs(restored.frames[4].row.pointRate-0.85445)<1e-14&&restored.frames[4].row.isConfirmed==-1,"precision and unknown state retained");
  Check(restored.strength.mediumShort.quoteRank==8&&restored.h1RangeRemainingText=="あと30.0p","strength and threshold frozen");
  Check(!restored.canNext&&restored.savedAlertId==0,"navigation rebuilt, not persisted");
  original.frames[0].row.mainWave="5";Check(restored.frames[0].row.mainWave=="3","independent values");
  // USDCHF 2026-12-14 09:00 JST: the last decimal changes on conversion in MT5.
  const string rate="0.7592200000000001";
  string saved=payload.Replace("18:1.2500000000000000","18:"+rate);
  Check(saved!=payload && ZigZagElliotCorrectionPanelCodec.decode(saved,ref restored),"accept saved decimal rounding");
  Check(Math.Abs(restored.frames[0].row.parentStartRate-0.75922)<1e-14,"MN1 parent start restored");
  foreach(string valid in new[]{rate,"-0.0000000000000000","-1.2500000000000000","0.0000000000000001"}){
   int cursor=0;double value=99;
   Check(ZigZagElliotCorrectionPanelCodec.readDouble(valid.Length+":"+valid,ref cursor,ref value),"valid decimal "+valid);
   Check(value==double.Parse(valid,CultureInfo.InvariantCulture),"value retained");
  }
  foreach(string invalid in new[]{"","-","NaN","Infinity","-Infinity","1","1.0","1.000000000000000","1.00000000000000000",
        "00.0000000000000000",".0000000000000000","-.0000000000000000","+1.0000000000000000"," 1.0000000000000000",
        "1.000000000000000 ","1.00000000000000e2","-1.00000000000000-1","1,0000000000000000",
        "1.000000000000000x","1.00000000000000.0",new string('9',309)+".0000000000000000"}){
   string bad=saved.Replace("18:"+rate,invalid.Length+":"+invalid);
   Check(!ZigZagElliotCorrectionPanelCodec.decode(bad,ref restored) && restored.rowCount==0,"reject malformed decimal "+invalid);
  }
  foreach(string bad in new[]{payload.Substring(0,payload.Length-1),payload+"trailing",payload.Replace("ELLIOT_PANEL_V1","ELLIOT_PANEL_V9"),"-1:x","9999999:x","garbage:x"}){
   Check(!ZigZagElliotCorrectionPanelCodec.decode(bad,ref restored),"reject broken or unknown payload");
   Check(restored.rowCount==0,"failed decode never leaks partial data");
  }
  original.rowCount=9;Check(!ZigZagElliotCorrectionPanelCodec.encode(original,ref payload),"bound row count");
  return "PASS";
 }
}
''')
        self.assertIn('PASS', run_csharp(source, '[CodecTest]::Run()'))

    def create_db(self):
        source = DATABASE.read_text(encoding='utf-8-sig')
        body = method(source, 'openWriter')
        connection = sqlite3.connect(':memory:')
        connection.execute('PRAGMA foreign_keys=ON')
        connection.execute(sql_variable(body, 'runs'))
        connection.execute(sql_variable(body, 'records'))
        self.run_sql = sql_prepare(body, 'INSERT INTO elliot_correction_runs ')
        self.save_sql = sql_prepare(method(source, 'save'), 'INSERT INTO elliot_correction_observations ')
        self.index_sql = sql_variable(method(source, 'loadIndex'), 'sql')
        return connection

    def add_run(self, connection, uid, symbol='USDJPY', mode='TESTER'):
        return connection.execute(self.run_sql, (uid, symbol, mode, 'test-server', 'strategy', 'analysis', 'inputs', 'analysis-inputs', 100)).lastrowid

    def add_record(self, connection, run, bar=300, state='APPLIED', alert=0, entry=0, original='original', corrected='corrected', entry_result=''):
        if state != 'APPLIED':
            original = corrected = ''
        return connection.execute(self.save_sql, (run, 'USDJPY', bar, bar+1, state, 'reason', 16385, 0, 1,
                                                  0, alert, 0, entry, entry_result, original, corrected)).lastrowid

    def test_actual_sql_atomic_pair_status_only_duplicates_and_run_selection(self):
        db = self.create_db()
        self.addCleanup(db.close)
        first = self.add_run(db, 'one')
        self.add_record(db, first, alert=0)
        self.add_record(db, first, original='changed')
        self.assertEqual(db.execute('SELECT original_panel,is_alert FROM elliot_correction_observations').fetchall(), [('original', 0)])
        self.add_record(db, first, bar=600, state='NONE')
        self.add_record(db, first, bar=900, state='ANALYSIS_FAILED')
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_record(db, first, bar=1200, corrected='')
        self.assertEqual(db.execute('SELECT COUNT(*) FROM elliot_correction_observations').fetchone()[0], 3)
        self.assertEqual(db.execute("SELECT original_panel,corrected_panel FROM elliot_correction_observations WHERE state<>'APPLIED'").fetchall(), [('', ''), ('', '')])
        second = self.add_run(db, 'two')
        self.add_record(db, second, bar=1200)
        self.assertEqual([r[2] for r in db.execute(self.index_sql, ('USDJPY', 0, 0, 0, 1, 0))], [1200])
        self.assertEqual([r[2] for r in db.execute(self.index_sql, ('USDJPY', first, 300, 900, 0, 0))], [300, 600])
        self.assertEqual([r[2] for r in db.execute(self.index_sql, ('USDJPY', first, 0, 0, 1, 0))], [300])
        self.assertEqual(list(db.execute(self.index_sql, ('EURUSD', 0, 0, 0, 0, 0))), [])
        db.execute('UPDATE elliot_correction_runs SET schema_version=99 WHERE id=?', (second,))
        self.assertEqual([r[2] for r in db.execute(self.index_sql, ('USDJPY', 0, 0, 0, 1, 0))], [300])

    def test_collection_source_filters_before_latest_run_and_respects_explicit_run(self):
        db = self.create_db()
        self.addCleanup(db.close)
        judgment = self.add_run(db, 'judgment')
        db.execute('UPDATE elliot_correction_runs SET schema_version=1 WHERE id=?', (judgment,))
        self.add_record(db, judgment, bar=300)
        self.add_record(db, judgment, bar=600, state='NONE', entry_result='FE rejected')
        observation = self.add_run(db, 'observation', symbol='ALL')
        self.add_record(db, observation, bar=300, entry_result='OBSERVATION_ONLY')
        self.add_record(db, observation, bar=600, state='ANALYSIS_FAILED', entry_result='OBSERVATION_ONLY')

        def rows(source, run=0, start=0, end=0, applied=1):
            args = ('USDJPY', run, start, end, applied, source)
            return [(row[1], row[2]) for row in db.execute(self.index_sql, args)]

        self.assertEqual(rows(0), [(observation, 300)])
        self.assertEqual(rows(1), [(judgment, 300)])
        self.assertEqual(rows(2), [(observation, 300)])
        self.assertEqual(rows(1, observation), [])
        self.assertEqual(rows(2, judgment), [])
        self.assertEqual(rows(1, judgment, applied=0), [(judgment, 300), (judgment, 600)])
        self.assertEqual(rows(2, observation, start=600, applied=0), [(observation, 600)])
        self.assertEqual(rows(2, start=600), [])
        latest = self.add_run(db, 'new-judgment')
        self.add_record(db, latest, bar=900, entry_result='entry')
        self.assertEqual(rows(0), [(latest, 900)])
        self.assertEqual(rows(1, end=900), [(judgment, 300)])
        self.assertEqual(rows(2), [(observation, 300)])

    def test_collection_source_input_reaches_reload_and_sql(self):
        indicator = (ROOT / 'Indicators/ZigZagElliotCorrectionHistory.mq5').read_text(encoding='utf-8-sig')
        controller = VIEWER.read_text(encoding='utf-8-sig')
        database = DATABASE.read_text(encoding='utf-8-sig')
        self.assertIn('correctionSource = ELLIOT_CORRECTION_SOURCE_ALL;', indicator)
        self.assertIn('correctionAppliedOnly, correctionSource, firstYear)', indicator)
        self.assertIn('this.sourceFilter = fromSource;', method(controller, 'initialize'))
        self.assertIn('this.loadYearIndex()', method(controller, 'reload'))
        self.assertIn('this.selectedRun, this.sourceFilter)', method(controller, 'loadYearIndex'))
        self.assertIn('DatabaseBind(request, 5, (int)fromSource)', method(database, 'loadIndex'))
        for value, name in enumerate(('ALL', 'JUDGMENT', 'OBSERVATION')):
            self.assertIn(f'ELLIOT_CORRECTION_SOURCE_{name} = {value}', database)

    def test_capture_keeps_real_results_filters_bars_and_recovers_save_failure(self):
        from Panel.test_live_panel_comparison import correction_validator_fixture
        recorder = RECORDER.read_text(encoding='utf-8-sig')
        outcome = RECORDER.with_name('M5CorrectionOutcome.mqh').read_text(encoding='utf-8-sig')
        builder = RECORDER.with_name('M5CorrectionRecordBuilder.mqh').read_text(encoding='utf-8-sig')
        initialize = method(builder, 'initialize').replace('ZeroMemory(fromRecord);', '')
        judgment = panel.syntax(method(builder, 'applyJudgment')).replace('Elliot *', 'Elliot ')
        judgment = re.sub(r'\(int\)(\w+\.isBuy)', r'Convert.ToInt32(\1)', judgment)
        def recording_body(name):
            body = panel.syntax(method(recorder, name))
            body = re.sub(r'\b(ElliotAll|Elliot)\s*\*', r'\1 ', body)
            return body.replace('ZigZagElliotCorrectionRecord record;', 'ZigZagElliotCorrectionRecord record=new ZigZagElliotCorrectionRecord();')

        source = ('using System;using System.Globalization;using System.Collections.Generic;using System.Linq;\n'
                  + panel.API + panel.table_fixture() + panel.panel_data_fixture() + record_fixture() + correction_validator_fixture() + r'''
public class Context {public string symbolName="USDJPY";public int timeFrame=5;}
public class Elliot {public long currentOhlcBarTime=600;public bool isBuy;}
public class Clock {public long serverTime=610;}
public class ElliotAll {public bool isAnalysisSucceeded=true;public Context marketContext=new Context();public Elliot elliotCurrent=new Elliot();public Clock tradeTimeInfo=new Clock();public Elliot getElliot(int frame){return elliotCurrent;}}
public class Mtf3In3AlertResult {public bool isJudge,isAlert,isEntryEvaluated,isEntry;public string entryResult="";}
public class Judgment {public ElliotAll selected;public bool pending;public int correctionTimeFrame=16385;public string rejectReason="";public Mtf3In3AlertResult result=new Mtf3In3AlertResult();}
public class Store:MqlApi {public bool fail;public List<ZigZagElliotCorrectionRecord> records=new List<ZigZagElliotCorrectionRecord>();public long getRunId(){return 1;}public bool save(ZigZagElliotCorrectionRecord record){if(fail)return false;records.Add(Clone(record));return true;}}
public class Logger {public void info(string name,string text){}public void error(string name,string text){}}
public class M5CorrectionOutcome {
 static string resolveReason(string fromState,bool fromObservation,string fromReason){
''' + method(outcome, 'resolveReason') + r'''}
 public static void apply(ZigZagElliotCorrectionRecord fromRecord,string fromState,bool fromHasPair,bool fromObservation,string fromReason,string fromRejectReason){
''' + method(outcome, 'apply') + r'''}
}
public class M5CorrectionRecordBuilder {
 public static void initialize(ElliotAll fromOriginal,ZigZagElliotCorrectionRecord fromRecord){
''' + initialize + r'''}
 public static void applyJudgment(ZigZagElliotCorrectionRecord fromRecord,Mtf3In3AlertResult fromResult,
   ElliotPanelComparisonData fromComparison,ElliotAll fromOriginal,ElliotAll fromSelected){
''' + judgment + r'''}
}
public class CaptureTest:MqlApi {
 bool enabled=true;long saveStart=600,lastSavedBar;int savedCount,failedCount;Store database=new Store();Logger logger=new Logger();
 const string __FUNCTION__="capture";const int TIME_DATE=1,TIME_SECONDS=2;
 static string TimeToString(long value,int flags){return value.ToString();}
 static string StringFormat(string value,params object[] args){return value;}
 static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
 static string classify(bool fromHasPair,bool fromOriginalSelected,bool fromPending,string fromRejectReason,bool fromHasSelected){
''' + method(recorder, 'classify') + '''}
 void capture(ElliotAll fromOriginal,Judgment fromJudgment,ElliotPanelComparisonData fromComparison){
''' + recording_body('capture') + r'''}
 long resolveCaptureBarTime(ElliotAll fromOriginal){''' + recording_body('resolveCaptureBarTime') + r'''}
 static void buildRecord(ElliotAll fromOriginal,Judgment fromJudgment,ElliotPanelComparisonData fromComparison,
    ZigZagElliotCorrectionRecord fromRecord){''' + recording_body('buildRecord') + r'''}
 void saveRecord(ZigZagElliotCorrectionRecord fromRecord,long fromBarTime,string fromMethod){''' + recording_body('saveRecord') + r'''}
 void recordSuccess(long fromBarTime,string fromMethod){''' + recording_body('recordSuccess') + r'''}
 void resetRecordingState(){''' + recording_body('resetRecordingState') + r'''}
 public static string Run(){var test=new CaptureTest();test.RunCases();return "PASS";}
 void RunCases(){
  var check=new ZigZagElliotCorrectionRecord();
  M5CorrectionOutcome.apply(check,"APPLIED",false,true,"old","");
  Check(check.state=="SNAPSHOT_UNAVAILABLE" && check.reason=="補正前後の表示情報を固定できませんでした。","missing observation pair");
  M5CorrectionOutcome.apply(check,"ANALYSIS_FAILED",false,true,"detail","");
  Check(check.reason=="detail","observation retains specific reason");
  M5CorrectionOutcome.apply(check,"ANALYSIS_FAILED",false,true,"","");
  Check(check.reason=="補正波動の再分析に失敗しました。","observation failure fallback");
  M5CorrectionOutcome.apply(check,"NOT_APPLICABLE",false,false,"old","reject");
  Check(check.reason=="逆方向の上位足が複数あるため、片足補正の対象外です。 / reject","judgment rejection");
  M5CorrectionOutcome.apply(check,"NOT_APPLICABLE",false,false,"","CORRECTION_LIMIT_EXCEEDED");
  Check(check.reason.Contains("3足以上"),"limit rejection");
  M5CorrectionOutcome.apply(check,"NOT_APPLICABLE",false,false,"","H4_EMA200_UNMATCHED_OR_UNAVAILABLE");
  Check(check.reason.Contains("H4 EMA200"),"EMA rejection");
  M5CorrectionOutcome.apply(check,"NOT_APPLICABLE",false,true,"old","");
  Check(check.reason=="補正対象外：逆方向の上位足が複数あります。","observation rejection");
  var original=new ElliotAll();var strategy=new Judgment{selected=new ElliotAll()};
  strategy.selected.elliotCurrent.isBuy=true;strategy.result.isJudge=true;
  var pair=new ElliotPanelComparisonData{available=true,symbolName="USDJPY",timeFrame=5,barTime=600};
  pair.original.symbolName="USDJPY";pair.corrected.symbolName="USDJPY";pair.original.headerTime="frozen";
  capture(original,strategy,pair);
  Check(savedCount==1&&!database.records[0].isAlert&&!database.records[0].isEntryEvaluated&&database.records[0].state=="APPLIED","non-alert correction saved without inventing entry evaluation");
  var applied=database.records[0];
  Check(applied.symbolName=="USDJPY"&&applied.barTime==600&&applied.analysisTime==610&&applied.isJudge,"original identity and judgment");
  Check(applied.correctionTimeFrame==16385&&applied.originalDirection==0&&applied.correctedDirection==1,"actual frame directions");
  pair.original.headerTime="changed";Check(database.records[0].original.headerTime=="frozen","storage owns snapshot");
  capture(original,strategy,pair);Check(savedCount==1,"same bar captured once");
  original.elliotCurrent.currentOhlcBarTime=300;capture(original,strategy,pair);Check(savedCount==1,"save start respected");
  original.elliotCurrent.currentOhlcBarTime=900;pair.barTime=900;database.fail=true;
  capture(original,strategy,pair);Check(failedCount==1&&lastSavedBar==600,"failed write is not acknowledged");
  database.fail=false;strategy.result.isAlert=true;strategy.result.isEntryEvaluated=true;strategy.result.entryResult="FE rejected";
  capture(original,strategy,pair);Check(savedCount==2&&database.records[1].isAlert&&!database.records[1].isEntry&&database.records[1].entryResult=="FE rejected","retry retains actual rejection");
  original.elliotCurrent.currentOhlcBarTime=1200;pair.available=false;strategy.selected=null;strategy.rejectReason="M5_CORRECTION_ANALYSIS_FAILED";
  capture(original,strategy,pair);Check(database.records[2].state=="ANALYSIS_FAILED"&&database.records[2].original.rowCount==0,"failure has no old panel");
  Check(database.records[2].originalDirection==-1&&database.records[2].correctedDirection==-1,"unavailable judgment directions remain unknown");
  Check(database.records[2].reason=="補正後の波動分析に失敗しました。 / M5_CORRECTION_ANALYSIS_FAILED","retain rejection code");
  original.elliotCurrent.currentOhlcBarTime=1500;enabled=false;capture(original,strategy,pair);Check(savedCount==3,"disabled path saves nothing");
  enabled=true;resetRecordingState();
  Check(!enabled&&lastSavedBar==0&&savedCount==0&&failedCount==0,"reset recording counters");
 }
}
''')
        self.assertIn('PASS', run_csharp(source, '[CaptureTest]::Run()'))

    def test_viewer_switch_navigation_missing_record_and_click_use_saved_values(self):
        viewer = VIEWER.read_text(encoding='utf-8-sig')
        bodies = ''
        for name, signature in [
            ('showRecord', 'public void showRecord()'),
            ('select', 'public void select(int fromIndex,bool fromNavigate)'),
            ('onChartEvent', 'public void onChartEvent(int fromId,string fromName)'),
            ('lowerBound', 'public int lowerBound(long fromTime)'),
        ]:
            body = panel.syntax(method(viewer, name))
            body = body.replace('this.database.load(this.items[fromIndex].id, this.record)', 'this.database.load(this.items[fromIndex].id, ref this.record)')
            body = re.sub(r'\bdata = (this\.record\.(?:original|corrected));', r'data = Clone(\1);', body)
            body = re.sub(r'\(int\)(this\.record\.\w+)', r'Convert.ToInt32(\1)', body)
            bodies += signature + '{' + body + '}\n'
        source = panel.ElliotPanelViewTests().panel_source() + record_fixture() + r'''
public class HistoryIndex {public long id,barTime;}
public class HistoryStore:MqlApi {
 public Dictionary<long,ZigZagElliotCorrectionRecord> rows=new Dictionary<long,ZigZagElliotCorrectionRecord>();
 public bool load(long id,ref ZigZagElliotCorrectionRecord record){if(!rows.ContainsKey(id)){record=new ZigZagElliotCorrectionRecord();return false;}record=Clone(rows[id]);return true;}
}
public class HistoryLogger {public void error(string name,string text){}}
public class HistoryYear {public int selectedYear=2027;}
public class HistoryView:MqlApi {
 public DrawElliotPanel panel=new DrawElliotPanel(0,"HistoryPanel-");public HistoryStore database=new HistoryStore();
 public HistoryIndex[] items=new[]{new HistoryIndex{id=1,barTime=300},new HistoryIndex{id=2,barTime=600},new HistoryIndex{id=3,barTime=900}};
 public ZigZagElliotCorrectionRecord record=new ZigZagElliotCorrectionRecord();public int selected=-1;public bool corrected=true,recordReady;
 public string prefix="History-",symbolName="USDJPY",message="";long selectedRun=7,chartId=0;readonly HistoryYear yearState=new HistoryYear();public bool initialized=true,chartDirty,navigationPending;public int navigationAttempts;
 const string __FUNCTION__="history";const int TIME_DATE=1,TIME_SECONDS=2;public const int CHARTEVENT_CHART_CHANGE=2,CHARTEVENT_OBJECT_CLICK=1;
 HistoryLogger logger=new HistoryLogger();static string TimeToString(long value,int flags){return value.ToString();}
 void navigate(){navigationPending=false;}void drawControls(){}bool reload(){return true;}
 const int ELLIOT_PANEL_ACTION_NONE=DrawElliotPanel.ELLIOT_PANEL_ACTION_NONE,ELLIOT_PANEL_ACTION_PREVIOUS=DrawElliotPanel.ELLIOT_PANEL_ACTION_PREVIOUS,ELLIOT_PANEL_ACTION_NEXT=DrawElliotPanel.ELLIOT_PANEL_ACTION_NEXT,ELLIOT_PANEL_ACTION_ALTERNATE=DrawElliotPanel.ELLIOT_PANEL_ACTION_ALTERNATE;
''' + bodies + '}' + panel.PANEL_SETUP + r'''
 public static string Run(){
  Width=1800;Height=1200;var history=new HistoryView();ActivePanel=history.panel;
  var applied=new ZigZagElliotCorrectionRecord{state="APPLIED",symbolName="USDJPY",id=1,analysisTime=310,barTime=300,original=Data("USDJPY",true),corrected=Data("USDJPY",true),reason="H1 SELL → BUY"};
  applied.original.frames[4].row.mainWave="1";applied.corrected.frames[4].row.mainWave="5";
  applied.original.h1RangeRemainingText="あと30.0p";applied.corrected.h1RangeRemainingText="超過10.0p";
  history.database.rows[1]=applied;history.database.rows[2]=new ZigZagElliotCorrectionRecord{state="NONE",symbolName="USDJPY",id=2,barTime=600,analysisTime=610,reason="今回は補正なし"};
  history.select(0,false);Check(Text("Panel-StatisticsRemaining3")=="超過10.0p","selected record starts corrected");
  Check(history.record.corrected.alternateLabel=="","view does not mutate stored snapshot");
  history.onChartEvent(1,history.panel.getObjectPrefix()+"Live");Check(Text("Panel-StatisticsRemaining3")=="あと30.0p","alternate shows saved original");
  history.onChartEvent(1,history.panel.getObjectPrefix()+"Next");Check(history.selected==1&&Text("Panel-Empty").Contains("補正なし"),"next shows status-only without old table");
  Check(!Objects.ContainsKey(PanelName("Live")),"no comparison button for status-only");
  history.onChartEvent(1,history.panel.getObjectPrefix()+"Next");Check(history.selected==2&&!history.recordReady&&Text("Panel-Empty").Contains("復元できません"),"missing record clears old data");
  history.onChartEvent(1,"History-Marker-0");Check(history.selected==0&&history.recordReady&&history.corrected,"marker recovers valid saved record");
  Check(history.lowerBound(300)==0&&history.lowerBound(301)==1&&history.lowerBound(901)==3,"chronological search boundaries");
  history.onChartEvent(1,history.panel.getObjectPrefix()+"Close");Check(!history.panel.isVisible(),"close panel");
  history.onChartEvent(1,"History-Marker-0");Check(history.panel.isVisible(),"marker reopens panel");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', panel.run_panel_csharp(source, '[PanelFixture]::Run()'))

    def test_capture_is_before_alert_return_and_never_reanalyzes(self):
        source = (BASE/'Indicator/ZigZagElliot/Alert/Mtf3In3AlertController.mqh').read_text(encoding='utf-8-sig')
        execute = method(source.replace('ZigZagElliotAlertExecutionResult executeWithResult(', 'void executeWithResult('), 'executeWithResult')
        comparison = method(source, 'captureCorrection')
        self.assertEqual(execute.count('this.captureCorrection('), 1)
        self.assertLess(execute.index('this.captureCorrection('), execute.index('this.databaseSession.isSaveAllowed('))
        self.assertLess(execute.index('this.captureCorrection('), execute.index('if (!judgment.result.isAlert)'))
        self.assertEqual(comparison.count('this.correctionRecorder.capture('), 1)
        self.assertLess(comparison.index('this.comparisonState.build('), comparison.index('this.correctionRecorder.capture('))
        self.assertNotIn('.analyze(', comparison)
        self.assertEqual(execute.count('this.evaluateSignal('), 1)
        self.assertEqual(source.count('fromJudgment.analyzeAndCapture(this.expertAdvisorMtf3In3,'), 1)
        recorder = RECORDER.read_text(encoding='utf-8-sig')
        capture = method(recorder, 'capture')
        self.assertNotIn('.analyze(', capture)
        self.assertNotIn('signalCount', capture)
        self.assertNotIn('isAlert = true', capture)
        initialize = method(recorder, 'initialize')
        self.assertIn('!Util::isStrategyTester()', initialize)
        self.assertIn('MQL_OPTIMIZATION', initialize)
        self.assertIn('fromMarket.timeFrame != PERIOD_M5', initialize)
        source = 'using System; public class StatusTest { public static string classify(bool fromHasPair,bool fromOriginalSelected,bool fromPending,string fromRejectReason,bool fromHasSelected){' + method(recorder, 'classify') + r'''}
 public static string Run(){
 if(classify(true,false,false,"",true)!="APPLIED" || classify(false,true,false,"",true)!="NONE"
 || classify(false,false,false,"M5_CORRECTION_NOT_APPLICABLE",false)!="NOT_APPLICABLE"
 || classify(false,false,false,"CORRECTION_LIMIT_EXCEEDED",false)!="NOT_APPLICABLE"
 || classify(false,false,false,"H1_EMA200_UNMATCHED_OR_UNAVAILABLE",false)!="NOT_APPLICABLE"
 || classify(false,false,false,"H4_EMA200_UNMATCHED_OR_UNAVAILABLE",false)!="NOT_APPLICABLE"
 || classify(false,false,false,"M5_CORRECTION_ANALYSIS_FAILED",false)!="ANALYSIS_FAILED"
 || classify(false,false,true,"",false)!="ANALYSIS_FAILED"
 || classify(false,false,false,"M5_JUDGMENT_INPUT_INVALID",false)!="INPUT_INVALID"
 || classify(false,false,false,"",true)!="SNAPSHOT_UNAVAILABLE")throw new Exception("state classification");
 return "PASS";
 }}'''
        self.assertIn('PASS', run_csharp(source, '[StatusTest]::Run()'))


if __name__ == '__main__':
    unittest.main()
