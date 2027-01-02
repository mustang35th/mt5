"""Run the MQL INSERT builder and the DAO column lists against in-memory SQLite."""
import re
import sqlite3
import sys
import unittest
from contextlib import closing
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, extracted_methods, run_csharp
from Common.test_zigzag_elliot_diagnostics import csharp_class

DB = ROOT / "Include/Mstng/Database"


def builder_source():
    """Adapt MQL string functions and local static cache lifetime to the C# fixture."""
    source = csharp_class(DB / "Core/SqliteInsertBuilder.mqh", "SqliteInsertBuilder")
    source = source.replace("static string build(", "public static string build(")
    source = source.replace('static string sequence = "";', "").replace("static int ends[];", "")
    source = source.replace("static string parameters(", """
        static string sequence = "";
        static int[] ends = new int[0];
        static string parameters(""")
    source = re.sub(r"string (\w+)\[\];", r"string[] \1;", source)
    source = source.replace("ArrayResize(ends,", "ArrayResize(ref ends,")
    source = re.sub(r"(StringSplit\(\w+, ',', )(\w+)", r"\1out \2", source)
    source = re.sub(r"StringTrim(Left|Right)\(", r"StringTrim\1(ref ", source)
    return source


def insert_bodies():
    """Extract production statements, including conditional columns, NULLs and conflict clauses."""
    for path in sorted((DB / "Dao").rglob("*.mqh")):
        text = path.read_text(encoding="utf-8-sig")
        for body in re.findall(r"(?ms)^    (?:bool|string) \w+\(.*?^    }", text):
            if "SqliteInsertBuilder::build(" not in body:
                continue
            code = body[body.index("string columns ="):]
            code = re.split(r"ResetLastError\(\);|SqliteReusableRequest request;|return this\.insertRows\(", code, maxsplit=1)[0]
            mapped = re.search(r"string columns = (\w+Mapper)::getInsertColumns\(\);", code)
            if mapped:
                mapper = DB / "Mapper" / path.parent.name / (mapped[1] + ".mqh")
                columns = re.search(r"static string getInsertColumns\(\) \{(.*?)return columns;",
                                    mapper.read_text(encoding="utf-8-sig"), re.S)
                code = code.replace(mapped[0], columns[1])
            code = code.split("\n    }")[0].replace("::", ".")
            code = code.replace("return SqliteInsertBuilder.", "string sql = SqliteInsertBuilder.")
            code = code.replace("return sql;", "")
            tables = re.findall(r'this.tableName = "(\w+)";', text) if "this.tableName" in code else [""]
            flags = re.findall(r"(?:this\.\w+|fromIsCalculated)", code.replace("this.tableName", ""))
            variants = [[False] * len(flags), [True] * len(flags)] if flags else [[]]
            if "this.saveParentWave" in flags:
                variants.append([True, True, False])
            for table in tables:
                for values in variants:
                    sql = code.replace("this.tableName", f'"{table}"')
                    declarations = []
                    for name, value in zip(flags, values, strict=True):
                        flag = name.removeprefix("this.")
                        declarations.append(f"bool {flag} = {str(value).lower()};")
                        sql = sql.replace(name, flag)
                    yield "{ " + " ".join(declarations) + sql + " statements.Add(sql); }"


API = r"""
using System;
using System.Collections.Generic;
public class Api {
    protected static int StringFind(string s,string part,int start=0){return s.IndexOf(part,start);}
    protected static int StringLen(string s){return s.Length;}
    protected static string StringSubstr(string s,int start,int length){return s.Substring(start,length);}
    protected static string IntegerToString(int n){return n.ToString();}
    protected static int ArraySize(int[] a){return a.Length;}
    protected static int ArrayResize(ref int[] a,int n){Array.Resize(ref a,n);return a.Length;}
    protected static int StringSplit(string s,char separator,out string[] a){a=s.Split(separator);return a.Length;}
    protected static void StringTrimLeft(ref string s){s=s.TrimStart();}
    protected static void StringTrimRight(ref string s){s=s.TrimEnd();}
}
public class Fixture {
    public static string[] Run(){
        if(SqliteInsertBuilder.build("test","a,b","b,a")!="" ||
           SqliteInsertBuilder.build("test","a,b","missing")!="")throw new Exception("invalid NULL target");
        var statements=new List<string>();
        BODY
        return statements.ToArray();
    }
}
"""


