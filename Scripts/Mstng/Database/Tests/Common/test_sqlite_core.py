"""SQLite共通処理を実行し、失敗時の後始末とエラーコードを検証する。"""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.timeframe_mapping import frame_bindings
from Common.test_m5_observation_history_reader import ROOT, method, run_csharp
from Common.test_zigzag_elliot_diagnostics import csharp_class


def production_classes():
    """既存のC#変換に、DBハンドルと出力引数の変換を追加する。"""
    db = ROOT / "Include/Mstng/Database"
    source = csharp_class(db / "SqliteReusableRequest.mqh", "SqliteReusableRequest")
    source = source.replace("int prepare(", "public int prepare(")
    for name in ("SqliteError", "SqlitePragma", "SqliteExecutor", "SqliteConnectionCheck", "SqliteTransaction"):
        source += "\n" + csharp_class(db / f"Core/{name}.mqh", name)
    source = source.replace("::", ".").replace("static string lockDetail(", "public static string lockDetail(")
    source = source.replace("int getHandle()", "public int getHandle()")
    source = source.replace("int getHandleFor(", "public int getHandleFor(")
    source = source.replace("static int prepareInsert(", "public static int prepareInsert(")
    source = source.replace("static bool ", "public static bool ")
    source = source.replace("Logger &", "Logger ").replace("SqliteReusableRequest &", "SqliteReusableRequest ")
    source = source.replace("SqliteReusableRequest request;", "var request = new SqliteReusableRequest();")
    source = source.replace("long &fromValue", "ref long fromValue").replace("long &fromChanges", "ref long fromChanges")
    source = source.replace("string &fromOperation", "ref string fromOperation")
    source = source.replace("fromSql, fromValue, operation, errorCode", "fromSql, ref fromValue, ref operation, ref errorCode")
    source = source.replace('"PRAGMA foreign_keys", isEnabled,', '"PRAGMA foreign_keys", ref isEnabled,')
    source = source.replace("int &fromErrorCode", "ref int fromErrorCode")
    source = re.sub(r"(try(?:Begin|Commit)\(fromDatabaseHandle, )", r"\1ref ", source)
    source = source.replace("long &fromInsertId", "ref long fromInsertId")
    source = source.replace("fromDatabaseHandle, insertId, fromLogger", "fromDatabaseHandle, ref insertId, fromLogger")
    source = source.replace(", fromInsertId, fromLogger", ", ref fromInsertId, fromLogger")
    return re.sub(r", 0, (fromInsertId|value|fromChanges)\)", r", 0, ref \1)", source)


def insert_dao_class():
    source = (ROOT / "Include/Mstng/Database/Core/SqliteInsertDao.mqh").read_text(encoding="utf-8-sig")
    lookup = method(source, "getOrPrepareInsert").replace("::", ".")
    return """
public abstract class SqliteInsertDao : Api {
    protected abstract string buildInsertSql();
    protected int getOrPrepareInsert(SqliteReusableRequest fromRequest, int fromDatabaseHandle,
            Logger fromLogger, string fromMethodName) {""" + lookup + """}
}
"""


