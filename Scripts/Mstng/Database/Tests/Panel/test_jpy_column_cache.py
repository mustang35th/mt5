"""Exercise production snapshot column-cache lifecycle and optional DAO metadata input."""
import re
import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import history_read_fixture, pragma_read_fixture, ROOT, method, run_csharp, extracted_methods


class JpyColumnCacheTests(unittest.TestCase):
    def test_sqlite_schema_version_matches_the_read_snapshot(self):
        source = (ROOT / 'Include/Mstng/Database/Query/ZigZagElliotAlertHistoryReader.mqh').read_text(encoding='utf-8-sig')
        sql = re.search(r'SqlitePragma::readChecked\(this.database.getHandle\(\), "([^"]+)"', method(source, 'prepareAlertColumnCache'))[1]
        with tempfile.TemporaryDirectory(prefix='jpy-schema-') as directory:
            path = Path(directory) / 'fixture.sqlite'
            with closing(sqlite3.connect(path)) as writer:
                writer.execute('PRAGMA journal_mode=WAL')
                writer.execute('CREATE TABLE zigzag_elliot_alerts(id INTEGER PRIMARY KEY)')
                with closing(sqlite3.connect(path)) as reader:
                    reader.execute('BEGIN')
                    previous = reader.execute(sql).fetchone()[0]
                    writer.execute('ALTER TABLE zigzag_elliot_alerts ADD COLUMN jpy_conversion_rate REAL')
                    self.assertEqual(reader.execute(sql).fetchone()[0], previous)
                    self.assertEqual(len(reader.execute('PRAGMA table_info(zigzag_elliot_alerts)').fetchall()), 1)
                    reader.execute('COMMIT')
                    reader.execute('BEGIN')
                    self.assertNotEqual(reader.execute(sql).fetchone()[0], previous)
                    self.assertEqual(len(reader.execute('PRAGMA table_info(zigzag_elliot_alerts)').fetchall()), 2)
                    reader.execute('COMMIT')

    def test_snapshot_cache_schema_changes_reconnection_and_failures(self):
        path = ROOT / 'Include/Mstng/Database/Query/ZigZagElliotAlertHistoryReader.mqh'
        source = path.read_text(encoding='utf-8-sig')
        methods = history_read_fixture() + pragma_read_fixture()
        for name, signature in (
            ('clearAlertColumnCache', 'void clearAlertColumnCache()'),
            ('prepareAlertColumnCache', 'bool prepareAlertColumnCache(ref string fromError)'),
            ('tableColumns', 'bool tableColumns(string fromTable,ref string fromColumns,ref string fromError)'),
            ('loadSnapshot', 'bool loadSnapshot(long fromAlertId,Snapshot fromSnapshot,ref string fromError)'),
            ('close', 'void close()'),
        ):
            body = method(source, name).replace('NULL', 'null')
            if name == 'prepareAlertColumnCache':
                body = body.replace("Logger logger;", "").replace("SqlitePragma::readChecked(", "read(")
                body = body.replace("schemaVersion, logger, __FUNCTION__", "schemaVersion")
            if name == 'tableColumns':
                query = (ROOT / 'Include/Mstng/Database/Query/ZigZagElliotHistoryQuery.mqh').read_text(encoding='utf-8-sig')
                scan = method(query, 'tableColumns').replace('this.prepare(fromHandle, ', 'this.prepare(')
                columns = (ROOT / 'Include/Mstng/Database/Core/SqliteTableColumns.mqh').read_text(encoding='utf-8-sig')
                names = method(columns, 'readNames').replace('SqliteColumnReader::', 'this.').replace(', name)', ', ref name)')
                methods += 'bool readNames(int fromRequest,ref string fromColumns,ref bool fromColumnFailed){' + names + '}\n'
                scan = scan.replace('SqliteTableColumns::', 'this.').replace('this.columnError', '"column error"')
                scan = re.sub(r', (columnFailed|fromColumns|fromError)(?=[,)])', r', ref \1', scan)
                methods += 'bool scanColumns(string fromTable,ref string fromColumns,ref string fromError){' + scan + '}\n'
                body = body.replace('this.historyQuery.tableColumns(this.database.getHandle(), fromTable, fromColumns,',
                                    'this.scanColumns(fromTable, ref fromColumns,')
            body = body.replace('this.historyQuery.', 'this.')
            body = body.replace('delete this.database;', 'this.database.Dispose();')
            body = re.sub(r'(?<=[,(])\s*(fromError|hasRow|schemaVersion|columnName)(?=\s*[,\)])', r' ref \1', body)
            methods += 'public ' + signature + '{' + body + '}\n'
        fixture = r'''
using System;
public class Database {public int getHandle(){return 1;}public void Dispose(){}}
public class Snapshot {public bool loaded;public void clear(){loaded=false;}}
public class Fixture {
 const int INVALID_HANDLE=-1;
 Database database=new Database();long alertColumnSchemaVersion;string alertColumns="";bool alertColumnCacheActive;
 int tableReads,position;long version=1;string[] columns={"id"};
 bool schemaFailure,rowFailure,commitFailure,columnFailure;
 string activeSql="";
 const int ERR_DATABASE_NO_MORE_DATA=99;
 int errorCode;
 void ResetLastError(){errorCode=0;}
 int GetLastError(){return errorCode;}
 bool DatabaseRead(int request){
  bool hasRow=false;
  if(!readNext(request,ref hasRow,ref activeError)){errorCode=1;return false;}
  if(!hasRow)errorCode=ERR_DATABASE_NO_MORE_DATA;
  return hasRow;
 }
 string activeError="";
 bool isOpen(ref string error){return database!=null;}
 void databaseError(string operation,ref string error){error=operation;}
 int prepare(string sql,ref string error){activeSql=sql;position=0;if(sql.StartsWith("PRAGMA table_info"))tableReads++;return 1;}
 bool readNext(int request,ref bool hasRow,ref string error){
  if(activeSql=="PRAGMA main.schema_version"){
   if(schemaFailure){hasRow=false;error="schema failure";return false;}
   hasRow=position++==0;return true;
  }
  if(columnFailure){hasRow=false;error="column failure";return false;}
  hasRow=position++<columns.Length;return true;
 }
 int DatabasePrepare(int handle,string sql){return prepare(sql,ref activeError);}
 bool DatabaseColumnLong(int request,int offset,ref long value){value=version;return true;}
 bool readTextValue(int request,int offset,ref string value){value=columns[position-1];return true;}
 void DatabaseFinalize(int request){}
 bool DatabaseExecute(int handle,string sql){return sql!="COMMIT" || !commitFailure;}
 bool loadSnapshotRows(long id,Snapshot snapshot,ref string error){
  string first="",second="";
  if(!tableColumns("zigzag_elliot_alerts",ref first,ref error) || !tableColumns("zigzag_elliot_alerts",ref second,ref error))return false;
  Check(first==second && first==alertColumns,"metadata shared for parent and JPY lookup");
  snapshot.loaded=true;return !rowFailure;
 }
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public string Run(){
  clearAlertColumnCache();string error="",result="";var snapshot=new Snapshot();
  Check(loadSnapshot(1,snapshot,ref error) && snapshot.loaded && tableReads==1,"one table read in snapshot");
  Check(loadSnapshot(2,snapshot,ref error) && tableReads==1,"reuse across alerts and row changes");
  Check(tableColumns("zigzag_elliot_alerts",ref result,ref error) && tableReads==2,"outside snapshot bypasses cache");
  Check(loadSnapshot(3,snapshot,ref error) && tableReads==2,"cached columns remain reusable");
  version++;columns=new[]{"id","jpy_conversion_status","jpy_conversion_rate"};
  Check(loadSnapshot(4,snapshot,ref error) && tableReads==3 && alertColumns.Contains("jpy_conversion_rate"),"migration refreshes legacy metadata");
  Check(!alertColumnCacheActive,"cache restricted to verified snapshot");
  schemaFailure=true;Check(!loadSnapshot(5,snapshot,ref error) && !snapshot.loaded && alertColumns=="" && !alertColumnCacheActive,"schema failure clears stale cache");
  schemaFailure=false;Check(loadSnapshot(5,snapshot,ref error) && tableReads==4,"retry reads metadata");
  rowFailure=true;Check(!loadSnapshot(6,snapshot,ref error) && alertColumns=="" && !snapshot.loaded,"row failure invalidates metadata");rowFailure=false;
  Check(loadSnapshot(6,snapshot,ref error) && tableReads==5,"row failure retry");
  commitFailure=true;Check(!loadSnapshot(7,snapshot,ref error) && alertColumns=="" && !snapshot.loaded,"commit failure invalidates metadata");commitFailure=false;
  columnFailure=true;Check(!loadSnapshot(8,snapshot,ref error) && alertColumns=="","column failure not cached");columnFailure=false;
  Check(loadSnapshot(8,snapshot,ref error),"column retry");
  close();database=new Database();columns=new[]{"id"};int before=tableReads;
  Check(loadSnapshot(9,snapshot,ref error) && tableReads==before+1 && alertColumns==",id,","same numeric handle and schema version on new DB never reuse old columns");
  close();return "PASS";
 }
'''
        self.assertIn('PASS', run_csharp(fixture + methods + '}', '(New-Object Fixture).Run()'))

    def test_dao_uses_supplied_columns_but_reads_each_saved_value(self):
        source = (ROOT / 'Include/Mstng/Database/Dao/JpyPipConversionDao.mqh').read_text(encoding='utf-8-sig')
        methods = extracted_methods(source, ('load', 'allowedTable', 'projection'))
        # The shared MQL adapter also lowercases SQL NULL string literals.
        methods = methods.replace('"null"', '"NULL"')
        methods = methods.replace('fromTable, columns)', 'fromTable, ref columns)')
        fixture = r'''
using System;
public class JpyPipConversion {public int value;public void clear(){value=0;}}
public class Fixture {
 const int INVALID_HANDLE=-1;static int columnReads,valueReads,savedValue=5;static string sql="";
 static int StringFind(string text,string target){return text.IndexOf(target,StringComparison.Ordinal);}
 static int ArraySize<T>(T[] values){return values.Length;}
 static bool readColumns(int db,string table,ref string columns){columnReads++;columns=",id,jpy_conversion_status,jpy_conversion_rate,";return true;}
 static int DatabasePrepare(int db,string query){sql=query;return 1;}
 static bool DatabaseBind(int request,int offset,long id){return true;}
 static bool DatabaseRead(int request){return true;}
 static void DatabaseFinalize(int request){}
 static void read(int request,int offset,JpyPipConversion value){valueReads++;value.value=savedValue;}
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static string Run(){
  var value=new JpyPipConversion();
  Check(load(1,"zigzag_elliot_alerts",1,value,",id,") && columnReads==0 && sql.Contains("SELECT NULL,NULL,NULL,NULL,NULL,NULL"),"legacy supplied columns use null projection");
  Check(load(1,"zigzag_elliot_alerts",2,value,",id,jpy_conversion_status,") && sql.Contains("SELECT jpy_conversion_status,NULL,NULL,NULL,NULL,NULL"),"partial schema keeps optional columns");
  savedValue=10;Check(load(1,"zigzag_elliot_alerts",3,value,",id,") && value.value==10 && valueReads==3,"values never cached");
  Check(load(1,"zigzag_elliot_observations",1,value) && columnReads==1 && sql.Contains("jpy_conversion_status,jpy_conversion_rate"),"legacy caller still inspects table");
  Check(!load(1,"unexpected_table",1,value,",id,") && value.value==0 && columnReads==1,"table allowlist preserved");
  return "PASS";
 }
'''
        self.assertIn('PASS', run_csharp(fixture + methods + '}', '[Fixture]::Run()'))


if __name__ == '__main__':
    unittest.main()
