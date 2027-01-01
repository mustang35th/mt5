//+------------------------------------------------------------------+
//|                               ZigZagElliotCorrectionDatabase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CORRECTION_DATABASE_MQH
#define MSTNG_CORRECTION_DATABASE_MQH

#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Database\SqliteReusableRequest.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionPanelCodec.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>

/**
 * 補正履歴の収集種別。loadIndexのSQLに渡す値を固定する。
 */
enum ZigZagElliotCorrectionSource {
    ELLIOT_CORRECTION_SOURCE_ALL = 0,          // すべて
    ELLIOT_CORRECTION_SOURCE_JUDGMENT = 1,     // 売買判定（ZigZagElliot）
    ELLIOT_CORRECTION_SOURCE_OBSERVATION = 2   // 観測専用（M5ObservationAll）
};

/**
 * 一つのM5判定と補正前後の表示値。補正なし・失敗時はパネルを保存しない。
 */
struct ZigZagElliotCorrectionRecord {
    /** 検証記録ID。Alert IDとは独立する。 */
    long id;

    /** 判定対象足の開始サーバー時刻。 */
    datetime barTime;

    /** 元分析のサーバー時刻。 */
    datetime analysisTime;

    /** 対象銘柄。 */
    string symbolName;

    /** 補正の状態コード。 */
    string state;

    /** 補正結果の説明。 */
    string reason;

    /** 補正した時間足。なし・不明はPERIOD_CURRENT。 */
    int correctionTimeFrame;

    /** 保存観測の比較表示でのみ復元する2足検証の下位側。 */
    int secondCorrectionTimeFrame;

    /** 補正前の対象時間足方向。BUY1、SELL0、不明-1。 */
    int originalDirection;

    /** 補正後の対象時間足方向。BUY1、SELL0、不明-1。 */
    int correctedDirection;

    /** 既存条件の判定結果。 */
    bool isJudge;

    /** アラート成立結果。 */
    bool isAlert;

    /** ENTRY評価を行った場合true。 */
    bool isEntryEvaluated;

    /** ENTRY成立結果。 */
    bool isEntry;

    /** 既存ENTRY判定の説明。 */
    string entryResult;

    /** 同時点の元分析の波動パネル。 */
    ElliotPanelData original;

    /** 同時点の補正分析の波動パネル。 */
    ElliotPanelData corrected;
};

/**
 * M5観測の2足検証。保存再試行時も取得時点のパネルと分析結果を維持する。
 */
class ZigZagElliotDoubleCorrectionRecord {
public:
    /** 上位側の補正時間足。 */
    int upperTimeFrame;

    /** 下位側の補正時間足。 */
    int lowerTimeFrame;

    /** 上位側の元方向。 */
    int upperDirection;

    /** 下位側の元方向。 */
    int lowerDirection;

    /** 補正に指定したM5方向。 */
    int correctedDirection;

    /** 2足検証の結果。検証対象外は保存時にレコード自体を渡さない。 */
    string state;

    /** 成功時の説明または失敗理由。 */
    string reason;

    /** 固定済みの元パネル。 */
    string originalPanel;

    /** 固定済みの2足補正後パネル。 */
    string correctedPanel;
};

/**
 * マーカー・前後移動のための軽量な時刻索引。パネル本文は選択時だけ読む。
 */
struct ZigZagElliotCorrectionIndex {
    /** 記録ID。 */
    long id;

    /** 判定対象足の時刻。 */
    datetime barTime;

    /** 補正前後を保存済みの場合true。 */
    bool applied;
};

/**
 * LIVE・TESTERの補正DB。保存先ごとに実行モードを分離し、通常アラートDBとは独立する。
 * 前後のパネルと結果を一行で原子的に保存し、同じRun・銘柄・足を重複保存しない。
 */
class ZigZagElliotCorrectionDatabase {
public:
    /**
     * 未接続で初期化する。
     */
    ZigZagElliotCorrectionDatabase() {
        this.database = NULL;
        this.runId = 0;
        this.writable = false;
    }

    /**
     * 所有する接続を閉じる。
     */
    ~ZigZagElliotCorrectionDatabase() { this.close(); }

