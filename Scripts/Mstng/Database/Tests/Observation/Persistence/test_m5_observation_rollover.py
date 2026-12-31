"""Exercise MQL calendar, annual queue routing and panel ranges with deterministic DB doubles."""
import re
import shutil
import subprocess
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[6]
OBS = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation"
CTRL = OBS / "H1/H1ElliotObservationAllController.mqh"


def method(path, name, args):
    source = path.read_text(encoding="utf-8-sig")
    match = re.search(r"^    (?:static )?\w+ \*?" + name + r"\([^)]*\) \{", source, re.M)
    body = source[match.end():].split("\n    }", 1)[0]
    body = body.replace("delete store;", "store = null;").replace("::", ".").replace("MqlDateTime ", "let ")
    body = re.sub(r"\b(?:int|bool|datetime|ulong|M5ObservationYearStore) \*?(\w+) =", r"let \1 =", body)
    body = body.replace("M5ObservationRefresh part = fromRefresh;", "let part = {...fromRefresh};")
    body = body.replace("M5ObservationReadSource source;", "let source = new M5ObservationReadSource();")
    body = body.replace("M5ObservationSummary rows[];", "let rows = [];")
    return f"{name}({args}) {{\n{body}\n}}\n"


def run_fixture(script):
    calendar = OBS / "M5ObservationYear.mqh"
    js = """
const assert=require('node:assert/strict'),NULL=null,__FUNCTION__='year';
const TimeToStruct=(seconds,parts)=>{parts.year=new Date(seconds*1000).getUTCFullYear();return true};
const StructToTime=parts=>Date.UTC(parts.year,parts.mon-1,parts.day)/1000;
const MathMin=Math.min,IntegerToString=String,ArraySize=a=>a.length,ArrayResize=(a,n)=>a.length=n;
const midnight=Date.UTC(2027,0,1)/1000;
class M5ObservationYear {
"""
    for name, args in [("validStart", "fromYear"), ("resolve", "fromBar,fromStart"),
                       ("endOfRange", "fromYear,fromStart,fromEnd"), ("path", "fromFile,fromYear")]:
        js += "static " + method(calendar, name, args)
    result = subprocess.run(["node", "-"], input=js + "}\n" + script, text=True,
                            capture_output=True, encoding="utf-8", timeout=10)
    if result.returncode:
        raise AssertionError(result.stderr)


@unittest.skipUnless(shutil.which("node"), "Node.js is required")
class ObservationRolloverTest(unittest.TestCase):
    def test_calendar(self):
        run_fixture(r"""
const Y=M5ObservationYear;
assert.equal(Y.resolve(midnight-300,2027),0);
assert.equal(Y.resolve(midnight,2027),2027);
assert.equal(Y.resolve(midnight,0),0);
assert.equal(Y.resolve(0,2027),-1);
assert.equal(Y.path('old.sqlite',0),'old.sqlite');
assert.equal(Y.path('fx\\data.sqlite',2027),'2027\\fx\\data.sqlite');
assert.equal(Y.endOfRange(0,2027,midnight+300),midnight);
assert.equal(Y.endOfRange(2028,2027,Date.UTC(2030,0,1)/1000),Date.UTC(2029,0,1)/1000);
assert.equal(Y.validStart(0),false);
""")

    def test_mixed_quotes_recovery_and_lock_release(self):
        methods = method(CTRL, "executeYearly", "") + method(CTRL, "captureByYear", "fromIndex")
        methods += method(CTRL, "getYearStore", "fromYear")
        run_fixture("""
const int=Math.trunc,log=[],stores=[],GetTickCount64=()=>1,StringFormat=()=>'',events=[];
let frozen=true;
class M5ObservationYearStore {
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
 this.firstYear=2027;this.retiredDrops=0;this.settings={queueCapacity:28};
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
