"""Execute the production M5 capture body with controlled bar transitions.

Analysis, panel builders and MT5 clock APIs are doubles. These tests verify
capture control flow and real SQLite statements, not native LIVE scheduling.
"""
import json
import re
import shutil
import subprocess
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common import test_correction_history as history
from Common.test_m5_observation_history_reader import resolve_result_codes
from Observation.Persistence.test_observation_writer_contract import ROOT, read_writer_source, body, execute_drain


CAPTURE = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Correction/M5ObservationCorrectionCapture.mqh'


def capture_scenarios(scenarios):
    source = body(CAPTURE.read_text(encoding='utf-8-sig'), 'M5ObservationCorrectionItem *capture(')
    correction = (ROOT / 'Include/Mstng/ExpertAdvisor/Entry/M5DirectionCorrection.mqh').read_text(encoding='utf-8-sig')
    # Model the owner's pointer reference with the collector property.
    required = body(correction, 'static bool analyzeRequired(').replace('fromCorrected', 'this.corrected')
    required = required.replace('analyze(fromOriginal,', 'M5DirectionCorrection.analyze(fromOriginal,')
    resources = (ROOT / 'Include/Mstng/ExpertAdvisor/Entry/ElliotCorrectionResources.mqh').read_text(encoding='utf-8-sig')
    release = body(correction, 'static void release(').replace(
        'ElliotCorrectionResources::release(fromCorrected);', body(resources, 'static void release(')
    ).replace('fromCorrected', 'this.corrected')
    required = required.replace('release(this.corrected);', release.replace('delete this.corrected;', ''))
    source = source.replace('M5DirectionCorrection::analyzeRequired(', 'analyzeRequired.call(this,')
    source = ('function analyzeRequired(fromOriginal,fromMarket,unused,fromResult,fromObservation){'
              + required + '}\n' + source)
    builder = CAPTURE.with_name('M5CorrectionRecordBuilder.mqh').read_text(encoding='utf-8-sig')
    parents = body(builder, 'static void completeObservationParents(').replace('(ENUM_TIMEFRAMES)', '')
    parents = re.sub(r'\b(?:int |Elliot \*|Wave \*)(\w+) =', r'let \1 =', parents)
    source = 'function completeObservationParents(fromAnalysis,fromPanel){' + parents + '}\n' + source
    source = ('const M5CorrectionRecordBuilder={completeObservationParents,initialize(fromOriginal,fromRecord){'
              + body(builder, 'static void initialize(') + '},applyObservation(fromRecord,fromResult){'
              + body(builder, 'static void applyObservation(')
              + '},freezeDouble(fromRecord,fromDouble,fromResult,fromLowerDirection){'
              + body(builder, 'static void freezeDouble(') + '}};\n' + source)
    reasons = (ROOT / 'Include/Mstng/Common/ElliotCorrectionReason.mqh').read_text(encoding='utf-8-sig')
    source = ('const ElliotCorrectionReason={emaLabel(fromReason){'
              + body(reasons, 'static string emaLabel(') + '}};\n' + source)
    outcome = CAPTURE.with_name('M5CorrectionOutcome.mqh').read_text(encoding='utf-8-sig')
    source = ('function resolveReason(fromState,fromObservation,fromReason){'
              + body(outcome, 'static string resolveReason(') + '}\n'
              + 'const M5CorrectionOutcome={apply(fromRecord,fromState,fromHasPair,fromObservation,fromReason,fromRejectReason){'
              + body(outcome, 'static void apply(') + '}};\n' + source)
    pair = (ROOT / 'Include/Mstng/Draw/Panel/ElliotPanelPairBuilder.mqh').read_text(encoding='utf-8-sig')
    source = ('const ElliotPanelPairBuilder={build(fromOriginal,fromCorrected,fromStrength,fromStrengthEnabled,'
              'fromWeightLabel,fromConversion,fromOriginalData,fromCorrectedData){'
              + body(pair, 'static bool build(') + '}};\n' + source)
    source = source.replace('::', '.').replace('(int)', '').replace('(long)', '')
    source = re.sub(r'ZigZagElliotCorrectionPanelCodec.encode\(fromRecord\.(\w+), fromDouble\.(\w+)\)',
                    r'encode(fromRecord.\1,fromDouble,"\2")', source)
    source = re.sub(r'\b(?:ulong|bool|string|M5ObservationCorrectionItem)\s+\*?(\w+)\s*=', r'let \1 =', source)
    for kind in ('M5DirectionCorrectionResult', 'CurrencyStrengthExecutionInfo', 'JpyPipConversion'):
        source = re.sub(r'\b' + kind + r' (\w+);', r'let \1 = new ' + kind + '();', source)
    source = resolve_result_codes(source)
    harness = r'''
const input=JSON.parse(require('fs').readFileSync(0,'utf8'));
globalThis.NULL=null;globalThis.PERIOD_M5=5;globalThis.PERIOD_CURRENT=0;
class Panel {constructor(){this.clear();}clear(){this.rowCount=0;this.symbolName='';this.barTime=0;this.frames=[];}}
globalThis.StringLen=value=>value.length;
globalThis.ElliotPanelParentAdapter={fillAt(wave,index,row,allow){
 if(index!==7||!allow)throw new Error('wrong endpoint');
 row.hasParentWave=true;row.parentWaveIndex=3;
}};
globalThis.M5ObservationCorrectionItem=class {
 constructor(){this.record={original:new Panel(),corrected:new Panel()};this.doubleCorrection={state:null,originalPanel:null,correctedPanel:null};}
};
globalThis.M5DirectionCorrectionResult=class {};
globalThis.CurrencyStrengthExecutionInfo=class {reset(){}};
globalThis.JpyPipConversion=class {};
globalThis.ElliotAll=class {constructor(market){this.marketContext=market;}
 getElliot(frame){
  if(frame!==16385)throw new Error('unexpected parent lookup');
  return {getLatestWave(){return {zigZagPointList:{Total(){return 8;}}};}};
 }
 getCorrectionFailureReason(){return scenario.failureReason||'';}};
globalThis.ZeroMemory=record=>{record.original.clear();record.corrected.clear();};
globalThis.TimeUtil={convertTimeFrameToString:frame=>frame===16388?'H4':'H1'};
globalThis.encode=(panel,data,key)=>{data[key]=JSON.stringify(panel);return scenario.encodeFails!==key;};
let scenario,bar,clock,buildCalls,analyzeCalls;
globalThis.GetTickCount64=()=>{clock+=10;return clock;};
globalThis.iTime=(symbol,frame,shift)=>{
 if(symbol!=='USDJPY'||frame!==5||shift!==0)throw new Error('wrong boundary reference');
 return bar;
};
globalThis.M5DirectionCorrection={
 resolve(original,market,policy,requireD1,result,observeDouble){
  if(!observeDouble)throw new Error('double observation disabled');
  Object.assign(result,{state:scenario.state,reason:'',timeFrame:0,secondTimeFrame:0,originalDirection:-1,correctedDirection:-1});
  if(scenario.state==='REQUIRED'){
   Object.assign(result,{timeFrame:16385,originalDirection:0,correctedDirection:1});
   if(scenario.double)Object.assign(result,{timeFrame:16388,secondTimeFrame:16385});
  }else if(scenario.state==='INPUT_INVALID'){
   result.reason='M5_JUDGMENT_INPUT_INVALID';
  }
  if(scenario.stage==='resolve')bar=scenario.nextBar;
 },
 analyze(original,corrected,result){
  analyzeCalls++;corrected.barTime=bar;result.analysis=corrected;
  result.state=scenario.analysisFails?'ANALYSIS_FAILED':'APPLIED';
  if(scenario.stage==='analysis')bar=scenario.nextBar;
  return !scenario.analysisFails;
 }
};
globalThis.JpyPipConversionCapture={capture(){if(scenario.stage==='conversion')bar=scenario.nextBar;}};
globalThis.ElliotPanelLiveAdapter={build(analysis,strength,valid,label,panel){
 if(valid||label!=='未取得')throw new Error('observation must not use live strength');
 buildCalls++;panel.rowCount=7;panel.symbolName='USDJPY';
 panel.frames=[49153,32769,16408,16388,16385,15,5].map(timeFrame=>({timeFrame,
  row:{hasParentWave:timeFrame===15,isAdded:timeFrame===5?0:1,subWave:timeFrame<=16385?'v':''}}));
 panel.barTime=analysis.elliotCurrent?analysis.elliotCurrent.currentOhlcBarTime:analysis.barTime;
 if(scenario.stage==='panel'+buildCalls)bar=scenario.nextBar;
 return scenario.buildFails!==buildCalls;
}};
globalThis.ElliotPanelJpyAdapter={apply(){if(scenario.stage==='apply')bar=scenario.nextBar;}};
const collector={enabled:true,corrected:null,
 capture:new Function('fromOriginal','fromAnalysisMs',input.source)};
const outputs=[];
for(scenario of input.scenarios){
 const targetBar=scenario.targetBar===undefined?300:scenario.targetBar;
 bar=scenario.startBar===undefined?targetBar:scenario.startBar;clock=0;buildCalls=0;analyzeCalls=0;
 const original={marketContext:{symbolName:'USDJPY'},isAnalysisSucceeded:true,
   elliotCurrent:{currentOhlcBarTime:targetBar},tradeTimeInfo:{serverTime:targetBar+1},
   getElliot(frame){if(frame!==16385)throw new Error('wrong second target');return {isBuy:0};}};
 const before=JSON.stringify(original);
 const item=collector.capture(original,25);
 outputs.push({item,buildCalls,analyzeCalls,unchanged:before===JSON.stringify(original)});
}
process.stdout.write(JSON.stringify(outputs));
'''
    result = subprocess.run([shutil.which('node'), '-e', harness],
                            input=json.dumps({'source': source, 'scenarios': scenarios}),
                            text=True, encoding='utf-8', capture_output=True, timeout=10, check=True)
    return json.loads(result.stdout)