    /**
     * 書込用接続と専用Runを作成する。既存アラートテーブルは変更しない。
     */
    bool openWriter(const string fromFileName, const bool fromCommon,
            const string fromSymbol, const ZigZagElliotAlertRunEntity &fromRun,
            const bool fromDoubleObservation = false) {
        this.close();
        if (fromRun.sourceMode != "LIVE" && fromRun.sourceMode != "TESTER") {
            return false;
        }

        this.database = new SqliteDatabase(fromFileName, fromCommon);
        if (this.database == NULL || !this.database.open()) {
            this.close();
            return false;
        }

        int handle = this.database.getHandle();
        if (!this.isDedicatedDatabase(handle) || !this.isSourceModeCompatible(handle, fromRun.sourceMode)) {
            this.close();
            return false;
        }

        string runs = "CREATE TABLE IF NOT EXISTS elliot_correction_runs ("
            "id INTEGER PRIMARY KEY,run_uid TEXT NOT NULL UNIQUE,schema_version INTEGER NOT NULL,"
            "symbol_name TEXT NOT NULL,time_frame INTEGER NOT NULL CHECK(time_frame=5),"
            "source_mode TEXT NOT NULL CHECK(source_mode IN ('LIVE','TESTER')),source_server TEXT NOT NULL,"
            "strategy_version TEXT NOT NULL,analysis_version TEXT NOT NULL,"
            "input_text TEXT NOT NULL,analysis_input_text TEXT NOT NULL,"
            "started_at INTEGER NOT NULL,status TEXT NOT NULL)";
        string records = "CREATE TABLE IF NOT EXISTS elliot_correction_observations ("
            "id INTEGER PRIMARY KEY,run_id INTEGER NOT NULL REFERENCES elliot_correction_runs(id),"
            "symbol_name TEXT NOT NULL,time_frame INTEGER NOT NULL CHECK(time_frame=5),"
            "bar_time INTEGER NOT NULL CHECK(bar_time>0),analysis_time INTEGER NOT NULL CHECK(analysis_time>0),"
            "state TEXT NOT NULL CHECK(state IN ('APPLIED','NONE','NOT_APPLICABLE','ANALYSIS_FAILED','INPUT_INVALID','SNAPSHOT_UNAVAILABLE')),"
            "reason TEXT NOT NULL,correction_time_frame INTEGER NOT NULL,original_direction INTEGER NOT NULL,"
            "corrected_direction INTEGER NOT NULL,is_judge INTEGER NOT NULL CHECK(is_judge IN (0,1)),"
            "is_alert INTEGER NOT NULL CHECK(is_alert IN (0,1)),is_entry_evaluated INTEGER NOT NULL CHECK(is_entry_evaluated IN (0,1)),"
            "is_entry INTEGER NOT NULL CHECK(is_entry IN (0,1)),entry_result TEXT NOT NULL,"
            "original_panel TEXT NOT NULL,corrected_panel TEXT NOT NULL,"
            "CHECK((state='APPLIED' AND length(original_panel)>0 AND length(corrected_panel)>0) OR "
            "(state<>'APPLIED' AND original_panel='' AND corrected_panel='')),"
            "UNIQUE(run_id,symbol_name,time_frame,bar_time))";
        if (!DatabaseExecute(handle, "PRAGMA foreign_keys=ON")
                || !DatabaseExecute(handle, runs) || !DatabaseExecute(handle, records)) {
            this.close();
            return false;
        }

        string links = "CREATE TABLE IF NOT EXISTS elliot_correction_observation_links ("
            "correction_id INTEGER PRIMARY KEY REFERENCES elliot_correction_observations(id),"
            "observation_database TEXT NOT NULL,observation_common INTEGER NOT NULL,"
            "observation_run_uid TEXT NOT NULL,observation_run_id INTEGER NOT NULL,observation_id INTEGER NOT NULL,"
            "snapshot_hash TEXT NOT NULL,analysis_ms INTEGER NOT NULL,correction_ms INTEGER NOT NULL)";
        string doubles = "CREATE TABLE IF NOT EXISTS elliot_correction_double_observations ("
            "correction_id INTEGER PRIMARY KEY REFERENCES elliot_correction_observations(id),"
            "time_frame_1 INTEGER NOT NULL,time_frame_2 INTEGER NOT NULL,"
            "original_direction_1 INTEGER NOT NULL CHECK(original_direction_1 IN (0,1)),"
            "original_direction_2 INTEGER NOT NULL CHECK(original_direction_2 IN (0,1)),"
            "corrected_direction INTEGER NOT NULL CHECK(corrected_direction IN (0,1)),"
            "state TEXT NOT NULL CHECK(state IN ('APPLIED','ANALYSIS_FAILED','SNAPSHOT_UNAVAILABLE')),"
            "reason TEXT NOT NULL,original_panel TEXT NOT NULL,corrected_panel TEXT NOT NULL,"
            "correction_ms INTEGER NOT NULL CHECK(correction_ms>=0),"
            "CHECK(time_frame_1>time_frame_2 AND time_frame_1 IN (16408,16388,16385) AND time_frame_2 IN (16388,16385,15)),"
            "CHECK(original_direction_1<>corrected_direction AND original_direction_2<>corrected_direction),"
            "CHECK((state='APPLIED' AND length(original_panel)>0 AND length(corrected_panel)>0) OR "
            "(state<>'APPLIED' AND original_panel='' AND corrected_panel='')))";
        if (!DatabaseExecute(handle, links) || (fromDoubleObservation && !DatabaseExecute(handle, doubles))) {
            this.close();
            return false;
        }

        int request = DatabasePrepare(handle, "INSERT INTO elliot_correction_runs "
            "(run_uid,schema_version,symbol_name,time_frame,source_mode,source_server,strategy_version,"
            "analysis_version,input_text,analysis_input_text,started_at,status) "
            "VALUES (?,2,?,5,?,?,?,?,?,?,?,'OPEN')");
        if (request == INVALID_HANDLE) {
            this.close();
            return false;
        }

        bool success = DatabaseBind(request, 0, fromRun.runUid)
            && DatabaseBind(request, 1, fromSymbol)
            && DatabaseBind(request, 2, fromRun.sourceMode)
            && DatabaseBind(request, 3, fromRun.sourceServer)
            && DatabaseBind(request, 4, fromRun.strategyVersion)
            && DatabaseBind(request, 5, fromRun.analysisVersion)
            && DatabaseBind(request, 6, fromRun.inputText)
            && DatabaseBind(request, 7, fromRun.analysisInputText)
            && DatabaseBind(request, 8, fromRun.startedAt)
            && this.execute(request);
        DatabaseFinalize(request);
        if (!success) {
            this.close();
            return false;
        }

        request = DatabasePrepare(handle, "SELECT last_insert_rowid()");
        success = request != INVALID_HANDLE && DatabaseRead(request)
            && DatabaseColumnLong(request, 0, this.runId) && this.runId > 0;
        if (request != INVALID_HANDLE) {
            DatabaseFinalize(request);
        }
        if (!success) {
            this.close();
            return false;
        }

        this.writable = true;

        return true;
    }

