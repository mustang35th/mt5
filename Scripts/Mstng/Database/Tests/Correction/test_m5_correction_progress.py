"""Execute production correction progress formatting, reset and log throttling."""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Observation.Persistence.test_observation_writer_contract import body, CONTROLLER

ROOT = Path(__file__).resolve().parents[5]
STATUS = ROOT / 'Include/Mstng/Indicator/ZigZagElliot/Correction/M5ObservationCorrectionStatus.mqh'
DRAW = ROOT / 'Include/Mstng/Draw/Observation/DrawH1ElliotObservationAllStatus.mqh'


@unittest.skipUnless(shutil.which('node'), 'Node.js required')
class CorrectionProgressTest(unittest.TestCase):
    def test_display_recovery_reset_and_logging(self):
        status = STATUS.read_text(encoding='utf-8-sig')
        controller = CONTROLLER.read_text(encoding='utf-8-sig')
        draw = DRAW.read_text(encoding='utf-8-sig')
        methods = {name:body(status, signature) for name,signature in (
            ('reset','void reset()'),('getStateText','string getStateText()'),
            ('getSummaryText','string getSummaryText('),('getLogText','string getLogText()'))}
        methods['logCorrectionProgress'] = re.sub(r'\b(?:datetime|string|long) (\w+) =',r'let \1 =',
            body(controller,'void logCorrectionProgress()')).replace('(long)','')
        methods['getSummaryColor'] = body(draw,'color getSummaryColor(')
        harness = r'''
const methods=JSON.parse(require('fs').readFileSync(0,'utf8'));
const check=(value,message)=>{if(!value)throw new Error(message);};
globalThis.StringFormat=(format,...values)=>{let i=0;return format.replace(/%[ds]/g,()=>String(values[i++]));};
globalThis.__FUNCTION__='test';let time=100;globalThis.TimeCurrent=()=>time;
const progress={};
for(const name of ['reset','getStateText','getSummaryText','getLogText'])
 progress[name]=new Function(...(name==='getSummaryText'?['fromRow']:[]),methods[name]);
progress.reset();check(progress.getStateText()==='OFF','disabled');
check(progress.getSummaryText(0)==='補正収集 OFF','disabled display');
progress.enabled=true;progress.capacity=672;progress.queued=2;progress.saveFailures=3;
progress.waitReason='補正DB再試行待ち';
check(progress.getSummaryText(0).includes('待ち 2/672')&&progress.getSummaryText(0).includes('保存失敗 3回'),'counters');
check(progress.getSummaryText(1).includes('補正DB再試行待ち'),'current wait');
let logs=[];
const runner={initialized:true,status:{correction:progress},database:{databaseRun:{sourceMode:'LIVE'}},
 lastCorrectionProgressText:'',lastCorrectionProgressTime:0,logger:{info:(...args)=>logs.push(args)},
 logCorrectionProgress:new Function(methods.logCorrectionProgress)};
runner.logCorrectionProgress();runner.logCorrectionProgress();check(logs.length===1,'unchanged suppressed');
progress.queued=0;progress.saved=2;progress.waitReason='';runner.logCorrectionProgress();
check(logs.length===2&&progress.getStateText()==='待ちなし','recovery');
check(progress.saveFailures===3,'cumulative failures retained');
const colors={captureQualityVisible:true,mutedColor:1,errorColor:2,databaseColor:3,okColor:4,
 normalColor:5,gapColor:6,waitColor:7,getSummaryColor:new Function('fromStatus','fromRowIndex',methods.getSummaryColor)};
check(colors.getSummaryColor({correction:progress},6)===4,'past failure not current failure');
progress.queued=1;check(colors.getSummaryColor({correction:progress},6)===3,'pending orange');
progress.dropped=1;check(colors.getSummaryColor({correction:progress},7)===2,'loss remains red');
runner.logCorrectionProgress();const count=logs.length;time+=3600;runner.logCorrectionProgress();
check(logs.length===count+1,'heartbeat');
progress.enabled=false;runner.logCorrectionProgress();check(logs.length===count+1,'disabled logging suppressed');
check(colors.getSummaryColor({correction:progress},6)===1,'off muted');
colors.captureQualityVisible=false;check(colors.getSummaryColor({correction:progress},6)===5,'H1 unchanged');
progress.reset();check(progress.saved===0&&progress.saveFailures===0&&progress.dropped===0,'restart reset');
console.log('PASS');
'''
        result=subprocess.run([shutil.which('node'),'-e',harness],input=json.dumps(methods),
            text=True,encoding='utf-8',capture_output=True,check=True,timeout=10)
        self.assertIn('PASS',result.stdout)


if __name__ == '__main__':
    unittest.main()