API = r"""
using System;
public class Logger {
    public string errors="";
    public void error(string method,string message) { errors+=method+" "+message+"\n"; }
}
public class Api {
    protected const int INVALID_HANDLE=-1, ERR_DATABASE_NO_MORE_DATA=99, ERR_DATABASE_BUSY=5605, ERR_DATABASE_LOCKED=5606;
    protected const int DATABASE_FIELD_TYPE_INTEGER=1;
    protected static int columnType=1;
    protected static int DatabaseColumnType(int request,int column){return columnType;}
    protected static int code,readError,prepares,closes,resets,foreignKeys=1,rollbacks;
    protected static bool failColumn,failCommit,failRollback,noRow;
    protected static long rowId=12;
    protected static void ResetLastError(){code=0;}
    protected static int GetLastError(){return code;}
    protected static string StringFormat(string format,params object[] args){return format+" "+string.Join(" ",args);}
    protected static bool failLock;
    protected static string lastSql;
    protected static bool DatabaseExecute(int db,string sql){lastSql=sql;code=11;return db==1 && !failLock;}
    protected static int DatabasePrepare(int db,string sql){return ++prepares;}
    protected static bool DatabaseBind(int handle,int index,long value){code=39;return index==0 && value>0;}
    protected static bool DatabaseRead(int request){code=readError;return readError==0 && !noRow;}
    protected static bool DatabaseColumnLong(int request,int column,ref long value){
        code=22;value=rowId;return !failColumn;
    }
    protected static bool DatabaseColumnInteger(int request,int column,ref int value){
        value=foreignKeys;return !failColumn;
    }
    protected static bool DatabaseReset(int handle){resets++;return true;}
    protected static void DatabaseFinalize(int handle){code=0;closes++;}
    protected static bool DatabaseTransactionBegin(int db){code=33;return db==1;}
    protected static bool DatabaseTransactionCommit(int db){code=44;return !failCommit;}
    protected static bool DatabaseTransactionRollback(int db){rollbacks++;code=55;return !failRollback;}
}
public class Checks : Api {
    static void Check(bool ok,string label){if(!ok)throw new Exception(label);}
    public static void Run(){
        var log=new Logger();
        Check(SqliteError.lockDetail(5605)==" conflict=BUSY" && SqliteError.lockDetail(5606)==" conflict=LOCKED"
            && SqliteError.lockDetail(0)=="" && SqliteError.lockDetail(99)=="","lock classification");
        Check(!SqliteConnectionCheck.isDatabaseReady(-1,log,"dao","bad handle"),"invalid handle");
        Check(log.errors.Contains("dao bad handle"),"custom diagnostic");
        rowId=1;Check(SqliteConnectionCheck.enableForeignKeys(1,log,"dao"),"foreign keys");
        rowId=0;
        Check(!SqliteConnectionCheck.enableForeignKeys(1,log,"dao") && closes==2,"foreign keys off");
        rowId=12;prepares=closes=0;
        Check(!SqliteExecutor.executeSql(-1,"sql","update",log,"caller"),"execute failure");
        Check(log.errors.Contains("caller DatabaseExecute failed.") && log.errors.Contains("update 11"),"operation");
        readError=ERR_DATABASE_NO_MORE_DATA;
        Check(SqliteExecutor.executeRequest(log,1,"caller","write"),"write without rows");
        Check(SqliteExecutor.executeDml(1,true),"correction EOF");
        readError=0;
        Check(SqliteExecutor.executeDml(1) && SqliteExecutor.executeDml(1,true),"DML row");
        noRow=true;
        Check(!SqliteExecutor.executeDml(1) && SqliteExecutor.executeDml(1,true),"zero only for correction");
        noRow=false;
        readError=5605;
        Check(!SqliteExecutor.executeDml(1,true) && code==5605,"correction busy");
        Check(!SqliteExecutor.executeRequest(log,1,"caller","write") && log.errors.Contains("5605 conflict=BUSY"),
              "write retains lock code");
        readError=17;
        Check(!SqliteExecutor.executeRequest(log,1,"caller","write"),"read error");
        long changed=0;string stage="";
        Check(!SqliteExecutor.readChanges(7,ref changed,ref stage) && stage=="DatabaseRead","changes read error");
        readError=0;rowId=0;
        Check(SqliteExecutor.readChanges(7,ref changed,ref stage) && changed==0,"zero changes");
        failColumn=true;
        Check(!SqliteExecutor.readChanges(7,ref changed,ref stage) && stage=="DatabaseColumnLong","changes column");
        failColumn=false;rowId=12;readError=17;
        long id=0;
        var request=new SqliteReusableRequest();
        Check(!SqliteExecutor.getLastInsertId(1,ref id,log,"id",request,true) && closes==1,"read cleanup");
        readError=0;
        for(int i=0;i<2;i++){
            Check(SqliteExecutor.getLastInsertId(1,ref id,log,"id",request,true) && id==12,"row id");
        }
        Check(prepares==2 && resets==2,"reuse");
        failColumn=true;
        Check(!SqliteExecutor.getLastInsertId(1,ref id,log,"id",request,true) && closes==2,"column cleanup");
        Check(log.errors.Contains("error=%d 22"),"error before finalize");
        failColumn=false;rowId=0;
        Check(!SqliteExecutor.getLastInsertId(1,ref id,log,"id") && closes==3,"invalid id");
        Check(!SqliteTransaction.begin(-1,log,"save") && rollbacks==0,"begin failure");
        Check(SqliteTransaction.begin(1,log,"save") && SqliteTransaction.commit(1,log,"save"),"save");
        Check(!SqliteTransaction.beginMigration(-1,"frames","lock",log,"migration") && rollbacks==0,"failed begin");
        Check(SqliteTransaction.beginMigration(1,"frames","lock",log,"migration") &&
              lastSql=="UPDATE frames SET id = id WHERE 0","migration lock");
        Check(SqliteTransaction.commitMigration(1,log,"migration") && rollbacks==0,"migration");
        failLock=true;
        Check(!SqliteTransaction.beginMigration(1,"frames","lock",log,"migration") && rollbacks==1,"failed lock");
        failLock=false;
        rollbacks=0;
        failCommit=true;
        Check(!SqliteTransaction.commit(1,log,"save") && rollbacks==0,"caller owns rollback");
        Check(SqliteTransaction.rollback(1,log,"save") && rollbacks==1,"explicit rollback");
        failRollback=true;log.errors="";
        Check(!SqliteTransaction.commitMigration(1,log,"migration") && rollbacks==2,"migration rollback");
        Check(log.errors.Contains("Rollback failed. error=%d 55") && log.errors.EndsWith("error=%d 44\n"),
              "preserve both failures");
        long run=0;
        rowId=74;
        request.prepare(1,"insert");
        Check(SqliteExecutor.insertRun(request,true,1,ref run,log,"dao","run") && run==74,"run id");
        request.prepare(1,"insert");
        Check(!SqliteExecutor.insertRun(request,false,1,ref run,log,"dao","run") && run==74,"no stale id on bind failure");
        rowId=0;
        request.prepare(1,"insert");
        Check(!SqliteExecutor.insertRun(request,true,1,ref run,log,"dao","run") && run==74,"invalid run id");
        var ids=new SqliteReusableRequest();
        request.prepare(1,"frame");rowId=91;
        Check(SqliteExecutor.executeBoundInsertWithId(request,true,1,ids,ref id,log,"dao","save",false)
              && id==91 && ids.getHandle()==-1 && request.getHandle()==-1,"single-use frame and id");
        request.prepare(1,"frame");
        Check(SqliteExecutor.executeBoundInsertWithId(request,true,1,ids,ref id,log,"dao","save",true)
              && ids.getHandle()!=-1 && request.getHandle()!=-1,"reuse frame and id");
    }
}
"""