    /**
     * 閲覧では既存ファイルだけを読み取り専用で開く。
     */
    bool openReader(const string fromFileName, const bool fromCommon) {
        this.close();
        this.database = new SqliteDatabase(fromFileName, fromCommon);
        if (this.database == NULL || !this.database.openReadOnly()) {
            this.close();
            return false;
        }

        return true;
    }

    /**
     * 同じ補正DB接続での再照合に使う更新番号。未接続または取得失敗時は0を返す。
     */
    long getDataVersion() {
        if (this.database == NULL) {
            return 0;
        }

        return SqliteDatabase::readDataVersion(this.database.getHandle());
    }

    /**
     * 実行を閉じて接続を解放する。CLOSEDはテスト全期間の完了を意味しない。
     */
    void close() {
        this.correctionRequest.close();
        this.linkRequest.close();
        this.doubleRequest.close();
        if (this.database != NULL) {
            if (this.writable && this.runId > 0) {
                DatabaseExecute(this.database.getHandle(), "UPDATE elliot_correction_runs SET status='CLOSED' WHERE id="
                    + IntegerToString(this.runId));
            }
            delete this.database;
            this.database = NULL;
        }
        this.writable = false;
        this.runId = 0;
    }

    /**
     * 開いている検証RunのIDを返す。
     */
    long getRunId() { return this.runId; }

    /**
     * 直近の保存失敗箇所と、リクエスト解放・ロールバック前のエラーを返す。
     */
    string getSaveError() const { return this.saveError; }

    /**
     * 既存判定の結果を改変せず保存する。同じ足の再保存は最初の記録を維持する。
     */
    bool save(const ZigZagElliotCorrectionRecord &fromRecord, const bool fromReuseRequest = false) {
        this.saveError = "";
        if (!this.writable || this.database == NULL || fromRecord.barTime <= 0
                || fromRecord.analysisTime <= 0 || fromRecord.symbolName == "") {
            return this.failSave("record.input", 0);
        }

        string originalPayload = "";
        string correctedPayload = "";
        if (fromRecord.state == ElliotCorrectionState::APPLIED) {
            if (fromRecord.original.symbolName != fromRecord.symbolName
                    || fromRecord.corrected.symbolName != fromRecord.symbolName
                    || !ZigZagElliotCorrectionPanelCodec::encode(fromRecord.original, originalPayload)
                    || !ZigZagElliotCorrectionPanelCodec::encode(fromRecord.corrected, correctedPayload)) {
                return this.failSave("record.panel", 0);
            }
        }

        ResetLastError();
        int request = this.correctionRequest.prepare(this.database.getHandle(), "INSERT INTO elliot_correction_observations "
            "(run_id,symbol_name,time_frame,bar_time,analysis_time,state,reason,correction_time_frame,"
            "original_direction,corrected_direction,is_judge,is_alert,is_entry_evaluated,is_entry,entry_result,"
            "original_panel,corrected_panel) VALUES (?,?,5,?,?,?,?,?,?,?,?,?,?,?,?,?,?) "
            "ON CONFLICT(run_id,symbol_name,time_frame,bar_time) DO NOTHING");
        if (request == INVALID_HANDLE) {
            return this.failSave("record.prepare", GetLastError());
        }

        bool success = DatabaseBind(request, 0, this.runId)
            && DatabaseBind(request, 1, fromRecord.symbolName)
            && DatabaseBind(request, 2, fromRecord.barTime)
            && DatabaseBind(request, 3, fromRecord.analysisTime)
            && DatabaseBind(request, 4, fromRecord.state)
            && DatabaseBind(request, 5, fromRecord.reason)
            && DatabaseBind(request, 6, fromRecord.correctionTimeFrame)
            && DatabaseBind(request, 7, fromRecord.originalDirection)
            && DatabaseBind(request, 8, fromRecord.correctedDirection)
            && DatabaseBind(request, 9, (int)fromRecord.isJudge)
            && DatabaseBind(request, 10, (int)fromRecord.isAlert)
            && DatabaseBind(request, 11, (int)fromRecord.isEntryEvaluated)
            && DatabaseBind(request, 12, (int)fromRecord.isEntry)
            && DatabaseBind(request, 13, fromRecord.entryResult)
            && DatabaseBind(request, 14, originalPayload)
            && DatabaseBind(request, 15, correctedPayload);
        success = this.executeSave(request, success, "record");
        this.correctionRequest.finish(success && fromReuseRequest);

        return success;
    }

