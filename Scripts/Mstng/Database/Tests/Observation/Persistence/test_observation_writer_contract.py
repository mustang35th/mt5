"""Execute production FIFO control flow with deterministic persistence doubles.

Only MQL local variable declarations are translated to JavaScript. The real
drainSnapshotQueue branch/assignment order executes in Node; SQLite persistence
and native lock ownership remain separate smoke-test responsibilities.
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[6]
CONTROLLER = ROOT / "Include/Mstng/Indicator/ZigZagElliot/Observation/H1/H1ElliotObservationAllController.mqh"


def read_writer_source():
    source = CONTROLLER.read_text(encoding="utf-8-sig")
    source += "\n" + (CONTROLLER.parent / "ObservationCycleController.mqh").read_text(encoding="utf-8-sig")
    source += "\n" + (CONTROLLER.parent / "ObservationSnapshotWriter.mqh").read_text(encoding="utf-8-sig")
    source += "\n" + (CONTROLLER.parent / "ObservationSymbolState.mqh").read_text(encoding="utf-8-sig")
    source += "\n" + (CONTROLLER.parent / "ObservationDatabaseSession.mqh").read_text(encoding="utf-8-sig")
    source += "\n" + (CONTROLLER.parent / "ObservationCorrectionWriter.mqh").read_text(encoding="utf-8-sig")
    return source


def body(source, signature):
    start = source.index("{", source.index(signature)) + 1
    position, depth = start, 1
    while depth:
        depth += (source[position] == "{") - (source[position] == "}")
        position += 1
    return source[start:position - 1]


def execute_drain(source, *, is_m5, save_results, correction_results=None, resume=False,
                  snapshot_match=1, capacity=672, add_failure=False, append_after_failure=False,
                  frozen_records=None, same_symbol=False, batch=False, limit=0):
    methods = {}
    for signature in (
        "void drainSnapshotQueue(", "void trySaveM5Batch(", "bool saveObservation(", "void scheduleSnapshotRetry(",
        "void markSaved(", "void markSaveRetry(",
        "bool retainCorrectionSnapshot(", "void drainCorrectionQueue(", "int verifyCorrectionSource(",
        "bool saveCorrection(", "void scheduleCorrectionRetry(",
    ):
        name = signature.split()[1][:-1]
        parameters = source.split(signature, 1)[1].split(")", 1)[0]
        arguments = [param.split("=")[0].split()[-1].lstrip("*&") for param in parameters.split(",")]
        code = re.sub(
            r"\b(?:datetime|ulong|long|bool|int|string|H1ElliotObservationQueueItem)\s+\*?([a-z]\w*)\s*=",
            r"let \1 =", body(source, signature).replace("ObservationLogFormat::", "this."),
        )
        code = code.replace("ZigZagElliotObservationSnapshot *items[];", "let items = [];")
        methods[name] = {"arguments": arguments, "code": code}
    harness = r"""