class SqliteCoreTests(unittest.TestCase):
    def test_timed_request_reuse_failure_and_connection_change(self):
        path = ROOT / "Include/Mstng/Database/Core/SqliteTimedRequest.mqh"
        timed = csharp_class(path, "SqliteTimedRequest").replace("int prepare(", "public int prepare(")
        timed = csharp_class(path.with_name("SqliteRequestStats.mqh"), "SqliteRequestStats") + timed
        timed = timed.replace("SqliteRequestStats stats;", "SqliteRequestStats stats=new SqliteRequestStats();")
        timed = timed.replace("int getPrepareError()", "public int getPrepareError()")
        timed = re.sub(r'"\s*\n\s*"', '" + "', timed)
        timed = timed.replace("SqliteReusableRequest request;", "SqliteReusableRequest request=new SqliteReusableRequest();")
        timed = timed.replace("Logger operationLogger;", "Logger operationLogger=new Logger();")
        timed = timed.replace("Logger logger;", "Logger logger=new Logger();").replace("__FUNCTION__", '"finish"')
        timed = timed.replace("(int)this.reused", "Convert.ToInt32(this.reused)")
        timed = timed.replace("(int)fromSuccess", "Convert.ToInt32(fromSuccess)")
        api = API.replace("public string errors", "public static int reports; "
                          'public static string summary="";public static int totals; '
                          'public void info(string method,string message){if(message.StartsWith("Slow DB")) reports++; '
                          'else {summary=message;totals++;}} public string errors')
        api = api.replace("protected static long rowId", "protected static ulong now; "
                          "protected static ulong GetMicrosecondCount(){return now;} protected static long rowId")
        api = api.replace("return ++prepares;", "if(db<0){code=5605;now+=80;return -1;}return ++prepares;")
        api = api.replace("resets++;return true;", "resets++;return handle!=4;")
        code = api + production_classes() + timed + r"""
public class Timed : Api {
    static void Check(bool ok,string label){if(!ok)throw new Exception(label);}
    public static void Run(){
        var req=new SqliteTimedRequest();
        Check(req.prepare(1,"A")==1,"first");
        now+=99999;req.finish(true,"test");
        Check(Logger.reports==0 && req.prepare(1,"A")==1,"reuse");
        now+=100000;req.finish(true,"test");
        Check(Logger.reports==1 && req.prepare(1,"B")==2 && closes==1,"SQL change");
        now+=1000;req.finish(true,"test");
        Check(Logger.reports==1 && req.prepare(2,"B")==3 && closes==2,"DB change");
        Check(Logger.totals==2,"flush on SQL and DB change");
        now+=60000000;req.finish(false,"test");
        Check(Logger.reports==2 && closes==3 && req.prepare(2,"B")==4,"failed request");
        req.finish(true,"test");
        Check(closes==4 && req.prepare(2,"B")==5,"failed reset");
        req.close();req.close();
        Check(closes==5 && req.prepare(2,"B")==6,"reopened handle");
        req.finish(true,"test");
        now+=10;req.prepare(2,"B");now+=10;req.finish(true,"test");
        req.prepare(2,"B");now+=20;code=5606;req.finish(false,"test");
        req.prepare(2,"B");now+=10;req.finish(true,"test");
        req.close();
        Check(Logger.summary.EndsWith("test 4 40 20 2 50 2 1 0 0 1 0 1"),"totals "+Logger.summary);
        Check(req.prepare(-1,"secret","lookup")==-1 && req.getPrepareError()==5605,"failed prepare");
        req.close();
        Check(Logger.summary.EndsWith("lookup 1 80 80 0 0 1 0 1 80 1 1 0") &&
              !Logger.summary.Contains("secret"),"prepare timing "+Logger.summary);
        int reports=Logger.totals;
        req.close();
        Check(reports==Logger.totals,"no duplicate report");
        var reusable=new SqliteReusableRequest();
        int first=reusable.prepare(1,"A"),before=closes;
        reusable.finish(true);
        Check(reusable.prepare(1,"A")==first && closes==before,"reuse same SQL");
        reusable.finish(true);
        Check(reusable.prepare(1,"B")!=first && closes==before+1,"replace SQL on same connection");
        reusable.close();
        var operation=new SqliteRequestStats();
        Check(operation.recordOperation("rank",now-50,true),"operation success");
        Check(!operation.recordOperation("rank",now-80,false),"operation failure");
        operation.close();
        Check(Logger.summary.EndsWith("rank 2 130 80 1"),"operation "+Logger.summary);
    }
}
"""
        self.assertIn("PASS", run_csharp(code, '[Timed]::Run(); "PASS"'))

    def test_history_columns_and_migration_handle_errors_and_concurrent_add(self):
        db = ROOT / "Include/Mstng/Database"
        history = (db / "Query/ZigZagElliotHistoryQuery.mqh").read_text(encoding="utf-8-sig")
        lookup = (db / "Core/SqliteLookup.mqh").read_text(encoding="utf-8-sig")
        columns = (db / "Core/SqliteTableColumns.mqh").read_text(encoding="utf-8-sig")
        migration = (db / "Dao/Migration/ZigZagElliotColumnMigration.mqh").read_text(encoding="utf-8-sig")
        alerts = (db / "Dao/Migration/ZigZagElliotAlertDecisionColumns.mqh").read_text(encoding="utf-8-sig")

        result = (db / "Dao/Strength/CurrencyStrengthResultDao.mqh").read_text(encoding="utf-8-sig")
        updated = (db / "Dao/Strength/CurrencyStrengthUpdatedAtMigration.mqh").read_text(encoding="utf-8-sig")
        updated = updated[updated.rindex("static bool addColumns("):]

        def adapt(source, name):
            body = method(source, name).replace("__FUNCTION__", f'"{name}"').replace("::", ".")
            body = body.replace("CurrencyStrengthUpdatedAtMigration.", "")
            body = body.replace("string names[] =", "string[] names =")
            body = re.sub(r"string (names|definitions)\[\];", r"string[] \1=null;", body)
            body = re.sub(r"ArrayResize\((names|definitions),", r"ArrayResize(ref \1,", body)
            body = body.replace("ArraySize(names)", "names.Length")
            body = body.replace("string columns[1];", "string[] columns=new string[1];")
            body = body.replace("string definitions[1];", "string[] definitions=new string[1];")
            body = body.replace("SqliteTableColumns.add", "add").replace("bool found[];", "bool[] found=null;")
            body = body.replace("ArrayResize(fromFound,", "ArrayResize(ref fromFound,")
            body = body.replace("ArrayInitialize(fromFound, false);", "Array.Clear(fromFound,0,fromFound.Length);")
            body = body.replace("static SqliteRequestStats stats;", "var stats=new SqliteRequestStats();")
            body = body.replace("ArraySize(fromColumnNames)", "fromColumnNames.Length")
            body = body.replace("ArraySize(fromNames)", "fromNames.Length").replace("ZigZagElliotColumnMigration.", "")
            body = body.replace("ArraySize(fromDefinitions)", "fromDefinitions.Length")
            return re.sub(r",\s+(columnName|name|hasRow|fromHasRow|fromColumns|columnFailed|fromError|found|complete|fromHasAllColumns|fromHasColumn|exists|fromTableSql)(?=[,)])",
                          r", ref \1", body)

        code = r"""
using System;
public class Logger {
 public string errors="";
 public void error(string name,string text){errors+=text;}
 public void info(string name,string text){}
}
public class ColumnFixture {
 const int INVALID_HANDLE=-1, ERR_DATABASE_NO_MORE_DATA=99, ERR_DATABASE_BUSY=5605, ERR_DATABASE_LOCKED=5606;
 static int error,opened,closed,row,mode,alters;
 static ulong GetMicrosecondCount(){return 0;}
 class SqliteRequestStats {public bool recordOperation(string name,ulong started,bool ok){return ok;}}
 static class SqliteError {public static string lockDetail(int code){return "";}}
 static int ArrayResize(ref bool[] values,int count){Array.Resize(ref values,count);return count;}
 static bool present;
 static string[] resultColumns;
 static string lastAlter;
 int databaseHandle=1;
 static int StringFind(string text,string part){return text.IndexOf(part);}
 static int ArrayResize(ref string[] values,int count){Array.Resize(ref values,count);return count;}
 bool executeSql(string sql,string label){return sql.StartsWith("UPDATE currency_strength_results ");}
 bool migrateResultColumns(){""" + adapt(result,"migrateResultColumns") + r"""}
 static string buildTextUpdate(string fromTableName){""" + adapt(updated,"buildTextUpdate") + r"""}
 static bool addColumns(int fromDatabase,string fromTableName,string fromLabel,Logger fromLogger,
   string[] fromNames,string[] fromDefinitions){""" + adapt(updated,"addColumns") + r"""}
 Logger logger=new Logger();
 string label="DB",logName="history",columnError="invalid";
 static void ResetLastError(){error=0;}
 static int GetLastError(){return error;}
 static string StringFormat(string fmt,params object[] args){return fmt+string.Join(" ",args);}
 static int DatabasePrepare(int handle,string sql){row=0;if(mode==1){error=10;return -1;}return ++opened;}
 static void DatabaseFinalize(int req){closed++;error=0;}
 static bool DatabaseRead(int req){
  if(mode==2){error=20;return false;}
  if(mode==9){if(row<resultColumns.Length){row++;return true;}error=99;return false;}
  if(mode==6 && row<4){row++;return true;}
  if(row++==0 && present)return true;
  error=99;return false;
 }
 static bool DatabaseColumnText(int req,int col,ref string text){text=mode==9?resultColumns[row-1]:mode==6?"col"+row:"col";error=30;return mode!=3;}
 static class SqliteColumnReader {
  public static bool readTextValue(int req,int col,ref string text){return DatabaseColumnText(req,col,ref text);}
 }
 static bool DatabaseExecute(int db,string sql){
  if(mode==9){alters++;lastAlter=sql;return true;}
  if(sql!="ALTER TABLE frames ADD COLUMN col INTEGER" &&
     sql!="ALTER TABLE zigzag_elliot_alerts ADD COLUMN flag INTEGER")throw new Exception(sql);
  alters++;present=mode!=5;error=40;return mode==0;
 }
 void databaseError(string fromOperation,ref string fromError){""" + adapt(history,"databaseError") + r"""}
 int prepare(int fromHandle,string fromSql,ref string fromError){""" + adapt(history,"prepare") + r"""}
 static class SqliteLookup {
  public static bool readNext(int fromRequest,ref bool fromHasRow){""" + adapt(lookup,"readNext") + r"""}
 }
 static class SqliteTableColumns {
  public static bool readNames(int fromRequest,ref string fromColumns,ref bool fromColumnFailed){
   """ + adapt(columns,"readNames") + r"""}
 }
 bool readNext(int fromRequest,ref bool fromHasRow,ref string fromError){""" + adapt(history,"readNext") + r"""}
 bool tableColumns(int fromHandle,string fromTable,ref string fromColumns,ref string fromError){
 """ + adapt(history,"tableColumns") + r"""}
 static class SqliteTransaction {
  public static string steps="";
  public static bool beginMigration(int db,string table,string label,Logger logger,string methodName){
   steps+="begin";if(mode==7)present=true;return mode!=8;
  }
  public static bool rollback(int db,Logger logger,string methodName){steps+="rollback";return true;}
  public static bool commitMigration(int db,Logger logger,string methodName){steps+="commit";return true;}
 }
 static bool readTableSql(int fromDatabaseHandle,string fromTableName,ref string fromTableSql,
  Logger fromLogger,string fromMethodName){""" + adapt(migration,"readTableSql") + r"""}
 static bool migrateSingleColumn(int fromDatabaseHandle,string fromTableName,string fromColumnName,
  string fromDefinition,string fromLogLabel,string fromLockLabel,Logger fromLogger,string fromMethodName){
  """ + adapt(migration,"migrateSingleColumn") + r"""}
 static bool migrateColumns(int fromDatabaseHandle,string fromTableName,string[] fromColumnNames,
  string[] fromDefinitions,string fromLogLabel,string fromLockLabel,Logger fromLogger,string fromMethodName){
  """ + adapt(migration,"migrateColumns") + r"""}
 static bool checkColumns(int fromDatabaseHandle,string fromTableName,string[] fromColumnNames,ref bool[] fromFound,
  ref bool fromHasAllColumns,Logger fromLogger,bool fromLogTable){""" + adapt(columns,"checkColumns") + r"""}
 static bool inspectColumns(int fromDatabaseHandle,string fromTableName,string[] fromColumnNames,bool[] fromFound,
  ref bool fromHasAllColumns,Logger fromLogger,bool fromLogTable){""" + adapt(columns,"inspectColumns") + r"""}
 static bool addColumn(int fromHandle,string fromTable,string fromName,string fromDefinition,string fromOperation,
  Logger fromLogger,bool fromLogConcurrentAdd,bool fromLogAdded){""" + adapt(columns,"addColumn") + r"""}
 static bool addIfMissing(int fromHandle,string fromTable,string fromName,string fromDefinition,string fromOperation,
  Logger fromLogger,bool fromLogConcurrentAdd=false,bool fromLogAdded=false){""" + adapt(columns,"addIfMissing") + r"""}
 static bool addMissingColumns(int fromHandle,string fromTable,string[] fromNames,string[] fromDefinitions,
  string fromLabel,Logger fromLogger,bool fromLogAdded=false){""" + adapt(columns,"addMissingColumns") + r"""}
 static bool hasAllColumns(int fromDatabaseHandle,string fromTableName,string[] fromColumnNames,ref bool fromHasAllColumns,
  Logger fromLogger,bool fromLogTable=false){""" + adapt(columns,"hasAllColumns") + r"""}
 static bool hasColumn(int fromDatabaseHandle,string fromTableName,string fromColumnName,ref bool fromHasColumn,
  Logger fromLogger,bool fromLogTable=false){""" + adapt(columns,"hasColumn") + r"""}
 static bool ensureColumn(int fromDatabaseHandle,string fromTableName,string fromColumnName,
  string fromColumnDefinition,string fromLogLabel,Logger fromLogger,bool fromLogConcurrentAdd=false){""" + adapt(migration,"ensureColumn") + r"""}
 static bool ensureColumns(int fromDatabaseHandle,string fromTableName,string[] fromColumnNames,
  string[] fromDefinitions,string fromLogLabel,Logger fromLogger){""" + adapt(migration,"ensureColumns") + r"""}
 static bool ensureAlertColumns(int fromDatabaseHandle,string[] fromNames,string[] fromDefinitions,
  string fromLogLabel,Logger fromLogger){""" + adapt(alerts,"ensureColumns") + r"""}
 static void Check(bool ok){if(!ok || opened!=closed)throw new Exception("mode "+mode+" handles "+opened+"/"+closed);}
 public string Run(){
  mode=9;
  resultColumns=("mn1_score w1_score m5_score mn1_sample_count w1_sample_count m5_sample_count "+
    "long_term_average_score medium_term_average_score short_term_average_score "+
    "long_term_average_rank medium_term_average_rank short_term_average_rank "+
    "long_medium_term_average_score long_medium_term_average_rank medium_short_term_average_score "+
    "medium_short_term_average_rank updated_at updated_at_text").Split(' ');
  Check(migrateResultColumns() && opened==1 && alters==0);
  resultColumns[6]="unrelated";
  Check(migrateResultColumns() && opened==2 && alters==1 &&
    lastAlter=="ALTER TABLE currency_strength_results ADD COLUMN long_term_average_score REAL NOT NULL DEFAULT 0.0");
  alters=0;
  string names="",reason="";
  for(mode=0;mode<=3;mode++){
   present=true;reason="";
   Check(readTableSql(1,"frames",ref names,logger,"schema")==(mode==0));
   if(mode==0){Check(names=="col");}
   Check(tableColumns(1,"frames",ref names,ref reason)==(mode==0));
   if(mode==0){Check(names==",col,");}else{Check(reason!="");}
   Check(ensureColumn(1,"frames","col","INTEGER","label",logger)==(mode==0) && alters==0);
  }
  mode=6;present=false;
  bool complete=false;
  int before=opened;
  Check(hasAllColumns(1,"frames",new[]{"col4","col2"},ref complete,logger) && complete && opened==before+1);
  Check(hasAllColumns(1,"frames",new[]{"col4","col5"},ref complete,logger) && !complete && opened==before+2);
  before=opened;
  Check(addMissingColumns(1,"frames",new[]{"col1","col3"},new[]{"TEXT","INTEGER"},"schema",logger)
    && opened==before+1 && alters==0);
  mode=0;present=false;
  Check(tableColumns(1,"frames",ref names,ref reason) && names==",");
  Check(ensureColumn(1,"frames","col","INTEGER","label",logger) && alters==1);
  mode=4;present=false;
  Check(ensureColumn(1,"frames","col","INTEGER","label",logger) && alters==2);
  mode=5;present=false;
  Check(!ensureColumn(1,"frames","col","INTEGER","label",logger) && logger.errors.Contains("40"));
  before=opened;
  Check(!ensureColumns(1,"frames",new[]{"col"},new string[0],"label",logger) && opened==before);
  Check(!ensureColumns(1,"frames",new[]{"col","unused"},new[]{"INTEGER","TEXT"},"label",logger) && alters==4);
  mode=0;present=false;
  Check(ensureColumns(1,"frames",new[]{"col"},new[]{"INTEGER"},"label",logger) && alters==5);
  Check(ensureColumns(1,"frames",new[]{"col"},new[]{"INTEGER"},"label",logger) && alters==5);
  before=opened;
  Check(ensureAlertColumns(1,new string[0],new string[0],"alerts",logger) && opened==before);
  Check(!ensureAlertColumns(1,new[]{"flag"},new string[0],"alerts",logger) && opened==before);
  Check(ensureAlertColumns(1,new[]{"flag"},new[]{"INTEGER"},"alerts",logger) && alters==6);
  mode=6;SqliteTransaction.steps="";
  Check(migrateColumns(1,"frames",new[]{"col2","col4"},new[]{"INTEGER","TEXT"},"label","lock",logger,"migration"));
  Check(SqliteTransaction.steps=="");
  mode=5;present=false;
  Check(!migrateColumns(1,"frames",new[]{"col","unused"},new[]{"INTEGER","TEXT"},"label","lock",logger,"migration"));
  Check(SqliteTransaction.steps=="beginrollback");
  foreach(int scenario in new[]{0,1,4,5,7,8}){
   mode=scenario;present=false;SqliteTransaction.steps="";alters=0;
   bool migrated=migrateSingleColumn(1,"frames","col","INTEGER","label","lock",logger,"migration");
   Check(migrated==(mode==0 || mode==4 || mode==7));
   Check(alters==((mode==0 || mode==4 || mode==5)?1:0));
   Check(SqliteTransaction.steps==(mode==1?"":mode==8?"begin":mode==5?"beginrollback":"begincommit"));
   if(migrated){
    SqliteTransaction.steps="";
    Check(migrateSingleColumn(1,"frames","col","INTEGER","label","lock",logger,"migration"));
    Check(SqliteTransaction.steps=="");
   }
  }
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(code, "(New-Object ColumnFixture).Run()"))

    def test_alert_lookup_rebinds_key_after_hits_misses_and_errors(self):
        path = ROOT / "Include/Mstng/Database/Dao/Alert/ZigZagElliotAlertDao.mqh"
        lookup = method(path.read_text(encoding="utf-8-sig"), "findByNaturalKey")
        lookup = lookup.replace("__FUNCTION__", '"lookup"').replace(", fromAlertId)", ", ref fromAlertId)")
        lookup = lookup.replace(", fromSnapshotHash)", ", ref fromSnapshotHash)")
        core = production_classes()
        code = API + core + r"""
