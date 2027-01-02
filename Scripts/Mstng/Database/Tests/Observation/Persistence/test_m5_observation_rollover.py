"""Exercise MQL calendar, annual queue routing and panel ranges with deterministic DB doubles."""
from contextlib import closing
import json
import re
import shutil
import sqlite3
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[6]
OBS = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation"
CTRL = OBS / "ElliotObservationAllControllerBase.mqh"


def method(path, name, args):
    source = path.read_text(encoding="utf-8-sig")
    match = re.search(r"^    (?:static )?\w+ \*?" + name + r"\([^)]*\) \{", source, re.M)
    body = source[match.end():].split("\n    }", 1)[0]
    body = body.replace("delete store;", "store = null;").replace("::", ".").replace("MqlDateTime ", "let ")
    body = re.sub(r"\b(?:int|bool|datetime|ulong|ObservationYearStore) \*?(\w+) =", r"let \1 =", body)
    body = body.replace("M5ObservationRefresh part = fromRefresh;", "let part = {...fromRefresh};")
    body = body.replace("M5ObservationReadSource source;", "let source = new M5ObservationReadSource();")
    body = body.replace("M5ObservationSummary rows[];", "let rows = [];")
    return f"{name}({args}) {{\n{body}\n}}\n"


def run_fixture(script, cwd=None):
    calendar = ROOT / "Include/Mstng/Database/DatabaseYear.mqh"
    js = """
const assert=require('node:assert/strict'),NULL=null,__FUNCTION__='year';
const TimeToStruct=(seconds,parts)=>{parts.year=new Date(seconds*1000).getUTCFullYear();return true};
const StructToTime=parts=>Date.UTC(parts.year,parts.mon-1,parts.day)/1000;
const MathMin=Math.min,IntegerToString=String,ArraySize=a=>a.length,ArrayResize=(a,n)=>a.length=n;
const midnight=Date.UTC(2027,0,1)/1000;
class DatabaseYear {
"""
    for name, args in [("validStart", "fromYear"), ("resolve", "fromBar,fromStart"),
                       ("resolveEnd", "fromEnd,fromStart,fromExclusive"),
                       ("endOfRange", "fromYear,fromStart,fromEnd"), ("path", "fromFile,fromYear")]:
        js += "static " + method(calendar, name, args)
    result = subprocess.run(["node", "-"], input=js + "}\n" + script, text=True,
                            capture_output=True, encoding="utf-8", timeout=10, cwd=cwd)
    if result.returncode:
        raise AssertionError(result.stderr)
    return result.stdout