def generated_statements():
    source = API.replace("BODY", "\n".join(insert_bodies())) + builder_source()
    for folder, name, methods in (
            ("Mapper", "ZigZagElliotTimeFrameMapper", ("getIndicatorInsertColumns", "getEma200InsertColumns",
                                                      "getPriceMovementInsertColumns", "getParentWaveInsertColumns")),
            ("Dao/Outcome", "ZigZagElliotOutcomeRunSql", ("sourceColumns", "sourceUpdates"))):
        unit = (DB / folder / f"{name}.mqh").read_text(encoding="utf-8-sig")
        source += "public class " + name + " {\n" + extracted_methods(unit, methods) + "}\n"
    return run_csharp(source, "[Fixture]::Run()").splitlines()


class SqliteInsertBuilderTests(unittest.TestCase):
    def test_outcome_run_columns_and_h1_constraints(self):
        unit = (DB / "Dao/Outcome/ZigZagElliotOutcomeRunSql.mqh").read_text(encoding="utf-8-sig")
        methods = extracted_methods(unit, ("sourceColumns", "sourceDefinitions"))
        code = "public class Runs {\n" + methods + "\n}"
        result = run_csharp(code, "[Runs]::sourceColumns(); [Runs]::sourceDefinitions($false); "
                                  "[Runs]::sourceDefinitions($true)")
        columns, entry, study = result.splitlines()
        expected = [name.strip() for name in columns.split(",")]
        self.assertEqual(len(expected), 17)
        with closing(sqlite3.connect(":memory:")) as db:
            for name, definitions in (("entry", entry), ("study", study)):
                db.execute(f"CREATE TABLE {name} ({definitions} extra INTEGER)")
                actual = [row[1] for row in db.execute(f"PRAGMA table_info({name})")]
                self.assertEqual(actual, expected + ["extra"])
                insert = f"INSERT INTO {name} ({columns}) VALUES (" + ",".join("?" for _ in expected) + ")"
                values = dict.fromkeys(expected, 1)
                values.update(source_tester_from=0, source_tester_to=0)
                db.execute(insert, tuple(values.values()))
                for field, invalid in (("source_run_id", 0), ("source_tester_from", -1), ("source_tester_to", -1)):
                    row = dict(values, run_key=field)
                    row[field] = invalid
                    if name == "study":
                        with self.assertRaisesRegex(sqlite3.IntegrityError, "CHECK"):
                            db.execute(insert, tuple(row.values()))
                    else:
                        db.execute(insert, tuple(row.values()))

    def test_study_outcome_binds_follow_sql_and_stop_at_first_failure(self):
        dao = (DB / "Dao/Outcome/ZigZagElliotH1StudyOutcomeDao.mqh").read_text(encoding="utf-8-sig")
        bind = extracted_methods(dao, ("bindOutcome",))
        bind = re.sub(r"fromEntity\.(\w+)", r'"\1"', bind)
        code = """
using System;
using System.Collections.Generic;
public class Recorder {
    List<string> fields = new List<string>();
    int failAt;
    bool DatabaseBind(int request, int index, string field) {
        if (request != 1 || index != fields.Count) throw new Exception("bind index");
        fields.Add(field);
        return index != failAt;
    }
""" + bind.replace("ZigZagElliotH1StudyOutcomeEntity", "object") + """
    public string Run(bool calculated, int count) {
        for (failAt = 0; failAt <= count; failAt++) {
            fields.Clear();
            bool ok = bindOutcome(1, null, calculated);
            if (ok != (failAt == count) || fields.Count != Math.Min(failAt + 1, count))
                throw new Exception("unexpected bind count");
        }
        return string.Join(",", fields);
    }
}
"""
        actual = run_csharp(code, "$r = New-Object Recorder; $r.Run($false,10); $r.Run($true,20)").splitlines()
        expected = {}
        for sql in generated_statements():
            match = re.match(r"INSERT INTO zigzag_elliot_h1_study_outcomes \(([^)]+)\) VALUES \(([^)]+)\)", sql)
            if match:
                fields = [name.strip() for name, marker in zip(match[1].split(","), match[2].split(","), strict=True)
                          if marker.strip() != "NULL"]
                expected[len(fields)] = ",".join(fields)
        self.assertEqual([re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", row).lower() for row in actual],
                         [expected[10], expected[20]])

    def test_parameter_order_nulls_and_conflict_updates(self):
        counts = {}
        for sql in generated_statements():
            match = re.fullmatch(r"INSERT INTO (\w+) \(([^)]+)\) VALUES \(([^)]+)\)(.*)", sql)
            self.assertIsNotNone(match, sql)
            table, names, values, suffix = match.groups()
            columns = [name.strip() for name in names.split(",")]
            markers = [value.strip() for value in values.split(",")]
            nulls = set()
            if table.endswith("outcome_runs"):
                nulls.add("completed_at")
                folder = DB / "Dao/Outcome"
                study = table == "zigzag_elliot_h1_study_outcome_runs"
                name = "H1Study" if study else "Entry"
                store = (folder / "ZigZagElliotOutcomeRunStore.mqh").read_text(encoding="utf-8-sig")
                dao = (folder / f"ZigZagElliot{name}OutcomeDao.mqh").read_text(encoding="utf-8-sig")
                shared = store.split("static bool bindSourceRun(", 1)[1].split("\n    }", 1)[0]
                local = dao.split("bool bindRun(", 1)[1].split("\n    }", 1)[0]
                self.assertIn("ZigZagElliotOutcomeRunStore::bindSourceRun(fromRequestHandle, fromEntity, index)", local)
                fields = re.findall(r"fromEntity\.(\w+)", shared + local)
                actual = [re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", field).lower() for field in fields]
                self.assertEqual(actual, [c for c in columns if c != "completed_at"], table)
            if table.endswith("_outcomes") and "NULL" in markers:
                if table.endswith("entry_outcomes"):
                    nulls.update("mfe_pips mfe_r mae_pips mae_r profit_pips profit_r exit_time exit_price bars_held_m1 bars_held_h1".split())
                else:
                    nulls.update("evaluation_end_observation_id evaluation_end_time exit_price gross_profit_pips net_profit_pips gross_profit_atr net_profit_atr mfe_pips mae_pips max_profit_h1_bars".split())
            self.assertEqual(len(columns), len(markers), table)
            self.assertEqual({c for c, m in zip(columns, markers) if m == "NULL"}, nulls)
            bound = [m for m in markers if m != "NULL"]
            self.assertEqual(bound, [f"?{i+1}" for i in range(len(bound))])
            counts.setdefault(table, set()).add(len(bound))
            key = re.search(r"ON CONFLICT\(([^)]+)\)", suffix)
            constraint = f", UNIQUE({key[1]})" if key else ""
            with closing(sqlite3.connect(":memory:")) as conn:
                conn.execute(f"CREATE TABLE {table} ({names}{constraint})")
                params = list(range(1, len(bound) + 1))
                conn.execute(sql, params)
                expected = tuple(None if m == "NULL" else int(m[1:]) for m in markers)
                self.assertEqual(conn.execute(f"SELECT * FROM {table}").fetchall(), [expected], table)
                if key:
                    conn.execute(sql, params)
                    updated = dict(zip(columns, expected, strict=True))
                    if table.endswith("outcome_runs"):
                        if table.endswith("study_outcome_runs"):
                            updated["status"] = "RUNNING"
                        for name in columns:
                            if name.endswith("_count"):
                                updated[name] = 0
                    self.assertEqual(conn.execute(f"SELECT * FROM {table}").fetchall(), [tuple(updated.values())], table)
        self.assertEqual(counts, {
            "zigzag_elliot_alert_corrections": {32},
            "zigzag_elliot_alerts": {79},
            "zigzag_elliot_alert_points": {33},
            "zigzag_elliot_alert_corrected_points": {33},
            "zigzag_elliot_alert_runs": {33},
            "zigzag_elliot_alert_timeframes": {89},
            "zigzag_elliot_alert_corrected_timeframes": {89},
            "zigzag_elliot_observations": {19},
            "zigzag_elliot_observation_timeframes": {87, 96, 108},
            "oscillator_values": {5},
            "zigzag_elliot_entry_outcome_runs": {27},
            "zigzag_elliot_entry_outcomes": {27, 37},
            "zigzag_elliot_h1_study_outcome_runs": {35},
            "zigzag_elliot_h1_study_entries": {44},
            "zigzag_elliot_h1_study_outcomes": {10, 20},
            "currency_strength_pair_votes": {19},
            "currency_strength_results": {30},
            "currency_strength_runs": {14, 15},
        })