public class Lookup : Api {
 int databaseHandle=1;
 Logger logger=new Logger();
 SqliteReusableRequest naturalKeyRequest=new SqliteReusableRequest();
 int runId,symbolName,timeFrame,magicNumber,strategy,currentBarTime,signalReferencePointTime,side;
 int binds,failAt=-1;
 bool isDatabaseReady(string name){return true;}
 bool DatabaseBind(int handle,int index,int value){
  if(index!=binds++||value!=runId+index)throw new Exception("key mismatch");
  return index!=failAt;
 }
 bool DatabaseColumnText(int handle,int column,ref string value){value="hash";return true;}
 bool findByNaturalKey(Lookup fromEntity,ref long fromAlertId,ref string fromSnapshotHash){""" + lookup + r"""}
 void query(int status,bool success){
  readError=status;binds=0;runId+=10;symbolName=runId+1;timeFrame=runId+2;magicNumber=runId+3;
  strategy=runId+4;currentBarTime=runId+5;signalReferencePointTime=runId+6;side=runId+7;
  long id=-1;string hash="stale";
  if(findByNaturalKey(this,ref id,ref hash)!=success)throw new Exception("result");
  if(success&&(binds!=8||id!=(status==0?rowId:0)||hash!=(status==0?"hash":"")))throw new Exception("stale value");
 }
 public string Run(){
  query(0,true);query(ERR_DATABASE_NO_MORE_DATA,true);query(0,true);
  if(prepares!=1||resets!=3)throw new Exception("repeated prepare");
  failAt=2;query(0,false);failAt=-1;query(11,false);failColumn=true;query(0,false);
  failColumn=false;query(0,true);
  if(prepares!=4||closes!=3||resets!=4)throw new Exception("recovery");
  databaseHandle=2;query(0,true);
  if(prepares!=5||closes!=4||resets!=5)throw new Exception("lookup connection switch");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(code, "(New-Object Lookup).Run()"))