    /**
     * 通常観測の保存後、補正記録と元観測への参照を同一トランザクションで保存する。
     * 通常観測DBを変更せず、専用DB内の片側だけの保存を防ぐ。
     */
    bool saveObservation(const ZigZagElliotCorrectionRecord &fromRecord,
            const string fromDatabase, const bool fromCommon, const string fromRunUid,
            const long fromRunId, const long fromObservationId, const string fromHash,
            const long fromAnalysisMs, const long fromCorrectionMs,
            ZigZagElliotDoubleCorrectionRecord *fromDouble = NULL) {
        this.saveError = "";
        if (!this.writable || this.database == NULL || fromRunId <= 0 || fromObservationId <= 0
                || fromRunUid == "" || fromHash == "") {
            return this.failSave("observation.input", 0);
        }

        int handle = this.database.getHandle();
        ResetLastError();
        if (!DatabaseTransactionBegin(handle)) {
            return this.failSave("transaction.begin", GetLastError());
        }

        bool success = this.save(fromRecord, true);
        if (success && fromDouble != NULL) {
            // 本体INSERT直後に限り、その採番値と変更件数を利用する。
            if (fromRecord.state != ElliotCorrectionState::NOT_APPLICABLE || StringLen(fromDouble.state) == 0) {
                success = this.failSave("double.input", 0);
            } else {
                success = this.saveDoubleObservation(handle, fromDouble, fromCorrectionMs);
            }
        }

        int request = INVALID_HANDLE;
        if (success) {
            ResetLastError();
            request = this.linkRequest.prepare(handle, "INSERT INTO elliot_correction_observation_links "
                "(correction_id,observation_database,observation_common,observation_run_uid,observation_run_id,"
                "observation_id,snapshot_hash,analysis_ms,correction_ms) "
                "SELECT id,?1,?2,?3,?4,?5,?6,?7,?8 FROM elliot_correction_observations "
                "WHERE run_id=?9 AND symbol_name=?10 AND time_frame=5 AND bar_time=?11 "
                "ON CONFLICT(correction_id) DO NOTHING");
            if (request == INVALID_HANDLE) {
                success = this.failSave("link.prepare", GetLastError());
            }
        }
        if (success) {
            success = DatabaseBind(request, 0, fromDatabase) && DatabaseBind(request, 1, (int)fromCommon)
                && DatabaseBind(request, 2, fromRunUid) && DatabaseBind(request, 3, fromRunId)
                && DatabaseBind(request, 4, fromObservationId) && DatabaseBind(request, 5, fromHash)
                && DatabaseBind(request, 6, fromAnalysisMs) && DatabaseBind(request, 7, fromCorrectionMs)
                && DatabaseBind(request, 8, this.runId) && DatabaseBind(request, 9, fromRecord.symbolName)
                && DatabaseBind(request, 10, fromRecord.barTime);
            success = this.executeSave(request, success, "link");
        }
        this.linkRequest.finish(success);
        if (success && !DatabaseTransactionCommit(handle)) {
            success = this.failSave("transaction.commit", GetLastError());
        }
        if (!success) {
            this.correctionRequest.close();
            this.linkRequest.close();
            this.doubleRequest.close();
            DatabaseTransactionRollback(handle);
            return false;
        }

        return true;
    }

