"""SQLite共通処理を実行し、失敗時の後始末とエラーコードを検証する。"""
import re
import sys
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp
from Common.test_zigzag_elliot_diagnostics import csharp_class


def production_classes():
    """既存のC#変換に、DBハンドルと出力引数の変換を追加する。"""
    db = ROOT / "Include/Mstng/Database"
    source = csharp_class(db / "SqliteReusableRequest.mqh", "SqliteReusableRequest")
    source = source.replace("int prepare(", "public int prepare(")
    for name in ("SqliteExecutor", "SqliteConnectionCheck", "SqliteTransaction"):
        source += "\n" + csharp_class(db / f"Core/{name}.mqh", name)
    source = source.replace("static bool ", "public static bool ")
    source = source.replace("Logger &", "Logger ").replace("SqliteReusableRequest &", "SqliteReusableRequest ")
    source = source.replace("SqliteReusableRequest request;", "var request = new SqliteReusableRequest();")
    source = source.replace("long &fromInsertId", "ref long fromInsertId")
    source = source.replace(", fromInsertId, fromLogger", ", ref fromInsertId, fromLogger")
    return re.sub(r", 0, (fromInsertId|isEnabled)\)", r", 0, ref \1)", source)


API = r"""
using System;
public class Logger {
    public string errors="";
    public void error(string method,string message) { errors+=method+" "+message+"\n"; }
}
public class Api {
    protected const int INVALID_HANDLE=-1, ERR_DATABASE_NO_MORE_DATA=99;
    protected static int code,readError,prepares,closes,resets,foreignKeys=1,rollbacks;
    protected static bool failColumn,failCommit,failRollback;
    protected static long rowId=12;
    protected static void ResetLastError(){code=0;}
    protected static int GetLastError(){return code;}
    protected static string StringFormat(string format,params object[] args){return format+" "+string.Join(" ",args);}
    protected static bool DatabaseExecute(int db,string sql){code=11;return db==1;}
    protected static int DatabasePrepare(int db,string sql){return ++prepares;}
    protected static bool DatabaseRead(int request){code=readError;return readError==0;}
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
        Check(!SqliteConnectionCheck.isDatabaseReady(-1,log,"dao","bad handle"),"invalid handle");
        Check(log.errors.Contains("dao bad handle"),"custom diagnostic");
        Check(SqliteConnectionCheck.enableForeignKeys(1,log,"dao"),"foreign keys");
        foreignKeys=0;
        Check(!SqliteConnectionCheck.enableForeignKeys(1,log,"dao") && closes==2,"foreign keys off");
        prepares=closes=0;
        Check(!SqliteExecutor.executeSql(-1,"sql","update",log,"caller"),"execute failure");
        Check(log.errors.Contains("caller DatabaseExecute failed.") && log.errors.Contains("update 11"),"operation");
        readError=ERR_DATABASE_NO_MORE_DATA;
        Check(SqliteExecutor.executeRequest(log,1,"caller","write"),"write without rows");
        readError=17;
        Check(!SqliteExecutor.executeRequest(log,1,"caller","write"),"read error");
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
        Check(SqliteTransaction.commitMigration(1,log,"migration") && rollbacks==0,"migration");
        failCommit=true;
        Check(!SqliteTransaction.commit(1,log,"save") && rollbacks==0,"caller owns rollback");
        Check(SqliteTransaction.rollback(1,log,"save") && rollbacks==1,"explicit rollback");
        failRollback=true;log.errors="";
        Check(!SqliteTransaction.commitMigration(1,log,"migration") && rollbacks==2,"migration rollback");
        Check(log.errors.Contains("Rollback failed. error=%d 55") && log.errors.EndsWith("error=%d 44\n"),
              "preserve both failures");
    }
}
"""


class SqliteCoreTests(unittest.TestCase):
    def test_point_insert_rebinds_all_values_and_recovers_after_failures(self):
        db = ROOT / "Include/Mstng/Database"
        dao = (db / "Dao/Alert/ZigZagElliotAlertPointDao.mqh").read_text(encoding="utf-8-sig")
        mapper = (db / "Mapper/Alert/ZigZagElliotAlertPointMapper.mqh").read_text(encoding="utf-8-sig")
        bind = method(mapper, "bindEntity")
        fields = re.findall(r"index\+\+, fromEntity\.(\w+)\)", bind)
        self.assertEqual(len(set(fields)), 33)
        # 各列を行固有の整数で代用し、同じリクエストへの全列再設定を検証する。
        values = "".join(f"public int {field}{{get{{return seed+{i};}}}}" for i, field in enumerate(fields))
        insert = method(dao, "insert").replace("::", ".").replace("__FUNCTION__", '"insert"')
        insert = insert.replace("getLastInsertId(fromEntity.id)", "getLastInsertId(ref fromEntity.id)")
        last = method(dao, "getLastInsertId").replace("::", ".").replace("__FUNCTION__", '"id"')
        last = last.replace(", fromInsertId,", ", ref fromInsertId,")
        core = production_classes().replace("int getHandle()", "public int getHandle()")
        api = API.replace("resets++;return true;", "resets++;return !failReset;")
        api = api.replace("protected static bool failColumn", "protected static bool failReset,failColumn")
        code = api + core + r"""
public class Point {public long id;public int seed;""" + values + r"""}
public class ZigZagElliotAlertPointMapper : Api {
 public static int seed,binds,failAt=-1;
 static bool DatabaseBind(int handle,int index,int value){
  if(value!=seed+index || index!=binds++)throw new Exception("stale or skipped field");
  return index!=failAt;
 }
 public static bool bindEntity(int fromRequestHandle,Point fromEntity){""" + bind + r"""}
}
public class Points : Api {
 int databaseHandle=1;
 Logger logger=new Logger();
 SqliteReusableRequest insertRequest=new SqliteReusableRequest(),idRequest=new SqliteReusableRequest();
 int builds;
 bool isDatabaseReady(string name){return true;}
 string buildInsertSql(){builds++;return "INSERT";}
 bool insert(Point fromEntity){""" + insert + r"""}
 bool getLastInsertId(ref long fromInsertId){""" + last + r"""}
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
        self.assertIn("PASS", run_csharp(code, "[Points]::Run()"))

    def test_execute_connection_id_and_transaction_failures(self):
        output = run_csharp(API + production_classes(), '[Checks]::Run(); "PASS"')
        self.assertIn("PASS", output)