    def test_timeframe_reuse_keeps_unbound_parent_columns_null(self):
        db = ROOT / "Include/Mstng/Database"
        dao = (db / "Dao/Alert/ZigZagElliotAlertTimeFrameDao.mqh").read_text(encoding="utf-8-sig")
        mapper = (db / "Mapper/Alert/ZigZagElliotAlertTimeFrameMapper.mqh").read_text(encoding="utf-8-sig")
        bind = frame_bindings(method(mapper, "bindEntity"))
        fields = re.findall(r"index\+\+, fromEntity\.(\w+)\)", bind)
        self.assertIn("insertRequests[ZZE_ALERT_TF_BINDING_COUNT]", dao)
        self.assertIn("#define ZZE_ALERT_TF_BINDING_COUNT 8", mapper)
        self.assertEqual(len(set(fields)), 89)
        values = "".join(f'public string {field} = "{field}";' for field in fields)
        insert = method(dao, "insert").replace("::", ".").replace("__FUNCTION__", '"insert"')
        insert = insert.replace("this.idRequest, fromEntity.id,", "this.idRequest, ref fromEntity.id,")
        core = production_classes()
        # リセット時にバインド値を消さず、親波の有無が変わっても前の値が混入しないことを検証する。
        code = API + core + insert_dao_class() + r"""
public class Frame {public long id;""" + values + r"""}
public class ZigZagElliotAlertTimeFrameMapper : Api {
 public static int bindingSlot(Frame fromEntity){""" + method(mapper, "bindingSlot") + r"""}
 public static int current;
 public static string[,] rows=new string[32,89];
 static bool DatabaseBind(int handle,int index,string value){
  current=handle;rows[handle,index]=value;return true;
 }
 public static bool bindEntity(int fromRequestHandle,Frame fromEntity){""" + bind + r"""}
}
public class Frames : SqliteInsertDao {
 int databaseHandle=1;
 Logger logger=new Logger();
 SqliteReusableRequest[] insertRequests=new SqliteReusableRequest[8];
 SqliteReusableRequest idRequest=new SqliteReusableRequest();
 bool isDatabaseReady(string name){return true;}
 protected override string buildInsertSql(){return "INSERT";}
 bool insert(Frame fromEntity){""" + insert + r"""}
 public string Run(){
  for(int i=0;i<8;i++)insertRequests[i]=new SqliteReusableRequest();
  foreach(int mask in new[]{7,0,5,2,6,1,4,3,0,7,0}){
   var frame=new Frame();
   frame.parentInfoStatus=(mask&1)!=0?"AVAILABLE":"NONE";
   frame.parentRatioType=(mask&2)!=0?"FE":"";
   frame.parentRatioStatus=(mask&4)!=0?"AVAILABLE":"NONE";
   if(!insert(frame)||frame.id!=rowId)throw new Exception("insert");
   int handle=ZigZagElliotAlertTimeFrameMapper.current;
   for(int i=0;i<89;i++){
    bool bound=i<78||i==82||(i==83?(mask&2)!=0:i==84?(mask&4)!=0:(mask&1)!=0);
    if((ZigZagElliotAlertTimeFrameMapper.rows[handle,i]!=null)!=bound)
     throw new Exception("wrong binding at "+i+" mask "+mask);
   }
  }
  if(prepares!=9||resets!=22)throw new Exception("eight shapes and one ID query");
  return "PASS";
 }
}
"""
        self.assertIn("PASS", run_csharp(code, "(New-Object Frames).Run()"))