    /**
     * 銘柄・期間・状態・収集種別に一致する一つのRunを選び、本文なしの時刻索引を読む。
     * 日時はサーバー時刻、終了は指定時刻を含まない。0は制限なし。
     */
    bool loadIndex(const string fromSymbol, const long fromRunId, const datetime fromStart,
            const datetime fromEnd, const bool fromAppliedOnly,
            ZigZagElliotCorrectionIndex &fromItems[], long &fromSelectedRun,
            const ZigZagElliotCorrectionSource fromSource = ELLIOT_CORRECTION_SOURCE_ALL) {
        ArrayResize(fromItems, 0);
        fromSelectedRun = 0;
        if (this.database == NULL) {
            return false;
        }

        // 売買判定の未成立と観測専用は区別する。旧DBでも利用できる保存済みの判定結果で絞り込む。
        string sql = "WITH candidates AS (SELECT o.id,o.run_id,o.bar_time,o.state FROM elliot_correction_observations o "
            "JOIN elliot_correction_runs r ON r.id=o.run_id WHERE ((r.schema_version=1 AND r.source_mode='TESTER') "
            "OR (r.schema_version=2 AND r.source_mode IN ('LIVE','TESTER'))) "
            "AND o.symbol_name=?1 AND o.time_frame=5 AND (?2=0 OR o.run_id=?2) "
            "AND (?3=0 OR o.bar_time>=?3) AND (?4=0 OR o.bar_time<?4) AND (?5=0 OR o.state='APPLIED') "
            "AND (?6=0 OR (?6=1 AND o.entry_result<>'OBSERVATION_ONLY') "
            "OR (?6=2 AND o.entry_result='OBSERVATION_ONLY'))) "
            "SELECT id,run_id,bar_time,state FROM candidates WHERE run_id=(SELECT MAX(run_id) FROM candidates) ORDER BY bar_time,id";
        int request = DatabasePrepare(this.database.getHandle(), sql);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseBind(request, 0, fromSymbol) && DatabaseBind(request, 1, fromRunId)
            && DatabaseBind(request, 2, fromStart) && DatabaseBind(request, 3, fromEnd)
            && DatabaseBind(request, 4, (int)fromAppliedOnly) && DatabaseBind(request, 5, (int)fromSource);
        int count = 0;
        bool hasRow = false;
        while (success) {
            success = this.readNext(request, hasRow);
            if (!success || !hasRow) {
                break;
            }

            long barTime = 0;
            string state;
            if (ArrayResize(fromItems, count + 1, 1024) != count + 1
                    || !DatabaseColumnLong(request, 0, fromItems[count].id)
                    || !DatabaseColumnLong(request, 1, fromSelectedRun)
                    || !DatabaseColumnLong(request, 2, barTime)
                    || !DatabaseColumnText(request, 3, state)) {
                success = false;
                break;
            }
            fromItems[count].barTime = (datetime)barTime;
            fromItems[count].applied = state == ElliotCorrectionState::APPLIED;
            count++;
        }

        DatabaseFinalize(request);
        if (!success) {
            ArrayResize(fromItems, 0);
            fromSelectedRun = 0;
        }

        return success;
    }

    /**
     * 元観測のDB・Run・ID・ハッシュが一致する補正だけを復元する。
     * @return 1は取得、0は記録なし、-1は形式不整合・読込失敗。
     */
    int loadObservation(const string fromDatabase, const bool fromCommon, const string fromRunUid,
            const long fromRunId, const long fromObservationId, const string fromHash,
            const string fromSymbol, const datetime fromBarTime, ZigZagElliotCorrectionRecord &fromRecord,
            const string fromMode) {
        ZeroMemory(fromRecord);
        fromRecord.original.clear();
        fromRecord.corrected.clear();
        if (this.database == NULL || fromRunUid == "" || fromHash == "") {
            return -1;
        }

        // Runごとに観測の複合索引、関連情報の主キーの順で検索し、未収録時の全件走査を避ける。
        int request = DatabasePrepare(this.database.getHandle(),
            "SELECT o.id FROM elliot_correction_runs r CROSS JOIN elliot_correction_observations o "
            "CROSS JOIN elliot_correction_observation_links l "
            "WHERE o.run_id=r.id AND l.correction_id=o.id "
            "AND l.observation_database=? AND l.observation_common=? AND l.observation_run_uid=? "
            "AND l.observation_run_id=? AND l.observation_id=? AND l.snapshot_hash=? "
            "AND o.symbol_name=? AND o.bar_time=? AND o.time_frame=5 AND r.source_mode=? "
            "AND ((r.schema_version=1 AND r.source_mode='TESTER') OR "
            "(r.schema_version=2 AND r.source_mode IN ('LIVE','TESTER'))) ORDER BY o.id DESC LIMIT 1");
        if (request == INVALID_HANDLE) {
            return -1;
        }

        bool success = DatabaseBind(request, 0, fromDatabase) && DatabaseBind(request, 1, (int)fromCommon)
            && DatabaseBind(request, 2, fromRunUid) && DatabaseBind(request, 3, fromRunId)
            && DatabaseBind(request, 4, fromObservationId) && DatabaseBind(request, 5, fromHash)
            && DatabaseBind(request, 6, fromSymbol) && DatabaseBind(request, 7, (long)fromBarTime)
            && DatabaseBind(request, 8, fromMode);
        bool hasRow = false;
        long id = 0;
        if (success) {
            success = this.readNext(request, hasRow);
            if (success && hasRow) {
                success = DatabaseColumnLong(request, 0, id);
            }
        }
        DatabaseFinalize(request);
        if (!success) {
            return -1;
        }

        if (!hasRow) {
            return 0;
        }

        if (!this.load(id, fromRecord) || fromRecord.symbolName != fromSymbol || fromRecord.barTime != fromBarTime) {
            return -1;
        }

        // 通常の補正履歴は変更せず、元観測を照合した保存パネルだけで2足検証を参照する。
        if (fromRecord.state == ElliotCorrectionState::NOT_APPLICABLE
                && fromRecord.entryResult == "OBSERVATION_ONLY" && !this.readDoubleObservation(fromRecord)) {
            return -1;
        }

        return 1;
    }