@unittest.skipUnless(shutil.which("node"), "Node.js is required")
class ObservationRolloverTest(unittest.TestCase):
    def test_calendar(self):
        run_fixture(r"""
const Y=DatabaseYear;
assert.equal(Y.resolve(midnight-300,2027),0);
assert.equal(Y.resolve(midnight,2027),2027);
assert.equal(Y.resolve(midnight,0),0);
assert.equal(Y.resolve(0,2027),-1);
assert.equal(Y.resolveEnd(midnight,1970,false),2027);
assert.equal(Y.resolveEnd(midnight,1970,true),2026);
assert.equal(Y.resolveEnd(midnight,2027,true),0);
assert.equal(Y.resolveEnd(midnight+1,2027,true),2027);
assert.equal(Y.resolveEnd(midnight,0,true),0);
assert.equal(Y.path('old.sqlite',0),'old.sqlite');
assert.equal(Y.path('fx\\data.sqlite',2027),'2027\\fx\\data.sqlite');
assert.equal(Y.endOfRange(0,2027,midnight+300),midnight);
assert.equal(Y.endOfRange(2028,2027,Date.UTC(2030,0,1)/1000),Date.UTC(2029,0,1)/1000);
assert.equal(Y.validStart(0),false);
""")

    def test_year_files_and_cross_year_read_with_sqlite(self):
        database = ROOT / "Include/Mstng/Database"
        calendar = database / "DatabaseYear.mqh"
        resolver = database / "CurrencyStrengthDatabaseFileResolver.mqh"
        defaults = (database / "ZigZagElliotDatabaseDefaults.mqh").read_text(encoding="utf-8-sig")
        names = dict(re.findall(r'#define ZZE_DATABASE_(\w+) "([^"]+)"', defaults))
        files = [names[key] for key in ("ALERT", "M5_OBSERVATION", "CORRECTION_LIVE")]
        shared = (database / "DatabaseYearDefaults.mqh").read_text(encoding="utf-8-sig")
        first = int(re.search(r"#define MSTNG_DATABASE_FIRST_FOLDER_YEAR (\d+)", shared).group(1))
        self.assertEqual(first, 2027)
        strength = (database / "CurrencyStrengthDatabaseDefaults.mqh").read_text(encoding="utf-8-sig")
        base = re.search(r'#define CURRENCY_STRENGTH_DATABASE_FILE "([^"]+)"', strength).group(1)
        split = re.search(r"#define CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR (true|false)", strength).group(1)
        routes = f"const first={first},MSTNG_DATABASE_FIRST_FOLDER_YEAR=first,base={json.dumps(base)},splitByYear={split};\n"
        prepare = method(calendar, "prepareFolder", "fromYear,fromCommon,fromBaseFile=''")
        prepare = prepare.replace("string ", "let ").replace("StringReplace(file,", "file=file.replaceAll(")
        routes += "DatabaseYear.prepareFolder = function " + prepare + ";\n"
        for name, args in [("findLastCharacterPosition", "fromText,fromSearchText"),
                           ("findLastSeparatorPosition", "fromText"), ("getYear", "fromTime"),
                           ("resolveFileNameForYear", "fromBaseFileName,fromYear,fromResolvedFileName"),
                           ("resolveFileName", "fromBaseFileName,fromSplitByYear,fromM5BarTime,fromResolvedFileName")]:
            body = method(resolver, name, args).replace("string yearSuffix =", "let yearSuffix =")
            routes += "function " + body.replace("fromResolvedFileName =", "fromResolvedFileName.value =")
        paths_header = database.parent / "Common/File/CommonFilePaths.mqh"
        for key, value in re.findall(r'^#define (MSTNG_\w+) (.+)$', paths_header.read_text(encoding="utf-8-sig"), re.M):
            routes += "const " + key + "=" + value.replace(' "', ' + "') + ";\n"
        routes += "function " + method(paths_header, "prepareDirectory", "fromDirectory,fromCommon")
        prepare = method(paths_header, "prepareStrength", "fromFile,fromCommon")
        prepare = prepare.replace("string file", "let file").replace("StringReplace(file,", "file=file.replaceAll(")
        routes += "const CommonFilePaths={" + prepare.replace('DIRECTORY "', 'DIRECTORY + "') + "};\n"
        routes += "function " + method(paths_header, "prepareVerification", "fromCommon")
        routes += "CommonFilePaths.prepareVerification=prepareVerification;\n"
        destination = database / "DatabaseDestination.mqh"
        for key, value in re.findall(r'^#define (CURRENCY_STRENGTH_DATABASE_\w+) (.+)$', strength, re.M):
            routes += "const " + key + "=" + value.replace(' "', ' + "') + ";\n"
        for key, value in re.findall(r'(\w+_DB_\w+) = (\d+)', destination.read_text(encoding="utf-8-sig")):
            routes += f"const {key}={value};\n"
        routes += "function " + method(destination, "resolve", "fromStandard,fromTarget,fromTester").replace(
            'DIRECTORY "', 'DIRECTORY + "')
        routes += "function " + method(destination, "strength", "fromTarget,fromTester").replace(
            "strength(", "strengthFile(")
        routes += "function " + method(destination, "prepareWriter", "fromTarget,fromTester,fromCommon")
        presets = ROOT / "Scripts/Mstng/Strength/BacktestPresets"
        for mode in ("Pilot", "Build"):
            preset = (presets / f"CurrencyStrengthElliot.{mode}.set").read_text(encoding="utf-16")
            self.assertNotIn("databaseFileName=", preset)
            target = int(re.search(r"^strengthTesterTarget=(\d+)$", preset, re.M)[1])
            name = f"Temp\\{mode}\\mstng-currency-strength-{mode.lower()}.sqlite"
            routes += f"const {mode}=strengthFile({target},true);assert.equal({mode},{json.dumps(name)});\n"
            routes += f"assert.equal(strengthFile({target},false),'');\n"
        service = database / "Service/CurrencyStrengthYearlyPersistenceService.mqh"
        writer = method(service, "openFor", "fromM5BarTime")
        writer = writer.replace("string resolvedFileName", "let resolvedFileName")
        writer = writer.replace("CurrencyStrengthDatabaseContext *", "let ").replace("delete ", "void ")
        writer = writer.replace('let resolvedFileName = "";', 'let dest = {};')
        writer = re.sub(r"fromM5BarTime,\s+resolvedFileName", "fromM5BarTime, dest", writer)
        writer = writer.replace("resolvedFileName", "dest.value")
        routes += "class Writer {\n" + writer + "}\n"
        routes += "const files=" + json.dumps(files) + ";\n" + r"""
const fs=require('node:fs'),FILE_COMMON=1,created=[];
const FolderCreate=(name,flags)=>{
 assert.match(name,/^(202[78](\\dir\.v1(\\nested)?)?|(2027\\)?Temp(\\(Pilot|Build|Verification))?)$/);
 created.push([name,flags]);fs.mkdirSync(name.replaceAll('\\','/'),{recursive:true});
};
const CurrencyStrengthDatabaseFileResolver={getYear,resolveFileName,resolveFileNameForYear};
class CurrencyStrengthDatabaseContext {
 constructor(file){this.file=file}
 open(){return fs.existsSync(require('node:path').win32.dirname(this.file).replaceAll('\\','/'))}
 isReady(){return true}
}
const writer=Object.assign(new Writer(),{baseFileName:base,splitByYear,useCommonFolder:true,
 context:null,maximumOpenedYear:0,logger:{info(){}}});
const StringFind=(s,t,i=0)=>s.indexOf(t,i),StringSubstr=(s,i,n)=>s.substr(i,n);
const StringFormat=(format,y)=>format.replace('%04d',String(y));
const strength=(bar,name=base)=>{
 const file={};assert(resolveFileName(name,splitByYear,bar,file));return file.value;
};
assert.equal(strength(midnight,'custom.sqlite'),'2027\\custom.sqlite');
assert.equal(strength(midnight-300,'dir.v1\\custom'),'dir.v1\\custom-2026');
assert.equal(strength(midnight,'dir.v1\\custom'),'2027\\dir.v1\\custom');
const fixed={};assert(resolveFileName(base,false,midnight,fixed));assert.equal(fixed.value,base);
assert.equal(DatabaseYear.path('custom.sqlite',DatabaseYear.resolve(midnight,first)),'2027\\custom.sqlite');
const next=Date.UTC(2028,0,1)/1000;
for(const bar of [midnight-300,midnight,midnight+300,next-300,next]){
 const year=DatabaseYear.resolve(bar,first);
 assert(writer.openFor(bar));
 assert.equal(writer.activeFileName,strength(bar));
 console.log(JSON.stringify([bar,...files.map(f=>DatabaseYear.path(f,year)),writer.activeFileName]));
}
assert.deepEqual(created,[['2027',1],['2028',1]]);
writer.useCommonFolder=false;
writer.baseFileName='dir.v1/nested/custom.sqlite';
assert(writer.openFor(midnight));
assert.deepEqual(created.slice(2),[['2027',0],['2027\\dir.v1',0],['2027\\dir.v1\\nested',0]]);
writer.splitByYear=false;
writer.baseFileName='fixed.sqlite';
assert(writer.openFor(midnight));
assert.equal(writer.activeFileName,writer.baseFileName);
assert.equal(created.length,5);
writer.useCommonFolder=true;
writer.splitByYear=true;
const verification=strengthFile(STRENGTH_DB_VERIFICATION,true);
assert.equal(verification,'Temp\\Verification\\'+base);
assert.equal(strengthFile(STRENGTH_DB_STANDARD,true),base);
assert.equal(strengthFile(STRENGTH_DB_VERIFICATION,false),base);
assert.equal(strengthFile(99,true),'');
for(const name of files){
 assert.equal(resolve(name,TESTER_DB_STANDARD,true),name);
 assert.equal(resolve(name,TESTER_DB_VERIFICATION,false),name);
 assert.equal(resolve(name,TESTER_DB_VERIFICATION,true),'Temp\\Verification\\'+name);
 assert.equal(resolve(name,99,true),'');
}
prepareWriter(TESTER_DB_STANDARD,true,true);
prepareWriter(TESTER_DB_VERIFICATION,false,true);
assert.equal(created.length,5);
for(const name of [Pilot,Build,verification]){
 writer.baseFileName=name;
 assert(writer.openFor(midnight-300));
 assert.equal(writer.activeFileName,name.replace('.sqlite','-2026.sqlite'));
 assert(writer.openFor(midnight));
 assert.equal(writer.activeFileName,'2027\\'+name);
}
prepareWriter(TESTER_DB_VERIFICATION,true,false);
assert.deepEqual(created.slice(-2),[['Temp',0],['Temp\\Verification',0]]);
"""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            rows = [json.loads(line) for line in run_fixture(routes, root).splitlines()]
            self.assertEqual([item.name for item in sorted(root.iterdir())], ["2027", "2028", "Temp"])
            for (bar, *paths), year in zip(rows, (2026, 2027, 2027, 2027, 2028), strict=True):
                prefix = "" if year == 2026 else f"{year}\\"
                strength_path = "mstng-currency-strength-2026.sqlite" if year == 2026 else prefix + base
                self.assertEqual(paths, [prefix + f for f in files] + [strength_path])
                for path in paths:
                    with closing(sqlite3.connect(root / path.replace("\\", "/"))) as db:
                        db.execute("CREATE TABLE IF NOT EXISTS bars (bar INTEGER PRIMARY KEY)")
                        db.execute("INSERT INTO bars VALUES (?)", (bar,))
                        db.commit()

            # Resolve the visible half-open interval again from the reader, including the legacy DB.
            search = database / "DatabaseYearSearch.mqh"
            reader = "class Search {\n" + method(search, "initialize", "fromFirst,fromStart,fromEnd,fromRun,fromPinned,fromNow")
            reader += method(search, "next", "") + "}\n"
            reader += f"const first={first};\n" + r"""
const cursor=new Search(),end=Date.UTC(2028,0,1)/1000;
cursor.initialize(first,midnight-300,end,0,-1,end);
for(let y=cursor.next();y>=0;y=cursor.next())console.log(y);
"""
            years = [int(line) for line in run_fixture(reader).splitlines()]
            self.assertEqual(years, [2027, 0])
            groups = [[root / str(y) / name if y else root / name for y in reversed(years)] for name in files]
            groups.append([root / "mstng-currency-strength-2026.sqlite", root / "2027" / base])
            for paths in groups:
                found = []
                for path in paths:
                    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as db:
                        found.extend(bar for bar, in db.execute("SELECT bar FROM bars ORDER BY bar"))
                self.assertEqual(found, [row[0] for row in rows[:-1]])

    def test_mixed_quotes_recovery_and_lock_release(self):
        methods = method(CTRL, "executeYearly", "") + method(CTRL, "captureByYear", "fromIndex")
        methods += method(CTRL, "getYearStore", "fromYear")
        run_fixture("""
const int=Math.trunc,log=[],stores=[],GetTickCount64=()=>1,StringFormat=()=>'',events=[];
let frozen=true;
class ObservationYearStore {
 constructor(){this.writer=[];this.corrections={droppedCount:()=>0};this.capture={configure(){},
   capturePendingObservation:i=>this.writer.push(i)}}
 initialize(year){this.year=year;}
 ensureOwner(){return true}
 empty(){return !this.writer.length;}
 drain(symbols,timing,logger,status,previous){
   events.push([this.year,previous]);
   if(frozen && this.year===0)return;
   for(const i of this.writer)log.push([this.year,i]);
   this.writer=[];
 }
}
class Controller {
 constructor(){
 this.observationProfile={isM5:()=>true};this.firstYear=2027;this.retiredDrops=0;this.settings={queueCapacity:28};
 this.yearStores={Total:()=>stores.length,At:i=>stores[i],Insert:(s,i)=>stores.splice(i,0,s),
   Delete:i=>events.push(['closed',stores.splice(i,1)[0].year])};
 this.database={ensureExecutionSource:()=>true};this.testerGate={isPersistenceAllowed:()=>true};
 this.logger={info(){}};this.cycleTiming={begin(){}};
 this.symbols={pendingAnalysisAnchorBarTimes:[midnight,midnight-300,midnight+300]};
 }
 processSymbols(){for(let i=0;i<this.symbols.pendingAnalysisAnchorBarTimes.length;i++)this.captureByYear(i)}
 reportCycle(){}
""" + methods + """
}
let ctrl=new Controller();
ctrl.executeYearly();
assert.deepEqual(log,[[2027,0],[2027,2]]);
assert.deepEqual(events,[[2027,false],[0,true]]);
assert.equal(stores.length,2);
ctrl.symbols.pendingAnalysisAnchorBarTimes=[];
frozen=false;ctrl.executeYearly();
assert.deepEqual(log[2],[0,1]);
assert.deepEqual(events.at(-1),['closed',0]);
assert.equal(stores[0].year,2027);
stores.length=0;log.length=0;
let h1=new Controller();
h1.observationProfile.isM5=()=>false;
h1.symbols.pendingAnalysisAnchorBarTimes=[midnight-3600,midnight];
h1.executeYearly();
assert.deepEqual(log,[[2027,1],[0,0]]);
""")

    def test_history_search_and_pinned_run(self):
        source = ROOT / "Include/Mstng/Database/DatabaseYearSearch.mqh"
        methods = method(source, "initialize", "fromFirst,fromStart,fromEnd,fromRun,fromPinned,fromNow")
        methods += method(source, "next", "")
        run_fixture("class Search {\n" + methods + """
}
const years=(start=0,end=0,run=0,pinned=-1,first=2027)=>{
 const cursor=new Search();
 cursor.initialize(first,start,end,run,pinned,Date.UTC(2028,0,2)/1000);
 return Array.from({length:4},()=>cursor.next());
};
assert.deepEqual(years(),[2028,2027,0,-1]);
assert.deepEqual(years(midnight),[2028,2027,-1,-1]);
assert.deepEqual(years(0,midnight),[0,-1,-1,-1]);
assert.deepEqual(years(midnight,0,7),[2027,-1,-1,-1]);
assert.deepEqual(years(0,0,7,0),[0,-1,-1,-1]);
assert.deepEqual(years(0,0,0,-1,0),[0,-1,-1,-1]);
""")

    def test_history_refresh_deadline_and_missing_year(self):
        database = ROOT / "Include/Mstng/Database"
        state = database / "DatabaseYearReadState.mqh"
        search = database / "DatabaseYearSearch.mqh"
        methods = method(search, "initialize", "fromFirst,fromStart,fromEnd,fromRun,fromPinned,fromNow")
        methods += method(search, "next", "")
        methods += method(search, "nextFile", "fromBaseFile,fromCommon,fromPath").replace("fromPath =", "fromPath.value =").replace(
            "exists(fromPath,", "exists(fromPath.value,")
        checks = method(state, "reset", "") + method(state, "shouldReload", "fromFirst,fromRun,fromEnd,fromEditing=false")
        checks += method(state, "nextAfterRead", "fromSearch,fromYear,fromCount,fromBaseFile,fromCommon,fromPath")
        configure = method(database / "DatabaseYear.mqh", "configure", "fromEnabled,fromFirst,fromResolved")
        configure = configure.replace("fromResolved =", "fromResolved.value =").replace("!validStart(", "!this.validStart(")
        run_fixture("class Search {\n" + methods + "}\nclass State {\n" + checks + "}\nclass Y extends DatabaseYear {static " + configure + r"""
}
let tick=10, server=midnight;
const GetTickCount64=()=>tick,TimeCurrent=()=>server;
const resolved={};
assert(Y.configure(false,0,resolved));assert.equal(resolved.value,0);
assert(!Y.configure(true,1969,resolved));assert(!Y.configure(true,3001,resolved));
assert(Y.configure(true,2027,resolved));assert.equal(resolved.value,2027);
const state=new State();state.reset();state.selectedYear=0;
assert(!state.shouldReload(0,0,0));assert(!state.shouldReload(2027,5,0));
assert(!state.shouldReload(2027,0,midnight));assert(!state.shouldReload(2027,0,0,true));
assert(state.shouldReload(2027,0,0));tick+=59999;assert(!state.shouldReload(2027,0,0));
tick++;assert(state.shouldReload(2027,0,0));state.selectedYear=2027;
tick+=60000;assert(!state.shouldReload(2027,0,0));
const path={},search=new Search();
DatabaseYear.exists=(file,common)=>common && file==='2027\\a';
search.initialize(2027,0,0,0,-1,Date.UTC(2028,0,1)/1000);
assert.equal(search.nextFile('a',true,path),2027);assert.equal(path.value,'2027\\a');
assert.equal(search.nextFile('a',true,path),-1);
search.initialize(0,0,0,0,-1,midnight);
assert.equal(search.nextFile('a',false,path),0);assert.equal(path.value,'a');
DatabaseYear.exists=()=>true;
search.initialize(2027,0,0,0,-1,Date.UTC(2028,0,1)/1000);
assert.equal(search.nextFile('a',true,path),2028);
assert.equal(state.nextAfterRead(search,2028,0,'a',true,path),2027);
assert.equal(state.selectedYear,2027,'selection is not committed while fallback is pending');assert.equal(path.value,'2027\\a');
assert.equal(state.nextAfterRead(search,2027,1,'a',true,path),-1);
assert.equal(state.selectedYear,2027);assert.equal(path.value,'2027\\a');
assert.equal(search.next(),0);
assert.equal(state.nextAfterRead(search,0,0,'a',true,path),-1);
assert.equal(state.selectedYear,0);
""")

    def test_history_year_fallback_stops_on_errors_and_recovers(self):
        database = ROOT / "Include/Mstng/Database"
        search = database / "DatabaseYearSearch.mqh"
        state = database / "DatabaseYearReadState.mqh"
        search_methods = method(search, "initialize", "fromFirst,fromStart,fromEnd,fromRun,fromPinned,fromNow")
        search_methods += method(search, "next", "")
        search_methods += method(search, "nextFile", "fromBaseFile,fromCommon,fromPath").replace(
            "fromPath =", "fromPath.value =").replace("exists(fromPath,", "exists(fromPath.value,")
        state_methods = method(state, "reset", "") + method(
            state, "nextAfterRead", "fromSearch,fromYear,fromCount,fromBaseFile,fromCommon,fromPath")
        state_methods += method(state, "shouldReload", "fromFirst,fromRun,fromEnd,fromEditing=false")
        for folder, action in [("ZigZagElliotAlertHistory", "loadYearMarkers"),
                               ("ZigZagElliotCorrectionHistory", "loadYearIndex")]:
            with self.subTest(controller=folder):
                controller = OBS.parents[1] / folder / (folder + "Controller.mqh")
                body = method(controller, action, "")
                body = body.replace("DatabaseYearSearch search;", "let search=new Search();")
                body = body.replace('string path = "";', 'let path = {};').replace("string opened", "let opened")
                body = body.replace("opened = path;", "opened = path.value;")
                run_fixture("class Search {\n" + search_methods + "}\nclass State {\n" + state_methods + r"""
}
const TimeCurrent=()=>Date.UTC(2028,0,1)/1000, GetTickCount64=()=>tick;
const latest='2028\\a',previous='2027\\a',files=new Map(),opened=[],reviews=[];
let tick=1,current='';
DatabaseYear.exists=name=>files.has(name);
function open(path){current=path.value;opened.push(current);return files.get(current)!=='openError'}
class Controller {
 constructor(){
  this.config={firstYear:2027,databaseFileName:'a',useCommonFolder:true,runId:0};
  this.firstYear=2027;this.fileName='a';this.common=true;this.startTime=this.endTime=this.runFilter=0;
  this.yearState=new State();this.yearState.reset();
  this.items=this.alertIds=[];
  const read=()=>{
   if(files.get(current)==='readError')return false;
   this.items.length=files.get(current);return true;
  };
  this.database={close(){},openReader:open,loadIndex:read};
  this.reader={open,selectMarkers:read};
  this.review={configure:name=>reviews.push(name)};
 }
""" + body + r"""
}
const ctrl=new Controller(),load=()=>{opened.length=0;reviews.length=0;return ctrl.""" + action + r"""()};
assert(!load());assert.deepEqual(opened,[]);
files.set(previous,1);assert(load());assert.equal(ctrl.yearState.selectedYear,2027);
files.set(latest,0);assert(load());assert.deepEqual(opened,[latest,previous]);
assert.equal(ctrl.yearState.selectedYear,2027);
if(ctrl.loadYearMarkers)assert.deepEqual(reviews,[previous]);
for(const failure of ['openError','readError']){
 files.set(latest,failure);
 assert(!load());assert.deepEqual(opened,[latest]);assert.deepEqual(reviews,[]);
 assert.equal(ctrl.yearState.selectedYear,2027);
 files.set(latest,0);files.set(previous,failure);
 assert(!load());assert.deepEqual(opened,[latest,previous]);assert.deepEqual(reviews,[]);
 assert.equal(ctrl.yearState.selectedYear,2027);
 tick+=60000;assert(ctrl.yearState.shouldReload(2027,0,0),'retry after failed fallback');
 files.set(previous,1);assert(load());assert.equal(ctrl.yearState.selectedYear,2027);
}
files.set(latest,1);ctrl.config.runId=ctrl.runFilter=7;
assert(load());assert.deepEqual(opened,[previous]);
ctrl.config.runId=ctrl.runFilter=0;
assert(load());assert.deepEqual(opened,[latest]);assert.equal(ctrl.yearState.selectedYear,2028);
if(ctrl.loadYearMarkers)assert.deepEqual(reviews,[latest]);
""")

    def test_alert_pending_snapshot_stays_in_previous_database(self):
        source = OBS.parent / "Alert/Mtf3In3AlertController.mqh"
        methods = method(source, "selectYear", "fromBar") + method(source, "retryPendingSnapshotIfDue", "")
        methods = methods.replace("Mtf3In3AlertDatabaseSession *", "let ").replace("delete selected;", "selected=null;")
        run_fixture("""
const sessions=[],retries=[];
DatabaseYear.prepareFolder=()=>{};
class Mtf3In3AlertDatabaseSession {
 initialize(){this.pending=true}
 retryPendingSnapshotIfDue(){retries.push(this.year)}
 hasPending(){return this.pending}
}
class Controller {
 constructor(){
  this.databaseSession={year:-1};this.config={alertFirstYear:2027};this.baseFile='a.sqlite';
  this.logger={info(){}};this.signalRestorer={configureYear(){}};
  this.yearSessions={Total:()=>sessions.length,At:i=>sessions[i],Add:s=>sessions.push(s),Delete:i=>sessions.splice(i,1)};
 }
 initializeDatabase(){this.databaseSession.file=this.config.mtf3In3AlertDatabaseFileName}
""" + methods + r"""
}
const ctrl=new Controller();
assert(ctrl.selectYear(midnight-300));
assert(ctrl.selectYear(midnight));
assert.deepEqual(sessions.map(s=>s.file),['a.sqlite','2027\\a.sqlite']);
ctrl.retryPendingSnapshotIfDue();
assert.deepEqual(retries,[2027,0]);
assert.equal(sessions.length,2);
sessions[0].pending=false;
ctrl.retryPendingSnapshotIfDue();
assert.deepEqual(sessions.map(s=>s.year),[2027]);
assert.equal(ctrl.databaseSession,sessions[0]);
""")

    def test_signal_count_across_years_and_read_failure(self):
        source = OBS.parent / "Alert/Mtf3In3AlertSignalRestorer.mqh"
        code = method(source, "includePrevious", "fromMarket,fromRun,fromReference,fromIsBuy,fromCount")
        code = code.replace("string fileName =", "let fileName =").replace("SqliteDatabase previous(",
            "let previous=new SqliteDatabase(").replace("ZigZagElliotAlertDao dao(", "let dao=new ZigZagElliotAlertDao(")
        code = code.replace("let saved = 0;", "let saved = {};")
        code = code.replace("fromCount = MathMax(fromCount, saved)",
                            "fromCount.value = MathMax(fromCount.value, saved.value)")
        run_fixture(r"""
const files=new Map([['a',5],['2027\\a',3]]),opened=[],MathMax=Math.max,TimeCurrent=()=>midnight+1;
DatabaseYear.exists=name=>files.has(name);
class SqliteDatabase {
 constructor(name){this.name=name}
 openReadOnly(){opened.push(this.name);return files.get(this.name)>=0}
 getHandle(){return this.name}
}
class ZigZagElliotAlertDao {
 constructor(name){this.name=name}
 loadAlertSignalCount(server,login,symbol,frame,reference,side,now,out){
  assert.deepEqual([server,login,symbol,frame,side],['s',2,'USDJPY',5,true]);
  out.value=files.get(this.name);return true;
 }
}
class Restorer {
 constructor(){this.baseFile='a';this.firstYear=2027;this.year=2028}
""" + code + r"""
}
const restorer=new Restorer(),count={value:2};
const check=time=>restorer.includePrevious({symbolName:'USDJPY',timeFrame:5},{sourceServer:'s',sourceLogin:2},time,true,count);
assert(check(midnight-300));
assert.deepEqual(opened,['a','2027\\a']);
assert.equal(count.value,5);
opened.length=0;files.set('2027\\a',-1);
assert(!check(midnight));
assert.deepEqual(opened,['2027\\a']);
files.delete('2027\\a');
assert(check(midnight));
assert.equal(count.value,5);
""")

    def test_display_routes_selected_and_adjacent_years(self):
        read = method(OBS / "Display/M5ObservationDisplayRead.mqh", "readYearRanges",
                      "fromRefresh,fromSaved,fromError")
        select = method(OBS / "Read/M5ObservationReadSource.mqh", "selectYear", "fromYear")
        run_fixture("""
class M5ObservationReadSource {
 prepare(){this.fileName='obs';this.correctionFile='fix'}
""" + select + """
}
const M5ObservationCorrectionUpdater={applyToDisplayIfDue(){}};
class Reader {
 constructor(){this.firstYear=2027;this.marketContext={symbolName:'USDJPY'};this.config={m5ObservationReadLegacy:true};}
 readObservations(source,part,rows){
  this.active=source.fileName;part.selectedRunId=10;
  return this.readAdjacentYear(source,part,rows);
 }
 readAdjacentYear(source,part,rows){
  rows.push([source.fileName,source.correctionFile,part.startTime,part.endTime]);return true;
 }
""" + read + r"""
}
let reader=new Reader();
const expected=[['obs','fix',midnight-300,midnight],['2027\\obs','2027\\fix',midnight,midnight+300]];
for(const year of [0,2027,0,2027]){
 const refresh={startTime:midnight-300,endTime:midnight+300,knownTime:midnight+300,reuseRange:{clear(){}}};
 reader.selectedYear=year;
 const rows=[];
 assert(reader.readYearRanges(refresh,rows,''));
 assert.equal(reader.active,year?'2027\\obs':'obs');
 assert.deepEqual(rows,expected);
 assert.equal(refresh.selectedRunId,10);
}
""")