    def test_point_insert_rebinds_all_values_and_recovers_after_failures(self):
        self.check_insert("Point", 33)

    def test_alert_insert_rebinds_all_values_and_recovers_after_failures(self):
        self.check_insert("", 79)

    def check_insert(self, suffix, count):
        db = ROOT / "Include/Mstng/Database"
        dao = (db / f"Dao/Alert/ZigZagElliotAlert{suffix}Dao.mqh").read_text(encoding="utf-8-sig")
        mapper = (db / f"Mapper/Alert/ZigZagElliotAlert{suffix}Mapper.mqh").read_text(encoding="utf-8-sig")
        bind = method(mapper, "bindEntity")
        fields = re.findall(r"index\+\+, fromEntity\.(\w+)\)", bind)
        self.assertEqual(len(set(fields)), count)
        # 各列を行固有の整数で代用し、同じリクエストへの全列再設定を検証する。
        values = "".join(f"public int {field}{{get{{return seed+{i};}}}}" for i, field in enumerate(fields))
        insert = method(dao, "insert").replace("::", ".").replace("__FUNCTION__", '"insert"')
        insert = insert.replace("this.idRequest, fromEntity.id,", "this.idRequest, ref fromEntity.id,")
        core = production_classes()
        api = API.replace("resets++;return true;", "resets++;return !failReset;")
        api = api.replace("protected static bool failColumn", "protected static bool failReset,failColumn")
        code = api + core + insert_dao_class() + r"""
public class Point {public long id;public int seed;""" + values + r"""}
public class ZigZagElliotAlertPointMapper : Api {
 public static int seed,binds,failAt=-1;
 static bool DatabaseBind(int handle,int index,int value){
  if(value!=seed+index || index!=binds++)throw new Exception("stale or skipped field");
  return index!=failAt;
 }
 public static bool bindEntity(int fromRequestHandle,Point fromEntity){""" + bind + r"""}
}
public class Points : SqliteInsertDao {
 int databaseHandle=1;
 Logger logger=new Logger();
 SqliteReusableRequest insertRequest=new SqliteReusableRequest(),idRequest=new SqliteReusableRequest();
 int builds;
 bool isDatabaseReady(string name){return true;}
 protected override string buildInsertSql(){builds++;return "INSERT";}
 bool insert(Point fromEntity){""" + insert + r"""}
 static void Check(bool ok,string label){if(!ok)throw new Exception(label);}
 bool save(int n){
  var p=new Point();p.id=-1;p.seed=ZigZagElliotAlertPointMapper.seed=n*100;
  ZigZagElliotAlertPointMapper.binds=0;rowId=n;
  bool ok=insert(p);
  if(ok)Check(p.id==n && ZigZagElliotAlertPointMapper.binds==33,"binding or id");
  return ok;
 }
 public static string Run(){
  var original=new Points();var corrected=new Points();
  for(int i=1;i<=100;i++)Check(original.save(i),"normal row");
  Check(prepares==2 && original.builds==1 && resets==200,"two statements per DAO");
  Check(corrected.save(101) && prepares==4 && corrected.builds==1,"separate corrected table");
  ZigZagElliotAlertPointMapper.failAt=28;
  Check(!original.save(102) && closes==1,"partial bind released");
  ZigZagElliotAlertPointMapper.failAt=-1;
  Check(original.save(103) && prepares==5,"new insert");
  readError=17;Check(!original.save(104) && closes==2,"write error released");
  readError=0;failColumn=true;Check(!original.save(105) && closes==3,"id error released");
  failColumn=false;Check(original.save(106) && prepares==7,"new id request");
  failReset=true;Check(original.save(107) && closes==5,"reset failure retains successful row");
  failReset=false;Check(original.save(108) && prepares==9,"reprepare after reset failure");
  return "PASS";
 }
}
"""
        code = code.replace("ZigZagElliotAlertPointMapper", f"ZigZagElliotAlert{suffix}Mapper")
        code = code.replace("binds==33", f"binds=={count}")
        self.assertIn("PASS", run_csharp(code, "[Points]::Run()"))