    /**
     * 選択した一件だけを読み、保存済みの前後パネルを復元する。
     */
    bool load(const long fromId, ZigZagElliotCorrectionRecord &fromRecord) {
        ZeroMemory(fromRecord);
        fromRecord.original.clear();
        fromRecord.corrected.clear();
        if (this.database == NULL) {
            return false;
        }

        int request = DatabasePrepare(this.database.getHandle(), "SELECT id,symbol_name,bar_time,analysis_time,"
            "state,reason,correction_time_frame,original_direction,corrected_direction,is_judge,is_alert,"
            "is_entry_evaluated,is_entry,entry_result,original_panel,corrected_panel "
            "FROM elliot_correction_observations WHERE id=?");
        if (request == INVALID_HANDLE) {
            return false;
        }

        long barTime = 0;
        long analysisTime = 0;
        int isJudge = 0;
        int isAlert = 0;
        int isEntryEvaluated = 0;
        int isEntry = 0;
        string originalPayload;
        string correctedPayload;
        bool success = DatabaseBind(request, 0, fromId) && DatabaseRead(request)
            && DatabaseColumnLong(request, 0, fromRecord.id)
            && DatabaseColumnText(request, 1, fromRecord.symbolName)
            && DatabaseColumnLong(request, 2, barTime)
            && DatabaseColumnLong(request, 3, analysisTime)
            && DatabaseColumnText(request, 4, fromRecord.state)
            && DatabaseColumnText(request, 5, fromRecord.reason)
            && DatabaseColumnInteger(request, 6, fromRecord.correctionTimeFrame)
            && DatabaseColumnInteger(request, 7, fromRecord.originalDirection)
            && DatabaseColumnInteger(request, 8, fromRecord.correctedDirection)
            && DatabaseColumnInteger(request, 9, isJudge)
            && DatabaseColumnInteger(request, 10, isAlert)
            && DatabaseColumnInteger(request, 11, isEntryEvaluated)
            && DatabaseColumnInteger(request, 12, isEntry)
            && DatabaseColumnText(request, 13, fromRecord.entryResult)
            && DatabaseColumnText(request, 14, originalPayload)
            && DatabaseColumnText(request, 15, correctedPayload);
        DatabaseFinalize(request);
        fromRecord.barTime = (datetime)barTime;
        fromRecord.analysisTime = (datetime)analysisTime;
        fromRecord.isJudge = isJudge == 1;
        fromRecord.isAlert = isAlert == 1;
        fromRecord.isEntryEvaluated = isEntryEvaluated == 1;
        fromRecord.isEntry = isEntry == 1;
        if (success && fromRecord.state == ElliotCorrectionState::APPLIED) {
            success = ZigZagElliotCorrectionPanelCodec::decode(originalPayload, fromRecord.original)
                && ZigZagElliotCorrectionPanelCodec::decode(correctedPayload, fromRecord.corrected)
                && fromRecord.original.symbolName == fromRecord.symbolName
                && fromRecord.corrected.symbolName == fromRecord.symbolName;
        }
        if (!success) {
            fromRecord.original.clear();
            fromRecord.corrected.clear();
        }

        return success;
    }

private:
    /** 所有するSQLite接続。 */
    SqliteDatabase *database;

    /** 書込RunのID。 */
    long runId;

    /** 書込接続の場合true。 */
    bool writable;

    /** 最後の補正保存の失敗段階。成功時は空文字。 */
    string saveError;

    /** 観測収集の補正本体INSERT。通常版は実行ごとに解放する。 */
    SqliteReusableRequest correctionRequest;