const scenario = JSON.parse(require('fs').readFileSync(0, 'utf8'));
globalThis.NULL = null;
globalThis.ArrayResize = (items, count) => items.length = count;
globalThis.GetPointer = item => item;
let now = 1000;
globalThis.TimeLocal = () => now;
let microseconds=0;
globalThis.GetMicrosecondCount=()=>++microseconds;
globalThis.TimeCurrent = () => 2000;
globalThis.StringFormat = (...args) => args.join(' ');
globalThis.__FUNCTION__ = 'drainSnapshotQueue';
const symbols = scenario.saveResults.map((_,index)=>['EURUSD', 'GBPUSD', 'USDJPY'][index]||'SYMBOL'+index);
const items = scenario.saveResults.map((result, index) => ({
    symbolName: symbols[scenario.sameSymbol ? 0 : index],
    anchorBarTime: scenario.frozenRecords ? scenario.frozenRecords[index].barTime : 100 + index,
    retryCount: 0,
    observationSaved: false,
    correctionSourceVerified: false,
    correction: scenario.correctionResults ? {frozen: index,record:scenario.frozenRecords?.[index]} : null,
    snapshot: {observation: {runId: 0}, timeFrames: [{synthetic: true}]},
}));
const requestedRuns = [];
const overloads = [];
const releases = [];
const logs = [];
const statuses = [];
let saveIndex = 0;
let correctionIndex = 0;
const corrected = [];
const correctedRecords = [];
const correctionItems = [];
const destroyed = [];
let comparisons = 0;
function dispose(item) {
    if(destroyed.includes(item.anchorBarTime)) throw new Error('double delete');
    destroyed.push(item.anchorBarTime);
}
const controller = {
    cycleTiming:{batchFailures:0,saveUs:0,saves:0,verifyUs:0,correctionSaveUs:0,correctionSaves:0},
    status: {correction:{saved:0,saveFailures:0,verificationFailures:0,skipped:0,captureFailures:0,waitReason:''}},
    snapshotQueue: {
        Total: () => items.length,
        At: index => items[index],
        Delete: index => { dispose(items.splice(index, 1)[0]); },
        Detach: index => items.splice(index, 1)[0],
    },
    correctionQueue: {
        Total: () => correctionItems.length,
        At: index => correctionItems[index],
        Add: item => {if(scenario.addFailure)return false;correctionItems.push(item);return true;},
        Delete: index => {dispose(correctionItems.splice(index,1)[0]);},
    },
    queueCapacity: scenario.capacity,
    correctionDroppedCount: 0,
    nextCorrectionRetryTime: 0,
    databaseReady: true,
    databaseRun: {id: 2452},
    observationProfile: {isM5: () => scenario.isM5},
    nextDatabaseRetryTime: 0,
    databaseRetrySeconds: 30,
    symbolQueuedCounts: symbols.map(symbol => items.filter(item => item.symbolName === symbol).length),
    symbolRetryCounts: scenario.saveResults.map(() => 0),
    lastSavedAnchorBarTimes: scenario.saveResults.map(() => 0),
    totalSavedCount: 0,
    lastDatabaseSaveServerTime: 0,
    lastDatabaseMessage: '',
    competingWriterDetected: false,
    logger: {
        info: (...args) => logs.push(['INFO', ...args]),
        error: (...args) => logs.push(['ERROR', ...args]),
    },
    findSymbolIndex: symbol => symbols.indexOf(symbol),
    formatDateTime: value => String(value),
    setSymbolStatus: (index, code, message) => statuses.push({index, code, message}),
    releaseDatabase(clearRun) {
        releases.push(clearRun);
        this.databaseReady = false;
    },
    observationPersistenceService: {
        saveM5Batch(rows, runId) {
            if (!scenario.batch) return false;
            if (rows.length > 28) throw new Error('batch size');
            for (const row of rows) row.observation.runId = runId;
            return true;
        },
        compareStoredSnapshot() {
            const value=Array.isArray(scenario.snapshotMatch)?scenario.snapshotMatch[comparisons]:scenario.snapshotMatch;
            comparisons++;return value;
        },
        saveSnapshot(...args) {
            const observation = scenario.isM5 ? args[0].observation : args[0];
            requestedRuns.push(observation.runId);
            overloads.push(args.length);
            const outcome = scenario.saveResults[saveIndex++];
            if (outcome === false) return false;
            observation.runId = outcome;
            return true;
        },
    },
    correctionCapture: { save(item) {
        if(!item) return true;
        corrected.push(item.frozen);
        if(item.record)correctedRecords.push(JSON.parse(JSON.stringify(item.record)));
        return scenario.correctionResults[correctionIndex++] !== false;
    } },
};
for (const [name, method] of Object.entries(scenario.methods)) {
    controller[name] = new Function(...method.arguments, method.code);
}
function drain() {
    controller.drainSnapshotQueue(controller, controller, controller.cycleTiming, controller,
        controller.logger, controller.status, controller, scenario.isM5, scenario.limit);
    controller.drainCorrectionQueue(controller, controller.cycleTiming, controller,
        controller.logger, controller.status, controller.correctionCapture);
}
drain();
if(scenario.appendAfterFailure) {
    symbols.push('AUDUSD');
    items.push({symbolName:'AUDUSD',anchorBarTime:999,retryCount:0,observationSaved:false,
                correctionSourceVerified:false,correction:{frozen:999},snapshot:{observation:{runId:0},timeFrames:[]}});
    scenario.saveResults.push(2452);
    controller.symbolQueuedCounts.push(1);controller.symbolRetryCounts.push(0);controller.lastSavedAnchorBarTimes.push(0);
    drain();
}
let beforeRetry = null;
if (scenario.resume) {
    now = 1029;
    drain();
    beforeRetry = {comparisons, attempts: corrected.length, queued: correctionItems.length};
    now = 1030;
    drain();
}
process.stdout.write(JSON.stringify({
    beforeRetry, timing:controller.cycleTiming,
    correctionRemaining:correctionItems, nextCorrectionRetry:controller.nextCorrectionRetryTime,
    correctionProgress:controller.status.correction,
    dropped:controller.correctionDroppedCount, comparisons,destroyed,
    corrected,
    correctedRecords,
    remaining: items,
    requestedRuns,
    overloads,
    releases,
    logs,
    statuses,
    queued: controller.symbolQueuedCounts,
    retries: controller.symbolRetryCounts,
    savedBars: controller.lastSavedAnchorBarTimes,
    savedCount: controller.totalSavedCount,
    lastSave: controller.lastDatabaseSaveServerTime,
    databaseReady: controller.databaseReady,
    nextRetry: controller.nextDatabaseRetryTime,
    message: controller.lastDatabaseMessage,
    competing: controller.competingWriterDetected,
}));
"""
    completed = subprocess.run(
        [shutil.which("node"), "-e", harness],
        input=json.dumps({"methods": methods,
                          "isM5": is_m5, "saveResults": save_results,
                          "correctionResults": correction_results, "resume": resume, "snapshotMatch": snapshot_match,
                          "capacity":capacity, "addFailure":add_failure, "appendAfterFailure":append_after_failure,
                          "frozenRecords":frozen_records, "sameSymbol":same_symbol, "batch":batch, "limit":limit}),
        text=True, encoding="utf-8", capture_output=True, timeout=10, check=True,
    )
    return json.loads(completed.stdout)


class ObservationWriterContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = read_writer_source()

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_shutdown_only_drains_owned_live_queues_until_blocked(self):
        code = body(self.source, "void flushPendingOnShutdown(")
        code = code.replace("ulong started", "let started").replace("int pending", "let pending")
        code = code.replace("int corrections", "let corrections")
        harness = """
        function run(mode) {
          let calls=[], pending=30, corrections=1, clock=0;
          const GetTickCount64=()=>clock;
          const controller={
            initialized:true, testerMode:mode==='tester', observationProfile:{isM5:()=>mode!=='h1'},
            testerGate:{isPersistenceAllowed:()=>true},
            database:{databaseReady:true, ensureExecutionSource:()=>mode!=='changed',
              ensureWriterLock:()=>mode!=='other', tryReconnectDatabaseIfDue(){calls.push('open');}},
            correctionWriter:{pendingCount:()=>corrections, allowShutdownRetry(){calls.push('retry');},
              drainCorrectionQueue(){calls.push('fix');if(mode!=='failed')corrections=0;
                if(mode==='slow')clock=1000;}},
            writer:{pendingCount:()=>pending, drainSnapshotQueue(...args){
              let take=Math.min(pending,args[args.length-1]);calls.push(take);
              if(mode!=='failed'){pending-=take;corrections+=take;}
              if(calls.length>12)throw Error('loop');}},
            flush(){""" + code + """}
          };
          controller.flush();
          return calls;
        }
        console.log(JSON.stringify(['tester','h1','changed','other','failed','slow','ok'].map(run)));
        """
        result = json.loads(subprocess.check_output(["node", "-e", harness], timeout=10))
        self.assertEqual(result[:4], [[], [], [], []])
        self.assertEqual(result[4], ['open', 'retry', 'fix', 28])
        self.assertEqual(result[5], ['open', 'retry', 'fix'])
        self.assertEqual(result[6], ['open', 'retry', 'fix', 28, 'fix', 2, 'fix', 0])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_batch_failure_clears_assigned_ids_before_retry(self):
        src = (ROOT / "Include/Mstng/Database/Service/ZigZagElliotObservationPersistenceService.mqh")
        code = body(src.read_text(encoding="utf-8-sig"), "bool saveM5Batch(")
        code = re.sub(r"\b(?:int|bool|ZigZagElliotObservationSnapshot) \*?", "let ", code)
        code = code.replace("SqliteTransaction::", "this.")
        harness = """
        const NULL=null, __FUNCTION__='batch', ArraySize=items=>items.length;
        function execute(mode) {
          let inserted=[], rollback=0, commits=0, attempt=0;
          const service={
            observationProfile:{isM5:()=>true},isReady:()=>true,begin:()=>true,
            saveSnapshotInternal(row,frames,has,metrics) {
              row.id=++attempt;
              frames[0].observationId=row.id;
              if (attempt===1) row.runId=44;
              else metrics.observationId=row.id;
              return mode!=='row' || attempt!==2;
            },
            commitTransaction(){commits++;return mode!=='commit';},
            rollbackTransaction(){rollback++;},
            recordSavedObservation(row){if(!commits) throw Error('premature log');inserted.push(row.id);},
            clearSnapshotIds(row,frames){row.id=frames[0].observationId=0;},
            batch(fromItems,fromRunId){""" + code + """}
          };
          const items=[1,2].map(()=>({observation:{},timeFrames:[{}],hasCaptureMetrics:true,captureMetrics:{}}));
          const success=service.batch(items,7);
          return [success,commits,rollback,inserted,items.map(i=>[i.observation.id,i.observation.runId,
             i.captureMetrics.observationId,i.timeFrames[0].observationId])];
        }
        console.log(JSON.stringify(['row','commit','ok'].map(execute)));
        """
        failed, refused, saved = json.loads(subprocess.check_output(["node", "-e", harness], timeout=10))
        cleared = [[0, 7, 0, 0]] * 2
        self.assertEqual(failed, [False, 0, 1, [], cleared])
        self.assertEqual(refused, [False, 1, 1, [], cleared])
        self.assertEqual(saved, [True, 1, 0, [2], [[1, 44, 0, 1], [2, 7, 2, 2]]])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_batch_commit_transfers_only_committed_prefix_once(self):
        result = execute_drain(self.source, is_m5=True, save_results=[2452]*29,
                               correction_results=[True]*29, batch=True, limit=28)
        self.assertEqual(result["savedCount"], 28)
        self.assertEqual(result["requestedRuns"], [])
        self.assertEqual(result["corrected"], list(range(28)))
        self.assertEqual([item["anchorBarTime"] for item in result["remaining"]], [128])
        self.assertFalse(result["remaining"][0]["observationSaved"])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_correction_failure_keeps_frozen_head_and_does_not_resave_original(self):
        failed = execute_drain(self.source, is_m5=True, save_results=[2452,2452], correction_results=[False],
                               append_after_failure=True)
        self.assertEqual(failed["savedCount"], 3)
        self.assertEqual(failed["remaining"], [])
        self.assertEqual(failed["queued"], [0,0,0])
        self.assertEqual(len(failed["correctionRemaining"]), 3)
        self.assertTrue(failed["correctionRemaining"][0]["observationSaved"])
        self.assertEqual(failed["corrected"], [0])
        self.assertEqual(failed["nextRetry"], 0)
        self.assertEqual(failed["nextCorrectionRetry"], 1030)
        self.assertEqual(failed['correctionProgress']['saveFailures'],1)
        self.assertEqual(failed['correctionProgress']['saved'],0)
        self.assertEqual(failed['correctionProgress']['waitReason'],'補正DB再試行待ち')
        self.assertEqual(failed["releases"], [])
        retried = execute_drain(self.source, is_m5=True, save_results=[2452],
                                correction_results=[False, True], resume=True)
        self.assertEqual(retried["requestedRuns"], [2452])
        self.assertEqual(retried["beforeRetry"], {"comparisons": 1, "attempts": 1, "queued": 1})
        self.assertEqual(retried["corrected"], [0, 0])
        self.assertEqual(retried["timing"], {
            "batchFailures": 0, "saves": 1, "saveUs": 1, "verifyUs": 1, "correctionSaves": 2, "correctionSaveUs": 2,
        })
        self.assertEqual(retried["remaining"], [])
        self.assertEqual(retried["correctionRemaining"], [])
        self.assertEqual(retried["comparisons"], 1)
        self.assertEqual(retried["destroyed"], [100])
        self.assertEqual(retried['correctionProgress']['saveFailures'],1)
        self.assertEqual(retried['correctionProgress']['saved'],1)
        self.assertEqual(retried['correctionProgress']['waitReason'],'')

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_source_read_failure_is_retried_only_in_correction_queue(self):
        failed = execute_drain(self.source,is_m5=True,save_results=[2452,2452],correction_results=[True],snapshot_match=-1)
        self.assertEqual(failed['savedCount'],2)
        self.assertEqual(failed['remaining'],[])
        self.assertEqual(failed['corrected'],[])
        self.assertEqual(failed['nextRetry'],0)
        self.assertFalse(failed['correctionRemaining'][0]['correctionSourceVerified'])
        self.assertEqual(failed['nextCorrectionRetry'], 1030)
        self.assertEqual(failed['correctionProgress']['waitReason'], '元観測照合待ち')
        retried = execute_drain(self.source,is_m5=True,save_results=[2452],correction_results=[True],
                                snapshot_match=[-1,1],resume=True)
        self.assertEqual(retried['requestedRuns'],[2452])
        self.assertEqual(retried["beforeRetry"], {"comparisons": 1, "attempts": 0, "queued": 1})
        self.assertEqual(retried["comparisons"], 2)
        self.assertEqual(retried['corrected'],[0])
        self.assertEqual(retried['correctionRemaining'],[])
        self.assertEqual(retried['correctionProgress']['verificationFailures'],1)
        self.assertEqual(retried['correctionProgress']['saveFailures'],0)

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_full_or_failed_queue_discards_new_corrections_only(self):
        for capacity,add_failure in ((1,False),(672,True)):
            result=execute_drain(self.source,is_m5=True,save_results=[2452,2452,2452],
                                  correction_results=[False],capacity=capacity,add_failure=add_failure)
            self.assertEqual(result['savedCount'],3)
            self.assertEqual(result['remaining'],[])
            self.assertEqual(result['dropped'],3 if add_failure else 2)
            self.assertEqual(result['destroyed'],[100,101,102] if add_failure else [101,102])
            self.assertEqual(result['releases'],[])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_recovery_batch_is_bounded_and_other_run_is_not_linked(self):
        result=execute_drain(self.source,is_m5=True,save_results=[2452]*30,correction_results=[True]*30)
        self.assertEqual(result['savedCount'],30)
        self.assertEqual(len(result['corrected']),28)
        self.assertEqual(len(result['correctionRemaining']),2)
        old=execute_drain(self.source,is_m5=True,save_results=[2279,2452],correction_results=[True])
        self.assertEqual(old['corrected'],[1])
        self.assertEqual(old['comparisons'],1)
        self.assertEqual(old['correctionProgress']['skipped'],1)

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_different_stored_snapshot_is_never_linked_to_new_correction(self):
        result = execute_drain(self.source, is_m5=True, save_results=[2452],
                               correction_results=[True], snapshot_match=0)
        self.assertEqual(result["corrected"], [])
        self.assertEqual(result["savedCount"], 1)
        self.assertEqual(result["correctionRemaining"], [])
        self.assertEqual(result["destroyed"], [100])
        self.assertEqual(result['correctionProgress']['skipped'],1)

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_previous_run_snapshot_does_not_block_following_new_snapshots(self):
        for is_m5 in (False, True):
            with self.subTest(is_m5=is_m5):
                result = execute_drain(self.source, is_m5=is_m5, save_results=[2279, 2452, 2452])
                self.assertEqual(result["remaining"], [])
                self.assertEqual(result["requestedRuns"], [2452, 2452, 2452])
                self.assertEqual(result["overloads"], [1 if is_m5 else 2] * 3)
                self.assertEqual(result["savedCount"], 3)
                self.assertEqual(result["queued"], [0, 0, 0])
                self.assertEqual(result["savedBars"], [100, 101, 102])
                self.assertEqual(result["retries"], [0, 0, 0])
                self.assertFalse(result["competing"])
                self.assertTrue(result["databaseReady"])
                self.assertEqual(result["releases"], [])
                self.assertEqual(result["statuses"][0], {
                    "index": 0, "code": "OK", "message": "既存の観測を保持（保存済み）",
                })
                self.assertEqual([status["message"] for status in result["statuses"][1:]],
                                 ["DB保存完了", "DB保存完了"])
                self.assertEqual(len(result["logs"]), 1)
                self.assertEqual(result["logs"][0][0], "INFO")
                self.assertIn("2452 2279", result["logs"][0][-1])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_same_run_snapshots_drain_without_existing_run_message(self):
        for is_m5 in (False, True):
            with self.subTest(is_m5=is_m5):
                result = execute_drain(self.source, is_m5=is_m5, save_results=[2452, 2452])
                self.assertEqual(result["remaining"], [])
                self.assertEqual(result["savedCount"], 2)
                self.assertEqual(result["savedBars"], [100, 101])
                self.assertEqual(result["queued"], [0, 0])
                self.assertEqual(result["nextRetry"], 0)
                self.assertEqual(result["lastSave"], 2000)
                self.assertFalse(result["competing"])
                self.assertEqual(result["logs"], [])
                self.assertEqual([status["message"] for status in result["statuses"]],
                                 ["DB保存完了", "DB保存完了"])

    @unittest.skipUnless(shutil.which("node"), "Node.js is required for extracted MQL control flow")
    def test_failed_save_keeps_fifo_head_and_schedules_reconnect(self):
        for is_m5 in (False, True):
            with self.subTest(is_m5=is_m5):
                result = execute_drain(self.source, is_m5=is_m5, save_results=[False, 2452])
                self.assertEqual(len(result["remaining"]), 2)
                self.assertEqual(result["remaining"][0]["symbolName"], "EURUSD")
                self.assertEqual(result["remaining"][0]["retryCount"], 1)
                self.assertEqual(result["remaining"][1]["retryCount"], 0)
                self.assertEqual(result["requestedRuns"], [2452])
                self.assertEqual(result["savedCount"], 0)
                self.assertEqual(result["queued"], [1, 1])
                self.assertEqual(result["retries"], [1, 0])
                self.assertEqual(result["savedBars"], [0, 0])
                self.assertEqual(result["releases"], [False])
                self.assertFalse(result["databaseReady"])
                self.assertFalse(result["competing"])
                self.assertEqual(result["nextRetry"], 1030)
                self.assertEqual(result["message"], "DB保存失敗、再接続待ち")

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_same_symbol_stays_pending_until_last_snapshot_is_saved(self):
        for is_m5 in (False, True):
            with self.subTest(is_m5=is_m5):
                result = execute_drain(self.source, is_m5=is_m5, save_results=[2452, 2452], same_symbol=True)
                self.assertEqual(result["statuses"], [
                    {"index": 0, "code": "DB", "message": "後続Snapshotを保存待ち"},
                    {"index": 0, "code": "OK", "message": "DB保存完了"},
                ])
                self.assertEqual(result["queued"][0], 0)
                self.assertEqual(result["savedBars"][0], 101)

                failed = execute_drain(self.source, is_m5=is_m5, save_results=[2452, False], same_symbol=True)
                self.assertEqual(failed["statuses"][-1]["message"], "DB保存を再試行")
                self.assertEqual(failed["queued"][0], 1)
                self.assertEqual(failed["retries"][0], 1)
                self.assertEqual(failed["savedBars"][0], 100)
                self.assertEqual(failed["remaining"][0]["anchorBarTime"], 101)

    @unittest.skipUnless(shutil.which("node"), "Node.js is required")
    def test_source_mismatch_on_retry_skips_only_that_correction(self):
        result = execute_drain(self.source, is_m5=True, save_results=[2452, 2452],
                               correction_results=[True], snapshot_match=[-1, 0, 1], resume=True)
        self.assertEqual(result["requestedRuns"], [2452, 2452])
        self.assertEqual(result["comparisons"], 3)
        self.assertEqual(result["corrected"], [1])
        self.assertEqual(result["destroyed"], [100, 101])
        self.assertEqual(result["correctionProgress"]["verificationFailures"], 1)
        self.assertEqual(result["correctionProgress"]["skipped"], 1)
        self.assertEqual(result["correctionProgress"]["saved"], 1)
        self.assertEqual(result["correctionRemaining"], [])

    def test_correction_handoff_preserves_order_and_cycle_limit(self):
        execute = body(self.source, "void execute()")
        self.assertLess(execute.index("this.writer.drainSnapshotQueue("),
                        execute.index("this.correctionWriter.drainCorrectionQueue("))
        self.assertIn("this.correctionWriter", execute.split("this.writer.drainSnapshotQueue(", 1)[1].split(");", 1)[0])
        drain = body(self.source, "void drainCorrectionQueue(")
        self.assertIn("processed < 28", drain)
        self.assertNotIn("saveSnapshot(", drain)

    def test_writer_lock_is_acquired_after_source_check_before_analysis(self):
        execute = body(self.source, "void execute()")
        prepare = body(self.source, "static ObservationCycleAction prepareCycle(")
        failed = body(prepare, "if (!fromDatabase.ensureExecutionSource() || !fromDatabase.ensureWriterLock())")
        self.assertEqual(failed.strip(), "return OBSERVATION_CYCLE_REPORT;")
        self.assertLess(prepare.index("fromDatabase.ensureWriterLock()"), prepare.index("fromGate.shouldSkipM5TesterWarmup("))
        self.assertLess(execute.index("::prepareCycle("), execute.index("this.processSymbols()"))
        self.assertLess(execute.index("this.processSymbols()"), execute.index("::preparePersistence("))
        persist = body(self.source, "static bool preparePersistence(")
        self.assertLess(persist.index("fromGate.isPersistenceAllowed()"), persist.index("fromDatabase.tryReconnectDatabaseIfDue()"))
        self.assertLess(execute.index("::preparePersistence("), execute.index("this.writer.drainSnapshotQueue("))

    def test_held_writer_lock_is_reused_and_acquisition_failure_stops_collection(self):
        acquire = body(self.source, "bool ensureWriterLock()")
        held = body(acquire, "if (this.writerLock.isHeld())")
        self.assertEqual(held.strip(), "return true;")
        for argument in ("this.settings.databaseFileName", "this.settings.databaseUseCommonFolder",
                         "this.databaseRun.sourceMode", "ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5())"):
            self.assertIn(argument, acquire)
        self.assertLess(acquire.index("this.writerLock.acquire("),
                        acquire.index("this.competingWriterDetected = true"))
        self.assertTrue(acquire.rstrip().endswith("return false;"))
        drain = body(self.source, "void drainSnapshotQueue(")
        self.assertNotIn("this.competingWriterDetected = true", drain)

    def test_database_reconnect_keeps_lock_and_destroy_releases_it(self):
        release = body(self.source, "void releaseDatabase(")
        self.assertNotIn("writerLock", release)
        reconnect = body(self.source, "bool tryInitializeDatabase()")
        self.assertIn("this.releaseDatabase(false)", reconnect)
        self.assertNotIn("this.writerLock.release()", reconnect)
        destroy = body(self.source, "void destroy()")
        self.assertEqual(destroy.count("this.database.close()"), 1)
        close = body(self.source, "void close()")
        self.assertEqual(close.count("this.writerLock.release()"), 1)
        self.assertLess(close.index("this.releaseDatabase(false)"),
                        close.index("this.writerLock.release()"))


if __name__ == "__main__":
    unittest.main()