@unittest.skipUnless(shutil.which('node'), 'Node.js required')
class CorrectionBoundaryTests(unittest.TestCase):
    def test_only_missing_added_subwave_in_both_corrected_panels_is_completed_before_encoding(self):
        single, double = capture_scenarios([dict(state='REQUIRED', double=flag) for flag in (False, True)])
        trial = double['item']['doubleCorrection']
        original = json.loads(trial['originalPanel'])['frames']
        corrected = json.loads(trial['correctedPanel'])['frames']
        self.assertEqual(single['item']['record']['corrected']['frames'], corrected)
        self.assertEqual(single['item']['record']['original']['frames'], original)
        self.assertFalse(original[4]['row']['hasParentWave'])
        self.assertEqual([i for i in range(7) if original[i] != corrected[i]], [4])
        self.assertTrue(corrected[4]['row']['hasParentWave'])
        self.assertEqual(corrected[4]['row']['parentWaveIndex'], 3)

    def test_only_two_reversed_frames_forward_the_frozen_trial(self):
        cases = [{'state': 'REQUIRED'}, {'state': 'REQUIRED', 'double': True},
                 {'state': 'NONE'}, {'state': 'NOT_APPLICABLE'},
                 {'state': 'REQUIRED', 'double': True, 'analysisFails': True}]
        results = capture_scenarios(cases)
        self.assertEqual([r['item']['hasDoubleCorrection'] for r in results],
                         [False, True, False, False, True])

        save = body(CAPTURE.read_text(encoding='utf-8-sig'), 'bool save(')
        branch = save[save.index('ZigZagElliotDoubleCorrectionRecord *trial'):save.index('ulong started')]
        branch = branch.replace('ZigZagElliotDoubleCorrectionRecord *trial', 'let trial')
        storage = body(history.DATABASE.read_text(encoding='utf-8-sig'), 'bool saveObservation(')
        dispatch = storage[storage.index('bool success = this.save('):storage.index('int request = INVALID_HANDLE')]
        dispatch = resolve_result_codes(dispatch).replace('bool success', 'let success')
        program = ('''
const NULL=null,GetPointer=value=>value,StringLen=value=>value?.length??0;
const db={
 save(){return true;},
 failSave(stage){throw new Error(stage);},
 saveDoubleObservation(handle,trial){this.inserted=trial;return true;},
 store(fromRecord,fromDouble){
  this.inserted=null;
  const handle=1,fromCorrectionMs=10;
''' + dispatch + '''
  if(!success)throw new Error('Unexpected rollback');
  return this.inserted;
 }
};
function select(fromItem){
''' + branch + '''
 return db.store(fromItem.record,trial);
}
const items=JSON.parse(require("fs").readFileSync(0,"utf8"));
process.stdout.write(JSON.stringify(items.map(select)));
''')
        items = [r['item'] for r in results]
        self.assertIsNone(items[0]['doubleCorrection']['state'])
        self.assertEqual(items[0]['record']['state'], 'APPLIED')
        self.assertIn('fromItem.correctionMs, trial)', save)
        self.assertEqual(items[4]['doubleCorrection']['originalPanel'], '')
        self.assertEqual(items[4]['doubleCorrection']['correctedPanel'], '')
        result = subprocess.run([shutil.which('node'), '-e', program], input=json.dumps(items),
                                text=True, encoding='utf-8', capture_output=True, timeout=10, check=True)
        self.assertEqual(json.loads(result.stdout),
                         [None, items[1]['doubleCorrection'], None, None, items[4]['doubleCorrection']])

    def test_double_result_is_separate_and_boundary_or_failure_drops_both_panels(self):
        cases = [{}, {'stage': 'panel2', 'nextBar': 600}, {'analysisFails': True, 'failureReason': 'H4 failed'},
                 {'buildFails': 1}, {'encodeFails': 'correctedPanel'}]
        results = capture_scenarios([dict(case, state='REQUIRED', double=True) for case in cases])
        for result, state in zip(results, ['APPLIED', 'ANALYSIS_FAILED', 'ANALYSIS_FAILED',
                                           'SNAPSHOT_UNAVAILABLE', 'SNAPSHOT_UNAVAILABLE']):
            record = result['item']['record']
            self.assertTrue(result['unchanged'])
            self.assertEqual(result['analyzeCalls'], 1)
            self.assertEqual((record['state'], record['entryResult'], record['correctionTimeFrame']),
                             ('NOT_APPLICABLE', 'OBSERVATION_ONLY', 0))
            self.assertEqual((record['original']['rowCount'], record['corrected']['rowCount']), (0, 0))
            trial = result['item']['doubleCorrection']
            self.assertEqual((trial['upperTimeFrame'], trial['lowerTimeFrame']), (16388, 16385))
            self.assertEqual((trial['upperDirection'], trial['lowerDirection'], trial['correctedDirection']), (0, 0, 1))
            self.assertEqual(trial['state'], state)
            for key in ('originalPanel', 'correctedPanel'):
                if state == 'APPLIED':
                    self.assertEqual(json.loads(trial[key])['rowCount'], 7)
                else:
                    self.assertEqual(trial[key], '')
        self.assertIn('M5境界', results[1]['item']['doubleCorrection']['reason'])
        self.assertIn('H4 failed', results[2]['item']['doubleCorrection']['reason'])

    def assert_boundary_failure(self, result):
        record = result['item']['record']
        self.assertTrue(result['unchanged'])
        self.assertEqual(record['state'], 'ANALYSIS_FAILED')
        self.assertIn('M5境界', record['reason'])
        self.assertEqual((record['barTime'], record['analysisTime']), (300, 301))
        self.assertEqual(record['entryResult'], 'OBSERVATION_ONLY')
        for key in ('original', 'corrected'):
            self.assertEqual(record[key]['rowCount'], 0)
            self.assertEqual(record[key]['barTime'], 0)
        self.assertEqual(result['item']['analysisMs'], 25)
        self.assertGreaterEqual(result['item']['correctionMs'], 0)

    def test_crossing_during_each_capture_stage_clears_both_panels(self):
        stages = ('resolve', 'analysis', 'conversion', 'panel1', 'panel2', 'apply')
        results = capture_scenarios([{'state': 'REQUIRED', 'stage': stage, 'nextBar': 600}
                                     for stage in stages])
        for stage, result in zip(stages, results):
            with self.subTest(stage=stage):
                self.assert_boundary_failure(result)

    def test_unavailable_backward_and_already_changed_bar_are_rejected(self):
        scenarios = [{'state': 'REQUIRED', 'stage': 'analysis', 'nextBar': bar} for bar in (0, 299, 900)]
        scenarios.append({'state': 'REQUIRED', 'startBar': 600})
        for result in capture_scenarios(scenarios):
            self.assert_boundary_failure(result)

    def test_same_bar_preserves_states_and_next_capture_recovers(self):
        scenarios = [
            {'state': 'REQUIRED', 'stage': 'panel2', 'nextBar': 600},
            {'state': 'REQUIRED', 'targetBar': 600},
            {'state': 'NONE'},
            {'state': 'NOT_APPLICABLE'},
            {'state': 'INPUT_INVALID'},
            {'state': 'REQUIRED', 'analysisFails': True},
            {'state': 'REQUIRED', 'buildFails': 2},
            {'state': 'REQUIRED', 'buildFails': 1},
        ]
        results = capture_scenarios(scenarios)
        self.assert_boundary_failure(results[0])
        expected = ('APPLIED', 'NONE', 'NOT_APPLICABLE', 'INPUT_INVALID', 'ANALYSIS_FAILED', 'SNAPSHOT_UNAVAILABLE', 'SNAPSHOT_UNAVAILABLE')
        for result, state in zip(results[1:], expected):
            with self.subTest(state=state):
                record = result['item']['record']
                self.assertEqual(record['state'], state)
                self.assertEqual(record['entryResult'], 'OBSERVATION_ONLY')
                directions = (0, -1, -1)
                if result['analyzeCalls']:
                    directions = (16385, 0, 1)
                self.assertEqual((record['correctionTimeFrame'], record['originalDirection'], record['correctedDirection']),
                                 directions)
                self.assertTrue(result['unchanged'])
                self.assertNotIn('M5境界', record['reason'])
                self.assertEqual(record['original']['rowCount'], 7 if state == 'APPLIED' else 0)
                self.assertEqual(record['corrected']['rowCount'], 7 if state == 'APPLIED' else 0)
        self.assertEqual([result['item']['record']['reason'] for result in results[1:]], [
            'H1 の分析方向をM5へ補正（観測専用）', '補正なし：対象上位足はM5と同方向です。',
            '補正対象外：逆方向の上位足が複数あります。', 'M5_JUDGMENT_INPUT_INVALID',
            '補正波動の再分析に失敗しました。', '補正前後の表示情報を固定できませんでした。', '補正前後の表示情報を固定できませんでした。',
        ])
        self.assertEqual(results[-1]['buildCalls'], 1)
        self.assertEqual(results[2]['analyzeCalls'], 0)
        self.assertEqual(results[3]['analyzeCalls'], 0)
        self.assertEqual(results[1]['item']['record']['barTime'], 600)
        self.assertEqual(results[1]['item']['record']['corrected']['barTime'], 600)

    def test_failure_reason_is_captured_before_release_and_boundary_takes_priority(self):
        reason = '補正前 H1 のOHLCが変わりました。'
        failed = dict(state='REQUIRED', analysisFails=True, failureReason=reason)
        direct, changed = capture_scenarios([failed, dict(failed, stage='analysis', nextBar=600)])
        self.assertEqual(direct['item']['record']['reason'], reason)
        self.assertEqual(direct['item']['record']['state'], 'ANALYSIS_FAILED')
        self.assert_boundary_failure(changed)

    def test_no_correction_and_failed_analysis_still_check_boundary(self):
        scenarios = [{'state': state, 'stage': 'resolve', 'nextBar': 600}
                     for state in ('NONE', 'NOT_APPLICABLE', 'INPUT_INVALID')]
        scenarios.append({'state': 'REQUIRED', 'analysisFails': True, 'stage': 'analysis', 'nextBar': 600})
        for result in capture_scenarios(scenarios):
            self.assert_boundary_failure(result)

    def test_boundary_failure_sql_keeps_old_observation_link_and_no_panels(self):
        record = capture_scenarios([{'state': 'REQUIRED', 'stage': 'panel2', 'nextBar': 600}])[0]['item']['record']
        source = history.DATABASE.read_text(encoding='utf-8-sig')
        for mode in ('LIVE', 'TESTER'):
            with self.subTest(mode=mode):
                fixture = history.CorrectionHistoryTests()
                db = fixture.create_db()
                try:
                    db.execute(history.sql_variable(history.method(source, 'openWriter'), 'links'))
                    run = fixture.add_run(db, 'boundary-' + mode, mode=mode)
                    db.execute(fixture.save_sql, (run, record['symbolName'], record['barTime'], record['analysisTime'],
                               record['state'], record['reason'], record['correctionTimeFrame'],
                               record['originalDirection'], record['correctedDirection'], 0, 0, 0, 0,
                               record['entryResult'], '', ''))
                    link = history.sql_prepare(history.method(source, 'saveObservation'), 'INSERT INTO elliot_correction_observation_links ')
                    db.execute(link, ('observations.sqlite', 1, 'original-run', 45, 67, 'frozen-hash', 25, 10,
                                      run, record['symbolName'], record['barTime']))
                    db.commit()
                    saved = db.execute('SELECT bar_time,state,reason,original_panel,corrected_panel FROM elliot_correction_observations').fetchone()
                    self.assertEqual(saved, (300, 'ANALYSIS_FAILED', record['reason'], '', ''))
                    self.assertEqual(db.execute('SELECT observation_run_id,observation_id,snapshot_hash FROM elliot_correction_observation_links').fetchall(),
                                     [(45, 67, 'frozen-hash')])
                finally:
                    db.close()

    def test_queue_retry_preserves_boundary_failure_and_next_bar_observation(self):
        captured = capture_scenarios([
            {'state': 'REQUIRED', 'stage': 'panel2', 'nextBar': 600},
            {'state': 'REQUIRED', 'targetBar': 600},
        ])
        records = [item['item']['record'] for item in captured]
        result = execute_drain(read_writer_source(), is_m5=True,
                               save_results=[2452, 2452], correction_results=[False, True, True],
                               frozen_records=records, resume=True)
        self.assertEqual(result['savedCount'], 2)
        self.assertEqual(result['savedBars'], [300, 600])
        self.assertEqual(result['requestedRuns'], [2452, 2452])
        self.assertEqual(result['correctedRecords'], [records[0], records[0], records[1]])
        self.assertEqual(result['correctionProgress']['saveFailures'], 1)
        self.assertEqual(result['correctionProgress']['saved'], 2)
        self.assertEqual(result['remaining'], [])
        self.assertEqual(result['correctionRemaining'], [])


if __name__ == '__main__':
    unittest.main()