    /** 元観測と補正の関連付けINSERT。 */
    SqliteReusableRequest linkRequest;

    /** 2足補正の検証結果INSERT。 */
    SqliteReusableRequest doubleRequest;

    /**
     * 旧DBや検証行なしの場合は元の対象外理由を維持する。
     * 読込障害と破損は比較不可とし、別の時刻・Runの結果では補完しない。
     */
    bool readDoubleObservation(ZigZagElliotCorrectionRecord &fromRecord) {
        int handle = this.database.getHandle();
        int request = DatabasePrepare(handle, "SELECT 1 FROM sqlite_master WHERE type='table' "
            "AND name='elliot_correction_double_observations'");
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = this.readNext(request, hasRow);
        DatabaseFinalize(request);
        if (!success || !hasRow) {
            return success;
        }

        request = DatabasePrepare(handle, "SELECT time_frame_1,time_frame_2,original_direction_1,original_direction_2,"
            "corrected_direction,state,reason,original_panel,corrected_panel "
            "FROM elliot_correction_double_observations WHERE correction_id=?");
        if (request == INVALID_HANDLE) {
            return false;
        }

        success = DatabaseBind(request, 0, fromRecord.id) && this.readNext(request, hasRow);
        if (!success || !hasRow) {
            DatabaseFinalize(request);

            return success;
        }

        ZigZagElliotDoubleCorrectionRecord trial;
        success = DatabaseColumnInteger(request, 0, trial.upperTimeFrame)
            && DatabaseColumnInteger(request, 1, trial.lowerTimeFrame)
            && DatabaseColumnInteger(request, 2, trial.upperDirection)
            && DatabaseColumnInteger(request, 3, trial.lowerDirection)
            && DatabaseColumnInteger(request, 4, trial.correctedDirection)
            && DatabaseColumnText(request, 5, trial.state)
            && DatabaseColumnText(request, 6, trial.reason)
            && DatabaseColumnText(request, 7, trial.originalPanel)
            && DatabaseColumnText(request, 8, trial.correctedPanel);
        DatabaseFinalize(request);

        return success && this.restoreDoubleObservation(trial, fromRecord);
    }

    /**
     * 2足の組み合わせと保存パネルを検査し、選択中の観測に限って表示用の結果を返す。
     */
    bool restoreDoubleObservation(const ZigZagElliotDoubleCorrectionRecord &fromTrial,
            ZigZagElliotCorrectionRecord &fromRecord) {
        int upper = fromTrial.upperTimeFrame;
        int lower = fromTrial.lowerTimeFrame;
        if ((upper != PERIOD_D1 && upper != PERIOD_H4 && upper != PERIOD_H1)
                || (lower != PERIOD_H4 && lower != PERIOD_H1 && lower != PERIOD_M15)
                || upper <= lower || (fromTrial.correctedDirection != 0 && fromTrial.correctedDirection != 1)
                || fromTrial.upperDirection != 1 - fromTrial.correctedDirection
                || fromTrial.lowerDirection != fromTrial.upperDirection) {
            return false;
        }

        if (fromTrial.state == ElliotCorrectionState::APPLIED) {
            if (!ZigZagElliotCorrectionPanelCodec::decode(fromTrial.originalPanel, fromRecord.original)
                    || !ZigZagElliotCorrectionPanelCodec::decode(fromTrial.correctedPanel, fromRecord.corrected)
                    || fromRecord.original.symbolName != fromRecord.symbolName
                    || fromRecord.corrected.symbolName != fromRecord.symbolName
                    || fromRecord.original.rowCount != 7 || fromRecord.corrected.rowCount != 7) {
                return false;
            }

            for (int i = 0; i < fromRecord.original.rowCount; i++) {
                ENUM_TIMEFRAMES frame = ElliotTimeFrameRange::at(i);
                if (fromRecord.original.frames[i].timeFrame != frame
                        || fromRecord.corrected.frames[i].timeFrame != frame) {
                    return false;
                }
            }
        } else if ((fromTrial.state != ElliotCorrectionState::ANALYSIS_FAILED
                && fromTrial.state != ElliotCorrectionState::SNAPSHOT_UNAVAILABLE)
                || fromTrial.originalPanel != "" || fromTrial.correctedPanel != "") {
            return false;
        }

        fromRecord.correctionTimeFrame = upper;
        fromRecord.secondCorrectionTimeFrame = lower;
        fromRecord.originalDirection = fromTrial.upperDirection;
        fromRecord.correctedDirection = fromTrial.correctedDirection;
        fromRecord.state = fromTrial.state;
        fromRecord.reason = fromTrial.reason;

        return true;
    }

