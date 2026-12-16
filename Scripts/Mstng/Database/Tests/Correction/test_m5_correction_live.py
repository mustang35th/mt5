"""Verify LIVE/TESTER database selection and correction V1/V2 SQL compatibility."""
import json
import re
import shutil
import sqlite3
import subprocess
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common import test_correction_history as history
from Common.test_m5_observation_history_reader import ROOT, method
from Observation.Persistence.test_observation_writer_contract import body


class CorrectionLiveTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'), 'Node.js required')
    def test_production_path_selection_rejects_aliases_and_invalid_paths(self):
        source=(ROOT/'Include/Mstng/Indicator/ZigZagElliot/Correction/M5ObservationCorrectionSettings.mqh').read_text(encoding='utf-8-sig')
        methods={name:body(source,signature) for name,signature in (
            ('normalize','static string normalize('),('isSeparate','static bool isSeparate('),
            ('selectDatabase','static bool selectDatabase('))}
        for name,text in methods.items():
            text=text.replace('string parts[];', 'let parts;')
            text=re.sub(r'int count = StringSplit\(file, .*?, parts\);',
                        "parts=file.split(String.fromCharCode(92)); let count=parts.length;",text)
            text=re.sub(r'\b(?:string|int|bool) (\w+) =',r'let \1 =',text)
            text=re.sub(r'StringTrimLeft\((\w+)\);',r'\1=\1.trimStart();',text)
            text=re.sub(r'StringTrimRight\((\w+)\);',r'\1=\1.trimEnd();',text)
            text=re.sub(r'StringToLower\((\w+)\);',r'\1=\1.toLowerCase();',text)
            text=text.replace('StringReplace(file, "/", "\\\\");','file=file.replaceAll("/",String.fromCharCode(92));')
            methods[name]=text
        harness=r'''
const code=JSON.parse(require('fs').readFileSync(0,'utf8'));
globalThis.StringFind=(text,part)=>text.indexOf(part);
globalThis.StringLen=text=>text.length;
globalThis.StringSubstr=(text,start)=>text.substring(start);
globalThis.normalize=new Function('fromFile',code.normalize);
globalThis.isSeparate=new Function('fromFirst','fromSecond',code.isSeparate);
globalThis.fromSelected='';
const select=new Function('fromObservation','fromLive','fromTester','fromTesterMode',code.selectDatabase);
const check=(ok,message)=>{if(!ok)throw new Error(message);};
check(select('obs.sqlite','live.sqlite','test.sqlite',false)&&fromSelected==='live.sqlite','LIVE');
check(select('obs.sqlite','live.sqlite','test.sqlite',true)&&fromSelected==='test.sqlite','TESTER');
for(const pair of [['obs.sqlite','OBS.SQLITE','test.sqlite'],['obs.sqlite','x/./same.sqlite','x\\same.sqlite'],
 ['obs.sqlite','live.sqlite','./obs.sqlite'],['obs.sqlite','','test.sqlite'],
 ['obs.sqlite','../live.sqlite','test.sqlite'],['obs.sqlite','C:/live.sqlite','test.sqlite'],
 ['obs.sqlite','/live.sqlite','test.sqlite'],['obs.sqlite','live.sqlite.','test.sqlite']]) {
 check(!select(...pair,false)&&fromSelected==='','invalid aliases/paths');
}
console.log('PASS');
'''
        result=subprocess.run([shutil.which('node'),'-e',harness],input=json.dumps(methods),
            text=True,encoding='utf-8',capture_output=True,check=True,timeout=10)
        self.assertIn('PASS',result.stdout)

    def test_live_and_tester_roundtrip_and_mode_guard(self):
        fixture=history.CorrectionHistoryTests()
        source=history.DATABASE.read_text(encoding='utf-8-sig')
        guard=history.sql_prepare(method(source,'isSourceModeCompatible'),'SELECT COUNT(*) FROM elliot_correction_runs ')
        link_query=history.sql_prepare(method(source,'loadObservation'),'SELECT o.id FROM ')
        for mode in ('LIVE','TESTER'):
            with self.subTest(mode=mode):
                db=fixture.create_db()
                try:
                    db.execute(history.sql_variable(method(source,'openWriter'),'links'))
                    run=fixture.add_run(db,'run',mode=mode)
                    identifier=fixture.add_record(db,run,entry_result='OBSERVATION_ONLY')
                    self.assertEqual(db.execute('SELECT schema_version,source_mode FROM elliot_correction_runs').fetchall(),[(2,mode)])
                    self.assertEqual(db.execute(guard,(mode,)).fetchone()[0],0)
                    self.assertEqual(db.execute(guard,('LIVE' if mode=='TESTER' else 'TESTER',)).fetchone()[0],1)
                    self.assertEqual([row[0] for row in db.execute(fixture.index_sql,('USDJPY',0,0,0,1,0))],[identifier])
                    self.assertEqual([row[0] for row in db.execute(fixture.index_sql,('USDJPY',0,0,0,1,2))],[identifier])
                    self.assertEqual(db.execute(fixture.index_sql,('USDJPY',0,0,0,1,1)).fetchall(),[])
                    db.execute('INSERT INTO elliot_correction_observation_links VALUES (?,?,?,?,?,?,?,?,?)',
                        (identifier,'obs.sqlite',1,'obs-run',8,9,'hash',10,20))
                    args=('obs.sqlite',1,'obs-run',8,9,'hash','USDJPY',300,mode)
                    self.assertEqual(db.execute(link_query,args).fetchall(),[(identifier,)])
                    wrong_mode='LIVE' if mode=='TESTER' else 'TESTER'
                    self.assertEqual(db.execute(link_query,args[:-1]+(wrong_mode,)).fetchall(),[])
                    db.execute('UPDATE elliot_correction_runs SET schema_version=1')
                    expected=[(identifier,)] if mode=='TESTER' else []
                    self.assertEqual(db.execute(link_query,args).fetchall(),expected)
                    if mode=='TESTER':
                        self.assertEqual(len(db.execute(fixture.index_sql,('USDJPY',0,0,0,1,0)).fetchall()),1)
                    db.execute('UPDATE elliot_correction_runs SET schema_version=99')
                    self.assertEqual(db.execute(link_query,args).fetchall(),[])
                    self.assertEqual(db.execute(guard,(mode,)).fetchone()[0],1)
                finally:
                    db.close()

    def test_old_tester_constraint_accepts_new_tester_run_without_migration(self):
        fixture=history.CorrectionHistoryTests()
        temporary=fixture.create_db();temporary.close()
        source=history.DATABASE.read_text(encoding='utf-8-sig')
        ddl=history.sql_variable(method(source,'openWriter'),'runs')
        legacy=ddl.replace("CHECK(source_mode IN ('LIVE','TESTER'))","CHECK(source_mode='TESTER')")
        db=sqlite3.connect(':memory:')
        try:
            db.execute(legacy)
            first=fixture.add_run(db,'old')
            db.execute('UPDATE elliot_correction_runs SET schema_version=1 WHERE id=?',(first,))
            before=db.execute('SELECT * FROM elliot_correction_runs WHERE id=?',(first,)).fetchone()
            fixture.add_run(db,'new')
            self.assertEqual(db.execute('SELECT * FROM elliot_correction_runs WHERE id=?',(first,)).fetchone(),before)
            with self.assertRaises(sqlite3.IntegrityError):
                fixture.add_run(db,'invalid-live',mode='LIVE')
            self.assertEqual(db.execute('SELECT sql FROM sqlite_master WHERE name=?',('elliot_correction_runs',)).fetchone()[0],legacy.replace('IF NOT EXISTS ',''))
        finally:
            db.close()


if __name__=='__main__':
    unittest.main()