    def test_timeout_one_row_lookup_and_single_use_insert(self):
        core = ROOT / "Include/Mstng/Database/Core"
        helpers = "\n".join(csharp_class(core / f"{name}.mqh", name)
                            for name in ("SqliteBusyTimeout", "SqliteLookup"))
        helpers = re.sub(r"    static (int|bool) ", r"    public static \1 ", helpers)
        helpers = helpers.replace("__FUNCTION__", '"lookup"').replace("::", ".")
        helpers = helpers.replace("Logger &", "Logger ").replace("bool &", "ref bool ").replace("long &", "ref long ")
        helpers = helpers.replace("readNext(fromHandle, fromHasRow)", "readNext(fromHandle, ref fromHasRow)")
        helpers = helpers.replace("readFirst(handle, fromBound, hasRow,", "readFirst(handle, fromBound, ref hasRow,")
        helpers = helpers.replace("DatabaseColumnLong(handle, 0, value)", "DatabaseColumnLong(handle, 0, ref value)")
        helpers = helpers.replace("fromSql, fromCount,", "fromSql, ref fromCount,")
        helpers = helpers.replace("handle, true, fromValue,", "handle, true, ref fromValue,")
        helpers = helpers.replace("IntegerToString(fromTimeoutMilliseconds)", "fromTimeoutMilliseconds.ToString()")
        helpers = helpers.replace("                actualTimeout,\n                fromLogger", "                ref actualTimeout,\n                fromLogger")
        helpers = helpers.replace('"PRAGMA busy_timeout", fromTimeoutMilliseconds,',
                                  '"PRAGMA busy_timeout", ref fromTimeoutMilliseconds,')
        store = (ROOT / "Include/Mstng/Database/Dao/Outcome/ZigZagElliotOutcomeRunStore.mqh").read_text(encoding="utf-8-sig")
        update = method(store, "executeUpdate").replace("::", ".").replace('", changedCount,', '", ref changedCount,')
        code = API + production_classes() + helpers + r"""
public class DbCases : Api {
    static bool Update(Logger fromLogger, bool fromBound) {
        const int fromDatabaseHandle=1, fromRequestHandle=8;
        const long fromRunId=25;
        const string fromMethodName="completeRun", fromOperation="complete entry outcome run", fromAction="completion";
""" + update + r"""
    }
    static void Check(bool ok,string label){if(!ok)throw new Exception(label);}
    public static void Run(){
        var log=new Logger();
        rowId=60000;
        Check(SqliteBusyTimeout.setBusyTimeout(1,60000,log),"verified timeout");
        Check(!SqliteBusyTimeout.setBusyTimeout(1,5000,log,"restore"),"verify failed");
        Check(!SqliteBusyTimeout.setBusyTimeout(-1,5000,log),"execution failed");
        long previous=0;
        failColumn=true;
        Check(!SqliteBusyTimeout.readBusyTimeout(1,ref previous,log) && closes==3,"timeout cleanup");
        failColumn=false;
        bool found=true;
        int handle=SqliteLookup.prepare(1,"select",log,"dao");
        code=42;
        Check(!SqliteLookup.readFirst(handle,false,ref found,log,"dao") && !found && closes==4,"bind error");
        Check(log.errors.Contains("DatabaseBind failed. error=%d 42"),"bind code preserved");
        handle=SqliteLookup.prepare(1,"select",log,"dao");
        readError=ERR_DATABASE_NO_MORE_DATA;
        Check(SqliteLookup.readFirst(handle,true,ref found,log,"dao") && !found && closes==5,"no row");
        handle=SqliteLookup.prepare(1,"select",log,"dao");
        readError=15;
        Check(!SqliteLookup.readFirst(handle,true,ref found,log,"dao") && !found && closes==6,"read error");
        handle=SqliteLookup.prepare(1,"select",log,"dao");
        readError=0;
        Check(SqliteLookup.readFirst(handle,true,ref found,log,"dao") && found && closes==6,"read columns");
        code=43;
        Check(!SqliteLookup.finish(handle,false,log,"dao","DatabaseColumnLong") && closes==7,"column error");
        Check(log.errors.Contains("DatabaseColumnLong failed. error=%d 43"),"column code preserved");
        var request=new SqliteReusableRequest();
        SqliteExecutor.prepareInsert(request,1,"insert",log,"dao");
        readError=ERR_DATABASE_NO_MORE_DATA;
        Check(SqliteExecutor.executeBoundInsert(request,true,log,"dao","insert",false),"single insert");
        Check(request.getHandle()==INVALID_HANDLE && closes==8 && resets==0,"single use");
        long count=-1;
        Check(!SqliteLookup.readCount(1,"count",ref count,log,"dao") && closes==9 && count==0,"no count row");
        readError=0;
        failColumn=true;
        Check(!SqliteLookup.readCount(1,"count",ref count,log,"dao") && closes==10 && count==0,"invalid count");
        failColumn=false;
        rowId=0;
        Check(SqliteLookup.readCount(1,"count",ref count,log,"dao") && closes==11 && count==0,"zero count");
        rowId=123;
        Check(SqliteLookup.readCount(1,"count",ref count,log,"dao") && closes==12 && count==123,"positive count");
        handle=SqliteLookup.prepare(1,"select id",log,"dao");
        code=37;
        Check(!SqliteLookup.readBoundLong(handle,false,ref count,log,"dao","ID") && closes==13 && count==0,"failed ID bind");
        Check(log.errors.Contains("DatabaseBind failed. error=%d 37"),"ID bind diagnostic");
        readError=ERR_DATABASE_NO_MORE_DATA;
        Check(!SqliteLookup.readLong(1,"SELECT changes()",ref count,log,"dao","changes()") && closes==14,"missing changes");
        readError=0;
        rowId=0;
        Check(SqliteLookup.readLong(1,"SELECT changes()",ref count,log,"dao","changes()") && closes==15 && count==0,"zero changes");
        readError=ERR_DATABASE_NO_MORE_DATA;
        Check(!SqliteLookup.readRequired(8,log,"dao") && closes==16,"missing required row closes request");
        readError=47;
        Check(!SqliteLookup.readRequired(8,log,"dao","Median DatabaseRead") && closes==17,"required read error");
        Check(log.errors.Contains("Median DatabaseRead failed. error=%d 47"),"original error before close");
        readError=0;
        Check(SqliteLookup.readRequired(8,log,"dao") && closes==17,"required row stays open for columns");
        Check(SqliteLookup.finish(8,true,log,"dao","DatabaseColumn") && closes==18,"caller closes once");
        code=21;
        Check(!Update(log,false) && closes==19 && log.errors.Contains("DatabaseBind failed. error=%d 21"),"update bind");
        readError=46;
        Check(!Update(log,true) && closes==20,"update execution failed");
        readError=0;
        rowId=0;
        Check(!Update(log,true) && closes==22,"missing Run");
        rowId=2;
        Check(!Update(log,true) && closes==24,"multiple Runs");
        rowId=1;
        Check(Update(log,true) && closes==26,"one updated Run");
        Check(SqliteLookup.prepareBoundLong(1,"select",0,log,"dao")==INVALID_HANDLE && closes==27
            && log.errors.Contains("DatabaseBind failed. error=%d 39"),"bind error before close");
        handle=SqliteLookup.prepareBoundLong(1,"select",5000000000L,log,"dao");
        Check(handle!=INVALID_HANDLE && closes==27,"bound query stays open");
        Check(SqliteLookup.finish(handle,true,log,"dao","read") && closes==28,"bound caller closes once");
        rowId=6000;
        Check(SqliteBusyTimeout.setBusyTimeout(1,5000,log,"",true),"minimum wait");
        Check(!SqliteBusyTimeout.setBusyTimeout(1,0,log),"no wait must match exactly");
        rowId=0;
        Check(SqliteBusyTimeout.setBusyTimeout(1,0,log),"no wait");
        rowId=60000;
        Check(SqliteBusyTimeout.beginExtended(1,5000,log),"extended wait");
        rowId=5000;
        Check(!SqliteBusyTimeout.finishExtended(1,5000,log,false) && lastSql.EndsWith("5000"),"restore on error");
        Check(!SqliteBusyTimeout.beginExtended(1,5000,log) && lastSql.EndsWith("5000"),"restore after setup failure");
        Check(!SqliteBusyTimeout.finishExtended(1,100,log,true),"restore mismatch");
        columnType=0;
        Check(!SqliteBusyTimeout.readBusyTimeout(1,ref previous,log) && previous==0,"invalid pragma");
        columnType=1;
        int closed=closes;
        code=0;
        Check(SqliteLookup.finishReadBind(11,true,log,"ranks"),"read one");
        code=ERR_DATABASE_NO_MORE_DATA;
        Check(SqliteLookup.finishReadBind(12,false,log,"ranks"),"empty ranks");
        code=5606;
        Check(!SqliteLookup.finishReadBind(13,false,log,"ranks") && closes==closed+3 &&
              log.errors.Contains("5606 conflict=LOCKED"),"failed ranks release and error");
    }
}
"""
        self.assertIn("PASS", run_csharp(code, '[DbCases]::Run(); "PASS"'))

    def test_execute_connection_id_and_transaction_failures(self):
        output = run_csharp(API + production_classes(), '[Checks]::Run(); "PASS"')
        self.assertIn("PASS", output)