    /**
     * 同一接続で直前に新規保存した補正本体にだけ紐付ける。
     * 既存行との競合時はchanges()が0となり、別の観測に検証結果を後付けしない。
     */
    bool saveDoubleObservation(const int fromHandle, ZigZagElliotDoubleCorrectionRecord *fromDouble,
            const long fromCorrectionMs) {
        ResetLastError();
        int request = this.doubleRequest.prepare(fromHandle, "INSERT INTO elliot_correction_double_observations "
            "(correction_id,time_frame_1,time_frame_2,original_direction_1,original_direction_2,"
            "corrected_direction,state,reason,original_panel,corrected_panel,correction_ms) "
            "SELECT last_insert_rowid(),?,?,?,?,?,?,?,?,?,? WHERE changes()=1");
        if (request == INVALID_HANDLE) {
            return this.failSave("double.prepare", GetLastError());
        }

        bool success = DatabaseBind(request, 0, fromDouble.upperTimeFrame)
            && DatabaseBind(request, 1, fromDouble.lowerTimeFrame)
            && DatabaseBind(request, 2, fromDouble.upperDirection)
            && DatabaseBind(request, 3, fromDouble.lowerDirection)
            && DatabaseBind(request, 4, fromDouble.correctedDirection)
            && DatabaseBind(request, 5, fromDouble.state)
            && DatabaseBind(request, 6, fromDouble.reason)
            && DatabaseBind(request, 7, fromDouble.originalPanel)
            && DatabaseBind(request, 8, fromDouble.correctedPanel)
            && DatabaseBind(request, 9, fromCorrectionMs);
        success = this.executeSave(request, success, "double");
        this.doubleRequest.finish(success);

        return success;
    }

    /**
     * バインド失敗とSQL実行失敗を区別し、後処理でエラーが変わる前に記録する。
     */
    bool executeSave(const int fromRequest, const bool fromBound, const string fromStage) {
        if (!fromBound) {
            return this.failSave(fromStage + ".bind", GetLastError());
        }

        if (!this.execute(fromRequest)) {
            return this.failSave(fromStage + ".execute", GetLastError());
        }

        return true;
    }

    /**
     * 入力・パネル検査の場合はMT5のエラー番号を0とする。
     */
    bool failSave(const string fromStage, const int fromError) {
        this.saveError = StringFormat("stage=%s error=%d", fromStage, fromError);

        return false;
    }

    /**
     * 既存の専用DBへ異なる実行モードや未知の版を混在させない。既存V1はTESTERのみ。
     */
    bool isSourceModeCompatible(const int fromHandle, const string fromMode) {
        int request = DatabasePrepare(fromHandle,
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='elliot_correction_runs'");
        if (request == INVALID_HANDLE) {
            return false;
        }

        int count = -1;
        bool success = DatabaseRead(request) && DatabaseColumnInteger(request, 0, count);
        DatabaseFinalize(request);
        if (!success || count < 0) {
            return false;
        }

        if (count == 0) {
            return true;
        }

        request = DatabasePrepare(fromHandle, "SELECT COUNT(*) FROM elliot_correction_runs "
            "WHERE source_mode<>? OR schema_version NOT IN (1,2) OR (schema_version=1 AND source_mode<>'TESTER')");
        if (request == INVALID_HANDLE) {
            return false;
        }

        count = -1;
        success = DatabaseBind(request, 0, fromMode) && DatabaseRead(request)
            && DatabaseColumnInteger(request, 0, count);
        DatabaseFinalize(request);

        return success && count == 0;
    }

    /**
     * 観測DB・Alert DBを誤指定してもテーブルを追加しない。
     */
    bool isDedicatedDatabase(const int fromHandle) {
        int request = DatabasePrepare(fromHandle,
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name NOT IN "
            "('elliot_correction_runs','elliot_correction_observations','elliot_correction_observation_links',"
            "'elliot_correction_double_observations','sqlite_sequence')");
        if (request == INVALID_HANDLE) {
            return false;
        }

        int count = -1;
        bool success = DatabaseRead(request) && DatabaseColumnInteger(request, 0, count);
        DatabaseFinalize(request);

        return success && count == 0;
    }

    /**
     * 更新SQLの正常終了と実行エラーを区別する。
     */
    bool execute(const int fromRequest) {
        ResetLastError();
        bool hasRow = DatabaseRead(fromRequest);
        int error = GetLastError();

        return hasRow || error == 0 || error == ERR_DATABASE_NO_MORE_DATA;
    }

    /**
     * 読み取りの正常終端を判定する。
     */
    bool readNext(const int fromRequest, bool &fromHasRow) {
        ResetLastError();
        fromHasRow = DatabaseRead(fromRequest);
        int error = GetLastError();

        return fromHasRow || error == ERR_DATABASE_NO_MORE_DATA;
    }
};

#endif // MSTNG_CORRECTION_DATABASE_MQH
